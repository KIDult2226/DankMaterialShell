import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const source = () => readFileSync(new URL("../Modules/BlurredWallpaperBackground.qml", import.meta.url), "utf8");

test("the blurred overview backdrop stays mapped while loading and repaints when overview reveals it", () => {
    const qml = source();
    assert.match(qml, /visible:\s*root\.revealsBackdrop/);
    assert.match(qml, /readonly property bool revealsBackdrop:\s*enabled && !surfaceBounce && \(!contentReady \|\| CompositorService\.inOverview\)/);
    assert.match(qml, /onRevealsBackdropChanged:\s*\{\s*if \(revealsBackdrop\)\s*invalidate\(\);/);
    assert.match(qml, /function invalidate\(\)\s*\{\s*backingWindow\?\.update\(\);/);
});
