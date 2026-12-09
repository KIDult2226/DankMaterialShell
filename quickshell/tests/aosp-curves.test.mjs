import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const Aosp = loadScript(new URL("../Common/AospCurves.js", import.meta.url));

test("AOSP paths start and end exactly on their endpoints", () => {
    for (const fn of [Aosp.emphasized, Aosp.appOpenX]) {
        assert.equal(fn(0), 0);
        assert.equal(fn(1), 1);
    }
});

test("X and Y use separate curves", () => {
    assert.ok(Math.abs(Aosp.appOpenX(0.5) - Aosp.emphasized(0.5)) > 1e-6);
});

test("AOSP two-segment curves stay continuous across segment 0 -> 1", () => {
    assert.ok(Math.abs(Aosp.emphasized(0.166666) - 0.4) < 1e-3);
    assert.ok(Math.abs(Aosp.emphasized(0.17) - 0.4) < 0.05);
    assert.ok(Aosp.emphasized(0.17) >= Aosp.emphasized(0.166666));
    assert.ok(Math.abs(Aosp.appOpenX(0.1667) - 0.66) < 1e-3);
    assert.ok(Math.abs(Aosp.appOpenX(0.17) - 0.66) < 0.05);
    assert.ok(Aosp.appOpenX(0.17) >= Aosp.appOpenX(0.1667));
});

test("bounce is exactly zero at bounce=0 and settles back at t=1", () => {
    assert.equal(Aosp.bounceScale(0.85, 0), 1);
    assert.ok(Aosp.bounceScale(0.85, 20) > 1);
    assert.equal(Aosp.bounceScale(1, 20), 1);
});

test("decelerate15 reaches one at the end", () => {
    assert.equal(Aosp.decelerate15(0), 0);
    assert.equal(Aosp.decelerate15(1), 1);
    assert.ok(Aosp.decelerate15(0.5) > 0.5);
});
