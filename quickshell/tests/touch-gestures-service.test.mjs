import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

const source = readFileSync(new URL("../Services/TouchGestureService.qml", import.meta.url), "utf8");

function functionSource(name) {
    const found = source.match(new RegExp(`^    function ${name}\\([^)]*\\) \\{\\n[\\s\\S]*?^    \\}`, "m"));
    if (!found)
        throw new Error(`${name} not found in TouchGestureService.qml`);
    return found[0];
}

function service(adapter = {}) {
    const root = {
        "defaultEdgeZoneWidth": 12,
        "edgeZoneWidth": 12,
        "edgeLeft": "focus-column-left",
        "edgeRight": "focus-column-right",
        "edgeTop": "",
        "edgeBottom": "",
        "edgeBottomContinuous": true,
        "enabled": true,
        "osdEnabled": true,
        "autoRotate": false,
        "fingers": 3,
        "tap": "maximize-column",
        "tapMore": "toggle-overview",
        "swipeMoreDown": "close-window",
        "swipeMoreUp": "fullscreen-window",
        "horizontalSwipe": true,
        "holdLeft": "move-column-left",
        "holdRight": "move-column-right",
        "holdUp": "move-window-to-workspace-up",
        "holdDown": "move-window-to-workspace-down",
        "cornerTopLeft": "",
        "cornerTopRight": "",
        "cornerBottomLeft": "",
        "cornerBottomRight": "",
        "fullscreenPassthroughApps": [],
        "autoRotateActive": false,
        "autoRotateKnown": false,
        "_needsPersist": false,
        "_edgeZoneDirty": false,
        "actionNames": ["maximize-column", "toggle-overview", "close-window", "fullscreen-window", "move-column-left", "move-column-right", "move-window-to-workspace-up", "move-window-to-workspace-down", "focus-column-left", "focus-column-right"],
        "cornerActionNames": ["", "mark-shot", "mark-shot-fullscreen", "transfer-shelf", "virtual-keyboard", "clipboard", "notification-center", "control-center", "launcher", "toggle-overview", "close-window", "fullscreen-window", "maximize-column"]
    };
    const context = vm.createContext({
        root,
        edgeZoneCommitTimer: { restart() {}, stop() {} },
        fileView: { writeAdapter() {} },
        adapter: Object.assign({
            "enabled": true,
            "osdEnabled": true,
            "autoRotate": false,
            "fingers": 3,
            "tap": "maximize-column",
            "tapMore": "toggle-overview",
            "swipeMoreDown": "close-window",
            "swipeMoreUp": "fullscreen-window",
            "horizontalSwipe": true,
            "holdLeft": "move-column-left",
            "holdRight": "move-column-right",
            "holdUp": "move-window-to-workspace-up",
            "holdDown": "move-window-to-workspace-down",
            "edgeLeft": "focus-column-left",
            "edgeRight": "focus-column-right",
            "edgeTop": "",
            "edgeBottom": "",
            "edgeBottomContinuous": true,
            "cornerTopLeft": "",
            "cornerTopRight": "",
            "cornerBottomLeft": "",
            "cornerBottomRight": "",
            "edgeZoneWidth": 12,
            "fullscreenPassthroughApps": []
        }, adapter)
    });
    const names = ["_validAction", "_validCornerAction", "_normalizeAppId", "_normalizePassthroughList", "_edgeZoneFromText", "_validEdgeZoneWidth", "_fullscreenPassthroughFromText", "_applyLoaded", "_persist", "setEdgeZoneWidth", "isFullscreenPassthrough", "setFullscreenPassthrough"];
    for (const name of names)
        vm.runInContext(functionSource(name), context);
    for (const name of names)
        root[name] = context[name];
    root.scheduleApply = () => {};
    return { root, adapter: context.adapter, context };
}

test("edgeZoneWidth accepts 0..48 integers and falls back to historical default 12", () => {
    const { context } = service();
    for (const width of [0, 1, 12, 13, 48])
        assert.equal(context._validEdgeZoneWidth(width), width);
    for (const width of [-1, 49, 12.5, NaN, "12", null, undefined])
        assert.equal(context._validEdgeZoneWidth(width), 12, String(width));
});

test("missing or invalid persisted edgeZoneWidth falls back to 12 and marks the JSON for persistence", () => {
    const { root, adapter, context } = service();
    for (const raw of ["{}", '{"edgeZoneWidth": -1}', '{"edgeZoneWidth": 49}', '{"edgeZoneWidth": 12.5}', '{"edgeZoneWidth": "12"}', '{"edgeZoneWidth": null}', "not json"]) {
        root._needsPersist = false;
        adapter.edgeZoneWidth = 0;
        context._applyLoaded(raw);
        assert.equal(root.edgeZoneWidth, 12, raw);
        assert.equal(root._needsPersist, true, raw);
        assert.equal(adapter.edgeZoneWidth, 12, raw);
    }
});

test("valid persisted edgeZoneWidth loads untouched and keeps current fields", () => {
    for (const width of [0, 1, 12, 48]) {
        const { root, adapter, context } = service({ "fullscreenPassthroughApps": ["mpv", "com.bilibili.app"] });
        const raw = JSON.stringify({
            "edgeLeft": "move-column-left",
            "edgeRight": "move-column-right",
            "edgeZoneWidth": width,
            "osdEnabled": true,
            "edgeBottomContinuous": true,
            "fullscreenPassthroughApps": ["mpv", "com.bilibili.app"]
        });
        Object.assign(adapter, JSON.parse(raw));
        context._applyLoaded(raw);
        assert.equal(root.edgeZoneWidth, width);
        assert.equal(root._needsPersist, false);
        assert.equal(root.edgeLeft, "move-column-left");
        assert.equal(root.edgeRight, "move-column-right");
        assert.deepEqual(Array.from(root.fullscreenPassthroughApps), ["mpv", "com.bilibili.app"]);
        root.setEdgeZoneWidth(width + 1 <= 48 ? width + 1 : 47);
        assert.equal(adapter.edgeZoneWidth, width + 1 <= 48 ? width + 1 : 47);
        assert.deepEqual(Array.from(adapter.fullscreenPassthroughApps), ["mpv", "com.bilibili.app"]);
    }
});

test("old fullscreenExemptApps is ignored and missing passthrough key defaults to empty", () => {
    const { root, adapter, context } = service();
    const raw = JSON.stringify({ "edgeLeft": "move-column-left", "fullscreenExemptApps": ["mpv", "krita"] });
    Object.assign(adapter, { "edgeLeft": "move-column-left", "fullscreenPassthroughApps": [] });
    context._applyLoaded(raw);
    assert.deepEqual(Array.from(root.fullscreenPassthroughApps), []);
    assert.equal(root.edgeLeft, "move-column-left");
    assert.equal(root._needsPersist, true);
    assert.equal("fullscreenExemptApps" in adapter, false);
});

test("passthrough methods toggle new whitelist case-insensitively and preserve other fields", () => {
    const { root, adapter, context } = service({ "edgeLeft": "move-column-left" });
    let writes = 0;
    let applies = 0;
    context.fileView = { writeAdapter: () => ++writes };
    root.scheduleApply = () => ++applies;
    context._applyLoaded(JSON.stringify({ "edgeLeft": "move-column-left", "fullscreenPassthroughApps": [] }));

    context.setFullscreenPassthrough("mpv.desktop", true);
    assert.deepEqual(Array.from(root.fullscreenPassthroughApps), ["mpv"]);
    assert.deepEqual(Array.from(adapter.fullscreenPassthroughApps), ["mpv"]);
    assert.equal(adapter.edgeLeft, "move-column-left");
    assert.equal(context.isFullscreenPassthrough("MPV"), true);
    assert.equal(writes, 1);
    assert.equal(applies, 1);

    context.setFullscreenPassthrough("mpv", true);
    assert.deepEqual(Array.from(root.fullscreenPassthroughApps), ["mpv"]);
    assert.equal(writes, 1);

    context.setFullscreenPassthrough("mpv", false);
    assert.deepEqual(Array.from(root.fullscreenPassthroughApps), []);
    assert.deepEqual(Array.from(adapter.fullscreenPassthroughApps), []);
    assert.equal(context.isFullscreenPassthrough("mpv"), false);
    assert.equal(writes, 2);
    assert.equal(applies, 2);
});

test("slider drag commits and persists the final width instead of dropping it", () => {
    const { root, adapter, context } = service();
    let writes = 0;
    let applies = 0;
    let restarts = 0;
    let stops = 0;
    context.edgeZoneCommitTimer = { restart: () => ++restarts, stop: () => ++stops };
    context.fileView = { writeAdapter: () => ++writes };
    root.scheduleApply = () => ++applies;

    context.setEdgeZoneWidth(24, false);
    assert.equal(root.edgeZoneWidth, 24);
    assert.equal(root._edgeZoneDirty, true);
    assert.equal(writes, 0);
    assert.equal(restarts, 1);
    assert.equal(applies, 0);

    context.setEdgeZoneWidth(root.edgeZoneWidth);
    assert.equal(root._edgeZoneDirty, false);
    assert.equal(adapter.edgeZoneWidth, 24);
    assert.equal(writes, 1);
    assert.equal(applies, 1);
    assert.equal(stops, 1);

    context.setEdgeZoneWidth(24);
    assert.equal(writes, 1);
    assert.equal(applies, 1);

    context.setEdgeZoneWidth(49);
    assert.equal(root.edgeZoneWidth, 12);
    assert.equal(adapter.edgeZoneWidth, 12);
    assert.equal(writes, 2);
    assert.equal(applies, 2);
});
