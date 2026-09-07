import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

Item {
    id: root

    implicitWidth: content.implicitWidth
    implicitHeight: content.implicitHeight

    StateLayer {
        // Cursed workaround to make the hit area larger than the parent
        anchors.fill: undefined
        anchors.centerIn: parent
        implicitWidth: root.implicitWidth + Tokens.padding.small
        implicitHeight: root.implicitHeight + Tokens.padding.small
        radius: Tokens.rounding.full
        // Hovering lists them (see the "minimized" popout); clicking shows
        // them where they are, as the special workspace they really are.
        onClicked: MinimizedWindows.togglePeek()
    }

    ColumnLayout {
        id: content

        anchors.centerIn: parent
        spacing: 0

        MaterialIcon {
            Layout.alignment: Qt.AlignHCenter

            text: "minimize"
            color: Colours.palette.m3onSurface
        }

        StyledText {
            Layout.alignment: Qt.AlignHCenter

            animate: true
            text: MinimizedWindows.count
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.body.small
        }
    }
}
