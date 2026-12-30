import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const generator = fileURLToPath(new URL("../scripts/niri-gestures-apply", import.meta.url));

function runGenerator(settings, { pretty = true } = {}) {
    const dir = mkdtempSync(join(tmpdir(), "dux-gestures-"));
    try {
        const config = join(dir, "touch-gestures.json");
        const output = join(dir, "gestures.kdl");
        writeFileSync(config, pretty ? JSON.stringify(settings, null, 4) : JSON.stringify(settings));
        writeFileSync(output, 'binds { Mod+O { spawn "keyboard"; }; }\n');
        execFileSync("sh", [generator, "--config", config, "--output", output], {
            env: { ...process.env, NIRI_GESTURE_BIN: "/usr/bin/niri-gesture" }
        });
        return readFileSync(output, "utf8");
    } finally {
        rmSync(dir, { recursive: true, force: true });
    }
}

for (const osdEnabled of [false, true]) {
    test(`generated gestures are fixed and preserve unrelated binds (OSD ${osdEnabled})`, () => {
        const kdl = runGenerator({
            enabled: true,
            osdEnabled,
            fingers: 4,
            tap: "toggle-overview",
            swipeMoreUp: "toggle-overview",
            swipeMoreDown: "",
            horizontalSwipe: false,
            edgeLeft: "move-column-left",
            edgeRight: "move-column-right",
            holdLeft: "close-window"
        });
        assert.match(kdl, /binds \{ Mod\+O/);
        assert.match(kdl, /fingers 3/);
        assert.match(kdl, /tap \{[^\n]*(maximize-column)/);
        assert.match(kdl, /tap-more \{[^\n]*(maximize-column)/);
        assert.match(kdl, /swipe-more-up \{[^\n]*(fullscreen-window)/);
        assert.match(kdl, /swipe-more-down \{[^\n]*(close-window)/);
        assert.match(kdl, /hold \{[\s\S]*left \{[^\n]*move-column-left[\s\S]*right \{[^\n]*move-column-right[\s\S]*up \{[^\n]*move-window-to-workspace-up[\s\S]*down \{[^\n]*move-window-to-workspace-down[\s\S]*\}/);
        assert.doesNotMatch(kdl, /toggle-overview/);
        assert.doesNotMatch(kdl, /touchscreen-corner-swipe/);
        assert.match(kdl, /touchscreen-edge-swipe \{[^}]*continuous-overview true/s);
        assert.match(kdl, /left \{[^\n]*(focus-column-left)/);
        assert.match(kdl, /right \{[^\n]*(focus-column-right)/);
        if (osdEnabled) {
            assert.match(kdl, /spawn-sh .*niri-gesture/);
        } else {
            assert.match(kdl, /tap \{ maximize-column; \}/);
        }
    });
}

test("corner swipe shortcuts emit touchscreen-corner-swipe block with expected commands", () => {
    const kdl = runGenerator({
        enabled: true,
        osdEnabled: false,
        cornerTopLeft: "mark-shot",
        cornerTopRight: "transfer-shelf",
        cornerBottomLeft: "virtual-keyboard",
        cornerBottomRight: "toggle-overview"
    });
    assert.match(kdl, /touchscreen-corner-swipe \{/);
    assert.match(kdl, /top-left \{ spawn "mark-shot"; \}/);
    assert.match(kdl, /top-right \{ spawn "dms" "ipc" "call" "transferShelf" "toggle"; \}/);
    assert.match(kdl, /bottom-left \{ spawn "dms" "ipc" "call" "virtualKeyboard" "toggle"; \}/);
    assert.match(kdl, /bottom-right \{ toggle-overview; \}/);
});

for (const pretty of [true, false]) {
    test(`fullscreen exemption whitelist emits entries (pretty=${pretty})`, () => {
        const kdl = runGenerator(
            {
                enabled: true,
                osdEnabled: false,
                fullscreenExemptApps: ["mpv", "com.bilibili.app"]
            },
            { pretty }
        );
        assert.match(kdl, /fullscreen-passthrough-exempt-app "mpv"/);
        assert.match(kdl, /fullscreen-passthrough-exempt-app "com\.bilibili\.app"/);
    });
}

test("disabled touch gestures write the fixed off switch", () => {
    const kdl = runGenerator({
        enabled: false,
        osdEnabled: true,
        fingers: 3,
        cornerTopLeft: "mark-shot",
        fullscreenExemptApps: ["mpv"]
    });
    assert.match(kdl, /touchscreen-swipe \{[^}]*off/s);
    assert.doesNotMatch(kdl, /fullscreen-window|maximize-column|touchscreen-corner-swipe/);
});
