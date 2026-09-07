pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

// What fills the list's space before there is a list: the first fetch, an
// empty inbox, or the reason there will not be one.
Item {
    id: root

    required property bool loading
    required property bool failed
    required property string message

    // What to do about it, under the message. "" for a state there is nothing
    // to do about.
    required property string hint

    ColumnLayout {
        anchors.centerIn: parent
        width: Math.min(parent.width - Tokens.padding.extraLarge * 2, 420)
        spacing: Tokens.spacing.medium

        LoadingIndicator {
            Layout.alignment: Qt.AlignHCenter
            visible: root.loading
            implicitSize: Tokens.sizes.dashboard.logoSize * 2
        }

        MaterialIcon {
            Layout.alignment: Qt.AlignHCenter
            visible: !root.loading
            text: root.failed ? "cloud_off" : "forum"
            fontStyle: Tokens.font.icon.builders.extraLarge.scale(2).build()
            color: root.failed ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant
        }

        StyledText {
            Layout.alignment: Qt.AlignHCenter
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: root.loading ? (Messages.reauthing ? qsTr("Reconnecting to Google…") : qsTr("Reading your conversations…")) : root.message
            font: Tokens.font.body.medium
            color: Colours.palette.m3onSurfaceVariant
            wrapMode: Text.WordWrap
        }

        StyledText {
            Layout.alignment: Qt.AlignHCenter
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            visible: !root.loading && root.hint !== ""
            text: root.hint
            font: Tokens.font.body.small
            color: Colours.palette.m3onSurfaceVariant
            wrapMode: Text.WordWrap
        }
    }
}
