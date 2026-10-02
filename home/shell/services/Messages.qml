pragma Singleton

import "../utils/MessagesTyping.js" as MessagesTyping
import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.services

// Google Messages, held open by `gmessagesd serve`.
//
// The protocol talk -- pairing, the long poll, the send payload -- lives in
// gmessagesd. This service is the pipe: it keeps one process alive for the
// shell's lifetime, so opening the panel costs no request, and turns each line
// that process writes into a property the panel binds to.
//
// Keep in sync with the wire types in ign/gmessagesd/wire.go: the commands
// sent and the fields read below are the ones it declares.
Singleton {
    id: root

    // Where `go build` in ign/gmessagesd puts it. Named outright rather than
    // left to PATH, the way the tasks board names gtasks. GMESSAGESD_BIN
    // overrides, for a build kept somewhere else.
    readonly property string binary: Quickshell.env("GMESSAGESD_BIN") || `${Quickshell.env("HOME")}/shell/ign/gmessagesd/gmessagesd`

    // How many threads the list holds, and how far back a thread is read.
    readonly property int conversationCount: GlobalConfig.omarchy.messages.conversationCount
    readonly property int messageCount: GlobalConfig.omarchy.messages.messageCount

    // The networks the daemon carries, which is Google alone. Shape:
    // [{name, label, icon, status}], e.g. {name: "google", label: "Google",
    // icon: "sms", status: {...}}. Kept as a list because the daemon answers
    // with one, and it is what says which network the panel opens on.
    property var accounts: []

    // The network whose list is on screen, which every command is sent for.
    property string account: "google"

    // Each network's thread list, keyed by account name. Shape:
    // {"google": [{account, id, name, snippet, timestamp, unread, pinned,
    //   group, readOnly, kind, latestMessageId, avatarPath, avatarColour,
    //   avatarPeople}]}
    // `timestamp` is milliseconds since the epoch, `kind` is the network's own
    // thread type -- "SMS" or "RCS" on Google -- and
    // `avatarPath` is a cached contact photo that arrives after the list does,
    // as an updated conversation event. `avatarPeople` is [{name, avatarPath}]
    // for a group Google has no picture of, which the panel draws as a pile of
    // the people in it.
    //
    // Held per account rather than in one list because a thread is keyed by
    // (account, id): nothing stops two networks from naming a thread the same.
    property var conversationsByAccount: ({})

    // Why each network has no thread list, keyed by account name, for the
    // panel to show in place of one. Per account for the same reason the lists
    // are: a network that will not connect must not blank another one.
    property var failureByAccount: ({})

    // The open network's own list.
    readonly property var conversations: conversationsByAccount[account] ?? []

    // Who is typing, keyed by account, then by thread, then by the participant
    // the daemon named. Shape:
    // {"google": {"7|abc": {"11|+14125550188": {name: "Ada", until: 1757280000000}}}}
    // `until` is when that notice lapses, in milliseconds since the epoch.
    //
    // The shape and the wording built from it live in utils/MessagesTyping.js,
    // so both can be tested; this holds the map and the clock.
    property var typingByAccount: ({})

    // How long one typing notice stands for without another arriving.
    //
    // It has to lapse on a clock here rather than on Google's word, for two
    // reasons: the phone often never sends its stop at all, and the daemon
    // drops pushes to a front end that has fallen behind, so even a stop that
    // was sent can be lost. Fifteen seconds is what the mautrix bridge allows
    // the same notice.
    readonly property int typingWindowMillis: 15 * 1000

    // How many threads have somebody typing in them, which is what the lapse
    // timer runs on: nothing walks this map on a timer while it is empty.
    readonly property int typingThreadCount: MessagesTyping.threadCount(typingByAccount)

    // The thread the panel is reading, or "" for the list. Always a thread of
    // the open account, because leaving the list is what opens one.
    property string openConversationId: ""

    // The open thread's messages, oldest first. Shape:
    // [{id, conversationId, text, timestamp, outgoing, sender, status,
    //   replyTo, media, reactions}]
    // `replyTo` is the id of the message this one answers, "" for one that
    // answers nothing. Google sends the id alone, so the quote a bubble draws
    // comes from this list.
    // `media` is [{id, state, path, original, name, kind, mime, width, height,
    // size}], where `kind` is "image", "video", "audio" or "file". `state` is
    // what the daemon has of the file: "ready", "thumbnail", "pending",
    // "waiting", "notDownloaded" or "failed" (see Media.State in
    // ign/gmessagesd/wire.go). `path` is the file to draw, the thumbnail in
    // state "thumbnail", and "" while there is none; `original` is the file as
    // Google sent it when `path` is a conversion of it. An image's file comes
    // with the thread or soon after, as a media event; anything else when
    // `fetchMedia` asks. `reactions` is [{emoji, count, mine}].
    property var messages: []

    // Media events for the open thread that arrived before the message they
    // are about, which a download that lands while the thread is still being
    // read does. Played back once the read lands. Shape: [event].
    //
    // Mutated in place: nothing binds to it.
    property var unplacedMedia: []

    // An attachment `o` asked to open while only its thumbnail had come. The
    // viewer would show the preview blown up, so it opens once the media
    // event with the full image lands, if the thread is still open. Shape:
    // {messageId, index}, or null.
    property var awaitedOpen: null

    // True while the open thread's messages are still being fetched.
    property bool loadingMessages: false

    // True while the open thread shows the store's newest page and Google's
    // has not landed yet. That first paint is the newest messages the store
    // holds, gaps and all, so nothing is paged back from it: Google's newest
    // page replaces it, and paging starts from there.
    property bool previewing: false

    // True while a page older than the oldest loaded message is on its way.
    property bool loadingOlder: false

    // Whether the open thread has messages older than the oldest loaded one.
    // False once a page has reached the start of the thread.
    property bool hasOlder: false

    // What has been typed into a thread and not sent, keyed by thread id.
    // Shape: {"7|abc": {text, attachment, replyTo}}.
    //
    // Leaving a thread destroys the reply box, and so does closing the panel,
    // so a half-written message has to be kept somewhere that outlives both.
    // Here and no further: an unsent text is not worth leaving in a file on
    // disk, so drafts last as long as the shell runs and no longer.
    //
    // Mutated in place rather than reassigned, the way `announcedIds` is:
    // nothing binds to it, and the reply box reads it as it loads.
    property var draftsById: ({})

    // What the daemon says about each network, keyed by account name. Shape:
    // {"google": {account, paired, connected, phoneResponding, error}}
    property var statusByAccount: ({})

    // The open network's own health, with the shape a never-answered account
    // still has to have for the panel's bindings to read it.
    readonly property var status: statusByAccount[account] ?? ({
            account: account,
            paired: false,
            connected: false,
            phoneResponding: false,
            error: ""
        })

    // Why the open network has no thread list, for the panel to show in place
    // of one.
    readonly property string failure: failureByAccount[account] ?? ""

    // What went wrong in the open thread: why it has no messages, or why the
    // last send, reaction, deletion or download did not take. Each of those
    // clears it before trying, so it always describes the latest attempt.
    //
    // Kept apart from `failure` because the thread and the list are different
    // views, and a thread that fails to load must not leave the list showing
    // an error it has recovered from.
    property string threadFailure: ""

    // A thread list has arrived, so the panel has something to paint.
    property bool ready: false

    // A thread a notification click asked for before the daemon was up. The
    // read would have been dropped and left the panel spinning, so it waits
    // here for `ready` instead.
    property string requestedConversationId: ""

    readonly property bool running: proc.running

    // The thread the panel is reading, or null while the list is up.
    readonly property var currentConversation: conversations.find(conv => conv.id === root.openConversationId) ?? null

    // Pending replies, keyed by the request id they will echo. Each entry is
    // the function to call with the Response object.
    property var pending: ({})
    property int nextRequestId: 1

    // Set while the daemon is being replaced, so the new one starts as soon as
    // the old one is gone.
    property bool restarting: false

    // Set while a retry is in flight, so the panel says so rather than looking
    // as though the key did nothing. A retry rebuilds the connection, which is
    // several seconds of round trips to Google.
    property bool reauthing: false

    // Set while a re-read is in flight, for the same reason and with one extra
    // problem: a refresh often answers in single-digit milliseconds, so
    // showing it honestly would be a flicker nobody can read. It is therefore
    // held up for `busyFloorMillis` whether the reply needs that long or not.
    property bool refreshing: false

    // Whether the re-read is still waiting on its reply, as opposed to waiting
    // out the floor below.
    property bool refreshPending: false

    // How long a refresh indicator stays up at minimum. Long enough to read as
    // an event, short enough not to feel like the panel is slow.
    readonly property int busyFloorMillis: 450

    // Whether anything the panel started is still going, for the one indicator
    // that stands for all of it.
    readonly property bool working: refreshing || reauthing || restarting

    // The messages already announced, as {message id => true}. Google
    // re-sends a message as its reactions and its delivery status change, and
    // none of those repeats is a new text. It grows by one entry per
    // announcement for as long as the shell runs, which is a handful of keys.
    property var announcedIds: ({})

    // How old a message may be and still be worth announcing. A daemon that
    // reconnects republishes the thread it has just read, and none of that is
    // news.
    readonly property int announceWindowMillis: 5 * 60 * 1000

    // Either side of an older page going in above what is loaded, so the
    // thread view can keep the reader's place: every message below the page
    // moves down by its height.
    signal olderPageLanding
    signal olderPageLanded

    // How far an outgoing message has got: "sending", "failed", "delivered",
    // "read", or "" for one that is merely sent and for anything incoming.
    // Google names its states after the enum, e.g. "OUTGOING_SENDING".
    //
    // "read" is Google's OUTGOING_DISPLAYED, which is the read receipt. It
    // only ever arrives on an RCS thread whose recipient leaves receipts on;
    // an SMS thread stops at "delivered", and a great many stop at "" because
    // the carrier reports nothing back at all.
    function sendState(message: var): string {
        if (!message.outgoing)
            return "";
        const status = message.status ?? "";
        if (status.includes("FAILED"))
            return "failed";
        if (["OUTGOING_YET_TO_SEND", "OUTGOING_SENDING", "OUTGOING_RESENDING", "OUTGOING_AWAITING_RETRY", "OUTGOING_VALIDATING", "OUTGOING_SEND_AFTER_PROCESSING"].includes(status))
            return "sending";
        if (status === "OUTGOING_DISPLAYED")
            return "read";
        if (status === "OUTGOING_DELIVERED")
            return "delivered";
        return "";
    }

    // The Material symbol for a send state, for the tick beside a bubble's
    // time. "" for a state that is a word rather than a mark.
    function sendStateIcon(state: string): string {
        if (state === "read")
            return "done_all";
        if (state === "delivered")
            return "done";
        return "";
    }

    // Whether a failure is Google refusing the session rather than anything
    // the panel did. Those are the ones a retry can fix, and the daemon
    // reports them in Google's own words.
    function isSessionRejection(message: string): bool {
        const said = (message ?? "").toLowerCase();
        return said.includes("401") || said.includes("session_cookie_invalid") || said.includes("invalid authentication credentials");
    }

    // What the panel shows in place of a failure. Google's rejection is left
    // out on purpose: it names an OAuth flow this daemon does not use and a
    // developer console that is not the user's, and the only thing in it worth
    // reading is that the session has to be rebuilt.
    function failureLabel(message: string): string {
        if (reauthing)
            return qsTr("Reconnecting…");
        if (!message)
            return "";
        return isSessionRejection(message) ? qsTr("Google signed this session out") : message;
    }

    // What to do about a failure, for the line under it.
    function failureHint(message: string): string {
        if (reauthing || !message)
            return "";
        if (isSessionRejection(message))
            return qsTr("Press R to reconnect, or open messages.google.com in your browser");
        return qsTr("Run `gmessagesd login` in a terminal, then press r");
    }

    // How a timestamp is worded in the list and the thread: a clock time for
    // today, a weekday for the last week, a date before that.
    function timeLabel(millis: real): string {
        if (!millis)
            return "";
        const when = new Date(millis);
        const now = new Date();
        const sameDay = when.toDateString() === now.toDateString();
        if (sameDay)
            return Qt.formatTime(when, Qt.locale(), Locale.ShortFormat);
        const dayMillis = 24 * 60 * 60 * 1000;
        if (now - when < 7 * dayMillis)
            return Qt.formatDate(when, "ddd");
        return Qt.formatDate(when, Qt.locale(), Locale.ShortFormat);
    }

    // Who is typing in one thread, as [{name, until}]. Empty for a thread with
    // nobody typing in it, which is nearly all of them nearly all the time.
    //
    // The account defaults the way `conversations` does, to the open one, so a
    // thread that reached the panel without naming its network still answers.
    function typingIn(accountName: string, conversationId: string): var {
        return MessagesTyping.typistsIn(typingByAccount, accountName || account, conversationId);
    }

    // Whether anybody is typing in a thread, which is what puts the bubble
    // above the reply box.
    function isTyping(conv: var): bool {
        return conv ? typingIn(conv.account, conv.id).length > 0 : false;
    }

    // Who is typing in a thread, named, for the line above the pulsing dots.
    // "" when there is nobody worth naming, which is what a one-to-one thread
    // always answers: there is only one person it could be.
    function typingWho(conv: var): string {
        return conv ? MessagesTyping.who(typingIn(conv.account, conv.id), conv.group ?? false) : "";
    }

    // How a thread's row in the list says somebody is typing in it, "" for a
    // thread where nobody is.
    function typingLabel(conv: var): string {
        return conv ? MessagesTyping.label(typingIn(conv.account, conv.id), conv.group ?? false) : "";
    }

    // How an attachment is named in a bubble the panel does not draw the file
    // in: what Google called it, or what it is, and how big it is.
    function mediaLabel(media: var): string {
        const name = media.name || kindLabel(media.kind);
        return media.size ? `${name} · ${sizeLabel(media.size)}` : name;
    }

    // The same, for the chip a bubble lists an attachment with, which also
    // says why there is no picture when the reason is not obvious. A photo
    // Google has not sent is usually named after a number, so it is not
    // named at all.
    function attachmentLabel(media: var): string {
        if (media.state === "waiting")
            return qsTr("Waiting for attachment");
        if (media.state === "notDownloaded")
            return qsTr("%1 · Not downloaded").arg(mediaLabel(media));
        return mediaLabel(media);
    }

    function kindLabel(kind: string): string {
        if (kind === "image")
            return qsTr("photo");
        if (kind === "video")
            return qsTr("video");
        if (kind === "audio")
            return qsTr("audio");
        return qsTr("file");
    }

    // The Material symbol for an attachment's kind.
    function mediaIcon(media: var): string {
        if (media.kind === "image")
            return "image";
        if (media.kind === "video")
            return "movie";
        if (media.kind === "audio")
            return "graphic_eq";
        return "attach_file";
    }

    // A file size in the largest unit that leaves a number worth reading.
    function sizeLabel(bytes: real): string {
        const units = ["B", "kB", "MB", "GB"];
        let size = bytes;
        let unit = 0;
        while (size >= 1024 && unit < units.length - 1) {
            size /= 1024;
            unit++;
        }
        return `${unit === 0 ? size : size.toFixed(1)} ${units[unit]}`;
    }

    // Record one account's list, health or failure. Each replaces the map
    // rather than writing into it, because QML only notices a property that is
    // assigned to, and a binding on `conversations` must repaint when the open
    // account's list changes.
    function setConversations(name: string, convs: var): void {
        conversationsByAccount = Object.assign({}, conversationsByAccount, {
            [name]: convs
        });
    }

    function setStatus(name: string, status: var): void {
        statusByAccount = Object.assign({}, statusByAccount, {
            [name]: status
        });
    }

    function setFailure(name: string, message: string): void {
        failureByAccount = Object.assign({}, failureByAccount, {
            [name]: message
        });
    }

    // Take one typing notice. A start stands for `typingWindowMillis`, and
    // each repeat of it pushes that out; a stop drops the person outright.
    //
    // Both of these assign only when the map actually changes, because
    // assigning it re-evaluates the label on every row of the list.
    function applyTyping(notice: var): void {
        const next = MessagesTyping.applied(typingByAccount, notice.account || "google", notice, Date.now() + typingWindowMillis);
        if (next)
            typingByAccount = next;
    }

    // Drop every notice that has lapsed.
    function pruneTyping(): void {
        const next = MessagesTyping.pruned(typingByAccount, Date.now());
        if (next)
            typingByAccount = next;
    }

    // Start the daemon if it is not already up. Cheap to call on every open.
    function ensureRunning(): void {
        if (proc.running)
            return;
        failureByAccount = ({});
        ready = false;
        proc.running = true;
    }

    // Start the daemon over. That is how a new pairing takes effect: the
    // session file is read once at startup, so a daemon that was already
    // running when `gmessagesd login` rewrote it is still holding the pairing
    // that lapsed.
    function restart(): void {
        if (!proc.running) {
            ensureRunning();
            return;
        }
        restarting = true;
        proc.running = false;
    }

    // What the panel's refresh key does. Three different things are wrong with
    // three different answers, and picking the wrong one is how a broken panel
    // stays broken: a daemon that is gone or unpaired needs replacing, a
    // session Google has rejected needs rebuilding, and anything else is just
    // a stale list.
    function reload(): void {
        if (!proc.running || !status.paired)
            restart();
        else if (status.error || failure || threadFailure)
            reauth();
        else
            refresh();
    }

    // Rebuild the open network's session: the daemon takes the browser's
    // current cookies and connects again, which is the one thing that fixes a
    // session Google has rejected without a re-login.
    function reauth(): void {
        if (!proc.running) {
            restart();
            return;
        }
        const asked = account;
        reauthing = true;
        request({
            cmd: "reauth"
        }, response => {
            root.reauthing = false;
            if (!response.ok) {
                root.setFailure(asked, response.error);
                return;
            }
            root.setStatus(asked, response.status);
            root.setFailure(asked, "");
            root.threadFailure = "";
            root.refresh();
        });
    }

    // Re-read the open network's thread list from the network rather than from
    // the daemon's cache.
    function refresh(): void {
        const asked = account;
        beginRefreshing();
        request({
            cmd: "refresh",
            limit: conversationCount
        }, response => {
            root.refreshPending = false;
            root.settleRefreshing();
            root.applyConversations(asked, response);
        });
    }

    function beginRefreshing(): void {
        refreshPending = true;
        refreshing = true;
        refreshFloor.restart();
    }

    // The indicator comes down once the reply has landed AND it has been up
    // long enough to have been seen. Called from both, and does nothing until
    // the second of them.
    function settleRefreshing(): void {
        if (!refreshPending && !refreshFloor.running)
            refreshing = false;
    }

    // Open a thread: draw the store's newest page at once, then Google's
    // when it lands. The daemon answers the two at once, so the store's
    // almost always comes first; one that lands after Google's is dropped,
    // since `previewing` is down by then.
    function openConversation(id: string): void {
        const asked = account;
        openConversationId = id;
        messages = [];
        unplacedMedia = [];
        awaitedOpen = null;
        threadFailure = "";
        loadingMessages = true;
        previewing = true;
        loadingOlder = false;
        hasOlder = false;
        request({
            cmd: "messages",
            conversation: id,
            limit: messageCount,
            cached: true
        }, response => {
            if (!root.stillOpen(asked, id) || !root.previewing || !response.ok)
                return;
            // Merged rather than assigned: a message pushed while the read was
            // on its way is already here.
            root.messages = root.mergeMessages(root.messages, response.messages ?? []);
            root.placeEarlyMedia();
        });
        request({
            cmd: "messages",
            conversation: id,
            limit: messageCount
        }, response => {
            if (!root.stillOpen(asked, id))
                return;
            root.loadingMessages = false;
            root.previewing = false;
            if (!response.ok) {
                root.threadFailure = response.error;
                root.hasOlder = root.messages.length > 0;
                return;
            }
            root.applyNewestPage(response.messages ?? [], true);
            root.hasOlder = response.more ?? false;
        });
        markThreadRead(id);
    }

    // Whether a reply is for the thread on screen. A reply for a thread the
    // user has already left is stale, and so is one for a network that is no
    // longer the open one.
    function stillOpen(asked: string, id: string): bool {
        return openConversationId === id && account === asked;
    }

    // Re-read the open thread's newest page from Google and merge it in, which
    // is `r` in a thread. Older pages already loaded stay.
    function refreshThread(): void {
        const asked = account;
        const id = openConversationId;
        if (!id)
            return;
        threadFailure = "";
        beginRefreshing();
        request({
            cmd: "messages",
            conversation: id,
            limit: messageCount
        }, response => {
            root.refreshPending = false;
            root.settleRefreshing();
            if (!root.stillOpen(asked, id))
                return;
            if (!response.ok) {
                root.threadFailure = response.error;
                return;
            }
            root.applyNewestPage(response.messages ?? [], false);
        });
    }

    // Take Google's newest page into what is loaded, keeping the loaded
    // messages a run with nothing missing from it.
    //
    // A loaded message newer than the page's oldest is kept either way: it
    // was pushed while the read was out. The older ones are kept only when
    // the page overlaps what is loaded, which says they join up with it. A
    // page that does not overlap came after more missed messages than a page
    // holds, so the old ones are dropped and paged back in from the store and
    // Google, which knows what is between. `replacing` drops them regardless,
    // for the first paint, whose older messages may have gaps between them.
    function applyNewestPage(page: var, replacing: bool): void {
        placeEarlyMedia();
        if (page.length === 0) {
            if (replacing)
                messages = [];
            return;
        }
        const oldest = page[0];
        const ids = {};
        for (const message of page)
            ids[message.id] = true;
        const overlaps = !replacing && messages.some(message => ids[message.id]);
        const kept = messages.filter(message => overlaps || byReadingOrder(message, oldest) > 0);
        messages = mergeMessages(kept, page);
        placeEarlyMedia();
    }

    // Load the page older than the oldest loaded message, which the thread
    // view asks for whenever the top of what is loaded comes into view.
    //
    // A page that fails keeps `hasOlder`, so scrolling up again tries again.
    // One that comes back short says why in `error` alongside what it has.
    function loadOlder(): void {
        if (loadingOlder || !hasOlder || previewing || messages.length === 0 || !openConversationId)
            return;
        const asked = account;
        const id = openConversationId;
        const oldest = messages[0];
        loadingOlder = true;
        request({
            cmd: "messages",
            conversation: id,
            limit: messageCount,
            before: {
                id: oldest.id,
                timestamp: oldest.timestamp
            }
        }, response => {
            if (!root.stillOpen(asked, id))
                return;
            if (response.ok) {
                if (response.error)
                    root.threadFailure = response.error;
                root.olderPageLanding();
                root.messages = root.mergeMessages(root.messages, response.messages ?? []);
                root.hasOlder = response.more ?? false;
                root.placeEarlyMedia();
                root.olderPageLanded();
            } else {
                root.threadFailure = response.error;
            }
            root.loadingOlder = false;
        });
    }

    // Two batches of one thread's messages as one, in reading order. A message
    // in both is taken from `newer`, except for an attachment `older` has a
    // file for and `newer` does not. A read describes its attachments as it
    // is answered, and the download it starts can land, as a media event,
    // before that answer does.
    //
    // A message `newer` has unchanged stays the object `older` held. The
    // thread view leaves a row alone only when its object is the same one, so
    // a re-read that changed nothing repaints nothing.
    function mergeMessages(older: var, newer: var): var {
        const byId = {};
        for (const message of older)
            byId[message.id] = message;
        for (const message of newer)
            byId[message.id] = byId[message.id] ? keepingFiles(byId[message.id], message) : message;
        return Object.values(byId).sort(byReadingOrder);
    }

    function keepingFiles(held: var, incoming: var): var {
        if (JSON.stringify(held) === JSON.stringify(incoming))
            return held;
        const heldMedia = held.media ?? [];
        const media = incoming.media ?? [];
        if (!media.some((item, index) => !item.path && heldMedia[index]?.path))
            return incoming;
        return Object.assign({}, incoming, {
            media: media.map((item, index) => !item.path && heldMedia[index]?.path ? heldMedia[index] : item)
        });
    }

    // Oldest first, and by id between two sent in the same millisecond, which
    // is the order the daemon's store reads them back in.
    //
    // Answers a sign, never the difference: the `int` return is 32 bits, and
    // two timestamps more than 2^31 ms (about 25 days) apart overflow it and
    // flip its sign, putting a thread's newest messages above its oldest.
    function byReadingOrder(a: var, b: var): int {
        if (a.timestamp !== b.timestamp)
            return a.timestamp < b.timestamp ? -1 : 1;
        return a.id < b.id ? -1 : (a.id > b.id ? 1 : 0);
    }

    // Show a thread, opening the panel if it is shut. The click target of a
    // message notification, reached over IPC (see announcementCommand).
    function showConversation(name: string, id: string): void {
        ensureRunning();
        if (name)
            account = name;

        const state = ShellState.forActive();
        if (state)
            state.messages = true;

        if (ready)
            openConversation(id);
        else
            requestedConversationId = id;
    }

    function closeConversation(): void {
        openConversationId = "";
        messages = [];
        unplacedMedia = [];
        awaitedOpen = null;
        previewing = false;
        loadingOlder = false;
        hasOlder = false;
        threadFailure = "";
        loadingMessages = false;
    }

    // A thread's unsent message, with the shape the reply box reads even for a
    // thread nothing has been typed into.
    function draftFor(id: string): var {
        return draftsById[id] ?? ({
                text: "",
                attachment: "",
                replyTo: ""
            });
    }

    // Keep what is in the reply box. `fields` carries only what changed: the
    // box keeps the text and the file, the panel keeps the message being
    // answered, and neither has to know the other's half.
    //
    // A draft with nothing left in it is dropped rather than stored empty, so
    // a thread typed into and then cleared is a thread with no draft.
    function setDraft(id: string, fields: var): void {
        if (!id)
            return;
        const draft = Object.assign(draftFor(id), fields);
        if (!draft.text && !draft.attachment && !draft.replyTo)
            delete draftsById[id];
        else
            draftsById[id] = draft;
    }

    function clearDraft(id: string): void {
        delete draftsById[id];
    }

    // Send to the open thread, with a file attached when `attachmentPath` is
    // not empty and answering a message when `replyTo` names one. The sent
    // message arrives back as a pushed event, so nothing is appended here.
    function send(text: string, attachmentPath: string, replyTo: string): void {
        if (!openConversationId || (!text && !attachmentPath))
            return;
        threadFailure = "";
        request({
            cmd: "send",
            conversation: openConversationId,
            text: text,
            path: attachmentPath,
            reply: replyTo
        }, response => {
            if (!response.ok)
                root.threadFailure = response.error;
        });
    }

    // Put an emoji on a message, or take this account's own back.
    //
    // Google re-sends the message as its reactions change, so the bubble
    // repaints from that event rather than from anything guessed here.
    function react(messageId: string, emoji: string, remove: bool): void {
        if (!openConversationId || !messageId || !emoji)
            return;
        threadFailure = "";
        request({
            cmd: "react",
            conversation: openConversationId,
            message: messageId,
            emoji: emoji,
            remove: remove
        }, response => {
            if (!response.ok)
                root.threadFailure = response.error;
        });
    }

    // Delete a message, on the phone as well as here. Google pushes nothing
    // for a deletion, so the bubble is dropped once it has taken.
    function deleteMessage(messageId: string): void {
        if (!messageId)
            return;
        threadFailure = "";
        request({
            cmd: "delete",
            conversation: openConversationId,
            message: messageId
        }, response => {
            if (response.ok)
                root.dropMessage(messageId);
            else
                root.threadFailure = response.error;
        });
    }

    function dropMessage(messageId: string): void {
        messages = messages.filter(message => message.id !== messageId);
    }

    // Download one attachment of a message in the open thread, by its place
    // among the message's attachments, and call `onFetched` with what the
    // daemon then has of it. One the daemon already has answers at once.
    //
    // By place rather than by media id, because Google sends some attachments
    // with no media id yet.
    function fetchMedia(messageId: string, index: int, onFetched: var): void {
        if (!messageId)
            return;
        threadFailure = "";
        request({
            cmd: "media",
            conversation: openConversationId,
            message: messageId,
            index: index
        }, response => {
            if (!response.ok) {
                root.threadFailure = response.error;
                return;
            }
            if (!response.media)
                return;
            root.setAttachment(messageId, index, response.media);
            if (onFetched)
                onFetched(response.media);
        });
    }

    // Open one attachment of a message in the open thread in whatever handles
    // the file, downloading it first if the daemon has not needed to yet.
    //
    // A photo Google has sent only a thumbnail of is not opened yet, because
    // the thumbnail is a small preview of it. Fetching it is what asks the
    // phone for the full image, and the photo opens when that lands.
    function openMedia(messageId: string, index: int): void {
        const held = (messageById(messageId)?.media ?? [])[index];
        if (!held)
            return;
        awaitedOpen = null;
        if (held.state === "ready") {
            openFile(held);
            return;
        }
        fetchMedia(messageId, index, media => {
            if (media.state === "ready")
                root.openFile(media);
            else if (media.state === "thumbnail")
                root.awaitedOpen = {
                    messageId: messageId,
                    index: index
                };
        });
    }

    // The original of a converted photo, since that is the file Google sent.
    function openFile(media: var): void {
        const file = media.original || media.path;
        if (file)
            Quickshell.execDetached(["xdg-open", file]);
    }

    // One attachment changed state on the daemon: a download landed, failed,
    // or replaced a thumbnail with the full image.
    function applyMedia(event: var): void {
        if ((event.account || "google") !== account || event.conversationId !== openConversationId)
            return;
        const index = event.index ?? 0;
        if (!setAttachment(event.messageId, index, event.media))
            unplacedMedia.push(event);
        if (awaitedOpen?.messageId === event.messageId && awaitedOpen?.index === index && event.media?.state === "ready") {
            awaitedOpen = null;
            openFile(event.media);
        }
    }

    function placeEarlyMedia(): void {
        const early = unplacedMedia;
        unplacedMedia = [];
        for (const event of early)
            setAttachment(event.messageId, event.index ?? 0, event.media);
    }

    // Replace one attachment of one message, so the bubble holding it repaints
    // from the new state. Copied and assigned, the way appendMessage does it,
    // because QML only notices a property that is given a new value. Reports
    // whether the message was there to change.
    function setAttachment(messageId: string, index: int, media: var): bool {
        const at = messages.findIndex(message => message.id === messageId);
        if (at < 0 || !media)
            return false;
        const message = messages[at];
        const attachments = (message.media ?? []).slice();
        if (index < 0 || index >= attachments.length)
            return false;
        attachments[index] = media;
        const next = messages.slice();
        next[at] = Object.assign({}, message, {
            media: attachments
        });
        messages = next;
        return true;
    }

    // One message of the open thread by id, or null for one the panel is not
    // holding -- a reply to something older than the messages it fetched.
    function messageById(id: string): var {
        return messages.find(message => message.id === id) ?? null;
    }

    // Clear a thread's unread mark, which needs the message to mark up to.
    function markThreadRead(id: string): void {
        const conv = conversations.find(c => c.id === id);
        if (!conv?.unread || !conv.latestMessageId)
            return;
        request({
            cmd: "markRead",
            conversation: id,
            message: conv.latestMessageId
        }, response => {
            if (response.ok)
                root.setConversationRead(id);
        });
    }

    function setConversationRead(id: string): void {
        setConversations(account, conversations.map(conv => conv.id === id ? Object.assign({}, conv, {
                unread: false
            }) : conv));
    }

    // Send one command, calling `onReply` with the Response when it lands.
    //
    // Every command names the network it is for. The open account is the
    // answer unless the caller says otherwise, which is what a command sent
    // for a tab that is not on screen does.
    function request(message: var, onReply: var): void {
        if (!proc.running) {
            console.warn(lc, "no daemon to send to:", JSON.stringify(message));
            return;
        }
        const id = nextRequestId++;
        pending[id] = onReply;
        proc.write(`${JSON.stringify(Object.assign({
            id: id,
            account: root.account
        }, message))}\n`);
    }

    function receive(line: string): void {
        let message;
        try {
            message = JSON.parse(line);
        } catch (e) {
            console.warn(lc, `gmessagesd serve wrote a line that is not JSON: ${e}`);
            return;
        }
        if (message.event !== undefined)
            applyEvent(message);
        else
            applyResponse(message);
    }

    function applyResponse(response: var): void {
        const onReply = pending[response.id];
        delete pending[response.id];
        if (onReply)
            onReply(response);
        else if (!response.ok)
            setFailure(account, response.error);
    }

    // Route a push to the network it is about. Every payload names its own
    // account, except a reload, which names it on the event.
    function applyEvent(event: var): void {
        if (event.event === "status")
            applyStatus(event.status);
        else if (event.event === "conversation")
            upsertConversation(event.conversation);
        else if (event.event === "message") {
            announceMessage(event.message);
            appendMessage(event.message);
        } else if (event.event === "typing")
            applyTyping(event.typing);
        else if (event.event === "media")
            applyMedia(event);
        else if (event.event === "reload")
            loadAccountConversations(event.account ?? account);
    }

    // Take a network's health, and keep the tab it is drawn on level with it.
    function applyStatus(status: var): void {
        const name = status.account || "google";
        setStatus(name, status);
        accounts = accounts.map(a => a.name === name ? Object.assign({}, a, {
                status: status
            }) : a);
    }

    function applyConversations(name: string, response: var): void {
        if (!response.ok) {
            setFailure(name, response.error);
            return;
        }
        setConversations(name, response.conversations ?? []);
        setFailure(name, "");
        ready = true;
    }

    // Replace a thread in its network's list, or add it, then restore the
    // list's order: pinned first, then newest first.
    function upsertConversation(conv: var): void {
        const name = conv.account || "google";
        const rest = (conversationsByAccount[name] ?? []).filter(existing => existing.id !== conv.id);
        rest.push(conv);
        rest.sort((a, b) => a.pinned !== b.pinned ? (a.pinned ? -1 : 1) : b.timestamp - a.timestamp);
        setConversations(name, rest);
    }

    // Add a pushed message to the open thread, in timestamp order. Both
    // networks re-send a message as its delivery status changes, so an id
    // already on screen is an update rather than a new bubble.
    function appendMessage(message: var): void {
        if ((message.account || "google") !== account || message.conversationId !== openConversationId)
            return;
        // Deleted on the phone. Google re-sends the message with this status
        // and no timestamp, which would draw an empty bubble at the top.
        if (message.status === "MESSAGE_DELETED") {
            dropMessage(message.id);
            return;
        }
        const existing = messages.findIndex(m => m.id === message.id);
        const next = messages.slice();
        if (existing >= 0)
            next[existing] = message;
        else
            next.push(message);
        next.sort(byReadingOrder);
        messages = next;
    }

    // Tell the desktop about a message that has just arrived.
    //
    // Announced through the notification service rather than drawn by the
    // panel, so a text behaves like every other notification: it appears in
    // the shell's popup and its history, and its do-not-disturb applies.
    function announceMessage(message: var): void {
        if (!worthAnnouncing(message))
            return;
        announcedIds[message.id] = true;
        const inbox = conversationsByAccount[message.account || "google"] ?? [];
        const conv = inbox.find(c => c.id === message.conversationId) ?? null;
        Quickshell.execDetached(announcementCommand(conv, message));
    }

    // Whether a pushed message is news: an incoming one, not seen before, in a
    // thread other than the one already on screen.
    function worthAnnouncing(message: var): bool {
        if (message.outgoing || announcedIds[message.id])
            return false;
        const onScreen = (message.account || "google") === account && message.conversationId === openConversationId;
        if (onScreen)
            return false;
        return Date.now() - message.timestamp < announceWindowMillis;
    }

    // Who the message is from, what it says, and their contact photo when the
    // daemon has cached one.
    function announcementCommand(conv: var, message: var): var {
        const command = ["notify-send", "--app-name=Messages", "--urgency=normal"];
        if (conv?.avatarPath)
            command.push(`--icon=${conv.avatarPath}`);
        if (conv?.id)
            command.push(`--hint=string:omarchy-exec-argv:${JSON.stringify(openConversationArgv(conv))}`);
        command.push(conv?.name || message.sender || qsTr("Messages"));
        command.push(announcementBody(conv, message));
        return command;
    }

    // What clicking the notification runs. Carried as omarchy's
    // `omarchy-exec-argv` hint rather than a libnotify action, because the hint
    // is persisted with the notification: a text still opens its thread after
    // the shell has restarted, when a live action would be gone with its
    // sender. See utils/NotificationLogic.js.
    function openConversationArgv(conv: var): var {
        return ["qs", "-p", Quickshell.shellDir, "ipc", "call", "messages", "open", conv.account || root.account, conv.id];
    }

    // What the notification says: the message, or what came attached to it
    // when there are no words, and who said it in a group.
    function announcementBody(conv: var, message: var): string {
        const said = message.text || attachmentSummary(message);
        return (conv?.group ?? false) && message.sender ? `${message.sender}: ${said}` : said;
    }

    // One line describing a message, for a quote of it: what it says, or what
    // came attached when it says nothing. A message the panel is not holding
    // is named rather than quoted -- Google sends a reply's id and not its
    // words, so a thread read no further back than this has nothing to quote.
    function messageSummary(message: var): string {
        if (!message)
            return qsTr("an earlier message");
        const media = message.media ?? [];
        const said = (message.text ?? "").replace(/\s+/g, " ").trim();
        return said || (media.length > 0 ? mediaLabel(media[0]) : qsTr("a message"));
    }

    function attachmentSummary(message: var): string {
        const media = message.media ?? [];
        return media.length > 0 ? mediaLabel(media[0]) : qsTr("New message");
    }

    // Load the thread list once the daemon is up. The daemon seeds its cache
    // on connect, so this is a read rather than a round trip to Google.
    function loadConversations(): void {
        request({
            cmd: "accounts"
        }, response => {
            if (!response.ok) {
                root.setFailure(root.account, response.error);
                return;
            }
            root.applyAccounts(response.accounts ?? []);
        });
    }

    // Take the daemon's list of networks, and read every one's threads.
    function applyAccounts(described: var): void {
        accounts = described;
        if (!described.some(a => a.name === account))
            account = described[0]?.name ?? "google";
        for (const entry of described) {
            setStatus(entry.name, entry.status);
            loadAccountConversations(entry.name);
        }
    }

    // Read one network's thread list, whether or not its tab is on screen.
    function loadAccountConversations(name: string): void {
        request({
            account: name,
            cmd: "conversations",
            limit: conversationCount
        }, response => root.applyConversations(name, response));
    }

    onReadyChanged: {
        if (ready && requestedConversationId) {
            openConversation(requestedConversationId);
            requestedConversationId = "";
        }
    }

    // Lapses the typing notices Google never withdrew. Runs only while
    // somebody is typing, which is almost never.
    Timer {
        interval: 1000
        repeat: true
        running: root.typingThreadCount > 0
        onTriggered: root.pruneTyping()
    }

    // Keeps the refresh indicator up long enough to be read.
    Timer {
        id: refreshFloor

        interval: root.busyFloorMillis
        onTriggered: root.settleRefreshing()
    }

    IpcHandler {
        function open(account: string, conversation: string): void {
            root.showConversation(account, conversation);
        }

        target: "messages"
    }

    Process {
        id: proc

        command: [root.binary, "serve"]
        stdinEnabled: true

        onRunningChanged: if (running)
            root.loadConversations()

        stdout: SplitParser {
            onRead: line => root.receive(line)
        }

        stderr: SplitParser {
            onRead: line => console.warn(lc, line)
        }

        onExited: exitCode => {  // qmllint disable signal-handler-parameters
            root.ready = false;
            root.reauthing = false;
            root.refreshing = false;
            root.refreshPending = false;
            root.pending = ({});
            root.conversationsByAccount = ({});
            root.statusByAccount = ({});
            root.typingByAccount = ({});
            root.closeConversation();
            // A daemon that was asked to make way says nothing about it; the
            // replacement reads the session file again on the way up.
            if (root.restarting) {
                root.restarting = false;
                root.ensureRunning();
                return;
            }
            // A daemon that stopped on request says nothing; anything else
            // left the panel with no messages, and the panel says so rather
            // than looking empty. The next open starts a fresh one either way.
            if (exitCode !== 0 && !root.failure)
                root.setFailure(root.account, qsTr("gmessagesd stopped (exit %1). Run `gmessagesd login` if the pairing lapsed.").arg(exitCode));
        }
    }

    LoggingCategory {
        id: lc

        name: "caelestia.qml.services.messages"
        defaultLogLevel: LoggingCategory.Info
    }
}
