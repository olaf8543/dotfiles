pragma ComponentBehavior: Bound

import "emoji.js" as EmojiList
import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

// The full emoji list: type to narrow it by name, enter takes the one under
// the cursor. What it is taken for is the panel's business -- inserting it in
// the reply box, or reacting with it.
//
// It takes the keyboard while it is up, so the letters that filter cannot also
// land in the message being written.
StyledRect {
    id: root

    readonly property int columns: 12
    readonly property int cellSize: 34

    // How much of the list is on screen at once. Four rows is enough to show
    // that a search worked without taking the thread's half of the panel.
    readonly property int visibleRows: 4

    // How many matches are kept. A picker is for finding one emoji rather than
    // for reading every match, and a `GridView` handed a model of thousands
    // converts the whole array again on every keystroke, which is what made
    // typing here lag.
    readonly property int maxMatches: 120

    // How long typing has to stop before the list is searched again, so a
    // burst of keys costs one search rather than one per key.
    readonly property int searchDelay: 60

    // What the emoji is being picked for, which is all that differs between
    // inserting one and reacting with one.
    property bool reacting

    // The emoji whose names match what has been typed. Shape:
    // [[emoji, name]], e.g. [["\u{1f44d}", "thumbs up sign"]].
    property var matches: root.search("")

    signal picked(emoji: string)
    signal cancelled

    // The first `maxMatches` emoji whose names contain every typed word, so
    // "cat face" narrows the way a person expects rather than widening to
    // either word.
    function search(query: string): var {
        const words = query.trim().toLowerCase().split(/\s+/).filter(word => word.length > 0);
        const found = [];
        for (const entry of EmojiList.emoji) {
            if (words.every(word => entry[1].includes(word)))
                found.push(entry);
            if (found.length === maxMatches)
                break;
        }
        return found;
    }

    function pickCurrent(): void {
        const entry = matches[grid.currentIndex];
        if (entry)
            picked(entry[0]);
    }

    // Handle one keypress, and report whether it was the picker's rather than
    // one of the filter field's own.
    function handleKey(event: var): bool {
        if (event.key === Qt.Key_Escape) {
            cancelled();
            return true;
        }
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            pickCurrent();
            return true;
        }
        const step = cursorStep(event.key);
        if (step === 0)
            return false;
        grid.currentIndex = Math.max(0, Math.min(matches.length - 1, grid.currentIndex + step));
        grid.positionViewAtIndex(grid.currentIndex, GridView.Contain);
        return true;
    }

    // How far a key moves the cursor, 0 for a key that does not move it.
    function cursorStep(key: int): int {
        if (key === Qt.Key_Right || key === Qt.Key_Tab)
            return 1;
        if (key === Qt.Key_Left || key === Qt.Key_Backtab)
            return -1;
        if (key === Qt.Key_Down)
            return columns;
        if (key === Qt.Key_Up)
            return -columns;
        return 0;
    }

    implicitHeight: layout.implicitHeight + Tokens.padding.small * 2

    color: Colours.palette.m3surfaceContainer
    radius: Tokens.rounding.large

    onMatchesChanged: grid.currentIndex = 0

    ColumnLayout {
        id: layout

        anchors.fill: parent
        anchors.margins: Tokens.padding.small

        spacing: Tokens.spacing.small

        StyledTextField {
            id: filter

            Layout.fillWidth: true

            type: StyledTextField.Filled
            placeholderText: root.reacting ? qsTr("React with an emoji") : qsTr("Search emoji")

            focus: true

            Component.onCompleted: forceActiveFocus()

            onTextChanged: searchDebounce.restart()

            Keys.onPressed: event => {
                event.accepted = root.handleKey(event);
            }

            Timer {
                id: searchDebounce

                interval: root.searchDelay
                onTriggered: root.matches = root.search(filter.text)
            }
        }

        GridView {
            id: grid

            Layout.fillWidth: true
            Layout.preferredHeight: root.cellSize * root.visibleRows

            model: root.matches
            cellWidth: Math.floor(width / root.columns)
            cellHeight: root.cellSize
            clip: true

            delegate: Item {
                id: option

                required property int index
                required property var modelData

                implicitWidth: grid.cellWidth
                implicitHeight: grid.cellHeight

                StyledRect {
                    anchors.fill: parent
                    anchors.margins: 1

                    color: option.index === grid.currentIndex ? Colours.palette.m3primaryContainer : "transparent"
                    radius: Tokens.rounding.small

                    StateLayer {
                        radius: parent.radius
                        onClicked: {
                            grid.currentIndex = option.index;
                            root.pickCurrent();
                        }
                    }

                    StyledText {
                        anchors.centerIn: parent

                        text: option.modelData[0]
                        font: Tokens.font.body.medium
                    }
                }
            }
        }
    }
}
