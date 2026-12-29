import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const read = path => readFileSync(new URL("../" + path, import.meta.url), "utf8");
const factory = read("Modules/SurfaceWidgets/SurfaceWidgetFactory.qml");
const service = read("Services/PopoutService.qml");

test("every bar popout loader is prewarmed after startup", () => {
    const loaders = new Set([...factory.matchAll(/loader:\s*PopoutService\.(\w+)/g)].map(match => match[1]));
    assert.ok(loaders.size >= 10, "factory should expose the bar popout loaders");
    const start = service.indexOf("_barPopoutLoaderNames: [");
    const list = service.slice(start, service.indexOf("]", start));
    for (const loader of loaders)
        assert.match(list, new RegExp(`"${loader}"`), loader);
    assert.match(service, /function scheduleBarPrewarm\(\)/);
    assert.match(factory, /Component\.onCompleted:\s*PopoutService\.scheduleBarPrewarm\(\)/);
});

test("bar popout opens without forcing synchronous QML creation", () => {
    const start = factory.indexOf("function openWidgetPopout");
    const open = factory.slice(start, factory.indexOf("function _resolvePopoutFromLoader", start));
    const hoverStart = open.indexOf('if (spec.mode === "hover")');
    assert.ok(hoverStart > 0, "hover keeps its cancellable synchronous path");
    assert.doesNotMatch(open.slice(0, hoverStart), /spec\.loader\.active\s*=\s*true/);
    assert.match(open.slice(hoverStart), /spec\.loader\.active = true/);
    assert.match(open, /queueWidgetPopoutOpen\(root, spec\)/);
    assert.match(open, /spec\.loader\.activeAsync = true/);
    assert.match(service, /function onActiveChanged\(\)/);
    assert.doesNotMatch(service, /onLoaded\(\)/);
});

test("prewarm only compiles components and never forces a loading item", () => {
    const start = service.indexOf("function prewarm(loader)");
    const prewarm = service.slice(start, service.indexOf("readonly property var _barPopoutLoaderNames", start));
    assert.match(prewarm, /loader\.active \|\| loader\.loading/);
    assert.doesNotMatch(prewarm, /loader\.item/);
    assert.match(prewarm, /Qt\.createComponent\(url, Component\.Asynchronous\)/);
});
