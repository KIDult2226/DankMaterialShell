.pragma library

// Launch card matching. niri reports the predicted tile before the first
// buffer (WindowPending) and the mapped window afterwards. The app_id those
// carry is the client's, which wrapper scripts and flatpaks spell differently
// from the desktop file, and an unrelated new toplevel must never claim the
// card.

// A launch hint is temporary. niri deletes it when a toplevel claims it, so
// after a successful launch nothing is left; a launch that never maps must not
// keep its origin around for a later window of the same app. The bound stays
// inside the drawer/hint regression budget of 12 s.
const HINT_LIFETIME_MS = 10000;

function trackLaunchHint(entries, hint, now) {
    if (!hint?.file)
        return entries;
    return entries.concat([{
        "file": String(hint.file),
        "expires": now + HINT_LIFETIME_MS
    }]);
}

function expiredLaunchHints(entries, now) {
    const expired = [];
    const keep = [];
    for (const entry of entries || []) {
        if (entry.expires <= now)
            expired.push(entry);
        else
            keep.push(entry);
    }
    return {
        "expired": expired,
        "keep": keep
    };
}

// What a launch card's hint owes once the card goes away. The file is always
// ours to drop, by unlinking it: a read-then-write leaves a window in which
// niri takes the hint, and the write would bring it back with an origin this
// click no longer owns. The window id and the late map cover the two ways the
// compositor may have consumed it first.
function launchCardEnd(card) {
    const windowId = card?.windowId;
    const hasWindow = typeof windowId === "number" && windowId >= 0;
    return {
        "file": String(card?.hintFile ?? ""),
        "windowId": hasWindow ? windowId : -1,
        "lateMap": !hasWindow && !!card?.appId
    };
}

// Where a launch starts decides who animates it. A dock icon (or its popout)
// stays on screen, so niri morphs the real window out of the icon; only an
// origin inside a surface that disappears with the launch (the launcher
// drawer) needs the shell card and the compositor hold that go with it.
function resolveLaunchOrigin(request) {
    const now = Number(request?.now);
    if (!Number.isFinite(now))
        return null;
    const requestedAt = Number(request?.requestedAt ?? 0);
    const requested = requestedAt > 0 && now - requestedAt < 1000;
    const cursorFresh = now - Number(request?.cursorUpdatedAt ?? 0) <= 2000;
    if (!requested && !cursorFresh)
        return null;
    const x = requested ? request?.requestedX : request?.cursorX;
    const y = requested ? request?.requestedY : request?.cursorY;
    if (!Number.isFinite(x) || !Number.isFinite(y) || (x === 0 && y === 0))
        return null;
    const size = requested ? Number(request?.requestedIconSize) : 0;
    return {
        "x": x,
        "y": y,
        "iconSize": Number.isFinite(size) && size > 0 ? size : 48,
        "requested": requested,
        "allowCard": requested && request?.fromShellPopup === true
    };
}

function normalizeAppId(id) {
    return String(id ?? "").trim().toLowerCase().replace(/\.desktop$/, "");
}

function segmentAt(text, index, length) {
    const before = index === 0 ? "" : text[index - 1];
    const after = index + length >= text.length ? "" : text[index + length];
    return (before === "" || !/[a-z0-9]/.test(before))
        && (after === "" || !/[a-z0-9]/.test(after));
}

function containsSegment(haystack, needle) {
    let from = 0;
    while (from <= haystack.length - needle.length) {
        const index = haystack.indexOf(needle, from);
        if (index < 0)
            return false;
        if (segmentAt(haystack, index, needle.length))
            return true;
        from = index + 1;
    }
    return false;
}

function appIdMatches(candidate, wanted) {
    const c = normalizeAppId(candidate);
    const w = normalizeAppId(wanted);
    if (!c || !w)
        return false;
    if (c === w)
        return true;
    // Reverse-DNS app ids prefix the desktop file name ("org.gnome.Nautilus"
    // for "nautilus"). niri's hint matcher also allows either side to contain
    // the other, so keep that but only on a separator: "vscode" must not let
    // "code" claim it.
    if (c.startsWith(w + ".") || w.startsWith(c + "."))
        return true;
    return containsSegment(c, w) || containsSegment(w, c);
}

function matchesAliases(appId, appIdWanted, aliases) {
    if (!normalizeAppId(appId))
        return false;
    if (appIdMatches(appId, appIdWanted))
        return true;
    for (const alias of aliases || []) {
        if (appIdMatches(appId, alias))
            return true;
    }
    return false;
}

function addAlias(aliases, value) {
    const text = String(value ?? "").trim();
    if (!text)
        return;
    const normalized = normalizeAppId(text);
    if (!normalized)
        return;
    for (const alias of aliases) {
        if (normalizeAppId(alias) === normalized)
            return;
    }
    aliases.push(text);
}

// Every spelling niri's launch hint and our window match may see.
function launchAliases(desktopEntry) {
    const aliases = [];
    if (!desktopEntry)
        return aliases;
    const command = desktopEntry.command || [];
    const cmd0 = command.length > 0 ? String(command[0] || "") : "";
    addAlias(aliases, desktopEntry.id);
    addAlias(aliases, String(desktopEntry.id || "").replace(/\.desktop$/, ""));
    addAlias(aliases, desktopEntry.startupWMClass);
    addAlias(aliases, cmd0 ? cmd0.split("/").pop() : "");
    addAlias(aliases, cmd0);
    addAlias(aliases, desktopEntry.exec);
    addAlias(aliases, desktopEntry.execString);
    for (const arg of command) {
        const text = String(arg || "");
        if (text.indexOf("/") > 0)
            addAlias(aliases, text.split("/").pop());
    }
    return aliases;
}

// The compositor may consume a launch hint up to 30 s after a card goes away.
// Keep one record per launch, including two quick launches of the same app.
function takeLateMap(launches, appId, now) {
    while (launches.length && launches[0].expires < now)
        launches.shift();
    const index = launches.findIndex(item => matchesAliases(appId, item.id, item.aliases));
    if (index < 0)
        return false;
    launches.splice(index, 1);
    return true;
}

function findNewLaunchWindow(windows, baseline, appId, aliases) {
    const seen = baseline || [];
    let unknownAppId = null;
    for (const window of windows || []) {
        if (seen.indexOf(window.id) >= 0)
            continue;
        if (matchesAliases(window.app_id, appId, aliases))
            return window;
        // niri only lets a window without an app id consume the newest launch
        // hint; an unrelated new toplevel must not do that here either.
        if (!unknownAppId && !normalizeAppId(window.app_id))
            unknownAppId = window;
    }
    return unknownAppId;
}

// A single-instance app answers a launch by raising a window it already had;
// niri then reports no new toplevel. Only the focused window qualifies: it is
// the one the raise brought forward and it is on the visible workspace.
function findExistingLaunchWindow(windows, appId, aliases) {
    for (const window of windows || []) {
        if (window.is_focused && matchesAliases(window.app_id, appId, aliases))
            return window;
    }
    return null;
}

// Targets can arrive out of order (WindowFocusChanged can beat
// WindowOpenedOrChanged) and a niri rect must never be replaced by the shell's
// own guess. Source levels: 1 shell guess, 2 WindowPending, 3 mapped window.
function acceptTargetSource(current, incoming) {
    return incoming > current;
}

// niri can't send WindowPending until the app creates a toplevel. Start with
// its default half-width column, then let the compositor refine the rectangle.
// `area` is the working area the exclusive zones leave (screen-local): a guess
// on the full output would fly the card over an always visible dock first.
function predictLaunchRect(screen, windows, workspaces, gap, area) {
    if (!screen || !(screen.width > 0) || !(screen.height > 0))
        return null;
    const g = Math.max(0, gap);
    const left = area && area.x > 0 ? area.x : 0;
    const top = area && area.y > 0 ? area.y : 0;
    const width0 = area && area.width > 0 ? area.width : screen.width - left;
    const height0 = area && area.height > 0 ? area.height : screen.height - top;
    const width = Math.max(1, Math.round((width0 - g) * 0.5 - g));
    let x = left + g;
    let topEdge = Infinity;
    let bottom = -Infinity;
    for (const window of windows) {
        const ws = workspaces[window.workspace_id];
        if (!ws?.is_active || ws.output !== screen.name)
            continue;
        const layout = window.layout;
        const pos = layout?.tile_pos_in_workspace_view;
        const size = layout?.tile_size;
        if (!layout?.pos_in_scrolling_layout || !pos || !size)
            continue;
        // A split column's focused tile alone doesn't span the working area.
        topEdge = Math.min(topEdge, pos[1]);
        bottom = Math.max(bottom, pos[1] + size[1]);
        if (window.is_focused || window.id === ws.active_window_id)
            x = left + pos[0] + size[0] + g;
    }
    return {
        "x": Math.round(Math.max(left + g, Math.min(x, left + width0 - width - g))),
        "y": bottom > topEdge ? topEdge : top + g,
        "width": width,
        "height": bottom > topEdge ? bottom - topEdge : Math.max(1, height0 - g * 2)
    };
}

// niri clears tile_pos_in_workspace_view for tiles outside the workspace view
// and for minimized windows, so a mapped window may have no rect yet.
function windowTargetRect(window, workspaces) {
    if (!window)
        return null;
    const layout = window.layout || {};
    const pos = layout.tile_pos_in_workspace_view;
    const size = layout.tile_size || layout.window_size;
    if (!pos || !size || !(size[0] > 0) || !(size[1] > 0))
        return null;
    const workspace = workspaces ? workspaces[window.workspace_id] : null;
    return {
        "output": (workspace && workspace.output) || "",
        "tile_pos": [pos[0], pos[1]],
        "tile_size": [size[0], size[1]]
    };
}
