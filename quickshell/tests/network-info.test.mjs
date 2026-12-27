import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";

const source = readFileSync(new URL("../Services/DMSNetworkService.qml", import.meta.url), "utf8");
const start = source.indexOf("    function formatNetworkInfo(info) {");
assert.ok(start >= 0, "formatNetworkInfo not found");
const body = source.slice(start, source.indexOf("\n    }", start) + "\n    }".length);

function format(info) {
    const context = vm.createContext({
        I18n: {
            tr: text => text
        }
    });
    const fn = vm.runInContext("(" + body + ")", context);
    fn(info);
    return context.networkInfoDetails;
}

const band = {
    frequency: 5180,
    connected: true,
    signal: 80,
    channel: 36,
    rate: 866,
    bssid: "aa:bb:cc:dd:ee:ff",
    mode: "infrastructure",
    secured: true,
    saved: true
};

test("connected Wi-Fi details include IPv4 and IPv6 addresses", () => {
    const details = format({
        ssid: "Home",
        bands: [band],
        IPv4s: {
            ips: ["192.168.1.210/24"],
            gateway: "192.168.1.1",
            dns: "192.168.1.1; 1.1.1.1"
        },
        IPv6s: {
            ips: ["2409:8a56:4e20:a624::1/64"],
            gateway: "2409:8a56:4e20:a624::ffff",
            dns: "2409:8a56:4e20:a624::1"
        }
    });
    assert.match(details, /^IPv4:\\n    IP address: 192\.168\.1\.210\/24\\n    Gateway: 192\.168\.1\.1\\n    DNS: 192\.168\.1\.1; 1\.1\.1\.1\\n\\n/);
    assert.match(details, /IPv6:\\n    IP address: 2409:8a56:4e20:a624::1\/64\\n    Gateway: 2409:8a56:4e20:a624::ffff\\n    DNS: 2409:8a56:4e20:a624::1\\n\\n/);
    assert.match(details, /● 5 GHz \(Connected\) - 80%/);
});

test("unconnected Wi-Fi details omit empty IP sections", () => {
    const details = format({
        ssid: "Guest",
        bands: [{ ...band, connected: false }],
        IPv4s: { ips: [], gateway: "", dns: "" },
        IPv6s: { ips: [], gateway: "", dns: "" }
    });
    assert.doesNotMatch(details, /IPv4:/);
    assert.doesNotMatch(details, /IPv6:/);
    assert.match(details, / 5 GHz - 80%/);
});

test("invalid Wi-Fi info still shows no information available", () => {
    assert.equal(format({ ssid: "Home", bands: [] }), "No information available");
    assert.equal(format(null), "No information available");
});
