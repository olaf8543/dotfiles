import "../utils/MessagesTyping.js" as MessagesTyping
import QtQuick
import QtTest

TestCase {
    readonly property var adaTyping: ({
            account: "google",
            conversationId: "conv-1",
            participant: "11|ada",
            sender: "Ada",
            typing: true
        })

    // A map with `count` typists in one group thread, the last `unnamed` of
    // them being people Google gave no name for.
    function threadWith(count: int, unnamed: int): var {
        const typists = {};
        const pool = ["Ada", "Bo", "Cy", "Di"];
        for (let i = 0; i < count; i++)
            typists[`p${i}`] = {
                name: i < count - unnamed ? pool[i] : "",
                until: 1000
            };
        return typists;
    }

    function test_appliedAddsAndDropsATypist(): void {
        const started = MessagesTyping.applied({}, "google", adaTyping, 500);
        compare(MessagesTyping.typistsIn(started, "google", "conv-1").length, 1);
        compare(MessagesTyping.typistsIn(started, "google", "conv-1")[0].name, "Ada");
        compare(MessagesTyping.typistsIn(started, "google", "conv-1")[0].until, 500);

        const stopped = MessagesTyping.applied(started, "google", Object.assign({}, adaTyping, {
            typing: false
        }), 0);
        compare(MessagesTyping.typistsIn(stopped, "google", "conv-1").length, 0);
    }

    // The map is replaced rather than written into, or QML never notices.
    function test_appliedDoesNotWriteIntoTheMapItWasGiven(): void {
        const before = {};
        MessagesTyping.applied(before, "google", adaTyping, 500);
        compare(Object.keys(before).length, 0);
    }

    // Google's stop lands long after the panel gave up waiting for it, so this
    // is the common case. Answering a map would repaint every row for nothing.
    function test_appliedAnswersNullForAStopThatChangesNothing(): void {
        compare(MessagesTyping.applied({}, "google", Object.assign({}, adaTyping, {
            typing: false
        }), 0), null);
    }

    function test_appliedRefreshesADeadlineWithoutDuplicatingTheTypist(): void {
        const first = MessagesTyping.applied({}, "google", adaTyping, 500);
        const again = MessagesTyping.applied(first, "google", adaTyping, 900);
        compare(MessagesTyping.typistsIn(again, "google", "conv-1").length, 1);
        compare(MessagesTyping.typistsIn(again, "google", "conv-1")[0].until, 900);
    }

    // A thread and then an account left holding an empty object would keep the
    // map growing for as long as the shell runs.
    function test_appliedLeavesNothingBehindWhenTheLastTypistStops(): void {
        const started = MessagesTyping.applied({}, "google", adaTyping, 500);
        const stopped = MessagesTyping.applied(started, "google", Object.assign({}, adaTyping, {
            typing: false
        }), 0);
        compare(Object.keys(stopped).length, 0);
        compare(MessagesTyping.threadCount(stopped), 0);
    }

    function test_appliedKeepsTheOtherTypistsInAGroup(): void {
        const both = MessagesTyping.applied({
            google: {
                "conv-1": threadWith(2, 0)
            }
        }, "google", Object.assign({}, adaTyping, {
            participant: "11|zoe",
            sender: "Zoe"
        }), 500);
        const typists = MessagesTyping.typistsIn(both, "google", "conv-1");
        compare(typists.length, 3);
        // The name shown is the first still in the map, which is whoever of
        // them started typing earliest, not the one who just joined.
        compare(MessagesTyping.who(typists, true), "Ada and 2 others");
    }

    // 7. The case round one raised: one person stopping in a thread where
    // somebody else is still at it must leave the other one typing.
    function test_appliedKeepsAThreadAliveWhenOneOfTwoStops(): void {
        const both = {
            google: {
                "conv-1": {
                    "11|ada": {
                        name: "Ada",
                        until: 2000
                    },
                    "11|bo": {
                        name: "Bo",
                        until: 2000
                    }
                }
            }
        };
        const next = MessagesTyping.applied(both, "google", {
            conversationId: "conv-1",
            participant: "11|bo",
            sender: "Bo",
            typing: false
        }, 0);
        const typists = MessagesTyping.typistsIn(next, "google", "conv-1");
        compare(typists.length, 1);
        compare(typists[0].name, "Ada");
        compare(MessagesTyping.label(typists, true), "Ada is typing…");
    }

    // A stop for somebody already lapsed, in a thread somebody else is still
    // typing in, changes nothing and must not answer a map.
    function test_appliedAnswersNullForALapsedStopBesideALiveTypist(): void {
        compare(MessagesTyping.applied({
            google: {
                "conv-1": {
                    "11|ada": {
                        name: "Ada",
                        until: 2000
                    }
                }
            }
        }, "google", {
            conversationId: "conv-1",
            participant: "11|bo",
            sender: "Bo",
            typing: false
        }, 0), null);
    }

    function test_namesDropsTheUnnamedAndAnswersNothingOutsideAGroup(): void {
        const typists = Object.values(threadWith(3, 1));
        compare(MessagesTyping.names(typists, true), ["Ada", "Bo"]);
        compare(MessagesTyping.names(typists, false), []);
    }

    function test_appliedKeepsTheOtherThreadsAndAccounts(): void {
        const next = MessagesTyping.applied({
            google: {
                "conv-2": threadWith(1, 0)
            },
            other: {
                "conv-1": threadWith(1, 0)
            }
        }, "google", adaTyping, 500);
        compare(MessagesTyping.typistsIn(next, "google", "conv-2").length, 1);
        compare(MessagesTyping.typistsIn(next, "other", "conv-1").length, 1);
        compare(MessagesTyping.threadCount(next), 3);
    }

    function test_prunedDropsOnlyWhatHasLapsed(): void {
        const map = {
            google: {
                "conv-1": {
                    "11|ada": {
                        name: "Ada",
                        until: 2000
                    },
                    "11|bo": {
                        name: "Bo",
                        until: 500
                    }
                }
            }
        };
        const next = MessagesTyping.pruned(map, 1000);
        compare(MessagesTyping.typistsIn(next, "google", "conv-1").length, 1);
        compare(MessagesTyping.typistsIn(next, "google", "conv-1")[0].name, "Ada");
    }

    function test_prunedAnswersNullWhenNothingHasLapsed(): void {
        compare(MessagesTyping.pruned({
            google: {
                "conv-1": threadWith(1, 0)
            }
        }, 500), null);
        compare(MessagesTyping.pruned({}, 500), null);
    }

    function test_prunedLeavesNoEmptyThreadOrAccountBehind(): void {
        const next = MessagesTyping.pruned({
            google: {
                "conv-1": threadWith(1, 0)
            }
        }, 5000);
        compare(Object.keys(next).length, 0);
        compare(MessagesTyping.threadCount(next), 0);
    }

    function test_typistsInAnswersNothingForAThreadNobodyIsTypingIn(): void {
        const map = {
            google: {
                "conv-1": threadWith(1, 0)
            }
        };
        compare(MessagesTyping.typistsIn(map, "google", "conv-2").length, 0);
        compare(MessagesTyping.typistsIn(map, "other", "conv-1").length, 0);
        compare(MessagesTyping.typistsIn({}, "google", "conv-1").length, 0);
    }

    // The wording, which is the half that was already wrong once. `typists` is
    // how many people are typing and `unnamed` how many of them Google named
    // nobody for.
    function test_label_data(): list<var> {
        return [
            {
                tag: "one-to-one names nobody",
                typists: 1,
                unnamed: 0,
                group: false,
                who: "",
                label: "typing…"
            },
            {
                tag: "group with one named",
                typists: 1,
                unnamed: 0,
                group: true,
                who: "Ada",
                label: "Ada is typing…"
            },
            {
                tag: "group with one unnamed",
                typists: 1,
                unnamed: 1,
                group: true,
                who: "",
                label: "typing…"
            },
            {
                tag: "group with two named",
                typists: 2,
                unnamed: 0,
                group: true,
                who: "Ada and Bo",
                label: "Ada and Bo are typing…"
            },
            {
                tag: "group with two, one named",
                typists: 2,
                unnamed: 1,
                group: true,
                who: "Ada and 1 other",
                label: "Ada and 1 other are typing…"
            },
            {
                tag: "group with three named",
                typists: 3,
                unnamed: 0,
                group: true,
                who: "Ada and 2 others",
                label: "Ada and 2 others are typing…"
            },
            {
                tag: "group with three, two named",
                typists: 3,
                unnamed: 1,
                group: true,
                who: "Ada and 2 others",
                label: "Ada and 2 others are typing…"
            },
            {
                tag: "group with three, none named",
                typists: 3,
                unnamed: 3,
                group: true,
                who: "",
                label: "typing…"
            },
            {
                tag: "nobody typing",
                typists: 0,
                unnamed: 0,
                group: true,
                who: "",
                label: ""
            }
        ];
    }

    function test_label(data): void {
        const typists = Object.values(threadWith(data.typists, data.unnamed));
        compare(MessagesTyping.who(typists, data.group), data.who);
        compare(MessagesTyping.label(typists, data.group), data.label);
    }

    name: "MessagesTyping"
}
