pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Caelestia.Config
import qs.components
import qs.services

// The one field of the task form that holds more than a line.
//
// Google keeps a task's notes with their newlines in, so a field that could
// not hold them would flatten a checklist into one run of words the moment
// the task was edited. Enter therefore breaks a line here instead of saving,
// which is what ctrl+s is for, and tab has to be answered by hand because a
// text area would otherwise type it.
Item {
    id: root

    property alias text: area.text

    // Drawn over the top border, where the single-line fields put their own
    // label once there is something in them.
    required property string label

    // The surface this field is drawn on, which the label repaints behind
    // itself to cover the stretch of border it sits over.
    property color surfaceColour: Colours.palette.m3surfaceContainerHigh

    // Where tab and shift+tab go from here.
    property Item nextField
    property Item previousField

    readonly property int horizontalPadding: Tokens.padding.large
    readonly property int verticalPadding: Tokens.padding.medium

    // How tall the box grows before it scrolls what it cannot show.
    readonly property int visibleLines: 6

    // What one line of the notes measures, taken from the notes themselves so
    // it follows the font. An empty field still counts as a line.
    readonly property real lineHeight: area.contentHeight / Math.max(1, area.lineCount)

    function clear(): void {
        area.clear();
    }

    implicitHeight: box.implicitHeight

    // The overlay hands focus to the sheet and the sheet hands it on, so what
    // arrives here has to reach the text rather than stop at the box.
    onActiveFocusChanged: if (activeFocus)
        area.forceActiveFocus()

    StyledRect {
        id: box

        anchors.fill: parent

        implicitHeight: Math.min(area.contentHeight, root.visibleLines * root.lineHeight) + root.verticalPadding * 2
        color: "transparent"
        radius: Tokens.rounding.small
        border.width: area.activeFocus ? 2 : 1
        border.color: area.activeFocus ? Colours.palette.m3primary : Colours.palette.m3outline

        Behavior on border.color {
            CAnim {}
        }

        Flickable {
            id: flick

            // Follow the caret past the bottom of the box rather than typing
            // out of sight.
            function revealCaret(): void {
                const caret = area.cursorRectangle;
                if (caret.y < contentY)
                    contentY = caret.y;
                else if (caret.y + caret.height > contentY + height)
                    contentY = caret.y + caret.height - height;
            }

            anchors.fill: parent
            anchors.leftMargin: root.horizontalPadding
            anchors.rightMargin: root.horizontalPadding
            anchors.topMargin: root.verticalPadding
            anchors.bottomMargin: root.verticalPadding

            clip: true
            contentWidth: width
            contentHeight: area.height
            interactive: contentHeight > height
            boundsBehavior: Flickable.StopAtBounds

            T.TextArea {
                id: area

                // As tall as the notes are, because a text area shorter than
                // its own text draws only the lines that fit.
                width: flick.width
                height: Math.max(contentHeight, flick.height)

                color: Colours.palette.m3onSurface
                selectionColor: Qt.alpha(Colours.palette.m3primary, 0.4)
                selectedTextColor: color
                font: Tokens.font.body.small
                wrapMode: TextEdit.Wrap
                selectByMouse: true

                onCursorRectangleChanged: flick.revealCaret()

                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Tab)
                        root.nextField?.forceActiveFocus();
                    else if (event.key === Qt.Key_Backtab)
                        root.previousField?.forceActiveFocus();
                    else
                        return;
                    event.accepted = true;
                }
            }
        }
    }

    StyledText {
        anchors.left: box.left
        anchors.verticalCenter: box.top
        anchors.leftMargin: root.horizontalPadding

        text: root.label
        font: Tokens.font.label.small
        color: area.activeFocus ? Colours.palette.m3primary : Colours.palette.m3outline

        // The border runs behind the label, which is why the label brings its
        // own patch of the surface with it.
        StyledRect {
            anchors.fill: parent
            anchors.leftMargin: -Tokens.spacing.extraSmall
            anchors.rightMargin: -Tokens.spacing.extraSmall
            z: -1
            color: root.surfaceColour
        }
    }
}
