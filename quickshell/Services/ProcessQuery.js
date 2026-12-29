.pragma library

function params(query) {
    const q = query ?? {};
    const out = {
        "sort": q.sort ?? "cpu",
        "ascending": !!q.sortAscending,
        "search": q.search ?? "",
        "filters": q.filters ?? [],
        "online": !!q.online,
        "user": q.user ?? "",
        "group": q.group !== false,
        "offset": q.offset ?? 0,
        "limit": q.limit ?? 0,
        "queryToken": q.queryToken ?? 0
    };
    const apps = q.windowApps;
    if (apps && Object.keys(apps).length > 0)
        out.windowApps = apps;
    return out;
}

function row(raw, gpuMonitored) {
    const src = raw ?? {};
    const proc = {
        "pid": src.pid || 0,
        "ppid": src.ppid || 0,
        "cpu": src.cpu || 0,
        "memoryPercent": src.memoryPercent ?? src.pssPercent ?? 0,
        "memoryKB": src.memoryKB ?? src.pssKB ?? 0,
        "rssKB": src.rssKB ?? null,
        "command": src.command || "",
        "fullCommand": src.fullCommand || "",
        "executablePath": src.executablePath || "",
        "username": src.username || "",
        "childCount": src.childCount || 0,
        "pticks": src.pticks || 0,
        "status": src.status || "",
        "threads": src.threads ?? null,
        "nice": src.nice ?? null,
        "startTime": src.startTime ?? null,
        "gpu": gpuMonitored ? (src.gpu ?? null) : null,
        "gpuVideo": gpuMonitored ? (src.gpuVideo ?? null) : null,
        "vramKB": gpuMonitored ? (src.vramKB ?? null) : null,
        "gpuGttKB": gpuMonitored ? (src.gpuGttKB ?? null) : null,
        "gpuUnmonitored": gpuMonitored ? (src.gpuUnmonitored ?? false) : true,
        "diskRead": src.diskRead ?? null,
        "diskWrite": src.diskWrite ?? null,
        "connections": src.connections ?? null,
        "localConnections": src.localConnections ?? null,
        "remotes": src.remotes ?? [],
        "netRx": src.netRx ?? null,
        "netTx": src.netTx ?? null,
        "netPartial": src.netPartial ?? false,
        "netAbsent": src.netAbsent ?? "",
        "appName": src.appName || "",
        "appId": src.appId || "",
        "key": src.key ?? String(src.pid || 0),
        "memberOf": src.memberOf,
        "children": []
    };
    const command = proc.command;
    proc.displayName = command && command.length > 15 ? command.substring(0, 15) + "..." : command;
    proc.children = (src.children ?? []).map(child => row(child, gpuMonitored));
    return proc;
}

function rows(rawRows, gpuMonitored) {
    return (rawRows ?? []).map(raw => row(raw, gpuMonitored));
}
