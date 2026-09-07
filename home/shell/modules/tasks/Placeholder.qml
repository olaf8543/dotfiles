pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

// What fills the board's space before there is a board: the first fetch, or
// the reason there will not be one.
Item {
    id: root

    required property bool loading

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
            text: "cloud_off"
            fontStyle: Tokens.font.icon.builders.extraLarge.scale(2).build()
            color: Colours.palette.m3error
        }

        StyledText {
            Layout.alignment: Qt.AlignHCenter
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            text: root.loading ? qsTr("Reading your task lists…") : Tasks.failure
            font: Tokens.font.body.medium
            color: Colours.palette.m3onSurfaceVariant
            wrapMode: Text.WordWrap
        }

        StyledText {
            Layout.alignment: Qt.AlignHCenter
            visible: !root.loading
            text: qsTr("Run `gtasks login` in a terminal, then press r")
            font: Tokens.font.body.small
            color: Colours.palette.m3onSurfaceVariant
        }
    }
}
