.pragma library

// A click command reaches this shell two ways, and neither is a JS array.
// Live, it is the JSON string omarchy-notification-send writes into the
// `omarchy-exec-argv` hint. Restored from notification history, it has been
// through a `var` property, which hands back a list-like that Array.isArray
// rejects. Everything else fails closed: a malformed command never runs.
function validatedExecArgv(value) {
    let parsed = value;

    if (typeof parsed === "string") {
        try {
            parsed = JSON.parse(parsed);
        } catch (error) {
            return [];
        }
        // JSON.parse("\"ls\"") is a string, and Array.from would split it into
        // one-character arguments.
        if (!Array.isArray(parsed))
            return [];
    }

    if (!Array.isArray(parsed)) {
        if (typeof parsed !== "object" || parsed === null || typeof parsed.length !== "number")
            return [];
        parsed = Array.from(parsed);
    }

    if (parsed.length === 0 || parsed.some(arg => typeof arg !== "string"))
        return [];
    // A program that argv would read as an option is a malformed hint.
    if (!parsed[0] || parsed[0].startsWith("-"))
        return [];
    return parsed;
}

// The constant `exec "$@"` keeps every argument in a positional parameter, so a
// filename holding $(...) or a semicolon stays literal. `-l` gives the target
// the PATH a GUI program expects. Matches omarchy's Util.execArgv.
function executionCommand(execArgv) {
    return ["bash", "-lc", "exec \"$@\"", "bash", ...execArgv];
}

// Restored actions carry an identifier but no invoke closure: their sender is
// gone. A single live action is the whole card's action; past that, only the
// canonical "default" identifier says which one a click means.
function defaultAction(actions) {
    const liveActions = actions.filter(candidate => typeof candidate.invoke === "function");
    return liveActions.find(candidate => candidate.identifier === "default") ?? (liveActions.length === 1 ? liveActions[0] : null);
}
