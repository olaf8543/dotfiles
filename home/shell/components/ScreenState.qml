import Quickshell

PersistentProperties {
    required property ShellScreen modelData

    // Drawer visibilities
    property bool bar
    property bool osd
    property bool session
    property bool launcher
    property bool dashboard
    property bool utilities
    property bool sidebar
    property bool tasks
    property bool messages
    property bool calendar
    property bool pomodoro
    property bool menu

    // Whether the OSD is showing the equaliser instead of the volume and
    // brightness sliders. Toggled by the "equaliser" shortcut; it also keeps
    // the OSD from hiding on its timer or when the pointer leaves, because a
    // panel opened to be typed at should not vanish under the user.
    property bool osdEqualiser

    // Dashboard state. The open tab is deliberately absent: it lives in
    // modules/dashboard/Content.qml, which the drawer destroys on close, so
    // every open starts on the first tab instead of scrolling to wherever the
    // last one left off.
    property date dashboardDate: new Date()

    // The dashboard was opened deliberately (its keybind or the "drawers"
    // IPC), not by the top-edge hover, so it may hold the keyboard and answer
    // to h/l. Set in modules/Shortcuts.qml, cleared when the dashboard closes
    // in modules/drawers/Interactions.qml.
    property bool dashboardKeyboard

    // The text the launcher opens with, for a caller that wants a mode rather
    // than an empty search: the menu's Theme row asks for the theme carousel
    // this way. Consumed and cleared by the search bar in
    // modules/launcher/Content.qml on the way in.
    property string launcherQuery

    // Asks this screen's popout layer to toggle a detached nexus page
    // (mode: "appearance" | "network" | "bluetooth" | "audio").
    // Emitted by the "popouts" IPC; handled in drawers/ContentWindow.qml.
    signal popoutToggleRequested(mode: string)
}
