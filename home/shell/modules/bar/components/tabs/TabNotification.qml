import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import Quickshell.Services.Notifications
import Caelestia.Config
import qs.components
import qs.services
import qs.utils

// The notification tab's face: the app's icon and name, then the summary, on
// one line. Short of room, the app name gives way first, down to a third of
// the line, then the summary. A critical one marks its icon in the error
// colour. Hover, clicks and expiry belong to the tab (see
// modules/bar/TabBar.qml).
RowLayout {
    id: root

    required property NotifData notif

    readonly property bool critical: notif?.urgency === NotificationUrgency.Critical
    readonly property string iconPath: notif?.appIcon ? Quickshell.iconPath(notif.appIcon, true) : ""
    readonly property real iconWidth: appIcon.visible ? appIcon.implicitWidth : fallbackIcon.implicitWidth
    // The width it takes with nothing cut short, which the tab sizes itself
    // from; its own implicit width follows the cut it is given.
    readonly property real naturalWidth: iconWidth + spacing + summary.implicitWidth + (app.visible ? spacing + app.implicitWidth : 0)
    // The width the two texts share, and the app name's part of it.
    readonly property real textRoom: width - iconWidth - spacing * (app.visible ? 2 : 1)
    readonly property real appWidth: app.visible ? Math.min(app.implicitWidth, Math.max(textRoom / 3, textRoom - summary.implicitWidth)) : 0

    spacing: Tokens.spacing.small

    IconImage {
        id: appIcon

        Layout.alignment: Qt.AlignVCenter

        visible: root.iconPath.length > 0 && !root.critical
        implicitSize: Tokens.font.icon.medium.pointSize * 1.4
        source: root.iconPath
        asynchronous: true
    }

    MaterialIcon {
        id: fallbackIcon

        Layout.alignment: Qt.AlignVCenter

        visible: root.iconPath.length === 0 || root.critical
        text: Icons.getNotifIcon(root.notif?.summary ?? "", root.notif?.urgency ?? NotificationUrgency.Normal)
        color: root.critical ? Colours.palette.m3error : Colours.palette.m3primary
    }

    StyledText {
        id: app

        Layout.alignment: Qt.AlignVCenter
        Layout.preferredWidth: root.appWidth

        visible: text.length > 0
        text: root.notif?.appName ?? ""
        color: Colours.palette.m3onSurfaceVariant
        elide: Text.ElideRight
    }

    StyledText {
        id: summary

        Layout.alignment: Qt.AlignVCenter
        Layout.preferredWidth: Math.max(0, Math.min(implicitWidth, root.textRoom - root.appWidth))

        text: root.notif?.summary ?? ""
        color: Colours.palette.m3onSurface
        elide: Text.ElideRight
    }
}
