pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Io
import qs.utils

// The clipboard's picture, written out as a file the daemon can send.
//
// Google takes an attachment as a path, and a picture copied out of a browser,
// an image editor or a screenshot tool is bytes on the clipboard with no file
// behind them -- so pasting one into the reply box means writing it out first.
//
// Nothing here knows in advance whether the clipboard holds a picture at all.
// `save` asks, and answers with "" for a clipboard holding anything else,
// which is the reply box's cue to paste it as text the way it always has.
QtObject {
    id: root

    // Where a written-out picture lands. The daemon opens the file when the
    // send goes out rather than when it is attached, so it has to outlive the
    // paste: a draft left overnight has to find it still there.
    readonly property string dir: `${Paths.cache}/messages`

    // How long one is kept. Long enough for that draft, short enough that a
    // directory nothing else prunes does not grow for the life of the machine.
    readonly property int keepMinutes: 24 * 60

    // What to call with the file, or with "" for a clipboard with no picture
    // on it. Held for as long as the read takes, which is one process.
    property var pending: null

    readonly property Process proc: Process {
        // `wl-paste --list-types` is asked first because asking for a type the
        // clipboard does not carry writes wl-paste's own complaint into the
        // file. An empty clipboard, a wl-paste that is not installed and a
        // picture that arrives as nothing all print no path, which the reply
        // box reads as "no picture, paste it as text".
        command: ["sh", "-c", `
            set -eu
            dir="$1"
            mkdir -p "$dir"
            find "$dir" -maxdepth 1 -type f -mmin "+$2" -delete 2>/dev/null || true
            mime=$(wl-paste --list-types 2>/dev/null | grep -m1 '^image/' || true)
            [ -n "$mime" ] || exit 0
            ext=\${mime#image/}
            case "$ext" in
                jpeg) ext=jpg ;;
                *+xml) ext=\${ext%+xml} ;;
            esac
            out="$dir/paste-$(date +%Y%m%d-%H%M%S-%N).$ext"
            wl-paste --type "$mime" > "$out" 2>/dev/null || true
            if [ -s "$out" ]; then
                printf '%s\\n' "$out"
            else
                rm -f "$out"
            fi
        `, "clipboard-image", root.dir, String(root.keepMinutes)]

        stdout: StdioCollector {
            onStreamFinished: root.finish(text.trim())
        }

        stderr: SplitParser {
            onRead: line => console.warn("messages: reading the clipboard:", line)
        }
    }

    // Ask the clipboard for its picture. `onSaved` is called either way.
    //
    // A second ask while one is still running is answered with "" rather than
    // queued: both would be reading the same clipboard for the same box.
    function save(onSaved: var): void {
        if (proc.running) {
            onSaved("");
            return;
        }
        pending = onSaved;
        proc.running = true;
    }

    function finish(path: string): void {
        const onSaved = pending;
        pending = null;
        if (onSaved)
            onSaved(path);
    }
}
