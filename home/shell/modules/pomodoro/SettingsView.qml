pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

// The drawer's Settings tab: the durations and the behaviour switches, all
// written to ~/.config/caelestia/pomodoro.json through PomodoroTimer.
//
// One flat list of rows, so one cursor walks it: j/k pick a row, h/l step a
// number or flip a switch, 0 puts the row back to its default. A number can
// also be typed, since the drawer holds the keyboard.
ColumnLayout {
    id: root

    property int selectedIndex: 0

    // The row whose number field has the keyboard, or -1. The panel's keys
    // stand down while one does, or typing "10" would move the cursor.
    property int editingIndex: -1
    readonly property bool editing: editingIndex >= 0

    readonly property var durations: [
        {
            key: "workMinutes",
            label: qsTr("Focus (min)"),
            to: 180
        },
        {
            key: "shortBreakMinutes",
            label: qsTr("Short break (min)"),
            to: 60
        },
        {
            key: "longBreakMinutes",
            label: qsTr("Long break (min)"),
            to: 120
        },
        {
            key: "longBreakEvery",
            label: qsTr("Long break every"),
            to: 12
        }
    ]
    readonly property var behaviour: [
        {
            key: "autoStartBreaks",
            label: qsTr("Start breaks automatically")
        },
        {
            key: "autoStartWork",
            label: qsTr("Start focus automatically")
        },
        {
            key: "notify",
            label: qsTr("Notify when time is up")
        },
        {
            key: "sound",
            label: qsTr("Chime when time is up")
        }
    ]
    // Cursor order. A row with `to` is a number, any other is a switch.
    readonly property var rows: [...durations, ...behaviour]
    readonly property int count: rows.length

    // Hands the keyboard back to the panel once a typed number is saved with
    // enter or abandoned with escape.
    signal editingFinished
    signal editRequested(index: int)

    function move(delta: int): void {
        selectedIndex = Math.max(0, Math.min(count - 1, selectedIndex + delta));
    }

    // h/l: a number steps by one, a switch goes off or on.
    function adjust(delta: int): void {
        const row = rows[selectedIndex];
        if (row.to)
            PomodoroTimer.setSetting(row.key, Math.max(1, Math.min(row.to, PomodoroTimer[row.key] + delta)));
        else
            PomodoroTimer.setSetting(row.key, delta > 0);
    }

    // Enter: a switch flips, a number opens for typing.
    function activate(): void {
        const row = rows[selectedIndex];
        if (row.to)
            editRequested(selectedIndex);
        else
            PomodoroTimer.setSetting(row.key, !PomodoroTimer[row.key]);
    }

    function resetSelected(): void {
        const key = rows[selectedIndex].key;
        PomodoroTimer.setSetting(key, PomodoroTimer.defaults[key]);
    }

    spacing: Tokens.spacing.extraSmall

    Heading {
        text: qsTr("Durations")
    }

    Repeater {
        model: root.durations

        SettingRow {}
    }

    Heading {
        Layout.topMargin: Tokens.spacing.small
        text: qsTr("Behaviour")
    }

    Repeater {
        model: root.behaviour

        SettingRow {
            offset: root.durations.length
        }
    }

    component Heading: StyledText {
        Layout.fillWidth: true
        font: Tokens.font.label.medium
        color: Colours.palette.m3primary
    }

    component SettingRow: StyledRect {
        id: row

        required property var modelData
        required property int index
        property int offset

        readonly property int rowIndex: offset + index
        readonly property string key: modelData.key
        readonly property int to: modelData.to ?? 0
        readonly property bool numeric: to > 0
        readonly property var value: PomodoroTimer[key]
        readonly property bool selected: rowIndex === root.selectedIndex

        Layout.fillWidth: true
        implicitHeight: layout.implicitHeight + Tokens.padding.small * 2

        radius: Tokens.rounding.small
        color: selected ? Colours.palette.m3secondaryContainer : "transparent"

        StateLayer {
            radius: parent.radius
            onClicked: {
                root.selectedIndex = row.rowIndex;
                if (!row.numeric)
                    root.activate();
            }
        }

        Connections {
            function onEditRequested(index: int): void {
                if (index !== row.rowIndex)
                    return;
                spin.contentItem.forceActiveFocus();
                spin.contentItem.selectAll();
            }

            target: root
        }

        RowLayout {
            id: layout

            anchors.fill: parent
            anchors.leftMargin: Tokens.padding.small
            anchors.rightMargin: Tokens.padding.small
            spacing: Tokens.spacing.medium

            StyledText {
                Layout.fillWidth: true
                text: row.modelData.label
                font: Tokens.font.body.small
                color: row.selected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurface
                elide: Text.ElideRight
            }

            StyledSpinBox {
                id: spin

                visible: row.numeric
                from: 1
                to: Math.max(1, row.to)
                stepSize: 1
                onValueModified: PomodoroTimer.setSetting(row.key, spin.value)

                // Seen here after the field lets them through. Escape puts the
                // saved number back first, since the box commits whatever is
                // typed when it loses focus. Enter is left to go on to the box,
                // which commits on it, and the keyboard goes back after.
                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Escape) {
                        spin.contentItem.text = spin.textFromValue(spin.value, spin.locale);
                        root.editingFinished();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        Qt.callLater(root.editingFinished);
                        event.accepted = false;
                    }
                }

                // The buttons assign value directly, which would cut a plain
                // binding and leave the box stale after a reset or a hand
                // edit of the file.
                Binding {
                    target: spin
                    property: "value"
                    value: row.numeric ? row.value : 1
                }

                Connections {
                    function onActiveFocusChanged(): void {
                        if (spin.contentItem.activeFocus) {
                            root.selectedIndex = row.rowIndex;
                            root.editingIndex = row.rowIndex;
                        } else if (root.editingIndex === row.rowIndex) {
                            root.editingIndex = -1;
                        }
                    }

                    target: spin.contentItem
                }
            }

            StyledSwitch {
                id: toggle

                visible: !row.numeric
                onToggled: {
                    root.selectedIndex = row.rowIndex;
                    PomodoroTimer.setSetting(row.key, checked);
                }

                // A click sets checked itself, cutting a plain binding, and
                // the keys change the setting behind the switch's back.
                Binding {
                    target: toggle
                    property: "checked"
                    value: !row.numeric && row.value
                }
            }
        }
    }
}
