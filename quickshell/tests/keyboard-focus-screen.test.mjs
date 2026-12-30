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
    assert.match(functionBody(popoutService, "_routeSharedLauncher"), /KeyboardFocus\.focusNiriOutputForScreen\(shared\.screen\);/);
});
