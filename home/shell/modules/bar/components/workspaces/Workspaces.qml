pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.components
import qs.services

StyledClippingRect {
    id: root

    required property ShellScreen screen
    required property bool fullscreen

    readonly property var monitor: Hypr.monitorFor(screen)

    // Omarchy per-monitor named workspaces (mmsbrggr.per-monitor-workspaces):
    // each monitor owns slots 1..shown as workspaces named "<key>:<slot>".
    // Keep in sync with monitor_key in that plugin's hypr/actions.lua and
    // Workspaces.qml: description follows the physical panel across replugs;
    // twin panels with identical descriptions get "@<connector>" appended.
    readonly property string prefix: {
        if (!monitor)
            return "";
        const description = monitor.description ?? "";
        if (description === "")
            return monitor.name ?? "";
        for (const other of Hypr.monitors.values) {
            if (other !== monitor && (other.description ?? "") === description)
                return `${description}@${monitor.name}`;
        }
        return description;
    }

    // Slot count is owned by the omarchy widget's state file — the same file
    // the SUPER+N keybindings read — so dots and keys cannot disagree.
    property int shown: 5

    // slot number (1..shown) -> live HyprlandWorkspace, for slots that exist.
    // Only exact "<prefix>:<digits>" names count; a parked workspace named for
    // another monitor, or trailing garbage after the number, must not claim a
    // slot.
    readonly property var slotWs: {
        const map = {};
        if (prefix === "")
            return map;
        const marker = `${prefix}:`;
        for (const ws of Hypr.workspaces.values) {
            const slot = slotOf(ws.name, marker);
            if (slot > 0 && slot <= shown)
                map[slot] = ws;
        }
        return map;
    }

    // Unplugging a monitor does not delete its workspaces: Hyprland parks them,
    // windows and all, on a surviving monitor. They carry another monitor's key
    // so they claim none of our slots, and a bar that drew only its own slots
    // left them unreachable except by SUPER+TAB. Everything living here that is
    // not one of our slots and not a special workspace is parked, sorted by id
    // so the order stays put as they come and go.
    readonly property var parkedWs: {
        if (prefix === "" || !monitor)
            return [];
        const marker = `${prefix}:`;
        const parked = [];
        for (const ws of Hypr.workspaces.values) {
            if (ws.monitor !== monitor || ws.name.startsWith("special:"))
                continue;
            const slot = slotOf(ws.name, marker);
            if (slot < 1 || slot > shown)
                parked.push(ws);
        }
        return parked.sort((a, b) => a.id - b.id);
    }

    // Entry space: exactly what this bar draws, in order — our slots 1..shown,
    // then whatever is parked here. The active indicator, the occupied pills,
    // the click target and the wheel ring all index this list, so a parked
    // workspace behaves like a slot everywhere except its label.
    readonly property var entries: {
        const list = [];
        for (let slot = 1; slot <= shown; slot++)
            list.push({
                name: slotName(slot),
                slot,
                parked: false,
                ws: slotWs[slot] ?? null
            });
        for (const ws of parkedWs)
            list.push({
                name: ws.name,
                slot: 0,
                parked: true,
                ws
            });
        return list;
    }

    readonly property int entryCount: entries.length

    readonly property bool onSpecial: monitor?.lastIpcObject.specialWorkspace?.name !== ""

    // Index into `entries` of the workspace this monitor is showing, or -1 for
    // a workspace this bar does not draw.
    readonly property int activeIdx: {
        const name = monitor?.activeWorkspace?.name ?? "";
        return name === "" ? -1 : entries.findIndex(e => e.name === name);
    }

    readonly property var occupied: entries.map(e => (e.ws?.lastIpcObject.windows ?? 0) > 0)

    property real blur: onSpecial ? 1 : 0

    function slotOf(name: string, marker: string): int {
        if (!name.startsWith(marker))
            return 0;
        const rest = name.slice(marker.length);
        return /^[1-9]\d*$/.test(rest) ? parseInt(rest, 10) : 0;
    }

    function slotName(slot: int): string {
        return `${prefix}:${slot}`;
    }

    function quoteLua(value: string): string {
        return `"${value.replace(/\\/g, "\\\\").replace(/"/g, '\\"')}"`;
    }

    // Focus an entry's workspace on this bar's monitor. Hyprland creates a
    // missing workspace on whichever monitor is focused, so focus travels to
    // the monitor first — atomically via one Lua snippet where available.
    function focusEntry(idx: int): void {
        const entry = entries[idx];
        if (!monitor || prefix === "" || !entry)
            return;
        if (Hypr.usingLua) {
            Hypr.dispatch(`function() hl.dispatch(hl.dsp.focus({ monitor = ${quoteLua(monitor.name)} })); hl.dispatch(hl.dsp.focus({ workspace = ${quoteLua(`name:${entry.name}`)} })) end`);
        } else {
            Hypr.dispatch(`focusmonitor ${monitor.name}`);
            Hypr.dispatch(`workspace name:${entry.name}`);
        }
    }

    // Is this monitor showing one of its own slots? A monitor that is not is a
    // monitor that has just come back: Hyprland hands a returning monitor a
    // fresh global workspace rather than the set it had, and a dock can put the
    // same panel on a different connector than last time, which leaves two
    // monitors showing each other's workspaces. Both read the same way here.
    function showsOwnSlot(): bool {
        if (prefix === "")
            return false;
        const slot = slotOf(monitor?.activeWorkspace?.name ?? "", `${prefix}:`);
        return slot > 0 && slot <= shown;
    }

    // The slot to come home to: the first that already exists, so a workspace
    // parked on another monitor while this one was away is carried back rather
    // than left there with its windows.
    function homeSlot(): int {
        for (let slot = 1; slot <= shown; slot++)
            if (slotWs[slot])
                return slot;
        return 1;
    }

    // Put this monitor back on its own workspaces. A stranded workspace is
    // carried over before it is focused — focusing it would send us to where it
    // is rather than bring it where it belongs — and the whole thing travels as
    // one Lua snippet so it is atomic, then hands focus back to the monitor that
    // had it. Ported from the omarchy widget, which does this while its own bar
    // is showing; ours took that bar's place.
    function adopt(): void {
        if (!monitor || prefix === "" || showsOwnSlot())
            return;

        const slot = homeSlot();
        const name = slotName(slot);
        const ws = slotWs[slot] ?? null;
        const stranded = ws && ws.monitor && ws.monitor !== monitor;

        if (Hypr.usingLua) {
            const carry = stranded ? `hl.dispatch(hl.dsp.workspace.move({ workspace = ${quoteLua(`name:${name}`)}, monitor = ${quoteLua(monitor.name)} })); ` : "";
            Hypr.dispatch(`function() local origin = hl.get_active_monitor(); ${carry}hl.dispatch(hl.dsp.focus({ monitor = ${quoteLua(monitor.name)} })); hl.dispatch(hl.dsp.focus({ workspace = ${quoteLua(`name:${name}`)} })); if origin then hl.dispatch(hl.dsp.focus({ monitor = origin.name })) end end`);
        } else {
            if (stranded)
                Hypr.dispatch(`moveworkspacetomonitor name:${name} ${monitor.name}`);
            Hypr.dispatch(`focusmonitor ${monitor.name}`);
            Hypr.dispatch(`workspace name:${name}`);
        }
    }

    // Wheel over the widget walks this monitor's entries, wrapping. Parked
    // workspaces are in the ring: reaching them is the point of drawing them,
    // and they are the same ring the plugin's SUPER+TAB walks.
    function cycle(step: int): void {
        if (entryCount < 2)
            return;
        const current = activeIdx >= 0 ? activeIdx : 0;
        focusEntry(((current + step) % entryCount + entryCount) % entryCount);
    }

    implicitWidth: Tokens.sizes.bar.innerWidth
    implicitHeight: layout.implicitHeight + Tokens.padding.small

    color: Colours.tPalette.m3surfaceContainer
    radius: Tokens.rounding.full

    // Two facts, one action. `prefix` changes when the panel behind this bar
    // changes — a connector swap, or this bar being new. `monitor` changes when
    // the monitor object itself is replaced, which is what a reconnect on the
    // same connector looks like.
    onPrefixChanged: adoptSettle.restart()
    onMonitorChanged: adoptSettle.restart()

    // Settle first: a dock brings several monitors up at once and Hyprland is
    // still placing them. adopt() re-checks rather than assumes when it fires.
    Timer {
        id: adoptSettle

        interval: 700
        onTriggered: root.adopt()
    }

    FileView {
        path: `${Quickshell.env("HOME")}/.local/state/omarchy/mmsbrggr.per-monitor-workspaces.lua`
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const match = /count\s*=\s*(\d+)/.exec(text());
            root.shown = match ? Math.max(1, parseInt(match[1], 10)) : 5;
        }
        onLoadFailed: root.shown = 5
    }

    Item {
        anchors.fill: parent
        scale: root.onSpecial ? 0.8 : 1
        opacity: root.onSpecial ? 0.5 : 1
        visible: !root.fullscreen

        layer.enabled: root.blur > 0
        layer.effect: MultiEffect {
            blurEnabled: true
            blur: root.blur
            blurMax: 32
        }

        Loader {
            asynchronous: true
            active: Config.bar.workspaces.occupiedBg

            anchors.fill: parent
            anchors.margins: Tokens.padding.extraSmall

            sourceComponent: OccupiedBg {
                workspaces: workspaces
                occupied: root.occupied
            }
        }

        ColumnLayout {
            id: layout

            anchors.centerIn: parent
            spacing: Math.floor(Tokens.spacing.extraSmall)

            Repeater {
                id: workspaces

                model: root.entryCount

                Workspace {
                    activeIdx: root.activeIdx
                    occupied: root.occupied
                    entries: root.entries
                }
            }
        }

        Loader {
            asynchronous: true
            anchors.horizontalCenter: parent.horizontalCenter
            active: Config.bar.workspaces.activeIndicator && root.activeIdx >= 0

            sourceComponent: ActiveIndicator {
                currentWsIdx: root.activeIdx
                workspaces: workspaces
                mask: layout
                fullscreen: root.fullscreen
            }
        }

        MouseArea {
            anchors.fill: layout
            onClicked: event => {
                const idx = (layout.childAt(event.x, event.y) as Workspace)?.index ?? -1;
                if (idx >= 0 && idx !== root.activeIdx)
                    root.focusEntry(idx);
            }
        }

        Behavior on scale {
            Anim {}
        }

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }

    Loader {
        id: specialWs

        asynchronous: true

        anchors.fill: parent
        anchors.margins: Tokens.padding.extraSmall

        active: opacity > 0

        scale: root.onSpecial ? 1 : 0.5
        opacity: root.onSpecial ? 1 : 0

        sourceComponent: SpecialWorkspaces {
            screen: root.screen
        }

        Behavior on scale {
            Anim {}
        }

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }

    Behavior on blur {
        Anim {
            type: Anim.StandardSmall
        }
    }
}
