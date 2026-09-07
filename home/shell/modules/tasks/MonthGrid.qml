pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

// A month, Monday first, under the due field.
//
// Always six weeks tall whatever the month, so walking through the year does
// not make the form change height under the eye.
ColumnLayout {
    id: root

    // Any day in the month to draw.
    required property date shown

    // The day the field currently holds, as "YYYY-MM-DD", or "" for none.
    required property string picked

    readonly property int weeksShown: 6
    readonly property int cellSize: 32

    // The Monday on or before the first of the month, which is where the grid
    // starts. Sunday is JavaScript's day 0, so it is the one that wraps.
    readonly property date gridStart: {
        const first = new Date(shown.getFullYear(), shown.getMonth(), 1);
        const weekday = (first.getDay() + 6) % 7;
        first.setDate(first.getDate() - weekday);
        return first;
    }

    readonly property list<string> weekdayNames: [qsTr("Mo"), qsTr("Tu"), qsTr("We"), qsTr("Th"), qsTr("Fr"), qsTr("Sa"), qsTr("Su")]

    signal dayPicked(iso: string)

    function dayAt(cell: int): date {
        const day = new Date(gridStart);
        day.setDate(day.getDate() + cell);
        return day;
    }

    function isoOf(day: date): string {
        const padded = value => String(value).padStart(2, "0");
        return `${day.getFullYear()}-${padded(day.getMonth() + 1)}-${padded(day.getDate())}`;
    }

    spacing: Tokens.spacing.extraSmall

    StyledText {
        Layout.alignment: Qt.AlignHCenter
        text: `${Qt.locale().standaloneMonthName(root.shown.getMonth())} ${root.shown.getFullYear()}`
        font: Tokens.font.label.medium
        color: Colours.palette.m3onSurfaceVariant
    }

    GridLayout {
        Layout.alignment: Qt.AlignHCenter

        columns: 7
        rowSpacing: 0
        columnSpacing: 0

        Repeater {
            model: root.weekdayNames

            delegate: StyledText {
                required property string modelData

                Layout.preferredWidth: root.cellSize
                horizontalAlignment: Text.AlignHCenter
                text: modelData
                font: Tokens.font.label.small
                color: Colours.palette.m3outline
            }
        }

        Repeater {
            model: root.weeksShown * 7

            delegate: StyledRect {
                id: cell

                required property int index

                readonly property date day: root.dayAt(index)
                readonly property bool thisMonth: day.getMonth() === root.shown.getMonth()
                readonly property bool isPicked: root.isoOf(day) === root.picked

                Layout.preferredWidth: root.cellSize
                Layout.preferredHeight: root.cellSize

                color: isPicked ? Colours.palette.m3primary : "transparent"
                radius: Tokens.rounding.full

                StateLayer {
                    radius: cell.radius
                    onClicked: root.dayPicked(root.isoOf(cell.day))
                }

                StyledText {
                    anchors.centerIn: parent
                    text: cell.day.getDate()
                    font: Tokens.font.body.small
                    color: {
                        if (cell.isPicked)
                            return Colours.palette.m3onPrimary;
                        return cell.thisMonth ? Colours.palette.m3onSurface : Colours.palette.m3outline;
                    }
                }
            }
        }
    }
}
