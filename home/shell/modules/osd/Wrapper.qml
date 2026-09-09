pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.services

Item {
    id: root

    required property ShellScreen screen
    required property ScreenState screenState
    required property bool sidebarOrSessionVisible

    property bool hovered
    readonly property Brightness.Monitor monitor: Brightness.getMonitorForScreen(root.screen)
    // The equaliser is opened deliberately by its keybind, so it shows even
    // where the OSD itself is switched off.
    readonly property bool shouldBeActive: screenState.osd && (Config.osd.enabled || screenState.osdEqualiser) && !(screenState.utilities && Config.utilities.enabled)
    property real offsetScale: shouldBeActive ? 0 : 1
    property real sidebarOffset: sidebarOrSessionVisible ? 12 : 0

    // Which face the panel shows. Latched rather than read straight off the
    // screen state: closing sets osd and osdEqualiser false in the same
    // instant, and reading the state directly would swap the sliders back to
    // volume and brightness while the panel is still sliding out. The swap
    // happens once the panel is off screen instead, where nothing can see it.
    property bool equaliserFace

    property real volume
    property bool muted
    property real sourceVolume
    property bool sourceMuted
    property real brightness

    // Called for a volume or brightness change, which wants the sliders it
    // belongs to rather than whatever the panel was last showing.
    function show(): void {
        screenState.osdEqualiser = false;
        screenState.osd = true;
        timer.restart();
    }

    Component.onCompleted: {
        volume = Audio.volume;
        muted = Audio.muted;
        sourceVolume = Audio.sourceVolume;
        sourceMuted = Audio.sourceMuted;
        brightness = root.monitor?.brightness ?? 0;
    }

    visible: offsetScale < 1
    anchors.rightMargin: (-implicitWidth - 5 - sidebarOffset) * offsetScale
    implicitWidth: content.implicitWidth
    implicitHeight: content.implicitHeight
    opacity: 1 - offsetScale

    Behavior on offsetScale {
        Anim {}
    }

    Binding {
        // RestoreNone is the whole point: the default restore mode puts the
        // property back to what it was before the binding applied, which is
        // exactly the mid-exit swap this latch exists to prevent.
        target: root
        property: "equaliserFace"
        value: root.screenState.osdEqualiser
        when: root.shouldBeActive || !root.visible
        restoreMode: Binding.RestoreNone
    }

    Connections {
        function onMutedChanged(): void {
            root.show();
            root.muted = Audio.muted;
        }

        function onVolumeChanged(): void {
            root.show();
            root.volume = Audio.volume;
        }

        function onSourceMutedChanged(): void {
            root.show();
            root.sourceMuted = Audio.sourceMuted;
        }

        function onSourceVolumeChanged(): void {
            root.show();
            root.sourceVolume = Audio.sourceVolume;
        }

        target: Audio
    }

    Connections {
        function onBrightnessChanged(): void {
            root.show();
            root.brightness = root.monitor?.brightness ?? 0;
        }

        target: root.monitor
    }

    Timer {
        id: timer

        interval: root.Config.osd.hideDelay
        onTriggered: {
            // The equaliser stays until it is dismissed. It is opened to be
            // typed at, and a panel that disappears mid-adjustment is worse
            // than one the user has to close.
            if (!root.hovered && !root.screenState.osdEqualiser)
                root.screenState.osd = false;
        }
    }

    Loader {
        id: content

        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left

        asynchronous: true
        active: root.shouldBeActive || root.visible

        sourceComponent: Content {
            monitor: root.monitor
            screenState: root.screenState
            equaliser: root.equaliserFace
            volume: root.volume
            muted: root.muted
            sourceVolume: root.sourceVolume
            sourceMuted: root.sourceMuted
            brightness: root.brightness
        }
    }
}
