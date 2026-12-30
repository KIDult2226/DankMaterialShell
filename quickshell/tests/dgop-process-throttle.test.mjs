import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

const source = readFileSync(new URL("../Services/DgopService.qml", import.meta.url), "utf8");

function service() {
    const context = vm.createContext({
        enabledModules: ["cpu", "processes", "process-members", "process-gpu", "process-io", "process-net"],
        availableModules: ["cpu", "processes", "process-members", "process-gpu", "process-io", "process-net"],
        gpuPciIds: ["1002:1234"],
        fullProcessListRefs: 1,
        currentSort: "cpu",
        sortAscending: false,
        noCpu: false,
        processQuery: { sort: "name", queryToken: 3 },
        cpuCursor: "cpu-1",
        procCursor: "proc-1",
        diskRateCursor: "",
        netRateCursor: "",
        gpuCursor: "",
        _nextProcessSampleAt: 0,
        hasModule(module) {
            return context.enabledModules.includes(module) || context.enabledModules.includes("all");
        },
        wantsUsage(module) {
            return context.hasModule(module) || context.hasModule(module + "-usage");
        }
    });
    const methods = ["isProcessModule", "buildMetaParams", "dgopSort", "isModuleAvailable"];
    const found = [];
    for (const match of source.matchAll(/^    function (\w+)\([^\n]*\)(?:: \w+)? \{\n[\s\S]*?^    \}/gm)) {
        if (!methods.includes(match[1]))
            continue;
        found.push(match[1]);
        vm.runInContext(match[0], context);
    }
    assert.deepEqual(found.sort(), [...methods].sort());
    return context;
}

test("first process request includes process modules and full list params", () => {
    const context = service();
    const params = context.buildMetaParams();
    assert.equal(params.limit, 0);
    assert.equal(params.sort, "cpu");
    assert.equal(params.procCursor, "proc-1");
    assert.ok(params.modules.includes("processes"));
    assert.equal(params.processQuery.sort, "name");
    assert.equal(params.processQuery.queryToken, 3);
    assert.ok(params.modules.includes("process-members"));
    assert.ok(params.modules.includes("process-gpu"));
    assert.ok(params.modules.includes("process-io"));
    assert.ok(params.modules.includes("process-net"));
    assert.ok(params.modules.includes("cpu"));
});

test("process modules are omitted during the throttle window while other modules still poll", () => {
    const context = service();
    context._nextProcessSampleAt = Date.now() + 10000;
    const params = context.buildMetaParams();
    assert.deepEqual(Array.from(params.modules), ["cpu"]);
    assert.equal(params.procCursor, undefined);
    assert.equal(params.sort, undefined);
    assert.equal(params.limit, undefined);
    assert.equal(params.cpuCursor, "cpu-1");
    assert.equal(params.processQuery, undefined, "no processList work is requested when processes are throttled");
});

test("process modules return once the throttle window has elapsed", () => {
    const context = service();
    context._nextProcessSampleAt = Date.now() - 1;
    const params = context.buildMetaParams();
    assert.ok(params.modules.includes("processes"));
    assert.equal(params.limit, 0);
});

test("a non-process only subscription returns null when only process modules are enabled", () => {
    const context = service();
    context.enabledModules = ["processes", "process-members"];
    context._nextProcessSampleAt = Date.now() + 10000;
    assert.equal(context.buildMetaParams(), null);
});
