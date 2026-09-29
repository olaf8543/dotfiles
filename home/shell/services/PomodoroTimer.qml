pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
import qs.utils

// The pomodoro timer: focus sessions broken up by short breaks, with a long
// break every few sessions.
//
// Ported from the pnkm0nk.omodoro omarchy plugin
// (~/.config/omarchy/plugins/pnkm0nk.omodoro), minus its task list and
// statistics; the tasks board on SUPER+R already owns tasks here. The bar
// entry and its popout are thin views over this singleton, so every monitor
// shows the same clock and a finished session raises one notification.
//
// The countdown is a deadline, not a tick counter. Remaining time is the
// deadline minus the shared clock in `Time`, so a suspend or a shell restart
// mid-session loses nothing: the clock catches up on wake and the session ends
// when it really ended.
Singleton {
    id: root

    // Durations and behaviour, as the user set them. They live in
    // ~/.config/caelestia beside shell.json, so they are tracked in dotfiles
    // and hand edits hot-reload; the popout writes the same file. A key of its
    // own in shell.json would mean a plugin rebuild (see barconfig.hpp).
    readonly property string settingsPath: `${Paths.config}/pomodoro.json`
    // Where the running session is kept, so a restart resumes it.
    readonly property string statePath: `${Paths.state}/pomodoro.json`

    // What a missing or unreadable settings file means, and what the
    // drawer's 0 key puts a setting back to.
    readonly property var defaults: ({
            workMinutes: 25,
            shortBreakMinutes: 5,
            longBreakMinutes: 15,
            longBreakEvery: 4,
            autoStartBreaks: true,
            autoStartWork: false,
            notify: true,
            sound: true
        })

    property int workMinutes: defaults.workMinutes
    property int shortBreakMinutes: defaults.shortBreakMinutes
    property int longBreakMinutes: defaults.longBreakMinutes
    // Focus sessions per cycle; the last one in a cycle earns the long break.
    property int longBreakEvery: defaults.longBreakEvery
    property bool autoStartBreaks: defaults.autoStartBreaks
    property bool autoStartWork: defaults.autoStartWork
    property bool notify: defaults.notify
    property bool sound: defaults.sound

    // "work" | "shortBreak" | "longBreak"
    property string mode: "work"
    property bool running: false
    // Epoch milliseconds the running session ends at. Meaningless when paused.
    property double deadline: 0
    // What was left when the session was paused, or the whole duration of a
    // session that has not started.
    property double pausedRemaining: 25 * 60000
    // Focus sessions finished in the current cycle, 0..longBreakEvery.
    property int cycleDone: 0
    // Focus sessions finished on `doneDate` ("yyyy-MM-dd").
    property int doneCount: 0
    property string doneDate: ""

    // Writing before the first read would persist the defaults above over
    // whatever the files actually hold.
    property bool settingsLoaded: false
    property bool stateLoaded: false

    readonly property double durationMs: minutesFor(mode) * 60000
    // Reads the clock only while running, so an idle timer re-evaluates
    // nothing once a second.
    readonly property double remainingMs: running ? Math.max(0, deadline - Time.date.getTime()) : pausedRemaining
    readonly property real progress: durationMs > 0 ? 1 - remainingMs / durationMs : 0
    // A session is underway once it has been started, paused or not.
    readonly property bool active: running || remainingMs < durationMs
    readonly property string modeLabel: labelFor(mode)
    readonly property string modeIcon: mode === "work" ? "timer" : mode === "shortBreak" ? "coffee" : "self_improvement"

    function minutesFor(which: string): int {
        if (which === "shortBreak")
            return shortBreakMinutes;
        if (which === "longBreak")
            return longBreakMinutes;
        return workMinutes;
    }

    function labelFor(which: string): string {
        if (which === "shortBreak")
            return qsTr("Short break");
        if (which === "longBreak")
            return qsTr("Long break");
        return qsTr("Focus");
    }

    // "mm:ss", rounded up, so a fresh session reads 25:00 and the last second
    // reads 00:01 rather than 00:00.
    function format(ms: double): string {
        const total = Math.ceil(ms / 1000);
        const minutes = Math.floor(total / 60);
        const seconds = total % 60;
        return `${String(minutes).padStart(2, "0")}:${String(seconds).padStart(2, "0")}`;
    }

    // Focus sessions finished on `day`, which the caller passes in so the
    // count rolls over at midnight without this singleton watching the clock.
    function doneOn(day: string): int {
        return day === doneDate ? doneCount : 0;
    }

    function start(): void {
        if (running)
            return;
        // Nothing left (minutes subtracted down to zero): the clock would
        // never tick remainingMs away from 0, so it would never finish.
        if (pausedRemaining <= 0) {
            finish();
            return;
        }
        deadline = Date.now() + pausedRemaining;
        running = true;
        persistState();
    }

    function pause(): void {
        if (!running)
            return;
        pausedRemaining = Math.max(0, deadline - Date.now());
        running = false;
        persistState();
    }

    function toggle(): void {
        if (running)
            pause();
        else
            start();
    }

    // Back to the start of the current session, stopped.
    function reset(): void {
        running = false;
        pausedRemaining = durationMs;
        persistState();
    }

    // Leave the current session without it counting. Skipping a long break
    // still closes the cycle, or the next focus session would earn another.
    function skip(): void {
        if (mode === "longBreak")
            cycleDone = 0;
        enter(mode === "work" ? "shortBreak" : "work", false);
    }

    function addMinutes(minutes: int): void {
        const delta = minutes * 60000;
        if (running)
            deadline = Math.max(Date.now(), deadline + delta);
        else
            pausedRemaining = Math.max(0, pausedRemaining + delta);
        persistState();
    }

    function setMinutes(which: string, minutes: int): void {
        const idle = !active && mode === which;
        if (which === "work")
            workMinutes = minutes;
        else if (which === "shortBreak")
            shortBreakMinutes = minutes;
        else
            longBreakMinutes = minutes;
        // A session that has not started yet takes the new length; one that
        // is underway keeps the time it was started with.
        if (idle)
            pausedRemaining = minutes * 60000;
        persistSettings();
        persistState();
    }

    function setOption(key: string, value: var): void {
        root[key] = value;
        persistSettings();
    }

    // Any key of `defaults`, for a caller that walks them as a list. The
    // three durations go through setMinutes so an unstarted session follows.
    function setSetting(key: string, value: var): void {
        if (key === "workMinutes")
            setMinutes("work", value);
        else if (key === "shortBreakMinutes")
            setMinutes("shortBreak", value);
        else if (key === "longBreakMinutes")
            setMinutes("longBreak", value);
        else
            setOption(key, value);
    }

    function enter(next: string, autoStart: bool): void {
        running = false;
        mode = next;
        pausedRemaining = minutesFor(next) * 60000;
        if (autoStart)
            start();
        else
            persistState();
    }

    function finish(): void {
        const ended = mode;
        let next = "work";

        if (ended === "work") {
            const today = Qt.formatDate(new Date(), "yyyy-MM-dd");
            doneCount = doneOn(today) + 1;
            doneDate = today;
            cycleDone = Math.min(longBreakEvery, cycleDone + 1);
            next = cycleDone >= longBreakEvery ? "longBreak" : "shortBreak";
        } else if (ended === "longBreak") {
            cycleDone = 0;
        }

        const autoStart = next === "work" ? autoStartWork : autoStartBreaks;
        enter(next, autoStart);
        announce(ended, next, autoStart);
    }

    // One notification and one chime per finished session. When the next
    // session waits for the user, the notification is critical so it stands
    // out, and clicking it starts that session.
    function announce(ended: string, next: string, autoStart: bool): void {
        if (sound)
            Quickshell.execDetached(["pw-play", "/usr/share/sounds/freedesktop/stereo/alarm-clock-elapsed.oga"]);
        if (!notify)
            return;

        // Summaries say "time" or "a break" on purpose: Icons.getNotifIcon
        // turns either into the schedule icon.
        const summary = ended === "work" ? qsTr("Time for a break") : qsTr("Time to focus");
        const length = qsTr("%1 min").arg(minutesFor(next));
        const body = autoStart ? qsTr("%1 started (%2)").arg(labelFor(next)).arg(length) : qsTr("%1 is ready (%2). Click to start.").arg(labelFor(next)).arg(length);

        const command = ["notify-send", "--app-name=Pomodoro", `--urgency=${autoStart ? "normal" : "critical"}`];
        if (!autoStart)
            command.push(`--hint=string:omarchy-exec-argv:${JSON.stringify(["qs", "-p", Quickshell.shellDir, "ipc", "call", "pomodoro", "start"])}`);
        command.push(summary, body);
        Quickshell.execDetached(command);
    }

    function persistSettings(): void {
        if (!settingsLoaded)
            return;
        settingsFile.setText(JSON.stringify({
            workMinutes,
            shortBreakMinutes,
            longBreakMinutes,
            longBreakEvery,
            autoStartBreaks,
            autoStartWork,
            notify,
            sound
        }, null, 2) + "\n");
    }

    // Written on every transition, never per tick.
    function persistState(): void {
        if (!stateLoaded)
            return;
        stateFile.setText(JSON.stringify({
            mode,
            running,
            deadline,
            pausedRemaining,
            cycleDone,
            doneCount,
            doneDate
        }) + "\n");
    }

    function loadSettings(raw: string): void {
        let data = {};
        try {
            data = raw ? JSON.parse(raw) : {};
        } catch (e) {
            console.warn("Pomodoro: ignoring unreadable", settingsPath);
        }

        // Decided before the durations move, or a longer duration would make
        // an untouched session look like one already underway.
        const wasIdle = !active;
        const minutes = (value, fallback) => Number.isInteger(value) && value > 0 ? value : fallback;
        const flag = (value, fallback) => typeof value === "boolean" ? value : fallback;
        workMinutes = minutes(data.workMinutes, defaults.workMinutes);
        shortBreakMinutes = minutes(data.shortBreakMinutes, defaults.shortBreakMinutes);
        longBreakMinutes = minutes(data.longBreakMinutes, defaults.longBreakMinutes);
        longBreakEvery = minutes(data.longBreakEvery, defaults.longBreakEvery);
        autoStartBreaks = flag(data.autoStartBreaks, defaults.autoStartBreaks);
        autoStartWork = flag(data.autoStartWork, defaults.autoStartWork);
        notify = flag(data.notify, defaults.notify);
        sound = flag(data.sound, defaults.sound);

        const firstLoad = !settingsLoaded;
        settingsLoaded = true;
        if (firstLoad && !raw)
            persistSettings();
        if (wasIdle)
            pausedRemaining = durationMs;
    }

    function loadState(raw: string): void {
        let data = {};
        try {
            data = raw ? JSON.parse(raw) : {};
        } catch (e) {
            console.warn("Pomodoro: ignoring unreadable", statePath);
        }

        if (["work", "shortBreak", "longBreak"].includes(data.mode))
            mode = data.mode;
        cycleDone = Number.isInteger(data.cycleDone) ? data.cycleDone : 0;
        doneCount = Number.isInteger(data.doneCount) ? data.doneCount : 0;
        doneDate = typeof data.doneDate === "string" ? data.doneDate : "";
        pausedRemaining = typeof data.pausedRemaining === "number" ? data.pausedRemaining : durationMs;
        deadline = typeof data.deadline === "number" ? data.deadline : 0;
        running = data.running === true && deadline > 0;
        stateLoaded = true;
    }

    // A deadline that passed while the shell was down, or while the machine
    // slept, ends the session on the next clock tick.
    onRemainingMsChanged: {
        if (running && remainingMs <= 0)
            finish();
    }

    FileView {
        id: settingsFile

        path: root.settingsPath
        watchChanges: true
        atomicWrites: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.loadSettings(text())
        // First run: the file does not exist yet. Without this the load never
        // completes and persistSettings() would refuse to create it.
        onLoadFailed: root.loadSettings("")
    }

    FileView {
        id: stateFile

        path: root.statePath
        atomicWrites: true
        printErrors: false
        onLoaded: root.loadState(text())
        onLoadFailed: root.loadState("")
    }

    IpcHandler {
        function toggle(): void {
            root.toggle();
        }

        function start(): void {
            root.start();
        }

        function pause(): void {
            root.pause();
        }

        function reset(): void {
            root.reset();
        }

        function skip(): void {
            root.skip();
        }

        function addMinutes(minutes: int): void {
            root.addMinutes(minutes);
        }

        // "<mode> <running|paused|idle> <mm:ss>", for scripts and status lines.
        function status(): string {
            return `${root.mode} ${root.running ? "running" : root.active ? "paused" : "idle"} ${root.format(root.remainingMs)}`;
        }

        target: "pomodoro"
    }
}
