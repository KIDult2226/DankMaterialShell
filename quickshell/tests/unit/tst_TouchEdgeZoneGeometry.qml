import QtQuick
import QtTest
import "../../Common/TouchEdgeZoneGeometry.js" as ZoneGeometry

TestCase {
    name: "TouchEdgeZoneGeometry"

    function flags(overrides) {
        const base = { "edgeTop": false, "edgeBottom": false, "edgeLeft": false, "edgeRight": false, "cornerTopLeft": false, "cornerTopRight": false, "cornerBottomLeft": false, "cornerBottomRight": false };
        for (const key in overrides)
            base[key] = true;
        return base;
    }

    function sumArea(cells) {
        let total = 0;
        for (const cell of cells)
            total += cell.width * cell.height;
        return total;
    }

    function test_zeroWidthHasNoCells() {
        compare(ZoneGeometry.zoneCells(300, 200, 0, flags({"edgeLeft": true})).length, 0);
    }

    function test_fourEdgesCoverTheBorderOnce() {
        const cells = ZoneGeometry.zoneCells(300, 200, 24, flags({"edgeTop": true, "edgeBottom": true, "edgeLeft": true, "edgeRight": true}));
        compare(sumArea(cells), 300 * 200 - (300 - 48) * (200 - 48));
    }

    function test_cornerAndEdgeUnion() {
        compare(sumArea(ZoneGeometry.zoneCells(300, 200, 12, flags({"cornerTopLeft": true, "cornerBottomRight": true}))), 2 * 12 * 12);
        compare(sumArea(ZoneGeometry.zoneCells(300, 200, 12, flags({"edgeLeft": true, "cornerTopLeft": true}))), 12 * 200);
    }
}
