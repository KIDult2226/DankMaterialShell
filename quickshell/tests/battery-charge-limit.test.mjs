import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const chargeLimit = loadScript(new URL("../Common/BatteryChargeLimit.js", import.meta.url));

test("only the exact TB522FU board id selects the dedicated Y900 backend", () => {
    assert.equal(chargeLimit.backendFor("linux", 0, "lenovo-tb522fu\n"), "y900");
    assert.equal(chargeLimit.backendFor("linux", 0, "other-board\n"), "sysfs");
    assert.equal(chargeLimit.backendFor("linux", 2, ""), "sysfs");
    assert.equal(chargeLimit.backendFor("linux", 1, "lenovo-tb522fu\n"), "unknown");
    assert.equal(chargeLimit.backendFor("linux", 0, "lenovo-tb522fu\n", 1), "unknown");
    assert.equal(chargeLimit.backendFor("linux", 0, "lenovo-tb522fu\n", 0), "y900");
    assert.equal(chargeLimit.backendFor("freebsd", 0, "lenovo-tb522fu\n"), "unsupported");
});

test("the board probe accepts both Y900 markers and keeps other systems on sysfs", () => {
    const dir = mkdtempSync(join(tmpdir(), "dms-charge-limit-"));
    try {
        const probe = chargeLimit.boardProbeCommand();
        const scriptFor = (boardMarker, archMarker) => probe[2]
            .split("/etc/tb522fu/board").join(boardMarker)
            .split("/etc/y900-arch-root").join(archMarker);
        const run = (boardContent, archContent) => {
            const boardMarker = join(dir, "board");
            const archMarker = join(dir, "arch-root");
            if (boardContent === null)
                rmSync(boardMarker, { force: true });
            else
                writeFileSync(boardMarker, boardContent);
            if (archContent === null)
                rmSync(archMarker, { force: true });
            else
                writeFileSync(archMarker, archContent);
            const result = spawnSync("sh", ["-c", scriptFor(boardMarker, archMarker)], { encoding: "utf8" });
            return { status: result.status, output: result.stdout };
        };

        assert.deepEqual(run("lenovo-tb522fu\n", null), { status: 0, output: "lenovo-tb522fu\n" });
        assert.deepEqual(run(null, "board=lenovo-tb522fu\nroot=arch\n"), { status: 0, output: "lenovo-tb522fu\n" });
        assert.deepEqual(run("other-board\n", "board=lenovo-tb522fu\n"), { status: 0, output: "lenovo-tb522fu\n" });
        assert.deepEqual(run("other-board\n", null), { status: 2, output: "" });
        assert.deepEqual(run(null, "board=other\n"), { status: 2, output: "" });
        assert.deepEqual(run(null, null), { status: 2, output: "" });
    } finally {
        rmSync(dir, { recursive: true, force: true });
    }
});

test("Y900 commands use the fixed helper and accept only integer limits from 50 through 100", () => {
    assert.deepEqual(Array.from(chargeLimit.y900GetCommand()), ["/usr/local/libexec/y900-charge-limit", "get"]);
    assert.deepEqual(Array.from(chargeLimit.y900SetCommand(50)), ["pkexec", "/usr/local/libexec/y900-charge-limit", "set", "50"]);
    assert.deepEqual(Array.from(chargeLimit.y900SetCommand(100)), ["pkexec", "/usr/local/libexec/y900-charge-limit", "set", "100"]);
    for (const invalid of [49, 101, 80.5, "80; id", NaN])
        assert.equal(chargeLimit.y900SetCommand(invalid), null);
});

test("Y900 get accepts only one newline-terminated decimal applied value in range", () => {
    assert.equal(chargeLimit.parseAppliedLimit("50\n"), 50);
    assert.equal(chargeLimit.parseAppliedLimit("100\n"), 100);
    for (const invalid of ["49\n", "101\n", "80", "80\nextra\n", "80.0\n", "\n"])
        assert.equal(chargeLimit.parseAppliedLimit(invalid), null);
    assert.equal(chargeLimit.readResult(1, "80\n").status, "unavailable");
    assert.equal(chargeLimit.readResult(0, "80\n").limit, 80);
    assert.equal(chargeLimit.readResult(0, "80\n", 1).status, "unavailable");
    assert.equal(chargeLimit.readResult(0, "80\n", 1).reason, "crashed");
    assert.equal(chargeLimit.readResult(0, "80\n", 0).status, "configured");
});

test("Y900 Apply separates pending, cancellation, missing helper, crash and timeout", () => {
    assert.equal(chargeLimit.applyOutcome(0, 0, false), "ready");
    assert.equal(chargeLimit.applyOutcome(3, 0, false), "pending");
    assert.equal(chargeLimit.applyOutcome(65, 0, false), "denied");
    assert.equal(chargeLimit.applyOutcome(126, 0, false), "cancelled");
    assert.equal(chargeLimit.applyOutcome(127, 0, false), "missing");
    assert.equal(chargeLimit.applyOutcome(1, 0, false), "failed");
    assert.equal(chargeLimit.applyOutcome(0, 1, false), "crashed");
    assert.equal(chargeLimit.applyOutcome(0, 0, true), "timeout");
    assert.equal(chargeLimit.applyOutcome(3, 0, true), "timeout");
});

test("Y900 Apply needs a configured backend and no process in flight, never a sysfs fallback", () => {
    assert.equal(chargeLimit.canApply("y900", "configured", false), true);
    assert.equal(chargeLimit.canApply("y900", "configured", false, true), false);
    assert.equal(chargeLimit.canApply("y900", "unavailable", true), false);
    assert.equal(chargeLimit.canApply("y900", "invalid", true), false);
    assert.equal(chargeLimit.canApply("sysfs", "unavailable", true), true);
    assert.equal(chargeLimit.canApply("sysfs", "unavailable", true, true), false);
    assert.equal(chargeLimit.canApply("sysfs", "configured", false), false);
});
