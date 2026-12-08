# Messages in the caelestia panel

A keyboard-driven messages panel, built the same way as the tasks board: an
external process holds the accounts open, and the QML panel is a view onto them.

One network, one daemon, one panel: Google Messages.

- `ign/gmessagesd/` -- Go daemon. Links `libgm` out of mautrix-gmessages, so it
  speaks the real Messages-web protocol.
- `ign/gmessagesd/store.go` -- the message database, an sqlite file the daemon
  writes through. Google can be asked for a thread whenever, so the store is a
  cache: it survives a restart and answers a read Google refuses.
- `services/Messages.qml` -- the pipe. Runs `gmessagesd serve` and turns each
  line it writes into a property.
- `modules/messages/` -- the panel. A full-height column against the right
  border, 560 px wide, in the place the notification sidebar uses; opening it
  puts the sidebar and the session menu away.

## Build

```sh
cd ~/shell/ign/gmessagesd
go build -o gmessagesd .
```

`services/Messages.qml` looks for the binary at that path. `GMESSAGESD_BIN`
overrides it.

## Pairing

Pairing is account-linked: the daemon signs in with the Google cookies your
browser already holds, then the phone confirms with an emoji. There is no QR
step and no 14-day expiry.

```sh
~/shell/ign/gmessagesd/gmessagesd login --authuser 5
```

An emoji is printed. Tap the matching one in Google Messages on the phone.

The cookies come out of the browser's own profile, so there is no devtools step.
It reads the `cookies.sqlite` of the default profile of a Firefox-family browser
-- Zen, Firefox, LibreWolf, Waterfox, native or flatpak -- using the `sqlite3`
command against a copy, since the browser holds the file open.

- `GMESSAGESD_COOKIE_DB` names a `cookies.sqlite` outright, for another browser
  or a profile that is not the default.
- `--paste` asks for them on stdin instead: a cURL command copied from devtools,
  a JSON object of cookies, or a bare `Cookie:` header value. The cookies that
  must be present are `SID`, `HSID`, `OSID`, `SSID`, `APISID` and `SAPISID`.

The session lands in `~/.local/state/gmessagesd/session.json`. It is a
credential: it is written `0600`, and anything that can read it can read and
send your texts.

### When Google rejects the session

The browser rotates `__Secure-1PSIDTS` roughly every ten minutes, and a rotated
cookie invalidates the copy the daemon saved, so a snapshot taken at connect is
stale within the hour and Google starts answering `SESSION_COOKIE_INVALID` /
`HTTP 401`.

**The daemon stays ahead of it.** A ticker reads the browser's cookie store once
a minute and takes a rotation as it happens -- one local sqlite read, no request
to Google, no reconnect, because libgm reads the cookies out of its session on
every request it makes. That is the mechanism that matters: the session is
replaced before Google ever rejects it.

    DBG Took the browser's rotated session cookies source=".../cookies.sqlite"

**And heals when one gets through anyway** -- a rotation made while the daemon
was down, or one landing between two ticks. Every command the panel sends, and
the long poll, retries once behind a fresh set of cookies:

    INF Reconnected with the browser's current cookies reason="a thread read
    was rejected"

Both need the browser to still be signed in to Google; nothing else. What is
left for a person to do:

| Situation                                          | What to run                        |
| -------------------------------------------------- | ---------------------------------- |
| The browser is signed in                           | nothing                            |
| The browser's cookies are stale too                | open a Google page, then `R`       |
| A running daemon is holding a session you replaced | `R` in the panel                   |
| Signed out of Google entirely                      | sign in, then `gmessagesd cookies` |

```sh
# new cookies, same pairing -- no emoji tap
~/shell/ign/gmessagesd/gmessagesd cookies
```

`r` in the panel picks the right recovery for what is wrong: a daemon that is
gone or unpaired is replaced, a rejected session is rebuilt, and anything else
is just a stale list. `R` rebuilds the session outright, which is the one that
reconnects even on cookies that have not changed -- the automatic heal refuses
that case on purpose, because cookies Google just rejected would only be
rejected again, but a person pressing retry is usually saying they have just
signed in.

The panel does not print Google's own rejection, which names an OAuth flow this
daemon does not use and a developer console that is not yours. It says "Google
signed this session out" and what to do about it.

### Multiple Google accounts

libgm upstream has no notion of a Google account index: it posts to
`/web/config` and `/SignInGaia` with no `authuser`, so it always reaches
whichever account the browser treats as the default. One cookie set covers every
signed-in account, so a phone paired to any other account is invisible and
pairing fails with "no devices found".

`third_party/mautrix-gmessages` is a patched copy of the library, wired in with
a `go mod replace`, that adds the index. See "The libgm fork" below.

Ask which account is which, with the same cookies:

```sh
~/shell/ign/gmessagesd/gmessagesd accounts
```

It lists every account the cookies reach and says which has a phone:

```
Accounts these cookies reach:

  0  work@example.com      no phone registered
  5  me@example.com        1 phone registered

Pair the account with a phone:

    gmessagesd login --authuser 5
```

Then pair that one:

```sh
~/shell/ign/gmessagesd/gmessagesd login --authuser 5
```

The index is saved with the session, so reconnects keep using it.

**The index can move.** It is the account's place in the browser's sign-in
order, not a property of the account. When Google signs the browser out of
every account and you sign back into fewer, or in a different order, the paired
account changes index. The saved one then reaches the wrong account, or none,
and every request answers `HTTP 401` even though the cookies are fine. The
pairing survives this. Run `gmessagesd accounts` to find the new index, stop
the daemon (a running one writes its old index back on the next cookie
rotation), set `auth_user` in `~/.local/state/gmessagesd/session.json` to it,
and press `r` in the panel.

### QR pairing

`gmessagesd login-qr` still works against Google's servers, and the web client
still serves a code, but Google is retiring the QR scanner in the phone app. It
is a fallback, not the path to plan on.

## The message store

`~/.local/state/gmessagesd/messages.db`, an sqlite file written through
`modernc.org/sqlite` -- pure Go, so `go build` still needs no C toolchain.

One `conversations` table and one `messages` table, both keyed by
`(account, id)`, so a second network could be added without either key changing.
A message's reactions are held as the wire JSON, because they are only ever read
and written whole. So is what describes its attachments (name, kind, mime, size,
width, height), and nothing about their files.

The files live in a third table, `attachments`, keyed by
`(account, message_id, idx)`: the media and thumbnail ids, their decryption
keys, the part id that asking for a full-size image needs, the file paths, and
when the file was first downloaded. Keyed by place rather than by media id,
because Google sends some attachments with no media id yet, and while it is
empty it is not unique. A message update fills in ids and keys that have arrived
and never takes a path or the download time away. A database from before the
table carries its recorded file paths over once, on open, as downloaded.

Opening the store also clears the file and download time of any attachment with
a thumbnail id and no media id. Before 2026-10-01 the daemon stored Google's
inline preview there as if it were the photo. The full file needs a media id,
so a path on such a row can only be that preview. Clearing it puts the photo
back to `pending`, and the next read fetches the thumbnail and asks for the
full size.

The store is where a thread's history comes from. Opening a thread draws the
store's newest page at once (`cached: true`), then asks Google for its newest
page and merges that in. A stored message reads back with every field Google's
copy has, `account` included. The panel diffs the two pages by content, and one
field short made every message differ, so the whole thread was rebuilt and
jumped on every open. Scrolling up to the oldest loaded message loads the
page above it, which the daemon walks out of the store and fills from Google
only where it has to. Nothing backfills every thread at startup; a thread is
paged in as far as someone scrolls.

The store cannot know what it missed while the daemon was off, so every message
row carries `gap_before`: 0 when the store can vouch that the next older row is
really the message before it, 1 when there may be messages in between. A Google
page sets it to 0 on all of its messages but the oldest, and on the message it
was fetched below. A push sets 1. A deletion moves the deleted row's 1 onto the
row after it. An empty page fetched below a message marks that message as the
start of the thread. The full rules are ADR-0001 in
`~/.scratch/TASK-messages-history-modes/`.

Reading older history walks back from the anchor while each step is vouched
for. At a gap the daemon asks Google for the page below it, stores that as a
run, and walks on. So history the store has only from pushes costs one Google
read per page the first time it is scrolled through, and none after. A Google
failure part way answers with what the walk had, `more: true`, and the error
in the reply's `error`; scrolling up again tries again. `more: false` is the
start of the thread, and the panel stops asking.

A message deleted on the phone is deleted from the store too. Google sends the
deletion as the message with status `MESSAGE_DELETED` and timestamp 0; older
daemons stored those, which sorted them to the start of their threads, so
opening the store purges them.

A rejected session still shows the last good list with the error line above it,
and a thread whose newest page Google refuses is answered from the store. For
attachments the store is the only copy of the keys, so the daemon never runs
without one. A database file that will not open gets an in-memory store
instead, and the daemon says so at startup:

    WRN No message store; threads will not survive a restart

On the wire, a `messages` command takes `before: {id, timestamp}` for the page
older than that message and `cached: true` for the store's newest page alone.
Every answer carries `more`.

### Starting over from Google

`./ign/clear-gmessages-cache.sh`, run from `~/shell`, stops the daemon with
SIGTERM, so it saves its cookies. Then it removes `messages.db` with its WAL
files and all of `~/.cache/gmessagesd` (photos and contact photos). It keeps
`session.json` and `contacts.vcf`, so there is no re-login. The next open of the
panel starts a daemon that reads the 50 newest threads from Google, and each
thread's newest page as it is opened. Older history comes back as it is
scrolled up to. `./ign/clear-gmessages-cache_test.sh` tests it against a fake
daemon in temporary XDG directories.

### Nothing waits on the phone it does not need

A read of the newest page goes to the phone. When the phone is slow that read
takes the whole 30 second `requestTimeout` and then falls back to the store
(`WRN Answering a thread from the store error="context deadline exceeded"`).
Until 2026-10-01 the daemon answered commands one at a time, so every command
behind such a read waited too: the next thread's store page, the list, older
pages. That was the "everything loads slowly" bug.

- Every command runs on its own goroutine, and the panel matches answers by
  id. The store page of a thread draws at once, whatever is still out.
- Changes (`send`, `react`, `delete`, `markRead`, `reauth`) run in order on one
  goroutine, so two texts sent back to back arrive in that order.
- `serve` answers before Google is connected (`startingUp` in `starting.go`).
  The status, the list and `cached: true` reads come from the store at once.
  Anything that needs Google waits for the connect attempt to end. Once the
  thread list has been read from Google, the daemon pushes `reload`, and the
  panel reads the fresh list. Each shell reload restarts the daemon, so this
  is the wait the user hit most often.
- A command that takes 2 seconds or more logs at info:
  `INF Answered a command slowly cmd=messages cached=false ok=true took=30.001s`.
  A slow `cached=true` line means the daemon is slow. A slow Google read means
  the phone is.
- The panel's spinner stays up until Google's page lands, which is still up to
  30 seconds on a slow phone. The cached page is already drawn under it.

## Checking it works before touching the shell

```sh
~/shell/ign/gmessagesd/gmessagesd dump | head -40
```

That connects, lists conversations and exits. If it prints threads, the panel
will work.

## Contact photos

The list draws a contact's photo when Google has one, and a monogram in the
colour Google gives the thread when it does not.

- Photos come from the same relay as everything else, one request per batch of
  contacts, and arrive after the thread list does -- so the list paints
  monograms first and swaps in photos a moment later.
- Only a saved contact has a photo to fetch. A bare number gets a monogram, and
  a thread named after a number gets a person icon, because a number has no
  initials.
- A group shows its own picture if the group has one.
- A group Google has no picture for is drawn as the people in it: up to three of
  their photos in the one circle. Two sit corner to corner, the second barely
  overlapping the first, the way the phone draws them; three sit edge to edge as
  a triangle. The ones with a photo go in first. A group where nobody has one
  keeps its single monogram, because initials in a circle half the size say less
  than the thread's own does.
- The thread's picture, pile or not, sits beside the name in the header while it
  is open.
- They are cached as files under `~/.cache/gmessagesd/avatars`, named after the
  bytes, so a contact who changes their picture gets a new file rather than a
  stale one. Deleting the directory costs one refetch.

### The rest of them, from a vCard export

Google relays a photo only for a contact the phone holds one for, which in
practice is a minority of threads. The photos in your Google Contacts fill in
the rest, from a file you export:

1. On contacts.google.com, export everything as vCard.
2. Save it as `~/.local/share/gmessagesd/contacts.vcf`.
3. Check what the daemon makes of it:

```sh
~/shell/ign/gmessagesd/gmessagesd contacts
# 53 contact photos read from /home/oh/.local/share/gmessagesd/contacts.vcf
```

The daemon reads the file once on the way up and matches a thread on the last
ten digits of its participant's number, so a card written without a country code
still matches. `GMESSAGESD_VCARD` names a file somewhere else. A missing file is
not an error -- the panel simply keeps the photos the relay gives it -- and a
photo the relay does have wins, being the one the phone shows.

Nothing about this is live: a contact whose picture you change is a re-export
away. It is also the only part of the panel that reads a file full of other
people's numbers, and it never leaves the machine.

## Keys

Nothing on the panel lists them: `?` in the thread list or in Normal mode,
`ctrl+/` while typing, or the `?` button in the header shows a sheet of every
key, and the next key puts it away again. The header line under the title is for
what has gone wrong (an error, a refused send, `d` waiting for its second press)
and is empty when nothing has.

In the thread list, which has no modes:

| Key       | Does                                |
| --------- | ----------------------------------- |
| `j` / `k` | move down / up                      |
| `g` / `G` | jump to the top / bottom            |
| `enter`   | open the thread                     |
| `r`       | re-read, or retry what went wrong   |
| `R`       | rebuild the session Google rejected |
| `?`       | the sheet of keys                   |
| `escape`  | close the panel                     |

A thread is always in one of two modes, the way vim is. It opens in Insert,
where the reply box has the keyboard and letters type. `escape` goes to Normal,
where the panel has the keyboard, one message is under the cursor, and letters
are commands. Nothing says which mode is up except the reply box: it draws
focused in Insert and unfocused in Normal.

The split exists because the old single mode let some letters act on a message
and others type. A message that started with `a` became a reply.

Insert:

| Key                     | Does                                     |
| ----------------------- | ---------------------------------------- |
| `enter`                 | send                                     |
| `shift+enter`           | a new line, and no send                  |
| `ctrl+v`                | paste, or attach the clipboard's picture |
| `ctrl+e`                | emoji picker, into the reply box         |
| `ctrl+o`                | attach a file by path                    |
| `ctrl+d` / `ctrl+u`     | scroll half a screen, no cursor          |
| `page down` / `page up` | scroll a whole screen, no cursor         |
| `ctrl+/`                | the sheet of keys                        |
| `escape`                | Normal, cursor on the newest message     |

`ctrl+j`, `ctrl+k` and `ctrl+b` do nothing in Insert. They were the old way
around a thread, and Qt binds `ctrl+k` in a text box to deleting the rest of the
line, so the panel swallows them.

Normal:

| Key                     | Does                                                     |
| ----------------------- | -------------------------------------------------------- |
| `j` / `k`, arrows       | move the cursor down / up                                |
| `g` / `G`               | the oldest loaded message / the newest                   |
| `ctrl+d` / `ctrl+u`     | half a screen, cursor along                              |
| `ctrl+f` / `ctrl+b`     | a whole screen, cursor along                             |
| `page down` / `page up` | the same                                                 |
| `y`                     | copy the text, or the attachment's path for a bare photo |
| `o`, `enter`            | open the attachment in whatever handles the file         |
| `e`                     | react to it                                              |
| `a`                     | reply to it, on an RCS thread, then Insert               |
| `d` `d`                 | delete it, on the phone as well                          |
| `i`                     | Insert                                                   |
| `r`                     | re-read the thread from Google                           |
| `R`                     | rebuild the session Google rejected                      |
| `q`                     | back to the list                                         |
| `escape`                | drop a reply being written, or else back to the list     |
| `?`                     | the sheet of keys                                        |

`g` is a single press, not `gg`, the same as in the list. Any key Normal does
not bind is swallowed, so a stray `z` does nothing and types nothing.

Older messages load on their own whenever the oldest loaded one comes into
view, by `k`, `ctrl+u`, `ctrl+b`, the wheel or a drag, and the view keeps its
place while the page goes in. `k` on the oldest loaded message waits for that
page and steps into it. `g` goes to the oldest loaded message. Arriving
there starts one load, as any scroll to the top does, and the view stays on that
message as the page goes in above it, so `g` never sets off a chain of loads. `r`
merges Google's newest page in and keeps the older pages already loaded.

### The reply box

It holds as many lines as are typed into it. `shift+enter` breaks a line and
`enter` sends, so a text written as three lines arrives as three lines. The box
grows a line at a time to six and scrolls after that, which is what makes a long
message readable before it goes rather than after.

What is typed is kept per thread and survives leaving: walk back to the list,
read another thread, close the panel from the border, and the half-written
message -- with its pasted picture and the message it was answering -- is still
there on the way back in. Drafts are held in the shell's own memory and nowhere
else, so they last as long as the shell runs; nothing unsent is written to disk.

### The message cursor

The cursor only exists in Normal. `escape` out of Insert puts it on the newest
message every time, rather than where it was last, because the newest is the one
next to the box that was just being typed into. A read-only thread has nothing
to type into, so it opens in Normal, and `i` or `a` there says "This thread
can't be replied to" in the header line.

Deleting takes `d` twice, and the header says so between the presses, because it
cannot be undone: the message goes from the phone too. Any other key takes the
first `d` back.

`ctrl+d` and `ctrl+u` scroll and bring the cursor with them, onto whichever
message is now at the edge they moved towards. A cursor left behind up the
history is what makes the next `j` jump the view back to it. The same keys in
Insert scroll the view alone, since Insert has no cursor.

The view holds the cursor by message id, not by position, so a message deleted
above it or a page loaded above it leaves it on the same message.

Pickers and the sheet of keys sit over a mode rather than being one. Closing a
picker gives the keyboard back to the mode that opened it, and reacting from
Normal leaves the cursor on the same message.

### Replies

`a` on the message under the cursor answers that message rather than adding to
the thread: a quote of it appears above the reply box, the thread goes to
Insert, what is typed next is sent as an answer to it, and the bubble that comes
back is drawn with the same quote above what it says. To drop the quote, press
`escape` twice (Insert to Normal, then the quote), or click the `x` on it.
Either leaves what has been typed alone.

RCS only. Google carries a reply on an RCS thread and nothing at all on an SMS
one, where the same send would arrive as an ordinary message with nothing to say
what it was about -- so `a` on an SMS thread says so in the header line instead
of sending one.

What comes back on the wire is the replied-to message's id and nothing else, so
the quote is drawn from the thread the panel is already holding. A reply to
something further back than the pages loaded so far is quoted as "an earlier
message" until scrolling up loads it.

### Reactions

`e` on the message under the cursor opens the emoji Google carries: `h` and `l`
or the arrows walk them, `1` to `9` reach the first nine outright, `enter`
sends, `escape` closes. The one this account already sent is ringed, and picking
it again takes it back.

The last cell, or `/`, opens the full emoji list to react with anything else.
Google carries that as a custom reaction: an RCS thread takes it, and an SMS
thread refuses it -- and says so in the header line, since that is Google's
answer rather than something the panel can know in advance.

Reactions on a message are drawn under its bubble, with a count when more than
one person sent the same one, and this account's own is filled in. Google
re-sends a message as its reactions change, so a reaction from the phone shows
up here without a refresh.

### Emoji

`ctrl+e` opens the picker over the reply box: type to narrow it by name -- every
word has to appear, so `cat face` works -- arrows or `tab` walk it, `enter`
inserts at the cursor, `escape` closes. The same picker, reached with `/` from
the reaction picker, reacts with what is picked instead of typing it.

The list is generated from Unicode's own names by `ign/gen-emoji-js.py` into
`modules/messages/emoji.js`; re-run that script rather than editing the file.

It keeps the first 120 matches rather than all of them, and searches 60 ms after
typing stops rather than on every key. Handing a `GridView` the whole list cost
100-170 ms per keystroke on the first two letters, because the array is
converted again each time; one search of 120 costs about 3 ms.

### Attachments

An incoming photo is drawn in its bubble. Everything else (a video, a file, a
photo too big to fetch unasked) is listed by name and size, and `o` on it, or a
click on its name, downloads the file and opens it. A click on a photo's name
downloads it and draws it.

Google does not always send a photo whole. The daemon follows the mautrix
bridge's order for each attachment: the full file if it has its id, else the
thumbnail plus a request to the phone for the full size, else bytes sent inline,
else nothing yet. Inline bytes count only when Google sent neither id. Beside a
thumbnail id they are a preview about 48x64 pixels and under 1 kB, and the
daemon ignores them. Each attachment reaches the panel with a `state`:

| State           | Drawn as                                               |
| --------------- | ------------------------------------------------------ |
| `ready`         | the photo                                              |
| `thumbnail`     | the thumbnail blurred, under a spinner, in the full photo's box |
| `pending`       | its name; a photo is being fetched                     |
| `waiting`       | "Waiting for attachment": Google has sent nothing yet  |
| `notDownloaded` | its name and "Not downloaded"                          |
| `failed`        | its name; the last download failed                     |

- The daemon fetches a photo up to 25 MB as its thread is read and as it is
  pushed, in every thread, because the panel draws it. Anything else waits for
  `o`, because until then nothing needs the file.
- The full image behind a thumbnail arrives as an update to the same message
  once the phone has uploaded it. The daemon downloads it then, and a `media`
  event swaps it in. The bubble keeps its size, because both are drawn at the
  size Google reported for the full photo.
- `o` or `enter` on a photo still at its thumbnail does not open the thumbnail.
  It fetches the attachment, which asks the phone for the full size, and the
  state line reads "Full image not received yet; opens when it lands". The
  viewer opens by itself when the full image's `media` event arrives, if the
  thread is still open. `y` copies nothing for a thumbnail, for the same reason.
- Files are cached under `~/.cache/gmessagesd/media`, named after their own
  bytes. The store remembers which file belongs to which attachment, so a
  restart downloads nothing again.
- Deleting the directory, or a file in it, does not start a download: a photo
  that was downloaded once and is gone reads "Not downloaded" until it is
  clicked or opened. Nothing caps the directory's size. It is cleared by hand.
- A HEIC photo, which is what an iPhone sends, is converted to JPEG with
  `heif-convert` beside the original, because Qt cannot decode HEIC. The bubble
  draws the JPEG, and `o` and `y` use the HEIC. A conversion that fails leaves
  the HEIC, which the bubble then names rather than drawing an empty box.
- Whether a file is HEIC is read from its bytes (an `ftyp` box with a HEIF
  brand), not from the mime type. An attachment declared `image/heic` can hold
  JPEG bytes. That one is saved as `.jpg` and drawn as it is.
- A failed download logs at warn with the message id, index, mime and error.
  libgm does not check the HTTP status, so a 404 shows up as "failed to decrypt
  media", which means Google does not have the file. A failure is held until
  the daemon restarts and not retried on every read.
- The daemon answers every read, `media` included, on its own goroutine, so a
  large download does not hold up the commands behind it.
- `ctrl+o` opens a path field above the reply box: type a file (`~` works),
  `enter` sends it. `ctrl+o` again puts it away.
- `ctrl+v` sends a picture that is on the clipboard rather than in a file: a
  screenshot, or an image copied out of a browser. It appears above the box as a
  thumbnail with an `x` to take it off again. A clipboard holding anything else
  is pasted as text, the way it always was.
- A file and words in the box at the same time are two messages, the file first
  and the words after it, rather than one bubble with the words under the
  picture as a caption. A reply sends its quote with the file, so the pair reads
  from the message it answers.

On the wire, a `media` command names the attachment by
`{conversation, message, index}` and answers with `path` and the whole `media`
in its new state. A download landing or failing is pushed as
`{event: "media", account, conversationId, messageId, index, media}` rather
than as the whole message again. The event is small, so a burst of them is less
likely to overflow the hub's 64-event buffer, and one that is dropped costs
nothing lasting: the next read of the thread describes the attachment from the
store.

A pasted picture is bytes on the clipboard with no file behind them, and Google
takes an attachment as a path, so it is written to
`~/.cache/caelestia/messages/` first. Each paste sweeps that directory of
anything older than a day, which is long enough for a draft left overnight.

## The pointer

Everything the keys reach, the pointer reaches too.

| Do this                 | For                                       |
| ----------------------- | ----------------------------------------- |
| click a row             | open that thread                          |
| click a bubble          | Normal, with the cursor on it             |
| click the reply box     | Insert                                    |
| hover a bubble          | shows the react button, nothing else      |
| the button beside it    | react to it                               |
| click a reaction chip   | send that reaction, or take your own back |
| the arrow in the header | back to the thread list                   |
| the `?` in the header   | the sheet of keys                         |
| wheel                   | scroll the list or the thread             |

Hover never moves the cursor. It used to, and the reply box growing with a long
draft slid the list up under a pointer that had not moved: a new bubble came up
under it, took the cursor, and the next letter typed became a command. The wheel
never moves the cursor either, in either mode.

The reaction button appears beside the bubble under the pointer, and beside the
one under the message cursor. It sits outside the bubble's column on purpose: a
button that appeared inside it would change that row's height under the pointer,
and a list delegate that changes height drags the whole view's geometry with it.
Reacting from the button opens the picker over whichever mode is up and leaves
the cursor where it was.

Deleting stays on the keyboard (`dd`), because it reaches the phone and cannot
be undone.

## Notifications

A text that arrives raises a desktop notification: the contact's name, what they
said, and their cached photo as the icon, with the sender's name in front of the
message in a group thread. It goes out through `notify-send`, so it is handled
by whatever notification service is running -- normally this shell -- and its
do-not-disturb and its history apply.

- The daemon is started with the shell rather than on the first open of the
  panel, so a text is announced whether or not the panel has ever been opened.
  That also means the one Messages-web session Google allows is held from login:
  `messages.google.com/web` stays signed out.
- A thread already on screen is not announced.
- Google re-sends a message as its reactions and its delivery status change; the
  service announces each message once.
- Anything older than five minutes is not announced, so a daemon that reconnects
  and re-reads a thread does not announce the history again.
- Clicking the notification does nothing yet: it carries no action.

## Typing

Somebody typing shows up in two places, and in neither of them is there anything
to press.

- **In the thread**, as the bubble their message is about to arrive in: three
  dots pulsing in a row, above the reply box. A group also names who, on the
  line the sender's name goes on in an incoming bubble.
- **In the thread list**, as the row's second line, in the accent colour where
  the snippet normally is. That is how a thread that is not open says anybody is
  typing in it.

Google names a typist by bare phone number, so the daemon matches that against
the thread's participants on the last ten digits, the same way the vCard photos
are matched. A number the thread does not list gets no name, and the panel says
"typing…" without one. Our own typing, which the phone reports back when the SIM
is a participant of the thread, is dropped.

The wording counts everyone typing, not just the ones with names, so two people
typing with one name between them reads "Ada and 1 other are typing…" rather
than claiming Ada is the only one at it.

### Why a notice lapses on a clock

The phone re-sends "started typing" every few seconds for as long as a person
keeps typing, and sends "stopped" when they finish. In practice the stop is the
part that goes missing: the phone often never sends it, and a daemon whose front
end has fallen behind drops pushes rather than blocking, so even one that was
sent can be lost.

So the panel does not wait to be told. Each notice stands for fifteen seconds
and each repeat pushes that out; a person who stops typing without saying so has
their indicator go down about fifteen seconds later. Fifteen is what the mautrix
bridge allows the same notice.

The split is deliberate: the daemon reports what Google said, and the panel is
what expires it. Only the panel has a clock ticking with no events arriving, and
it would need the guard regardless of what the daemon did.

Sending our own typing is not wired up. `libgm` carries it, so it is a small
addition, but nothing here tells the other side you are writing.

## Working on the panel without a Google account

`ign/mock-gmessagesd.py` speaks the same protocol with canned threads, so the
QML can be exercised with no pairing -- and with no risk of texting a real
person, since its `send` echoes the message back and stops there.

```sh
pkill -f "^qs -p $HOME/shell"
CAELESTIA_LIB_DIR="$HOME/shell/build/lib" \
  QML2_IMPORT_PATH="$HOME/shell/build/qml" \
  GMESSAGESD_BIN="$HOME/shell/ign/mock-gmessagesd.py" \
  systemd-cat -t caelestia-shell -- qs -p "$HOME/shell" -n &
```

Its canned data covers the awkward cases on purpose: a thread named after a
phone number, a group with its own picture, one drawn as a pile of three of its
people and one as a pile of two, a read-only thread, an unread thread, a message
long enough to wrap, a snippet with newlines in it, an attachment in every
state (a thumbnail whose full image lands after `MOCK_FULL_IMAGE_SECONDS`,
3 by default; a pending photo that a fetch turns into a thumbnail, whose full
image lands the same number of seconds after that; one Google has not sent; one cleared from the cache; one that
failed; a HEIC drawn from its JPEG; a file Qt cannot decode), a video, a file,
reactions including one of this account's
own, a failed send, photos that arrive after the list, and a thread whose
messages fail to load. It logs every command it is asked for on stderr, which
the panel forwards to its own log, so a key that appears to do nothing can be
told apart from a command that was refused.

`MOCK_GOOGLE_SECONDS` sets how long a read of a thread's newest page takes, 0.6
seconds by default. Set it to 15 to play a slow phone. The mock answers in the
same lanes as the daemon: each command on its own thread, changes in order.

The panel takes the keyboard, so `wtype` drives it and `grim` reads the result:

```sh
qs -p ~/shell ipc call drawers toggle messages
wtype -k Return                 # open the thread under the cursor
wtype -k Escape -k q            # Normal, then back to the list
wtype -M shift g -m shift       # G: wtype sends no shift for a bare "G"
grim -o DP-7 /tmp/panel.png
```

`ign/wl-click/` is the pointer half of that: a small wlr-virtual-pointer client
that clicks, moves or scrolls at a point on one named compositor, so the mouse
paths can be driven without a stray click landing in whatever the user is doing.

```sh
cd ~/shell/ign/wl-click && gcc -O2 -o wl-click wl-click.c \
    wlr-virtual-pointer-unstable-v1-protocol.c $(pkg-config --cflags --libs wayland-client)

WAYLAND_DISPLAY=wayland-2 ./wl-click 700 600 1920 1080          # left click
WAYLAND_DISPLAY=wayland-2 ./wl-click 700 600 1920 1080 move     # hover only
WAYLAND_DISPLAY=wayland-2 ./wl-click 700 600 1920 1080 wheel -3 # scroll up
```

The width and height are the compositor's own: a virtual pointer's absolute
motion is a fraction of the output rather than a pixel count.

`MOCK_TYPING_SECONDS` has somebody type. It is the quiet gap before each bout
rather than the period of one, so a bout comes round every
`MOCK_TYPING_SECONDS` + `MOCK_TYPING_HOLD_SECONDS`, and they keep typing for the
hold (4 seconds by default) before stopping. A hold longer than five seconds
re-sends the start on the way through, the way the phone does it. Nothing the
panel asks for produces a typing notice, so this is the only way to reach the
indicator.

- `MOCK_TYPING_THREAD` pins every notice to one thread id, the way
  `MOCK_INCOMING_THREAD` does. Which thread is open decides what is exercised:
  the bubble above the reply box, or the row in the list.
- The group thread has two people typing at once, which is the case the panel
  has to name and count. `MOCK_TYPING_UNNAMED` blanks the second name, which is
  the mixed case: the wording then has to count somebody it cannot name.
- `MOCK_TYPING_NEVER_STOPS` sends one start and then goes quiet, which is the
  phone dropping off mid-sentence. Watch the indicator lapse on its own about
  fifteen seconds in.
- An unprompted message types for a moment before it lands, so the indicator
  giving way to the bubble is exercised too.

Set `MOCK_INCOMING_SECONDS` to be texted unprompted on that interval, which is
the only way to exercise the unread mark and the notification -- nothing the
panel asks for produces an incoming message. Those arrivals walk the thread
list; set `MOCK_INCOMING_THREAD` to a thread id, `conv-0` for the first, to have
every one of them land in that thread instead. Which one is open decides what is
being exercised: a message arriving in the thread on screen repaints the thread
view, and one arriving anywhere else raises a notification.

## Opening it

`SUPER + M`, bound in `~/.config/hypr/bindings.lua` next to the tasks bind. It
used to toggle the msgpad scratchpad, which this panel replaces; that binding
and its special workspace are gone. `SUPER + SHIFT + M` still opens the Google
Messages webapp.

The panel is a drawer, so the IPC reaches it too:

```sh
qs -p ~/shell ipc call drawers toggle messages
```

A shell that was already running when these files landed has not loaded them.
Restart it:

```sh
pkill -f "^qs -p /home/oh/shell" && ~/.local/bin/caelestia-shell-omarchy
```

## The libgm fork

`third_party/mautrix-gmessages` is upstream `main` at `cdbe4a46c3`
(2026-11-23, after v0.2611.0; see its `UPSTREAM-VERSION`) with these local
changes, each marked `LOCAL PATCH (gmessagesd)`:

- `pkg/libgm/client.go`: an `AuthUser` field on `AuthData`, persisted with the
  session, and the `X-Goog-AuthUser` header it sets on every authenticated
  request. Index 0 sends no header, so single-account traffic is byte-identical
  to upstream. `CopyForRepair` carries it over, so a re-pair stays on the same
  account.
- `pkg/libgm/pair_google.go`: `CountPairedDevices`, which asks how many phones
  the account has without starting a pairing session. That is what `accounts`
  probes each index with. It is built on upstream's own
  `getGaiaPrimaryDevices`, so the device lookup is no longer patched.

To move to a newer upstream, replay the patch rather than copying over it:
clone upstream, branch from the commit in `UPSTREAM-VERSION`, copy the two
patched files on top and commit, `git rebase` onto the new upstream, resolve,
then `git archive` the result over the directory. Update `UPSTREAM-VERSION`,
then `go mod tidy`, `go build -o gmessagesd .` and `go test -race ./...`.

Two upstream changes in the 2026-11 rebase that the daemon had to follow:

- `NewClient` takes the HTTP settings. `newClient` in `session.go` passes the
  timeouts libgm used to hard-code.
- `AuthData.MarshalJSON` takes the cookie read lock itself, so `saveSession`
  no longer does.

Pairing with `login` fails with `unknown error pairing: 3/CLIENT_ATTESTATION_MISSING`
when the phone runs a Google Messages beta build, which demands an attestation
libgm cannot produce
([mautrix/gmessages#91](https://github.com/mautrix/gmessages/issues/91)). The
fix is on the phone: leave the beta and install the stable app. An existing
pairing keeps working either way.

## What this cannot do

- The phone has to be online. The protocol relays through it, exactly as the web
  client does.
- Google allows one Messages-web session at a time, so running this signs out
  `messages.google.com/web` in the browser, and opening it there signs this out.
- Sending a file is by typing its path (`ctrl+o`), or by pasting a picture
  (`ctrl+v`); there is no file picker and no drag and drop.
- One file per message, whichever way it was attached, because that is what the
  send carries.
- A reaction outside Google's eleven goes out as a custom reaction, which an SMS
  thread refuses. Nothing here can tell in advance; Google's answer arrives in
  the header line.
- A notification carries no action, so clicking it does not open the thread.
- Nothing tells the other side that you are typing. The indicator is one way.
- The protocol is reverse-engineered. It breaks when Google changes it, and the
  fix is a newer `mautrix-gmessages`, rebased in the way "The libgm fork"
  describes. `go get -u` does nothing while the `replace` is in `go.mod`.
- Cookies rotate, and the daemon can only follow them while the browser stays
  signed in to Google. Signed out there, it is `gmessagesd cookies` (or `login`)
  again.
- Google allows one Messages-web session per account, so leaving
  `messages.google.com/web` open in a tab evicts the daemon over and over.

## Read receipts

An outgoing bubble carries a tick beside its time: one for delivered, two in the
accent colour for read. A message the network says nothing about shows the time
alone, which on Google is most SMS.

| Delivered            | Read                                                                           |
| -------------------- | ------------------------------------------------------------------------------ |
| `OUTGOING_DELIVERED` | `OUTGOING_DISPLAYED`, RCS only, and only when the recipient leaves receipts on |

Outbound marking already worked and still does: opening a thread sends
`markRead`.

## Unpairing

```sh
~/shell/ign/gmessagesd/gmessagesd unpair
```

Revokes the pairing with Google and deletes the local session.
