pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

// The board: a row of list cards, and the keyboard that drives them.
//
// Every keystroke goes to gtasks under the name its key map is written in, so
// what a key does here is what the same key does in the TUI, including keys
// the user has rebound. Escape and whatever runs `quit` are the exceptions:
// they close a panel rather than an app (see handleKey).
Item {
    id: root

    required property ScreenState screenState
    required property real maxHeight
    required property real maxWidth

    readonly property int padding: Tokens.padding.large

    // Wide enough for a task's name and its date beside it, which is the same
    // thing the TUI's minimum card width buys.
    readonly property int cardWidth: Config.omarchy.tasks.cardWidth
    readonly property int cardSpacing: Tokens.spacing.small

    // Room either side of the cards for the chevrons that point at the lists
    // scrolled off the end, so they never sit over a task.
    readonly property int chevronGutter: Tokens.padding.extraLarge

    // Cards on screen at once before the row starts scrolling.
    readonly property int cardsShown: Math.max(1, Math.min(Tasks.cards.length, Math.floor((maxWidth - padding * 2 + cardSpacing) / (cardWidth + cardSpacing)), Config.omarchy.tasks.maxCards))

    readonly property int rowHeight: 34
    readonly property int longestCard: Math.max(1, ...Tasks.cards.map(card => card.rows.length))

    // A card's own chrome: its title row and the padding around the tasks.
    readonly property int cardChromeHeight: Tokens.padding.medium * 2 + Tokens.spacing.small + 24

    // Every card is as tall as the fullest list, capped, so the row keeps its
    // shape as the selection walks along it.
    readonly property int fullCardsHeight: Math.min(maxHeight - chromeHeight, longestCard * rowHeight + cardChromeHeight)

    // The height the cards are drawn at, which eases into a new one rather
    // than jumping. A task that is leaving is still on screen for a beat after
    // the board has stopped counting it, and the card must not shrink out from
    // under it.
    property int cardsHeight: fullCardsHeight

    readonly property int chromeHeight: padding * 2 + header.implicitHeight + layout.spacing

    readonly property bool busy: !Tasks.ready && !Tasks.failure

    function close(): void {
        screenState.tasks = false;
    }

    // Hand one keypress to the board, keeping back the ones that are the
    // panel's own rather than the board's.
    function handleKey(event: var): void {
        const name = Tasks.keyName(event);
        if (!name)
            return;
        event.accepted = true;

        const action = Tasks.actionFor(name);
        if (name === "escape" || action === "quit")
            close();
        else if (action === "refresh" && !Tasks.running)
            // Nothing is listening, so refresh means start a board rather than
            // ask a dead one to re-read; this is the way back from a failure.
            Tasks.ensureRunning();
        else
            Tasks.pressKey(name);
    }

    // A question is drawn over the board, so the panel is whichever of the two
    // is bigger; a form taller than the lists grows the panel instead of
    // hanging off the top of it.
    implicitWidth: Math.max(layout.implicitWidth, overlay.sheetWidth) + padding * 2
    implicitHeight: Math.max(layout.implicitHeight, overlay.sheetHeight) + padding * 2

    focus: true
    Keys.onPressed: event => root.handleKey(event)

    // A panel that is up is a panel being typed at; the overlay borrows the
    // keyboard while a question is open and hands it back on the way out.
    Component.onCompleted: forceActiveFocus()

    Behavior on cardsHeight {
        SequentialAnimation {
            PauseAnimation {
                duration: Tasks.completing ? Tokens.anim.durations.normal : 0
            }

            Anim {
                type: Anim.DefaultSpatial
            }
        }
    }

    ColumnLayout {
        id: layout

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: root.padding
        spacing: Tokens.spacing.medium

        RowLayout {
            id: header

            Layout.fillWidth: true
            spacing: Tokens.spacing.small

            MaterialIcon {
                text: "checklist"
                color: Colours.palette.m3primary
                fontStyle: Tokens.font.icon.medium
            }

            StyledText {
                text: qsTr("Tasks")
                font: Tokens.font.title.medium
            }

            Item {
                Layout.fillWidth: true
            }

            StyledText {
                visible: Tasks.showCompleted
                text: qsTr("completed shown")
                font: Tokens.font.label.small
                color: Colours.palette.m3onSurfaceVariant
            }
        }

        CardRow {
            id: cards

            Layout.preferredWidth: root.cardsShown * root.cardWidth + (root.cardsShown - 1) * root.cardSpacing + root.chevronGutter * 2
            Layout.preferredHeight: root.cardsHeight
            Layout.alignment: Qt.AlignHCenter
            visible: !root.busy && !Tasks.failure

            cardWidth: root.cardWidth
            cardSpacing: root.cardSpacing
            rowHeight: root.rowHeight
            chevronGutter: root.chevronGutter
        }

        Loader {
            Layout.preferredWidth: cards.Layout.preferredWidth
            Layout.preferredHeight: root.cardsHeight
            Layout.alignment: Qt.AlignHCenter

            // A layout counts an item it can see, so the placeholder has to be
            // out of sight as well as unloaded or it spaces the board out by a
            // row it is not drawing.
            active: root.busy || Tasks.failure !== ""
            visible: active

            sourceComponent: Placeholder {
                loading: root.busy
            }
        }
    }

    Overlay {
        id: overlay

        anchors.fill: parent
        onClosed: root.forceActiveFocus()
    }
}
