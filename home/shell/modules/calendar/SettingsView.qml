pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services

// What the panel shows and what it hides, in place of the agenda.
//
// Every row is the same shape -- a label and a switch -- so one cursor walks
// the three preferences and the calendar list alike. Hiding a calendar happens
// in the shell rather than in the sync, so bringing one back is instant.
ColumnLayout {
    id: root

    // [{kind, label, value, id?, colour?}], built by the panel.
    required property var rows
    required property int selectedIndex

    signal rowToggled(index: int)

    spacing: Tokens.spacing.extraSmall

    StyledText {
        Layout.fillWidth: true
        text: qsTr("Calendar settings")
        font: Tokens.font.label.medium
        color: Colours.palette.m3primary
    }

    VerticalFadeListView {
        Layout.fillWidth: true
        Layout.fillHeight: true

        model: root.rows
        spacing: Tokens.spacing.extraSmall
        clip: true

        delegate: StyledRect {
            id: row

            required property var modelData
            required property int index

            readonly property bool selected: index === root.selectedIndex

            // qmllint disable missing-property
            width: ListView.view.width
            // qmllint enable missing-property
            implicitHeight: rowLayout.implicitHeight + Tokens.padding.small * 2

            color: selected ? Colours.palette.m3secondaryContainer : "transparent"
            radius: Tokens.rounding.small

            StateLayer {
                radius: parent.radius
                onClicked: root.rowToggled(row.index)
            }

            RowLayout {
                id: rowLayout

                anchors.fill: parent
                anchors.leftMargin: Tokens.padding.small
                anchors.rightMargin: Tokens.padding.small
                spacing: Tokens.spacing.small

                StyledRect {
                    Layout.alignment: Qt.AlignVCenter
                    visible: row.modelData.kind === "calendar"

                    implicitWidth: 8
                    implicitHeight: 8
                    radius: Tokens.rounding.full
                    color: row.modelData.colour || Colours.palette.m3onSurface
                    opacity: row.modelData.value ? 1 : 0.4
                }

                StyledText {
                    Layout.fillWidth: true
                    text: row.modelData.label
                    font: Tokens.font.body.small
                    color: Colours.palette.m3onSurface
                    elide: Text.ElideRight
                }

                StyledSwitch {
                    Layout.alignment: Qt.AlignVCenter
                    checked: row.modelData.value
                    onToggled: root.rowToggled(row.index)
                }
            }
        }
    }
}
