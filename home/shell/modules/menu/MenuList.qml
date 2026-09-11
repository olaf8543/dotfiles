pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services
import qs.modules.menu.items

// The rows of one Omarchy menu page, and the walk between pages.
//
// The page and the history live here rather than in OmarchyMenu because the
// drawer destroys this list on close, which is what makes every open start at
// the route it was asked for.
StyledListView {
    id: root

    required property SearchBar search
    required property ScreenState screenState

    // Set rather than bound, because setActiveMenu() walks it. The route the
    // `menu` IPC asked for is picked up on creation and again whenever it
    // changes, so asking for a page while the menu is already open moves it.
    property string activeMenu
    property var navStack: []

    // The whole path for the header, and the page's own label for anywhere a
    // path would run past the panel.
    readonly property string title: root.activeMenu === "root" ? qsTr("Omarchy") : OmarchyMenu.pathFor(root.activeMenu)
    readonly property string leafTitle: root.activeMenu === "root" ? qsTr("Omarchy") : OmarchyMenu.labelFor(root.activeMenu)

    function setActiveMenu(id: string, push: bool): void {
        const next = OmarchyMenu.item(id) ? id : "root";
        if (push && next !== root.activeMenu)
            root.navStack = root.navStack.concat([root.activeMenu]);

        root.activeMenu = next;
        root.search.text = "";
        root.currentIndex = 0;
        OmarchyMenu.invalidateVolatileProvider(next);
        OmarchyMenu.loadProvider(next);
    }

    // Whether there was anywhere to go. The caller closes the menu when there
    // was not, so escape at the top level is a close.
    function goBack(): bool {
        if (root.activeMenu === "root")
            return false;

        if (root.navStack.length > 0) {
            const previous = root.navStack[root.navStack.length - 1];
            root.navStack = root.navStack.slice(0, -1);
            root.setActiveMenu(previous, false);
            return true;
        }

        root.setActiveMenu(OmarchyMenu.item(root.activeMenu)?.parent || "root", false);
        return true;
    }

    function activate(row: var): void {
        if (!row)
            return;

        if (row.kind === "menu" || row.kind === "link") {
            root.setActiveMenu(row.target || row.itemId, true);
            return;
        }

        // The Theme row runs omarchy's own picker out of the JSONC. This shell
        // has a theme carousel of its own, so the row opens that instead;
        // every other row still runs its shell expression.
        //
        // Keep in sync with `style.theme` in omarchy's omarchy-menu.jsonc.
        if (row.itemId === "style.theme") {
            root.screenState.menu = false;
            root.screenState.launcherQuery = `${GlobalConfig.launcher.actionPrefix}theme `;
            root.screenState.launcher = true;
            return;
        }

        root.screenState.menu = false;

        if (row.kind === "app")
            OmarchyMenu.launchApp(row.appId);
        else
            OmarchyMenu.run(row.action);
    }

    function activateCurrent(): void {
        root.activate(root.currentItem?.modelData);
    }

    model: ScriptModel {
        values: OmarchyMenu.rowsFor(root.activeMenu, root.search.text)
        onValuesChanged: root.currentIndex = 0
    }

    spacing: Tokens.spacing.small
    orientation: Qt.Vertical

    // The launcher's row cap, on purpose: the two panels are the same shape in
    // the same place, and a menu that folds at a different row than the
    // launcher reads as a different size of window.
    implicitHeight: (Tokens.sizes.launcher.itemHeight + spacing) * Math.min(Config.launcher.maxShown, count) - spacing

    preferredHighlightBegin: 0
    preferredHighlightEnd: height
    highlightRangeMode: ListView.ApplyRange

    highlightFollowsCurrentItem: false
    highlight: StyledRect {
        radius: Tokens.rounding.large
        color: Colours.palette.m3onSurface
        opacity: 0.08

        y: root.currentItem?.y ?? 0
        implicitWidth: root.width
        implicitHeight: root.currentItem?.implicitHeight ?? 0

        Behavior on y {
            Anim {}
        }
    }

    delegate: MenuRow {
        list: root
    }

    Component.onCompleted: root.setActiveMenu(OmarchyMenu.route, false)

    StyledScrollBar.vertical: StyledScrollBar {
        flickable: root
    }

    // A search reaches into pages whose rows are enumerated on demand, so the
    // fonts under Style > Font are only findable once they have been read.
    Connections {
        function onRouteChanged(): void {
            root.navStack = [];
            root.setActiveMenu(OmarchyMenu.route, false);
        }

        target: OmarchyMenu
    }

    Connections {
        function onTextChanged(): void {
            if (root.search.text.trim())
                OmarchyMenu.loadProvidersForSearch(root.activeMenu);
        }

        target: root.search
    }
}
