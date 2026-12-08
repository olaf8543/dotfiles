import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services

// The centre tab's clock: the time, then the date, on one baseline. It has no
// popout of its own; hovering the tab grows the dashboard out of it (see
// modules/dashboard/Wrapper.qml).
RowLayout {
    id: root

    spacing: Tokens.spacing.small

    StyledText {
        Layout.alignment: Qt.AlignBaseline

        text: GlobalConfig.services.useTwelveHourClock ? `${Time.hourStr}:${Time.minuteStr} ${Time.amPmStr.toLowerCase()}` : `${Time.hourStr}:${Time.minuteStr}`
        color: Colours.palette.m3tertiary
        font: Tokens.font.clock.size(Tokens.font.title.small.pointSize).weight(Font.Bold).build()
    }

    // A plain text rather than a Loader: a Loader has no baseline of its own,
    // so the row would hang the date from the time's baseline by its top.
    StyledText {
        Layout.alignment: Qt.AlignBaseline

        visible: Config.bar.clock.showDate
        text: Time.format("ddd d MMM")
        color: Colours.palette.m3tertiary
    }
}
