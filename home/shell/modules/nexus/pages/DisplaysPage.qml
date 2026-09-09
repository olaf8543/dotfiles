pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

PageBase {
    id: root

    // The monitor being configured. Follows the focused one until the user
    // picks from the list, and then stays where they put it.
    property string selected: Displays.monitors.find(m => Displays.info(m).focused)?.name ?? ""

    readonly property var monitor: Displays.monitors.find(m => m.name === root.selected) ?? Displays.monitors[0] ?? null
    readonly property var details: Displays.info(root.monitor)
    readonly property string resolution: root.details.width ? `${root.details.width}x${root.details.height}` : ""
    readonly property var others: Displays.monitors.filter(m => m !== root.monitor)

    // The menu entry matching what the monitor is doing now. Every row rebinds
    // to one of these after a selection: the menu assigns its own `active` when
    // an entry is clicked, which would otherwise leave the row showing that
    // click for the rest of the session instead of following the monitor.
    readonly property var currentResolution: resolutionItems.instances.find(item => item.text === root.resolution) ?? null
    readonly property var currentRate: rateItems.instances.find(item => item.text === root.rateLabel(root.details.refreshRate)) ?? null
    readonly property var currentScale: scaleItems.instances.find(item => Math.abs(Displays.cleanScale(item.modelData, root.details.width, root.details.height) - root.details.scale) < 0.001) ?? null
    readonly property var currentOrientation: root.orientationItems[root.details.transform] ?? null

    // Hyprland's transform values, in their own order.
    readonly property list<MenuItem> orientationItems: [
        MenuItem {
            text: qsTr("Landscape")
        },
        MenuItem {
            text: qsTr("Portrait")
        },
        MenuItem {
            text: qsTr("Landscape (flipped)")
        },
        MenuItem {
            text: qsTr("Portrait (flipped)")
        }
    ]

    // Where each monitor sits while this page is open: what the config now
    // says, which is where it was dragged to until Hyprland has reloaded and
    // reports the monitor moved. Shape: {"eDP-1": {x, y}}.
    property var pending: ({})

    function positionOf(monitor: var): var {
        const m = Displays.info(monitor);
        return root.pending[monitor?.name] ?? {
            x: m.x,
            y: m.y
        };
    }

    // A monitor's rectangle in the logical pixels Hyprland lays monitors out
    // in, which is what the canvas draws and what a position field holds.
    function rectOf(monitor: var): var {
        const size = Displays.logicalSize(monitor);
        const at = root.positionOf(monitor);
        return {
            x: at.x,
            y: at.y,
            width: size.width,
            height: size.height
        };
    }

    // Commit a drag. A move onto another monitor is refused rather than written
    // out, since Hyprland would take the overlap literally.
    function move(monitor: var, dropped: var, base: var, others: list<var>): void {
        if (!dropped || (dropped.x === base.x && dropped.y === base.y))
            return;

        const rect = {
            x: dropped.x,
            y: dropped.y,
            width: base.width,
            height: base.height
        };
        if (Displays.overlaps(rect, others))
            return;

        root.pending = Object.assign({}, root.pending, {
            [monitor.name]: dropped
        });
        Displays.setPosition(monitor, `${dropped.x}x${dropped.y}`);
        settle.restart();
    }

    // Hyprland reports rates to five decimal places; two is all a menu wants,
    // and a whole-numbered rate wants none.
    function rateLabel(rate: string): string {
        const value = Number(rate);
        if (!isFinite(value))
            return "";
        return qsTr("%1 Hz").arg(value.toFixed(2).replace(/\.?0+$/, ""));
    }

    // What a monitor is doing, for the line under its name. The connector is
    // named only where the name above is the description instead.
    function summary(details: var): string {
        const parts = details.description ? [details.name] : [];
        parts.push(`${details.width}x${details.height}`, root.rateLabel(details.refreshRate), qsTr("%1%").arg(Math.round(details.scale * 100)));
        return parts.join(" · ");
    }

    // The mode to move to when only the resolution changes: the rate on screen
    // where the new resolution offers it, else its fastest.
    function modeFor(resolution: string): string {
        const rates = Displays.ratesOf(root.monitor, resolution);
        const kept = rates.find(rate => Math.abs(Number(rate) - Number(root.details.refreshRate)) < 0.01);
        return `${resolution}@${kept ?? rates[0]}`;
    }

    title: qsTr("Displays")

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // Resolutions and rates change with the monitor, so both menus are
        // built from whatever the selected one reports.
        Variants {
            id: resolutionItems

            model: Displays.resolutionsOf(root.monitor)

            MenuItem {
                required property string modelData

                text: modelData
            }
        }

        Variants {
            id: rateItems

            model: Displays.ratesOf(root.monitor, root.resolution)

            MenuItem {
                required property string modelData

                text: root.rateLabel(modelData)
            }
        }

        Variants {
            id: scaleItems

            model: Displays.scalePresets

            MenuItem {
                required property real modelData

                text: qsTr("%1%").arg(Math.round(modelData * 100))
            }
        }

        // The canvas holds the dragged position until Hyprland has reloaded the
        // config and reported the monitor where it now is; after that the live
        // layout is the truth again.
        Timer {
            id: settle

            interval: 2000
            onTriggered: root.pending = ({})
        }

        SectionHeader {
            first: true
            visible: root.others.length > 0
            text: qsTr("Arrangement")
        }

        ConnectedRect {
            id: canvas

            // The rectangle every monitor fits inside, in logical pixels, with
            // room around it to drag into.
            readonly property var bounds: {
                const rects = Displays.monitors.map(m => root.rectOf(m));
                if (rects.length === 0)
                    return {
                        x: 0,
                        y: 0,
                        width: 1,
                        height: 1
                    };

                const left = Math.min(...rects.map(r => r.x));
                const top = Math.min(...rects.map(r => r.y));
                const right = Math.max(...rects.map(r => r.x + r.width));
                const bottom = Math.max(...rects.map(r => r.y + r.height));
                const margin = Math.max(right - left, bottom - top) / 10;
                return {
                    x: left - margin,
                    y: top - margin,
                    width: right - left + margin * 2,
                    height: bottom - top + margin * 2
                };
            }

            // Logical pixels to canvas pixels, and the letterboxing that keeps
            // the arrangement centred at that ratio.
            readonly property real factor: Math.min(width / bounds.width, height / bounds.height)
            readonly property real offsetX: (width - bounds.width * factor) / 2
            readonly property real offsetY: (height - bounds.height * factor) / 2

            // Drag a monitor this near an edge and it lands on it.
            readonly property real snapDistance: Tokens.padding.extraLarge / Math.max(factor, 0.001)

            Layout.fillWidth: true
            visible: root.others.length > 0
            first: true
            last: true
            implicitHeight: width * Math.max(0.3, Math.min(0.6, bounds.height / bounds.width))
            clip: true

            Repeater {
                model: Displays.monitors

                MonitorTile {}
            }
        }

        StyledText {
            Layout.fillWidth: true
            Layout.topMargin: Tokens.spacing.extraSmall
            Layout.leftMargin: Tokens.padding.small
            visible: root.others.length > 0
            text: Displays.persistable ? qsTr("Drag a monitor to move it. This writes the position into %1 and nothing else.").arg(Displays.shortConfigPath) : qsTr("There is no monitors file to write to, so an arrangement cannot be saved.")
            color: Colours.palette.m3outline
            font: Tokens.font.label.small
            wrapMode: Text.WordWrap
        }

        SectionHeader {
            first: root.others.length === 0
            text: qsTr("Monitors")
        }

        ItemList {
            id: monitorList

            first: true
            last: true
            showList: true

            model: Displays.monitors
            placeholderIcon: "desktop_access_disabled"
            placeholderText: qsTr("No monitors")

            delegate: Item {
                id: entry

                required property HyprlandMonitor modelData
                required property int index

                readonly property var details: Displays.info(entry.modelData)
                readonly property bool active: entry.modelData?.name === root.monitor?.name

                anchors.left: monitorList.list.contentItem.left
                anchors.right: monitorList.list.contentItem.right
                implicitHeight: entryLayout.implicitHeight + entryLayout.anchors.margins * 2

                StateLayer {
                    radius: Tokens.rounding.extraSmall
                    topLeftRadius: entry.index === 0 ? Tokens.rounding.extraLarge : radius
                    topRightRadius: entry.index === 0 ? Tokens.rounding.extraLarge : radius
                    bottomLeftRadius: entry.index === monitorList.list.count - 1 ? Tokens.rounding.extraLarge : radius
                    bottomRightRadius: entry.index === monitorList.list.count - 1 ? Tokens.rounding.extraLarge : radius

                    onClicked: root.selected = entry.modelData.name
                }

                RowLayout {
                    id: entryLayout

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.medium
                    anchors.leftMargin: Tokens.padding.largeIncreased
                    anchors.rightMargin: Tokens.padding.largeIncreased
                    spacing: Tokens.spacing.medium

                    StyledRect {
                        implicitWidth: implicitHeight
                        implicitHeight: entryIcon.implicitHeight + Tokens.padding.small * 2

                        radius: Tokens.rounding.full
                        color: entry.active ? Colours.palette.m3primary : Colours.palette.m3secondaryContainer

                        MaterialIcon {
                            id: entryIcon

                            anchors.centerIn: parent

                            text: entry.details.transform % 2 === 1 ? "tablet_android" : "monitor"
                            color: entry.active ? Colours.palette.m3onPrimary : Colours.palette.m3onSecondaryContainer
                            fontStyle: Tokens.font.icon.medium
                            fill: entry.active ? 1 : 0

                            Behavior on fill {
                                Anim {}
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        StyledText {
                            Layout.fillWidth: true
                            text: entry.details.description || entry.modelData?.name || qsTr("Unknown")
                            font: Tokens.font.body.small
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: root.summary(entry.details)
                            color: Colours.palette.m3outline
                            font: Tokens.font.label.small
                            elide: Text.ElideRight
                        }
                    }

                    MaterialIcon {
                        text: "check"
                        color: Colours.palette.m3primary
                        fontStyle: Tokens.font.icon.medium
                        opacity: entry.active ? 1 : 0

                        Behavior on opacity {
                            Anim {
                                type: Anim.DefaultEffects
                            }
                        }
                    }
                }
            }
        }

        SectionHeader {
            text: root.monitor?.name ? qsTr("Settings for %1").arg(root.monitor.name) : qsTr("Settings")
        }

        SelectRow {
            id: resolutionRow

            first: true
            label: qsTr("Resolution")
            subtext: qsTr("Modes this monitor reports")
            menuItems: resolutionItems.instances
            active: root.currentResolution
            fallbackIcon: "aspect_ratio"
            fallbackText: root.resolution
            onSelected: item => {
                Displays.apply(root.monitor, {
                    mode: root.modeFor(item.text)
                });
                resolutionRow.active = Qt.binding(() => root.currentResolution);
            }
        }

        SelectRow {
            id: rateRow

            label: qsTr("Refresh rate")
            subtext: qsTr("Rates offered at this resolution")
            menuItems: rateItems.instances
            active: root.currentRate
            fallbackIcon: "refresh"
            fallbackText: root.rateLabel(root.details.refreshRate)
            onSelected: item => {
                Displays.apply(root.monitor, {
                    mode: `${root.resolution}@${item.modelData}`
                });
                rateRow.active = Qt.binding(() => root.currentRate);
            }
        }

        SelectRow {
            id: scaleRow

            label: qsTr("Scale")
            subtext: qsTr("Size of everything drawn on this monitor")
            menuItems: scaleItems.instances
            active: root.currentScale
            fallbackIcon: "zoom_in"
            fallbackText: qsTr("%1%").arg(Math.round(root.details.scale * 100))
            onSelected: item => {
                Displays.apply(root.monitor, {
                    scale: item.modelData
                });
                scaleRow.active = Qt.binding(() => root.currentScale);
            }
        }

        SelectRow {
            id: orientationRow

            last: true
            label: qsTr("Orientation")
            subtext: qsTr("Which way up the picture sits")
            menuOnTop: true
            menuItems: root.orientationItems
            active: root.currentOrientation
            fallbackIcon: "screen_rotation"
            fallbackText: qsTr("Custom")
            onSelected: item => {
                Displays.apply(root.monitor, {
                    transform: root.orientationItems.indexOf(item)
                });
                orientationRow.active = Qt.binding(() => root.currentOrientation);
            }
        }

        SectionHeader {
            text: qsTr("Saved settings")
        }

        RowButton {
            first: true
            last: true
            disabled: !Displays.persistable || Object.keys(Displays.saved).length === 0

            icon: "restart_alt"
            text: qsTr("Forget saved displays")
            subtext: Displays.persistable ? qsTr("Drops what this page saved and reloads your own monitor rules") : qsTr("No monitors file to save to, so changes last until reboot")
            onClicked: Displays.forget()
        }
    }

    // One monitor on the arrangement canvas, sized and placed the way Hyprland
    // lays it out, and dragged to move it.
    component MonitorTile: StyledRect {
        id: tile

        required property var modelData

        readonly property bool active: tile.modelData?.name === root.monitor?.name
        readonly property var base: root.rectOf(tile.modelData)
        readonly property var others: Displays.monitors.filter(m => m !== tile.modelData).map(m => root.rectOf(m))

        // Where the drag has got to, snapped to the neighbours it is near.
        readonly property var at: drag.active ? Displays.snapPosition({
            x: tile.base.x + drag.activeTranslation.x / canvas.factor,
            y: tile.base.y + drag.activeTranslation.y / canvas.factor,
            width: tile.base.width,
            height: tile.base.height
        }, tile.others, canvas.snapDistance) : tile.base

        // The snap the drag ended on. `at` is back at `base` by the time the
        // handler goes inactive, so the last one seen while dragging is the one
        // there is to commit.
        property var dropped: null

        x: canvas.offsetX + (tile.at.x - canvas.bounds.x) * canvas.factor
        y: canvas.offsetY + (tile.at.y - canvas.bounds.y) * canvas.factor
        z: drag.active ? 1 : 0
        implicitWidth: tile.base.width * canvas.factor
        implicitHeight: tile.base.height * canvas.factor

        radius: Tokens.rounding.large
        color: tile.active ? Colours.palette.m3primaryContainer : Colours.palette.m3surfaceContainerHighest
        border.width: 1
        border.color: tile.active ? Colours.palette.m3primary : Colours.palette.m3outlineVariant

        onAtChanged: if (drag.active)
            tile.dropped = tile.at

        DragHandler {
            id: drag

            target: null
            onActiveChanged: {
                if (active) {
                    root.selected = tile.modelData.name;
                    tile.dropped = null;
                    return;
                }
                root.move(tile.modelData, tile.dropped, tile.base, tile.others);
            }
        }

        TapHandler {
            onTapped: root.selected = tile.modelData.name
        }

        ColumnLayout {
            anchors.centerIn: parent
            spacing: 0

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                Layout.maximumWidth: tile.width - Tokens.padding.small * 2
                text: tile.modelData?.name ?? ""
                color: tile.active ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurface
                font: Tokens.font.body.small
                elide: Text.ElideRight
            }

            StyledText {
                Layout.alignment: Qt.AlignHCenter
                Layout.maximumWidth: tile.width - Tokens.padding.small * 2
                text: `${tile.base.width}x${tile.base.height}`
                color: tile.active ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3outline
                font: Tokens.font.label.small
                elide: Text.ElideRight
            }
        }

        Behavior on x {
            enabled: !drag.active

            Anim {}
        }

        Behavior on y {
            enabled: !drag.active

            Anim {}
        }
    }
}
