pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services

// Every key the panel answers to, shown on `?`.
//
// Nothing on the panel says what the keys are otherwise, on purpose: a hint
// printed across the top is only useful the first few times it is read.
//
// Any key at all puts it away again, because a sheet that has to be worked out
// to close is a poor way of being told what keys do. The panel owns that: the
// sheet deliberately does not take the keyboard, since it has nothing of its
// own to do with it.
StyledRect {
    id: root

    // How wide the key column is, so every description starts at the same
    // place down the sheet. Wide enough for the longest pair of keys in it,
    // which is `ctrl+d / ctrl+u`.
    readonly property int keyWidth: 160

    // What one line of a section is: [keys, what they do]. Each section is a
    // property of its own, so the table stays legible after the formatter has
    // collapsed every array in this file onto one line.
    readonly property var listKeys: [["j / k", qsTr("move down / up")], ["g / G", qsTr("jump to the top / bottom")], ["enter", qsTr("open the thread")], ["r", qsTr("re-read, or retry what went wrong")], ["R", qsTr("rebuild the session Google rejected")], ["escape", qsTr("close the panel")]]
    readonly property var insertKeys: [["enter", qsTr("send")], ["shift+enter", qsTr("a new line, and no send")], ["ctrl+v", qsTr("paste, or attach the clipboard's picture")], ["ctrl+e", qsTr("emoji picker")], ["ctrl+o", qsTr("attach a file by path")], ["ctrl+d / ctrl+u", qsTr("scroll half a screen")], ["page down / up", qsTr("scroll a whole screen")], ["ctrl+/", qsTr("this sheet")], ["escape", qsTr("stop typing, cursor on the newest")]]
    readonly property var normalKeys: [["j / k", qsTr("move the cursor down / up")], ["g / G", qsTr("the oldest / newest message")], ["ctrl+d / ctrl+u", qsTr("half a screen, cursor along")], ["ctrl+f / ctrl+b", qsTr("a whole screen, cursor along")], ["y", qsTr("copy the text, or the file's path")], ["o, enter", qsTr("open the attachment")], ["e", qsTr("react to it")], ["a", qsTr("reply to it, on an RCS thread")], ["d d", qsTr("delete it, on the phone as well")], ["i", qsTr("back to typing")], ["r", qsTr("re-read the thread")], ["R", qsTr("rebuild the session Google rejected")], ["q", qsTr("back to the list")], ["escape", qsTr("drop the reply, then back to the list")], ["?", qsTr("this sheet")]]
    readonly property var reactionKeys: [["h / l", qsTr("walk the emoji")], ["1 - 9", qsTr("reach one outright")], ["enter", qsTr("send it, or take it back")], ["/", qsTr("every other emoji")], ["escape", qsTr("close it")]]
    readonly property var pointerActions: [[qsTr("click a row"), qsTr("open the thread")], [qsTr("click a bubble"), qsTr("cursor on it, keys act on it")], [qsTr("click the reply box"), qsTr("back to typing")], [qsTr("hover a bubble"), qsTr("shows the react button")], [qsTr("click the button"), qsTr("react to that message")], [qsTr("click a chip"), qsTr("send it, or take it back")]]

    // The sheet, as [[section, lines]].
    readonly property var sections: [[qsTr("The thread list"), listKeys], [qsTr("Typing (Insert)"), insertKeys], [qsTr("Moving around (Normal)"), normalKeys], [qsTr("In the reaction picker"), reactionKeys], [qsTr("With the pointer"), pointerActions]]

    signal cancelled

    color: Colours.palette.m3surfaceContainer
    radius: Tokens.rounding.large

    // A click anywhere puts it away, which is what a pointer expects of a
    // sheet laid over what it was reading.
    StateLayer {
        radius: root.radius
        onClicked: root.cancelled()
    }

    // Scrolls, because the sheet is as tall as it is and the panel is as tall
    // as the screen: a short screen would otherwise cut the last section off
    // with nothing to say it was there.
    VerticalFadeFlickable {
        anchors.fill: parent
        anchors.margins: Tokens.padding.large

        contentHeight: layout.implicitHeight
        clip: true

        ColumnLayout {
            id: layout

            width: parent.width

            spacing: Tokens.spacing.medium

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.small

                StyledText {
                    Layout.fillWidth: true
                    text: qsTr("Keys")
                    font: Tokens.font.title.medium
                }

                IconButton {
                    icon: "close"
                    type: IconButton.Text
                    onClicked: root.cancelled()
                }
            }

            Repeater {
                model: root.sections

                ColumnLayout {
                    id: section

                    required property var modelData

                    Layout.fillWidth: true
                    spacing: Tokens.spacing.extraSmall

                    StyledText {
                        Layout.fillWidth: true
                        text: section.modelData[0]
                        font: Tokens.font.label.medium
                        color: Colours.palette.m3primary
                    }

                    Repeater {
                        model: section.modelData[1]

                        RowLayout {
                            id: line

                            required property var modelData

                            Layout.fillWidth: true
                            spacing: Tokens.spacing.small

                            StyledText {
                                Layout.preferredWidth: root.keyWidth
                                text: line.modelData[0]
                                font: Tokens.font.mono.small
                                color: Colours.palette.m3onSurface
                                elide: Text.ElideRight
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: line.modelData[1]
                                font: Tokens.font.label.small
                                color: Colours.palette.m3onSurfaceVariant
                                elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
        }
    }
}
