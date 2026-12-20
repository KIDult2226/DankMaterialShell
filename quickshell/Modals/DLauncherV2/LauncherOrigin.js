.pragma library

// A launcher trigger carries the screen it was clicked on (dock origin, bar
// action, edge-hover zone). The launcher must open there, not on whichever
// output happens to hold keyboard focus. Keyboard/IPC opens carry no origin
// and keep the focused-output fallback.

function originScreenName(origin) {
    if (!origin || origin.screen === undefined || origin.screen === null)
        return "";
    if (typeof origin.screen === "string")
        return origin.screen;
    return origin.screen.name || "";
}

function screenByName(screens, name) {
    if (!screens || !name)
        return null;
    for (let i = 0; i < screens.length; i++) {
        const screen = screens[i];
        if (screen && screen.name === name)
            return screen;
    }
    return null;
}

function screenForOrigin(origin, screens) {
    return screenByName(screens, originScreenName(origin));
}

function resolveScreen(origin, screens, focusedScreen, fallbackScreen) {
    return screenForOrigin(origin, screens) || focusedScreen || fallbackScreen || (screens && screens.length > 0 ? screens[0] : null);
}

function originMatchesScreen(origin, screen) {
    if (!origin || !screen)
        return false;
    return originScreenName(origin) === (screen.name || "");
}

// Only a dock button has the icon rect the genie folds into. Bar actions and
// edge-hover zones pass just a screen and keep the plain launcher motion.
function isDockOrigin(origin) {
    return !!origin
        && typeof origin.x === "number"
        && typeof origin.y === "number"
        && typeof origin.size === "number"
        && originScreenName(origin) !== "";
}

function matchesDockOrigin(origin, screen) {
    return isDockOrigin(origin) && originMatchesScreen(origin, screen);
}
