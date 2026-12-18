import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

const source = readFileSync(new URL("../Services/NiriService.qml", import.meta.url), "utf8");

function functionBody(name) {
    const start = source.indexOf("    function " + name + "(");
    assert.ok(start >= 0, `function ${name} not found`);
    const end = source.indexOf("\n    }", start) + "\n    }".length;
    return source.slice(start, end);
}

function build(settings, capabilities) {
    const context = vm.createContext({
        supports: capability => capabilities.includes(capability),
        getOutputIdentifier: (_output, outputName) => outputName,
        outputSettingsFor: (_output, outputName, niriSettings) => niriSettings?.[outputName] || {},
        OutputModel: {
            niriMaxBpc: value => value,
            niriTransform: value => value,
        },
        maxBpcSupported: () => true,
        hdrSupported: () => false,
        niriHdrMode: () => undefined,
        niriHdrReferenceLuminance: () => undefined,
        generateHotCornersBlock: () => "",
        generateLayoutBlock: () => "",
    });
    const code = "(function(){" + functionBody("kdlString") + "\n" + functionBody("buildOutputsConfig") + "\nreturn buildOutputsConfig(" + JSON.stringify({ "DSI-1": {} }) + ", " + JSON.stringify(settings) + ");\n})()";
    return vm.runInContext(code, context);
}

test("emits a quoted color-lut path when niri supports it", () => {
    const config = build({
        "DSI-1": {
            colorLut: "/home/user/.config/dms/color-luts/y900-srgb.cube"
        }
    }, ["color-lut"]);
    assert.match(config, /^\s+color-lut "\/home\/user\/\.config\/dms\/color-luts\/y900-srgb\.cube"$/m);
});

test("omits color-lut on compositors that reject it and when unset", () => {
    const path = "/home/user/.config/dms/color-luts/y900-srgb.cube";
    assert.doesNotMatch(build({ "DSI-1": { colorLut: path } }, []), /color-lut/);
    assert.doesNotMatch(build({ "DSI-1": {} }, ["color-lut"]), /color-lut/);
});

test("escapes quotes in the generated KDL string", () => {
    const config = build({
        "DSI-1": {
            colorLut: "/tmp/a\"b.cube"
        }
    }, ["color-lut"]);
    assert.match(config, /color-lut "\/tmp\/a\\"b\.cube"/);
});
