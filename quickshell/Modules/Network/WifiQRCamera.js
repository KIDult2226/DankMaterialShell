.pragma library

// QCameraDevice.Position: 0 Unspecified, 1 BackFace, 2 FrontFace.
function facingOf(device) {
    const position = Number(device?.position);
    if (position === 2)
        return "front";
    if (position === 1)
        return "rear";
    const description = String(device?.description ?? "");
    if (/front|user|selfie|face|integrated camera|sc820/i.test(description))
        return "front";
    if (/rear|back|world|environment|ov02b10|ov50|s5k/i.test(description))
        return "rear";
    return "";
}

function isInfrared(description) {
    return /infrared|\bir\b|integrated\s+i\b/i.test(description);
}

// MediaDevices lists every node of a UVC device (and symlinks), plus IR nodes.
// Keep one entry per physical camera, in enumeration order.
function filterCameras(devices) {
    const cameras = [];
    const seen = {};
    for (const device of devices || []) {
        const id = String(device?.id ?? "");
        if (!id)
            continue;
        const description = String(device?.description ?? "") || id;
        if (isInfrared(description))
            continue;
        if (seen[description])
            continue;
        seen[description] = true;
        cameras.push({
            id: id,
            description: description,
            facing: facingOf(device)
        });
    }

    if (cameras.length === 2) {
        const first = cameras[0];
        const second = cameras[1];
        if (first.facing && !second.facing)
            second.facing = first.facing === "front" ? "rear" : "front";
        else if (!first.facing && second.facing)
            first.facing = second.facing === "rear" ? "front" : "rear";
        else if (!first.facing && !second.facing) {
            first.facing = "front";
            second.facing = "rear";
        }
    }
    return cameras;
}

function preferenceValue(camera) {
    if (camera.facing === "front" || camera.facing === "rear")
        return camera.facing;
    return "id:" + camera.id;
}

function resolveCamera(devices, preference, defaultId) {
    const cameras = filterCameras(devices);
    if (cameras.length === 0)
        return null;
    const pref = String(preference ?? "");
    if (pref.indexOf("id:") === 0) {
        const id = pref.slice(3);
        const match = cameras.find(camera => camera.id === id);
        if (match)
            return match;
    } else if (pref === "front" || pref === "rear") {
        const match = cameras.find(camera => camera.facing === pref);
        if (match)
            return match;
    }
    if (defaultId) {
        const fallback = cameras.find(camera => camera.id === String(defaultId));
        if (fallback)
            return fallback;
    }
    return cameras[0];
}

function findDevice(devices, id) {
    if (!id)
        return null;
    for (const device of devices || []) {
        if (String(device?.id ?? "") === String(id))
            return device;
    }
    return null;
}
