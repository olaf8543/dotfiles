#!/usr/bin/env python3
"""A stand-in for `gmessagesd serve`, for working on the QML panel.

Speaks the same newline-delimited JSON protocol as the real daemon (see
`ign/gmessagesd/wire.go`) with canned threads, so the panel can be exercised
without a paired Google account -- and, crucially, without sending a text to a
real person: `send` echoes the message back to the panel and stops there, and
`react` and `delete` only ever change the canned data.

    GMESSAGESD_BIN=~/shell/ign/mock-gmessagesd.py caelestia-shell-omarchy

The canned data deliberately covers the awkward cases: a thread named after a
phone number, a group, a read-only thread, an unread thread, a very long
message, a snippet with newlines in it, a photo that is already downloaded, a
photo that is not, a video, a file, reactions including one of this account's
own, a failed send, a thread whose messages fail to load, a group drawn as a
pile of the people in it, and photos that arrive after the list does.

Set MOCK_INCOMING_SECONDS to be texted unprompted on that interval, which is
how the unread mark and the desktop notification are exercised: neither can be
reached by anything the panel itself asks for.

Set MOCK_INCOMING_THREAD to a thread id to have every one of those land in that
one thread. What it is for: a message arriving in the thread already on screen
is the case that repaints a thread view, and walking the list reaches it once
every few minutes. Example: "conv-0".

Set MOCK_TYPING_SECONDS to have somebody type. It is the quiet gap before each
bout rather than the period of one, so a bout comes round every
MOCK_TYPING_SECONDS + MOCK_TYPING_HOLD_SECONDS, and they keep typing for the
hold (4 seconds by default) before stopping. Nothing the panel asks for
produces a typing notice, so this is the only way to reach the indicator. The
group thread gets two people typing at once, which is the case that has to name
them; MOCK_TYPING_UNNAMED blanks the second name, which is the mixed case the
wording has to count rather than name.

MOCK_TYPING_THREAD pins every notice to one thread id, the way
MOCK_INCOMING_THREAD does: which thread is open decides what is exercised, a
bubble above the reply box or a row in the list.

Set MOCK_TYPING_NEVER_STOPS to drop the stop notice, which is what the phone
usually does: the panel has to lapse the notice on its own clock instead.

Set MOCK_REJECT_SESSION to start with the session Google has rejected, which
is the state the real daemon reaches whenever the browser rotates its cookies.
Every command answers with Google's own 401 until a `reauth` arrives, which is
the panel's retry. MOCK_REAUTH_FAILS makes that retry fail too, for the half of
the panel that has to say what the user must go and do.

Set MOCK_GOOGLE_SECONDS to how long a read of a thread's newest page takes
(0.6 by default). A phone that is slow to answer takes the daemon's whole 30
second timeout, and a store read the panel sends meanwhile must still draw at
once. Commands are answered the way the daemon answers them: each on a thread
of its own, except changes, which run in order on one.
"""

import json
import os
import queue
import subprocess
import sys
import tempfile
import threading
import time

AVATAR_DIR = os.path.join(tempfile.gettempdir(), "mock-gmessagesd-avatars")
MEDIA_DIR = os.path.join(tempfile.gettempdir(), "mock-gmessagesd-media")

# Threads the panel lists. `avatar` is a colour to draw a fake photo in, or
# None for a thread that has no photo and gets a monogram. `people` is who a
# group with no picture of its own is drawn as, as (name, photo colour or
# None): the panel piles their photos into one circle.
THREADS = [
    {"name": "Alex Peternelj", "snippet": "Yes that's true and people will buy it because they're so obsessed by the idea", "unread": True, "avatar": "#4a6fa5"},
    {"name": "+14127063247, +14127237135, Andy, Dad, Drew Lafferty, Mady, Mom, Ross", "snippet": "\N{THUMBS UP SIGN} to “Is everyone OK with me moving draft to 8pm”", "group": True, "avatar": None,
     "people": [("Drew Lafferty", "#8a5a44"), ("Mady", "#3f7d5a"), ("Andy", None)]},
    # A group Google does have a picture for, which is drawn instead of a pile.
    {"name": "Draft night", "snippet": "Anyone need a ride", "group": True, "avatar": "#6a5acd"},
    # Two faces rather than three, which is the other pile the panel lays out.
    {"name": "Mom, Dad", "snippet": "Call when you land", "group": True, "avatar": None,
     "people": [("Mom", "#a45a7d"), ("Dad", "#4a7d8a")]},
    {"name": "Izzy Granger", "snippet": "Yes agree", "avatar": None},
    # A snippet Google sent as several parts, which the panel has to keep to
    # one line or it paints over the row below it.
    {"name": "Biz Gombert", "snippet": "Potential dates for the next PittStop meeting :\nThurs, 9/17 at 7:30 (this is our first choice date right now, in-person or virtual)\nThurs, 9/24 at 7:30 (back-up date, in-person or virtual)", "avatar": None},
    {"name": "+14125550188", "snippet": "Your package was delivered.", "readOnly": True, "avatar": None},
    {"name": "Lori Smith", "snippet": "Thanks Owen!", "pinned": True, "avatar": "#3f7d5a"},
    {"name": "Doug Bae", "snippet": "Sounds good to me, see you there", "avatar": None, "colour": "#b3261e"},
    {"name": "Art Pugachev", "snippet": "\N{SLIGHTLY SMILING FACE} to “Tyty ty”", "avatar": "#5d4a8a"},
    {"name": "Jamie Pearson", "snippet": "Loved an image", "avatar": None},
    # A thread with a long history, which the panel pages back through. The
    # mock's store is missing a run in the middle of it, the way the real
    # daemon's is after it was down, so paging back across it has to go to
    # Google. See `history_page` below.
    {"name": "Long History", "snippet": "history message 299", "avatar": None, "history": 300},
    # Keep last: `handle` fails the last thread's read.
    {"name": "Broken Thread", "snippet": "this one fails to load", "avatar": None},
]

# The run of a history thread the mock's store is missing, as indices into its
# messages: a fifth of the thread, two fifths of the way up.
def missing_run(length):
    return range(length * 2 // 5, length * 3 // 5)

# What Google answers a request carrying rotated-out cookies with, verbatim.
#
# Keep in sync with: gmessagesd/reauth.go sessionRejectedMarkers, and with
# `isSessionRejection` in ../services/Messages.qml -- both decide from the
# wording, so a mock that words it differently exercises nothing.
GOOGLE_REJECTION = (
    "HTTP 401: 16: Request had invalid authentication credentials. Expected "
    "OAuth 2 access token, login cookie or other valid authentication "
    "credential. See https://developers.google.com/identity/sign-in/web/"
    "devconsole-project."
)

# The networks an `accounts` command answers with. Keep in sync with the
# accountGoogle constant in gmessagesd/wire.go.
ACCOUNTS = [
    {"name": "google", "label": "Google", "icon": "sms"},
]

MINUTE = 60 * 1000

LONG_TEXT = (
    "This is the long one, so the bubble has to wrap rather than run off "
    "the side of the panel. It also has a second sentence, because one "
    "sentence was not enough to reach the wrap."
)

# One canned thread, oldest first. An attachment's `state` is what the real
# daemon would say about it (see Media.State in gmessagesd/wire.go): "ready"
# unless the entry says otherwise, and "pending" for the ones the panel has to
# ask for with the media command, the way the real daemon leaves anything that
# is not a small image. There is one attachment in every state.
SCRIPT = [
    {"text": "hey, are we still on for tomorrow?"},
    # `answers` is how many messages back this one replies to, so a thread has
    # a quoted bubble in it without anything having to be sent.
    {"text": "yes! same time", "outgoing": True, "answers": 1},
    {
        "text": LONG_TEXT,
        "reactions": [
            {"emoji": "\N{THUMBS UP SIGN}", "count": 2, "mine": True},
            {"emoji": "\N{FACE WITH TEARS OF JOY}", "count": 1, "mine": False},
        ],
    },
    {"text": "ok", "outgoing": True},
    {
        "text": "look at this one",
        "media": [{"kind": "image", "name": "IMG_0042.jpg", "mime": "image/jpeg",
                   "size": 482_000, "width": 1200, "height": 900, "photo": "#3f7d5a"}],
    },
    {
        "text": "",
        "media": [{"kind": "image", "name": "IMG_0043.jpg", "mime": "image/jpeg",
                   "size": 31_000_000, "width": 4000, "height": 3000, "photo": "#8a5a44"}],
        "pending": True,
    },
    {
        "text": "and the clip",
        "media": [{"kind": "video", "name": "VID_0044.mp4", "mime": "video/mp4", "size": 8_400_000}],
        "pending": True,
    },
    {
        "text": "",
        "media": [{"kind": "file", "name": "lease-2026.pdf", "mime": "application/pdf", "size": 240_000}],
        "pending": True,
    },
    # Google sent a thumbnail only. The full image lands a few seconds after
    # the thread is read, as a media event, the way the real daemon announces
    # the download that follows Google's update.
    {
        "text": "thumbnail first",
        "media": [{"kind": "image", "name": "IMG_0045.jpg", "mime": "image/jpeg", "size": 900_000,
                   "width": 1200, "height": 1600, "photo": "#5a4a8a", "state": "thumbnail"}],
    },
    # Google sent a thumbnail id and a preview inline, and no full id. The
    # daemon leaves it pending: fetching it gets the thumbnail and asks the
    # phone for the full image, which lands MOCK_FULL_IMAGE_SECONDS later.
    {
        "text": "thumbnail on request",
        "media": [{"kind": "image", "name": "IMG_0051.jpg", "mime": "image/jpeg", "size": 800_000,
                   "width": 1200, "height": 900, "photo": "#4a7a5a", "state": "pending",
                   "thumbnail_first": True}],
    },
    # Google has sent nothing to fetch it with yet.
    {
        "text": "",
        "media": [{"kind": "image", "name": "IMG_0046.jpg", "mime": "image/jpeg", "size": 700_000,
                   "width": 1536, "height": 2048, "state": "waiting"}],
    },
    # Downloaded once, then cleared out of the cache. A click fetches it again.
    {
        "text": "from last week",
        "media": [{"kind": "image", "name": "IMG_0047.jpg", "mime": "image/jpeg", "size": 400_000,
                   "width": 1000, "height": 750, "photo": "#7a6a3a", "state": "notDownloaded"}],
    },
    # The last download failed. Asking again works.
    {
        "text": "",
        "media": [{"kind": "image", "name": "IMG_0048.jpg", "mime": "image/jpeg", "size": 300_000,
                   "width": 800, "height": 600, "photo": "#3a6a7a", "state": "failed"}],
    },
    # An iPhone photo: drawn from the JPEG made beside it, opened as the HEIC.
    {
        "text": "from the iphone",
        "media": [{"kind": "image", "name": "IMG_0049.HEIC", "mime": "image/heic", "size": 1_200_000,
                   "width": 1200, "height": 900, "photo": "#8a3a5a", "heic": True}],
    },
    # A file on disk that Qt cannot decode, which a HEIC whose conversion
    # failed is. The bubble falls back to naming it.
    {
        "text": "",
        "media": [{"kind": "image", "name": "IMG_0050.jpg", "mime": "image/jpeg", "size": 200_000,
                   "width": 800, "height": 600, "corrupt": True}],
    },
    {"text": "nice photo", "outgoing": True, "status": "OUTGOING_DELIVERED",
     "reactions": [{"emoji": "\N{HEAVY BLACK HEART}️", "count": 1, "mine": False}]},
    # The read receipt. Google calls it DISPLAYED, and it only ever arrives on
    # an RCS thread whose recipient leaves receipts on.
    {"text": "and this one they have read", "outgoing": True, "status": "OUTGOING_DISPLAYED"},
    # A carrier that reports nothing back, which is most of them.
    {"text": "this one the carrier says nothing about", "outgoing": True, "status": "OUTGOING_COMPLETE"},
    {"text": "this one never made it", "outgoing": True, "status": "OUTGOING_FAILED_GENERIC"},
    {"text": "no worries, see you then"},
]


def draw_image(path, colour, size, caption):
    """A fake photo: a coloured rectangle with a caption on it."""
    subprocess.run(
        ["magick", "-size", size, f"xc:{colour}", "-gravity", "center",
         "-pointsize", "48", "-fill", "white", "-annotate", "0", caption, path],
        check=True,
    )


def avatar_file(name, colour):
    """A fake contact photo: a coloured square with the initials on it."""
    os.makedirs(AVATAR_DIR, exist_ok=True)
    path = os.path.join(AVATAR_DIR, f"{abs(hash(name)):x}.png")
    if os.path.exists(path):
        return path
    initials = "".join(word[0] for word in name.split()[:2]).upper()
    subprocess.run(
        ["magick", "-size", "96x96", f"xc:{colour}", "-gravity", "center",
         "-pointsize", "40", "-fill", "white", "-annotate", "0", initials, path],
        check=True,
    )
    return path


def media_file(media_id, spec):
    """The file a media id downloads to, drawn on demand.

    A photo becomes an image of the size Google reported; anything else becomes
    a small text file, which is enough for the panel to hand to xdg-open. A
    HEIC photo is drawn as the JPEG the real daemon converts it to.
    """
    os.makedirs(MEDIA_DIR, exist_ok=True)
    name = spec.get("name", media_id)
    if spec.get("heic"):
        name = os.path.splitext(name)[0] + ".jpg"
    path = os.path.join(MEDIA_DIR, f"{media_id}-{name}")
    if os.path.exists(path):
        return path
    if spec["kind"] == "image" and not spec.get("corrupt"):
        size = f"{spec.get('width', 800)}x{spec.get('height', 600)}"
        draw_image(path, spec.get("photo", "#4a6fa5"), size, name)
    else:
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(f"mock attachment: {name}\n")
    return path


def thumbnail_file(media_id, spec):
    """The small picture Google sends ahead of a photo, at a tenth of its size."""
    os.makedirs(MEDIA_DIR, exist_ok=True)
    path = os.path.join(MEDIA_DIR, f"{media_id}-thumbnail.jpg")
    if not os.path.exists(path):
        size = f"{max(1, spec.get('width', 800) // 10)}x{max(1, spec.get('height', 600) // 10)}"
        draw_image(path, spec.get("photo", "#4a6fa5"), size, "")
    return path


def original_file(media_id, spec):
    """The HEIC behind a converted photo. Not a real HEIC: only opened, never drawn."""
    os.makedirs(MEDIA_DIR, exist_ok=True)
    path = os.path.join(MEDIA_DIR, f"{media_id}-{spec.get('name', media_id)}")
    if not os.path.exists(path):
        with open(path, "w", encoding="utf-8") as handle:
            handle.write("mock HEIC original\n")
    return path


def describe_media(media_id, spec, state):
    """One attachment's wire form in a given state, with the files that state has."""
    path = ""
    if state == "ready":
        path = media_file(media_id, spec)
    elif state == "thumbnail":
        path = thumbnail_file(media_id, spec)
    return {
        "id": "" if state in ("waiting", "thumbnail") else media_id,
        "state": state,
        "path": path,
        "original": original_file(media_id, spec) if state == "ready" and spec.get("heic") else "",
        "name": spec.get("name", ""),
        "kind": spec["kind"],
        "mime": spec.get("mime", ""),
        "width": spec.get("width", 0),
        "height": spec.get("height", 0),
        "size": spec.get("size", 0),
    }


# TYPING_REPEAT_SECONDS is how often a start is re-sent while somebody keeps
# typing. Comfortably inside the window the panel lapses a notice after, so a
# person who is still typing does not flicker.
TYPING_REPEAT_SECONDS = 5


def build_threads(now, account="google", specs=None):
    """The threads as the real daemon returns them: pinned first, then newest."""
    specs = THREADS if specs is None else specs
    prefix = "conv" if account == "google" else f"{account}-conv"
    threads = []
    for index, spec in enumerate(specs):
        threads.append({
            "account": account,
            "id": f"{prefix}-{index}",
            "name": spec["name"],
            "snippet": spec["snippet"],
            "timestamp": now - index * 47 * MINUTE,
            "unread": spec.get("unread", False),
            "pinned": spec.get("pinned", False),
            "group": spec.get("group", False),
            "readOnly": spec.get("readOnly", False),
            "kind": "RCS" if index % 2 else "SMS",
            "latestMessageId": f"{prefix}-{index}-latest",
            "avatarColour": spec.get("colour", ""),
        })
    threads.sort(key=lambda thread: (not thread["pinned"], -thread["timestamp"]))
    return threads


def build_media(message_id, entry):
    """The wire form of one message's attachments.

    A photo the real daemon would have fetched with the thread arrives ready,
    with a path; everything else arrives in the state its spec names, so the
    panel draws each state the daemon can report.
    """
    media = []
    for index, spec in enumerate(entry.get("media", [])):
        state = spec.get("state") or ("pending" if entry.get("pending") else "ready")
        media.append(describe_media(f"{message_id}-media-{index}", spec, state))
    return media


def build_history(conversation_id, now, length, account="google"):
    """A plain thread `length` messages long, oldest first, a minute apart."""
    return [{
        "account": account,
        "id": f"{conversation_id}-msg-{index:04d}",
        "conversationId": conversation_id,
        "text": f"history message {index}",
        "timestamp": now - (length - index) * MINUTE,
        "outgoing": index % 3 == 0,
        "sender": "Me" if index % 3 == 0 else "Alex Peternelj",
        "status": "OUTGOING_COMPLETE" if index % 3 == 0 else "INCOMING_COMPLETE",
        "replyTo": "",
        "media": [],
        "reactions": [],
    } for index in range(length)]


def build_messages(conversation_id, now, account="google"):
    """One canned thread, oldest first, the way the real daemon returns them."""
    # Repeated, so the thread is taller than the view and scrolling has
    # somewhere to go.
    script = SCRIPT * 3
    messages = []
    for index, entry in enumerate(script):
        message_id = f"{conversation_id}-msg-{index}"
        outgoing = entry.get("outgoing", False)
        answers = entry.get("answers", 0)
        messages.append({
            "account": account,
            "id": message_id,
            "conversationId": conversation_id,
            "text": entry["text"],
            "timestamp": now - (len(script) - index) * 6 * MINUTE,
            "outgoing": outgoing,
            "sender": "Me" if outgoing else "Alex Peternelj",
            "status": entry.get("status", "OUTGOING_COMPLETE" if outgoing else "INCOMING_COMPLETE"),
            "replyTo": f"{conversation_id}-msg-{index - answers}" if 0 < answers <= index else "",
            "media": build_media(message_id, entry),
            "reactions": [dict(reaction) for reaction in entry.get("reactions", [])],
        })
    return messages


class Mock:
    def __init__(self):
        self.now = int(time.time() * 1000)
        # Each network's threads, keyed by account name, which is the shape
        # every command answers in even though Google is the only network.
        self.threads_by_account = {"google": build_threads(self.now)}
        # Threads that have been read, keyed by conversation id. Held rather
        # than rebuilt so that reacting, deleting and downloading change what
        # the next read returns, the way the real account does.
        self.messages = {}
        # Every attachment spec the canned data holds, keyed by media id, so
        # the media command can draw its file on demand.
        self.media_specs = {}
        # Which messages of each thread the mock's store holds, as indices
        # into self.messages, keyed by conversation id. Every message for a
        # canned thread; a history thread is missing the run its read has to
        # fill from Google.
        self.stored = {}
        # How many messages have been sent, so that two sends landing in the
        # same millisecond still get ids of their own. The daemon draws a fresh
        # tmp id per send; a clock alone does not, and the panel keeps one
        # message per id.
        self.sent = 0
        # Whether Google has rejected the session, which is what MOCK_REJECT_SESSION
        # starts in and what a reauth clears.
        self.rejected = bool(os.environ.get("MOCK_REJECT_SESSION"))
        self.lock = threading.Lock()
        # Held while a thread's messages are built, so two reads of a thread
        # nobody has opened yet build it once.
        self.building = threading.Lock()

    def write(self, payload):
        with self.lock:
            sys.stdout.write(json.dumps(payload) + "\n")
            sys.stdout.flush()

    def log(self, what):
        """Say what the panel asked for, on stderr.

        The panel's own log says nothing about the commands it sends, so this
        is how a key that appears to do nothing is told apart from one whose
        command was refused.
        """
        print(f"mock-gmessagesd: {what}", file=sys.stderr, flush=True)

    def accounts(self):
        """The networks this mock carries, in tab order."""
        return [dict(account, status=self.status(account["name"]))
                for account in ACCOUNTS if account["name"] in self.threads_by_account]

    def status(self, account="google"):
        rejected = self.rejected and account == "google"
        return {"account": account, "paired": True, "connected": not rejected,
                "phoneResponding": True,
                "error": GOOGLE_REJECTION if rejected else ""}

    def thread_messages(self, conversation_id, account="google"):
        with self.building:
            return self.built_messages(conversation_id, account)

    def built_messages(self, conversation_id, account):
        if conversation_id not in self.messages:
            length = self.history_length(conversation_id)
            if length:
                self.messages[conversation_id] = build_history(conversation_id, self.now, length, account)
                self.stored[conversation_id] = set(range(length)) - set(missing_run(length))
            else:
                self.messages[conversation_id] = build_messages(conversation_id, self.now, account)
                self.stored[conversation_id] = set(range(len(self.messages[conversation_id])))
            self.remember_media_specs(conversation_id)
            threading.Thread(target=self.land_full_images, args=(conversation_id,), daemon=True).start()
        return self.messages[conversation_id]

    def history_length(self, conversation_id):
        """How long a history thread is, or 0 for a canned one."""
        for index, spec in enumerate(THREADS):
            if f"conv-{index}" == conversation_id:
                return spec.get("history", 0)
        return 0

    def read_messages(self, request_id, request, account):
        """A messages command: the newest page from Google, the newest from the
        store when `cached` is set, or the page older than `before`.

        Pages are oldest first. `more` is false once a page reaches the start
        of the thread. Each Google read is logged on stderr, which is how the
        gap in a history thread can be seen being filled.
        """
        conversation = request.get("conversation", "")
        limit = request.get("limit") or 50
        messages = self.thread_messages(conversation, account)
        stored = self.stored[conversation]
        before = request.get("before")
        if before:
            return self.history_page(request_id, conversation, before, limit)
        if request.get("cached"):
            held = sorted(stored)[-limit:]
            return {"id": request_id, "ok": True, "more": bool(held),
                    "messages": [messages[index] for index in held]}
        # A real fetch is a round trip through the phone, so it is worth
        # seeing the panel's loading state.
        time.sleep(float(os.environ.get("MOCK_GOOGLE_SECONDS", 0.6)))
        self.log(f"google: newest page of {conversation}")
        newest = range(max(0, len(messages) - limit), len(messages))
        stored.update(newest)
        return {"id": request_id, "ok": True, "more": len(messages) > 0,
                "messages": [messages[index] for index in newest]}

    def history_page(self, request_id, conversation, before, limit):
        """The page older than `before`, walked out of the store, with Google
        asked for the run below any message the store cannot vouch for."""
        messages = self.messages[conversation]
        stored = self.stored[conversation]
        anchor = next((i for i, m in enumerate(messages) if m["id"] == before.get("id")), None)
        if anchor is None:
            return {"id": request_id, "ok": True, "more": False, "messages": []}
        time.sleep(0.3)
        page = []
        index = anchor - 1
        while index >= 0 and len(page) < limit:
            if index not in stored:
                self.log(f"google: page below {messages[index + 1]['id']}")
                time.sleep(0.6)
                stored.update(range(max(0, index - limit + 1), index + 1))
            page.append(index)
            index -= 1
        page.reverse()
        return {"id": request_id, "ok": True, "more": index >= 0,
                "messages": [messages[i] for i in page]}

    def land_full_images(self, conversation_id):
        """The full image behind each thumbnail, a few seconds after the read."""
        time.sleep(float(os.environ.get("MOCK_FULL_IMAGE_SECONDS", 3)))
        for message in self.messages.get(conversation_id, []):
            for index, media in enumerate(message["media"]):
                if media["state"] == "thumbnail":
                    self.set_attachment(message, index, "ready")

    def land_full_image(self, message, index):
        """The full image behind one fetched thumbnail, after the phone uploads it."""
        time.sleep(float(os.environ.get("MOCK_FULL_IMAGE_SECONDS", 3)))
        if message["media"][index]["state"] == "thumbnail":
            self.set_attachment(message, index, "ready")

    def remember_media_specs(self, conversation_id):
        script = SCRIPT * 3
        for index, entry in enumerate(script):
            message_id = f"{conversation_id}-msg-{index}"
            for media_index, spec in enumerate(entry.get("media", [])):
                self.media_specs[f"{message_id}-media-{media_index}"] = spec

    def account_of(self, conversation_id):
        """Which network a thread id belongs to."""
        for account, threads in self.threads_by_account.items():
            if any(thread["id"] == conversation_id for thread in threads):
                return account
        return "google"

    def find_message(self, message_id):
        for messages in self.messages.values():
            for message in messages:
                if message["id"] == message_id:
                    return message
        return None

    def handle(self, request):
        request_id = request.get("id", 0)
        command = request.get("cmd")
        account = request.get("account") or "google"
        self.log(f"< {json.dumps(request, ensure_ascii=False)}")
        if command == "accounts":
            return {"id": request_id, "ok": True, "accounts": self.accounts()}
        if account not in self.threads_by_account:
            return {"id": request_id, "ok": False,
                    "error": f"no {account} account on this daemon"}
        if command == "status":
            return {"id": request_id, "ok": True, "status": self.status(account)}
        if command == "reauth":
            return self.reauth(request_id, account)
        # A rejected session fails everything but the two commands above, the
        # way Google's does: the cookies are what is wrong, not the request.
        if self.rejected and account == "google":
            return {"id": request_id, "ok": False, "error": GOOGLE_REJECTION}
        if command in ("conversations", "refresh"):
            return {"id": request_id, "ok": True,
                    "conversations": self.threads_by_account[account]}
        if command == "messages":
            conversation = request.get("conversation", "")
            if conversation == f"conv-{len(THREADS) - 1}":
                return {"id": request_id, "ok": False,
                        "error": "fetch messages: HTTP 401: the pairing lapsed"}
            return self.read_messages(request_id, request, account)
        if command == "send":
            self.echo_sent(request.get("conversation", ""), request.get("text", ""),
                           request.get("path", ""), request.get("reply", ""))
            return {"id": request_id, "ok": True}
        if command == "react":
            return self.apply_reaction(request_id, request)
        if command == "delete":
            return self.delete_message(request_id, request.get("message", ""))
        if command == "media":
            return self.download_media(request_id, request.get("message", ""),
                                       request.get("index", 0))
        if command == "markRead":
            return {"id": request_id, "ok": True}
        return {"id": request_id, "ok": False, "error": f"unknown command {command!r}"}

    def reauth(self, request_id, account="google"):
        """The panel's retry: rebuild the session, or say why that did not work.

        The real daemon takes the browser's current Google cookies here. There
        is no browser to take them from, so the mock decides from the
        environment and takes its time about it, because reconnecting really is
        several seconds of round trips.
        """
        time.sleep(1.5)
        if os.environ.get("MOCK_REAUTH_FAILS") and account == "google":
            self.log("reauth refused")
            return {"id": request_id, "ok": False,
                    "error": "the browser holds the same cookies Google rejected; "
                             "open https://messages.google.com/web to refresh them, "
                             "or run `gmessagesd login`"}
        self.rejected = False
        self.log(f"reauth rebuilt the {account} session")
        self.write({"event": "status", "status": self.status(account)})
        return {"id": request_id, "ok": True, "status": self.status(account)}

    def apply_reaction(self, request_id, request):
        """Put an emoji on a canned message, or take this account's own back.

        Google re-sends the message as its reactions change, and the panel
        repaints from that, so the echo is the point of this rather than the
        stored copy.
        """
        message = self.find_message(request.get("message", ""))
        if message is None:
            return {"id": request_id, "ok": False, "error": "no such message"}
        emoji = request.get("emoji", "")
        reactions = [dict(reaction) for reaction in message["reactions"]
                     if reaction["emoji"] != emoji]
        if not request.get("remove"):
            reactions.append({"emoji": emoji, "count": 1, "mine": True})
        message["reactions"] = reactions
        self.write({"event": "message", "message": message})
        return {"id": request_id, "ok": True}

    def delete_message(self, request_id, message_id):
        """Drop a canned message. The real daemon pushes nothing for this."""
        message = self.find_message(message_id)
        if message is None:
            return {"id": request_id, "ok": False, "error": "no such message"}
        for conversation_id, messages in self.messages.items():
            self.messages[conversation_id] = [
                held for held in messages if held["id"] != message_id
            ]
        return {"id": request_id, "ok": True}

    def download_media(self, request_id, message_id, index):
        """Draw the file for an attachment the panel asked to open.

        Addressed by message and index, as the real daemon's are, because an
        attachment Google has sent only a thumbnail of has no media id.
        """
        message = self.find_message(message_id)
        if message is None or not 0 <= index < len(message["media"]):
            return {"id": request_id, "ok": False,
                    "error": f"no attachment {index} known on message {message_id!r}"}
        if message["media"][index]["state"] == "waiting":
            return {"id": request_id, "ok": False,
                    "error": "download attachment: Google has not sent this attachment yet"}
        # A download is a round trip through the phone, so the panel should be
        # seen coping with one that takes a moment.
        time.sleep(0.8)
        # A thumbnail is what the daemon has until the phone uploads the full
        # image, so asking again answers the thumbnail. land_full_images is
        # the full image arriving.
        held = message["media"][index]["state"]
        spec = self.media_specs.get(f"{message_id}-media-{index}", {})
        if held == "pending" and spec.get("thumbnail_first"):
            threading.Thread(target=self.land_full_image, args=(message, index), daemon=True).start()
            held = "thumbnail"
        media = self.set_attachment(message, index, "thumbnail" if held == "thumbnail" else "ready")
        return {"id": request_id, "ok": True, "path": media["path"], "media": media}

    def set_attachment(self, message, index, state):
        """Move one attachment to a new state, and say so the way the daemon does."""
        spec = self.media_specs.get(f"{message['id']}-media-{index}", {"kind": "file"})
        media = describe_media(f"{message['id']}-media-{index}", spec, state)
        message["media"][index] = media
        self.write({"event": "media", "account": message.get("account", "google"),
                    "conversationId": message["conversationId"], "messageId": message["id"],
                    "index": index, "media": media})
        return media

    def echo_sent(self, conversation_id, text, attachment_path, reply_to=""):
        """Push the sent message back, then mark it delivered a moment later.

        Args:
            conversation_id: the thread it was sent to.
            text: what was typed.
            attachment_path: a file sent with it, or "".
            reply_to: the message it answers, or "" for one that answers
                nothing. Echoed back the way Google echoes a reply, so the
                panel draws the quote from its own copy of the thread.

        Nothing leaves this machine: the mock is the whole of the network.
        """
        self.sent += 1
        serial = f"{int(time.time() * 1000)}-{self.sent}"
        media = []
        if attachment_path:
            media.append({
                "id": f"{conversation_id}-sent-media-{serial}",
                "state": "ready",
                "path": os.path.expanduser(attachment_path),
                "name": os.path.basename(attachment_path),
                "kind": "image" if attachment_path.lower().endswith((".png", ".jpg", ".jpeg", ".webp", ".gif")) else "file",
                "mime": "",
                "width": 0,
                "height": 0,
                "size": 0,
            })
        message = {
            "account": self.account_of(conversation_id),
            "id": f"{conversation_id}-sent-{serial}",
            "conversationId": conversation_id,
            "text": text,
            "timestamp": int(time.time() * 1000),
            "outgoing": True,
            "sender": "Me",
            "status": "OUTGOING_SENDING",
            "replyTo": reply_to,
            "media": media,
            "reactions": [],
        }
        # Held with the thread, so reacting to or deleting what was just sent
        # works the way it does for a message that arrived.
        if conversation_id in self.messages:
            self.messages[conversation_id].append(message)
        self.write({"event": "message", "message": message})

        def deliver():
            """Walk the message through the states a real one walks through.

            Google re-sends the whole message on each change rather than
            sending a status on its own, so each step is another `message`
            event carrying the same id.
            """
            for delay, status in ((1.5, "OUTGOING_DELIVERED"), (3.0, "OUTGOING_DISPLAYED")):
                time.sleep(delay)
                self.write({"event": "message",
                            "message": dict(message, status=status)})

        threading.Thread(target=deliver, daemon=True).start()

    def push_incoming(self, seconds, only_thread=""):
        """Text this account every `seconds`, unprompted.

        Args:
            seconds: how long between arrivals.
            only_thread: a thread id every message lands in, or "" to walk the
                list, which exercises a message arriving away from the thread
                on screen as well as one arriving in it.

        Nothing leaves this machine: the mock is the whole of the network.
        """
        arrival = 0
        # Round-robin across every network, so a message arriving on the tab
        # that is not on screen is exercised too.
        inboxes = list(self.threads_by_account.items())
        while True:
            time.sleep(seconds)
            arrival += 1
            account, threads = inboxes[arrival % len(inboxes)]
            thread = self.named_thread(only_thread) or threads[arrival % len(threads)]
            # Typed for a moment first, the way a real message arrives, which
            # is what exercises the indicator giving way to the bubble.
            self.type_in(thread, True)
            time.sleep(min(2, seconds / 2))
            self.type_in(thread, False)
            self.write({"event": "message",
                        "message": self.incoming(thread, arrival, thread["account"])})
            self.write({"event": "conversation", "conversation": thread})

    def named_thread(self, conversation_id):
        """The thread with that id on any network, or None for "" and for one
        no network has."""
        if not conversation_id:
            return None
        for threads in self.threads_by_account.values():
            for thread in threads:
                if thread["id"] == conversation_id:
                    return thread
        return None

    def incoming(self, thread, arrival, account="google"):
        """One unprompted message, and the thread it moves to the top."""
        message = {
            "account": account,
            "id": f"{thread['id']}-incoming-{arrival}",
            "conversationId": thread["id"],
            "text": f"unprompted message {arrival}",
            "timestamp": int(time.time() * 1000),
            "outgoing": False,
            # A person rather than the thread's name, which for a group is the
            # whole participant list and tells the panel nothing about who
            # spoke.
            "sender": "Alex Peternelj",
            "status": "INCOMING_COMPLETE",
            "media": [],
            "reactions": [],
        }
        # Held with the thread, so opening it shows what was announced.
        if thread["id"] in self.messages:
            self.messages[thread["id"]].append(message)
        thread["snippet"] = message["text"]
        thread["timestamp"] = message["timestamp"]
        thread["unread"] = True
        thread["latestMessageId"] = message["id"]
        return message

    def push_typing(self, seconds, hold, only_thread="", never_stops=False,
                    unnamed=False):
        """Have somebody start typing every `seconds` and stop `hold` later.

        The start is re-sent every TYPING_REPEAT_SECONDS for as long as they
        are typing, because that is what the phone does and what the panel is
        built around: a notice lapses on the panel's own clock, so one start
        and then silence means the indicator goes down mid-sentence.

        Args:
            seconds: the quiet gap before each bout, so a bout comes round
                every `seconds` + `hold`.
            hold: how long they type for, before the stop notice.
            only_thread: a thread id every notice lands in, or "" to walk the
                list, which reaches a thread that is not on screen as well as
                the one that is. Pointing this and MOCK_INCOMING_THREAD at one
                thread has them share it, and an arriving message's own stop
                notice will cut a bout short.
            never_stops: send the one start and then go quiet, which is the
                phone dropping off mid-sentence. Nothing withdraws the notice,
                so the panel has to lapse it on its own clock -- watch the
                indicator go down about fifteen seconds in.
            unnamed: leave the second typist in a group nameless, which is the
                mixed case the wording has to count rather than name.
        """
        arrival = 0
        inboxes = list(self.threads_by_account.items())
        while True:
            time.sleep(seconds)
            arrival += 1
            _, threads = inboxes[arrival % len(inboxes)]
            thread = self.named_thread(only_thread) or threads[arrival % len(threads)]
            self.type_in(thread, True, unnamed)
            if never_stops:
                time.sleep(hold)
                continue
            # Counted against a deadline rather than in whole repeats: a hold
            # shorter than one repeat still has to hold for the time it says.
            until = time.monotonic() + hold
            while True:
                remaining = until - time.monotonic()
                if remaining <= 0:
                    break
                time.sleep(min(TYPING_REPEAT_SECONDS, remaining))
                if time.monotonic() < until:
                    self.type_in(thread, True, unnamed)
            self.type_in(thread, False, unnamed)

    def type_in(self, thread, typing, unnamed=False):
        """Start or stop typing in a thread.

        `unnamed` blanks the second name in a group, which is the mixed case:
        Google names a typist only when the phone holds them as a contact, and
        the panel then has to count somebody it cannot name.
        """
        for index, (participant, sender) in enumerate(self.typists(thread)):
            self.write({"event": "typing", "typing": {
                "account": thread["account"],
                "conversationId": thread["id"],
                "participant": participant,
                "sender": "" if unnamed and index > 0 else sender,
                "typing": typing,
            }})

    def typists(self, thread):
        """Who is typing in a thread, as [(participant id, name)].

        A group has two at once, which is the case the panel has to name and
        count; a one-to-one thread has only the one person it could be.
        """
        if not thread.get("group"):
            return [("11|+14125550188", "Alex Peternelj")]
        return [("11|+14125550199", "Drew Lafferty"),
                ("12|+14127063247", "Mady")]

    def push_photos(self):
        """Send the photos in a second, the way the real daemon does."""
        time.sleep(2)
        specs = {spec["name"]: spec for spec in THREADS}
        for threads in self.threads_by_account.values():
            for thread in threads:
                self.push_photo(thread, specs.get(thread["name"], {}))

    def push_photo(self, thread, spec):
        """The thread's own photo, or the faces a group is drawn as."""
        if spec.get("avatar"):
            thread["avatarPath"] = avatar_file(thread["name"], spec["avatar"])
        elif spec.get("people"):
            thread["avatarPeople"] = [
                {"name": name, "avatarPath": avatar_file(name, colour) if colour else ""}
                for name, colour in spec["people"]]
        else:
            return
        self.write({"event": "conversation", "conversation": thread})


# The commands the daemon runs in the order asked. See isChange in
# gmessagesd/protocol.go.
CHANGES = {"send", "react", "delete", "markRead", "reauth"}


def answer(mock, request):
    response = mock.handle(request)
    if not response.get("ok"):
        mock.log(f"> refused: {response.get('error')}")
    mock.write(response)


def answer_in_order(mock, changes):
    while True:
        answer(mock, changes.get())


def main():
    if len(sys.argv) > 1 and sys.argv[1] not in ("serve", "dump"):
        print(f"mock-gmessagesd: unsupported command {sys.argv[1]!r}", file=sys.stderr)
        return 2
    mock = Mock()
    if len(sys.argv) > 1 and sys.argv[1] == "dump":
        print(json.dumps(mock.threads, indent=2))
        return 0

    mock.write({"event": "status", "status": mock.status()})
    threading.Thread(target=mock.push_photos, daemon=True).start()
    incoming_seconds = float(os.environ.get("MOCK_INCOMING_SECONDS", 0))
    if incoming_seconds > 0:
        threading.Thread(
            target=mock.push_incoming,
            args=(incoming_seconds, os.environ.get("MOCK_INCOMING_THREAD", "")),
            daemon=True).start()
    typing_seconds = float(os.environ.get("MOCK_TYPING_SECONDS", 0))
    if typing_seconds > 0:
        threading.Thread(
            target=mock.push_typing,
            args=(typing_seconds,
                  float(os.environ.get("MOCK_TYPING_HOLD_SECONDS", 4)),
                  os.environ.get("MOCK_TYPING_THREAD", ""),
                  os.environ.get("MOCK_TYPING_NEVER_STOPS", "") != "",
                  os.environ.get("MOCK_TYPING_UNNAMED", "") != ""),
            daemon=True).start()
    changes = queue.Queue()
    threading.Thread(target=answer_in_order, args=(mock, changes), daemon=True).start()
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            request = json.loads(line)
        except json.JSONDecodeError as error:
            mock.write({"id": 0, "ok": False, "error": f"bad request: {error}"})
            continue
        if request.get("cmd") in CHANGES:
            changes.put(request)
        else:
            threading.Thread(target=answer, args=(mock, request), daemon=True).start()
    return 0


if __name__ == "__main__":
    sys.exit(main())
