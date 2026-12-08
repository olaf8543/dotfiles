import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

// The left tab's minimised windows: a glyph and how many there are. Hovering
// lists them (the "minimized" popout); clicking shows them where they are, as
// the special workspace they really are.
Item {
    id: root

    readonly property color colour: Colours.palette.m3onSurfaceVariant

    implicitWidth: content.implicitWidth
    implicitHeight: content.implicitHeight

    StateLayer {
        // Cursed workaround to make the hit area larger than the parent
        anchors.fill: undefined
        anchors.centerIn: parent
        implicitWidth: root.implicitWidth + Tokens.padding.small
        implicitHeight: root.implicitHeight + Tokens.padding.extraSmall
        radius: Tokens.rounding.full
        onClicked: MinimizedWindows.togglePeek()
    }

    RowLayout {
        id: content

        anchors.centerIn: parent
        spacing: Tokens.spacing.extraSmall

        MaterialIcon {
            Layout.alignment: Qt.AlignVCenter

            text: "call_to_action"
            color: root.colour
        }

        StyledText {
            Layout.alignment: Qt.AlignVCenter

            animate: true
            text: MinimizedWindows.count
            color: root.colour
        }
    }
}
