pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Bluetooth
import Caelestia.Config
import qs.components
import qs.services
import qs.utils
import qs.modules.bar.components.status

// The right tab's status icons, in bar.statusIcons order: the vertical bar's
// set laid out in a row, muted, with the battery's charge written beside it.
// Each icon opens its own popout below the tab and the microphone opens the
// audio one (see TabBar.checkPopout), so every entry carries the popout name.
Item {
    id: root

    readonly property color colour: Colours.palette.m3onSurfaceVariant
    readonly property alias items: row

    implicitWidth: row.implicitWidth
    implicitHeight: row.implicitHeight

    RowLayout {
        id: row

        anchors.verticalCenter: parent.verticalCenter
        spacing: Tokens.spacing.small

        Repeater {
            model: ScriptModel {
                values: root.Config.bar.statusIcons.values.filter(e => e.enabled)
            }

            DelegateChooser {
                role: "id"

                DelegateChoice {
                    roleValue: "lockStatus"
                    delegate: EntryWrapper {
                        // Nothing to say while neither lock is on, and an
                        // empty entry must not leave its spacing behind.
                        visible: Hypr.capsLock || Hypr.numLock

                        RowLayout {
                            spacing: Tokens.spacing.extraSmall

                            MaterialIcon {
                                visible: Hypr.capsLock
                                text: "keyboard_capslock_badge"
                                color: root.colour
                                fill: 1
                            }

                            MaterialIcon {
                                visible: Hypr.numLock
                                text: "looks_one"
                                color: root.colour
                                fill: 1
                            }
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "audio"
                    delegate: EntryWrapper {
                        MaterialIcon {
                            animate: true
                            text: Icons.getVolumeIcon(Audio.volume, Audio.muted)
                            color: root.colour
                            fill: 1
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "microphone"
                    delegate: EntryWrapper {
                        name: "audio" // Mic opens audio popout

                        MaterialIcon {
                            animate: true
                            text: Icons.getMicVolumeIcon(Audio.sourceVolume, Audio.sourceMuted)
                            color: root.colour
                            fill: 1
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "kbLayout"
                    delegate: EntryWrapper {
                        StyledText {
                            animate: true
                            text: Hypr.kbLayout
                            color: root.colour
                            font: Tokens.font.mono.small
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "network"
                    delegate: EntryWrapper {
                        MaterialIcon {
                            animate: true
                            text: Nmcli.activeEthernet ? "cable" : Nmcli.active ? Icons.getNetworkIcon(Nmcli.active.strength ?? 0) : "wifi_off"
                            color: root.colour
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "bluetooth"
                    delegate: EntryWrapper {
                        MaterialIcon {
                            animate: true
                            text: {
                                if (!Bluetooth.defaultAdapter?.enabled) // qmllint disable unresolved-type
                                    return "bluetooth_disabled";
                                if (Bluetooth.devices.values.some(d => d.connected)) // qmllint disable unresolved-type
                                    return "bluetooth_connected";
                                return "bluetooth";
                            }
                            color: root.colour
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "battery"
                    delegate: EntryWrapper {
                        BatteryStatus {
                            colour: root.colour
                        }
                    }
                }
            }
        }
    }

    component EntryWrapper: Item {
        required property var modelData
        required property int index
        default property Item item
        property string name: modelData.id.toLowerCase()

        Layout.alignment: Qt.AlignVCenter

        implicitWidth: item?.implicitWidth ?? 0
        implicitHeight: item?.implicitHeight ?? 0

        children: item
    }
}
