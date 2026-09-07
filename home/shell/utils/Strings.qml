pragma Singleton

import Quickshell

Singleton {
    property var _regexCache: ({})

    // Chromium and its forks prefix every web notification's body with a link
    // to the origin, e.g. Google Messages sends
    // `<a href="https://messages.google.com/">messages.google.com</a>\n\nHi`.
    // Rendered as-is that markup is all a one-line preview has room for, so
    // drop it (and any inline image) the way omarchy's own notification plugin
    // does in /usr/share/omarchy/shell/plugins/notifications/NotificationLogic.js.
    function sanitiseNotifBody(body: string, appName: string, appIcon: string): string {
        const text = String(body || "").replace(/<img[^>]*>/gi, "");
        if (!isChromiumDerived(appName, appIcon))
            return text;
        return text.replace(/^\s*<a\b[^>]*>\s*(?:https?:\/\/|www\.)?(?:[a-z0-9-]+\.)+[a-z]{2,}(?::\d+)?(?:\/[^<\s]*)?\s*<\/a>\s*/i, "").replace(/^\s*(?:https?:\/\/|www\.)?(?:[a-z0-9-]+\.)+[a-z]{2,}(?::\d+)?(?:\/\S*)?\s+/i, "");
    }

    function isChromiumDerived(appName: string, appIcon: string): bool {
        const source = `${appName || ""}\n${appIcon || ""}`.toLowerCase();
        return ["chrom", "brave", "vivaldi", "microsoft-edge", "opera"].some(browser => source.includes(browser));
    }

    function testRegexList(filterList: list<string>, target: string): bool {
        const regexChecker = /^\^.*\$$/;
        for (const filter of filterList) {
            if (regexChecker.test(filter)) {
                let re = _regexCache[filter];
                if (!re) {
                    re = new RegExp(filter);
                    _regexCache[filter] = re;
                }
                if (re.test(target))
                    return true;
            } else {
                if (filter === target)
                    return true;
            }
        }
        return false;
    }
}
