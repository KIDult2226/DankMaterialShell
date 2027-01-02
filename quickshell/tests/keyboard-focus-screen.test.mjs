import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";

// Niri resolves layer-shell keyboard focus from the active output. A drawer,
// popout or shared-island launcher opened on another display must focus that
// display first, otherwise the clicked display never receives key events.
const read = path => readFileSync(new URL(path, import.meta.url), "utf8");
const keyboardFocus = read("../Common/KeyboardFocus.qml");
const launcherHost = read("../Modals/DLauncherV2/DLauncherV2ModalHost.qml");
const launcherIsland = read("../Modals/DLauncherV2/DLauncherV2ModalIsland.qml");
const launcherDock = read("../Modals/DLauncherV2/DLauncherV2ModalDock.qml");
const dockBody = read("../Modules/Dock/DockBody.qml");
const dockWindow = read("../Modules/Dock/Dock.qml");
const barWindow = read("../Modules/DBar/DBarWindow.qml");
const barBody = read("../Modules/DBar/DBarBody.qml");
const islandFreeWindow = read("../Modules/DIsland/IslandFreeHostWindow.qml");
const islandBarHost = read("../Modules/DIsland/IslandBarHost.qml");
const islandSurface = read("../Modules/DIsland/DIslandSurface.qml");
const frameWindow = read("../Modules/Frame/FrameWindow.qml");
const modalHost = read("../Modals/Common/DModalHost.qml");
const dockContextMenuBase = read("../Modules/Dock/DockContextMenuBase.qml");
const controlCenterPopout = read("../Modules/ControlCenter/ControlCenterPopout.qml");
const popoutService = read("../Services/PopoutService.qml");
const popoutHost = read("../Widgets/DPopoutHost.qml");

function functionBody(source, name) {
    const start = source.indexOf("    function " + name + "(");
    assert.ok(start >= 0, `function ${name} not found`);
    return source.slice(start, source.indexOf("\n    }", start) + "\n    }".length);
}

test("focusNiriOutputForScreen focuses only a different niri output", () => {
    const body = functionBody(keyboardFocus, "focusNiriOutputForScreen");
    const run = (options) => {
        const calls = [];
        const context = vm.createContext({
            CompositorService: {
                isNiri: options.isNiri !== false
            }
        });
        if (options.withService !== false) {
            context.NiriService = {
                currentOutput: options.currentOutput ?? "",
                focusMonitor: name => calls.push(name)
            };
        }
        const fn = vm.runInContext("(" + body + ")", context);
        const result = fn(options.screen);
        return {
            result,
            calls
        };
    };

    assert.deepEqual(run({ currentOutput: "eDP-1", screen: "DP-1" }), {
        result: true,
        calls: ["DP-1"]
    });
    assert.deepEqual(run({ currentOutput: "eDP-1", screen: { name: "DP-1" } }), {
        result: true,
        calls: ["DP-1"]
    });
    assert.deepEqual(run({ currentOutput: "DP-1", screen: "DP-1" }), {
        result: false,
        calls: []
    });
    assert.deepEqual(run({ currentOutput: "eDP-1", screen: null }), {
        result: false,
        calls: []
    });
    assert.deepEqual(run({ currentOutput: "eDP-1", screen: "DP-1", isNiri: false }), {
        result: false,
        calls: []
    });
    assert.deepEqual(run({ currentOutput: "eDP-1", screen: "DP-1", withService: false }), {
        result: false,
        calls: []
    });
});

test("launcher, popout and island triggers focus the clicked output before requesting keys", () => {
    assert.match(functionBody(launcherHost, "_openCommon"), /KeyboardFocus\.focusNiriOutputForScreen\(targetScreen\);/);
    assert.match(functionBody(popoutHost, "open"), /KeyboardFocus\.focusNiriOutputForScreen\(screen\);/);
    assert.match(launcherIsland, /openHost:[\s\S]*?KeyboardFocus\.focusNiriOutputForScreen\(screen\);/);
    assert.match(launcherIsland, /toggleHost:[\s\S]*?KeyboardFocus\.focusNiriOutputForScreen\(screen\);/);
    assert.match(launcherDock, /openHost:[\s\S]*?KeyboardFocus\.focusNiriOutputForScreen\(screen\);/);
    assert.match(launcherDock, /toggleHost:[\s\S]*?KeyboardFocus\.focusNiriOutputForScreen\(screen\);/);
    assert.match(functionBody(dockBody, "openLauncher"), /KeyboardFocus\.focusNiriOutputForScreen\(dock\.screen\);/);
    assert.match(functionBody(modalHost, "_openConnected"), /KeyboardFocus\.focusNiriOutputForScreen\(focusedScreen\);/);
    assert.match(functionBody(modalHost, "_openStandalone"), /KeyboardFocus\.focusNiriOutputForScreen\(focusedScreen\);/);
    assert.match(functionBody(dockContextMenuBase, "show"), /KeyboardFocus\.focusNiriOutputForScreen\(dockScreen \|\| screen\);/);
    assert.match(islandBarHost, /if \(root\.expanded\) \{\s*if \(!controller\.transientActive\)\s*KeyboardFocus\.focusNiriOutputForScreen\(root\.screen\);/);
    assert.match(functionBody(popoutService, "_routeSharedLauncher"), /KeyboardFocus\.focusNiriOutputForScreen\(shared\.screen\);/);
});

test("bar, dock, island and frame windows passively focus their niri output on press", () => {
    assert.match(barWindow, /PointHandler\s*\{[\s\S]*?KeyboardFocus\.focusNiriOutputForScreen\(barWindow\.screen\);/);
    assert.match(dockWindow, /PointHandler\s*\{[\s\S]*?KeyboardFocus\.focusNiriOutputForScreen\(dock\.targetScreen\);/);
    assert.match(islandFreeWindow, /PointHandler\s*\{[\s\S]*?KeyboardFocus\.focusNiriOutputForScreen\(root\.screen\);/);
    assert.match(frameWindow, /PointHandler\s*\{[\s\S]*?KeyboardFocus\.focusNiriOutputForScreen\(win\.targetScreen\);/);
});

test("bar, control center and island pass trigger screen to PopoutService settings openers", () => {
    assert.match(barBody, /PopoutService\.toggleSettings\(barWindow\.screen\);/);
    assert.match(controlCenterPopout, /PopoutService\.focusOrToggleSettings\(root\.screen\);/);
    assert.match(controlCenterPopout, /PopoutService\.openSettingsWithTab\("user_accounts", null, null, root\.screen\);/);
    assert.match(islandSurface, /PopoutService\.focusOrToggleSettings\(root\.effectiveScreen\);/);
    assert.match(islandSurface, /PopoutService\.openSettingsWithTab\("user_accounts", null, null, root\.effectiveScreen\);/);
    assert.match(islandSurface, /PopoutService\.showColorPicker\(root\.effectiveScreen\);/);
});

test("PopoutService._runAfterOutputFocus defers until target output activates or timer fires", () => {
    const flushBody = functionBody(popoutService, "_flushPendingOutputFocus");
    const runBody = functionBody(popoutService, "_runAfterOutputFocus");

    const createHarness = (focusResult = true) => {
        const events = [];
        let timerRunning = false;
        const context = vm.createContext({
            _pendingOutputFocusName: "",
            _pendingOutputFocusAction: null,
            _outputFocusTimer: {
                stop: () => {
                    timerRunning = false;
                    events.push("stop");
                },
                restart: () => {
                    timerRunning = true;
                    events.push("restart");
                }
            },
            KeyboardFocus: {
                focusNiriOutputForScreen: screen => {
                    events.push(["focus", typeof screen === "string" ? screen : (screen?.name ?? "")]);
                    return focusResult;
                }
            }
        });
        vm.runInContext(
            "var flush = " + flushBody + "; var run = " + runBody + ";",
            context
        );
        return {
            context,
            events,
            isTimerRunning: () => timerRunning
        };
    };

    // Already focused or non-niri: runs immediately without arming timer.
    const immediate = createHarness(false);
    let ran = [];
    immediate.context.run({ name: "DP-2" }, () => ran.push("now"));
    assert.deepEqual(ran, ["now"]);
    assert.equal(immediate.isTimerRunning(), false);
    assert.equal(immediate.context._pendingOutputFocusName, "");

    // Different niri output: defers until flush (currentOutput match or timer fallback).
    const deferred = createHarness(true);
    ran = [];
    deferred.context.run({ name: "DP-2" }, () => ran.push("opened"));
    assert.deepEqual(ran, []);
    assert.equal(deferred.isTimerRunning(), true);
    assert.equal(deferred.context._pendingOutputFocusName, "DP-2");
    deferred.context.flush();
    assert.deepEqual(ran, ["opened"]);
    assert.equal(deferred.isTimerRunning(), false);
    assert.equal(deferred.context._pendingOutputFocusName, "");

    // Replacing a pending action cancels the earlier one.
    const replaced = createHarness(true);
    ran = [];
    replaced.context.run({ name: "DP-2" }, () => ran.push("first"));
    replaced.context.run({ name: "DP-3" }, () => ran.push("second"));
    assert.equal(replaced.context._pendingOutputFocusName, "DP-3");
    replaced.context.flush();
    assert.deepEqual(ran, ["second"]);
});
