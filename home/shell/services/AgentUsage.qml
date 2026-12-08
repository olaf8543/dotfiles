pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Caelestia.Config

// AI agent subscription usage, as collected by Omarchy.
//
// Each provider is one JSON file (`<usageDir>/<id>.json`) written atomically by
// `omarchy-agent-usage-update`. Records are watched and held for the shell's
// lifetime, so the dashboard's Agents tab paints from memory instead of waiting
// on a collector run every time the drawer opens.
Singleton {
    id: root

    // A refresh this recent is good enough; opening the dashboard repeatedly
    // must not spawn a collector each time.
    readonly property int minRefreshInterval: GlobalConfig.omarchy.agents.refreshInterval

    readonly property string usageDir: `${Quickshell.env("XDG_STATE_HOME") || `${Quickshell.env("HOME")}/.local/state`}/omarchy/agents/usage`

    // Provider ids (usage file basenames), sorted, e.g. ["claude", "codex"].
    property list<string> agentIds: []

    // id -> parsed usage record. Reassigned wholesale so bindings re-evaluate.
    property var records: ({})
    // id -> the file text records[id] was parsed from.
    readonly property var rawRecords: ({})

    // Records worth showing, in id order. Record shape (Omarchy usage JSON):
    // {id, name, ready, tierLabel, usageStatusText, authHelpText,
    //  limits: [{title|label, percent, resetsAt}], balance: {remaining, funded,
    //  currency, estimated}, recentDays: [{date, messageCount}],
    //  modelUsage: {model: {inputTokens, outputTokens, cacheReadInputTokens,
    //  cacheCreationInputTokens}}, todayPrompts, todaySessions,
    //  todayTotalTokens, totalPrompts, totalSessions, activeDays}.
    readonly property var providers: agentIds.map(id => records[id]).filter(r => r && isConfigured(r))

    property double lastRefresh: 0

    // A provider the user never set up reports `ready: false` and has no
    // history; it is noise on the dashboard until credentials exist.
    function isConfigured(record: var): bool {
        const hasHistory = (record.activeDays ?? 0) > 0 || (record.totalPrompts ?? 0) > 0;
        return record.ready !== false || hasHistory;
    }

    // kind: "limits" probes only the limit windows (cheap, they go stale
    // fastest); anything else re-derives the transcript stats too.
    function refresh(kind: string): void {
        if (updateProc.running || Date.now() - lastRefresh < minRefreshInterval)
            return;

        lastRefresh = Date.now();
        const command = ["omarchy-agent-usage-update"];
        if (kind === "limits")
            command.push("--limits-only");
        updateProc.command = command;
        updateProc.running = true;
    }

    function storeRecord(id: string, json: string): void {
        // The limits probe rewrites every file whether or not anything in
        // it moved, and a new record rebinds every Agents tab.
        if (rawRecords[id] === json)
            return;
        rawRecords[id] = json;
        try {
            const merged = Object.assign({}, records);
            merged[id] = JSON.parse(json);
            records = merged;
        } catch (e) {
            console.warn(lc, `Agent usage record ${id} is not valid JSON: ${e}`);
        }
    }

    function providerIcon(id: string): string {
        const icons = {
            claude: "neurology",
            codex: "terminal",
            fireworks: "local_fire_department"
        };
        return icons[id] ?? "smart_toy";
    }

    // A limit's display name. Codex names its rolling window "5h window" where
    // Claude Code names the same idea "Session (5-hour)"; one card must not
    // spell one concept two ways.
    function limitLabel(limit: var): string {
        const raw = limit?.title ?? limit?.label ?? "";
        const hourWindow = /^(\d+)h window$/i.exec(raw);
        if (hourWindow)
            return qsTr("Session (%1-hour)").arg(hourWindow[1]);
        return raw;
    }

    // The rolling session window out of a record's limits, e.g. Claude Code's
    // "Session (5-hour)". Providers that meter no session window return null.
    function sessionLimit(record: var): var {
        const limits = record?.limits ?? [];
        return limits.find(limit => /session|hour/i.test(root.limitLabel(limit))) ?? null;
    }

    // Plan name, or the failure that replaces it.
    function providerMeta(record: var): string {
        if (!record)
            return "";
        if (record.usageStatusText)
            return record.usageStatusText;
        const tier = record.tierLabel ?? "";
        if (tier)
            return tier.charAt(0).toUpperCase() + tier.slice(1);
        return qsTr("Subscription");
    }

    function formatTokenCount(count: real): string {
        if (count >= 1e9)
            return `${(count / 1e9).toFixed(1)}B`;
        if (count >= 1e6)
            return `${(count / 1e6).toFixed(1)}M`;
        if (count >= 1e3)
            return `${(count / 1e3).toFixed(1)}K`;
        return String(Math.round(count));
    }

    // "claude-opus-5" -> "Opus 5", "gpt-5.5" -> "GPT 5.5",
    // "claude-haiku-4-5-20251001" -> "Haiku 4.5".
    function friendlyModelName(model: string): string {
        const parts = model.split("-");
        if (parts[0] === "claude")
            parts.shift();
        const isDateStamp = /^\d{8}$/.test(parts[parts.length - 1] ?? "");
        if (isDateStamp)
            parts.pop();

        const words = [];
        for (const part of parts) {
            const joinsPreviousVersion = /^\d+$/.test(part) && words.length && /^[\d.]+$/.test(words[words.length - 1]);
            if (joinsPreviousVersion)
                words[words.length - 1] += `.${part}`;
            else
                words.push(part);
        }

        const capitalise = word => {
            if (word === "gpt")
                return "GPT";
            if (word === "deepseek")
                return "DeepSeek";
            return /^\d/.test(word) ? word : word.charAt(0).toUpperCase() + word.slice(1);
        };
        return words.map(capitalise).join(" ") || qsTr("Unknown");
    }

    // Unknown currency codes become a "CODE " prefix; missing means USD.
    function currencyPrefix(currency: string): string {
        const symbols = {
            USD: "$",
            EUR: "€",
            GBP: "£"
        };
        const code = (currency || "USD").toUpperCase();
        return symbols[code] ?? `${code} `;
    }

    // Callers re-evaluate this on their own tick; it reads the wall clock.
    function formatResetsIn(resetsAt: string): string {
        const msLeft = new Date(resetsAt).getTime() - Date.now();
        if (isNaN(msLeft))
            return "";
        if (msLeft <= 0)
            return qsTr("Resets soon");
        const minutes = Math.ceil(msLeft / 60000);
        if (minutes < 60)
            return qsTr("Resets in %1m").arg(minutes);
        return qsTr("Resets in %1h %2m").arg(Math.floor(minutes / 60)).arg(minutes % 60);
    }

    // date: "2026-09-03" -> "Today" or a weekday abbreviation.
    function dayLabel(date: string): string {
        const day = new Date(`${date}T00:00:00`);
        const today = new Date();
        if (day.toDateString() === today.toDateString())
            return qsTr("Today");
        return day.toLocaleDateString(Qt.locale(), "ddd");
    }

    function totalModelTokens(stats: var): real {
        return (stats.inputTokens ?? 0) + (stats.outputTokens ?? 0) + (stats.cacheReadInputTokens ?? 0) + (stats.cacheCreationInputTokens ?? 0);
    }

    // Heaviest models first: [{name: "Opus 5", tokens: 1.3e9}, ...].
    function modelsByTokens(record: var): var {
        const usage = record?.modelUsage ?? {};
        return Object.entries(usage).map(([model, stats]) => ({
                    name: friendlyModelName(model),
                    tokens: totalModelTokens(stats)
                })).sort((a, b) => b.tokens - a.tokens);
    }

    Process {
        id: discoverProc

        running: true
        command: ["find", root.usageDir, "-maxdepth", "1", "-name", "*.json", "-printf", "%f\n"]

        stdout: StdioCollector {
            onStreamFinished: root.agentIds = text.trim().split("\n").filter(name => name.endsWith(".json")).map(name => name.slice(0, -".json".length)).sort()
        }
    }

    Process {
        id: updateProc

        // A collector may create a provider file that did not exist before.
        onExited: discoverProc.running = true
    }

    Timer {
        interval: 900000
        running: true
        repeat: true
        onTriggered: root.refresh("normal")
    }

    Variants {
        model: root.agentIds

        FileView {
            required property string modelData

            path: `${root.usageDir}/${modelData}.json`
            watchChanges: true
            onFileChanged: reload()
            onLoaded: root.storeRecord(modelData, text())
        }
    }

    LoggingCategory {
        id: lc

        name: "caelestia.qml.services.agentusage"
        defaultLogLevel: LoggingCategory.Info
    }
}
