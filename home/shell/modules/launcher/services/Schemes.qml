pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.services
import qs.utils

// The launcher's theme picker, reached with `>theme` or upstream's `>scheme`.
//
// Upstream listed caelestia's own colour schemes here and applied them with
// `caelestia scheme set`, which writes the palette file directly. Omarchy owns
// colour, so that route retinted this shell and left the terminal, btop, GTK
// and everything else on the old theme. The list is every Omarchy theme now,
// and picking one goes through OmarchyTheme, which runs `omarchy-theme-set`
// and lets the theme-set hook retint the shell on its way back.
//
// Scrolling the carousel retints this shell as it goes, which is a different
// mechanism from picking a card. A preview only fills the spare palette
// `Colours` carries for the purpose, so it costs a binding update and reaches
// nothing outside this process: the terminal, btop and GTK keep the theme in
// use until a card is actually picked.
//
// Keep in sync with services/OmarchyTheme.qml, which enumerates the themes.
// This file adds each theme's wallpapers, which the carousel draws and which
// OmarchyTheme has no reason to carry.
Searcher {
    id: root

    // Every wallpaper a theme offers, in the order omarchy cycles them. Shape:
    // {"<theme>": ["<path>", ...]}
    property var wallpapers: ({})

    // Fallback picture per theme, for a theme carrying no wallpaper at all.
    // Shape: {"<theme>": "<path>"}
    property var previews: ({})

    // The theme Omarchy has applied, which is what a card's badge follows.
    readonly property string currentTheme: OmarchyTheme.themeName

    readonly property list<string> themeDirs: OmarchyTheme.themes.map(t => t.dir)

    // Where omarchy keeps the wallpapers a user added for a theme, as one
    // directory per theme name. Passed to the walk whole rather than per theme,
    // so a theme with none costs nothing.
    readonly property string userBackgroundsRoot: `${OmarchyTheme.configPath}/backgrounds`

    // Every scheme read this session, as the JSON text the bridge printed.
    // Shape: {"<theme>": "<json>"}. A theme's palette only changes when the
    // theme itself is edited on disk, which outlives one trip through the
    // launcher, so a theme is read at most once.
    property var schemeCache: ({})

    // The theme the carousel is parked on, or "" when nothing is previewing.
    property string previewTheme

    // The theme the bridge is being read for, which is not always the one the
    // carousel is on: a read started before the last scroll step is still
    // worth caching when it lands.
    property string loadingTheme

    // Set while a preview stands in for a theme switch already in flight, so
    // the preview outlives the carousel that started it.
    property bool previewHeld

    function transformSearch(search: string): string {
        // Searcher trims before calling this, so a bare `>theme` has no
        // trailing space left to match on.
        const prefix = GlobalConfig.launcher.actionPrefix;
        for (const word of ["scheme", "theme"])
            if (search.startsWith(`${prefix}${word}`))
                return search.slice(`${prefix}${word}`.length).trim();

        return search;
    }

    function selector(item: var): string {
        return `${item.label} ${item.name}`;
    }

    // The picture omarchy's own theme switcher shows for a theme, matched on
    // the whole file name so a theme's `preview-unlock.png` is not mistaken for
    // its preview.
    //
    // Keep in sync with modules/nexus/pages/wallandstyle/ThemeBackgrounds.qml,
    // which resolves the same image for one theme at a time.
    function pickPreview(paths: list<string>): string {
        for (const name of OmarchyTheme.previewNames) {
            const hit = paths.find(p => p.slice(p.lastIndexOf("/") + 1).toLowerCase() === name);
            if (hit)
                return hit;
        }

        return "";
    }

    // Retints the shell as the theme the carousel is parked on, applying
    // nothing. The theme already in use needs no preview, since its palette is
    // the one the shell is wearing.
    function preview(theme: Theme): void {
        if (!theme || theme.name === root.currentTheme) {
            root.stopPreview();
            return;
        }

        root.previewTheme = theme.name;

        // A theme read earlier repaints with no process and no wait, so
        // walking back over the carousel is immediate.
        if (root.schemeCache[theme.name]) {
            previewTimer.stop();
            root.showScheme(theme.name);
            return;
        }

        previewTimer.restart();
    }

    // Drops the preview, unless it is standing in for a switch in flight.
    function stopPreview(): void {
        previewTimer.stop();
        root.previewTheme = "";

        if (!root.previewHeld)
            Colours.showPreview = false;
    }

    // Loads a scheme already read into the spare palette. Every binding that
    // reads `Colours.palette` follows on the next frame.
    function showScheme(name: string): void {
        const data = root.schemeCache[name];
        if (!data)
            return;

        Colours.load(data, true);
        Colours.showPreview = true;
    }

    // Asks the bridge what a theme would install. `--theme` prints the scheme
    // and writes nothing, so this is safe to run for a theme nobody has picked.
    function loadScheme(name: string): void {
        if (!name)
            return;

        root.loadingTheme = name;
        readScheme.command = ["omarchy-caelestia-scheme", "--theme", name];
        readScheme.running = true;
    }

    // Keeps the preview up while `omarchy-theme-set` works, so picking a card
    // does not snap the shell back to the old theme for the second or two the
    // switch takes. `Colours` says when the applied palette has landed.
    function holdPreview(name: string): void {
        if (root.previewTheme !== name || !Colours.showPreview)
            return;

        root.previewHeld = true;
        holdTimeout.restart();
    }

    function releasePreview(): void {
        if (!root.previewHeld)
            return;

        root.previewHeld = false;
        holdTimeout.stop();

        if (!root.previewTheme)
            Colours.showPreview = false;
    }

    // Applies a theme, and with it the wallpaper the card was drawing, so
    // picking a card gives what it showed.
    //
    // Picking the theme already in use only moves the background, and only
    // when a different one of its wallpapers is showing: re-confirming the
    // theme you are already on is no reason to retint everything, but walking
    // its wallpapers and picking one has to land somewhere.
    function apply(theme: Theme, wallpaper: string): void {
        if (!theme)
            return;

        if (theme.name === OmarchyTheme.themeName) {
            if (wallpaper && wallpaper !== OmarchyTheme.background)
                OmarchyTheme.setBackground(wallpaper);
            return;
        }

        if (wallpaper)
            OmarchyTheme.apply(theme.name, wallpaper);
        else
            OmarchyTheme.setTheme(theme.name);

        root.holdPreview(theme.name);
    }

    function reload(): void {
        // `find` with no starting directory walks the working directory, so an
        // empty theme list has to stay a no-op. Restarted rather than started,
        // because the directory list a running walk was built from may be
        // stale.
        if (root.themeDirs.length === 0)
            return;

        readImages.running = false;
        readImages.running = true;
    }

    // Sorted here rather than trusted from `Variants`, whose `instances` come
    // out in creation order: the theme list is rebuilt as each themes directory
    // loads, so the picker would otherwise be ordered by discovery.
    list: [...themes.instances].sort((a, b) => a.name.localeCompare(b.name))
    useFuzzy: GlobalConfig.launcher.useFuzzy.schemes
    keys: ["label", "name"]
    weights: [0.9, 0.1]

    onThemeDirsChanged: root.reload()

    Variants {
        id: themes

        model: OmarchyTheme.themes

        Theme {}
    }

    // One walk over every theme directory and over omarchy's per-theme
    // backgrounds directory, rather than a FileSystemModel each: fifty watched
    // directory trees cost more than a read on the way into the picker. `-L`
    // because a theme directory and every linked wallpaper is a symlink, and
    // the depth reaches `<theme>/preview.png`, `<theme>/backgrounds/*` and
    // `<config>/backgrounds/<theme>/*`.
    Process {
        id: readImages

        command: ["find", "-L", ...root.themeDirs, root.userBackgroundsRoot, "-maxdepth", "2", "-regextype", "posix-extended", "-type", "f", "-iregex", ".*\\.(png|jpe?g|webp|gif|bmp)"]
        stdout: StdioCollector {
            onStreamFinished: {
                // The directory a found file has to sit in to count, one map per
                // role. A theme's own backgrounds and the user's backgrounds for
                // it are the two directories `omarchy-theme-set` cycles.
                const themeFor = {};
                const wallpaperFor = {};
                for (const theme of OmarchyTheme.themes) {
                    themeFor[theme.dir] = theme.name;
                    wallpaperFor[`${theme.dir}/backgrounds`] = theme.name;
                    wallpaperFor[`${root.userBackgroundsRoot}/${theme.name}`] = theme.name;
                }

                const walls = {};
                const candidates = {};
                for (const path of text.split("\n")) {
                    const dir = path.slice(0, path.lastIndexOf("/"));

                    const wallpaperTheme = wallpaperFor[dir];
                    if (wallpaperTheme) {
                        if (!walls[wallpaperTheme])
                            walls[wallpaperTheme] = [];
                        walls[wallpaperTheme].push(path);
                        continue;
                    }

                    const previewTheme = themeFor[dir];
                    if (previewTheme) {
                        if (!candidates[previewTheme])
                            candidates[previewTheme] = [];
                        candidates[previewTheme].push(path);
                    }
                }

                // Sorted by full path, the order `omarchy-theme-set` picks from,
                // which puts the wallpapers a user added for a theme ahead of
                // the ones the theme ships.
                const previews = {};
                for (const name of Object.keys(walls))
                    walls[name].sort();
                for (const name of Object.keys(candidates))
                    previews[name] = root.pickPreview(candidates[name]);

                root.wallpapers = walls;
                root.previews = previews;
            }
        }
    }

    // A scroll step lands as soon as the carousel snaps, so a flick through ten
    // themes would ask the bridge for ten schemes. Only the theme still centred
    // when the flick stops is worth a process.
    Timer {
        id: previewTimer

        interval: 120
        onTriggered: {
            // A read already in flight is for some other theme. Waiting it out
            // keeps this to one bridge at a time and keeps the request that
            // arrived mid-read from being dropped.
            if (readScheme.running) {
                restart();
                return;
            }

            root.loadScheme(root.previewTheme);
        }
    }

    // `omarchy-theme-set` can fail, and so can the hook that rewrites the
    // scheme file. A held preview with nothing coming to release it would
    // leave the shell wearing a theme that was never applied.
    Timer {
        id: holdTimeout

        interval: 15000
        onTriggered: root.releasePreview()
    }

    Process {
        id: readScheme

        stdout: StdioCollector {
            onStreamFinished: {
                const name = root.loadingTheme;

                // A theme the bridge could not resolve prints its complaint on
                // stderr and nothing here, and is left uncached so a later
                // visit tries again.
                if (!name || !text.startsWith("{"))
                    return;

                root.schemeCache[name] = text;
                if (root.previewTheme === name)
                    root.showScheme(name);
            }
        }
    }

    Connections {
        function onCurrentLoaded(): void {
            root.releasePreview();
        }

        target: Colours
    }

    component Theme: QtObject {
        required property var modelData
        readonly property string name: modelData.name
        readonly property string label: modelData.label

        readonly property list<string> wallpapers: root.wallpapers[modelData.name] ?? []

        // What the card draws, and what applying the theme sets as the
        // background, so the card is honest about what picking it does. A theme
        // with no wallpaper falls back to omarchy's preview picture, and
        // applying it leaves the background to `omarchy-theme-set`.
        readonly property string wallpaper: root.wallpapers[modelData.name]?.[0] ?? ""
        readonly property string preview: wallpaper || (root.previews[modelData.name] ?? "")
    }
}
