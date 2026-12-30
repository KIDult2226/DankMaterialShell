import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const ProcessQuery = loadScript(new URL("../Services/ProcessQuery.js", import.meta.url));
const dgopSource = readFileSync(new URL("../Services/DgopService.qml", import.meta.url), "utf8");
const processesViewSource = readFileSync(new URL("../Modules/ProcessList/ProcessesView.qml", import.meta.url), "utf8");

function extract(context, name) {
    const match = dgopSource.match(new RegExp("^    function " + name + "\\([^\\n]*\\) \\{\\n[\\s\\S]*?^    \\}", "m"));
    assert.ok(match, name + " function must exist in DgopService.qml");
    vm.runInContext(match[0], context);
}

function service(gpuPciIds) {
    const requests = [];
    const context = vm.createContext({
        gpuPciIds,
        ProcessQuery,
        log: { warn() {} },
        request: (method, params, callback) => requests.push({ method, params, callback })
    });
    extract(context, "processListFromResult");
    extract(context, "queryProcesses");
    return { context, requests };
}

test("ProcessesView listens to DgopService revisions through local typed properties", () => {
    assert.match(dgopSource, /property int processRevision: 0/);
    assert.match(dgopSource, /property int processQueryRevision: 0/);
    assert.match(processesViewSource, /readonly property int processRevision: DgopService\.processRevision\s*\n\s*onProcessRevisionChanged:/);
    assert.match(processesViewSource, /readonly property int processQueryRevision: DgopService\.processQueryRevision\s*\n\s*onProcessQueryRevisionChanged:/);
});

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
        limit: 40,
        queryToken: 7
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
        queryToken: 7,
        windowApps: { "42": "org.example.App" }
    });
    const defaults = ProcessQuery.params({});
    assert.equal(defaults.sort, "cpu");
    assert.equal(defaults.group, true);
    assert.equal(defaults.offset, 0);
    assert.equal(defaults.limit, 0);
    assert.equal(defaults.queryToken, 0);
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
            queryToken: 12,
            processes: [{ pid: 7, command: "vic", gpu: 40, connections: 1 }]
        }
    });
    assert.equal(got.hasSample, true);
    assert.equal(got.total, 2);
    assert.equal(got.revision, 9);
    assert.equal(got.queryToken, 12);
    assert.equal(got.processes.length, 1);
    assert.equal(got.processes[0].command, "vic");
    assert.equal(got.processes[0].gpu, null);
    assert.equal(got.processes[0].connections, 1);
});

test("a sample reply carrying processList applies its rows in the same pass", () => {
    let context;
    context = vm.createContext({
        gpuPciIds: [],
        ProcessQuery,
        enabledModules: ["processes"],
        refCount: 1,
        processUpdateHoldCount: 0,
        processQueryRevision: 0,
        lastProcessList: null,
        processRevision: 0,
        pendingProcessRevision: 0,
        _heldProcesses: null,
        _heldProcessCursor: "",
        statsUpdated() {},
        recordHistory() {},
        updateUptime() {},
        SysmonHistory: { key: (a, b) => a + ":" + b },
        SysmonDevices: { isWholeDisk: () => false, deviceKey: (t, i) => t + ":" + i },
        Drives: { usedSpace: () => null },
        DriveService: { drives: [] },
        applyProcessSample(list) {
            assert.equal(list.length, 1);
            context.processRevision++;
        },
        hasModule(module) {
            return context.refCount > 0 && (context.enabledModules.includes(module) || context.enabledModules.includes("all"));
        },
        wantsUsage(module) {
            return context.hasModule(module) || context.hasModule(module + "-usage");
        }
    });
    extract(context, "processListFromResult");
    extract(context, "parseData");
    context.parseData({
        processes: [{ pid: 8, command: "eight" }],
        processList: {
            hasSample: true,
            total: 1,
            revision: 3,
            queryToken: 5,
            processes: [{ pid: 8, command: "eight", gpu: 40 }]
        }
    });
    assert.equal(context.processRevision, 1);
    assert.equal(context.processQueryRevision, 1);
    assert.equal(context.lastProcessList.queryToken, 5);
    assert.equal(context.lastProcessList.processes.length, 1);
    assert.equal(context.lastProcessList.processes[0].gpu, null);

    context.processUpdateHoldCount = 1;
    context.parseData({
        processes: [{ pid: 9, command: "nine" }],
        processList: { hasSample: true, total: 1, queryToken: 6, processes: [{ pid: 9, command: "nine" }] }
    });
    assert.equal(context.processRevision, 1, "held sample is not applied");
    assert.equal(context.processQueryRevision, 1, "held sample does not publish a stale query result");
    assert.equal(context.lastProcessList.queryToken, 5);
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
