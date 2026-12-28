import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const read = path => readFileSync(new URL(path, import.meta.url), "utf8");
const genie = read("../Modals/DLauncherV2/LauncherGenie.qml");
const edgeFade = read("../Modals/DLauncherV2/LauncherEdgeFade.qml");
const resultsList = read("../Modals/DLauncherV2/ResultsList.qml");

test("launcher genie snapshots the panel at ~30 Hz instead of per-frame live redraw", () => {
    assert.match(genie, /snapshotIntervalMs:\s*33/);
    assert.match(genie, /live:\s*false/);
    assert.match(genie, /snapshot\.scheduleUpdate\(\)/);
    assert.match(genie, /running:\s*root\.live/);
    assert.match(genie, /onTriggered:\s*root\.scheduleSnapshot\(\)/);
});

test("launcher edge fade keeps the blur strip at half device resolution", () => {
    assert.match(edgeFade, /resolutionScale:\s*0\.5/);
    assert.match(edgeFade, /grid\.width \* root\.resolutionScale/);
    assert.match(edgeFade, /grid\.height \* root\.resolutionScale/);
    assert.match(edgeFade, /edge_blur\.frag\.qsb/);
});

test("launcher results use the low-cost edge fade locally", () => {
    assert.match(resultsList, /\bLauncherEdgeFade\s*\{/);
    assert.doesNotMatch(resultsList, /\bDEdgeFade\s*\{/);
});
