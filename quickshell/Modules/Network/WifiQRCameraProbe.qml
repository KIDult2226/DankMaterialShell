pragma ComponentBehavior: Bound

import QtQuick
import QtMultimedia
import qs.Common
import "WifiQRCamera.js" as WifiQRCamera

Item {
    id: root
    visible: false

    MediaDevices {
        id: mediaDevices
    }

    readonly property var cameras: WifiQRCamera.filterCameras(mediaDevices.videoInputs)
    readonly property string defaultCameraId: mediaDevices.defaultVideoInput ? String(mediaDevices.defaultVideoInput.id) : ""
    readonly property var activeCamera: WifiQRCamera.resolveCamera(mediaDevices.videoInputs, SettingsData.wifiQRCamera, defaultCameraId)
    readonly property var cameraOptions: {
        const labels = [I18n.tr("Auto")];
        for (const item of cameras)
            labels.push(shortLabel(item));
        return labels;
    }
    readonly property var cameraOptionValues: {
        const values = ["auto"];
        for (const item of cameras)
            values.push(WifiQRCamera.preferenceValue(item));
        return values;
    }

    function shortLabel(item) {
        if (item.facing === "front")
            return I18n.tr("Front camera");
        if (item.facing === "rear")
            return I18n.tr("Rear camera");
        return item.description;
    }
}
