import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

// The compositor-drawn titlebar block is written into dms/layout.kdl from the Matugen palette.
// These tests read the generator straight out of NiriService.qml so a typo in a key or an
// malformed color fails here instead of silently invalidating the whole niri config.
const niriService = readFileSync(new URL("../Services/NiriService.qml", import.meta.url), "utf8");

function functionBody(source, name) {
    const start = source.indexOf("    function " + name + "(");
    assert.ok(start >= 0, `function ${name} not found`);
    const end = source.indexOf("\n    }", start) + "\n    }".length;
    return source.slice(start, end);
}

const color = (r, g, b) => ({ r, g, b });

const theme = {
    surfaceContainer: color(0.1176, 0.1098, 0.1216),
    surface: color(0.0784, 0.0745, 0.0863),
    errorContainer: color(0.549, 0.1647, 0.1176),
    outline: color(0.58, 0.556, 0.6),
    onSurface: color(0.902, 0.882, 0.898),
    onSurfaceVariant: color(0.69, 0.67, 0.72),
    primary: color(0.815, 0.737, 1),
    error: color(1, 0.705, 0.67)
};

function lines() {
    const body = functionBody(niriService, "ssdTitlebarLines");
    const context = vm.createContext({ Theme: theme });
    const code = "(function(){" + body + "\nreturn ssdTitlebarLines();\n})()";
    return vm.runInContext(code, context);
}

test("block is emitted as a layout child with the four controls", () => {
    const block = lines();
    assert.equal(block[0], "    ssd-titlebar {");
    assert.equal(block[block.length - 1], "    }");
    assert.ok(block.includes('        buttons "minimize,maximize,snap,close"'));
    assert.ok(block.includes("        height 32"));
    assert.ok(block.includes('        title-alignment "left"'));
});

test("every color is a #rrggbbaa literal with the intended alpha", () => {
    const block = lines();
    const colors = {};
    for (const line of block) {
        const match = line.match(/^\s+([a-z-]+) "(#[0-9a-f]{8})"$/);
        if (match)
            colors[match[1]] = match[2];
    }

    const hex = (r, g, b) => "#" + [r, g, b].map(v => Math.round(v * 255).toString(16).padStart(2, "0")).join("");
    assert.equal(colors["active-background"], hex(0.1176, 0.1098, 0.1216) + "d1");
    assert.equal(colors["inactive-background"], hex(0.0784, 0.0745, 0.0863) + "9e");
    assert.equal(colors["urgent-background"], hex(0.549, 0.1647, 0.1176) + "d9");
    assert.equal(colors["active-text"], hex(0.902, 0.882, 0.898) + "ff");
    assert.equal(colors["primary"], hex(0.815, 0.737, 1) + "ff");
    assert.equal(colors["danger"], hex(1, 0.705, 0.67) + "ff");
    assert.equal(colors["hover"], hex(0.902, 0.882, 0.898) + "1a");
    assert.equal(colors["pressed"], hex(0.902, 0.882, 0.898) + "2e");
});

test("generation is gated on the compositor accepting the block", () => {
    // Older niri builds reject unknown layout children, which would invalidate the whole
    // generated file; the block must only be written to a build that advertises support.
    assert.match(
        niriService,
        /if \(supports\("ssd-titlebar"\)\)\s*\n\s*layoutLines\.push\("", \.\.\.ssdTitlebarLines\(\)\);/
    );
    assert.match(niriService, /function onMatugenCompleted\(\)[\s\S]*?supports\("ssd-titlebar"\)/);
});

test("known CSD-free apps get an automatic SSD window rule", () => {
    assert.match(niriService, /ssdNoCsdApps:\s*\["kitty"\]/);
    assert.match(niriService, /ssdNoCsdWindowRuleLines/);
    assert.match(niriService, /match app-id="\^\(\$\{ssdNoCsdApps\.join\("\|"\)\}\)\$"/);
    assert.match(niriService, /supports\("rule-ssd-titlebar"\)/);
});
