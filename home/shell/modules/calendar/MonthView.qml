pragma ComponentBehavior: Bound

import "../../utils/scripts/calendar.js" as Cal
import QtQuick
import QtQuick.Layouts
import M3Shapes
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

// The month: its own nav row, ISO week numbers down the left, then the seven
// day columns.
//
// Always six rows whatever the month, so walking through the year never
// changes the panel's height under the pointer. The cursor is one shape that
// travels between cells rather than a fill on each of them, so moving it reads
// as a thing moving; the grid model has no idea where it is.
ColumnLayout {
    id: root

    // The day the cursor is on, as "YYYY-MM-DD". The month drawn is the one
    // this day falls in.
    required property string cursorKey
    required property string todayKey

    // dateKey -> [event], from the CalendarData service.
    required property var index

    // Whether the keyboard is on the grid rather than on the agenda beside it.
    required property bool focused

    readonly property var month: Cal.monthOfKey(cursorKey, ({
            year: new Date().getFullYear(),
            month: new Date().getMonth()
        }))

    // [{week, days: [{key, day, weekday, inMonth, weekend, today, hasEvent,
    //  dots: [colour]}]}], always six weeks long.
    readonly property var weeks: Cal.monthGrid(month.year, month.month, CalendarData.weekStart, todayKey, index)
    readonly property var days: weeks.reduce((all, week) => all.concat(week.days), [])
    readonly property var weekdays: Cal.weekdayOrder(CalendarData.weekStart)

    // The cell the cursor mark is parked on, claimed by the cell itself.
    property Item cursorCell

    readonly property int cellSize: 38
    readonly property int weekColumnWidth: 22

    signal dayPicked(key: string)
    signal dayOpened(key: string)
    signal monthStepped(delta: int)
    signal todayRequested

    function weekdayLabel(weekday: int): string {
        return Qt.locale().dayName(weekday, Locale.ShortFormat).replace(/\.$/, "");
    }

    spacing: Tokens.spacing.extraSmall

    RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.spacing.extraSmall

        IconButton {
            isRound: true
            icon: "chevron_left"
            type: IconButton.Text
            font: Tokens.font.icon.builders.small.weight(Font.Bold).build()
            padding: Tokens.padding.small
            onClicked: root.monthStepped(-1)
        }

        Item {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter

            implicitHeight: monthLabel.implicitHeight + Tokens.padding.extraSmall * 2

            StateLayer {
                color: Colours.palette.m3primary
                radius: pressed ? Tokens.rounding.small : height / 2
                disabled: root.cursorKey === root.todayKey
                onClicked: root.todayRequested()

                Behavior on radius {
                    Anim {
                        type: Anim.DefaultEffects
                    }
                }
            }

            StyledText {
                id: monthLabel

                anchors.centerIn: parent
                text: Qt.formatDate(Cal.dateFromKey(root.cursorKey, new Date()), "MMMM yyyy")
                font: Tokens.font.title.builders.small.capitalisation(Font.Capitalize).build()
                color: Colours.palette.m3primary
            }
        }

        IconButton {
            isRound: true
            icon: "chevron_right"
            type: IconButton.Text
            font: Tokens.font.icon.builders.small.weight(Font.Bold).build()
            padding: Tokens.padding.small
            onClicked: root.monthStepped(1)
        }
    }

    RowLayout {
        Layout.alignment: Qt.AlignHCenter
        spacing: 0

        // The week-number heading doubles as the week-start toggle, and is the
        // one control here whose meaning is not self-evident.
        StyledRect {
            Layout.preferredWidth: root.weekColumnWidth
            Layout.preferredHeight: root.cellSize / 2

            color: "transparent"
            radius: Tokens.rounding.full

            StateLayer {
                radius: parent.radius
                onClicked: CalendarData.toggleWeekStart()
            }

            StyledText {
                anchors.centerIn: parent
                text: qsTr("W")
                font: Tokens.font.label.small
                color: Colours.palette.m3outline
            }
        }

        Repeater {
            model: root.weekdays

            delegate: StyledText {
                required property int modelData

                Layout.preferredWidth: root.cellSize
                horizontalAlignment: Text.AlignHCenter
                text: root.weekdayLabel(modelData)
                font: Tokens.font.label.small
                color: modelData === 0 || modelData === 6 ? Colours.palette.m3tertiary : Colours.palette.m3onSurfaceVariant
            }
        }
    }

    RowLayout {
        Layout.alignment: Qt.AlignHCenter
        spacing: 0

        ColumnLayout {
            spacing: 0

            Repeater {
                model: root.weeks

                delegate: StyledText {
                    required property var modelData

                    Layout.preferredWidth: root.weekColumnWidth
                    Layout.preferredHeight: root.cellSize
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: modelData.week
                    font: Tokens.font.label.small
                    color: Colours.palette.m3outlineVariant
                }
            }
        }

        // The grid sits in a holder so the cursor mark can be a sibling of it
        // rather than a child: a GridLayout lays out every child it has, and a
        // travelling shape is not a cell.
        Item {
            implicitWidth: grid.implicitWidth
            implicitHeight: grid.implicitHeight

            // Wheeling over the month steps it, the same gesture the
            // dashboard's calendar card answers to. It sits behind the cells,
            // which hand the wheel down to it (see the cell's StateLayer).
            CustomMouseArea {
                function onWheel(event: WheelEvent): void {
                    root.monthStepped(event.angleDelta.y > 0 ? -1 : 1);
                }

                anchors.fill: parent
            }

            MaterialShape {
                readonly property Item cell: root.cursorCell

                x: cell ? grid.x + cell.x + (cell.width - implicitSize) / 2 : 0
                y: cell ? grid.y + cell.y + (cell.height - implicitSize) / 2 : 0

                implicitSize: root.cellSize - Tokens.padding.extraSmall
                shape: MaterialShape.Sunny
                opacity: cell ? 1 : 0
                color: root.focused ? Colours.palette.m3primary : Colours.palette.m3secondaryContainer

                Behavior on x {
                    Anim {
                        type: Anim.DefaultSpatial
                    }
                }

                Behavior on y {
                    Anim {
                        type: Anim.DefaultSpatial
                    }
                }

                Behavior on color {
                    CAnim {}
                }
            }

            GridLayout {
                id: grid

                anchors.fill: parent

                columns: 7
                rowSpacing: 0
                columnSpacing: 0

                Repeater {
                    model: root.days

                    delegate: StyledRect {
                        id: cell

                        required property var modelData

                        readonly property bool onCursor: modelData.key === root.cursorKey

                        readonly property color ink: {
                            if (onCursor)
                                return root.focused ? Colours.palette.m3onPrimary : Colours.palette.m3onSecondaryContainer;
                            if (modelData.today)
                                return Colours.palette.m3primary;
                            if (!modelData.inMonth)
                                return Colours.palette.m3outline;
                            return modelData.weekend ? Colours.palette.m3tertiary : Colours.palette.m3onSurface;
                        }

                        Layout.preferredWidth: root.cellSize
                        Layout.preferredHeight: root.cellSize

                        color: "transparent"
                        radius: Tokens.rounding.full

                        // Today is a ring the cursor can sit inside, so the two
                        // marks never have to compete for the same cell.
                        border.width: modelData.today && !onCursor ? 1 : 0
                        border.color: Colours.palette.m3primary

                        onOnCursorChanged: if (onCursor)
                            root.cursorCell = cell

                        Component.onCompleted: if (onCursor)
                            root.cursorCell = cell

                        StateLayer {
                            radius: parent.radius
                            onClicked: root.dayPicked(cell.modelData.key)
                            onDoubleClicked: root.dayOpened(cell.modelData.key)
                            // A MouseArea accepts wheel events whether or not
                            // it does anything with them, and the month
                            // stepper behind the grid needs them.
                            onWheel: event => event.accepted = false
                        }

                        StyledText {
                            id: dayNumber

                            anchors.centerIn: parent
                            // Lifted just enough to clear the dots, and only on
                            // days that have any, so an empty month does not
                            // shift under the eye.
                            anchors.verticalCenterOffset: cell.modelData.hasEvent ? -2 : 0
                            text: cell.modelData.day
                            font: Tokens.font.body.small
                            color: cell.ink
                        }

                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            anchors.top: dayNumber.bottom
                            anchors.topMargin: 1
                            spacing: 2

                            Repeater {
                                model: cell.modelData.dots

                                delegate: StyledRect {
                                    required property string modelData

                                    implicitWidth: 4
                                    implicitHeight: 4
                                    radius: Tokens.rounding.full
                                    // The dot carries the calendar's own
                                    // colour, which is data rather than theme
                                    // -- except under the cursor, where it
                                    // would fight the mark it sits on.
                                    color: cell.onCursor ? cell.ink : modelData
                                    opacity: cell.modelData.inMonth ? 1 : 0.4
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
