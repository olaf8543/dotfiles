pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.services

// Every action and the keys it answers to, grouped the way gtasks groups them.
Sheet {
    id: root

    // [{name: "Navigation", bindings: [{id, description, category, keys}]}]
    readonly property var groups: {
        const order = [];
        const byName = {};
        for (const binding of Tasks.bindings) {
            if (!byName[binding.category]) {
                byName[binding.category] = [];
                order.push(binding.category);
            }
            byName[binding.category].push(binding);
        }
        return order.map(name => ({
                    name: name,
                    bindings: byName[name]
                }));
    }

    heading: qsTr("Keys")
    keyHints: qsTr("any key closes")
    contentWidth: 420

    Keys.onPressed: event => {
        Tasks.answer(null);
        event.accepted = true;
    }

    VerticalFadeListView {
        Layout.fillWidth: true
        Layout.preferredHeight: Math.min(contentHeight, 520)

        model: root.groups
        clip: true

        delegate: ColumnLayout {
            required property var modelData

            width: ListView.view.width
            spacing: Tokens.spacing.extraSmall

            StyledText {
                Layout.topMargin: Tokens.spacing.small
                text: modelData.name
                font: Tokens.font.label.medium
                color: Colours.palette.m3primary
            }

            Repeater {
                model: modelData.bindings

                delegate: RowLayout {
                    required property var modelData

                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small

                    StyledText {
                        Layout.preferredWidth: 120
                        // An action with no keys left on it says so rather
                        // than leaving the column blank.
                        text: modelData.keys.length > 0 ? modelData.keys.join("  ") : qsTr("unbound")
                        font: Tokens.font.mono.small
                        color: modelData.keys.length > 0 ? Colours.palette.m3onSurface : Colours.palette.m3outline
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: modelData.description
                        font: Tokens.font.body.small
                        color: Colours.palette.m3onSurfaceVariant
                    }
                }
            }
        }
    }
}
