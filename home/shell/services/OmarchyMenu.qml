pragma Singleton

import "scripts/MenuModel.js" as MenuModel
import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.launcher.services

// The Omarchy menu's model, drawn by modules/menu but owned by Omarchy.
//
// This service is the pipe. The tree, the search ranking and the guard
// batching all live in MenuModel.js, copied from the omarchy.menu plugin, and
// the rows it yields are the rows omarchy-menu shows. What this shell adds is
// caelestia's drawing of them, which is in Content.qml and MenuList.qml.
//
// Two pieces of state are deliberately not here. The open page and the search
// text belong to modules/menu/Content.qml, which the drawer destroys on close,
// so every open starts at the route it was asked for rather than wherever the
// last one was left.
//
// Keep in sync with /usr/share/omarchy/shell/plugins/menu/Menu.qml, which is
// the other reader of the same tree.
Singleton {
    id: root

    readonly property string omarchyPath: Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy"
    readonly property string home: Quickshell.env("HOME")

    readonly property string defaultMenuPath: `${root.omarchyPath}/default/omarchy/omarchy-menu.jsonc`
    readonly property string userMenuPath: `${root.home}/.config/omarchy/extensions/omarchy-menu.jsonc`

    property var defaultMenuItems: []
    property var userMenuItems: []

    // id -> normalised item, and the order the sources declared them in.
    property var items: ({})
    property var itemOrder: []
    property bool loaded: false

    // id -> bool. A `when:` hides its row only on an explicit false, so an
    // unanswered guard shows the row rather than losing it.
    property var whenResults: ({})

    // id -> bool, for the rows that carry a `checked:` marker.
    property var checkedResults: ({})

    property bool guardsPending: false

    // Which provider-backed pages have had their rows filled in. Cleared
    // whenever the tree is rebuilt, because the row ids go with it.
    property var providersLoaded: ({})
    property var providerQueue: []

    // The page the next open lands on, set by the `menu` IPC. Read once by
    // Content.qml on creation, so it does not steer a menu already open.
    property string route: "root"

    // Every provider that is not `apps` is a bash one-liner printing one
    // tab-separated `label\tvalue\tcurrent` row per item. A volatile provider
    // re-runs each time its page is entered, so a font installed since the
    // shell started still shows up.
    readonly property var providers: ({
            fonts: {
                script: "current=$(omarchy-font-current 2>/dev/null); omarchy-font-list 2>/dev/null | while read -r f; do [[ -z $f ]] && continue; printf '%s\\t%s\\t%s\\n' \"$f\" \"$f\" \"$current\"; done",
                icon: "",
                volatile: true,
                actionFor: value => `omarchy-font-set ${root.shellQuote(value)}`
            },
            "power-profiles": {
                script: "current=$(powerprofilesctl get 2>/dev/null); omarchy-powerprofiles-list 2>/dev/null | while read -r p; do [[ -z $p ]] && continue; printf '%s\\t%s\\t%s\\n' \"$p\" \"$p\" \"$current\"; done",
                icon: "󰐋",
                volatile: false,
                actionFor: value => `omarchy-powerprofiles-set autodetect ${root.shellQuote(value)}`
            }
        })

    function shellQuote(value: string): string {
        return `'${String(value).split("'").join("'\\''")}'`;
    }

    function item(id: string): var {
        return MenuModel.item(root.items, id);
    }

    function resolveRoute(input: string): string {
        return MenuModel.resolveRoute(root.items, root.itemOrder, input);
    }

    function pathFor(id: string): string {
        return MenuModel.pathFor(root.items, id);
    }

    function labelFor(id: string): string {
        return MenuModel.labelFor(root.item(id), root.checkedResults);
    }

    // The rows a page shows. With no filter that is its visible children; with
    // one it is every matching descendant, the page's own children first and
    // the deeper hits after them under `section: "drilldown"`.
    function rowsFor(menuId: string, filter: string): var {
        if (!root.loaded)
            return [];

        const active = root.item(menuId) ? menuId : "root";
        const query = filter.trim();

        if (!query) {
            const rows = [];
            for (const id of root.itemOrder) {
                const child = root.item(id);
                if (!child || child.parent !== active)
                    continue;
                if (!MenuModel.isVisible(root.items, root.itemOrder, root.whenResults, child))
                    continue;
                rows.push(MenuModel.displayRow(root.items, root.itemOrder, root.checkedResults, child, child.description, child.order));
            }

            // DesktopEntries reorders its values when an application starts,
            // so the apps page is sorted here rather than left to arrive in
            // whatever order the last refresh produced.
            if (active === "apps")
                rows.sort((a, b) => a.label.toLowerCase().localeCompare(b.label.toLowerCase()) || a.itemId.localeCompare(b.itemId));

            return rows;
        }

        const current = [];
        const drilldown = [];

        for (const id of root.itemOrder) {
            const entry = root.item(id);
            if (!entry || entry.id === "root")
                continue;
            if (!MenuModel.isDescendantOf(root.items, entry.id, active))
                continue;
            if (!MenuModel.matchesQuery(entry, query, MenuModel.isVisible(root.items, root.itemOrder, root.whenResults, entry)))
                continue;

            const detail = MenuModel.parentPathFor(root.items, entry.id);
            const row = MenuModel.displayRow(root.items, root.itemOrder, root.checkedResults, entry, detail, MenuModel.searchScore(root.items, entry, query));
            (entry.parent === active ? current : drilldown).push(row);
        }

        const byScore = (a, b) => a.score - b.score || a.path.localeCompare(b.path);
        current.sort(byScore);
        drilldown.sort(byScore);

        if (current.length > 0 && drilldown.length > 0)
            for (const row of drilldown)
                row.section = "drilldown";

        return current.concat(drilldown);
    }

    // A row's action is a shell expression written in the JSONC, so it runs
    // under a login shell the way omarchy-menu runs it.
    function run(action: string): void {
        if (action)
            Quickshell.execDetached(["bash", "-lc", action]);
    }

    function launchApp(appId: string): void {
        const app = Apps.list.find(a => a.entry?.id === appId);
        if (app)
            Apps.launch(app.entry);
    }

    function rebuild(): void {
        const merged = MenuModel.mergeMenuSources(root.defaultMenuItems, root.userMenuItems);
        root.providersLoaded = ({});
        root.providerQueue = [];
        root.items = merged.items;
        root.itemOrder = merged.itemOrder;
        root.loaded = true;
        root.evaluateGuards();
    }

    function evaluateGuards(): void {
        // Process ignores a command change while it is running, and the lines
        // already read belong to the run in flight, so a second evaluation
        // cannot overwrite the first: it would throw away what has been read
        // and never start. Wait for the run in flight instead.
        if (guardProc.running) {
            root.guardsPending = true;
            return;
        }
        root.guardsPending = false;

        const script = MenuModel.guardScript(root.items);
        if (!script) {
            root.whenResults = ({});
            root.checkedResults = ({});
            return;
        }

        guardProc.collected = "";
        guardProc.command = ["bash", "-lc", script];
        guardProc.running = true;
    }

    // Entering a page is the one moment a volatile list is worth paying for
    // again, because the last pick from it may have reshaped it. Typing does
    // not invalidate, or every keystroke would restart the enumeration.
    function invalidateVolatileProvider(id: string): void {
        const entry = root.item(id);
        const spec = entry?.provider ? root.providers[entry.provider] : null;
        if (spec?.volatile)
            root.providersLoaded[id] = false;
    }

    function loadProvider(id: string): void {
        const entry = root.item(id);
        if (!entry || !entry.provider || root.providersLoaded[id])
            return;

        // The apps page is filled from caelestia's own app list rather than a
        // bash enumeration, so it never touches the provider process.
        if (entry.provider === "apps") {
            root.providersLoaded[id] = true;
            root.mergeAppRows(id);
            return;
        }

        if (!root.providers[entry.provider])
            return;

        if (providerProc.running) {
            if (!root.providerQueue.includes(id))
                root.providerQueue = root.providerQueue.concat([id]);
            return;
        }

        root.providersLoaded[id] = true;
        providerProc.menuId = id;
        providerProc.providerKey = entry.provider;
        providerProc.collected = "";
        providerProc.command = ["bash", "-lc", root.providers[entry.provider].script];
        providerProc.running = true;
    }

    // Every provider-backed page reachable from the open one, so a search that
    // reaches into Fonts finds the fonts.
    function loadProvidersForSearch(menuId: string): void {
        const active = root.item(menuId) ? menuId : "root";

        for (const id of root.itemOrder) {
            const entry = root.item(id);
            if (!entry || !entry.provider || root.providersLoaded[entry.id])
                continue;
            if (active !== "root" && entry.id !== active && !MenuModel.isDescendantOf(root.items, entry.id, active))
                continue;

            root.loadProvider(entry.id);
        }
    }

    function mergeAppRows(menuId: string): void {
        const rows = Apps.list.map(a => a.entry).filter(e => e?.id).map(entry => ({
                    id: `${menuId}.${entry.id}`,
                    parent: menuId,
                    kind: "app",
                    icon: "",
                    iconFont: "",
                    appIcon: entry.icon ?? "",
                    appId: entry.id,
                    label: entry.name,
                    title: "",
                    target: "",
                    description: entry.genericName || entry.comment || "",
                    action: "",
                    provider: "",
                    aliases: entry.keywords ?? [],
                    when: "",
                    checked: "",
                    order: 0
                }));

        const merged = MenuModel.mergeAppRows(root.items, root.itemOrder, rows);
        root.items = merged.items;
        root.itemOrder = merged.itemOrder;
    }

    function mergeProviderRows(text: string, menuId: string, providerKey: string): void {
        const spec = root.providers[providerKey];
        if (!spec)
            return;

        const rows = [];
        const taken = new Set();

        for (const line of text.split("\n")) {
            const parts = line.trim().split("\t");
            const label = parts[0] ?? "";
            if (!label)
                continue;

            const value = parts[1] || parts[0];
            const current = parts[2] ?? "";

            // Distinct values can slugify alike -- Fira Code and Fira-Code
            // both give fira-code -- and a repeated id is dropped, which would
            // silently lose a row. Nudge it until it is the row's own.
            let rowId = `${menuId}.${MenuModel.slugify(value)}`;
            while (taken.has(rowId))
                rowId += "-";
            taken.add(rowId);

            rows.push({
                id: rowId,
                parent: menuId,
                kind: "action",
                icon: value === current ? "✓" : spec.icon,
                iconFont: "",
                appIcon: "",
                appId: "",
                label,
                title: "",
                target: "",
                description: "",
                action: spec.actionFor(value),
                provider: "",
                aliases: [],
                when: "",
                checked: "",
                order: 0
            });
        }

        const merged = MenuModel.swapProviderRows(root.items, root.itemOrder, menuId, rows);
        root.items = merged.items;
        root.itemOrder = merged.itemOrder;
    }

    FileView {
        path: root.defaultMenuPath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            root.defaultMenuItems = MenuModel.parseMenuJsonc(text());
            root.rebuild();
        }
        onLoadFailed: {
            root.defaultMenuItems = [];
            root.rebuild();
        }
    }

    FileView {
        path: root.userMenuPath
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            root.userMenuItems = MenuModel.parseMenuJsonc(text());
            root.rebuild();
        }
        onLoadFailed: {
            root.userMenuItems = [];
            root.rebuild();
        }
    }

    Process {
        id: guardProc

        property string collected

        stdout: SplitParser {
            onRead: data => guardProc.collected += `${data}\n`
        }
        onExited: (exitCode, exitStatus) => {
            // A batch that was killed rather than finished has only answered
            // for the rows it reached, and every id lost with it goes back to
            // showing. Keep the last complete set instead. A signal leaves the
            // exit code at 0, so the status is what tells us.
            if (exitCode !== 0 || exitStatus !== 0) {
                if (root.guardsPending)
                    Qt.callLater(() => root.evaluateGuards());
                return;
            }

            const nextWhen = {};
            const nextChecked = {};

            for (const line of guardProc.collected.split("\n")) {
                // <id>:<w|c>:<0|1>
                const match = line.trim().match(/^(.+):([wc]):([01])$/);
                if (!match)
                    continue;

                if (match[2] === "w")
                    nextWhen[match[1]] = match[3] === "1";
                else
                    nextChecked[match[1]] = match[3] === "1";
            }

            root.whenResults = nextWhen;
            root.checkedResults = nextChecked;

            if (root.guardsPending)
                Qt.callLater(() => root.evaluateGuards());
        }
    }

    Process {
        id: providerProc

        property string menuId
        property string providerKey
        property string collected

        stdout: SplitParser {
            onRead: data => providerProc.collected += `${data}\n`
        }
        onExited: {
            root.mergeProviderRows(providerProc.collected, providerProc.menuId, providerProc.providerKey);

            const next = root.providerQueue.slice();
            root.providerQueue = [];
            for (const id of next)
                root.loadProvider(id);
        }
    }

    IpcHandler {
        function open(route: string): void {
            root.route = root.resolveRoute(route || "root");
            ShellState.forActive().menu = true;
        }

        function toggle(route: string): void {
            const screenState = ShellState.forActive();
            const next = root.resolveRoute(route || "root");

            // Asking for the page already showing closes the menu, the way
            // `omarchy-menu toggle <route>` does.
            if (screenState.menu && root.route === next) {
                screenState.menu = false;
                return;
            }

            root.route = next;
            screenState.menu = true;
        }

        function close(): void {
            ShellState.forActive().menu = false;
        }

        function refresh(): void {
            root.evaluateGuards();
        }

        target: "menu"
    }
}
