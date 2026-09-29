import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia
import qs.components.misc
import qs.services
import qs.modules.nexus

Scope {
    id: root

    property bool launcherInterrupted
    readonly property bool hasFullscreen: Hypr.focusedWorkspace?.toplevels.values.some(t => t.lastIpcObject.fullscreen > 1) ?? false

    // Detachable nexus pages for the "popouts" IPC. Keep in sync with the
    // nexus page list in bar/popouts/Wrapper.qml (nState.currentPageIdx
    // indexes this same set).
    readonly property list<string> popoutModes: ["appearance", "network", "bluetooth", "audio"]

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "nexus"
        description: "Open nexus"
        onPressed: WindowFactory.create()
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "showall"
        description: "Toggle launcher, dashboard and osd"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const v = ShellState.forActive();
            v.launcher = v.dashboard = v.osd = v.utilities = !(v.launcher || v.dashboard || v.osd || v.utilities);
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "dashboard"
        description: "Toggle dashboard"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            screenState.dashboardKeyboard = !screenState.dashboard;
            screenState.dashboard = !screenState.dashboard;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "session"
        description: "Toggle session menu"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            screenState.session = !screenState.session;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "launcher"
        description: "Toggle launcher"
        onPressed: root.launcherInterrupted = false
        onReleased: {
            if (!root.launcherInterrupted && !root.hasFullscreen) {
                const screenState = ShellState.forActive();
                screenState.launcher = !screenState.launcher;
            }
            root.launcherInterrupted = false;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "launcherInterrupt"
        description: "Interrupt launcher keybind"
        onPressed: root.launcherInterrupted = true
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "sidebar"
        description: "Toggle sidebar"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            screenState.sidebar = !screenState.sidebar;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "utilities"
        description: "Toggle utilities"
        onPressed: {
            if (root.hasFullscreen)
                return;
            const screenState = ShellState.forActive();
            screenState.utilities = !screenState.utilities;
        }
    }

    IpcHandler {
        function toggle(drawer: string): void {
            if (list().split("\n").includes(drawer)) {
                if (root.hasFullscreen && ["launcher", "menu", "session", "dashboard", "tasks", "messages", "calendar", "pomodoro"].includes(drawer))
                    return;
                const screenState = ShellState.forActive();
                // A dashboard asked for by name is a deliberate open, so it
                // takes the keyboard; one that drifts open under the pointer
                // does not (see ScreenState.dashboardKeyboard).
                if (drawer === "dashboard")
                    screenState.dashboardKeyboard = !screenState.dashboard;
                // The equaliser is a face of the OSD rather than a drawer of
                // its own, so asking for it has to open the OSD with it. On
                // the way out the OSD goes first: the face latch in
                // modules/osd/Wrapper.qml only holds while the panel is no
                // longer active, and without that order the sliders swap back
                // to volume halfway through the exit animation.
                if (drawer === "osdEqualiser") {
                    if (screenState.osdEqualiser) {
                        screenState.osd = false;
                        screenState.osdEqualiser = false;
                    } else {
                        screenState.osdEqualiser = true;
                        screenState.osd = true;
                    }
                    return;
                }
                screenState[drawer] = !screenState[drawer];
            } else {
                console.warn(lc, `Drawer "${drawer}" does not exist`);
            }
        }

        function list(): string {
            const screenState = ShellState.forActive();
            // dashboardKeyboard is an internal flag, not a drawer, and this
            // list is both the catalogue and the guard for toggle().
            return Object.keys(screenState).filter(k => typeof screenState[k] === "boolean" && k !== "dashboardKeyboard").join("\n");
        }

        function isOpen(drawer: string): string {
            const screenState = ShellState.forActive();
            if (typeof screenState[drawer] !== "boolean")
                return "unknown";
            return screenState[drawer] ? "1" : "0";
        }

        target: "drawers"
    }

    IpcHandler {
        function open(): void {
            WindowFactory.create();
        }

        target: "nexus"
    }

    IpcHandler {
        function toggle(mode: string): void {
            if (!root.popoutModes.includes(mode)) {
                console.warn(lc, `Popout "${mode}" does not exist`);
                return;
            }
            if (root.hasFullscreen)
                return;
            ShellState.forActive().popoutToggleRequested(mode);
        }

        function list(): string {
            return root.popoutModes.join("\n");
        }

        target: "popouts"
    }

    IpcHandler {
        function info(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Info);
        }

        function success(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Success);
        }

        function warn(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Warning);
        }

        function error(title: string, message: string, icon: string): void {
            Toaster.toast(title, message, icon, Toast.Error);
        }

        target: "toaster"
    }

    LoggingCategory {
        id: lc

        name: "caelestia.qml.shortcuts"
        defaultLogLevel: LoggingCategory.Info
    }
}
