pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.services
import qs.modules.nexus.common

// What the bar is made of, in the order it is drawn.
//
// The bar runs down the left edge here, so an entry's place in this list is its
// place from the top down, and a spacer pushes what follows it further down.
// Each entry's own options live under Panels -> Taskbar; this page is only
// about which of them are there and in what order.
PageBase {
    id: root

    readonly property var builtinEntries: ({
            logo: qsTr("Omarchy logo"),
            workspaces: qsTr("Workspaces"),
            minimized: qsTr("Minimised windows"),
            pomodoro: qsTr("Pomodoro timer"),
            activeWindow: qsTr("Active window"),
            spacer: qsTr("Spacer"),
            tray: qsTr("System tray"),
            statusIcons: qsTr("Status icons"),
            clock: qsTr("Clock"),
            power: qsTr("Power button")
        })

    title: qsTr("Widgets")

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // Bar entries
        SectionHeader {
            first: true
            text: qsTr("Bar entries")
        }

        ListEditor {
            function labelFor(item: var): string {
                const prettyName = root.builtinEntries[item.id];
                if (prettyName)
                    return prettyName;
                const label = item.id.replace(/([A-Z])/g, " $1");
                return label.charAt(0).toUpperCase() + label.slice(1).toLowerCase();
            }

            function toggledFor(item: var): bool {
                return item.enabled;
            }

            z: 1
            first: true
            values: Config.bar.entries.values
            onItemMoved: (from, to) => GlobalConfig.bar.entries.move(from, to)
            onItemRemoved: index => GlobalConfig.bar.entries.remove(index)
            onItemToggled: (index, checked) => GlobalConfig.bar.entries.at(index).enabled = checked
        }

        DialogSelectButton {
            rootParent: root.flickable
            icon: "add"
            label: qsTr("Add entry")
            header: qsTr("Add new entry")
            acceptLabel: qsTr("Add")

            model: Object.keys(root.builtinEntries).map(id => ({
                        id,
                        label: root.builtinEntries[id]
                    }))

            onAccepted: {
                if (!selectedItem) // Should never happen but just in case
                    return;

                GlobalConfig.bar.entries.insert({
                    id: selectedItem,
                    enabled: true
                });
            }
        }

        // Where the rest lives
        SectionHeader {
            text: qsTr("Elsewhere")
        }

        InfoRow {
            first: true
            icon: "dock_to_bottom"
            label: qsTr("Entry options")
            subtext: qsTr("Workspaces, tray, clock and status icons each have their own page under Panels, Taskbar")
        }

        InfoRow {
            last: true
            icon: "extension"
            label: qsTr("Omarchy plugins")
            subtext: qsTr("Bar plugins belong to omarchy's own bar, which is off here. Manage them with omarchy plugin list")
        }
    }
}
