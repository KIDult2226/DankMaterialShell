import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const config = loadScript(new URL("../Common/settings/DockConfig.js", import.meta.url));
const plain = value => JSON.parse(JSON.stringify(value));

const widgets = [{ id: "clock", widgetId: "clock" }, { id: "apps", widgetId: "appsDock" }, { id: "hidden", widgetId: "sysmon", enabled: false }, { id: "launcher", widgetId: "dockLauncher" }, { id: "trash", widgetId: "dockTrash" }];
const apps = [
    { uniqueKey: "launcher_button", type: "launcher", appId: "__LAUNCHER__", isPinned: true },
    { uniqueKey: "pinned_a", type: "pinned", appId: "a", isPinned: true },
    { uniqueKey: "pinned_b", type: "window", appId: "b", isPinned: true },
    { uniqueKey: "separator_ungrouped", type: "separator" },
    { uniqueKey: "niri:4", type: "window", appId: "c" },
    { uniqueKey: "niri:9", type: "window", appId: "d", isInOverflow: true },
    { uniqueKey: "trash_button", type: "trash" }
];
const ids = items => plain(items.map(item => item.id));

test("without a saved order widgets keep their list order and pins sit before the running windows", () => {
    const items = config.surfaceItems(widgets, apps, []);
    assert.deepEqual(ids(items), ["clock", "apps:pinned_a", "apps:pinned_b", "apps:separator_ungrouped", "apps:niri:4", "launcher:launcher_button", "trash:trash_button"]);
    assert.deepEqual(plain(config.units(items)), ["clock", "pin:a", "pin:b", "apps", "launcher", "trash"]);
    assert.deepEqual(plain(items.map(item => item.appIndex ?? null)), [null, 1, 2, 3, 4, 0, 6]);
});

test("a saved order interleaves widgets with pins and keeps the running windows together", () => {
    const order = ["launcher", "pin:a", "clock", "trash", "pin:b", "apps"];
    const items = config.surfaceItems(widgets, apps, order);
    assert.deepEqual(plain(config.units(items)), ["launcher", "pin:a", "clock", "trash", "pin:b", "apps"]);
    assert.deepEqual(ids(items).slice(-2), ["apps:separator_ungrouped", "apps:niri:4"]);
});

test("the separator only follows a pinned app", () => {
    const items = config.surfaceItems(widgets, apps, ["launcher", "pin:a", "pin:b", "clock", "apps", "trash"]);
    assert.equal(items.some(item => item.appData?.type === "separator"), false);
});

test("hidden launcher, trash and apps leave no unit behind", () => {
    const items = config.surfaceItems(widgets, apps.filter(app => app.type !== "launcher"), []);
    assert.deepEqual(plain(config.units(items)), ["clock", "pin:a", "pin:b", "apps", "trash"]);
    const disabled = widgets.map(widget => widget.widgetId === "appsDock" ? { ...widget, enabled: false } : widget);
    assert.deepEqual(plain(config.units(config.surfaceItems(disabled, apps, []))), ["clock", "launcher", "trash"]);
});

test("unit list keeps pin slots in pin order, drops stale ids and appends new pins after the last pin", () => {
    const pins = ["pin:a", "pin:b", "pin:c"];
    assert.deepEqual(plain(config.unitList(widgets, pins, ["pin:b", "clock", "pin:a", "gone", "pin:z"])), ["pin:a", "clock", "pin:b", "pin:c", "apps", "hidden", "launcher", "trash"]);
    assert.deepEqual(plain(config.unitList(widgets, pins, ["trash", "apps", "launcher", "clock", "hidden"])), ["trash", "pin:a", "pin:b", "pin:c", "apps", "launcher", "clock", "hidden"]);
    assert.deepEqual(plain(config.unitList(widgets, [], ["trash"])), ["trash", "clock", "apps", "hidden", "launcher"]);
});

test("a new widget lands at the end of the order", () => {
    const added = widgets.concat([{ id: "weather", widgetId: "weather" }]);
    assert.deepEqual(plain(config.unitList(added, ["pin:a"], ["trash", "apps", "launcher", "clock", "hidden"])), ["trash", "pin:a", "apps", "launcher", "clock", "hidden", "weather"]);
});

test("unit preview carries every item of the dragged unit", () => {
    const items = config.surfaceItems(widgets, apps, []);
    assert.deepEqual(plain(config.unitOrder(items, "apps", "clock")), [3, 4, 0, 1, 2, 5, 6]);
    assert.deepEqual(plain(config.unitOrder(items, "pin:b", "launcher")), [0, 1, 3, 4, 5, 2, 6]);
});

test("reordering pin units rewrites the raw pin list and leaves it alone otherwise", () => {
    const pins = ["A-raw", "B-raw"];
    assert.deepEqual(plain(config.reorderPins(pins, apps, ["launcher", "pin:b", "clock", "pin:a", "apps"])), ["B-raw", "A-raw"]);
    assert.equal(config.reorderPins(pins, apps, ["clock", "pin:a", "launcher", "pin:b", "apps"]), null);
    assert.equal(config.reorderPins(["A-raw"], apps, ["pin:b", "pin:a"]), null);
});

test("normalize gives every dock exactly one launcher and trash slot around the apps and a clean order", () => {
    const [bare] = plain(config.normalize([{ id: "d", widgets: [{ id: "c", widgetId: "clock" }, { id: "d_apps", widgetId: "appsDock" }], order: ["c", 3, "c", null] }]));
    assert.deepEqual(bare.widgets.map(widget => widget.widgetId), ["clock", "dockLauncher", "appsDock", "dockTrash"]);
    assert.deepEqual(bare.order, ["c"]);
    const [moved] = plain(config.normalize([{ id: "d", widgets: [{ id: "t", widgetId: "dockTrash" }, { id: "a", widgetId: "appsDock" }, { id: "l", widgetId: "dockLauncher" }, { id: "l2", widgetId: "dockLauncher" }] }]));
    assert.deepEqual(moved.widgets.map(widget => widget.id), ["t", "a", "l"]);
    assert.deepEqual(moved.order, []);
});

test("drop target follows the leading edge so a wide unit can pass a narrow one at the end", () => {
    const spans = [{ id: "launcher", start: 0, end: 42 }, { id: "apps", start: 50, end: 500 }, { id: "trash", start: 508, end: 550 }];
    assert.equal(config.unitTarget(spans, "apps", -20), "apps");
    assert.equal(config.unitTarget(spans, "apps", -30), "launcher");
    assert.equal(config.unitTarget(spans, "apps", 30), "trash");
    assert.equal(config.unitTarget(spans, "launcher", 240), "apps");
    assert.equal(config.unitTarget(spans, "launcher", 490), "trash");
});

test("a dock shown only in the overview resolves onto an edge no enabled dock holds", () => {
    const screen = { name: "eDP-1" };
    const overviewOnly = { ...config.create("dock", "Dock"), enabled: false, openOnOverview: true };
    assert.equal(config.resolveEdge([overviewOnly], screen, [screen], "bottom"), overviewOnly);
    assert.equal(config.resolveEdge([{ ...config.create("dock", "Dock"), enabled: false }], screen, [screen], "bottom"), null);
    const enabled = { ...config.create("second", "Second"), enabled: true };
    assert.equal(config.resolveEdge([overviewOnly, enabled], screen, [screen], "bottom"), enabled);
});

test("settings reorder follows the saved dock order and pins travel with the widget after them", () => {
    const list = [{ id: "launcher", widgetId: "dockLauncher" }, { id: "apps", widgetId: "appsDock" }, { id: "trash", widgetId: "dockTrash" }, { id: "spacer", widgetId: "spacer" }, { id: "desk", widgetId: "showDesktop" }];
    const saved = ["launcher", "pin:a", "pin:b", "apps", "trash", "desk", "spacer"];
    assert.deepEqual(plain(config.widgetOrder(list, saved)), ["launcher", "apps", "trash", "desk", "spacer"]);
    assert.deepEqual(plain(config.widgetOrder(list, [])), ["launcher", "apps", "trash", "spacer", "desk"]);
    const cases = [
        { order: saved, ids: ["launcher", "trash", "desk", "spacer", "apps"], expected: ["launcher", "trash", "desk", "spacer", "pin:a", "pin:b", "apps"] },
        { order: ["pin:a", "launcher", "apps", "pin:b"], ids: ["apps", "launcher", "trash", "spacer", "desk"], expected: ["apps", "pin:a", "launcher", "pin:b", "trash", "spacer", "desk"] },
        { order: [], ids: ["desk", "launcher", "apps", "trash", "spacer"], expected: ["desk", "launcher", "apps", "trash", "spacer"] },
        { order: saved, ids: ["trash", "launcher"], expected: ["trash", "launcher", "pin:a", "pin:b", "apps", "spacer", "desk"] }
    ];
    for (const { order, ids: next, expected } of cases) {
        const result = plain(config.reorderWidgets(list, order, next));
        assert.deepEqual(result.order, expected);
        assert.deepEqual(result.widgets.map(widget => widget.id), expected.filter(id => !id.startsWith("pin:")));
        assert.deepEqual(plain(config.widgetOrder(result.widgets, result.order)), result.widgets.map(widget => widget.id));
    }
});

test("a notch dock reserves no margin, and taskbar mode or a frame on the screen turns the notch off", () => {
    const source = readFileSync(new URL("../Common/SettingsData.qml", import.meta.url), "utf8");
    const code = source.slice(source.indexOf("    function dockUsesNotch("), source.indexOf("    function _screensCoveredBy("));
    const settings = vm.createContext({ DockConfig: config, framed: [], dock: null });
    settings.CompositorService = { supportsSmartDock: false, frameWindowVisibleForScreen: screen => settings.framed.includes(screen), usesConnectedFrameChromeForScreen: () => false };
    settings.dockConfigForScreenEdge = (screen, side) => side === "bottom" ? settings.dock : null;
    vm.runInContext(code, settings);
    const reserved = (overrides, screen = "open") => {
        settings.dock = Object.assign({ enabled: true, mode: "compact", notch: true, iconSize: 40, spacing: 8, margin: 12, bottomGap: 4 }, overrides);
        return settings.dockReservationForEdge(screen, "bottom");
    };
    settings.framed = ["framed"];
    assert.equal(reserved({}), 60);
    assert.equal(reserved({ notch: false }), 72);
    assert.equal(reserved({ mode: "taskbar" }), 56);
    assert.equal(reserved({}, "framed"), 72);
});

test("dock icons load at the largest scale magnification and hover enlarge draw them at", () => {
    assert.equal(config.iconLoadScale({ magnification: false }, { enlargeOnHover: false }), 1);
    const dock = config.create("dock", "Dock");
    assert.equal(config.iconLoadScale(dock, dock), 1);
    assert.equal(config.iconLoadScale({ magnification: true, magnificationScale: 160 }, { enlargeOnHover: true, enlargePercentage: 125 }), 2);
    assert.equal(config.iconLoadScale({ magnification: true, magnificationScale: 400 }, {}), 2);
    assert.equal(config.iconLoadScale(null, { enlargeOnHover: true, enlargePercentage: 80 }), 1);
});

test("both dock endpoints leave a gap between the press ring and the frame at rest and under zoom", () => {
    const dock = { iconSize: 32, spacing: 6, itemSpacing: 10, magnification: true };
    for (const magnificationScale of [105, 130, 160]) {
        const size = config.haloDiameter(32, { ...dock, magnificationScale }, 12, 2);
        assert.ok(size >= 36, "the stroke must surround the icon");
        for (const zoom of [1, magnificationScale / 100]) {
            const radius = size * zoom / 2;
            const center = dock.spacing + dock.iconSize * zoom / 2;
            assert.ok(center - radius >= 2, "the left or top arc runs into the border");
            const length = 2 * center + dock.itemSpacing;
            assert.ok(length - center + radius <= length - 2, "the right or bottom arc runs into the border");
        }
    }
    assert.equal(config.haloDiameter(32, { ...dock, spacing: 0 }, 12, 2), 32);
    assert.equal(config.haloDiameter(32, { ...dock, itemSpacing: 0 }, 12, 2), 32);
});

test("collapsed pill defaults normalize into bounded width and height without saved margin or reserve fields", () => {
    const dock = config.create("dock", "Dock");
    assert.equal(dock.pillWidth, 56);
    assert.equal(dock.pillHeight, 3);
    assert.equal("pillMargin" in dock, false);
    assert.equal("pillReserveSpace" in dock, false);

    const [clamped] = plain(config.normalize([{ id: "high", pillWidth: 999, pillHeight: 999, pillMargin: 999, pillReserveSpace: 999 }]));
    assert.equal(clamped.pillWidth, 240);
    assert.equal(clamped.pillHeight, 24);
    assert.equal("pillMargin" in clamped, false);
    assert.equal("pillReserveSpace" in clamped, false);
    const [low] = plain(config.normalize([{ id: "low", pillWidth: -1, pillHeight: 1, pillMargin: -5, pillReserveSpace: -3 }]));
    assert.equal(low.pillWidth, 24);
    assert.equal(low.pillHeight, 2);
    assert.equal("pillMargin" in low, false);
    assert.equal("pillReserveSpace" in low, false);
    const [fallback] = plain(config.normalize([{ id: "bad", pillWidth: "wide", pillHeight: "tall", pillMargin: "gap" }]));
    assert.equal(fallback.pillWidth, 56);
    assert.equal(fallback.pillHeight, 3);
    assert.equal("pillMargin" in fallback, false);
    assert.equal("pillReserveSpace" in fallback, false);
    const [legacy] = plain(config.normalize([{ id: "legacy", enabled: false, position: 1 }]));
    assert.equal(legacy.pillWidth, 56);
    assert.equal(legacy.pillHeight, 3);
    assert.equal("pillMargin" in legacy, false);
    assert.equal("pillReserveSpace" in legacy, false);
    const [custom] = plain(config.normalize([{ id: "custom", pillWidth: 80, pillHeight: 6, pillMargin: 12, pillReserveSpace: 0 }]));
    assert.deepEqual([custom.pillWidth, custom.pillHeight], [80, 6]);
    assert.equal("pillMargin" in custom, false);
    assert.equal("pillReserveSpace" in custom, false);
});

test("bottom-dock pill reservation replaces normal reservation in auto-hide and disabled pill modes", () => {
    const source = readFileSync(new URL("../Common/SettingsData.qml", import.meta.url), "utf8");
    const code = source.slice(source.indexOf("    function dockUsesNotch("), source.indexOf("    function _screensCoveredBy("));
    const settings = vm.createContext({ DockConfig: config, framed: [], connectedFrame: [], side: "bottom", dock: null });
    settings.CompositorService = {
        supportsSmartDock: true,
        frameWindowVisibleForScreen: screen => settings.framed.includes(screen),
        usesConnectedFrameChromeForScreen: screen => settings.connectedFrame.includes(screen)
    };
    settings.dockConfigForScreenEdge = (screen, side) => side === settings.side ? settings.dock : null;
    vm.runInContext(code, settings);
    const reserved = (overrides = {}, { screen = "open", side = "bottom" } = {}) => {
        settings.side = side;
        settings.dock = Object.assign({
            enabled: true,
            position: 1,
            mode: "compact",
            notch: true,
            iconSize: 40,
            spacing: 8,
            margin: 12,
            bottomGap: 4,
            autoHide: false,
            smartAutoHide: false,
            useOverlayLayer: false,
            pillHeight: 3
        }, overrides);
        return settings.dockReservationForEdge(screen, side);
    };

    // A visible dock keeps its normal reservation and ignores pill thickness.
    assert.equal(reserved(), 60);
    assert.equal(reserved({ pillHeight: 24 }), 60);
    // Auto-hide reserves 3 * thickness (thickness = bottom margin = top margin).
    assert.equal(reserved({ autoHide: true }), 9);
    assert.equal(reserved({ autoHide: true, pillHeight: 24 }), 72);
    assert.equal(reserved({ autoHide: true, pillHeight: 2 }), 6);
    assert.equal(reserved({ autoHide: true, pillHeight: 999 }), 72);
    assert.equal(reserved({ autoHide: true, pillHeight: "bad" }), 9);
    // Old persisted margin/reserve values are ignored.
    assert.equal(reserved({ autoHide: true, pillMargin: 8, pillReserveSpace: 64 }), 9);
    // Smart auto-hide on a compositor with smart dock support is also pill mode.
    assert.equal(reserved({ smartAutoHide: true, pillHeight: 12 }), 36);
    // A disabled bottom dock collapses to a pill and derives its reserve the same way.
    assert.equal(reserved({ enabled: false }), 9);
    assert.equal(reserved({ enabled: false, pillHeight: 8 }), 24);
    // Only the bottom edge and non-frame surfaces reserve collapsed pill space.
    assert.equal(reserved({ autoHide: true }, { side: "left" }), 0);
    assert.equal(reserved({ enabled: false, position: 3 }, { side: "left" }), 0);
    settings.framed = ["framed"];
    assert.equal(reserved({ autoHide: true }, { screen: "framed" }), 0);
    settings.framed = [];
    settings.connectedFrame = ["joined"];
    assert.equal(reserved({ autoHide: true }, { screen: "joined" }), 0);
    assert.equal(reserved({ autoHide: true, useOverlayLayer: true }, { screen: "joined" }), 9);
});
