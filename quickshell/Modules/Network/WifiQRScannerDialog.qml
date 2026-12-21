pragma ComponentBehavior: Bound

import QtQuick
import QtMultimedia
import Quickshell
import Quickshell.Io
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets
import qs.Services
import "WifiQRCamera.js" as WifiQRCamera
import "WifiQRFormat.js" as WifiQRFormat

DDialog {
    id: root

    signal dismissRequested
    signal passwordRequested(string ssid)

    readonly property var log: Log.scoped("WifiQRScanner")
    readonly property string defaultStatus: I18n.tr("Point the camera at a Wi-Fi QR code")

    maximumWidth: 460
    title: I18n.tr("Scan Wi-Fi QR code")
    supportingText: root.statusText
    contentSpacing: Theme.spacingM

    property bool scanning: false
    property bool frameDirReady: false
    property bool captureBusy: false
    property bool decoding: false
    property bool frameFileMayExist: false
    property string statusText: defaultStatus
    property string lastRejectedText: ""

    readonly property string frameDir: {
        const runtimeDir = Quickshell.env("XDG_RUNTIME_DIR");
        if (runtimeDir)
            return runtimeDir + "/dms/qrcode";
        const cacheHome = Quickshell.env("XDG_CACHE_HOME") || ((Quickshell.env("HOME") || "") + "/.cache");
        return cacheHome + "/dms/qrcode";
    }
    readonly property string framePath: frameDir + "/scan-" + Quickshell.processId + ".jpg"

    MediaDevices {
        id: mediaDevices
    }

    readonly property var cameras: WifiQRCamera.filterCameras(mediaDevices.videoInputs)
    readonly property string defaultCameraId: mediaDevices.defaultVideoInput ? String(mediaDevices.defaultVideoInput.id) : ""
    readonly property var activeCamera: WifiQRCamera.resolveCamera(mediaDevices.videoInputs, SettingsData.wifiQRCamera, defaultCameraId)
    readonly property bool hasCameraChoice: cameras.length > 1

    function facingLabel(facing) {
        if (facing === "front")
            return I18n.tr("Front camera");
        if (facing === "rear")
            return I18n.tr("Rear camera");
        return I18n.tr("Camera");
    }

    function cameraLabel(target) {
        if (!target)
            return I18n.tr("No camera");
        return target.facing ? facingLabel(target.facing) + " · " + target.description : target.description;
    }

    function showTransientStatus(message) {
        statusText = message;
        if (scanning)
            statusResetTimer.restart();
    }

    function startScanning() {
        if (scanning)
            return;
        if (!NetworkService.networkAvailable) {
            statusText = I18n.tr("Network service is unavailable");
            return;
        }
        if (!NetworkService.wifiEnabled) {
            statusText = I18n.tr("Wi-Fi is disabled");
            return;
        }
        if (cameras.length === 0 || !activeCamera) {
            statusText = I18n.tr("No camera found");
            return;
        }

        lastRejectedText = "";
        frameDirReady = false;
        captureBusy = false;
        decoding = false;
        frameFileMayExist = false;
        statusText = defaultStatus;
        scanning = true;
        applyCamera();
        mkdirProcess.running = true;
        Qt.callLater(() => {
            if (root.scanning && !camera.active)
                camera.active = true;
        });
    }

    function stopScanning() {
        statusResetTimer.stop();
        captureTimer.stop();
        stallTimer.stop();
        const wasScanning = scanning;
        scanning = false;
        frameDirReady = false;
        captureBusy = false;
        decoding = false;
        if (camera.active || wasScanning)
            camera.active = false;
        if (frameFileMayExist)
            deleteFrameFile();
    }

    function applyCamera() {
        const target = WifiQRCamera.resolveCamera(mediaDevices.videoInputs, SettingsData.wifiQRCamera, defaultCameraId);
        if (!target)
            return;
        const device = WifiQRCamera.findDevice(mediaDevices.videoInputs, target.id);
        if (!device)
            return;
        const currentId = camera.cameraDevice ? String(camera.cameraDevice.id) : "";
        if (currentId === target.id)
            return;
        camera.active = false;
        camera.cameraDevice = device;
        if (scanning) {
            Qt.callLater(() => {
                if (root.scanning)
                    camera.active = true;
            });
        }
    }

    function cycleCamera() {
        if (cameras.length < 2)
            return;
        const currentId = activeCamera ? activeCamera.id : "";
        let index = cameras.findIndex(item => item.id === currentId);
        if (index < 0)
            index = 0;
        const next = cameras[(index + 1) % cameras.length];
        if (!next)
            return;
        let preference = WifiQRCamera.preferenceValue(next);
        const resolved = WifiQRCamera.resolveCamera(mediaDevices.videoInputs, preference, defaultCameraId);
        if (!resolved || resolved.id !== next.id || preference === SettingsData.wifiQRCamera)
            preference = "id:" + next.id;
        SettingsData.set("wifiQRCamera", preference);
    }

    function deleteFrameFile() {
        frameFileMayExist = false;
        DMSService.sendRequest("network.delete-qrcode", {
            path: framePath
        }, () => {});
    }

    function requestCapture() {
        if (!scanning || !frameDirReady || captureBusy || decoding || !camera.active)
            return;
        if (!imageCapture.readyForCapture)
            return;
        captureBusy = true;
        frameFileMayExist = true;
        const requestId = imageCapture.captureToFile(framePath);
        if (requestId < 0) {
            captureBusy = false;
            frameFileMayExist = false;
            showTransientStatus(I18n.tr("Camera capture failed"));
            return;
        }
        stallTimer.restart();
    }

    function handleImageSaved(fileName) {
        stallTimer.stop();
        if (!scanning) {
            if (frameFileMayExist)
                deleteFrameFile();
            return;
        }
        decoding = true;
        DMSService.sendRequest("network.qrcode.decode", {
            path: fileName
        }, response => {
            decoding = false;
            captureBusy = false;
            if (!scanning)
                return;
            frameFileMayExist = !!response.error;
            if (response.error) {
                log.warn("QR decode failed:", response.error);
                return;
            }
            const text = response.result?.text || "";
            if (text.length > 0)
                handleDecodedText(text);
        }, 3000);
    }

    function handleDecodedText(text) {
        const parsed = WifiQRFormat.parse(text);
        if (!parsed) {
            if (text !== lastRejectedText) {
                lastRejectedText = text;
                showTransientStatus(I18n.tr("Scanned QR code is not a Wi-Fi network"));
            }
            return;
        }
        if (parsed.security === "wep") {
            if (text !== lastRejectedText) {
                lastRejectedText = text;
                showTransientStatus(I18n.tr("WEP networks are not supported"));
            }
            return;
        }
        if (parsed.enterprise) {
            if (text !== lastRejectedText) {
                lastRejectedText = text;
                showTransientStatus(I18n.tr("Enterprise Wi-Fi QR codes need manual setup"));
            }
            return;
        }
        if (parsed.security === "unknown") {
            if (text !== lastRejectedText) {
                lastRejectedText = text;
                showTransientStatus(I18n.tr("Unsupported Wi-Fi QR code"));
            }
            return;
        }

        lastRejectedText = "";
        const known = (NetworkService.wifiNetworks || []).find(network => network.ssid === parsed.ssid);
        const saved = known?.saved === true || (NetworkService.savedWifiNetworks || []).some(network => network.ssid === parsed.ssid);
        if (parsed.secured && !parsed.password && !saved) {
            stopScanning();
            passwordRequested(parsed.ssid);
            return;
        }
        if (NetworkService.currentWifiSSID === parsed.ssid && NetworkService.wifiConnected) {
            stopScanning();
            ToastService.showInfo(I18n.tr("Already connected to %1").arg(parsed.ssid));
            dismissRequested();
            return;
        }
        if (NetworkService.isWifiConnecting) {
            showTransientStatus(I18n.tr("A Wi-Fi connection is already in progress"));
            return;
        }

        stopScanning();
        NetworkService.connectToWifi(parsed.ssid, parsed.password, WifiQRFormat.connectionOptions(parsed));
        ToastService.showInfo(I18n.tr("Connecting to %1").arg(parsed.ssid));
        dismissRequested();
    }

    CaptureSession {
        id: captureSession
        camera: Camera {
            id: camera
            active: false
            onErrorOccurred: (error, errorString) => {
                if (!root.scanning)
                    return;
                root.stopScanning();
                root.statusText = I18n.tr("Camera unavailable: %1").arg(errorString || I18n.tr("unknown error"));
            }
        }
        imageCapture: ImageCapture {
            id: imageCapture
            fileFormat: ImageCapture.JPEG
            quality: ImageCapture.NormalQuality
            onReadyForCaptureChanged: ready => {
                if (ready && root.scanning && root.frameDirReady)
                    root.requestCapture();
            }
            onImageSaved: (id, fileName) => root.handleImageSaved(fileName)
            onErrorOccurred: (id, error, errorString) => {
                root.stallTimer.stop();
                root.captureBusy = false;
                root.log.warn("ImageCapture error:", error, errorString);
                root.showTransientStatus(I18n.tr("Camera capture failed: %1").arg(errorString || I18n.tr("unknown error")));
            }
        }
        videoOutput: cameraPreview
    }

    Item {
        id: previewContainer

        width: parent.width
        height: Math.round(width * 9 / 16)

        RoundedClip {
            anchors.fill: parent
            radius: Theme.cornerRadiusM

            Rectangle {
                anchors.fill: parent
                color: Theme.surfaceContainerHighest
            }

            VideoOutput {
                id: cameraPreview
                anchors.fill: parent
                fillMode: VideoOutput.PreserveAspectCrop
                visible: camera.active
            }

            DIcon {
                anchors.centerIn: parent
                name: "photo_camera"
                size: 48
                color: Theme.surfaceVariantText
                visible: !camera.active
            }

            Rectangle {
                anchors.centerIn: parent
                width: Math.round(parent.width * 0.56)
                height: width
                color: "transparent"
                border.width: 2
                border.color: Theme.primary
                radius: Theme.cornerRadiusM
                opacity: camera.active ? 0.9 : 0.35
            }
        }
    }

    Timer {
        id: captureTimer
        interval: 250
        repeat: true
        onTriggered: root.requestCapture()
    }

    Timer {
        id: stallTimer
        interval: 4000
        repeat: false
        onTriggered: {
            if (!root.captureBusy)
                return;
            root.captureBusy = false;
            root.log.warn("Camera capture timed out");
        }
    }

    Timer {
        id: statusResetTimer
        interval: 2500
        repeat: false
        onTriggered: {
            if (root.scanning)
                root.statusText = root.defaultStatus;
        }
    }

    Process {
        id: mkdirProcess
        command: ["mkdir", "-p", root.frameDir]
        onExited: exitCode => {
            if (!root.scanning)
                return;
            if (exitCode !== 0) {
                root.stopScanning();
                root.statusText = I18n.tr("Could not prepare the scanner folder");
                return;
            }
            root.frameDirReady = true;
            captureTimer.start();
        }
    }

    Connections {
        target: SettingsData

        function onWifiQRCameraChanged() {
            if (root.scanning)
                root.applyCamera();
        }
    }

    Component.onDestruction: stopScanning()

    headerActions: [
        DActionButton {
            visible: root.hasCameraChoice
            iconName: "cameraswitch"
            Accessible.name: I18n.tr("Switch camera")
            tooltipText: I18n.tr("Switch camera")
            iconSize: Theme.iconSize - 4
            iconColor: Theme.surfaceText
            onClicked: root.cycleCamera()
        }
    ]

    actions: [
        DButton {
            text: I18n.tr("Cancel")
            variant: "text"
            onClicked: root.rejected()
        }
    ]
}
