pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import Caelestia
import Caelestia.Config
import qs.components
import qs.services

Item {
    id: root

    required property ScreenState screenState

    readonly property var dashboardTabs: {
        const allTabs = [
            {
                component: dashComponent,
                iconName: "dashboard",
                text: qsTr("Dashboard"),
                enabled: Config.dashboard.showDashboard
            },
            {
                component: mediaComponent,
                iconName: "queue_music",
                text: qsTr("Media"),
                enabled: Config.dashboard.showMedia
            },
            {
                component: performanceComponent,
                iconName: "speed",
                text: qsTr("Performance"),
                enabled: Config.dashboard.showPerformance
            },
            {
                component: weatherComponent,
                iconName: "cloud",
                text: qsTr("Weather"),
                enabled: Config.dashboard.showWeather
            },
            {
                component: agentsComponent,
                iconName: "smart_toy",
                text: qsTr("Agents"),
                // Always on: a showAgents config key would need a plugin
                // rebuild (see dashboardconfig.hpp).
                enabled: true
            }
        ];
        return allTabs.filter(tab => tab.enabled);
    }

    // The open tab. The dashboard is built once and kept while closed (see
    // Wrapper.qml), so it comes back on the tab it was closed on.
    property int currentTab

    readonly property real nonAnimWidth: view.implicitWidth + viewWrapper.anchors.margins * 2
    readonly property real nonAnimHeight: tabs.implicitHeight + tabs.anchors.topMargin + view.implicitHeight + viewWrapper.anchors.margins * 2

    // h and l walk the tab strip, the way they walk windows everywhere else,
    // and wrap around the ends: l off the last tab lands on the first. Only
    // live while the dashboard holds the keyboard, which it does only when it
    // was opened deliberately — see ScreenState.dashboardKeyboard.
    function stepTab(delta: int): void {
        const count = dashboardTabs.length;
        if (count < 1)
            return;
        currentTab = ((currentTab + delta) % count + count) % count;
    }

    // The launcher owns the keyboard whenever it is open (its search field
    // takes the focus on load), so the dashboard does not fight it for one.
    function takeKeyboard(): void {
        if (screenState.dashboardKeyboard && !screenState.launcher)
            forceActiveFocus();
    }

    implicitWidth: nonAnimWidth
    implicitHeight: nonAnimHeight

    onEnabledChanged: {
        if (enabled)
            takeKeyboard();
    }

    Keys.onEscapePressed: screenState.dashboard = false
    Keys.onLeftPressed: stepTab(-1)
    Keys.onRightPressed: stepTab(1)
    // Space plays or pauses from any tab, not only the media one: the
    // dashboard tab carries a player card of its own, and nothing inside
    // the dashboard takes focus, so no child widget wants the key.
    Keys.onPressed: event => {
        if (event.key === Qt.Key_H)
            stepTab(-1);
        else if (event.key === Qt.Key_L)
            stepTab(1);
        else if (event.key === Qt.Key_Space) {
            const player = Players.active;
            if (player?.canTogglePlaying)
                player.togglePlaying();
        } else
            return;
        event.accepted = true;
    }

    Connections {
        function onDashboardKeyboardChanged(): void {
            root.takeKeyboard();
        }

        target: root.screenState
    }

    Tabs {
        id: tabs

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.topMargin: CUtils.clamp(anchors.margins - Config.border.thickness, 0, anchors.margins)
        anchors.margins: Tokens.padding.large

        nonAnimWidth: root.nonAnimWidth - anchors.margins * 2
        currentIndex: root.currentTab
        tabs: root.dashboardTabs
        onTabRequested: index => root.currentTab = index
    }

    ClippingRectangle {
        id: viewWrapper

        anchors.top: tabs.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Tokens.padding.large

        radius: Tokens.rounding.large
        color: "transparent"

        Flickable {
            id: view

            readonly property int currentIndex: root.currentTab
            readonly property Item currentItem: {
                repeater.count; // Trigger update on count change
                return repeater.itemAt(currentIndex);
            }

            readonly property real currentItemX: currentItem?.x ?? 0

            // The tab contentX last settled on, so a geometry change can be
            // told apart from a tab change.
            property Item shownItem: null

            // Set for the length of one contentX write that must land without
            // the slide.
            property bool snapContentX: false

            // Flickable clamps contentX itself while the row layout settles,
            // and that write comes from C++, which drops a declarative
            // binding: the view then stays parked between two tabs while the
            // tab bar still reports the current one. Assert the position on
            // every geometry change instead of binding it.
            //
            // A tab change slides, and so does any correction while that
            // slide is still running. Any other correction snaps: the tabs
            // before this one size to their content (a CPU reading, a usage
            // line), so one of them resizing shifts this tab sideways while
            // it sits still, and sliding after it reads as jitter.
            function showCurrentTab(): void {
                if (dragging || moving)
                    return;
                const tabChanged = currentItem !== shownItem;
                shownItem = currentItem;
                snapContentX = !tabChanged && !contentXAnim.running;
                contentX = currentItemX;
                snapContentX = false;
            }

            anchors.fill: parent

            flickableDirection: Flickable.HorizontalFlick

            implicitWidth: currentItem?.implicitWidth ?? 0
            implicitHeight: currentItem?.implicitHeight ?? 0

            contentWidth: row.implicitWidth
            contentHeight: row.implicitHeight

            Component.onCompleted: showCurrentTab()
            onCurrentItemXChanged: showCurrentTab()
            onContentWidthChanged: showCurrentTab()
            onWidthChanged: showCurrentTab()

            onContentXChanged: {
                if (!moving || !currentItem)
                    return;

                const x = contentX - currentItem.x;
                if (x > currentItem.implicitWidth / 2)
                    root.currentTab = Math.min(root.currentTab + 1, tabs.count - 1);
                else if (x < -currentItem.implicitWidth / 2)
                    root.currentTab = Math.max(root.currentTab - 1, 0);
            }

            onDragEnded: {
                if (!currentItem)
                    return;

                const x = contentX - currentItem.x;
                if (x > currentItem.implicitWidth / 10)
                    root.currentTab = Math.min(root.currentTab + 1, tabs.count - 1);
                else if (x < -currentItem.implicitWidth / 10)
                    root.currentTab = Math.max(root.currentTab - 1, 0);
                else
                    contentX = currentItemX; // Snap back, the drag was too short
            }

            RowLayout {
                id: row

                Repeater {
                    id: repeater

                    model: ScriptModel {
                        values: root.dashboardTabs
                    }

                    // Only the tab in view is built on the spot, so the drawer
                    // has its real size on the first frame and the open
                    // animation starts immediately; the other panes incubate
                    // over the frames that animation already occupies, and are
                    // resident by the time a swipe or a tab click reaches them.
                    // Building all five synchronously stalled the GUI thread
                    // for 120-220ms before the drawer could move at all.
                    // Only the open tab is live and only the tabs in view are
                    // drawn. The view is one offscreen texture (the
                    // ClippingRectangle), so a tab drawn off to the side still
                    // costs a redraw of it whenever anything in it changes,
                    // and a live one starts its feeds the moment the
                    // dashboard opens: the performance cards' readers held up
                    // the first frame of the growth by up to 60ms on a tab
                    // nobody was looking at. Faded out rather than hidden, so
                    // the row keeps its layout.
                    delegate: Loader {
                        required property int index
                        required property var modelData

                        readonly property bool inView: x < view.contentX + view.width && x + width > view.contentX

                        Layout.alignment: Qt.AlignTop

                        enabled: index === view.currentIndex
                        opacity: inView ? 1 : 0
                        asynchronous: index !== view.currentIndex
                        sourceComponent: modelData.component
                    }
                }
            }

            Component {
                id: dashComponent

                Dash {
                    screenState: root.screenState
                }
            }

            Component {
                id: mediaComponent

                Media {
                    screenState: root.screenState
                }
            }

            Component {
                id: performanceComponent

                Performance {}
            }

            Component {
                id: weatherComponent

                WeatherTab {}
            }

            Component {
                id: agentsComponent

                Agents {}
            }

            Behavior on contentX {
                enabled: !view.snapContentX

                Anim {
                    id: contentXAnim
                }
            }
        }
    }

    Behavior on implicitWidth {
        Anim {}
    }

    Behavior on implicitHeight {
        Anim {}
    }
}
