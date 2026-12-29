import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

const read = path => readFileSync(new URL("../" + path, import.meta.url), "utf8");
const service = read("Services/PopoutService.qml");
const retention = read("Services/PopoutRetention.js");
const dash = read("Modules/DDash/DDashPopout.qml");
const tabHost = read("Modules/DDash/DashTabHost.qml");
const metrics = read("Modules/DDash/DashMetrics.qml");
const popout = read("Widgets/DPopout.qml");
const host = read("Widgets/DPopoutHost.qml");
const context = vm.createContext({});
vm.runInContext(retention.replace(/^\.pragma.*$/m, ""), context);

test("hot popouts use a longer first-open unload TTL than ordinary popouts", () => {
    assert.equal(vm.runInContext('unloadDelay("dankDash", 3000, 8000)', context), 8000);
    assert.equal(vm.runInContext('unloadDelay("controlCenter", 3000, 8000)', context), 8000);
    assert.equal(vm.runInContext('unloadDelay("notificationCenter", 3000, 8000)', context), 8000);
    assert.equal(vm.runInContext('unloadDelay("battery", 3000, 8000)', context), 3000);
    assert.equal(vm.runInContext('unloadDelay("unknown", 3000, 8000)', context), 3000);
});

test("pending unload deadlines are independent and due selection uses each deadline", () => {
    vm.runInContext('var pending = {}; pending["battery"] = 1000; pending["dankDash"] = 5000;', context);
    assert.equal(vm.runInContext("nextDeadline(pending)", context), 1000);
    assert.deepEqual(Array.from(vm.runInContext("dueKeys(pending, 1500)", context)), ["battery"]);
    vm.runInContext('delete pending["battery"];', context);
    assert.equal(vm.runInContext("nextDeadline(pending)", context), 5000);
    assert.deepEqual(Array.from(vm.runInContext("dueKeys(pending, 5000)", context)), ["dankDash"]);
    assert.equal(vm.runInContext("nextDeadline({})", context), null);
});

test("PopoutService schedules unloads per key and propagates retention to the popout", () => {
    const start = service.indexOf("function _scheduleUnload(key)");
    const body = service.slice(start, service.indexOf("function _flushPendingUnloads", start));
    assert.match(body, /PopoutRetention\.unloadDelay\(key, Timing\.holdMedium, Timing\.holdExtraLong\)/);
    assert.match(body, /_pendingUnloads\[key\]\s*=\s*Date\.now\(\) \+ delay/);
    assert.match(body, /popout\.contentRetentionDuration\s*=\s*delay/);
    const flush = service.slice(service.indexOf("function _flushPendingUnloads"), service.indexOf("// Keybinds and IPC"));
    assert.match(flush, /PopoutRetention\.dueKeys\(_pendingUnloads, Date\.now\(\)\)/);
    assert.match(flush, /delete _pendingUnloads\[key\]/);
    assert.match(service, /import "PopoutRetention\.js" as PopoutRetention/);
    assert.match(host, /interval:\s*root\.popoutHandle\.contentRetentionDuration/);
    assert.match(host, /function restartContentRetention\(\)/);
    assert.match(popout, /onContentRetentionDurationChanged:.*restartContentRetention/s);
});

test("dashboard waits for its tab and never maps an empty shell on a deadline", () => {
    assert.doesNotMatch(dash, /openDeadline|openReadyDeadline/);
    assert.doesNotMatch(metrics, /openReadyDeadline/);
    const present = dash.slice(dash.indexOf("function presentWhenReady()"), dash.indexOf("Connections {", dash.indexOf("function presentWhenReady()")));
    assert.match(present, /_waitingForContent = true/);
    assert.match(present, /contentLoader\.item\?\.tabBuilt \?\? contentLoader\.item\?\.ready/);
    assert.match(dash, /function onTabBuiltChanged\(\)/);
    assert.match(dash, /function presentIfReady\(\)[\s\S]*?_waitingForContent/);
    assert.match(read("Modules/DDash/DashTabHost.qml"), /asynchronous:\s*false/);
    assert.doesNotMatch(read("Modules/DDash/DashTabHost.qml"), /asynchronous:\s*!DashRegistry/);
});

test("popout host stays alive across screen lifecycle; backend resolves before waking it", () => {
    assert.doesNotMatch(popout, /active:\s*root\.screen !== null/);
    assert.match(popout, /active:\s*root\._hostRequested/);
    assert.match(popout, /onScreenChanged: if \(screen !== null && \(triggerKnown \|\| keepContentWarm\)\)[\s\S]*?_hostRequested = true/);
    assert.match(popout, /onKeepContentWarmChanged: if \(keepContentWarm && screen !== null\)[\s\S]*?_hostRequested = true/);
    const trigger = popout.slice(popout.indexOf("function setTriggerPosition"), popout.indexOf("function containsGlobalPoint"));
    const resolveAt = trigger.indexOf("_resolveBackendForScreen(targetScreen)");
    const screenAt = trigger.indexOf("screen = targetScreen");
    assert.ok(resolveAt >= 0 && screenAt >= 0 && resolveAt < screenAt, "backend must resolve before screen wakes the host");
    assert.match(trigger.slice(screenAt), /_hostRequested = true/);
});

test("preloaded wrappers stay content-free until positioned or explicitly warm", () => {
    assert.match(popout, /property bool _hostRequested: false/);
    const completed = popout.slice(popout.indexOf("Component.onCompleted:"), popout.indexOf("Connections {", popout.indexOf("Component.onCompleted:")));
    assert.match(completed, /if \(screen !== null && \(triggerKnown \|\| keepContentWarm\)\)/);
    assert.match(completed, /_hostRequested = true/);
    assert.match(popout, /onScreenChanged: if \(screen !== null && \(triggerKnown \|\| keepContentWarm\)\)/);
    const warmStart = read("Modules/SurfaceWidgets/SurfaceWidgetFactory.qml").indexOf("id: warmPanel");
    const warm = warmStart >= 0 ? read("Modules/SurfaceWidgets/SurfaceWidgetFactory.qml").slice(warmStart) : "";
    const keepAt = warm.indexOf("panel.keepContentWarm = true");
    const screenAt = warm.indexOf("panel.triggerScreen");
    assert.ok(keepAt >= 0 && screenAt > keepAt, "control center warm keeps content before assigning the screen");
});
