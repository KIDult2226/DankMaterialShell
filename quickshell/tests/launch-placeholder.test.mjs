import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

// The placeholder must be visible on the first frame and must only start fading
// after the compositor has been told to reveal the real window: otherwise the
// client pokes out from behind the card ("真窗口比动画更早出现").
const service = readFileSync(new URL("../Services/SessionService.qml", import.meta.url), "utf8");
const niri = readFileSync(new URL("../Services/NiriService.qml", import.meta.url), "utf8");
const surface = readFileSync(new URL("../Modules/Launch/LaunchPlaceholderSurface.qml", import.meta.url), "utf8");

function body(source, startMarker, endMarker) {
    const start = source.indexOf(startMarker);
    assert.ok(start >= 0, `${startMarker} not found`);
    const end = source.indexOf(endMarker, start + startMarker.length);
    assert.ok(end > start, `end of ${startMarker} not found`);
    return source.slice(start, end);
}

test("compositor reveal is issued from SessionService", () => {
    assert.match(niri, /function requestFinishLaunchPlaceholder\(windowId\)/);
    assert.match(niri, /"FinishLaunchPlaceholder"/);
    const reveal = body(service, "function revealLaunchPlaceholderWindow(generation)", "\n    }");
    assert.match(reveal, /NiriService\.requestFinishLaunchPlaceholder\(root\.launchPlaceholderWindowId\)/);
    // A timeout or failure still releases the compositor's hold.
    const finish = body(service, "function finishLaunchPlaceholder(generation)", "\n    }");
    assert.match(finish, /_releaseLaunchWindow/);
});

test("the card fades only after the reveal, never before", () => {
    const revealFade = body(surface, "function revealAndFade()", "\n    }");
    const revealIndex = revealFade.indexOf("revealLaunchPlaceholderWindow");
    const fadeIndex = revealFade.indexOf("fadeTimer.restart");
    assert.ok(revealIndex >= 0, "reveal call missing");
    assert.ok(fadeIndex > revealIndex, "fade must come after the reveal");
    // And the reveal requires the morph to have finished.
    assert.match(revealFade, /progress < 0\.999/);
});

test("the card is visible on the first frame (takeoff), not waiting invisible", () => {
    assert.match(surface, /property real takeoff: 0/);
    assert.match(surface, /takeoffAnimation\.restart\(\)/);
    assert.match(surface, /Math\.max\(root\.takeoff \* 0\.55, root\.yProgress \* 5\)/);
    assert.match(surface, /scale: 0\.9 \+ 0\.1 \* root\.takeoff/);
});

const Launch = loadScript(new URL("../Common/LaunchPlaceholder.js", import.meta.url));

function dockRequest(now) {
    return {
        "now": now,
        "requestedAt": now - 40,
        "requestedX": 900,
        "requestedY": 980,
        "requestedIconSize": 32,
        "fromShellPopup": false,
        "cursorX": 0,
        "cursorY": 0,
        "cursorUpdatedAt": 0
    };
}

test("a dock launch hands the real window to the compositor without a card", () => {
    assert.deepEqual({ ...Launch.resolveLaunchOrigin(dockRequest(5000)) }, {
        "x": 900,
        "y": 980,
        "iconSize": 32,
        "requested": true,
        "allowCard": false
    });
});

test("a launcher item origin keeps the card and the real icon size", () => {
    const origin = Launch.resolveLaunchOrigin({ ...dockRequest(5000), "fromShellPopup": true });
    assert.equal(origin.allowCard, true);
    assert.equal(origin.iconSize, 32);
});

test("a pointer origin alone never asks for the card", () => {
    const origin = Launch.resolveLaunchOrigin({
        "now": 5000,
        "requestedAt": 0,
        "cursorX": 640,
        "cursorY": 900,
        "cursorUpdatedAt": 4950
    });
    assert.equal(origin.requested, false);
    assert.equal(origin.allowCard, false);
    assert.equal(origin.iconSize, 48);
});

test("a stale or empty origin is not handed to the compositor", () => {
    assert.equal(Launch.resolveLaunchOrigin({
        "now": 5000,
        "requestedAt": 0,
        "cursorX": 640,
        "cursorY": 900,
        "cursorUpdatedAt": 1000
    }), null);
    assert.equal(Launch.resolveLaunchOrigin({
        "now": 5000,
        "requestedAt": 4900,
        "requestedX": 0,
        "requestedY": 0
    }), null);
});

test("a card that never got a window drops its own hint and asks for the reveal", () => {
    const plan = Launch.launchCardEnd({
        "windowId": -1,
        "appId": "org.gnome.nautilus",
        "hintFile": "/run/user/1000/niri/launch-hints/1700000000000-42.json"
    });
    assert.deepEqual(JSON.parse(JSON.stringify(plan)), {
        "file": "/run/user/1000/niri/launch-hints/1700000000000-42.json",
        "windowId": -1,
        "lateMap": true
    });
    // Only the file to unlink: no rewritten payload, origin, or created stamp.
    assert.deepEqual(Object.keys(plan).sort(), ["file", "lateMap", "windowId"]);
});

test("a card without a hint file still asks for the reveal on map", () => {
    const plan = Launch.launchCardEnd({
        "windowId": -1,
        "appId": "app",
        "hintFile": ""
    });
    assert.equal(plan.windowId, -1);
    assert.equal(plan.lateMap, true);
    assert.equal(plan.file, "");
});

test("a mapped window is released and its hint is still dropped", () => {
    const plan = Launch.launchCardEnd({
        "windowId": 7,
        "appId": "app",
        "hintFile": "/run/user/1000/niri/launch-hints/1700000000000-9.json"
    });
    assert.equal(plan.windowId, 7);
    // The window already exists, so no late map is recorded for it.
    assert.equal(plan.lateMap, false);
    assert.equal(plan.file, "/run/user/1000/niri/launch-hints/1700000000000-9.json");
});

test("no window and no app drops the hint without a late map", () => {
    const plan = Launch.launchCardEnd({
        "windowId": -1,
        "appId": "",
        "hintFile": "/run/user/1000/niri/launch-hints/1700000000000-11.json"
    });
    assert.equal(plan.windowId, -1);
    assert.equal(plan.lateMap, false);
    assert.equal(plan.file, "/run/user/1000/niri/launch-hints/1700000000000-11.json");
});

test("a cold Dock launch can still map after feedback ends without extending drawer or hover hints", () => {
    const now = 5000;
    const dock = Launch.resolveLaunchOrigin(dockRequest(now));
    const drawer = Launch.resolveLaunchOrigin({ ...dockRequest(now), fromShellPopup: true });
    const hover = Launch.resolveLaunchOrigin({ now, cursorUpdatedAt: now, cursorX: 50, cursorY: 60 });
    let pending = Launch.trackLaunchHint([], { file: "dock" }, now, dock);
    pending = Launch.trackLaunchHint(pending, { file: "drawer" }, now, drawer);
    pending = Launch.trackLaunchHint(pending, { file: "hover" }, now, hover);
    assert.equal(Launch.trackLaunchHint(pending, null, now, dock), pending);
    const slow = Launch.expiredLaunchHints(pending, now + 12000);
    assert.deepEqual(Array.from(slow.expired, entry => entry.file), ["drawer", "hover"]);
    assert.deepEqual(Array.from(slow.keep, entry => entry.file), ["dock"]);
    assert.deepEqual(Array.from(Launch.expiredLaunchHints(slow.keep, now + 30000).expired, entry => entry.file), ["dock"]);
});

test("expiry keeps a hint a window may still claim and drops the rest", () => {
    const entries = [
        { "file": "/a.json", "expires": 1000 },
        { "file": "/b.json", "expires": 2000 }
    ];
    const first = Launch.expiredLaunchHints(entries, 1000);
    assert.deepEqual(JSON.parse(JSON.stringify(first.expired)), [{ "file": "/a.json", "expires": 1000 }]);
    assert.deepEqual(JSON.parse(JSON.stringify(first.keep)), [{ "file": "/b.json", "expires": 2000 }]);
    const second = Launch.expiredLaunchHints(first.keep, 2000);
    assert.deepEqual(JSON.parse(JSON.stringify(second.expired)), [{ "file": "/b.json", "expires": 2000 }]);
    assert.deepEqual([...second.keep], []);
    assert.deepEqual([...Launch.expiredLaunchHints([], 5).expired], []);
});
