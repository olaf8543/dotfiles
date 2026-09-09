pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import qs.services
import qs.utils

// Per-monitor mode, scale, position and orientation, behind the nexus Displays
// page.
//
// Omarchy already answers this question: `omarchy-hyprland-monitor-scaling`
// eval's an `hl.monitor` descriptor into the running compositor, then rewrites
// ~/.config/hypr/monitors.lua so the change outlives the session. This service
// does those same two steps for every field the page exposes.
//
// The saved rules live in one delimited block appended to that file. The rules
// a user wrote above it are never rewritten, and since Hyprland lets the last
// matching rule win, the block overrides them. Removing the block -- by hand or
// through forget() -- hands the layout back to the file's own rules.
//
// Position is the exception, because the arrangement canvas is a front end for
// rules the user already wrote: setPosition() edits the position field of the
// rule matching that monitor, in place and alone, and sends the compositor
// nothing. Hyprland notices the file and applies it.
Singleton {
    id: root

    // Live monitors. Each is a HyprlandMonitor whose `lastIpcObject` carries
    // the raw payload: width, height, refreshRate, x, y, scale, transform,
    // description, availableModes.
    readonly property var monitors: Hypr.monitors.values

    // The scales omarchy's own scaling command offers, in its order.
    readonly property list<real> scalePresets: [1, 1.25, 1.6, 2, 3, 4]

    // Delimiters of the block this service owns inside the monitors file, in
    // whichever of the two config languages that file is written in.
    readonly property string comment: Hypr.usingLua ? "--" : "#"
    readonly property string blockStart: `${root.comment} BEGIN caelestia displays (managed by the shell)`
    readonly property string blockEnd: `${root.comment} END caelestia displays`

    // The monitors file everything here is written to, and the same path as a
    // user would write it.
    readonly property string configPath: `${Quickshell.env("HOME")}/.config/hypr/monitors.${Hypr.usingLua ? "lua" : "conf"}`
    readonly property string shortConfigPath: Paths.shortenHome(root.configPath)

    // False when there is no monitors file to write to, in which case changes
    // apply live but do not survive a reboot.
    property bool persistable

    // What the managed block holds, keyed by the output it matches. Shape:
    // {"desc:Lenovo Group Limited 0x41B5": {mode, position, scale, transform}}
    property var saved: ({})

    function info(monitor: var): var {
        return monitor?.lastIpcObject ?? {};
    }

    function modeOf(monitor: var): string {
        const m = info(monitor);
        return `${m.width}x${m.height}@${m.refreshRate}`;
    }

    // Every mode the monitor reports, as "WxH@R". Hyprland hands them over with
    // a "Hz" suffix that a monitor rule does not want.
    function modesOf(monitor: var): list<string> {
        return (info(monitor).availableModes ?? []).map(mode => mode.replace("Hz", ""));
    }

    // The distinct "WxH" halves of those modes, largest first.
    function resolutionsOf(monitor: var): list<string> {
        const resolutions = modesOf(monitor).map(mode => mode.split("@")[0]);
        return [...new Set(resolutions)].sort((a, b) => pixelCount(b) - pixelCount(a));
    }

    // The refresh rates the monitor offers at one resolution, fastest first.
    function ratesOf(monitor: var, resolution: string): list<string> {
        const rates = modesOf(monitor).filter(mode => mode.startsWith(`${resolution}@`)).map(mode => mode.split("@")[1]);
        return [...new Set(rates)].sort((a, b) => Number(b) - Number(a));
    }

    function pixelCount(resolution: string): int {
        const [width, height] = resolution.split("x").map(Number);
        return width * height;
    }

    // Hyprland lays monitors out in logical pixels, so a neighbour's offset is
    // its pixel size over its scale, with the axes swapped when it sits a
    // quarter turn round.
    function logicalSize(monitor: var): var {
        const m = info(monitor);
        const width = Math.round(m.width / m.scale);
        const height = Math.round(m.height / m.scale);
        return m.transform % 2 === 1 ? {
            width: height,
            height: width
        } : {
            width,
            height
        };
    }

    function gcd(a: int, b: int): int {
        while (b) {
            const remainder = a % b;
            a = b;
            b = remainder;
        }
        return a;
    }

    // Hyprland only takes scales where the mode divides into whole logical
    // pixels, counted in 1/120ths, so a clean scale divides gcd(w, h) * 120.
    // Round a request up to the nearest one.
    //
    // Keep in sync with clean_scale in omarchy's
    // /usr/share/omarchy/bin/omarchy-hyprland-monitor-scaling.
    function cleanScale(scale: real, width: int, height: int): real {
        const limit = gcd(width * 120, height * 120);
        let steps = Math.min(Math.round(scale * 120), limit);
        while (limit % steps !== 0)
            steps++;
        return steps / 120;
    }

    // Apply `changes` -- any of mode, position, scale, transform -- to
    // `monitor`, live and then on disk. What it does not name keeps its value.
    function apply(monitor: var, changes: var): void {
        const m = info(monitor);
        const name = monitor?.name ?? "";

        // The name is interpolated into an expression the compositor evaluates,
        // so anything but a plain connector name is refused. Omarchy's scaling
        // command makes the same guard.
        if (!/^[A-Za-z0-9._-]+$/.test(name)) {
            console.warn(`Displays: refusing unsafe monitor name '${name}'`);
            return;
        }

        const mode = changes.mode ?? modeOf(monitor);
        const position = changes.position ?? `${m.x}x${m.y}`;
        const transform = changes.transform ?? m.transform;

        // A mode change resizes the pixel grid the scale has to divide into, so
        // clean against the mode being applied rather than the one on screen.
        const size = mode.match(/^(\d+)x(\d+)/);
        const scale = cleanScale(changes.scale ?? m.scale, size ? Number(size[1]) : m.width, size ? Number(size[2]) : m.height);

        // The Lua config evaluates a monitor descriptor; the conf config takes
        // the same fields as a keyword value, without the `monitor =` a file
        // would spell out.
        Hypr.extras.message(Hypr.usingLua ? `eval ${luaRule(name, mode, position, scale, transform)}` : `keyword monitor ${confValue(name, mode, position, scale, transform)}`);
        persist(monitor, {
            mode,
            position,
            scale,
            transform
        });
        settle.restart();
    }

    // Move a monitor by editing the config and nothing else. The rule the user
    // wrote keeps its shape -- only its position changes, so a `mode =
    // "preferred"` or a scale written as a variable survives -- and nothing is
    // sent to the running compositor: Hyprland rereads the file itself.
    function setPosition(monitor: var, position: string): void {
        if (!persistable)
            return;

        const text = config.text();
        const entries = parseBlock(text);
        const key = persistKey(monitor);
        let body = stripBlock(text);

        // Rules in the conf format are not rewritten in place; there, and where
        // the monitor has no rule of its own, the move goes in the block.
        const rule = Hypr.usingLua ? ruleFor(body, monitor) : null;
        if (rule)
            body = withPosition(body, rule, position);

        // A rule this page saved sits after the user's own and would win it, so
        // it has to agree about where the monitor is.
        if (entries[key])
            entries[key].position = position;
        else if (!rule)
            entries[key] = {
                mode: modeOf(monitor),
                position,
                scale: info(monitor).scale,
                transform: info(monitor).transform
            };

        config.setText(renderBlock(body, entries));
        root.saved = entries;
    }

    // Every hl.monitor rule the file actually applies, in file order. Shape:
    // [{output, position, start, end}], where start and end bracket the whole
    // `hl.monitor({ ... })` call. Commented-out examples are not rules.
    function monitorRules(text: string): list<var> {
        const rules = [];
        const call = "hl.monitor({";

        let at = text.indexOf(call);
        while (at >= 0) {
            const end = closingBrace(text, at + call.length - 1);
            const lineStart = text.lastIndexOf("\n", at) + 1;
            if (end > 0 && !text.slice(lineStart, at).includes("--")) {
                const body = text.slice(at, end + 1);
                rules.push({
                    output: (body.match(/output\s*=\s*"(.*?)"/) ?? [])[1] ?? "",
                    position: (body.match(/position\s*=\s*"(.*?)"/) ?? [])[1] ?? "",
                    start: at,
                    end: end + 1
                });
            }
            at = text.indexOf(call, end > 0 ? end : at + call.length);
        }
        return rules;
    }

    // Where the table opened at `from` closes, counting nested braces and
    // ignoring any inside a string.
    function closingBrace(text: string, from: int): int {
        let depth = 0;
        let quoted = false;

        for (let i = from; i < text.length; i++) {
            const char = text[i];
            if (quoted) {
                if (char === "\\")
                    i++;
                else if (char === '"')
                    quoted = false;
            } else if (char === '"')
                quoted = true;
            else if (char === "{")
                depth++;
            else if (char === "}" && --depth === 0)
                return i;
        }
        return -1;
    }

    // The rule Hyprland applies to this monitor: the last one naming it, by
    // connector or by a description it starts with. The catch-all (`output =
    // ""`) is not one of them -- it stands for every other monitor too, so
    // moving it would move them all.
    function ruleFor(text: string, monitor: var): var {
        const description = info(monitor).description ?? "";
        const matches = monitorRules(text).filter(rule => {
            if (!rule.output)
                return false;
            if (rule.output.startsWith("desc:"))
                return description.startsWith(rule.output.slice(5));
            return rule.output === monitor.name;
        });
        return matches[matches.length - 1] ?? null;
    }

    // The file with one rule's position set, and every other character of it
    // left alone. A rule with no position of its own gains one beside the
    // output it belongs to, laid out the way the rest of that rule is.
    function withPosition(text: string, rule: var, position: string): string {
        const body = text.slice(rule.start, rule.end);
        const field = /position\s*=\s*"(.*?)"/;
        const output = /output\s*=\s*"([^"]*)",?/;
        const indent = (body.match(/\n(\s*)output/) ?? [])[1];

        let written;
        if (field.test(body))
            written = body.replace(field, `position = "${position}"`);
        else if (indent)
            written = body.replace(output, `output = "$1",\n${indent}position = "${position}",`);
        else
            written = body.replace(output, `output = "$1", position = "${position}",`);

        return text.slice(0, rule.start) + written + text.slice(rule.end);
    }

    // Snap a dragged rectangle to its neighbours: each axis takes the nearest
    // edge within `threshold`, so a monitor lands flush against another and
    // lines up with it rather than a few pixels out.
    function snapPosition(rect: var, others: list<var>, threshold: real): var {
        const xs = [];
        const ys = [];

        for (const other of others) {
            // Flush against that neighbour, on either side of it.
            xs.push(other.x - rect.width, other.x + other.width);
            ys.push(other.y - rect.height, other.y + other.height);

            // Lined up with it: near edges, far edges, centres.
            xs.push(other.x, other.x + other.width - rect.width, other.x + (other.width - rect.width) / 2);
            ys.push(other.y, other.y + other.height - rect.height, other.y + (other.height - rect.height) / 2);
        }

        return {
            x: Math.round(nearest(rect.x, xs, threshold)),
            y: Math.round(nearest(rect.y, ys, threshold))
        };
    }

    function nearest(value: real, candidates: list<real>, threshold: real): real {
        let best = value;
        let distance = threshold;

        for (const candidate of candidates) {
            const gap = Math.abs(candidate - value);
            if (gap < distance) {
                distance = gap;
                best = candidate;
            }
        }
        return best;
    }

    function overlaps(rect: var, others: list<var>): bool {
        return others.some(other => rect.x < other.x + other.width && other.x < rect.x + rect.width && rect.y < other.y + other.height && other.y < rect.y + rect.height);
    }

    // Drop every saved rule and reload, handing the layout back to the rules
    // the user wrote themselves.
    function forget(): void {
        if (!persistable)
            return;

        config.setText(stripBlock(config.text()));
        root.saved = ({});
        Hypr.extras.message("reload");
        settle.restart();
    }

    // Match on the description where it is unique. Connector names are handed
    // out in plug order and change under the same monitor, which is why
    // omarchy's own monitors.lua matches on `desc:`.
    function persistKey(monitor: var): string {
        const description = info(monitor).description ?? "";
        if (!description || monitors.filter(m => info(m).description === description).length > 1)
            return monitor.name;
        return `desc:${description}`;
    }

    // Read the block back off disk rather than trusting `saved`: a write of our
    // own does not come back round as a file change, and a monitor that is
    // unplugged right now still has a rule in there worth keeping.
    function persist(monitor: var, entry: var): void {
        if (!persistable)
            return;

        const text = config.text();
        const entries = Object.assign({}, parseBlock(text));
        entries[persistKey(monitor)] = entry;
        config.setText(renderBlock(stripBlock(text), entries));
        root.saved = entries;
    }

    function luaRule(output: string, mode: string, position: string, scale: real, transform: int): string {
        return `hl.monitor({ output = "${output.replace(/[\\"]/g, "\\$&")}", mode = "${mode}", position = "${position}", scale = ${scale}, transform = ${transform} })`;
    }

    function confValue(output: string, mode: string, position: string, scale: real, transform: int): string {
        return `${output},${mode},${position},${scale},transform,${transform}`;
    }

    function confRule(output: string, mode: string, position: string, scale: real, transform: int): string {
        return `monitor = ${confValue(output, mode, position, scale, transform)}`;
    }

    function rule(output: string, entry: var): string {
        return Hypr.usingLua ? luaRule(output, entry.mode, entry.position, entry.scale, entry.transform) : confRule(output, entry.mode, entry.position, entry.scale, entry.transform);
    }

    function stripBlock(text: string): string {
        const start = text.indexOf(blockStart);
        if (start < 0)
            return text;

        const end = text.indexOf(blockEnd, start);
        const rest = end < 0 ? "" : text.slice(end + blockEnd.length);
        return `${text.slice(0, start).replace(/\s*$/, "")}\n${rest.replace(/^\s*/, "")}`;
    }

    function renderBlock(text: string, entries: var): string {
        const lines = Object.keys(entries).map(output => rule(output, entries[output]));
        const body = text.replace(/\s*$/, "");
        if (lines.length === 0)
            return `${body}\n`;
        return `${body}\n\n${blockStart}\n${lines.join("\n")}\n${blockEnd}\n`;
    }

    function parseBlock(text: string): var {
        const entries = {};
        const start = text.indexOf(blockStart);
        if (start < 0)
            return entries;

        const end = text.indexOf(blockEnd, start);
        const body = text.slice(start + blockStart.length, end < 0 ? text.length : end);
        const pattern = Hypr.usingLua ? /output = "(.*?)", mode = "(.*?)", position = "(.*?)", scale = ([\d.]+), transform = (\d+)/g : /^monitor = (.*?),(.*?),(.*?),([\d.]+),transform,(\d+)$/gm;

        let match = pattern.exec(body);
        while (match !== null) {
            entries[match[1]] = {
                mode: match[2],
                position: match[3],
                scale: Number(match[4]),
                transform: Number(match[5])
            };
            match = pattern.exec(body);
        }
        return entries;
    }

    // Hyprland announces a monitor coming and going, but not a mode, scale or
    // transform it was told to change, so ask again once it has settled.
    Timer {
        id: settle

        interval: 500
        onTriggered: Hyprland.refreshMonitors()
    }

    FileView {
        id: config

        path: root.configPath
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            root.persistable = true;
            root.saved = root.parseBlock(text());
        }
        onLoadFailed: {
            root.persistable = false;
            root.saved = ({});
        }
    }
}
