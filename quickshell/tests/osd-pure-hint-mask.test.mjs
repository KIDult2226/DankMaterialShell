import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

const dosd = readFileSync(new URL("../Widgets/DOSD.qml", import.meta.url), "utf8");
const dosdSurface = readFileSync(new URL("../Widgets/DOSDSurface.qml", import.meta.url), "utf8");
const idleSurface = readFileSync(new URL("../Widgets/DIdleSurface.qml", import.meta.url), "utf8");
const labelOsd = readFileSync(new URL("../Modules/OSD/LabelOSD.qml", import.meta.url), "utf8");
const iconOsd = readFileSync(new URL("../Modules/OSD/IconOSD.qml", import.meta.url), "utf8");
const gestureOsd = readFileSync(new URL("../Modules/OSD/GestureOSD.qml", import.meta.url), "utf8");
const levelOsd = readFileSync(new URL("../Modules/OSD/LevelOSD.qml", import.meta.url), "utf8");
const breakWarningOsd = readFileSync(new URL("../Modules/OSD/BreakWarningOSD.qml", import.meta.url), "utf8");
const mediaPlaybackOsd = readFileSync(new URL("../Modules/OSD/MediaPlaybackOSD.qml", import.meta.url), "utf8");

const shadow = { id: "bgShadowLayer" };
const sheet = { id: "sheet" };

function maskItemFor(enableMouseInteraction, sheetItem = null) {
    const match = dosd.match(/readonly property Item maskItem:\s*([^\n]+)/);
    assert.ok(match, "DOSD.maskItem binding not found");
    const context = vm.createContext({
        root: { enableMouseInteraction },
        sheetLoader: { item: sheetItem },
        bgShadowLayer: shadow
    });
    return vm.runInContext("(function(){ return (" + match[1] + "); })()", context);
}

test("pure hint DOSD layers expose an empty input region instead of the shadow", () => {
    assert.equal(maskItemFor(false), null);
    assert.equal(maskItemFor(false, sheet), null);
    assert.match(dosd, /enableMouseInteraction:\s*false/);
});

test("interactive DOSD layers keep their content input region and sheet", () => {
    assert.equal(maskItemFor(true), shadow);
    assert.equal(maskItemFor(true, sheet), sheet);
});

test("DOSD surface forwards a null maskItem so DIdleSurface applies an empty region", () => {
    assert.match(dosdSurface, /maskItem:\s*activeHost\?\.maskItem\s*\?\?\s*null/);
    assert.match(idleSurface, /mask:\s*Region\s*\{[\s\S]*?item:\s*root\.active\s*\?\s*root\.maskItem\s*:\s*null/);
});

test("GestureOSD/LabelOSD/IconOSD stay non-interactive while slider and sheet OSDs remain interactive", () => {
    assert.match(labelOsd, /enableMouseInteraction:\s*false/);
    assert.match(iconOsd, /enableMouseInteraction:\s*false/);
    assert.doesNotMatch(gestureOsd, /enableMouseInteraction:\s*true/);
    assert.match(levelOsd, /enableMouseInteraction:\s*true/);
    assert.match(breakWarningOsd, /enableMouseInteraction:\s*true/);
    assert.match(mediaPlaybackOsd, /enableMouseInteraction:\s*true/);
});
