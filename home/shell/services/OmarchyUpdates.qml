pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config

// Whether omarchy and the system have updates waiting, behind the nexus
// Updates page.
//
// Omarchy answers both halves of that question itself:
// `omarchy-update-available` reports on omarchy (exit 0 with a line per thing
// that moved, exit 1 when there is nothing), and `checkupdates` lists the
// packages pacman would upgrade. The update itself runs in omarchy's own
// floating terminal, because it asks for sudo and prints as it goes.
//
// Nothing here polls on a short interval: `checkupdates` syncs a database over
// the network, so it runs when the page asks and on the interval the user set.
Singleton {
    id: root

    // A check this recent is good enough; walking back into the page must not
    // sync the package database again.
    readonly property int minRefreshInterval: 60000

    // What `omarchy-update-available` said, a line per thing that moved, e.g.
    // "omarchy 3.1.0-1 -> 3.2.0-1".
    property list<string> notes: []

    // What pacman would upgrade. Shape: [{name, from, to}].
    property list<var> packages: []

    readonly property bool available: root.notes.length > 0 || root.packages.length > 0

    readonly property bool checking: omarchyProc.running || packagesProc.running

    // Epoch milliseconds of the last completed check, and 0 for never.
    property double lastCheck: 0

    // When pacman last ran a full system upgrade, as its log records it, or
    // null when the log says nothing.
    property var lastUpgrade: null

    function check(force: bool): void {
        if (root.checking)
            return;
        if (!force && root.lastCheck && Date.now() - root.lastCheck < root.minRefreshInterval)
            return;

        omarchyProc.running = true;
        packagesProc.running = true;
        upgradeProc.running = true;
    }

    // The update prints as it goes and asks for sudo, so it belongs in a
    // terminal. This is the same command omarchy's own update widget runs.
    function update(): void {
        Quickshell.execDetached(["omarchy-launch-floating-terminal-with-presentation", "omarchy-update"]);
    }

    Process {
        id: omarchyProc

        command: ["omarchy-update-available"]
        stdout: StdioCollector {
            onStreamFinished: root.notes = text.trim().split("\n").filter(line => line)
        }
        onExited: exitCode => {
            // Exit 1 is "up to date", and its one line of prose is not a note.
            if (exitCode !== 0)
                root.notes = [];
            root.lastCheck = Date.now();
        }
    }

    Process {
        id: packagesProc

        command: ["checkupdates"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.packages = text.trim().split("\n").filter(line => line).map(line => {
                    const [name, from, , to] = line.split(/\s+/);
                    return {
                        name,
                        from,
                        to
                    };
                });
            }
        }
        onExited: exitCode => {
            // 2 is checkupdates' own "no updates"; anything else failed and
            // must not read as an empty upgrade list.
            if (exitCode === 2)
                root.packages = [];
        }
    }

    Process {
        id: upgradeProc

        command: ["sh", "-c", "grep 'starting full system upgrade' /var/log/pacman.log | tail -1"]
        stdout: StdioCollector {
            onStreamFinished: {
                const stamp = text.match(/\[([^\]]+)\]/);
                root.lastUpgrade = stamp ? new Date(stamp[1]) : null;
            }
        }
    }

    Timer {
        interval: GlobalConfig.omarchy.updates.checkInterval
        running: GlobalConfig.omarchy.updates.autoCheck
        repeat: true
        triggeredOnStart: true
        onTriggered: root.check(true)
    }
}
