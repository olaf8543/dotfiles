pragma Singleton

import Quickshell
import Quickshell.Hyprland
import qs.services

Singleton {
    id: root

    // Hyprland has no minimise: SUPER+G parks the window on a special
    // workspace instead. Keep in sync with the "Minimize window" bind in
    // ~/.config/hypr/bindings.lua — that name is the whole contract.
    readonly property string workspaceName: "special:omarchy-minimized"

    readonly property HyprlandWorkspace workspace: Hypr.workspaces.values.find(w => w.name === root.workspaceName) ?? null
    // A plain JS array, not list<HyprlandToplevel>: a QML list becomes a
    // QQmlListReference, which ScriptModel refuses.
    readonly property var windows: root.workspace ? Hypr.toplevels.values.filter(t => t.workspace?.id === root.workspace.id) : []
    readonly property int count: root.windows.length

    // Hyprland addresses a named workspace by name and a numbered one by
    // number; "name:12" would create a workspace literally called "12".
    function selectorFor(workspace: HyprlandWorkspace): string {
        const name = workspace.name;
        return /^\d+$/.test(name) ? name : `name:${name}`;
    }

    // Unminimise: pull the window onto whatever workspace is in front of the
    // user now, and focus it. `follow = false` keeps the move from dragging
    // focus onto the minimised workspace on the way, so both halves travel as
    // one Lua snippet and the window is never on screen unfocused.
    function restore(toplevel: HyprlandToplevel): void {
        const target = Hypr.focusedWorkspace;
        if (!toplevel || !target)
            return;

        const address = toplevel.lastIpcObject.address;
        const window = `address:${address}`;
        const selector = selectorFor(target);

        if (Hypr.usingLua)
            Hypr.dispatch(`function() hl.dispatch(hl.dsp.window.move({ window = "${window}", workspace = "${selector}", follow = false })); hl.dispatch(hl.dsp.focus({ window = "${window}" })) end`);
        else {
            Hypr.dispatch(`movetoworkspacesilent ${selector},${window}`);
            Hypr.dispatch(`focuswindow ${window}`);
        }
    }

    // Show the minimised windows in place, as the special workspace they
    // really are, so a whole shelf of them can be looked through at once.
    function togglePeek(): void {
        const name = root.workspaceName.slice("special:".length);
        Hypr.dispatch(Hypr.usingLua ? `hl.dsp.workspace.toggle_special("${name}")` : `togglespecialworkspace ${name}`);
    }
}
