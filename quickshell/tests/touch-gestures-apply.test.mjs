import assert from "node:assert/strict";
import { execFileSync, spawnSync } from "node:child_process";
import { existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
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
    test(`fullscreen passthrough whitelist emits new directives (pretty=${pretty})`, () => {
        const kdl = runGenerator(
            {
                enabled: true,
                osdEnabled: false,
                fullscreenPassthroughApps: ["mpv", "com.bilibili.app"]
            },
            { pretty }
        );
        assert.match(kdl, /fullscreen-passthrough-app "mpv"/);
        assert.match(kdl, /fullscreen-passthrough-app "com\.bilibili\.app"/);
        assert.doesNotMatch(kdl, /fullscreen-passthrough-exempt-app/);
        assert.doesNotMatch(kdl, /fullscreenExemptApps/);
    });
}

test("disabled touch gestures write the fixed off switch", () => {
    const kdl = runGenerator({
        enabled: false,
        osdEnabled: true,
        fingers: 3,
        cornerTopLeft: "mark-shot",
        fullscreenPassthroughApps: ["mpv"]
    });
    assert.match(kdl, /touchscreen-swipe \{[^}]*off/s);
    assert.doesNotMatch(kdl, /fullscreen-passthrough-app/);
    assert.doesNotMatch(kdl, /fullscreen-window|maximize-column|touchscreen-corner-swipe/);
});

const edgeZone = kdl => (kdl.match(/touchscreen-edge-zone-width (\d+)/) ?? [])[1];

for (const width of [0, 1, 12, 48]) {
    test(`edge zone width ${width} is written while fixed bindings stay`, () => {
        const kdl = runGenerator({ enabled: true, osdEnabled: false, edgeZoneWidth: width, cornerTopLeft: "mark-shot" });
        assert.equal(edgeZone(kdl), String(width));
        assert.match(kdl, /touchscreen-edge-swipe {[^}]*continuous-overview true/s);
        assert.match(kdl, /left {[^\n]*(focus-column-left)/);
        assert.match(kdl, /right {[^\n]*(focus-column-right)/);
        assert.match(kdl, /touchscreen-corner-swipe \{/);
    });
}

test("missing and invalid edge zone widths fall back to historical default 12", () => {
    for (const settings of [
        { enabled: true, osdEnabled: false },
        { enabled: true, osdEnabled: false, edgeZoneWidth: -1 },
        { enabled: true, osdEnabled: false, edgeZoneWidth: 49 },
        { enabled: true, osdEnabled: false, edgeZoneWidth: 12.5 },
        { enabled: true, osdEnabled: false, edgeZoneWidth: "12" },
        { enabled: true, osdEnabled: false, edgeZoneWidth: null }
    ]) {
        assert.equal(edgeZone(runGenerator(settings)), "12", JSON.stringify(settings));
    }
});

test("disabled gestures reserve no hot zone", () => {
    const kdl = runGenerator({ enabled: false, osdEnabled: true, edgeZoneWidth: 48 });
    assert.equal(edgeZone(kdl), "0");
    assert.match(kdl, /touchscreen-swipe \{[^}]*off/s);
});

test("generated edge zone config validates with host niri when available", () => {
    const candidates = [process.env.NIRI_VALIDATE_BIN, "/home/kidult226/Y900/repos/niri/target/debug/niri", "/usr/bin/niri"].filter(Boolean);
    const niri = candidates.find(path => existsSync(path));
    if (!niri)
        return;
    const dir = mkdtempSync(join(tmpdir(), "dux-gestures-validate-"));
    try {
        const config = join(dir, "touch-gestures.json");
        const output = join(dir, "gestures.kdl");
        writeFileSync(config, JSON.stringify({
            enabled: true,
            osdEnabled: false,
            edgeZoneWidth: 48,
            cornerTopLeft: "mark-shot",
            fullscreenPassthroughApps: ["mpv"]
        }));
        execFileSync("sh", [generator, "--config", config, "--output", output], { env: { ...process.env, NIRI_GESTURE_BIN: "/usr/bin/niri-gesture" } });
        const probe = join(dir, "probe.kdl");
        writeFileSync(probe, 'gestures {\n    fullscreen-passthrough-app "probe"\n}\n');
        const supported = spawnSync(niri, ["validate", "-c", probe], { encoding: "utf8" }).status === 0;
        if (!supported)
            return;
        const result = spawnSync(niri, ["validate", "-c", output], { encoding: "utf8" });
        assert.equal(result.status, 0, result.stderr);
        assert.match(result.stderr + result.stdout, /config is valid/);
    } finally {
        rmSync(dir, { recursive: true, force: true });
    }
});
