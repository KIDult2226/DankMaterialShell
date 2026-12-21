import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

function loadModule(path) {
    const context = vm.createContext({});
    vm.runInContext(readFileSync(new URL(path, import.meta.url), "utf8").replace(/^\.pragma.*$/m, ""), context);
    return context;
}

const format = loadModule("../Modules/Network/WifiQRFormat.js");
const camera = loadModule("../Modules/Network/WifiQRCamera.js");
const plain = value => JSON.parse(JSON.stringify(value));

test("parses a standard WPA Wi-Fi QR payload", () => {
    assert.deepEqual(plain(format.parse("WIFI:T:WPA;S:Home;P:secret123;H:false;;")), {
        ssid: "Home",
        password: "secret123",
        security: "wpa-psk",
        type: "WPA",
        hidden: false,
        secured: true,
        enterprise: false
    });
});

test("parses fields in any order and defaults missing type to open", () => {
    assert.equal(format.parse("WIFI:S:Guest;P:ignored;;").security, "none");
    assert.equal(format.parse("WIFI:S:Guest;P:ignored;;").password, "");
    const parsed = format.parse("WIFI:H:TRUE;P:pass;S: Cafe ;T:wpa2;;");
    assert.equal(parsed.ssid, " Cafe ");
    assert.equal(parsed.hidden, true);
    assert.equal(parsed.security, "wpa-psk");
});

test("unescapes separators and backslashes in SSID and password", () => {
    const raw = String.raw`WIFI:T:WPA;S:My\;Net\:5G\,A\\B;P:p\:a\;s\,s\\word;H:false;;`;
    const parsed = format.parse(raw);
    assert.equal(parsed.ssid, "My;Net:5G,A\\B");
    assert.equal(parsed.password, "p:a;s,s\\word");
});

test("keeps UTF-8 Wi-Fi credentials intact", () => {
    const parsed = format.parse("WIFI:T:WPA;S:测试网络;P:密码123;H:true;;");
    assert.equal(parsed.ssid, "测试网络");
    assert.equal(parsed.password, "密码123");
    assert.equal(parsed.hidden, true);
});

test("maps WPA3, WEP, and enterprise payloads", () => {
    assert.equal(format.parse("WIFI:T:SAE;S:Fast;P:secret;;").security, "sae");
    assert.equal(format.parse("WIFI:T:WEP;S:Old;P:secret;;").security, "wep");
    const enterprise = format.parse("WIFI:T:WPA2-EAP;S:Corp;;");
    assert.equal(enterprise.security, "wpa-eap");
    assert.equal(enterprise.enterprise, true);
    assert.equal(enterprise.password, "");
});

test("rejects non-Wi-Fi, malformed, and empty-SSID payloads", () => {
    assert.equal(format.parse("https://example.com"), null);
    assert.equal(format.parse("WIFI:T:WPA;P:secret;;"), null);
    assert.equal(format.parse("WIFI:T:WPA;S:;P:secret;;"), null);
    assert.equal(format.parse(null), null);
    assert.equal(format.parse(undefined), null);
    assert.equal(format.parse(""), null);
});

test("connection options pass only what hidden and open networks need", () => {
    assert.deepEqual(plain(format.connectionOptions(format.parse("WIFI:T:WPA;S:Home;P:secret;;"))), {});
    assert.deepEqual(plain(format.connectionOptions(format.parse("WIFI:T:WPA;S:Hidden;P:secret;H:true;;"))), {
        hidden: true,
        security: "wpa-psk"
    });
    assert.deepEqual(plain(format.connectionOptions(format.parse("WIFI:T:nopass;S:Open;;"))), {
        security: "none"
    });
});

function qcamera(id, description, position = 0) {
    return { id, description, position };
}

test("camera filtering drops IR nodes and duplicate UVC nodes", () => {
    const devices = [
        qcamera("/dev/video0", "Integrated Camera: Integrated C"),
        qcamera("/dev/video2", "Integrated Camera: Integrated I"),
        qcamera("/dev/video4", "Camera 4k: Camera 4k"),
        qcamera("/dev/video98", "Integrated Camera: Integrated C"),
        qcamera("/dev/video99", "Integrated Camera: Integrated I")
    ];
    assert.deepEqual(plain(camera.filterCameras(devices)), [
        { id: "/dev/video0", description: "Integrated Camera: Integrated C", facing: "front" },
        { id: "/dev/video4", description: "Camera 4k: Camera 4k", facing: "rear" }
    ]);
});

test("camera position metadata wins over device names", () => {
    const devices = [
        qcamera("/dev/video0", "Camera A", 1),
        qcamera("/dev/video1", "Camera B", 2)
    ];
    const cameras = plain(camera.filterCameras(devices));
    assert.equal(cameras[0].facing, "rear");
    assert.equal(cameras[1].facing, "front");
    assert.equal(camera.preferenceValue(cameras[0]), "rear");
    assert.equal(camera.preferenceValue(cameras[1]), "front");
});

test("front and rear preferences resolve to the matching camera", () => {
    const devices = [
        qcamera("/dev/video0", "Integrated Camera: Integrated C"),
        qcamera("/dev/video4", "Camera 4k: Camera 4k")
    ];
    assert.equal(camera.resolveCamera(devices, "auto", "/dev/video0").id, "/dev/video0");
    assert.equal(camera.resolveCamera(devices, "front", "/dev/video4").id, "/dev/video0");
    assert.equal(camera.resolveCamera(devices, "rear", "/dev/video0").id, "/dev/video4");
    assert.equal(camera.resolveCamera(devices, "rear", "/dev/video0").facing, "rear");
    assert.equal(camera.resolveCamera([], "front", ""), null);
});

test("unknown-facing cameras use stable device preferences", () => {
    const devices = [
        qcamera("/dev/video0", "Alpha"),
        qcamera("/dev/video1", "Beta"),
        qcamera("/dev/video2", "Gamma")
    ];
    const cameras = plain(camera.filterCameras(devices));
    assert.equal(cameras[2].facing, "");
    assert.equal(camera.preferenceValue(cameras[2]), "id:/dev/video2");
    assert.equal(camera.resolveCamera(devices, "id:/dev/video2", "/dev/video0").id, "/dev/video2");
    assert.equal(camera.resolveCamera(devices, "id:/dev/missing", "/dev/video1").id, "/dev/video1");
    assert.equal(camera.resolveCamera(devices, "front", "/dev/video1").id, "/dev/video1");
});

test("device lookup returns the original MediaDevices entry", () => {
    const devices = [qcamera("/dev/video0", "Front"), qcamera("/dev/video4", "Rear")];
    assert.equal(camera.findDevice(devices, "/dev/video4"), devices[1]);
    assert.equal(camera.findDevice(devices, "/dev/missing"), null);
    assert.equal(camera.findDevice(devices, ""), null);
});
