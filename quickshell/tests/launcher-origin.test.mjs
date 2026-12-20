import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const origin = loadScript(new URL("../Modals/DLauncherV2/LauncherOrigin.js", import.meta.url));

const screens = [{ name: "eDP-1", x: 0 }, { name: "DP-1", x: 1920 }];
const focused = screens[0];

test("a trigger origin opens on the display it was clicked on", () => {
    assert.equal(origin.originScreenName({ screen: "DP-1" }), "DP-1");
    assert.equal(origin.originScreenName({ screen: screens[1] }), "DP-1");
    assert.equal(origin.originScreenName(null), "");
    assert.equal(origin.resolveScreen({ screen: "DP-1" }, screens, focused), screens[1]);
    assert.equal(origin.resolveScreen({ screen: screens[1] }, screens, focused), screens[1]);
});

test("keyboard and IPC opens without an origin keep following focus", () => {
    assert.equal(origin.resolveScreen(null, screens, focused), focused);
    assert.equal(origin.resolveScreen({}, screens, focused), focused);
    assert.equal(origin.resolveScreen({ screen: "removed-output" }, screens, focused), focused);
    assert.equal(origin.resolveScreen(null, screens, null), screens[0]);
    assert.equal(origin.resolveScreen(null, [], null), null);
});

test("only dock origins carry the genie icon rect", () => {
    const dock = { screen: "DP-1", x: 600, y: 745, size: 48 };
    const bar = { screen: "DP-1" };
    assert.equal(origin.matchesDockOrigin(dock, screens[1]), true);
    assert.equal(origin.matchesDockOrigin(dock, screens[0]), false);
    assert.equal(origin.matchesDockOrigin(bar, screens[1]), false);
    assert.equal(origin.isDockOrigin({ screen: "DP-1", x: 1, y: 2, size: 3 }), true);
    assert.equal(origin.isDockOrigin({ screen: "", x: 1, y: 2, size: 3 }), false);
    assert.equal(origin.isDockOrigin({ screen: "DP-1", x: 1, y: 2 }), false);
    assert.equal(origin.matchesDockOrigin(null, screens[1]), false);
});
