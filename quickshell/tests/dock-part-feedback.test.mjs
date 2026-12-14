import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

// The dock widgets that open something bigger than a window (the drawer, the trash) need the
// same short-tap answer the app icons have: the press veil is gone by the time the finger lifts,
// so the release itself has to be visible and must not fire on a hold, a drag or a cancel.
const dock = name => readFileSync(new URL("../Modules/Dock/" + name, import.meta.url), "utf8");
const launcher = dock("DockLauncherButton.qml");
const trash = dock("DockTrashButton.qml");
const halo = dock("DockTapHalo.qml");
const handler = dock("DockTouchHandler.qml");
const host = readFileSync(new URL("../Modals/DLauncherV2/DLauncherV2ModalHost.qml", import.meta.url), "utf8");
const popout = readFileSync(new URL("../Services/PopoutService.qml", import.meta.url), "utf8");

function functionBody(source, name) {
    const start = source.indexOf("    function " + name + "(");
    assert.ok(start >= 0, `function ${name} not found`);
    return source.slice(start, source.indexOf("\n    }", start) + "\n    }".length);
}

function bindingExpression(source, name) {
    // The closing brace must sit at the same indentation as the declaration, so a
    // nested item's property cannot swallow the next block.
    const braced = source.match(new RegExp("^(\\s*)readonly property (?:real|bool|rect|int|string|var) " + name + ": \\{\\n([\\s\\S]*?)\\n\\1\\}", "m"));
    assert.ok(braced, `binding ${name} not found`);
    return braced[2];
}

function evalBinding(source, name, scope) {
    const body = bindingExpression(source, name);
    const context = vm.createContext({ Math, ...scope });
    return body.includes("return")
        ? vm.runInContext("(function(){" + body + "})()", context)
        : vm.runInContext("(" + body + ")", context);
}

function activateBlock(source) {
    const start = source.indexOf("DockTouchHandler {");
    assert.ok(start > 0, "touch handler missing");
    return source.slice(start, source.indexOf("onClicked", start));
}

test("a tap on the drawer or the trash answers on release, a hold does not", () => {
    for (const [name, source] of [["launcher", launcher], ["trash", trash]]) {
        const activate = activateBlock(source);
        assert.match(activate, /if \(held\)/, `${name}: the hold path must stay separate`);
        const heldBranch = activate.slice(activate.indexOf("if (held)"), activate.indexOf("tapHalo.flash()"));
        assert.doesNotMatch(heldBranch, /tapHalo\.flash/, `${name}: a hold must not flash a tap ring`);
        assert.match(activate, /tapHalo\.flash\(\)/, `${name}: the tap must flash`);
    }
});

test("the tap ring is the app icons' ring, held long enough to be drawn", () => {
    assert.match(halo, /required property real iconSize/);
    assert.match(halo, /width: iconSize \+ Theme\.spacingM/);
    assert.match(halo, /radius: width \/ 2/);
    assert.match(halo, /PauseAnimation \{\s*duration: Timing\.debounceShort/);
    assert.match(halo, /duration: Theme\.reduceMotion \? 0 : Timing\.debounceLong/);
    assert.match(halo, /function flash\(\)[\s\S]*?amount = 1;[\s\S]*?flashOut\.restart\(\)/);
});

test("the ring sits outside the pressed dip and every entry uses it", () => {
    // Declared on the visual container, not inside the scaled icon: a ring that shrank with the
    // dip would move the very point it is supposed to mark.
    assert.ok(launcher.indexOf("DockTapHalo {") < launcher.indexOf("transform: Translate"));
    assert.ok(trash.indexOf("DockTapHalo {") < trash.indexOf("transform: Translate"));
    assert.match(launcher, /DockTapHalo \{[\s\S]{0,120}?iconSize: root\.actualIconSize/);
    assert.match(trash, /DockTapHalo \{[\s\S]{0,120}?iconSize: root\.actualIconSize - 4/);
});

test("kept press feedback of f94335ad is untouched", () => {
    // The app icons were signed off as good; the widgets keep using the same layer + dip.
    for (const source of [launcher, trash]) {
        assert.match(source, /pressed: mouseArea\.pressed \|\| touchHandler\.pressed/);
        assert.match(source, /\* feedback\.pressScale/);
    }
});

test("a stale touch owner cannot silence the press; a live second finger can", () => {
    const body = functionBody(handler, "ownerBlocks");
    const blocks = (owner, touch) => {
        const context = vm.createContext({ strip: { touchOwner: owner }, touch });
        return vm.runInContext("(function(){" + body + "\nreturn ownerBlocks();})()", context);
    };
    const self = {};
    assert.equal(blocks(null, self), false, "a free strip must let the press through");
    assert.equal(blocks(self, self), false, "own ownership is not a reason to block");
    assert.equal(blocks({ pressed: false }, self), false, "a stale owner from a dead delegate must not block");
    assert.equal(blocks({ pressed: true }, self), true, "a live second finger keeps this one out");
    // The part buttons show ink from either device, without the cancel latch.
    for (const source of [launcher, trash])
        assert.match(source, /pressed: mouseArea\.pressed \|\| touchHandler\.pressed/);
});

test("the drawer travels the full distance from an external dock on every edge", () => {
    const fluid = loadScript(new URL("../Common/FluidGeometry.js", import.meta.url));
    const rect = (x, y, width, height) => ({ x, y, width, height });
    fluid.Qt = { rect };
    const target = rect(0, 0, 560, 420);
    const body = (start, value) => evalBinding(host, "fluidBody", {
        _fluidMotionActive: true, connectedFluidMotion: false, dockOriginActive: true,
        fluidCollapsedRect: start, fluidTarget: target, morph: { value },
        FluidGeometry: fluid, Theme: { fluidOvershootLimit: 8 }
    });
    for (const [x, y] of [[100, 600], [80, -125], [-165, 40], [710, 250]]) {
        const start = rect(x, y, 32, 32);
        assert.deepEqual(body(start, 0), start);
        assert.deepEqual(body(start, 0.5), rect(x / 2, y / 2, 296, 226));
        assert.deepEqual(body(start, 1), target);
        const bounce = body(start, 1.1);
        assert.ok(bounce.x >= -8 && bounce.y >= -8);
        assert.ok(bounce.x + bounce.width <= 568 && bounce.y + bounce.height <= 428);
    }
});

test("the dock hands over one origin per open and nothing else does", () => {
    assert.match(launcher, /PopoutService\.openDankLauncherV2FromDock\(launcherOrigin\(\)\)/);
    assert.match(launcher, /"x": point\.x - \(screen\.x \?\? 0\)/);
    assert.match(launcher, /"size": actualIconSize \* \(iconSlot\.scale \|\| 1\)/);
    // The dock must not be sent to the shared bar island: that is what made the
    // panel fly in from the top bar instead of the button.
    const dockEntry = popout.slice(popout.indexOf("function openDankLauncherV2FromDock"), popout.indexOf("function openDankLauncherV2("));
    assert.doesNotMatch(dockEntry, /_routeSharedLauncher|dankIslandRouter/);
    assert.match(dockEntry, /launcherOrigin = origin \?\? null/);
    // Keyboard and bar opens still clear it.
    assert.match(popout, /function openDankLauncherV2\([^)]*\) \{\s*\n        launcherOrigin = null;/);
    assert.match(popout, /function toggleDankLauncherV2\(triggerUsesOverlayLayer, origin = null\) \{\s*\n        launcherOrigin = origin;/);
    // The host only trusts an origin from its own output and only without reduced motion.
    assert.match(host, /dockOrigin\.screen === \(targetScreen\?\.name \?\? ""\)/);
    assert.match(host, /dockOriginActive: !!_dockOrigin && !connected .*&& !Theme\.reduceMotion/);
});

test("the drawer rect morph starts at the button square, not the bar edge", () => {
    const qt = { rect: (x, y, w, h) => ({ x, y, width: w, height: h }) };
    const at = ({ origin = true, fluid = true, size = 32 }) => evalBinding(host, "fluidCollapsedRect", {
        Math,
        Qt: qt,
        fluidTarget: { x: 0, y: 0, width: 560, height: 420 },
        _fluidMotionActive: fluid,
        dockOriginActive: origin,
        _dockOrigin: { size },
        dockPointX: 100,
        dockPointY: 980,
        fluidSide: "",
        Theme: { iconSize: 32, barHeight: 30 },
        FluidGeometry: { collapsed: () => qt.rect(0, 209, 560, 1) }
    });
    // A 32 px icon at the button centre.
    assert.deepEqual(at({}), { x: 84, y: 964, width: 32, height: 32 });
    // No dock origin (keyboard / bar): the old bar-height band, unchanged.
    assert.deepEqual(at({ origin: false }), { x: 0, y: 209, width: 560, height: 1 });
    // Not animating: already at the final rect.
    assert.deepEqual(at({ fluid: false }), { x: 0, y: 0, width: 560, height: 420 });
    // A tall panel clamps the square to the panel.
    assert.deepEqual(at({ size: 900 }), { x: -110, y: 770, width: 420, height: 420 });
});
test("the dock open draws the panel's own square on the first frame", () => {
    // chromeOpacity(0) is 0, so a faded chrome made the 32 px square invisible
    // and the first panel-coloured frame was already grown (measured 2.8 %).
    const fluid = readFileSync(new URL("../Common/FluidGeometry.js", import.meta.url), "utf8");
    assert.match(fluid.slice(fluid.indexOf("function chromeOpacity"), fluid.indexOf("function chromeOpacity") + 120), /progress \* 4/);
    // Background opaque for a dock open, content faded in with the growth.
    assert.match(host, /opacity: root\.dockOriginActive \? 1 : \(root\._fluidMotionActive \? FluidGeometry\.chromeOpacity\(morph\.value\)/);
    assert.match(host, /opacity: root\.dockOriginActive \? FluidGeometry\.chromeOpacity\(morph\.value\) : 1/);
});
