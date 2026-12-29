.pragma library

const widgetPopoutLoaders = {
    "launcherButton": ["appDrawerLoader"],
    "clock": ["dankDashPopoutLoader"],
    "music": ["dankDashPopoutLoader"],
    "weather": ["dankDashPopoutLoader"],
    "clipboard": ["clipboardHistoryPopoutLoader"],
    "sysmon": ["processListPopoutLoader", "networkSpeedPopoutLoader"],
    "notificationButton": ["notificationCenterLoader", "durationPopoutLoader"],
    "battery": ["batteryPopoutLoader"],
    "layout": ["layoutPopoutLoader"],
    "vpn": ["vpnPopoutLoader"],
    "controlCenterButton": ["controlCenterLoader"],
    "idleInhibitor": ["durationPopoutLoader"],
    "input_method_name": ["inputMethodPopoutLoader"],
    "colorPicker": ["colorPickerPopoutLoader"],
    "systemUpdate": ["systemUpdateLoader"],
    "powerMenuButton": ["powerMenuPopoutLoader"]
};

function collect(barConfigs, dockConfigs) {
    const result = [];
    const seen = {};

    function add(raw) {
        if (!raw)
            return;
        const id = typeof raw === "string" ? raw : (raw.widgetId ?? raw.id);
        if (!id || (typeof raw === "object" && raw.enabled === false))
            return;
        const loaders = widgetPopoutLoaders[id] ?? widgetPopoutLoaders[id.split(":")[0]];
        if (!loaders)
            return;
        for (const name of loaders) {
            if (seen[name])
                continue;
            seen[name] = true;
            result.push(name);
        }
    }

    for (const bar of barConfigs ?? []) {
        if (!bar || bar.enabled === false)
            continue;
        for (const section of ["leftWidgets", "centerWidgets", "rightWidgets"]) {
            for (const entry of bar[section] ?? [])
                add(entry);
        }
    }
    for (const dock of dockConfigs ?? []) {
        if (!dock || dock.enabled === false)
            continue;
        for (const entry of dock.widgets ?? [])
            add(entry);
    }
    return result;
}

function includesDash(barConfigs, dockConfigs) {
    return collect(barConfigs, dockConfigs).includes("dankDashPopoutLoader");
}
