pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Widgets
import Caelestia.Config
import qs.components
import qs.services
import qs.utils

Column {
    id: root

    // A dedicated size token would need a plugin rebuild (see tokens.hpp), so
    // the width lives here: enough for a window title, no wider than the other
    // bar popouts.
    readonly property int listWidth: 320

    spacing: Tokens.spacing.small
    width: listWidth

    StyledText {
        text: qsTr("Minimized")
        color: Colours.palette.m3onSurfaceVariant
        font: Tokens.font.body.small
    }

    StyledText {
        visible: MinimizedWindows.count === 0

        text: qsTr("Nothing minimized")
        color: Colours.palette.m3onSurfaceVariant
    }

    Repeater {
        model: ScriptModel {
            values: MinimizedWindows.windows
        }

        Item {
            id: entry

            required property HyprlandToplevel modelData

            // Column owns the vertical placement, so the row takes its width
            // from the list rather than anchoring to a parent it must not
            // anchor to.
            width: root.width
            implicitHeight: details.implicitHeight + Tokens.padding.small * 2

            StateLayer {
                radius: Tokens.rounding.small
                onClicked: MinimizedWindows.restore(entry.modelData)
            }

            RowLayout {
                id: details

                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                anchors.leftMargin: Tokens.padding.small
                anchors.rightMargin: Tokens.padding.small

                spacing: Tokens.spacing.medium

                IconImage {
                    asynchronous: true
                    Layout.alignment: Qt.AlignVCenter
                    implicitSize: labels.implicitHeight
                    source: Icons.getAppIcon(entry.modelData.lastIpcObject.class ?? "", "image-missing")
                }

                ColumnLayout {
                    id: labels

                    Layout.fillWidth: true
                    spacing: 0

                    StyledText {
                        Layout.fillWidth: true
                        text: entry.modelData.title
                        elide: Text.ElideRight
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: entry.modelData.lastIpcObject.class ?? ""
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.body.small
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }
}
