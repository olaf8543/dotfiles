.pragma library

// Who is typing where, and the wording that goes with it.
//
// Kept out of services/Messages.qml so both halves can be tested, the way
// NotificationLogic.js is: see tests/tst_messagestyping.qml. A Singleton's
// methods are not reachable from qmltestrunner, and the plural wording below
// is exactly the kind of thing that is wrong until something checks it.
//
// The map is {account: {conversationId: {participant: {name, until}}}}, where
// `until` is when that notice lapses, in milliseconds since the epoch. Held
// per typist because a group can have several at once and each one's notice
// lapses on its own clock.
//
// Every function that changes the map answers a NEW map, or null when it has
// nothing to change. Null matters: the service assigns what it gets back, and
// assigning re-evaluates the label on every visible row. It is not a promise
// that the answer always differs -- two starts for one person inside the same
// millisecond carry the same deadline -- only that nothing changing answers
// null.

// applied is the map after one notice. `account` is the network it is on,
// already defaulted by the caller, and `until` is when a start lapses.
//
// A stop for somebody who is not in the map is the common case rather than the
// odd one, because Google sends its stop long after the panel gave up waiting
// for it, so that answers null rather than an equal map.
function applied(map, account, notice, until) {
    const conversationId = notice.conversationId;
    const typists = Object.assign({}, (map[account] ?? {})[conversationId] ?? {});
    if (notice.typing)
        typists[notice.participant] = {
            name: notice.sender ?? "",
            until: until
        };
    else if (typists[notice.participant] === undefined)
        return null;
    else
        delete typists[notice.participant];

    const perAccount = Object.assign({}, map[account] ?? {});
    if (Object.keys(typists).length > 0)
        perAccount[conversationId] = typists;
    else
        delete perAccount[conversationId];

    const next = Object.assign({}, map);
    if (Object.keys(perAccount).length > 0)
        next[account] = perAccount;
    else
        delete next[account];
    return next;
}

// pruned is the map with every lapsed notice dropped, or null when none has.
//
// It drops a thread or an account it empties, but a thread that arrived empty
// stays until something lapses in the map. Nothing produces one: `applied` is
// the only writer and it never leaves an empty container behind.
function pruned(map, now) {
    let lapsed = false;
    const next = {};
    for (const [account, perAccount] of Object.entries(map)) {
        const kept = {};
        for (const [conversationId, typists] of Object.entries(perAccount)) {
            const live = liveTypists(typists, now);
            if (Object.keys(live).length < Object.keys(typists).length)
                lapsed = true;
            if (Object.keys(live).length > 0)
                kept[conversationId] = live;
        }
        if (Object.keys(kept).length > 0)
            next[account] = kept;
    }
    return lapsed ? next : null;
}

// liveTypists is the typists in one thread whose notice still stands.
function liveTypists(typists, now) {
    const live = {};
    for (const [participant, typist] of Object.entries(typists))
        if (typist.until > now)
            live[participant] = typist;
    return live;
}

// typistsIn is who is typing in one thread, as [{name, until}]. Empty for a
// thread with nobody typing in it, which is nearly all of them nearly all the
// time.
function typistsIn(map, account, conversationId) {
    return Object.values((map[account] ?? {})[conversationId] ?? {});
}

// threadCount is how many threads have somebody typing in them, which is what
// the service's lapse timer runs on: nothing walks the map on a timer while it
// is empty.
function threadCount(map) {
    let threads = 0;
    for (const perAccount of Object.values(map))
        threads += Object.keys(perAccount).length;
    return threads;
}

// names is the names worth putting to a thread's typists. Exported for the
// tests; `who` is what the panel reads.
//
// Empty in a one-to-one thread, where there is only one person it could be,
// and for a typist Google named nobody for, which is a number nothing on the
// phone holds as a contact.
function names(typists, group) {
    if (!group)
        return [];
    return typists.map(typist => typist.name).filter(name => name !== "");
}

// who is the thread's typists, named. "" when there is nobody worth naming,
// which is what a one-to-one thread always answers.
//
// Counted over everyone typing rather than over the names: somebody Google
// gave no name for is still somebody, so two people typing with one name
// between them is "Ada and 1 other" rather than a claim that Ada is the only
// one at it.
//
// Past two it is one name and a count, so a name Google did give is dropped:
// three people typing is "Ada and 2 others" even when two of them are named.
// The line is one row of a thread list, and it has to stay one line and stay
// the same length whoever is typing.
//
// The name kept is the first the map holds, which is whoever of them started
// typing earliest and is still at it. Nothing better presents itself, and it
// has the merit of not changing under the reader as other people join in.
function who(typists, group) {
    const named = names(typists, group);
    if (named.length === 0)
        return "";
    if (typists.length === 1)
        return named[0];
    if (typists.length === 2 && named.length === 2)
        return qsTr("%1 and %2").arg(named[0]).arg(named[1]);
    // Spelled out rather than left to `%n`, which is only plural-aware once a
    // translator is loaded and otherwise says "1 others".
    if (typists.length === 2)
        return qsTr("%1 and 1 other").arg(named[0]);
    return qsTr("%1 and %2 others").arg(named[0]).arg(typists.length - 1);
}

// label is how a thread's row in the list says somebody is typing in it, "" for
// a thread where nobody is. It replaces the snippet, so it is one line and
// carries its own name.
function label(typists, group) {
    if (typists.length === 0)
        return "";
    const named = who(typists, group);
    if (named === "")
        return qsTr("typing…");
    return typists.length === 1 ? qsTr("%1 is typing…").arg(named) : qsTr("%1 are typing…").arg(named);
}
