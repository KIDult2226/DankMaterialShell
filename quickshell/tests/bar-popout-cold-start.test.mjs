import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

const read = path => readFileSync(new URL("../" + path, import.meta.url), "utf8");
const shell = read("DMSShell.qml");
const factory = read("Modules/SurfaceWidgets/SurfaceWidgetFactory.qml");
const service = read("Services/PopoutService.qml");
const plan = vm.createContext({});
vm.runInContext(read("Services/PopoutLoaderPlan.js").replace(/^\.pragma.*$/m, ""), plan);

test("every bar popout loader has a widget owner in the prewarm plan", () => {
    const loaders = new Set([...factory.matchAll(/loader:\s*PopoutService\.(\w+)/g)].map(match => match[1]));
    assert.ok(loaders.size >= 10, "factory should expose the bar popout loaders");
    const widgetMap = vm.runInContext("widgetPopoutLoaders", plan);
    const owned = new Set(Object.values(widgetMap).flat());
    for (const loader of loaders)
        assert.equal(owned.has(loader), true, loader);
    assert.match(service, /function scheduleBarPrewarm\(\)/);
    assert.match(service, /PopoutLoaderPlan\.collect\(SettingsData\.barConfigs, SettingsData\.dockConfigs\)/);
    assert.match(service, /Qt\.callLater\(root\._prewarmConfiguredBarPopouts\)/);
    assert.match(factory, /Component\.onCompleted:\s*PopoutService\.scheduleBarPrewarm\(\)/);
});

test("every bar popout loader is a Quickshell LazyLoader", () => {
    for (const name of Object.values(vm.runInContext("widgetPopoutLoaders", plan)).flat()) {
        if (name === "networkSpeedPopoutLoader")
            continue;
        assert.match(shell, new RegExp(`LazyLoader \\{\\n\\s+id: ${name}\\b`), name);
        assert.doesNotMatch(shell, new RegExp(`^\\s*Loader \\{\\n\\s+id: ${name}\\b`, "m"), name);
    }
});

test("prewarm plan only includes enabled widgets placed on configured bars and docks", () => {
    const bars = [{
        id: "default",
        enabled: true,
        leftWidgets: [{ id: "clock", enabled: true }, { id: "launcherButton", enabled: false }, "vpn"],
        centerWidgets: ["weather"],
        rightWidgets: [{ id: "notificationButton", enabled: true }, { id: "battery", enabled: false }]
    }, {
        id: "disabled-bar",
        enabled: false,
        rightWidgets: ["controlCenterButton"]
    }];
    const docks = [{
        id: "dock",
        enabled: true,
        widgets: [
            { id: "dock_music", widgetId: "music", enabled: true },
            { id: "dock_layout", widgetId: "layout", enabled: true },
            { id: "dock_disabled", widgetId: "clock", enabled: false },
            { id: "dock_plugin", widgetId: "somePlugin", enabled: true }
        ]
    }];
    assert.deepEqual(Array.from(plan.collect(bars, docks)), [
        "dankDashPopoutLoader",
        "vpnPopoutLoader",
        "notificationCenterLoader",
        "durationPopoutLoader",
        "layoutPopoutLoader"
    ]);
    assert.deepEqual(Array.from(plan.collect([], [])), []);
});

test("bar popout opens without forcing synchronous QML creation", () => {
    const start = factory.indexOf("function openWidgetPopout");
    const open = factory.slice(start, factory.indexOf("function _resolvePopoutFromLoader", start));
    const hoverStart = open.indexOf('if (spec.mode === "hover")');
    assert.ok(hoverStart > 0, "hover keeps its cancellable synchronous path");
    assert.doesNotMatch(open.slice(0, hoverStart), /spec\.loader\.active\s*=\s*true/);
    assert.match(open.slice(hoverStart), /spec\.loader\.active = true/);
    assert.match(open, /spec\.loader\.active \|\| spec\.loader\.loading/);
    assert.match(open, /queueWidgetPopoutOpen\(root, spec\)/);
    assert.match(open, /spec\.loader\.activeAsync = true/);
    assert.match(service, /function onActiveChanged\(\)/);
    assert.doesNotMatch(service, /onLoaded\(\)/);
});

test("configured dash presents when its tab is built, not when every card has measured", () => {
    const dash = read("Modules/DDash/DDashPopout.qml");
    const start = dash.indexOf("function presentIfReady");
    const body = dash.slice(start, dash.indexOf("function presentNow", start));
    assert.match(body, /content\.tabBuilt \?\? content\.ready/);
    assert.match(dash, /readonly property bool tabBuilt: pages\.currentBuilt/);
    assert.match(dash, /if \(contentLoader\.item\?\.tabBuilt \?\? contentLoader\.item\?\.ready\)\s*\n\s*presentNow\(\);/);
});

test("configured popouts incubate wrappers and prewarm every visible dashboard tab", () => {
    const start = service.indexOf("function _prewarmConfiguredBarPopouts");
    const body = service.slice(start, service.indexOf("function desktopMenu", start));
    assert.match(body, /prewarm\(loader\)/);
    assert.match(body, /loader\.loading = true/);
    const prewarmStart = service.indexOf("function prewarm(loader)");
    const prewarm = service.slice(prewarmStart, service.indexOf("property var _prewarmQueue", prewarmStart));
    assert.match(prewarm, /loader === dankDashPopoutLoader/);
    assert.match(prewarm, /DashRegistry\.visibleTabIds/);
    assert.match(prewarm, /DashRegistry\.tabSourceFor\(id\)/);
    assert.match(service, /DMS_WARM_CONTROL_CENTER/);
    assert.match(service, /readonly property bool warmControlCenter/);
    assert.match(factory, /warmPanel\.start\(\)/);
    assert.match(factory, /panel\.keepContentWarm = true/);
    assert.match(factory, /panel\.triggerScreen = surfaceContext\.screen/);
});

test("prewarm compiles dashboard tabs without instantiating a loader item", () => {
    const start = service.indexOf("function _prewarmComponent(url)");
    const helper = service.slice(start, service.indexOf("// Compile a popout's QML", start));
    const prewarmStart = service.indexOf("function prewarm(loader)");
    const prewarm = service.slice(prewarmStart, service.indexOf("property var _prewarmQueue", prewarmStart));
    assert.match(prewarm, /!loader\.active && !loader\.loading/);
    assert.doesNotMatch(prewarm, /loader\.item/);
    assert.match(helper, /Qt\.createComponent\(url, Component\.Asynchronous\)/);
});
