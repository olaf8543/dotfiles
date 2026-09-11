pragma ComponentBehavior: Bound

import "items"
import QtQuick
import Quickshell
import Caelestia.Config
import qs.components.controls
import qs.services
import qs.modules.launcher.services

// The launcher's theme mode: one large wallpaper per Omarchy theme, scrolled
// through the way WallpaperList scrolls wallpapers.
//
// Left and right walk the themes, up and down walk the centred theme's own
// wallpapers, and picking a card applies both.
//
// Scrolling retints this shell but applies nothing. The theme equivalent of
// what the wallpaper carousel does on every step is `omarchy-theme-set`, which
// rewrites the terminal, btop and GTK configs along with the shell's, and that
// is far too much work for a scroll step. Schemes.preview does the shell half
// of it in process instead, and the rest waits for a card to be picked.
PathView {
    id: root

    required property SearchBar search
    required property var screenState
    required property var panels
    required property var content

    // Which of the centred theme's wallpapers its card is showing. Moving to
    // another theme starts from that theme's first again.
    property int wallpaperIndex

    // The card is a 16:9 picture with the launcher's card padding around it.
    // The slot, the panel and the delegate are all sized from these, so the
    // picture width is the only number to change. There is no scheme height
    // token for the same reason: a wallpaper is 16:9.
    readonly property int pictureWidth: Tokens.sizes.launcher.schemeWidth
    readonly property int pictureHeight: Math.round(pictureWidth / 16 * 9)

    // A slot the width of a card drawn at 0.8, which is WallpaperList's
    // packing: the cards either side of the centre sit edge to edge, and the
    // centred one grows over them by a tenth of a card. The captions are drawn
    // over the pictures rather than under them so that overlap cannot eat one.
    readonly property int itemWidth: (pictureWidth + Tokens.padding.medium * 2) * 0.8
    readonly property int itemHeight: pictureHeight + Tokens.padding.large + Tokens.padding.medium

    readonly property string searchTerm: Schemes.transformSearch(root.search.text)

    // The theme the carousel is parked on, which is the one that previews.
    // Read from the model rather than from `currentItem`, which is still null
    // while the delegate for a freshly changed index is being built.
    readonly property var centredTheme: scriptModel.values[root.currentIndex] ?? null

    // The room the launcher has to draw in.
    //
    // Keep in sync with modules/launcher/WallpaperList.qml, which measures the
    // same space the same way.
    readonly property int maxWidth: {
        const screen = (QsWindow.window as QsWindow)?.screen;
        if (!screen)
            return 0;

        // Screen width - 4x outer rounding - 2x max side thickness (cause centered)
        const barMargins = Math.max(Config.border.thickness, panels.bar.implicitWidth);
        let outerMargins = 0;
        if (panels.popouts.hasCurrent && panels.popouts.currentCenter + panels.popouts.nonAnimHeight / 2 > screen.height - content.implicitHeight - Config.border.thickness * 2)
            outerMargins = panels.popouts.nonAnimWidth;
        if ((screenState.utilities || screenState.sidebar) && panels.utilities.implicitWidth > outerMargins)
            outerMargins = panels.utilities.implicitWidth;

        return screen.width - Config.border.rounding * 4 - (barMargins + outerMargins) * 2;
    }

    // Cards on the path. One more than the view holds, because the path runs
    // half a slot past each edge and the outermost pair is centred on those
    // edges: that is what leaves half a card showing either side.
    //
    // Odd, because a PathView spaces its items evenly along the path and the
    // centred card wants the same number of neighbours on both sides.
    readonly property int pathItems: {
        if (root.maxWidth <= 0)
            return 0;

        const fits = Math.floor(root.maxWidth / itemWidth) + 1;
        const visible = Math.min(fits, Config.launcher.maxSchemes, scriptModel.values.length);

        if (visible === 2)
            return 1;
        if (visible > 1 && visible % 2 === 0)
            return visible - 1;
        return visible;
    }

    // Opens parked on the theme in use, so the picker starts where the user
    // already is. A search parks on its best match instead.
    //
    // Called again whenever the active theme lands, because OmarchyTheme reads
    // it from a file and may not have it yet on the way in.
    function parkOnCurrent(): void {
        if (root.searchTerm) {
            root.currentIndex = 0;
            return;
        }

        const index = scriptModel.values.findIndex(t => t.name === Schemes.currentTheme);
        root.currentIndex = index === -1 ? 0 : index;
    }

    // Walks the centred theme's wallpapers. A theme with one wallpaper, or
    // none, has nothing to walk.
    function stepWallpaper(delta: int): void {
        const count = root.currentItem?.modelData?.wallpapers?.length ?? 0;
        if (count < 2)
            return;

        root.wallpaperIndex = (root.wallpaperIndex + delta + count) % count;
    }

    model: ScriptModel {
        id: scriptModel

        values: Schemes.query(root.search.text)
        onValuesChanged: root.parkOnCurrent()
    }

    // Re-read on the way in, so a theme installed since the last open is drawn
    // with its wallpaper rather than an empty card.
    Component.onCompleted: {
        Schemes.reload();
        parkOnCurrent();
    }

    onCurrentIndexChanged: root.wallpaperIndex = 0
    onCentredThemeChanged: Schemes.preview(root.centredTheme)

    // Closing the picker without choosing puts the theme in use back on
    // screen. A preview held over a switch already in flight stays up.
    Component.onDestruction: Schemes.stopPreview()

    implicitWidth: Math.max(1, Math.min(pathItems, count) - 1) * itemWidth
    implicitHeight: itemHeight
    pathItemCount: pathItems
    cacheItemCount: 4

    snapMode: PathView.SnapToItem
    preferredHighlightBegin: 0.5
    preferredHighlightEnd: 0.5
    highlightRangeMode: PathView.StrictlyEnforceRange

    delegate: SchemeItem {
        screenState: root.screenState
        pictureWidth: root.pictureWidth
        pictureHeight: root.pictureHeight
        wallpaperIndex: root.wallpaperIndex
    }

    // Half a slot of path hangs off each end of the view, so the first and last
    // card are centred on the edges and only half of each is drawn. Making the
    // view narrower than the path instead would pack every card tighter,
    // because a PathView spaces its items at path length over pathItemCount.
    //
    // The kink at the halfway mark carries the z ordering, and sits at the
    // middle of the path only because both legs are the same length.
    path: Path {
        startX: -root.itemWidth / 2
        startY: root.height / 2

        PathAttribute {
            name: "z"
            value: 0
        }
        PathLine {
            x: root.width / 2
            relativeY: 0
        }
        PathAttribute {
            name: "z"
            value: 1
        }
        PathLine {
            x: root.width + root.itemWidth / 2
            relativeY: 0
        }
    }

    Connections {
        function onCurrentThemeChanged(): void {
            root.parkOnCurrent();
        }

        target: Schemes
    }
}
