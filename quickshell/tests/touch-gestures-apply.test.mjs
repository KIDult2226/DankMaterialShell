import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const generator = fileURLToPath(new URL("../scripts/niri-gestures-apply", import.meta.url));

for (const osdEnabled of [false, true]) {
    test(`changing edge focus to viewport scrolling preserves other binds (OSD ${osdEnabled})`, t => {
        const dir = mkdtempSync(join(tmpdir(), "dux-gestures-"));
        t.after(() => rmSync(dir, { recursive: true, force: true }));
        const config = join(dir, "touch-gestures.json");
        const output = join(dir, "gestures.kdl");
        const apply = (edgeLeft, edgeRight) => {
            writeFileSync(config, JSON.stringify({ edgeLeft, edgeRight, osdEnabled }, null, 4));
            execFileSync("sh", [generator, "--config", config, "--output", output], {
                env: { ...process.env, NIRI_GESTURE_BIN: "/usr/bin/niri-gesture" }
            });
            return readFileSync(output, "utf8");
        };
        const bind = 'binds { Mod+O { spawn "keyboard"; }; }';
        writeFileSync(output, bind + "\n");
        apply("focus-column-left", "focus-column-right");
        const kdl = apply("scroll-column-left", "scroll-column-right");
        const edges = kdl.split("touchscreen-edge-swipe {")[1].split("\n    }")[0];
        assert.doesNotMatch(edges, /focus-column|move-column/);
        for (const side of ["left", "right"]) {
            const action = `scroll-column-${side}`;
            const line = edges.split("\n").find(x => x.trimStart().startsWith(`${side} {`));
            if (osdEnabled) {
                assert.match(line, /spawn-sh .*niri-gesture/);
                assert.ok(line.includes(`'${action}'`));
            } else {
                assert.equal(line.trim(), `${side} { ${action}; }`);
            }
        }
        assert.ok(kdl.includes(bind));
    });
}
