import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";

const tab = readFileSync(new URL("../Modules/Settings/TouchGesturesTab.qml", import.meta.url), "utf8");
const demo = readFileSync(new URL("../Modules/Settings/TouchGestureDemo.qml", import.meta.url), "utf8");

test("touch gesture settings keep core gestures fixed while exposing corner selectors and exemption whitelist", () => {
    assert.doesNotMatch(tab, /TouchGestureService\.setAction|setFingers|setHorizontalSwipe|setEdgeBottomContinuous/);

    // Configurable 4-corner diagonal shortcuts.
    assert.match(tab, /cornerTopLeft/);
    assert.match(tab, /cornerTopRight/);
    assert.match(tab, /cornerBottomLeft/);
    assert.match(tab, /cornerBottomRight/);
    assert.match(tab, /TouchGestureService\.setCornerAction/);

    // Fullscreen multi-finger passthrough exemption whitelist backed by DListView.
    assert.match(tab, /DesktopEntries\.applications/);
    assert.match(tab, /TouchGestureService\.setFullscreenExempt/);
    assert.match(tab, /DListView/);

    // Responsive multi-column grid layout.
    assert.match(tab, /columns:\s*width\s*>=\s*540\s*\?\s*2\s*:\s*1/);

    // Desktop multi-finger gestures.
    assert.match(tab, /TouchGestureDemo/);
    assert.match(tab, /三指左右滑动/);
    assert.match(tab, /三指上下滑动/);
    assert.match(tab, /三指停顿后滑动/);
    assert.match(tab, /三指捏合/);
    assert.match(tab, /四指左右滑动/);
    assert.match(tab, /四指上滑/);
    assert.match(tab, /四指 \/ 五指下滑/);
    assert.match(tab, /四指轻点/);
    assert.match(tab, /四指双击/);
    assert.match(tab, /四指 \/ 五指向内收拢/);

    // Overview gestures.
    assert.match(tab, /三指向外张开/);
    assert.match(tab, /双指在窗口卡片上滑/);
    assert.match(tab, /四指 \/ 五指关闭概览窗口/);

    // Edge, pill, and fullscreen gestures.
    assert.match(tab, /底部边缘上滑/);
    assert.match(tab, /全屏两次底边上滑/);
    assert.match(tab, /长按小白条/);
    assert.match(tab, /小白条左右滑/);
    assert.match(tab, /双指底边上滑/);
    assert.match(tab, /左右边缘单指滑动/);
    assert.match(tab, /顶部边缘下滑/);

    // Animated illustration includes all new kinds, one progress driver, and click-to-replay.
    for (const kind of [
        "holdmove",
        "pinchoverview",
        "overviewclose2",
        "overviewclose4",
        "bottomdouble",
        "pilldock",
        "pillswitch",
        "bottomkbd",
        "corner"
    ]) {
        assert.match(demo, new RegExp(`"${kind}"`), `demo missing kind ${kind}`);
    }
    assert.match(demo, /SequentialAnimation/);
    assert.match(demo, /function replay\(\)/);
    assert.match(demo, /MouseArea/);
});
