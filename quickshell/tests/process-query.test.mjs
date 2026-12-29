import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const ProcessQuery = loadScript(new URL("../Services/ProcessQuery.js", import.meta.url));
const dgopSource = readFileSync(new URL("../Services/DgopService.qml", import.meta.url), "utf8");

function service(gpuPciIds) {
    const requests = [];
    const context = vm.createContext({
        gpuPciIds,
        ProcessQuery,
        log: { warn() {} },
        request: (method, params, callback) => requests.push({ method, params, callback })
    });
    const match = dgopSource.match(/^    function queryProcesses\([^\n]*\) \{\n[\s\S]*?^    \}/m);
    assert.ok(match, "queryProcesses function must exist in DgopService.qml");
    vm.runInContext(match[0], context);
    return { context, requests };
}

test("process query params map UI state to the backend query", () => {
    const params = ProcessQuery.params({
        sort: "memory",
        sortAscending: true,
        search: "fire",
        filters: ["user"],
        online: true,
        user: "alice",
        group: false,
        windowApps: { "42": "org.example.App" },
        offset: 20,
        limit: 40
    });
    assert.deepEqual(JSON.parse(JSON.stringify(params)), {
        sort: "memory",
        ascending: true,
        search: "fire",
        filters: ["user"],
        online: true,
        user: "alice",
        group: false,
        offset: 20,
        limit: 40,
        windowApps: { "42": "org.example.App" }
    });
    const defaults = ProcessQuery.params({});
    assert.equal(defaults.sort, "cpu");
    assert.equal(defaults.group, true);
    assert.equal(defaults.offset, 0);
    assert.equal(defaults.limit, 0);
    assert.equal(defaults.windowApps, undefined);
});

test("process query row fills defaults and keeps nested group members", () => {
    const row = ProcessQuery.row({
        pid: 100,
        ppid: 1,
        cpu: 12.5,
        memoryKB: 2048,
        memoryPercent: 1.5,
        command: "a-very-long-process-name",
        fullCommand: "/usr/bin/a-very-long-process-name --flag",
        username: "alice",
        gpu: 25,
        gpuUnmonitored: false,
        connections: 3,
        appName: "Firefox",
        key: "100",
        children: [
            { pid: 100, memberOf: 100, key: "100/100", command: "ff" },
            { pid: 101, memberOf: 100, key: "100/101", command: "ff-helper" }
        ]
    }, true);
    assert.equal(row.pid, 100);
    assert.equal(row.memoryKB, 2048);
    assert.equal(row.gpu, 25);
    assert.equal(row.appName, "Firefox");
    assert.equal(row.displayName, "a-very-long-pro...");
    assert.equal(row.memberOf, undefined);
    assert.equal(row.children.length, 2);
    assert.equal(row.children[1].memberOf, 100);
    assert.equal(row.children[1].key, "100/101");
    assert.deepEqual(Array.from(row.remotes), []);
    assert.equal(row.threads, null);
    const hiddenGpu = ProcessQuery.row({ pid: 5, gpu: 50, vramKB: 100 }, false);
    assert.equal(hiddenGpu.gpu, null);
    assert.equal(hiddenGpu.vramKB, null);
    assert.equal(hiddenGpu.gpuUnmonitored, true);
});

test("queryProcesses sends dgop.processList and converts rows using the GPU filter", () => {
    const { context, requests } = service([]);
    let got;
    context.queryProcesses({ sort: "cpu", filters: ["user"], user: "alice" }, result => { got = result; });
    assert.equal(requests.length, 1);
    assert.equal(requests[0].method, "dgop.processList");
    assert.equal(requests[0].params.sort, "cpu");
    assert.deepEqual(Array.from(requests[0].params.filters), ["user"]);
    requests[0].callback({
        result: {
            hasSample: true,
            total: 2,
            hasMore: false,
            revision: 9,
            processes: [{ pid: 7, command: "vic", gpu: 40, connections: 1 }]
        }
    });
    assert.equal(got.hasSample, true);
    assert.equal(got.total, 2);
    assert.equal(got.revision, 9);
    assert.equal(got.processes.length, 1);
    assert.equal(got.processes[0].command, "vic");
    assert.equal(got.processes[0].gpu, null);
    assert.equal(got.processes[0].connections, 1);
});

test("queryProcesses reports failures as null", () => {
    const { context, requests } = service(["1002:1234"]);
    let called = false;
    let got = "unset";
    context.queryProcesses({}, result => { called = true; got = result; });
    requests[0].callback({ error: "unknown method: dgop.processList" });
    assert.equal(called, true);
    assert.equal(got, null);
});
