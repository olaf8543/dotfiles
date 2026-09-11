pragma ComponentBehavior: Bound

import QtQuick
import Caelestia
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.services

// The Omarchy menu drawn as a caelestia panel: the launcher's shape, with a
// breadcrumb header above the rows because the menu is a tree and the launcher
// is not.
Item {
    id: root

    required property ScreenState screenState
    required property real maxHeight

    readonly property int padding: Tokens.padding.large
    readonly property int rounding: Tokens.rounding.extraLarge

    implicitWidth: listWrapper.width + padding * 2
    implicitHeight: search.height + listWrapper.height + padding + search.anchors.bottomMargin

    Item {
        id: listWrapper

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: search.top
        anchors.bottomMargin: root.padding

        implicitWidth: Tokens.sizes.launcher.itemWidth
        implicitHeight: header.implicitHeight + list.implicitHeight + root.padding + Tokens.spacing.small

        Item {
            id: header

            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right

            implicitHeight: title.implicitHeight + Tokens.padding.small * 2

            MaterialIcon {
                id: back

                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter

                text: "arrow_back"
                color: Colours.palette.m3onSurfaceVariant
                fontStyle: Tokens.font.icon.medium
                opacity: list.activeMenu === "root" ? 0 : 1

                StateLayer {
                    anchors.margins: -Tokens.padding.small
                    radius: Tokens.rounding.full
                    disabled: list.activeMenu === "root"
                    onClicked: list.goBack()
                }

                Behavior on opacity {
                    Anim {}
                }
            }

            StyledText {
                id: title

                anchors.left: back.right
                anchors.right: parent.right
                anchors.leftMargin: Tokens.spacing.medium
                anchors.verticalCenter: parent.verticalCenter

                text: list.title
                font: Tokens.font.title.small
                color: Colours.palette.m3onSurfaceVariant
                elide: Text.ElideLeft
            }
        }

        MenuList {
            id: list

            objectName: "omarchyMenuList"

            anchors.top: header.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: Tokens.spacing.small

            height: Math.min(implicitHeight, root.maxHeight - search.implicitHeight - header.implicitHeight - root.padding * 3)

            search: search
            screenState: root.screenState
        }
    }

    SearchBar {
        id: search

        objectName: "omarchyMenuSearch"

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: root.padding
        anchors.bottomMargin: CUtils.clamp(root.padding - Config.border.thickness, 0, root.padding)

        topPadding: Math.round((Tokens.padding.medium + Tokens.padding.large) / 2)
        bottomPadding: Math.round((Tokens.padding.medium + Tokens.padding.large) / 2)

        placeholderText: qsTr("Search %1").arg(list.leafTitle)

        onAccepted: list.activateCurrent()

        Keys.onUpPressed: list.decrementCurrentIndex()
        Keys.onDownPressed: list.incrementCurrentIndex()

        // Escape walks back out of the tree before it closes the menu, so the
        // way in and the way out are the same number of presses.
        Keys.onEscapePressed: {
            if (!list.goBack())
                root.screenState.menu = false;
        }

        // The vim keys are held down with control because this surface is a
        // text field: bare hjkl has to reach the search. Ctrl+H and Ctrl+L
        // walk the tree, Ctrl+J and Ctrl+K walk the rows.
        Keys.onPressed: event => {
            if (event.modifiers & Qt.ControlModifier) {
                if (event.key === Qt.Key_J || event.key === Qt.Key_N) {
                    list.incrementCurrentIndex();
                    event.accepted = true;
                } else if (event.key === Qt.Key_K || event.key === Qt.Key_P) {
                    list.decrementCurrentIndex();
                    event.accepted = true;
                } else if (event.key === Qt.Key_H) {
                    list.goBack();
                    event.accepted = true;
                } else if (event.key === Qt.Key_L) {
                    list.activateCurrent();
                    event.accepted = true;
                }
            } else if (event.key === Qt.Key_Tab) {
                list.incrementCurrentIndex();
                event.accepted = true;
            } else if (event.key === Qt.Key_Backtab) {
                list.decrementCurrentIndex();
                event.accepted = true;
            } else if (event.key === Qt.Key_Backspace && !search.text) {
                // Backspacing past the start of an empty search leaves the
                // page, which is the same gesture a file manager answers to.
                list.goBack();
                event.accepted = true;
            }
        }

        Component.onCompleted: forceActiveFocus()

        Connections {
            function onMenuChanged(): void {
                if (!root.screenState.menu)
                    search.text = "";
            }

            target: root.screenState
        }
    }
}
