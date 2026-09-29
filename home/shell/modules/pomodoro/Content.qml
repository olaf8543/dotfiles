pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services
import qs.modules.dashboard as Dashboard

// The SUPER+P pomodoro drawer: the clock on one tab, its settings on the
// other. Built on open and destroyed on close, so it always comes up on the
// clock.
//
// The keys live here, on one item, with a cursor per tab. Tab switches tabs,
// escape closes. On the clock, h/l pick a control and enter presses it, space
// starts or pauses, 0 resets and +/- move the end by a minute. On the
// settings, see SettingsView.
Item {
    id: root

    required property ScreenState screenState

    readonly property int padding: Tokens.padding.large
    // Wide enough for the longest settings label beside its switch. A size
    // token of its own would need a plugin rebuild (see tokens.hpp).
    readonly property int contentWidth: 340

    property int currentTab: 0
    // Starts on play, the one a fresh drawer is most likely opened for.
    property int controlIndex: 1

    readonly property var tabs: [
        {
            iconName: "timer",
            text: qsTr("Timer")
        },
        {
            iconName: "tune",
            text: qsTr("Settings")
        }
    ]

    function close(): void {
        screenState.pomodoro = false;
    }

    // Key hints, joined so a line wraps between hints and never inside one.
    function hints(groups: list<string>): string {
        return groups.map(group => group.replace(/ /g, "\u00a0")).join("   ");
    }

    function stepTab(delta: int): void {
        currentTab = ((currentTab + delta) % tabs.length + tabs.length) % tabs.length;
    }

    function handleKey(event: var): void {
        // A number field in the settings is being typed in. It hands the
        // keyboard back itself on enter or escape; until then a stray letter
        // it let through must not move the cursor.
        if (settings.editing)
            return;

        event.accepted = true;
        if (event.key === Qt.Key_Escape)
            close();
        else if (event.key === Qt.Key_Tab)
            stepTab(1);
        else if (event.key === Qt.Key_Backtab)
            stepTab(-1);
        else if (currentTab === 0)
            handleTimerKey(event);
        else
            handleSettingsKey(event);
    }

    function handleTimerKey(event: var): void {
        if (event.key === Qt.Key_Left || event.text === "h")
            controlIndex = Math.max(0, controlIndex - 1);
        else if (event.key === Qt.Key_Right || event.text === "l")
            controlIndex = Math.min(timer.controlCount - 1, controlIndex + 1);
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
            timer.activate(controlIndex);
        else if (event.key === Qt.Key_Space)
            PomodoroTimer.toggle();
        else if (event.text === "0")
            PomodoroTimer.reset();
        else if (event.text === "+" || event.text === "=")
            PomodoroTimer.addMinutes(1);
        else if (event.text === "-")
            PomodoroTimer.addMinutes(-1);
        else
            event.accepted = false;
    }

    function handleSettingsKey(event: var): void {
        if (event.key === Qt.Key_Up || event.text === "k")
            settings.move(-1);
        else if (event.key === Qt.Key_Down || event.text === "j")
            settings.move(1);
        else if (event.key === Qt.Key_Left || event.text === "h")
            settings.adjust(-1);
        else if (event.key === Qt.Key_Right || event.text === "l")
            settings.adjust(1);
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space)
            settings.activate();
        else if (event.text === "0")
            settings.resetSelected();
        else
            event.accepted = false;
    }

    implicitWidth: layout.implicitWidth + padding * 2
    implicitHeight: layout.implicitHeight + padding * 2

    focus: true
    Keys.onPressed: event => root.handleKey(event)

    // A panel that is up is a panel being typed at.
    Component.onCompleted: forceActiveFocus()

    ColumnLayout {
        id: layout

        anchors.fill: parent
        anchors.margins: root.padding
        spacing: Tokens.spacing.large

        Dashboard.Tabs {
            Layout.fillWidth: true

            nonAnimWidth: root.contentWidth
            currentIndex: root.currentTab
            tabs: root.tabs
            onTabRequested: index => root.currentTab = index
        }

        // Each tab at its own height, and the drawer grows or shrinks between
        // them like the dashboard does, rather than leaving the clock adrift
        // in a page sized for the settings list.
        Item {
            id: pages

            property real pageHeight: (root.currentTab === 0 ? timer : settings).implicitHeight

            Layout.preferredWidth: root.contentWidth
            Layout.preferredHeight: pageHeight
            clip: true

            Behavior on pageHeight {
                Anim {}
            }

            TimerView {
                id: timer

                width: parent.width
                visible: root.currentTab === 0
                selectedControl: root.controlIndex
            }

            SettingsView {
                id: settings

                width: parent.width
                visible: root.currentTab === 1
                onEditingFinished: root.forceActiveFocus()
            }
        }

        StyledText {
            Layout.preferredWidth: root.contentWidth
            text: {
                if (root.currentTab === 0)
                    return root.hints([qsTr("h l pick"), qsTr("enter press"), qsTr("space start/pause"), qsTr("0 reset"), qsTr("+ - minute"), qsTr("tab settings")]);
                if (settings.editing)
                    return root.hints([qsTr("type a number"), qsTr("enter save"), qsTr("esc back")]);
                return root.hints([qsTr("j k pick"), qsTr("h l change"), qsTr("enter toggle/type"), qsTr("0 default"), qsTr("tab timer")]);
            }
            font: Tokens.font.label.small
            color: Colours.palette.m3outline
            wrapMode: Text.WordWrap
        }
    }
}
