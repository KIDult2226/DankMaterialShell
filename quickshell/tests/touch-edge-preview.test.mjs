import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

const read = relative => readFileSync(new URL("../" + relative, import.meta.url), "utf8");
const geometrySource = read("Common/TouchEdgeZoneGeometry.js").replace(/^\.pragma.*$/gm, "");
const ctx = vm.createContext({});
vm.runInContext(geometrySource + "\nObject.assign(globalThis, { zoneCells });", ctx);
const { zoneCells } = ctx;

const area = cells => cells.reduce((sum, cell) => sum + cell.width * cell.height, 0);
const flags = overrides => Object.assign({
    "edgeTop": false, "edgeBottom": false, "edgeLeft": false, "edgeRight": false,
    "cornerTopLeft": false, "cornerTopRight": false, "cornerBottomLeft": false, "cornerBottomRight": false
}, overrides);

test("edge zone preview cells skip zero width and cover the four edges once", () => {
    assert.equal(zoneCells(300, 200, 0, flags({ "edgeLeft": true, "edgeTop": true })).length, 0);
    const all = zoneCells(300, 200, 24, flags({ "edgeTop": true, "edgeBottom": true, "edgeLeft": true, "edgeRight": true }));
    assert.equal(area(all), 300 * 200 - (300 - 48) * (200 - 48));
    for (const cell of all) {
        assert.ok(cell.x >= 0 && cell.y >= 0 && cell.x + cell.width <= 300 && cell.y + cell.height <= 200);
        assert.ok(cell.width > 0 && cell.height > 0);
    }
});

test("edge zone preview cells merge bound corners with adjacent edges", () => {
    const leftRightBottom = zoneCells(300, 200, 12, flags({ "edgeLeft": true, "edgeRight": true, "edgeBottom": true }));
    assert.equal(area(leftRightBottom), 2 * 12 * 200 + 300 * 12 - 2 * 12 * 12);
    const corner = zoneCells(300, 200, 12, flags({ "cornerTopLeft": true, "cornerBottomRight": true }));
    assert.equal(area(corner), 2 * 12 * 12);
    const cornerAndEdge = zoneCells(300, 200, 12, flags({ "edgeLeft": true, "cornerTopLeft": true }));
    assert.equal(area(cornerAndEdge), 12 * 200);
});

test("settings page exposes the 0..48 px slider and a non-interactive preview loader", () => {
    const tab = read("Modules/Settings/TouchGesturesTab.qml");
    assert.match(tab, /text: "边缘热区宽度"/);
    assert.match(tab, /minimum: 0/);
    assert.match(tab, /maximum: 48/);
    assert.match(tab, /step: 1/);
    assert.match(tab, /unit: " px"/);
    assert.match(tab, /resetStore: root\.edgeZoneStore/);
    assert.match(tab, /resetKeys: \["edgeZoneWidth"\]/);
    assert.match(tab, /touchPreviewTop: TouchGestureService\.enabled/);
    assert.match(tab, /touchPreviewBottom: TouchGestureService\.enabled/);
    assert.match(tab, /touchPreviewLeft: TouchGestureService\.enabled/);
    assert.match(tab, /touchPreviewRight: TouchGestureService\.enabled/);
    assert.match(tab, /touchPreviewCornerTopLeft: TouchGestureService\.enabled && TouchGestureService\.cornerTopLeft !== ""/);
    assert.match(tab, /onSliderValueChanged: value => TouchGestureService\.setEdgeZoneWidth\(value, false\)/);
    assert.match(tab, /onSliderDragFinished: value => \{[\s\S]*TouchGestureService\.setEdgeZoneWidth\(value\);/);
    assert.match(tab, /active: root\._edgePreviewActive && root\.touchPreviewDrawable/);
    assert.match(tab, /sourceComponent: TouchEdgePreviewOverlay \{/);
    assert.match(tab, /interval: Timing\.settleLong/);
    assert.match(tab, /edgePreviewFade\.start\(\)/);
    assert.match(tab, /onTouchPreviewDrawableChanged:/);
    const overlay = read("Modules/Settings/TouchEdgePreviewOverlay.qml");
    assert.match(overlay, /WlrLayershell\.namespace: "dms:touch-edge-preview"/);
    assert.match(overlay, /WlrLayershell\.layer: WlrLayer\.Overlay/);
    assert.match(overlay, /WlrLayershell\.keyboardFocus: WlrKeyboardFocus\.None/);
    assert.match(overlay, /mask: Region \{\}/);
    assert.match(overlay, /zoneCells\(zoneLayer\.width, zoneLayer\.height, root\.zoneWidth\)/);
});
