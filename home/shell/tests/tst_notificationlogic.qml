import "../utils/NotificationLogic.js" as NotificationLogic
import QtQuick
import QtTest

TestCase {
    function test_validatedExecArgv_data(): list<var> {
        return [
            {
                tag: "JSON hint",
                input: '["tensaku-edit","/tmp/screenshot with spaces.png"]',
                expected: ["tensaku-edit", "/tmp/screenshot with spaces.png"]
            },
            {
                tag: "persisted array",
                input: ["touch", "/tmp/sentinel"],
                expected: ["touch", "/tmp/sentinel"]
            },
            {
                tag: "invalid JSON",
                input: "not JSON",
                expected: []
            },
            {
                tag: "not an array",
                input: '{"command":"touch"}',
                expected: []
            },
            {
                tag: "empty array",
                input: "[]",
                expected: []
            },
            {
                tag: "non-string argument",
                input: '["touch",7]',
                expected: []
            },
            {
                tag: "empty program",
                input: '[""]',
                expected: []
            },
            {
                tag: "option-like program",
                input: '["-c","touch /tmp/sentinel"]',
                expected: []
            },
            {
                tag: "JSON string, not an array",
                input: '"tensaku-edit"',
                expected: []
            },
            {
                tag: "JSON number",
                input: "7",
                expected: []
            },
            {
                tag: "undefined hint",
                input: undefined,
                expected: []
            }
        ];
    }

    function test_validatedExecArgv(data: var): void {
        compare(NotificationLogic.validatedExecArgv(data.input), data.expected);
    }

    function test_restoredVarPropertyIsAccepted(): void {
        const holder = createTemporaryObject(argvHolder, this, JSON.parse('{"execArgv":["tensaku-edit","/tmp/a b.png"]}'));
        verify(!Array.isArray(holder.execArgv), "a var property should hand back a list-like, not an Array");
        compare(NotificationLogic.validatedExecArgv(holder.execArgv), ["tensaku-edit", "/tmp/a b.png"]);
    }

    function test_persistedArgvRoundTrip(): void {
        const original = ["tensaku-edit", "/tmp/screenshot with spaces.png"];
        const restored = JSON.parse(JSON.stringify({
            execArgv: original
        })).execArgv;
        compare(NotificationLogic.validatedExecArgv(restored), original);
    }

    function test_executionCommandPreservesArguments(): void {
        const argv = ["program", "space separated", "$(touch /tmp/nope)", "semi;colon"];
        compare(NotificationLogic.executionCommand(argv), ["bash", "-lc", "exec \"$@\"", "bash", ...argv]);
    }

    function test_defaultAction_data(): list<var> {
        const first = {
            identifier: "first",
            invoke: () => {}
        };
        const defaultAction = {
            identifier: "default",
            invoke: () => {}
        };
        const restored = {
            identifier: "default"
        };
        return [
            {
                tag: "empty",
                actions: [],
                expected: null
            },
            {
                tag: "single live action",
                actions: [first],
                expected: first
            },
            {
                tag: "canonical default",
                actions: [first, defaultAction],
                expected: defaultAction
            },
            {
                tag: "ambiguous",
                actions: [first,
                    {
                        identifier: "second",
                        invoke: () => {}
                    }
                ],
                expected: null
            },
            {
                tag: "restored action has no closure",
                actions: [restored],
                expected: null
            }
        ];
    }

    function test_defaultAction(data: var): void {
        compare(NotificationLogic.defaultAction(data.actions), data.expected);
    }

    name: "NotificationLogic"

    Component {
        id: argvHolder

        QtObject {
            property var execArgv: []
        }
    }
}
