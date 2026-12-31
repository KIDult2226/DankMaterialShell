import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

const read = relative => readFileSync(new URL("../" + relative, import.meta.url), "utf8");
const niriService = read("Services/NiriService.qml");
const barBody = read("Modules/DBar/DBarBody.qml");
const barWindow = read("Modules/DBar/DBarWindow.qml");
const tab = read("Modules/Settings/TouchGesturesTab.qml");
const demo = read("Modules/Settings/TouchGestureDemo.qml");

function functionBody(source, name) {
    const start = source.indexOf("    function " + name + "(");
    assert.ok(start >= 0, `function ${name} not found`);
    const end = source.indexOf("\n    }", start) + "\n    }".length;
    return source.slice(start, end);
}

function propertyExpression(source, name) {
    const match = source.match(new RegExp("readonly property (?:bool|int|string) " + name + ": ([^\\n]+)"));
    assert.ok(match, `property ${name} not found`);
    return match[1];
}

test("fullscreen-bar-confirm shows the swipe-down confirmation OSD", () => {
    const hints = [];
    const osds = [];
    const context = vm.createContext({
        edgeGestureHintReceived: (...args) => hints.push(args),
        GestureOsdService: { show: (...args) => osds.push(args) }
    });
    vm.runInContext(functionBody(niriService, "handleEdgeGestureHint"), context);
    context.handleEdgeGestureHint({ output: "DSI-1", zone: "Top", hint: "fullscreen-bar-confirm" });
    context.handleEdgeGestureHint({ output: "DSI-1", zone: "Top", hint: "fullscreen-bar-reveal" });
    assert.deepEqual(hints, [["DSI-1", "Top", "fullscreen-bar-confirm"], ["DSI-1", "Top", "fullscreen-bar-reveal"]]);
    assert.deepEqual(osds, [["再下滑一次显示顶栏", "swipe_down", "DSI-1"]]);
});

test("fullscreen-bar-reveal uses the stable 5 second IPC reveal without dynamic layer switching", () => {
    const calls = [];
    const timer = { "restarts": 0, "stops": 0, restart() { ++this.restarts; }, stop() { ++this.stops; } };
    const barWindowModel = {
        "screenName": "DSI-1",
        "screen": { "name": "DSI-1" },
        "_barId": "main",
        "isIsland": false,
        "fullscreenAutoHide": false
    };
    const context = vm.createContext({
        barWindow: barWindowModel,
        barConfig: { "id": "main", "position": 0, "hideOnFullscreen": false, "useOverlayLayer": false },
        SettingsData: {
            "Position": { "Top": 0, "Bottom": 1, "Left": 2, "Right": 3 },
            setBarIpcReveal: (id, on) => calls.push([id, on])
        },
        fullscreenRevealTimer: timer
    });
    vm.runInContext(functionBody(barBody, "_handleEdgeGestureHint"), context);

    context._handleEdgeGestureHint("DSI-2", "fullscreen-bar-reveal");
    context._handleEdgeGestureHint("DSI-1", "fullscreen-bar-confirm");
    context.barConfig.position = 1;
    context._handleEdgeGestureHint("DSI-1", "fullscreen-bar-reveal");
    assert.deepEqual(calls, []);
    assert.equal(timer.restarts, 0);

    context.barConfig.position = 0;
    context._handleEdgeGestureHint("DSI-1", "fullscreen-bar-reveal");
    context._handleEdgeGestureHint("DSI-1", "fullscreen-bar-reveal");
    assert.deepEqual(calls, [["main", true], ["main", true]]);
    assert.equal(timer.restarts, 2);

    assert.doesNotMatch(functionBody(barBody, "_handleEdgeGestureHint"), /CompositorService|fullscreenAutoHide|fullscreenRevealActive/);
    assert.match(barBody, /onNiriFullscreenActiveChanged:\s*\{\s*fullscreenRevealTimer\.stop\(\);\s*SettingsData\.setBarIpcReveal\(barWindow\._barId, false\);\s*\}/);
    assert.match(barBody, /id: fullscreenRevealTimer\s+interval: 5000\s+repeat: false\s+onTriggered: SettingsData\.setBarIpcReveal\(barWindow\._barId, false\)/);
    assert.match(barBody, /readonly property bool niriFullscreenActive: CompositorService\.isNiri && !CompositorService\.overviewActiveOnScreen\(screenName\) && CompositorService\.visibleNiriFullscreenToplevelOnScreen\(screen\)/);
    for (const stale of ["fullscreenRevealActive", "temporaryFullscreenReveal", "[fsRevealDebug]", "popoutPinsRevealActive"])
        assert.equal((barBody + barWindow).includes(stale), false, stale);
});

test("niri top bars stay on the Overlay layer so fullscreen reveal works without layer changes", () => {
    const expression = propertyExpression(barWindow, "usesOverlayLayer");
    const evaluate = ({ "isIsland": island = false, "barPos": pos = 0, "isNiri": niri = true, frame = false, layer = 0 } = {}) => {
        const context = vm.createContext({
            isIsland: island,
            barPos: pos,
            barWindow: { "screen": { "name": "DSI-1" } },
            barConfig: { "id": "main" },
            WlrLayer: { "Top": 0, "Overlay": 3 },
            SettingsData: { "Position": { "Top": 0, "Bottom": 1, "Left": 2, "Right": 3 }, barLayer: () => layer },
            CompositorService: {
                isNiri: niri,
                framePeerSurfacesUseOverlayForScreen: () => frame
            }
        });
        return vm.runInContext("(function(){ return (" + expression + "); })()", context);
    };

    assert.equal(evaluate(), true);
    assert.equal(evaluate({ "isNiri": false }), false);
    assert.equal(evaluate({ "isIsland": true }), false);
    assert.equal(evaluate({ "barPos": 1 }), false);
    assert.equal(evaluate({ "barPos": 2 }), false);
    assert.equal(evaluate({ frame: true }), true);
    assert.equal(evaluate({ layer: 3 }), true);

    assert.doesNotMatch(barWindow, /temporaryFullscreenReveal/);
    assert.match(barWindow, /readonly property bool usesOverlayLayer: CompositorService\.framePeerSurfacesUseOverlayForScreen\(barWindow\.screen\) \|\| SettingsData\.barLayer\(barConfig\) === WlrLayer\.Overlay \|\| \(CompositorService\.isNiri && !isIsland && barPos === SettingsData\.Position\.Top\)/);
    assert.match(barWindow, /barWindow\.usesOverlayLayer \|\| \(!isIsland && islandChrome\.sheetOut && !body\.popoutOut\) \? WlrLayer\.Overlay : WlrLayer\.Top/);
});

test("fullscreenAutoHide covers top niri bars during fullscreen while preserving other bars and the desktop", () => {
    const topExpr = propertyExpression(barBody, "niriTopBar");
    const autoExpr = propertyExpression(barBody, "fullscreenAutoHide");
    const evaluate = ({ "isNiri": niri = true, "isIsland": island = false, "barPos": pos = 0, frame = false, "hideOnFullscreen": hide = false, "dBarLayer": layer = 3, fullscreen = true, overview = false } = {}) => {
        const context = vm.createContext({
            barWindow: { "isIsland": island, "screenName": "DSI-1", "screen": { "name": "DSI-1" } },
            usesFrameBarChrome: frame,
            barConfig: { "id": "main", "position": pos, "hideOnFullscreen": hide },
            hostWindow: { "dBarLayer": layer },
            WlrLayer: { "Top": 0, "Overlay": 3 },
            screenName: "DSI-1",
            screen: { "name": "DSI-1" },
            SettingsData: { "Position": { "Top": 0, "Bottom": 1, "Left": 2, "Right": 3 } },
            CompositorService: {
                isNiri: niri,
                overviewActiveOnScreen: () => overview,
                visibleNiriFullscreenToplevelOnScreen: () => fullscreen
            }
        });
        context.niriTopBar = vm.runInContext("(function(){ return (" + topExpr + "); })()", context);
        return vm.runInContext("(function(){ return (" + autoExpr + "); })()", context);
    };

    assert.equal(evaluate(), true);
    assert.equal(evaluate({ fullscreen: false }), false);
    assert.equal(evaluate({ overview: true }), false);
    assert.equal(evaluate({ "hideOnFullscreen": false, "barPos": 1 }), false);
    assert.equal(evaluate({ "hideOnFullscreen": true, "barPos": 1 }), true);
    assert.equal(evaluate({ "hideOnFullscreen": true, "barPos": 1, "dBarLayer": 0 }), false);
    assert.equal(evaluate({ "isIsland": true }), false);
    assert.equal(evaluate({ frame: true }), false);
    assert.equal(evaluate({ "isNiri": false }), false);

    assert.match(barBody, /readonly property bool niriTopBar: CompositorService\.isNiri && !barWindow\.isIsland && !usesFrameBarChrome && \(barConfig\?\.position \?\? SettingsData\.Position\.Top\) === SettingsData\.Position\.Top/);
});

test("popoutPinsReveal still pins the top bar after ipc reveal expires", () => {
    assert.match(barBody, /readonly property bool popoutPinsReveal: barWindow\.editingWidgets \|\| !!\(hasActivePopout/);
    assert.match(barBody, /if \(barWindow\.fullscreenAutoHide\)\s+return hoverReveal \|\| popoutPinsReveal \|\| revealSticky \|\| ipcReveal;/);
});

test("touch guide and demo describe the 5 second fullscreen top-bar reveal", () => {
    assert.equal((tab.match(/"kind":/g) ?? []).length, 20);
    assert.match(tab, /"title": "全屏顶边两次下滑 · 显示顶栏"/);
    assert.match(tab, /第一次下滑出现提示，2 秒内再次下滑显示顶栏；顶栏停留 5 秒，期间可点击胶囊按钮。/);
    assert.doesNotMatch(tab, /左半下滑打开通知中心|右半下滑打开控制中心/);

    assert.match(demo, /text: "再下滑一次显示顶栏"/);
    assert.match(demo, /text: "顶栏停留 5 秒 · 可点胶囊"/);
    assert.match(demo, /const first = Math\.min\(1, p \/ 0\.30\);/);
    assert.match(demo, /const second = Math\.max\(0, Math\.min\(1, \(p - 0\.55\) \/ 0\.27\)\);/);
    assert.doesNotMatch(demo, /notifications left, quick tiles right/);
});
