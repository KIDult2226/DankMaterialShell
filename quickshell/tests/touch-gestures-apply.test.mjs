import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const generator = fileURLToPath(new URL("../scripts/niri-gestures-apply", import.meta.url));

function runGenerator(settings) {
    const dir = mkdtempSync(join(tmpdir(), "dux-gestures-"));
    try {
        const config = join(dir, "touch-gestures.json");
        const output = join(dir, "gestures.kdl");
        writeFileSync(config, JSON.stringify(settings, null, 4));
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
        assert.doesNotMatch(kdl, /toggle-overview|move-column-left|move-column-right|hold/);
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

test("disabled touch gestures write the fixed off switch", () => {
    const kdl = runGenerator({ enabled: false, osdEnabled: true, fingers: 3 });
    assert.match(kdl, /touchscreen-swipe \{[^}]*off/s);
    assert.doesNotMatch(kdl, /fullscreen-window|maximize-column/);
});
