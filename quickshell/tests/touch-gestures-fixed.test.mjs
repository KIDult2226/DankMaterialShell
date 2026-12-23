import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";

const tab = readFileSync(new URL("../Modules/Settings/TouchGesturesTab.qml", import.meta.url), "utf8");
const demo = readFileSync(new URL("../Modules/Settings/TouchGestureDemo.qml", import.meta.url), "utf8");

test("touch gesture settings are a fixed illustrated guide, not action editors", () => {
    assert.doesNotMatch(tab, /SettingsDropdownRow/);
    assert.doesNotMatch(tab, /TouchGestureService\.setAction|setFingers|setHorizontalSwipe|setEdgeBottomContinuous/);
    assert.match(tab, /TouchGestureDemo/);
    assert.match(tab, /三指左右滑动/);
    assert.match(tab, /三指上下滑动/);
    assert.match(tab, /四指左右滑动/);
    assert.match(tab, /四指上滑/);
    assert.match(tab, /四指下滑/);
    assert.match(tab, /四指轻点/);
    assert.match(tab, /四指双击/);
    assert.match(tab, /四指 \/ 五指向内收拢/);
    assert.match(tab, /左右边缘单指滑动/);
    assert.match(tab, /底部边缘上滑/);
    assert.match(tab, /顶部边缘下滑/);
    // Animated illustration has one progress driver and a click-to-replay surface.
    assert.match(demo, /SequentialAnimation/);
    assert.match(demo, /function replay\(\)/);
    assert.match(demo, /MouseArea/);
});
