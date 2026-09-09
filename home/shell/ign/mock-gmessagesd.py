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
own, a failed send, a thread whose messages fail to load, and photos that
arrive after the list does.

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
"""

import json
import os
import subprocess
import sys
import tempfile
import threading
import time

AVATAR_DIR = os.path.join(tempfile.gettempdir(), "mock-gmessagesd-avatars")
MEDIA_DIR = os.path.join(tempfile.gettempdir(), "mock-gmessagesd-media")

# Threads the panel lists. `avatar` is a colour to draw a fake photo in, or
# None for a thread that has no photo and gets a monogram.
THREADS = [
    {"name": "Alex Peternelj", "snippet": "Yes that's true and people will buy it because they're so obsessed by the idea", "unread": True, "avatar": "#4a6fa5"},
    {"name": "+14127063247, +14127237135, Andy, Dad, Drew Lafferty, Mady, Mom, Ross", "snippet": "\N{THUMBS UP SIGN} to “Is everyone OK with me moving draft to 8pm”", "group": True, "avatar": "#8a5a44"},
    {"name": "Izzy Granger", "snippet": "Yes agree", "avatar": None},
    # A snippet Google sent as several parts, which the panel has to keep to
    # one line or it paints over the row below it.
    {"name": "Biz Gombert", "snippet": "Potential dates for the next PittStop meeting :\nThurs, 9/17 at 7:30 (this is our first choice date right now, in-person or virtual)\nThurs, 9/24 at 7:30 (back-up date, in-person or virtual)", "avatar": None},
    {"name": "+14125550188", "snippet": "Your package was delivered.", "readOnly": True, "avatar": None},
    {"name": "Lori Smith", "snippet": "Thanks Owen!", "pinned": True, "avatar": "#3f7d5a"},
    {"name": "Doug Bae", "snippet": "Sounds good to me, see you there", "avatar": None, "colour": "#b3261e"},
    {"name": "Art Pugachev", "snippet": "\N{SLIGHTLY SMILING FACE} to “Tyty ty”", "avatar": "#5d4a8a"},
    {"name": "Jamie Pearson", "snippet": "Loved an image", "avatar": None},
    {"name": "Broken Thread", "snippet": "this one fails to load", "avatar": None},
]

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

# One canned thread, oldest first. `media` entries without a `path` are the
# ones the panel has to ask for with the media command, the way the real daemon
# leaves anything that is not a small image.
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
    a small text file, which is enough for the panel to hand to xdg-open.
    """
    os.makedirs(MEDIA_DIR, exist_ok=True)
    name = spec.get("name", media_id)
    path = os.path.join(MEDIA_DIR, f"{media_id}-{name}")
    if os.path.exists(path):
        return path
    if spec["kind"] == "image":
        size = f"{spec.get('width', 800)}x{spec.get('height', 600)}"
        draw_image(path, spec.get("photo", "#4a6fa5"), size, name)
    else:
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(f"mock attachment: {name}\n")
    return path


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

    A photo the real daemon would have fetched with the thread arrives with a
    path; everything else arrives without one, so the panel lists it by name
    until someone opens it.
    """
    media = []
    for index, spec in enumerate(entry.get("media", [])):
        media_id = f"{message_id}-media-{index}"
        media.append({
            "id": media_id,
            "path": "" if entry.get("pending") else media_file(media_id, spec),
            "name": spec.get("name", ""),
            "kind": spec["kind"],
            "mime": spec.get("mime", ""),
            "width": spec.get("width", 0),
            "height": spec.get("height", 0),
            "size": spec.get("size", 0),
        })
    return media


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
        # Whether Google has rejected the session, which is what MOCK_REJECT_SESSION
        # starts in and what a reauth clears.
        self.rejected = bool(os.environ.get("MOCK_REJECT_SESSION"))
        self.lock = threading.Lock()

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
        if conversation_id not in self.messages:
            self.messages[conversation_id] = build_messages(conversation_id, self.now, account)
            self.remember_media_specs(conversation_id)
        return self.messages[conversation_id]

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
            # A real fetch is a round trip through the phone, so it is worth
            # seeing the panel's loading state.
            time.sleep(0.6)
            return {"id": request_id, "ok": True,
                    "messages": self.thread_messages(conversation, account)}
        if command == "send":
            self.echo_sent(request.get("conversation", ""), request.get("text", ""),
                           request.get("path", ""), request.get("reply", ""))
            return {"id": request_id, "ok": True}
        if command == "react":
            return self.apply_reaction(request_id, request)
        if command == "delete":
            return self.delete_message(request_id, request.get("message", ""))
        if command == "media":
            return self.download_media(request_id, request.get("media", ""))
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

    def download_media(self, request_id, media_id):
        """Draw the file for an attachment the panel asked to open."""
        spec = self.media_specs.get(media_id)
        if spec is None:
            return {"id": request_id, "ok": False,
                    "error": f"no attachment known for media {media_id!r}"}
        # A download is a round trip through the phone, so the panel should be
        # seen coping with one that takes a moment.
        time.sleep(0.8)
        path = media_file(media_id, spec)
        message = self.find_message(media_id.rsplit("-media-", 1)[0])
        if message is not None:
            for media in message["media"]:
                if media["id"] == media_id:
                    media["path"] = path
            self.write({"event": "message", "message": message})
        return {"id": request_id, "ok": True, "path": path}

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
        media = []
        if attachment_path:
            media.append({
                "id": f"{conversation_id}-sent-media-{int(time.time() * 1000)}",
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
            "id": f"{conversation_id}-sent-{int(time.time() * 1000)}",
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
        colours = {spec["name"]: spec["avatar"] for spec in THREADS}
        for threads in self.threads_by_account.values():
            for thread in threads:
                self.push_photo(thread, colours.get(thread["name"]))

    def push_photo(self, thread, colour):
        if not colour:
            return
        thread["avatarPath"] = avatar_file(thread["name"], colour)
        self.write({"event": "conversation", "conversation": thread})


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
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            request = json.loads(line)
        except json.JSONDecodeError as error:
            mock.write({"id": 0, "ok": False, "error": f"bad request: {error}"})
            continue
        response = mock.handle(request)
        if not response.get("ok"):
            mock.log(f"> refused: {response.get('error')}")
        mock.write(response)
    return 0


if __name__ == "__main__":
    sys.exit(main())
