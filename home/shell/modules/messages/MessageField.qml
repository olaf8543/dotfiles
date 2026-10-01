pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Templates as T
import Caelestia.Config
import qs.components
import qs.services

// The reply box itself, a filled field that holds more than one line.
//
// A text often runs to several lines, and the single-line field this replaces
// showed one of them: everything that scrolled past the left edge was gone
// until the caret went back for it. This grows a line at a time up to
// `visibleLines` and scrolls after that, so what is about to be sent can be
// read before it is.
//
// Enter sends and shift+enter breaks the line, which is the arrangement every
// other messaging app has taught. The panel is offered every key before the
// box acts on it -- see the comment on `keyPressed` -- so the keys that are
// the panel's own still reach it from in here.
Item {
    id: root

    property alias text: area.text
    property alias cursorPosition: area.cursorPosition

    // Drawn over the first line while there is nothing in the box. The filled
    // fields elsewhere float their label up to the top edge instead, which a
    // box this tall has no room for.
    property string placeholderText

    readonly property bool empty: area.text.trim().length === 0

    readonly property int horizontalPadding: Tokens.padding.large
    readonly property int verticalPadding: Tokens.padding.large

    // How tall the box grows before it scrolls what it cannot show.
    readonly property int visibleLines: 6

    // What one line measures, taken from the text itself so it follows the
    // font. An empty box still counts as a line.
    readonly property real lineHeight: area.contentHeight / Math.max(1, area.lineCount)

    readonly property int radius: Math.min(horizontalPadding, Tokens.rounding.small)

    // Enter on a box the panel has not already spoken for.
    signal accepted

    // ctrl+v, which is the box asking what is on the clipboard rather than the
    // box pasting: a picture is attached and anything else is typed in. The
    // composer decides which, since only it can hold an attachment.
    signal pasteRequested

    // Every key, before the box acts on it. Qt binds some of them inside a
    // text field -- ctrl+k deletes to the end of the line -- so a panel key
    // has to be taken here or it never arrives.
    signal keyPressed(event: var)

    // The text has the keyboard, from a click or from the panel handing it
    // over. Either way the thread is in Insert mode now.
    signal focusTaken

    function clear(): void {
        area.clear();
    }

    // Paste the clipboard's text, for the ctrl+v the composer found no picture
    // for.
    function pasteText(): void {
        area.paste();
    }

    function insertText(text: string): void {
        if (area.selectedText.length > 0)
            area.remove(area.selectionStart, area.selectionEnd);
        area.insert(area.cursorPosition, text);
    }

    function newLine(): void {
        insertText("\n");
    }

    function moveCursorToEnd(): void {
        area.cursorPosition = area.length;
    }

    implicitHeight: box.implicitHeight

    // Focus arrives on the box from the panel and from the pickers handing the
    // keyboard back, and has to reach the text rather than stop here.
    onActiveFocusChanged: if (activeFocus)
        area.forceActiveFocus()

    StyledRect {
        id: box

        anchors.fill: parent

        implicitHeight: Math.min(area.contentHeight, root.visibleLines * root.lineHeight) + root.verticalPadding * 2
        color: area.activeFocus ? Colours.tPalette.m3surfaceContainerHighest : Colours.tPalette.m3surfaceContainerHigh
        topLeftRadius: root.radius
        topRightRadius: root.radius

        Behavior on implicitHeight {
            Anim {}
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

                // As tall as the text is, because a text area shorter than its
                // own text draws only the lines that fit.
                width: flick.width
                height: Math.max(contentHeight, flick.height)

                color: Colours.palette.m3onSurface
                selectionColor: Qt.alpha(Colours.palette.m3primary, 0.4)
                selectedTextColor: color
                font: Tokens.font.body.small
                wrapMode: TextEdit.Wrap
                selectByMouse: true

                onCursorRectangleChanged: flick.revealCaret()
                onActiveFocusChanged: if (activeFocus)
                    root.focusTaken()

                Keys.onPressed: event => {
                    root.keyPressed(event);
                    if (event.accepted)
                        return;
                    const shift = (event.modifiers & Qt.ShiftModifier) !== 0;
                    const control = (event.modifiers & Qt.ControlModifier) !== 0;
                    const enter = event.key === Qt.Key_Return || event.key === Qt.Key_Enter;
                    if (enter && !control) {
                        event.accepted = true;
                        // The line break is put in from here rather than left
                        // to the text area, which drops a Return carrying any
                        // modifier a keyboard happens to report alongside
                        // shift.
                        if (shift)
                            root.newLine();
                        else
                            root.accepted();
                    } else if (control && !shift && event.key === Qt.Key_V) {
                        event.accepted = true;
                        root.pasteRequested();
                    }
                }

                StyledText {
                    anchors.left: parent.left
                    anchors.top: parent.top

                    visible: area.length === 0
                    text: root.placeholderText
                    font: area.font
                    color: area.activeFocus ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
                }
            }
        }
    }

    // The line along the bottom that says which of the two fields has the
    // keyboard, the way the filled fields elsewhere do.
    StyledRect {
        anchors.left: box.left
        anchors.right: box.right
        anchors.bottom: box.bottom

        implicitHeight: area.activeFocus ? 2 : 1
        color: area.activeFocus ? Colours.palette.m3primary : Colours.palette.m3outline

        Behavior on implicitHeight {
            Anim {}
        }
    }
}
