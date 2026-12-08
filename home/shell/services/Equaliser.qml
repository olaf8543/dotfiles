pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Live view of the EasyEffects output equaliser. EasyEffects owns the audio
// graph; this service is only the pipe. It talks to the line-oriented socket
// server EasyEffects listens on at $XDG_RUNTIME_DIR/EasyEffectsServer, and
// every value below is whatever that server last reported.
//
// The socket only answers when asked, so an edit made in the EasyEffects
// window itself is not pushed here. Anything holding a Ref polls for it
// instead, and nothing polls while nothing is looking.
//
// Keep in sync with the tone-3band preset in
// ~/.local/share/easyeffects/output/tone-3band.json. The band indices below
// are that preset's bands, and the labels name what those bands do: a low
// shelf, a wide bell, and a high shelf.
Singleton {
    id: root

    // The three tone controls, low frequency first. `band` indexes the bands
    // of the equaliser plugin; `label` and `freq` name the band for a surface
    // that wants to spell it out, which the OSD deliberately does not.
    // [{label, band, freq}]
    readonly property list<var> bands: [
        {
            label: qsTr("Bass"),
            band: 0,
            freq: "120 Hz"
        },
        {
            label: qsTr("Mid"),
            band: 1,
            freq: "900 Hz"
        },
        {
            label: qsTr("Treble"),
            band: 2,
            freq: "4 kHz"
        }
    ]

    // Gain limits for the sliders. The plugin itself accepts -36 to 36 dB, but
    // a tone control that reaches that far is a way to wreck a mix by
    // accident, not a feature.
    readonly property real minGain: -20
    readonly property real maxGain: 20
    readonly property real nudgeStep: 0.5

    // Set by a Ref for as long as something is showing these values.
    property int refCount

    // The live connection, or null before the first attempt. Replaced whole on
    // every retry; see reconnect().
    property Socket socket
    readonly property bool available: socket?.connected ?? false
    property bool bypassed
    property list<real> gains: [0, 0, 0]

    // Reply tokens for the gets currently in flight, oldest first. The server
    // answers a get_property with the bare value and no echo of the request,
    // so the order we asked in is the only thing that says which answer is
    // which.
    property list<string> pending: []

    // When we last wrote a value, as epoch milliseconds. A poll that lands
    // between our write and EasyEffects applying it reads back the old gain
    // and would snap a slider out from under the user's own drag, so polling
    // stands down for a moment after every write.
    property real lastWrite

    function formatGain(gain: real): string {
        return `${gain > 0 ? "+" : ""}${gain.toFixed(1)} dB`;
    }

    function positionOf(gain: real): real {
        return (gain - minGain) / (maxGain - minGain);
    }

    function gainAt(position: real): real {
        return minGain + position * (maxGain - minGain);
    }

    function setGain(band: int, gain: real): void {
        const clamped = Math.max(minGain, Math.min(maxGain, gain));
        const next = [...gains];
        next[band] = clamped;
        gains = next;
        write(`set_property:output:equalizer:0:left:band${band}Gain:${clamped}`);
    }

    function nudge(band: int, delta: real): void {
        setGain(band, gains[band] + delta);
    }

    function setBypassed(bypass: bool): void {
        bypassed = bypass;
        write(`set_property:output:equalizer:0:bypass:${bypass}`);
    }

    function zeroOut(): void {
        for (const b of bands)
            setGain(b.band, 0);
    }

    // Whether every band already sits at unity, so a surface can tell the user
    // that zeroing out would do nothing.
    function isFlat(): bool {
        return gains.every(g => Math.abs(g) < 0.05);
    }

    function refresh(): void {
        pending = [];
        ask("bypass", "bypass");
        for (const b of bands)
            ask(`gain${b.band}`, `left:band${b.band}Gain`);
    }

    function ask(token: string, property: string): void {
        if (!available)
            return;
        pending = [...pending, token];
        send(`get_property:output:equalizer:0:${property}`);
    }

    // Sends a value and abandons every get still in flight. A get issued
    // before the write can be answered after it, and applying that answer
    // would put the old value back on top of the one we just set.
    function write(msg: string): void {
        pending = [];
        lastWrite = Date.now();
        send(msg);
    }

    function send(msg: string): void {
        if (!available)
            return;
        socket.write(`${msg}\n`);
        socket.flush();
    }

    // Throws the old socket away and dials again with a new one. Quickshell's
    // Socket cannot do a second attempt itself: one that failed to connect
    // keeps its dead QLocalSocket, and setting `connected` again is a no-op
    // from then on. A shell that starts before EasyEffects would otherwise
    // never reach it.
    function reconnect(): void {
        const old = socket;
        socket = socketFactory.createObject(root);
        old?.destroy();
    }

    function handleReply(line: string): void {
        const token = pending[0];
        pending = pending.slice(1);
        if (!token)
            return;

        if (token === "bypass") {
            bypassed = line.trim() === "true";
            return;
        }

        // Any other token is a band gain, named for the band it belongs to.
        const band = parseInt(token.slice("gain".length));
        const gain = parseFloat(line);
        if (isNaN(band) || isNaN(gain))
            return;

        const next = [...gains];
        next[band] = gain;
        gains = next;
    }

    // A surface that just opened should not sit on stale values while it waits
    // for the next poll.
    // Nor should it sit dead for a retry interval when EasyEffects came up
    // since the last attempt.
    onRefCountChanged: {
        if (refCount <= 0)
            return;
        if (available)
            refresh();
        else
            reconnect();
    }

    Component.onCompleted: reconnect()

    Component {
        id: socketFactory

        Socket {
            path: `${Quickshell.env("XDG_RUNTIME_DIR")}/EasyEffectsServer`
            connected: true

            onConnectedChanged: {
                if (connected)
                    root.refresh();
                else
                    root.pending = [];
            }

            parser: SplitParser {
                onRead: data => root.handleReply(data)
            }
        }
    }

    // EasyEffects removes its socket when it exits and creates a new one when
    // it starts, so a dead connection has to be retried rather than waited on.
    Timer {
        running: root.refCount > 0 && !root.available
        interval: 5000
        repeat: true
        onTriggered: root.reconnect()
    }

    // Picks up edits made in the EasyEffects window itself, which the socket
    // never announces.
    Timer {
        running: root.refCount > 0 && root.available
        interval: 2000
        repeat: true
        onTriggered: {
            if (Date.now() - root.lastWrite > 750)
                root.refresh();
        }
    }
}
