import QtQuick

QtObject {
    property string currentName
    property bool hasCurrent
    // The widest the popout may grow, padding included. Unbounded beside the
    // vertical bar; dropping out of a tab, the room on that tab's side of the
    // centre tab (see TabBar.popoutRoom).
    property real room: Infinity

    signal detachRequested(mode: string)
}
