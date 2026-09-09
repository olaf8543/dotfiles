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

### QR pairing

`gmessagesd login-qr` still works against Google's servers, and the web client
still serves a code, but Google is retiring the QR scanner in the phone app. It
is a fallback, not the path to plan on.

## The message store

`~/.local/state/gmessagesd/messages.db`, an sqlite file written through
`modernc.org/sqlite` -- pure Go, so `go build` still needs no C toolchain.

One `conversations` table and one `messages` table, both keyed by
`(account, id)`, so a second network could be added without either key changing.
A message's attachments and reactions are held as the wire JSON, because they
are only ever read and written whole.

Google is read wire-first, so the store is a cache: it survives a restart and
answers a 401. A rejected session shows the last good list with the error line
above it, rather than an empty panel and an error line. The daemon still runs
without the store -- Google works entirely from the wire -- and says so at
startup:

    WRN No message store; threads will not survive a restart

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
- The thread's own photo sits beside the name in the header while it is open.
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

Nothing on the panel lists them: `?` in the thread list, `ctrl+/` in a thread,
or the `?` button in the header shows a sheet of every key, and the next key
puts it away again. The header line under the title is for what has gone wrong
-- an error, a refused send, `d` waiting for its second press -- and is empty
when nothing has.

In the thread list:

| Key       | Does                                |
| --------- | ----------------------------------- |
| `j` / `k` | move down / up                      |
| `g` / `G` | jump to the top / bottom            |
| `enter`   | open the thread                     |
| `r`       | re-read, or retry what went wrong   |
| `R`       | rebuild the session Google rejected |
| `?`       | the sheet of keys                   |
| `escape`  | close the panel                     |

In a thread the reply box has the keyboard, so plain letters type:

| Key                     | Does                                        |
| ----------------------- | ------------------------------------------- |
| `enter`                 | send                                        |
| `ctrl+b`                | back to the list                            |
| `ctrl+j` / `ctrl+k`     | move the message cursor down / up           |
| `ctrl+d` / `ctrl+u`     | half a screen down / up, cursor along       |
| `page down` / `page up` | a whole screen, cursor along                |
| `ctrl+e`                | emoji picker                                |
| `ctrl+o`                | attach a file by path                       |
| `ctrl+/`                | the sheet of keys                           |
| `escape`                | drop the reply, then the cursor, then close |

### The message cursor

`ctrl+j` and `ctrl+k` put a cursor on one message -- the first press starts at
the newest -- and the bubble under it is outlined. While it is somewhere, these
plain keys act on that message instead of typing:

| Key      | Does                                                     |
| -------- | -------------------------------------------------------- |
| `y`      | copy the text, or the attachment's path for a bare photo |
| `o`      | open the attachment in whatever handles the file         |
| `enter`  | the same, but only while the reply box is empty          |
| `e`      | react to it                                              |
| `a`      | reply to it, on an RCS thread                            |
| `d` `d`  | delete it, on the phone as well                          |
| `escape` | take the cursor off                                      |

Anything else you type takes the cursor off and lands in the reply box, so there
is no mode to get stuck in.

Deleting takes `d` twice, and the header says so between the presses, because it
cannot be undone: the message goes from the phone too.

`ctrl+d` and `ctrl+u` scroll and bring the cursor with them, onto whichever
message is now at the edge they moved towards -- a cursor left behind up the
history is what makes the next `ctrl+j` jump the view back to it.

### Replies

`a` on the message under the cursor answers that message rather than adding to
the thread: a quote of it appears above the reply box, what is typed next is
sent as an answer to it, and the bubble that comes back is drawn with the same
quote above what it says. `escape` or the `x` on the quote drops it and leaves
what has been typed alone.

RCS only. Google carries a reply on an RCS thread and nothing at all on an SMS
one, where the same send would arrive as an ordinary message with nothing to say
what it was about -- so `a` on an SMS thread says so in the header line instead
of sending one.

What comes back on the wire is the replied-to message's id and nothing else, so
the quote is drawn from the thread the panel is already holding. A reply to
something further back than the hundred messages it fetched is quoted as "an
earlier message".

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

An incoming photo is drawn in its bubble. Everything else -- a video, a file, or
a photo too big to fetch unasked -- is listed by name and size, and `o` on it
downloads the file and opens it.

- The daemon fetches a photo as its thread is read, up to 25 MB, because the
  panel draws it. Anything else waits for `o`, because until then nothing needs
  the file.
- Files are cached under `~/.cache/gmessagesd/media`, named after their own
  bytes. Deleting the directory costs one download.
- `ctrl+o` opens a path field above the reply box: type a file (`~` works),
  `enter` sends it, with whatever is in the reply box as its caption. `ctrl+o`
  again puts it away.

## The pointer

Everything the keys reach, the pointer reaches too.

| Do this                 | For                                       |
| ----------------------- | ----------------------------------------- |
| click a row             | open that thread                          |
| hover a bubble          | put the message cursor on it              |
| click a bubble          | the same                                  |
| the button beside it    | react to it                               |
| click a reaction chip   | send that reaction, or take your own back |
| the arrow in the header | back to the thread list                   |
| the `?` in the header   | the sheet of keys                         |
| wheel                   | scroll the list or the thread             |

The reaction button appears beside the bubble under the pointer, and beside the
one under the message cursor. It sits outside the bubble's column on purpose: a
button that appeared inside it would change that row's height under the pointer,
and a list delegate that changes height drags the whole view's geometry with it.

Hovering a bubble is what puts the message cursor on it, so the keys that act on
a message -- `a`, `y`, `o`, `e` -- act on whichever one the pointer is over.
Typing takes the cursor off again, and only the pointer arriving on a bubble
puts it back, so a letter typed with the pointer sitting still goes into the
reply box.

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
phone number, a group, a read-only thread, an unread thread, a message long
enough to wrap, a snippet with newlines in it, a photo already downloaded, a
photo that is not, a video, a file, reactions including one of this account's
own, a failed send, photos that arrive after the list, and a thread whose
messages fail to load. It logs every command it is asked for on stderr, which
the panel forwards to its own log, so a key that appears to do nothing can be
told apart from a command that was refused.

The panel takes the keyboard, so `wtype` drives it and `grim` reads the result:

```sh
qs -p ~/shell ipc call drawers toggle messages
wtype -k Return                 # open the thread under the cursor
wtype -M ctrl -k b -m ctrl      # back to the list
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

`third_party/mautrix-gmessages` is upstream v0.2608.0 (see its
`UPSTREAM-VERSION`) with three local changes, each marked
`LOCAL PATCH (gmessagesd)`:

- `pkg/libgm/client.go`: an `AuthUser` field on `AuthData`, persisted with the
  session, and the `X-Goog-AuthUser` header it sets on every authenticated
  request. Index 0 sends no header, so single-account traffic is byte-identical
  to upstream.
- `pkg/libgm/pair_google.go`: the device lookup lifted out of `StartGaiaPairing`
  into `findPrimaryDevices`, unchanged.
- `pkg/libgm/pair_google.go`: `CountPairedDevices`, which asks the same question
  without starting a pairing session. That is what `accounts` probes each index
  with.

To move to a newer upstream: copy the new version over the directory, reapply
the three patches (grep for `LOCAL PATCH`), update `UPSTREAM-VERSION`, rebuild.

## What this cannot do

- The phone has to be online. The protocol relays through it, exactly as the web
  client does.
- Google allows one Messages-web session at a time, so running this signs out
  `messages.google.com/web` in the browser, and opening it there signs this out.
- Sending a file is by typing its path (`ctrl+o`); there is no file picker and
  no drag and drop.
- A reaction outside Google's eleven goes out as a custom reaction, which an SMS
  thread refuses. Nothing here can tell in advance; Google's answer arrives in
  the header line.
- A notification carries no action, so clicking it does not open the thread.
- Nothing tells the other side that you are typing. The indicator is one way.
- The protocol is reverse-engineered. It breaks when Google changes it, and the
  fix is a newer `mautrix-gmessages`: `go get -u go.mau.fi/mautrix-gmessages`
  then rebuild.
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
