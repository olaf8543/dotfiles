pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Models

// The active Omarchy theme and background, and every theme available to switch
// to, behind the nexus Wallpaper & style pages.
//
// Omarchy owns colour here. `omarchy-theme-set` runs the theme-set hook, which
// runs `omarchy-caelestia-scheme`, which rewrites the scheme file `Colours`
// watches -- so a theme applied through this service retints the shell without
// anything else being asked to. Nothing in this file may call
// `caelestia wallpaper` or `caelestia scheme`: both write a palette of their
// own and would fight the theme.
//
// Keep in sync with omarchy's own enumeration: a theme is a directory under
// ~/.config/omarchy/themes or $OMARCHY_PATH/themes (the user copy winning, as
// in `omarchy-theme-dir`), and its backgrounds are `<dir>/backgrounds` plus
// ~/.config/omarchy/backgrounds/<theme>, the two directories
// `omarchy-theme-bg-next` cycles through.
Singleton {
    id: root

    readonly property string home: Quickshell.env("HOME")
    readonly property string omarchyPath: Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy"
    readonly property string statePath: `${Quickshell.env("XDG_STATE_HOME") || `${root.home}/.local/state`}/omarchy/current`
    readonly property string configPath: `${Quickshell.env("XDG_CONFIG_HOME") || `${root.home}/.config`}/omarchy`

    readonly property string userThemesDir: `${root.configPath}/themes`
    readonly property string systemThemesDir: `${root.omarchyPath}/themes`

    // Every theme, each name only once and a user copy winning. Shape:
    // [{name, label, dir, userInstalled}], where `name` is the directory name
    // `omarchy-theme-set` takes and `label` is how omarchy words it.
    readonly property list<var> themes: {
        const list = [];
        const seen = new Set();

        for (const entry of root.userThemeEntries) {
            seen.add(entry.name);
            list.push(root.describe(entry, true));
        }
        for (const entry of root.systemThemeEntries)
            if (!seen.has(entry.name))
                list.push(root.describe(entry, false));

        return list.sort((a, b) => a.name.localeCompare(b.name));
    }

    // The model's own entry lists, as lists rather than as list properties, so
    // the array methods above are available on them.
    readonly property list<QtObject> userThemeEntries: userThemes.entries
    readonly property list<QtObject> systemThemeEntries: systemThemes.entries

    // The active theme's directory name, e.g. "tokyo-night".
    property string themeName

    readonly property string themeLabel: root.themeName ? root.labelFor(root.themeName) : qsTr("Unknown")
    readonly property var currentTheme: root.themeFor(root.themeName)

    // The image the background symlink resolves to. Read on demand rather than
    // watched: a background set by another route (omarchy's own picker,
    // SUPER+CTRL+SPACE) shows up the next time refresh() runs.
    property string background

    readonly property string backgroundLabel: root.background ? root.backgroundLabelFor(root.background) : qsTr("None")

    // The file names omarchy's theme switcher looks for, in its order, before
    // falling back to a theme's first background.
    readonly property list<string> previewNames: ["preview.png", "preview.jpg", "preview.jpeg", "preview.webp"]

    // A background waiting on a theme switch to finish, so the theme's own
    // choice of background does not win over the one that was clicked.
    property string pendingBackground

    function describe(entry: var, userInstalled: bool): var {
        return {
            name: entry.name,
            label: root.labelFor(entry.name),
            dir: entry.path,
            userInstalled
        };
    }

    // Title-cased the way `omarchy-theme-list` words a directory name.
    function labelFor(name: string): string {
        return name.split("-").map(word => word.slice(0, 1).toUpperCase() + word.slice(1)).join(" ");
    }

    // Title-cased the way `omarchy-theme-bg-current` words a file name: the
    // extension and any sort prefix dropped, dashes as spaces.
    function backgroundLabelFor(path: string): string {
        const base = path.slice(path.lastIndexOf("/") + 1).replace(/\.[^.]+$/, "").replace(/^\d+-/, "");
        return root.labelFor(base);
    }

    function themeFor(name: string): var {
        return root.themes.find(t => t.name === name) ?? null;
    }

    // Where a theme's own backgrounds live.
    function backgroundsDirFor(name: string): string {
        const theme = root.themeFor(name);
        return theme ? `${theme.dir}/backgrounds` : "";
    }

    // Where backgrounds the user added for a theme live, which omarchy cycles
    // through alongside the theme's own.
    function userBackgroundsDirFor(name: string): string {
        return name ? `${root.configPath}/backgrounds/${name}` : "";
    }

    function setTheme(name: string): void {
        if (!name || name === root.themeName)
            return;

        root.themeName = name;
        themeProc.command = ["omarchy-theme-set", name];
        themeProc.running = true;
    }

    function setBackground(path: string): void {
        if (!path)
            return;

        root.background = path;
        bgProc.command = ["omarchy-theme-bg-set", path];
        bgProc.running = true;
    }

    // A background belonging to another theme brings that theme with it, so the
    // palette and the image on screen come from the same theme. The background
    // waits for the theme to land, because `omarchy-theme-set` picks one of its
    // own on the way through.
    function apply(name: string, path: string): void {
        if (!name || name === root.themeName) {
            root.setBackground(path);
            return;
        }

        root.background = path;
        root.pendingBackground = path;
        root.setTheme(name);
    }

    function nextBackground(): void {
        nextProc.running = true;
    }

    // Re-renders the active theme from its templates, which is what picks up a
    // theme edited on disk. Keeps the background it already has.
    function reapply(): void {
        refreshProc.running = true;
    }

    // Re-reads what omarchy has applied. The theme name is watched, so this is
    // really about the background symlink.
    function refresh(): void {
        bgReadProc.running = true;
    }

    Component.onCompleted: root.refresh()

    FileView {
        path: `${root.statePath}/theme.name`
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            root.themeName = text().trim();
            root.refresh();
        }
    }

    FileSystemModel {
        id: userThemes

        // Not recursive: a theme directory may be a symlink, which recursion
        // would refuse to enter, and only the directory names are wanted here.
        path: root.userThemesDir
        filter: FileSystemModel.Dirs
        watchChanges: true
    }

    FileSystemModel {
        id: systemThemes

        path: root.systemThemesDir
        filter: FileSystemModel.Dirs
        watchChanges: true
    }

    Process {
        id: bgReadProc

        command: ["readlink", "-f", `${root.statePath}/background`]
        stdout: StdioCollector {
            onStreamFinished: root.background = text.trim()
        }
    }

    Process {
        id: themeProc

        onExited: {
            if (root.pendingBackground) {
                const path = root.pendingBackground;
                root.pendingBackground = "";
                root.setBackground(path);
            } else {
                root.refresh();
            }
        }
    }

    Process {
        id: bgProc

        onExited: root.refresh()
    }

    Process {
        id: nextProc

        command: ["omarchy-theme-bg-next"]
        onExited: root.refresh()
    }

    Process {
        id: refreshProc

        command: ["omarchy-theme-refresh"]
        onExited: root.refresh()
    }
}
