import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

// The peek-strip pull and the bottom hot zone share one geometry, so the tests read the
// helpers straight from DockBody.qml: a mismatch there means the finger travels one
// distance while the dock moves another.
const dockBody = readFileSync(new URL("../Modules/Dock/DockBody.qml", import.meta.url), "utf8");
const niriService = readFileSync(new URL("../Services/NiriService.qml", import.meta.url), "utf8");

function functionBody(source, name) {
    const start = source.indexOf("    function " + name + "(");
    assert.ok(start >= 0, `function ${name} not found`);
    const end = source.indexOf("\n    }", start) + "\n    }".length;
    return source.slice(start, end);
}

// Evaluates a property binding's expression by name (single-line bindings only).
function bindingExpression(source, name) {
    const match = source.match(new RegExp("readonly property (?:real|bool) " + name + ": \\{\\n([\\s\\S]*?)\\n    \\}"));
    assert.ok(match, `binding ${name} not found`);
    return match[1];
}

function evalWith(body, scope) {
    const context = vm.createContext({ ...scope });
    return vm.runInContext("(function(){" + body + "})()", context);
}

function evalFunction(source, name, scope = {}) {
    const context = vm.createContext({ ...scope });
    return vm.runInContext("(" + functionBody(source, name) + ")", context);
}

test("peek pull offset travels exactly the retract distance", () => {
    const expression = bindingExpression(dockBody, "peekPullOffset");
    const offset = (progress, pulling = true) => {
        const dock = {
            peekPulling: pulling,
            peekPullProgress: progress,
            peekPullDistance: 60,
            config: { position: "bottom" }
        };
        return evalWith(expression, {
            dock,
            SettingsData: { Position: { Top: "top", Bottom: "bottom", Left: "left", Right: "right" } }
        });
    };

    // At full progress the dock sits at its laid-out position.
    assert.equal(offset(1), 0);
    // Halfway out, it is translated by half the retract distance.
    assert.equal(offset(0.5), 30);
    // At the start of the pull it is fully translated, i.e. still below the screen edge.
    assert.equal(offset(0), 60);
    // Not pulling: no offset at all, the slide spring owns the position.
    assert.equal(offset(0, false), 0);
});

test("commit threshold accepts a long pull or a quick flick, never a short slow one", () => {
    const finish = functionBody(dockBody, "finishPeekPull");
    assert.match(finish, /progress >= 0\.4/);
    assert.match(finish, /elapsedMs < 350 && progress > 0\.08/);
    // A cancel animates back instead of snapping, so a rejected pull still looks continuous.
    assert.match(finish, /peekPullCancelAnimation\.restart\(\)/);
});

test("pull progress is clamped so overshoot cannot translate past the dock", () => {
    assert.match(dockBody, /Math\.max\(0, Math\.min\(1, travel \/ Math\.max\(1, dock\.peekPullDistance\)\)\)/);
});

test("peek hot zone is registered only for an auto-hidden bottom dock", () => {
    const sync = functionBody(dockBody, "_syncPeekZone");
    assert.match(sync, /dock\.peekVisible && dock\.config\.position === SettingsData\.Position\.Bottom && dock\.effectiveAutoHide/);
    assert.match(sync, /NiriService\.setDockPeekZone\(screenName, dock\.peekX, dock\.peekX \+ dock\.peekWidth, active, dock\.peekHeight \+ dock\.pillHeightValue\)/);
});

test("bottom dock collapses to pill, hides pill in fullscreen, and hands touch to niri", () => {
    const dockQml = readFileSync(new URL("../Modules/Dock/Dock.qml", import.meta.url), "utf8");
    assert.match(dockQml, /resolvedConfig\.position === SettingsData\.Position\.Bottom/);
    assert.match(dockBody, /readonly property bool pillCollapsedMode:/);
    assert.match(dockBody, /readonly property bool peekVisible:[^\n]*!fullscreenOnScreen/);
    assert.match(dockBody, /hint === "fullscreen-overview-confirm"[\s\S]*dock\.fullscreenHintVisible = true;/);
    assert.match(dockBody, /function onDockRevealRequested\(/);
    assert.match(dockBody, /readonly property bool unionWithPeek:[^\n]*!dock\.isBottomDock/);
    assert.match(dockBody, /id: peekArea[\s\S]*enabled:\s*!dock\.isBottomDock/);
    assert.match(niriService, /case 'EdgeGestureHint':/);
    assert.match(niriService, /case 'DockRevealRequested':/);
    assert.match(niriService, /signal edgeGestureHintReceived\(/);
    assert.match(niriService, /signal dockRevealRequested\(/);
});

test("dock edge zones are one bottom zone per output and stay stable across updates", () => {
    const source = niriService;
    const fn = source.slice(
        source.indexOf("    function setDockPeekZone("),
        source.indexOf("    // Bottom-edge", source.indexOf("    function _rebuildDockEdgeZones("))
    );
    assert.match(fn, /"edge": "bottom"/);
    // Re-registering the same rectangle must not resend the request.
    assert.match(fn, /JSON\.stringify\(next\) === JSON\.stringify\(_dockPeekZones\)/);
    // Removing the zone is how a revealed or non-bottom dock releases the edge.
    assert.match(fn, /delete next\[output\]/);
    // Thick pills report their vertical extent so touches above the edge-zone width still count.
    assert.match(fn, /"height": pillHeight/);
    assert.match(fn, /entry\.height = zone\.height/);
    assert.match(dockBody, /dock\.peekHeight \+ dock\.pillHeightValue\)/);
});

test("edge gesture progress events drive the shared animation state", () => {
    const handler = functionBody(niriService, "handleEdgeGestureProgress");
    assert.match(handler, /phase !== "end"/);
    assert.match(handler, /Math\.max\(0, Math\.min\(1, data\.progress \?\? 0\)\)/);
    assert.match(handler, /edgeGestureUpdated\(\)/);
});

test("collapsed pill settings sliders and DockBody sizing follow config clamps", () => {
    const appearance = readFileSync(new URL("../Modules/Settings/DockAppearanceTab.qml", import.meta.url), "utf8");
    assert.match(appearance, /title: I18n\.tr\("Collapsed pill"/);
    assert.match(appearance, /readonly property real pillReserveValue: \{[\s\S]*?Number\(dock\.config\?\.pillHeight\)[\s\S]*?Math\.max\(2, Math\.min\(24, rawHeight\)\)[\s\S]*?return height \* 3;/);
    assert.match(appearance, /settingKey: "dockPillWidth"[\s\S]*?resetKeys: \["pillWidth"\][\s\S]*?minimum: 24[\s\S]*?maximum: 240[\s\S]*?step: 1[\s\S]*?unit: "px"[\s\S]*?dock\.setOption\("pillWidth", value\)/);
    assert.match(appearance, /settingKey: "dockPillHeight"[\s\S]*?resetKeys: \["pillHeight"\][\s\S]*?text: I18n\.tr\("Pill thickness"[\s\S]*?description: I18n\.tr\("Thickness also sets the margin below the pill to the screen and above it to app windows\.[\s\S]*?minimum: 2[\s\S]*?maximum: 24[\s\S]*?step: 1[\s\S]*?unit: "px"[\s\S]*?dock\.setOption\("pillHeight", value\)/);
    assert.doesNotMatch(appearance, /dockPillMargin/);
    assert.doesNotMatch(appearance, /dock\.setOption\("pillMargin"/);
    assert.doesNotMatch(appearance, /dock\.setOption\("pillReserveSpace"/);
    assert.doesNotMatch(appearance, /resetKeys: \["pillReserveSpace"\]/);
    assert.match(appearance, /SettingsRow \{[\s\S]*?settingKey: "dockPillReservedSpace"[\s\S]*?title: I18n\.tr\("Reserved space"[\s\S]*?subtitle: I18n\.tr\("Automatically reserved: 3 × thickness\.[\s\S]*?trailingBadge: pillReserveValue \+ " px"/);

    assert.match(dockBody, /readonly property real pillWidthValue: dock\._clampPillValue\(dock\.config\?\.pillWidth, 56, 24, 240\)/);
    assert.match(dockBody, /readonly property real pillHeightValue: dock\._clampPillValue\(dock\.config\?\.pillHeight, 3, 2, 24\)/);
    assert.match(dockBody, /readonly property real pillReserveSpaceValue: 3 \* dock\.pillHeightValue/);
    assert.doesNotMatch(dockBody, /pillMarginValue/);
    assert.doesNotMatch(dockBody, /dock\.config\?\.pillMargin/);
    assert.doesNotMatch(dockBody, /dock\.config\?\.pillReserveSpace/);
    assert.doesNotMatch(dockBody, /pillReserveSpaceValue: dock\._clampPillValue/);
    assert.match(dockBody, /readonly property real peekThickness: dock\.pillHeightValue/);
    assert.match(dockBody, /readonly property real peekLength: dock\.pillWidthValue/);
    assert.match(dockBody, /readonly property real peekX: isVertical \? \(dock\.config\.position === SettingsData\.Position\.Right \? width - peekThickness - dock\.pillHeightValue : dock\.pillHeightValue\) : Math\.round\(\(width - peekLength\) \/ 2\)/);
    assert.match(dockBody, /readonly property real peekY: isVertical \? Math\.round\(\(height - peekLength\) \/ 2\) : \(dock\.config\.position === SettingsData\.Position\.Top \? dock\.pillHeightValue : height - peekThickness - dock\.pillHeightValue\)/);
    assert.match(dockBody, /readonly property real peekWidth: isVertical \? peekThickness : peekLength/);
    assert.match(dockBody, /readonly property real peekHeight: isVertical \? peekLength : peekThickness/);
    for (const hook of ["onPeekVisibleChanged", "onPeekXChanged", "onPeekYChanged", "onPeekWidthChanged", "onPeekHeightChanged", "onPeekLengthChanged", "onPeekThicknessChanged", "onAutoHideChanged", "onEffectiveAutoHideChanged"])
        assert.match(dockBody, new RegExp(hook + ":"));
    const sync = functionBody(dockBody, "_syncPeekZone");
    assert.match(sync, /dock\.peekX, dock\.peekX \+ dock\.peekWidth/);

    const clamp = evalFunction(dockBody, "_clampPillValue");
    assert.equal(clamp(undefined, 56, 24, 240), 56);
    assert.equal(clamp("80", 56, 24, 240), 80);
    assert.equal(clamp(999, 56, 24, 240), 240);
    assert.equal(clamp(-5, 56, 24, 240), 24);
    assert.equal(clamp("bad", 3, 2, 24), 3);
});

test("pill reserve space uses the dock exclusive zone without stacking normal reservation", () => {
    const dockQml = readFileSync(new URL("../Modules/Dock/Dock.qml", import.meta.url), "utf8");
    assert.match(dockBody, /readonly property bool pillReserveActive: dock\.isBottomDock && dock\.effectiveAutoHide && !dock\.usesConnectedFrameChrome && !dock\.frameDockExclusionActive && dock\.pillReserveSpaceValue > 0/);
    assert.match(dockBody, /readonly property real pillReserveThickness: Theme\.px\(dock\.pillReserveSpaceValue, dock\._dpr\)/);
    assert.match(dockBody, /readonly property real dockReserveZone: dock\.pillReserveActive \? dock\.pillReserveThickness : dockGeometry\.reserveZone/);
    assert.match(dockBody, /readonly property bool shouldReserveDockSpace: dock\.pillReserveActive \|\| \(dock\.config\.enabled && !dock\.effectiveAutoHide && dockGeometry\.shouldReserveSpace\)/);
    assert.match(dockBody, /readonly property real surfaceExclusiveZone: \{[\s\S]*?if \(!dock\.shouldReserveDockSpace\)\s*return -1;[\s\S]*?if \(dock\.frameDockExclusionActive\)\s*return -1;[\s\S]*?return dock\.dockReserveZone;/);
    assert.match(dockQml, /exclusiveZone: manualPlacement \? -1 : body\.surfaceExclusiveZone/);
    assert.match(dockQml, /exclusionSize: \(dock\.manualPlacement \|\| body\.frameDockExclusionActive\) && body\.shouldReserveDockSpace \? body\.dockReserveZone : 0/);
});

test("DockPillGesture events are dispatched and clamped into the shell signal", () => {
    assert.match(niriService, /signal dockPillGesture\(string output, string kind, string phase, real progress\)/);
    assert.match(niriService, /case 'DockPillGesture':\s*handleDockPillGesture\(event\.DockPillGesture\);/);
    assert.match(niriService, /function handleDockPillGesture\(data\)/);
    const calls = [];
    const handler = evalFunction(niriService, "handleDockPillGesture", {
        dockPillGesture: (...args) => calls.push(args)
    });
    handler({ output: "eDP-1", kind: "hold", phase: "begin", progress: 0.5 });
    handler({ output: "eDP-1", kind: "up", phase: "update", progress: 2 });
    handler({ output: "eDP-1", kind: "left", phase: "end", progress: -1 });
    handler({ output: "eDP-1", kind: "right", phase: "cancel", progress: "bad" });
    handler(null);
    assert.deepEqual(calls, [
        ["eDP-1", "hold", "begin", 0.5],
        ["eDP-1", "up", "update", 1],
        ["eDP-1", "left", "end", 0],
        ["eDP-1", "right", "cancel", 0],
        ["", "", "update", 0]
    ]);
    assert.match(niriService, /case 'EdgeGestureHint':/);
    assert.match(niriService, /case 'DockRevealRequested':/);
    assert.match(niriService, /signal edgeGestureHintReceived\(/);
    assert.match(niriService, /signal dockRevealRequested\(/);
});

function pillGestureHarness(overrides = {}) {
    const dock = Object.assign({
        isBottomDock: true,
        _dockScreenName: "eDP-1",
        peekVisible: true,
        dockPillGestureActive: false,
        dockPillGestureKind: "",
        dockPillGesturePhase: "",
        dockPillGestureProgress: 0,
        pillHoldProgress: 0,
        pillUpProgress: 0,
        pillSideOffset: 0
    }, overrides);
    const context = vm.createContext({ dock });
    const reset = vm.runInContext("(" + functionBody(dockBody, "_resetDockPillGesture") + ")", context);
    const handle = vm.runInContext("(" + functionBody(dockBody, "_handleDockPillGesture") + ")", context);
    dock._resetDockPillGesture = reset;
    return { dock, handle, reset };
}

test("pill gesture state follows hold, up and side gestures and resets on end or cancel", () => {
    const { dock, handle } = pillGestureHarness();
    handle("eDP-1", "hold", "begin", 0.25);
    assert.deepEqual([dock.dockPillGestureActive, dock.dockPillGestureKind, dock.dockPillGesturePhase, dock.dockPillGestureProgress], [true, "hold", "begin", 0.25]);
    assert.deepEqual([dock.pillHoldProgress, dock.pillUpProgress, dock.pillSideOffset], [0.25, 0, 0]);
    handle("eDP-1", "hold", "update", 0.75);
    assert.equal(dock.pillHoldProgress, 0.75);

    handle("eDP-1", "up", "update", 0.6);
    assert.deepEqual([dock.dockPillGestureKind, dock.pillHoldProgress, dock.pillUpProgress, dock.pillSideOffset], ["up", 0, 0.6, 0]);

    handle("eDP-1", "left", "update", 0.5);
    assert.deepEqual([dock.dockPillGestureKind, dock.pillHoldProgress, dock.pillUpProgress, dock.pillSideOffset], ["left", 0, 0, -11]);
    handle("eDP-1", "right", "update", 2);
    assert.deepEqual([dock.dockPillGestureKind, dock.dockPillGestureProgress, dock.pillSideOffset], ["right", 1, 22]);
    handle("eDP-1", "left", "update", -1);
    assert.equal(dock.pillSideOffset, 0);

    handle("eDP-1", "left", "end", 0.5);
    assert.deepEqual([dock.dockPillGestureActive, dock.dockPillGestureKind, dock.dockPillGesturePhase, dock.dockPillGestureProgress, dock.pillHoldProgress, dock.pillUpProgress, dock.pillSideOffset], [false, "", "", 0, 0, 0, 0]);
    handle("eDP-1", "hold", "update", 0.5);
    handle("eDP-1", "hold", "cancel", 0.5);
    assert.equal(dock.dockPillGestureActive, false);
    handle("eDP-1", "hold", "update", 0.5);
    handle("eDP-1", "unknown", "update", 0.5);
    assert.equal(dock.dockPillGestureActive, false);
});

test("pill gesture ignores non-bottom docks and mismatched outputs and resets when the pill hides", () => {
    const side = pillGestureHarness({ isBottomDock: false, peekPulling: true, pillHoldProgress: 0.3 });
    side.handle("eDP-1", "hold", "update", 0.5);
    assert.equal(side.dock.dockPillGestureActive, false);
    assert.equal(side.dock.pillHoldProgress, 0.3);
    assert.equal(side.dock.peekPulling, true);
    const other = pillGestureHarness();
    other.handle("HDMI-A-1", "hold", "update", 0.5);
    assert.equal(other.dock.dockPillGestureActive, false);
    assert.equal(other.dock.pillHoldProgress, 0);
    const hidden = pillGestureHarness();
    hidden.handle("eDP-1", "hold", "update", 0.5);
    assert.equal(hidden.dock.dockPillGestureActive, true);
    hidden.dock.peekVisible = false;
    hidden.handle("eDP-1", "hold", "update", 0.5);
    assert.deepEqual([hidden.dock.dockPillGestureActive, hidden.dock.pillHoldProgress], [false, 0]);
    // Non-bottom docks keep their local pull path.
    assert.match(dockBody, /id: peekArea[\s\S]*?enabled:\s*!dock\.isBottomDock/);
    assert.match(dockBody, /function beginPeekPull\(\)/);
    assert.match(dockBody, /function finishPeekPull\(progress, elapsedMs\)/);
});

test("pill gesture resets on reveal, overview, fullscreen, peek visibility and DockRevealRequested", () => {
    assert.match(dockBody, /onRevealChanged: \{[\s\S]*?if \(reveal\)\s*dock\._resetDockPillGesture\(\)/);
    assert.match(dockBody, /onOverviewRevealChanged: \{[\s\S]*?if \(overviewReveal\)\s*dock\._resetDockPillGesture\(\)/);
    assert.match(dockBody, /onFullscreenOnScreenChanged: \{[\s\S]*?if \(!fullscreenOnScreen\)\s*dock\.fullscreenHintVisible = false;[\s\S]*?dock\._resetDockPillGesture\(\)/);
    assert.match(dockBody, /onPeekVisibleChanged: \{[\s\S]*?if \(!peekVisible\)\s*dock\._resetDockPillGesture\(\)/);
    assert.match(dockBody, /onEffectiveAutoHideChanged: \{[\s\S]*?dock\._resetDockPillGesture\(\)/);
    assert.match(dockBody, /onConfigChanged: \{[\s\S]*?dock\._resetDockPillGesture\(\)/);
    const reveal = functionBody(dockBody, "onDockRevealRequested");
    assert.match(reveal, /dock\._resetDockPillGesture\(\)/);
    assert.match(reveal, /dock\.holdTouchReveal\(\)/);
    assert.match(reveal, /dock\.releaseTouchReveal\(4000\)/);
    const reset = functionBody(dockBody, "_resetDockPillGesture");
    assert.doesNotMatch(reset, /touchReveal|peekPulling|slideYSpring/);
    assert.match(dockBody, /id: slideYSpring/);
});

test("pill gestures animate the pill with reduced-motion guards and keep fullscreen hints isolated", () => {
    const pillStart = dockBody.indexOf("id: peekPill");
    const pillEnd = dockBody.indexOf("id: editScrim", pillStart);
    const pill = dockBody.slice(pillStart, pillEnd);
    assert.match(pill, /opacity: .*dock\.pillGestureOpacity/);
    assert.match(pill, /transform: \[[\s\S]*?Translate \{[\s\S]*?x: dock\.pillSideOffset[\s\S]*?y: -dock\.pillLift[\s\S]*?Scale \{[\s\S]*?xScale: dock\.pillScaleX[\s\S]*?yScale: dock\.pillScaleY[\s\S]*?\]/);
    assert.doesNotMatch(pill, /Rotation\s*\{|angle:/);
    assert.doesNotMatch(dockBody, /pillSideTilt/);
    assert.match(pill, /id: peekPillGlow/);
    assert.match(pill, /id: peekPillFill/);
    assert.match(pill, /duration: Theme\.reduceMotion \? 0 :/);

    assert.match(dockBody, /readonly property real pillHoldScale: Theme\.reduceMotion \? 1 : 1 \+ 0\.65 \* dock\.pillHoldProgress/);
    assert.match(dockBody, /readonly property real pillScaleX: Theme\.reduceMotion \? 1 : dock\.pillHoldScale \* \(1 \+ 0\.55 \* dock\.pillUpProgress\)/);
    assert.match(dockBody, /readonly property real pillScaleY: Theme\.reduceMotion \? 1 : dock\.pillHoldScale \* \(1 - 0\.2 \* dock\.pillUpProgress\)/);
    assert.match(dockBody, /readonly property real pillLift: Theme\.reduceMotion \? 0 : 18 \* dock\.pillUpProgress/);
    assert.match(dockBody, /readonly property real pillGestureOpacity: Theme\.reduceMotion \? 1 : Math\.max\(0, 1 - dock\.pillUpProgress\)/);
    for (const prop of ["pillHoldProgress", "pillUpProgress", "pillSideOffset"])
        assert.match(dockBody, new RegExp("Behavior on " + prop + "[\\s\\S]*?enabled: !Theme\\.reduceMotion"));
    assert.match(dockBody, /easing\.type: dock\.dockPillGestureActive \? Easing\.OutCubic : Easing\.OutBack/);
    assert.doesNotMatch(functionBody(dockBody, "_handleDockPillGesture"), /Workspace|Dux|switch|focusWindow/i);

    const gesture = functionBody(dockBody, "_handleDockPillGesture");
    assert.doesNotMatch(gesture, /fullscreenHintVisible/);
    assert.doesNotMatch(functionBody(dockBody, "_resetDockPillGesture"), /fullscreenHintVisible/);
    assert.match(dockBody, /function onEdgeGestureHintReceived\(output, zone, hint\) \{[\s\S]*?if \(hint === "fullscreen-overview-confirm"\) \{\s*dock\.fullscreenHintVisible = true;\s*fullscreenHintTimer\.restart\(\);/);
});

test("collapsed pill settings terms are translated in both Chinese locales", () => {
    const terms = [
        "Collapsed pill",
        "Pill width",
        "Pill thickness",
        "Reserved space",
        "Thickness also sets the margin below the pill to the screen and above it to app windows.",
        "Automatically reserved: 3 × thickness."
    ];
    for (const locale of ["zh_CN", "zh_TW"]) {
        const table = JSON.parse(readFileSync(new URL("../translations/poexports/" + locale + ".json", import.meta.url), "utf8"));
        for (const term of terms) {
            const translation = table[term]?.[term] ?? "";
            assert.ok(translation.length > 0, locale + " missing translation for " + term);
            assert.notEqual(translation, term, locale + " left " + term + " untranslated");
        }
        assert.match(table["Collapsed pill"]["Collapsed pill"], /小白條|小白条/);
        assert.match(table["Pill width"]["Pill width"], /小白條|小白条/);
        assert.match(table["Pill thickness"]["Pill thickness"], /小白條|小白条/);
        assert.match(table["Reserved space"]["Reserved space"], /預留空間|预留空间/);
        assert.match(table["Thickness also sets the margin below the pill to the screen and above it to app windows."]["Thickness also sets the margin below the pill to the screen and above it to app windows."], /螢幕|屏幕/);
        assert.match(table["Automatically reserved: 3 × thickness."]["Automatically reserved: 3 × thickness."], /自動預留|自动预留/);
    }
});
