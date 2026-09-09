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
    //   group, readOnly, kind, latestMessageId, avatarPath, avatarColour}]}
    // `timestamp` is milliseconds since the epoch, `kind` is the network's own
    // thread type -- "SMS" or "RCS" on Google -- and
    // `avatarPath` is a cached contact photo that arrives after the list does,
    // as an updated conversation event.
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
    // `media` is [{id, path, name, kind, mime, width, height, size}], where
    // `kind` is "image", "video", "audio" or "file" and `path` is "" until the
    // daemon has the file -- an image arrives with the thread, anything else
    // when `fetchMedia` asks. `reactions` is [{emoji, count, mine}].
    property var messages: []

    // True while the open thread's messages are still being fetched.
    property bool loadingMessages: false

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

    function openConversation(id: string): void {
        const asked = account;
        openConversationId = id;
        messages = [];
        threadFailure = "";
        loadingMessages = true;
        request({
            cmd: "messages",
            conversation: id,
            limit: messageCount
        }, response => {
            root.loadingMessages = false;
            // A reply for a thread the user has already left is stale, and so
            // is one for a network that is no longer the open one.
            if (root.openConversationId !== id || root.account !== asked)
                return;
            if (response.ok)
                root.messages = response.messages ?? [];
            else
                root.threadFailure = response.error;
        });
        markThreadRead(id);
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
        threadFailure = "";
        loadingMessages = false;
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

    // Download an attachment the daemon has not fetched yet, and call `onPath`
    // with the file. An attachment already downloaded answers at once.
    function fetchMedia(mediaId: string, onPath: var): void {
        if (!mediaId)
            return;
        threadFailure = "";
        request({
            cmd: "media",
            media: mediaId
        }, response => {
            if (!response.ok) {
                root.threadFailure = response.error;
                return;
            }
            root.setMediaPath(mediaId, response.path);
            if (onPath)
                onPath(response.path);
        });
    }

    // Record where an attachment landed, so the bubble holding it paints the
    // file rather than its name.
    function setMediaPath(mediaId: string, path: string): void {
        messages = messages.map(message => {
            if (!message.media?.some(media => media.id === mediaId))
                return message;
            const media = message.media.map(item => item.id === mediaId ? Object.assign({}, item, {
                    path: path
                }) : item);
            return Object.assign({}, message, {
                media: media
            });
        });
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
        const existing = messages.findIndex(m => m.id === message.id);
        const next = messages.slice();
        if (existing >= 0)
            next[existing] = message;
        else
            next.push(message);
        next.sort((a, b) => a.timestamp - b.timestamp);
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
