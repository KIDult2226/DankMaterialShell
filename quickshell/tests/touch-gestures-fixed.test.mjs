import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";

const tab = readFileSync(new URL("../Modules/Settings/TouchGesturesTab.qml", import.meta.url), "utf8");
const exemptTab = readFileSync(new URL("../Modules/Settings/TouchGesturesExemptTab.qml", import.meta.url), "utf8");
const demo = readFileSync(new URL("../Modules/Settings/TouchGestureDemo.qml", import.meta.url), "utf8");
const settingsTabs = readFileSync(new URL("../Common/SettingsTabs.qml", import.meta.url), "utf8");
const settingsContent = readFileSync(new URL("../Modals/Settings/SettingsContent.qml", import.meta.url), "utf8");

test("touch gesture settings keep core gestures fixed while exposing corner selectors and secondary whitelist page", () => {
    assert.doesNotMatch(tab, /TouchGestureService\.setAction|setFingers|setHorizontalSwipe|setEdgeBottomContinuous/);

    // Configurable 4-corner diagonal shortcuts.
    assert.match(tab, /cornerTopLeft/);
    assert.match(tab, /cornerTopRight/);
    assert.match(tab, /cornerBottomLeft/);
    assert.match(tab, /cornerBottomRight/);
    assert.match(tab, /TouchGestureService\.setCornerAction/);

    // Main tab links to the fullscreen multi-finger passthrough whitelist page with explicit explanation.
    assert.match(tab, /SettingsNavRow/);
    assert.match(tab, /navigateTo\("touch_gestures_exempt"/);
    assert.match(tab, /全屏多指透传白名单/);
    assert.match(tab, /默认全屏时由 niri 接管 3\/4\/5 指手势/);
    assert.match(tab, /白名单默认关闭/);
    assert.match(tab, /全屏时先退回普通窗口，再下滑关闭/);
    assert.match(tab, /收拢关闭窗口（全屏时先退回窗口），张开设全屏/);
    assert.match(tab, /全屏时隐藏小白条；首次上滑显示提示，2 秒内再滑进入概览/);
    assert.doesNotMatch(tab, /默认透传 3\/4\/5 指|全屏多指透传与豁免|豁免说明|fullscreenExemptApps/);
    assert.doesNotMatch(tab, /DListView/);

    // Secondary passthrough whitelist page uses native Repeater + SettingsRow (no nested DListView).
    assert.match(exemptTab, /DesktopEntries\.applications/);
    assert.match(exemptTab, /TouchGestureService\.setFullscreenPassthrough/);
    assert.match(exemptTab, /TouchGestureService\.isFullscreenPassthrough/);
    assert.match(exemptTab, /fullscreenPassthroughApps/);
    assert.match(exemptTab, /Repeater/);
    assert.match(exemptTab, /SettingsRow/);
    assert.doesNotMatch(exemptTab, /DListView/);
    assert.match(exemptTab, /此白名单控制全屏多指透传/);
    assert.match(exemptTab, /默认全屏时由 niri 接管 3\/4\/5 指手势/);
    assert.match(exemptTab, /开启某个应用后，该应用全屏时才将 3\/4\/5 指触摸手势完整透传给应用/);
    assert.doesNotMatch(exemptTab, /豁免|FullscreenExempt|fullscreenExemptApps/);
    assert.match(settingsTabs, /全屏多指透传白名单/);
    assert.doesNotMatch(settingsTabs, /全屏多指手势豁免白名单/);
    assert.doesNotMatch(demo, /豁免|白名单|默认透传/);

    // Secondary page registration & parentModal wiring.
    assert.match(settingsTabs, /"id":\s*"touch_gestures_exempt"/);
    assert.match(settingsTabs, /"hubHeader":\s*"TouchGesturesTab"/);
    assert.match(settingsContent, /"touch_gestures_exempt":\s*"TouchGesturesExemptTab\.qml"/);
    assert.match(settingsContent, /pagesWithParentModal:[\s\S]*"touch_gestures"/);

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
    assert.match(tab, /全屏顶边两次下滑/);
    assert.match(tab, /2 秒内再次下滑显示顶栏/);
    assert.match(tab, /顶栏停留 5 秒/);
    assert.doesNotMatch(tab, /左半下滑打开通知中心|右半下滑打开控制中心/);
    assert.equal((tab.match(/"kind":/g) ?? []).length, 20);
    assert.match(demo, /再下滑一次显示顶栏/);
    assert.match(demo, /顶栏停留 5 秒/);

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

test("fullscreen niri popouts use the overlay on the target output and respect the layer override", () => {
    const host = readFileSync(new URL("../Widgets/DPopoutHost.qml", import.meta.url), "utf8");
    assert.match(host, /niriFullscreen: .*CompositorService\.visibleNiriFullscreenToplevelOnScreen\(root\.screen\)/);
    assert.match(host, /LayerShell\.fromEnv\("DMS_POPOUT_LAYER", .*root\.niriFullscreen.*WlrLayer\.Overlay : WlrLayer\.Top/);
});

test("cancelled corner touches cannot activate bar pills on press", () => {
    const pill = readFileSync(new URL("../Modules/SurfaceWidgets/BarPill.qml", import.meta.url), "utf8");
    const bar = readFileSync(new URL("../Modules/DBar/DBarBody.qml", import.meta.url), "utf8");
    assert.match(pill, /mouse\.source !== Qt\.MouseEventSynthesizedByQt\)\s+activateAt/);
    assert.match(pill, /mouse\.button === Qt\.LeftButton && mouse\.source === Qt\.MouseEventSynthesizedByQt\)\s+activateAt/);
    for (const area of ["stateLayer", "mouseArea"])
        assert.ok(pill.includes("onClicked: mouse => root.handleClick(mouse, " + area + ")"));
    assert.match(bar, /onClicked: mouse => edgeItem\?\.handleClick\?\.\(mouse, edgeStrip\)/);
});
