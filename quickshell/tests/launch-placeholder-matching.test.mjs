import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const Launch = loadScript(new URL("../Common/LaunchPlaceholder.js", import.meta.url));

const entry = {
    "id": "org.gnome.Nautilus.desktop",
    "command": ["nautilus", "--new-window"],
    "exec": "nautilus %U",
    "execString": "nautilus %U",
    "startupWMClass": "org.gnome.Nautilus"
};

function window(id, appId, layout, workspaceId) {
    return {
        "id": id,
        "app_id": appId,
        "workspace_id": workspaceId ?? 1,
        "layout": layout ?? {
            "tile_pos_in_workspace_view": [10, 20],
            "tile_size": [800, 600]
        }
    };
}

test("a window from another app never claims the launch card", () => {
    // Two toplevels map after a dock click; only the one belonging to the
    // clicked app may receive the card.
    const windows = [window(1, "org.gnome.Nautilus"), window(2, "kitty")];
    assert.equal(Launch.findNewLaunchWindow(windows, [], "kitty", ["kitty", "terminal"]).id, 2);
    assert.equal(Launch.findNewLaunchWindow(windows, [], "nautilus", Launch.launchAliases(entry)).id, 1);
});

test("an unrelated new window is ignored instead of being taken as the target", () => {
    const windows = [window(1, "kitty"), window(2, "some.popup")];
    assert.equal(Launch.findNewLaunchWindow(windows, [1], "nautilus", ["nautilus"]), null);
});

test("weakly-related app ids do not match", () => {
    assert.equal(Launch.appIdMatches("vscode", "code"), false);
    assert.equal(Launch.appIdMatches("org.gnome.Nautilus", "nautilus"), true);
    assert.equal(Launch.appIdMatches("firefox-esr", "firefox"), true);
});

test("a window without an app id may still use the launch hint", () => {
    // niri's hint matcher allows the newest hint only for an empty app id.
    const windows = [window(7, "")];
    assert.equal(Launch.findNewLaunchWindow(windows, [], "nautilus", ["nautilus"]).id, 7);
});

test("aliases cover wrapper scripts and flatpak ids", () => {
    const aliases = Launch.launchAliases(entry);
    assert.ok(aliases.includes("nautilus"));
    assert.ok(aliases.some(alias => alias.startsWith("org.gnome.Nautilus")));
    assert.equal(Launch.matchesAliases("org.gnome.Nautilus", "org.gnome.Nautilus.desktop", aliases), true);
    assert.equal(Launch.matchesAliases("showtime", "nautilus", aliases), false);
});

test("a single-instance launch targets the window it raised", () => {
    const aliases = Launch.launchAliases(entry);
    const raised = Object.assign(window(3, "org.gnome.Nautilus"), { "is_focused": true });
    const windows = [window(4, "kitty"), window(5, "org.gnome.Nautilus"), raised];
    assert.equal(Launch.findExistingLaunchWindow(windows, "org.gnome.Nautilus.desktop", aliases).id, 3);
    assert.equal(Launch.findExistingLaunchWindow([window(6, "kitty")], "org.gnome.Nautilus.desktop", aliases), null);
    // A window of the app that is not in front is not what the launch raised.
    assert.equal(Launch.findExistingLaunchWindow([window(7, "org.gnome.Nautilus")], "org.gnome.Nautilus.desktop", aliases), null);
});

test("a mapped window without a tile rect yields no target yet", () => {
    // niri clears tile_pos_in_workspace_view outside the workspace view; the
    // card has to wait for WindowLayoutsChanged rather than fly to 0,0.
    const noRect = { "id": 5, "app_id": "nautilus", "workspace_id": 1, "layout": { "tile_pos_in_workspace_view": null, "tile_size": [800, 600] } };
    assert.equal(Launch.windowTargetRect(noRect, { 1: { "output": "eDP-1" } }), null);
    const target = Launch.windowTargetRect(window(6, "nautilus", undefined, 1), { 1: { "output": "eDP-1" } });
    assert.deepEqual(JSON.parse(JSON.stringify(target)), { "output": "eDP-1", "tile_pos": [10, 20], "tile_size": [800, 600] });
});

test("late windows reveal their own launch once without consuming another app's hint", () => {
    const launches = [
        { id: "kitty", expires: 4 },
        { id: "files", aliases: ["nautilus"], expires: 10 },
        { id: "kitty", expires: 12 },
        { id: "kitty", expires: 15 }
    ];
    assert.equal(Launch.takeLateMap(launches, "firefox", 5), false);
    assert.equal(Launch.takeLateMap(launches, "kitty", 6), true);
    assert.equal(Launch.takeLateMap(launches, "org.gnome.Nautilus", 7), true);
    assert.equal(Launch.takeLateMap(launches, "org.gnome.Nautilus", 8), false);
    assert.equal(Launch.takeLateMap(launches, "kitty", 13), true);
    assert.equal(Launch.takeLateMap(launches, "kitty", 14), false);
    assert.equal(Launch.takeLateMap([{id: "files", expires: 8}], "files", 9), false);
});
