import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.Services
import qs.services

Scope {
    Component.onCompleted: {
        // Force certain singletons to load on shell init instead of lazily

        IdleInhibitor;
        GameMode;
        Notifs;
        Players;
        Brightness;
        // A session restored from disk must end, and notify, on time even
        // with the bar entry turned off.
        PomodoroTimer;
        Weather.reload();

        if (GlobalConfig.utilities.vpn.enabled)
            VPN;

        // The dashboard's resource readers each take one reading now and
        // stop again. The first reading is the dear one: it lists the disks
        // and builds their menus, about 40ms, which would otherwise hold up
        // the first frame of the dashboard's first open.
        for (const service of [Cpu, Memory, Storage, Gpu])
            warmUp.service = service;
        warmUp.service = null;
    }

    ServiceRef {
        id: warmUp
    }
}
