import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

// Every dock target (app icon, drawer button, trash) shares one hit/selection
// animation: fade in under the finger, complete on an accepted tap, then fade
// out continuously. No fixed pause before the fade, and no hard cut.
const dock = name => readFileSync(new URL("../Modules/Dock/" + name, import.meta.url), "utf8");
const app = dock("DockAppButton.qml");
const launcher = dock("DockLauncherButton.qml");
const trash = dock("DockTrashButton.qml");
const press = dock("DockPressFeedback.qml");
const halo = dock("DockTapHalo.qml");

function functionBody(source, name) {
    const match = source.match(new RegExp("^([ \\t]*)function " + name + "\\(", "m"));
    assert.ok(match, `function ${name} not found`);
    const start = match.index;
    const end = source.indexOf("\n" + match[1] + "}", start);
    assert.ok(end > 0, `end of ${name} not found`);
    return source.slice(start, end + match[1].length + 2);
}

function propertyExpression(source, name) {
    const match = source.match(new RegExp("^\\s*(?:readonly )?property [\\w.]+ " + name + ": (.+)$", "m"));
    assert.ok(match, `property ${name} not found`);
    return match[1];
}

function runFunction(source, name, scope) {
    const body = functionBody(source, name);
    const context = vm.createContext({ Math, ...scope });
    const call = vm.runInContext("(function(){" + body + "\nreturn " + name + ";})()", context);
    const read = expression => vm.runInContext(expression, context);
    return { call, read };
}

function evalExpression(expression, scope) {
    return vm.runInContext("(" + expression + ")", vm.createContext({ Math, ...scope }));
}

test("every dock target uses the shared press feedback and the shared ring", () => {
    for (const [name, source] of [["app", app], ["launcher", launcher], ["trash", trash]]) {
        assert.match(source, /DockPressFeedback \{\s*\n\s*id: feedback/, `${name}: shared press feedback`);
        assert.match(source, /DockTapHalo \{[\s\S]{0,240}?level: feedback\.level/, `${name}: ring follows the shared level`);
        assert.doesNotMatch(source, /tapHalo\.flash|acknowledgementOpacity|tapPress/, `${name}: no private halo copy`);
    }
});

test("the halo size and hover scale match on every target", () => {
    for (const [name, source] of [["app", app], ["launcher", launcher], ["trash", trash]]) {
        assert.match(source, /DockTapHalo \{[\s\S]{0,260}?hoverScale: root\.hoverIconScale/, `${name}: ring scales with hover like the icon`);
    }
    assert.match(halo, /width: \(iconSize \+ Theme\.spacingM\) \* hoverScale/);
    assert.match(halo, /radius: width \/ 2/);
});

test("a fast finger still gets a full ring, then one continuous fade", () => {
    const scope = (level, reduceMotion = false) => {
        const events = { restart: 0, stops: 0 };
        return {
            Theme: { reduceMotion },
            Timing: { frame: 16 },
            root: { pressInDuration: 150, fadeOutDuration: 200 },
            level,
            pulseRiseDuration: 150,
            pulseRise: { from: null },
            pulse: { restart() { events.restart++; } },
            events,
            stopMotion() { events.stops++; }
        };
    };
    const quickScope = scope(0.4);
    const quick = runFunction(press, "flash", quickScope);
    quick.call();
    assert.equal(quickScope.events.stops, 1, "the running press animation is interrupted");
    assert.equal(quickScope.pulseRise.from, 0.4, "the rise continues from the current level");
    assert.equal(quick.read("pulseRiseDuration"), Math.max(16, Math.round(150 * 0.6)), "rise time is only what the level still lacks");
    assert.equal(quickScope.events.restart, 1, "the bell restarts from the current value");

    const lateScope = scope(1);
    const late = runFunction(press, "flash", lateScope);
    late.call();
    assert.equal(late.read("pulseRiseDuration"), 0, "a full press goes straight to the fade");
    assert.equal(lateScope.events.restart, 1);

    const reducedScope = scope(0.6, true);
    const reduced = runFunction(press, "flash", reducedScope);
    reduced.call();
    assert.equal(reduced.read("level"), 0, "reduced motion ends the ring immediately");
    assert.equal(reducedScope.events.restart, 0, "reduced motion starts no animation");
});

test("there is no fixed hold before the fade and no pause animation anywhere in the feedback", () => {
    for (const [name, source] of [["press", press], ["halo", halo], ["app", app]]) {
        assert.doesNotMatch(source, /PauseAnimation/, `${name}: no fixed wait before hiding`);
    }
    assert.match(press, /NumberAnimation \{\s*\n\s*id: pressIn[\s\S]{0,220}?property: "level"[\s\S]{0,160}?to: 1/);
    assert.match(press, /NumberAnimation \{\s*\n\s*id: releaseOut[\s\S]{0,220}?property: "level"[\s\S]{0,160}?to: 0/);
    assert.match(press, /SequentialAnimation \{\s*\n\s*id: pulse[\s\S]{0,220}?property: "level"[\s\S]{0,140}?to: 1[\s\S]{0,380}?property: "level"[\s\S]{0,140}?to: 0/);
    assert.doesNotMatch(press, /\bTimer\b/, "press feedback never hides on a timer");
    assert.match(halo, /Behavior on trackLevel \{[\s\S]{0,120}?enabled: !Theme\.reduceMotion/);
});

test("press and release both animate from the current level so they can be interrupted", () => {
    const scope = level => {
        const s = {
            Theme: { reduceMotion: false },
            level,
            pressIn: { from: null, stopped: 0, restarted: 0, stop() { this.stopped++; }, restart() { this.restarted++; } },
            releaseOut: { from: null, stopped: 0, restarted: 0, stop() { this.stopped++; }, restart() { this.restarted++; } },
            pulse: { stopped: 0, stop() { this.stopped++; } }
        };
        s.stopMotion = () => {
            s.pressIn.stop();
            s.releaseOut.stop();
            s.pulse.stop();
        };
        return s;
    };
    const inScope = scope(0.5);
    const pressCall = runFunction(press, "press", inScope);
    pressCall.call();
    assert.equal(inScope.pressIn.from, 0.5, "a second press starts from mid-flight");
    assert.equal(inScope.pressIn.restarted, 1);
    assert.equal(inScope.pulse.stopped, 1, "the previous pulse is cancelled");

    const outScope = scope(0.62);
    const releaseCall = runFunction(press, "release", outScope);
    releaseCall.call();
    assert.equal(outScope.releaseOut.from, 0.62);
    assert.equal(outScope.releaseOut.restarted, 1);
    assert.equal(outScope.pressIn.stopped, 1);
});

test("slide cancel and drag drop the press on every target without flashing", () => {
    for (const [name, source] of [["app", app], ["launcher", launcher], ["trash", trash]]) {
        const pressed = source.match(/DockPressFeedback \{[\s\S]*?pressed: ([^\n]+)/);
        assert.ok(pressed, `${name}: pressed binding`);
        assert.match(pressed[1], /touchHandler\.pressed && !touchHandler\.moved/, `${name}: a cancelled slide hides the press`);
        assert.match(pressed[1], /mouseArea\.pressed/, `${name}: mouse presses use the same feedback`);
    }
    assert.match(app, /pressed: !!root\.appData && !root\.dragging && \(mouseArea\.pressed \|\| \(touchHandler\.pressed && !touchHandler\.moved\)\)/);
    // Holds open menus without a tap answer.
    const launcherHeld = launcher.slice(launcher.indexOf("if (held)"), launcher.indexOf("feedback.flash()"));
    assert.doesNotMatch(launcherHeld, /feedback\.flash/, "launcher hold must not flash the tap ring");
    const trashHeld = trash.slice(trash.indexOf("if (held)"), trash.indexOf("feedback.flash()"));
    assert.doesNotMatch(trashHeld, /feedback\.flash/, "trash hold must not flash the tap ring");
});

test("accepted activations flash the ring synchronously, before the action", () => {
    const clickBody = functionBody(app, "handleLeftClick");
    const flashAt = clickBody.indexOf("feedback.flash()");
    assert.ok(flashAt > 0, "the app handler flashes on an accepted tap");
    assert.ok(flashAt < clickBody.indexOf("switch (appData.type)"), "flash must not wait for the action");
    assert.doesNotMatch(clickBody.slice(0, flashAt), /Qt\.callLater|Timer|PauseAnimation/);

    const launcherHeldAt = launcher.slice(launcher.indexOf("if (held)"), launcher.indexOf("root.secondaryActivate()"));
    assert.ok(launcherHeldAt.length > 0, "launcher hold branch stays separate");
    const launcherActivate = launcher.slice(launcher.indexOf("DockTouchHandler {"), launcher.indexOf("onClicked"));
    assert.ok(launcherActivate.indexOf("feedback.flash()") < launcherActivate.indexOf("root.activate()"));
    const launcherClick = launcher.slice(launcher.indexOf("onClicked"), launcher.indexOf("readonly property real hoverAnimOffset"));
    assert.ok(launcherClick.indexOf("feedback.flash()") < launcherClick.indexOf("root.activate()"));

    const trashActivate = trash.slice(trash.indexOf("DockTouchHandler {"), trash.indexOf("onClicked"));
    assert.ok(trashActivate.indexOf("feedback.flash()") < trashActivate.indexOf("root.activate()"));
    const trashClick = trash.slice(trash.indexOf("onClicked"), trash.indexOf("Item {\n        anchors.fill: parent"));
    assert.ok(trashClick.indexOf("feedback.flash()") < trashClick.indexOf("TrashService.openTrash"));
});

test("the launcher origin keeps the icon size while the press dips the artwork", () => {
    const scope = {
        actualIconSize: 32,
        iconSlot: { width: 32, height: 32, scale: 1.25 },
        dockApps: {
            surfaceContext: {
                screen: { x: 10, y: 20, name: "eDP-1" },
                screenPoint: () => ({ x: 110, y: 220 })
            }
        }
    };
    const origin = runFunction(launcher, "launcherOrigin", scope);
    assert.deepEqual(JSON.parse(JSON.stringify(origin.call())), { x: 100, y: 200, size: 40, screen: "eDP-1" });

    // The press dip lives in a render transform, so iconSlot.scale stays the
    // hover factor and launcherOrigin() never sees the press.
    const slot = launcher.slice(launcher.indexOf("id: iconSlot"), launcher.indexOf("LauncherLogo {"));
    assert.match(slot, /scale: root\.hoverIconScale/);
    assert.doesNotMatch(slot, /scale:[^\n]*feedback\.pressScale/);
    assert.match(slot, /transform: Scale \{[\s\S]{0,180}?xScale: feedback\.pressScale/);
    assert.match(trash, /scale: root\.hoverIconScale[\s\S]{0,180}?xScale: feedback\.pressScale/);
    assert.match(app, /xScale: \(1 \+ 0\.07 \* root\.launchKick\) \* feedback\.pressScale/);
});

test("reduced motion drops the dip and the waiting loop keeps its steady ring", () => {
    const scaleExpr = propertyExpression(press, "pressScale");
    assert.equal(evalExpression(scaleExpr, { Theme: { reduceMotion: true }, dipLevel: 1 }), 1);
    assert.equal(evalExpression(scaleExpr, { Theme: { reduceMotion: false }, dipLevel: 1 }), 0.9);

    const shownExpr = propertyExpression(halo, "shownLevel");
    assert.equal(evalExpression(shownExpr, { level: 0, trackLevel: 0.35 }), 0.35);
    assert.equal(evalExpression(shownExpr, { level: 1, trackLevel: 0.35 }), 1);
    assert.equal(evalExpression(shownExpr, { level: 0, trackLevel: 0 }), 0);

    assert.match(app, /DockTapHalo \{[\s\S]{0,240}?waiting: root\.waitVisible/);
    assert.match(app, /readonly property bool waitVisible: launchWaiting && !dragging && width > 0/);
    assert.match(halo, /visible: shownLevel > 0\.001/);
});
