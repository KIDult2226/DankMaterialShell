.pragma library

// AOSP Launcher3 issue #75 / QuickstepTransitionManager interpolators.
// Each segment is [x1, y1, x2, y2, endX, endY].
var EMPHASIZED = [
    [0.05, 0, 0.133333, 0.06, 0.166666, 0.4],
    [0.208333, 0.82, 0.25, 1, 1, 1]
];

var APP_OPEN_X = [
    [0.1217, 0.0462, 0.15, 0.4686, 0.1667, 0.66],
    [0.1834, 0.8878, 0.1667, 1, 1, 1]
];

function clamp01(v) {
    return Math.max(0, Math.min(1, v));
}

function bezier(s, p1, p2) {
    const u = 1 - s;
    return 3 * u * u * s * p1 + 3 * u * s * s * p2 + s * s * s;
}

function solveX(x, p1, p2) {
    let lo = 0;
    let hi = 1;
    for (let i = 0; i < 24; i++) {
        const mid = (lo + hi) / 2;
        if (bezier(mid, p1, p2) < x)
            lo = mid;
        else
            hi = mid;
    }
    return (lo + hi) / 2;
}

function pathValue(t, segments) {
    const x = clamp01(t);
    if (x <= 0)
        return 0;
    if (x >= 1)
        return 1;
    let startX = 0;
    let startY = 0;
    for (let i = 0; i < segments.length; i++) {
        const seg = segments[i];
        const endX = seg[4];
        const endY = seg[5];
        if (i !== segments.length - 1 && x > endX) {
            startX = endX;
            startY = endY;
            continue;
        }
        const spanX = endX - startX;
        const spanY = endY - startY;
        if (spanX <= 0)
            return endY;
        const local = Math.max(0, Math.min(1, (x - startX) / spanX));
        const s = solveX(local, (seg[0] - startX) / spanX, (seg[2] - startX) / spanX);
        const y = bezier(s, (seg[1] - startY) / spanY, (seg[3] - startY) / spanY);
        return startY + y * spanY;
    }
    return 1;
}

function emphasized(t) {
    return pathValue(t, EMPHASIZED);
}

function appOpenX(t) {
    return pathValue(t, APP_OPEN_X);
}

function decelerate15(t) {
    return 1 - Math.pow(1 - clamp01(t), 1.5);
}

// A small terminal bump for a non-zero DMS Bounce. It is exactly 1 when
// bounce is 0, and returns to 1 at t = 1 so the final rect never stays overshot.
function bounceScale(t, bounce) {
    if (!(bounce > 0))
        return 1;
    const u = clamp01((clamp01(t) - 0.65) / 0.35);
    return 1 + (bounce / 100) * 0.05 * Math.sin(Math.PI * u);
}
