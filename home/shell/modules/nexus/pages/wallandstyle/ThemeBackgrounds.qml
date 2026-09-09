pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.Models
import qs.services

// The images one omarchy theme offers: its backgrounds, and the picture that
// stands for the theme itself.
//
// One of these is held by whatever is drawing a theme -- a tile in a grid, a
// page of backgrounds -- so a page only scans the themes it is showing. The
// theme directory is scanned recursively because the backgrounds sit one level
// down in it; the user's extra backgrounds for the theme are a directory of
// their own, outside it.
QtObject {
    id: root

    required property string theme

    // Every background for the theme, its own and the user's, by file name.
    readonly property list<var> backgrounds: {
        const own = root.themeEntries.filter(e => e.parentDir === root.backgroundsDir);
        return [...own, ...root.userEntries].sort((a, b) => a.name.localeCompare(b.name));
    }

    // What to show for the theme as a whole: the preview image omarchy's own
    // switcher looks for, or the first background when a theme ships none.
    readonly property string preview: {
        for (const name of OmarchyTheme.previewNames) {
            const hit = root.themeEntries.find(e => e.name.toLowerCase() === name);
            if (hit)
                return hit.path;
        }
        return root.backgrounds[0]?.path ?? "";
    }

    readonly property string backgroundsDir: OmarchyTheme.backgroundsDirFor(root.theme)

    readonly property list<QtObject> themeEntries: themeFiles.entries
    readonly property list<QtObject> userEntries: userFiles.entries

    readonly property FileSystemModel themeFiles: FileSystemModel {
        path: OmarchyTheme.themeFor(root.theme)?.dir ?? ""
        filter: FileSystemModel.Images
        recursive: true
        watchChanges: true
    }

    readonly property FileSystemModel userFiles: FileSystemModel {
        path: OmarchyTheme.userBackgroundsDirFor(root.theme)
        filter: FileSystemModel.Images
        watchChanges: true
    }
}
