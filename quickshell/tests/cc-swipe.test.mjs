import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const swipe = loadScript(new URL("../Modules/ControlCenter/utils/swipe.js", import.meta.url));
const windowMs = swipe.Scroll.velocitySampleWindowMs;
// Samples come from the library's own JS realm, so they are compared by value.
const plain = value => JSON.stringify(value);
const stride = 800;

// The sampling the pager used before the window was trimmed in place: a fresh array per point.
const rebuiltWindow = (samples, travel, now) => samples.filter(sample => now - sample.time < windowMs).concat({ x: travel, time: now });
const rebuiltVelocity = (samples, now) => {
    const recent = samples.filter(sample => now - sample.time < windowMs);
    if (recent.length < 2)
        return 0;
    const span = recent[recent.length - 1].time - recent[0].time;
    return span > 0 ? (recent[recent.length - 1].x - recent[0].x) / span * 1000 : 0;
};

// Deterministic jittery pointer trace: a 120 Hz finger with dropped and doubled frames.
function trace(seed, points) {
    let state = seed;
    const next = bound => {
        state = (state * 1103515245 + 12345) % 2147483648;
        return state % bound;
    };
    const out = [];
    let now = 3000;
    let x = 0;
    for (let i = 0; i < points; i++) {
        now += 1 + next(11);
        x += next(37) - 18;
        out.push({ x, now });
    }
    return out;
}

test("a pointer point trims the sample window in place", () => {
    for (const points of [trace(7, 260), trace(91, 40)]) {
        let kept = [];
        let reference = [];
        const first = kept;
        for (const point of points) {
            reference = rebuiltWindow(reference, point.x, point.now);
            kept = swipe.addSample(kept, point.x, point.now);
            assert.equal(kept, first, "the sample array is reused, not rebuilt");
            assert.equal(plain(kept), plain(reference), `window at ${point.now}`);
            assert.ok(kept.every(sample => point.now - sample.time < windowMs), `stale sample kept at ${point.now}`);
            assert.equal(plain(kept[kept.length - 1]), plain({ x: point.x, time: point.now }));
        }
    }
});

test("velocity reads the same window the sampler kept", () => {
    let samples = [];
    const points = trace(13, 200);
    for (const point of points) {
        samples = swipe.addSample(samples, point.x, point.now);
        assert.equal(swipe.velocity(samples, point.now), rebuiltVelocity(samples, point.now), `velocity at ${point.now}`);
        // A finger that rests for longer than the window has no velocity left.
        assert.equal(swipe.velocity(samples, point.now + windowMs), 0, `resting velocity at ${point.now}`);
    }
    assert.equal(swipe.velocity([], 100), 0);
    assert.equal(swipe.velocity([{ x: 5, time: 100 }], 120), 0, "one sample is not a velocity");
    assert.equal(swipe.velocity([{ x: 0, time: 100 }, { x: 40, time: 100 }], 120), 0, "a zero span is no speed");
});

test("a release settles on the page the gesture points at", () => {
    // currentIndex, count, travel, velocity, rightToLeft -> page
    const cases = [
        [1, 3, 12, 0, false, 1, "a short drag cancels"],
        [1, 3, -stride * 0.2, 0, false, 1, "exactly the distance threshold cancels"],
        [1, 3, -stride * 0.2 - 1, 0, false, 2, "past the threshold pages forward"],
        [1, 3, stride * 0.2 + 1, 0, false, 0, "the other way pages back"],
        [1, 3, stride * 0.2 + 1, 0, true, 2, "right to left reverses the travel"],
        [1, 3, 8, -900, false, 2, "a flick beats a short travel"],
        [1, 3, -8, 900, false, 0, "a flick back also beats the travel"],
        [0, 3, 400, 0, false, 0, "the first page has nowhere back to go"],
        [2, 3, -400, 0, false, 2, "the last page has nowhere on to go"],
        [0, 3, 8, 900, false, 0, "a flick back at the first page stays"],
        [0, 1, -400, 0, false, 0, "a single page never moves"]
    ];
    for (const [currentIndex, count, travel, velocity, isRtl, page, why] of cases)
        assert.equal(swipe.settlePage(currentIndex, count, travel, stride, velocity, isRtl, 500, 0.2), page, why);
});

test("overscroll is a rubber band that meets the page at both ends", () => {
    const rate = 1 / 3;
    assert.equal(swipe.overscrolled(0, 2, rate), 0);
    assert.equal(swipe.overscrolled(1.4, 2, rate), 1.4, "inside the pages the position is untouched");
    assert.equal(swipe.overscrolled(-90, 2, rate), -30);
    assert.equal(swipe.overscrolled(2.9, 2, rate), 2 + 0.9 * rate);
    assert.equal(swipe.overscrolled(30, 0, rate), 10, "a single page still rubber bands");
    assert.ok(swipe.overscrolled(2.4, 2, rate) > 2 && swipe.overscrolled(2.4, 2, rate) < 2.4, "past the end it lags the finger");
});
