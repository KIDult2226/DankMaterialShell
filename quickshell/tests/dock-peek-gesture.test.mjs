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
    assert.match(sync, /NiriService\.setDockPeekZone\(screenName, dock\.peekX, dock\.peekX \+ dock\.peekWidth, active\)/);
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
});

test("edge gesture progress events drive the shared animation state", () => {
    const handler = functionBody(niriService, "handleEdgeGestureProgress");
    assert.match(handler, /phase !== "end"/);
    assert.match(handler, /Math\.max\(0, Math\.min\(1, data\.progress \?\? 0\)\)/);
    assert.match(handler, /edgeGestureUpdated\(\)/);
});
