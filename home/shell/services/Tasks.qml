pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// The Google Tasks board, held open by `gtasks serve`.
//
// The board itself -- the per-list cache, the optimistic write, the settling
// cross-list move, the rule that Google allows one level of subtasks -- lives
// in gtasks and is the same code its TUI runs. This service is the pipe: it
// keeps one process alive for the shell's lifetime, so opening the panel costs
// no request, and turns each line that process writes into a property the
// panel binds to.
//
// Keep in sync with the protocol table at the top of gtasks' `src/serve.rs`:
// the message types read below are the ones it writes.
Singleton {
    id: root

    // Where `cargo install --path ~/Projects/gtasks` puts it. Named outright
    // rather than left to PATH: the superseded Python gtasks is still
    // installed, and it would answer `serve` with an argument error. GTASKS_BIN
    // overrides, for a build kept somewhere else.
    readonly property string binary: Quickshell.env("GTASKS_BIN") || `${Quickshell.env("HOME")}/.cargo/bin/gtasks`

    // One entry per task list, in the account's own order. Shape:
    // [{title, loading, rows: [{id, title, notes, due, dueLabel, done, depth}]}]
    // `due` is "YYYY-MM-DD" or null, `dueLabel` is how the TUI words that same
    // date ("today", "2d overdue"), and `depth` is 0 or 1.
    property var cards: []

    property int listIndex: 0
    property int cursor: 0

    property bool showCompleted: false

    // What the board was last asked to do, by action id. The panel reads it to
    // tell one way out of a list from another: a task that is ticked earns the
    // moment it takes to show the tick, a task that is deleted or moved does
    // not.
    property string lastAction: ""

    readonly property bool completing: lastAction === "toggle_done"

    // Every action, its name and its keys, sent once at startup. Shape:
    // [{id, description, category, keys: ["h", "left"]}]
    property var bindings: []

    // The question the board is waiting on an answer to, or null. Shape:
    // {type: "prompt", label, initial} | {type: "confirm", question}
    // | {type: "form", heading, draft: {title, notes, due}}
    // | {type: "help"} | {type: "keymapEditor"}
    property var request: null

    // Why there is no board, for the panel to show in place of one.
    property string failure: ""

    // A view has arrived, so the panel has something to paint.
    property bool ready: false

    readonly property bool running: proc.running

    // Key names gtasks knows that are not simply the character typed.
    readonly property var namedKeys: ({
            [Qt.Key_Return]: "enter",
            [Qt.Key_Enter]: "enter",
            [Qt.Key_Tab]: "tab",
            [Qt.Key_Backtab]: "shift+tab",
            [Qt.Key_Escape]: "escape",
            [Qt.Key_Backspace]: "backspace",
            [Qt.Key_Delete]: "delete",
            [Qt.Key_Up]: "up",
            [Qt.Key_Down]: "down",
            [Qt.Key_Left]: "left",
            [Qt.Key_Right]: "right",
            [Qt.Key_Home]: "home",
            [Qt.Key_End]: "end",
            [Qt.Key_PageUp]: "pageup",
            [Qt.Key_PageDown]: "pagedown",
            [Qt.Key_Insert]: "insert",
            [Qt.Key_Space]: "space"
        })

    // What a typed due date resolved to: `date` is "YYYY-MM-DD" or null, and
    // `error` is a reason or null.
    signal dueResolved(input: string, date: var, error: var)

    // Start the board if it is not already up. Cheap to call on every open.
    function ensureRunning(): void {
        if (proc.running)
            return;
        failure = "";
        ready = false;
        proc.running = true;
    }

    function pressKey(name: string): void {
        lastAction = actionFor(name);
        send({
            key: name
        });
    }

    function runAction(actionId: string): void {
        lastAction = actionId;
        send({
            action: actionId
        });
    }

    function selectRow(list: int, row: int): void {
        send({
            select: {
                list: list,
                cursor: row
            }
        });
    }

    // Answer whatever `request` is asking: null to back out, a string for a
    // prompt, a bool for a confirmation, a {title, due, notes} for a form.
    function answer(value: var): void {
        request = null;
        send({
            reply: value
        });
    }

    // Ask what a typed due date means; the answer arrives as `dueResolved`.
    function resolveDue(text: string): void {
        send({
            parseDue: text
        });
    }

    // The keys bound to one action, e.g. keysFor("quit") -> ["q", "Q"].
    function keysFor(actionId: string): var {
        return bindings.find(binding => binding.id === actionId)?.keys ?? [];
    }

    // Which action a key name runs, or "" when that key is bound to nothing.
    function actionFor(name: string): string {
        return bindings.find(binding => binding.keys.includes(name))?.id ?? "";
    }

    // What gtasks calls the key this event is for, or "" if it has no name.
    //
    // Keep in sync with `key_name` in gtasks' `src/keys.rs`, which is the
    // spelling its key map and `keymap.toml` are written in. A letter keeps
    // its case, which is how a shifted binding is expressed ("H" is Shift-H).
    // The one deliberate difference is that a terminal cannot tell Ctrl-I from
    // Tab and Ctrl-M from Enter, and a Wayland surface can, so those keys are
    // reported as themselves here.
    function keyName(event: var): string {
        if (event.modifiers & Qt.ControlModifier) {
            const letter = String.fromCharCode(event.key).toLowerCase();
            return /^[a-z]$/.test(letter) ? `ctrl+${letter}` : (namedKeys[event.key] ?? "");
        }
        if (event.key >= Qt.Key_F1 && event.key <= Qt.Key_F12)
            return `f${event.key - Qt.Key_F1 + 1}`;
        const named = namedKeys[event.key];
        if (named)
            return named;
        return event.text.length === 1 && event.text >= " " ? event.text : "";
    }

    function send(message: var): void {
        if (!proc.running) {
            console.warn(lc, "no board to send to:", JSON.stringify(message));
            return;
        }
        proc.write(`${JSON.stringify(message)}\n`);
    }

    function receive(line: string): void {
        let message;
        try {
            message = JSON.parse(line);
        } catch (e) {
            console.warn(lc, `gtasks serve wrote a line that is not JSON: ${e}`);
            return;
        }

        if (message.type === "view")
            applyView(message);
        else if (message.type === "keys")
            bindings = message.bindings;
        else if (message.type === "due")
            dueResolved(message.input, message.date, message.error);
        else if (message.type === "error")
            failure = message.message;
        else if (message.type === "exit")
            proc.running = false;
        else
            request = message;
    }

    function applyView(message: var): void {
        // The board also reports a line of prose about what it just did. The
        // panel does not draw it: what happened is shown by the task itself
        // arriving or ticking over, which is where the eye already is.
        cards = message.cards;
        listIndex = message.index;
        cursor = message.cursor;
        showCompleted = message.showCompleted;
        ready = true;
    }

    Process {
        id: proc

        command: [root.binary, "serve"]
        stdinEnabled: true

        stdout: SplitParser {
            onRead: line => root.receive(line)
        }

        stderr: SplitParser {
            onRead: line => console.warn(lc, line)
        }

        onExited: exitCode => {  // qmllint disable signal-handler-parameters
            root.ready = false;
            root.request = null;
            // A board that quit on request says nothing; anything else left
            // the panel with no board, and the panel says so rather than
            // looking empty. The next open starts a fresh one either way.
            if (exitCode !== 0 && !root.failure)
                root.failure = qsTr("gtasks serve stopped (exit %1)").arg(exitCode);
        }
    }

    LoggingCategory {
        id: lc

        name: "caelestia.qml.services.tasks"
        defaultLogLevel: LoggingCategory.Info
    }
}
