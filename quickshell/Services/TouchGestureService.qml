pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services

Singleton {
    id: root

    readonly property string configPath: Paths.strip(Paths.config) + "/touch-gestures.json"
    readonly property string niriConfigPath: (Quickshell.env("XDG_CONFIG_HOME") || Paths.strip(Paths.home) + "/.config") + "/niri/cfg/gestures.kdl"
    readonly property string generatorPath: Theme.shellDir + "/scripts/niri-gestures-apply"

    // Actions accepted by the niri fork's gesture blocks. Keep in sync with the
    // wrapper and with the dropdowns in TouchGesturesTab.qml.
    readonly property var actionNames: ["maximize-column", "toggle-overview", "close-window", "fullscreen-window", "toggle-windowed-fullscreen", "move-column-left", "move-column-right", "move-window-to-workspace-up", "move-window-to-workspace-down", "focus-column-left", "focus-column-right", "focus-workspace-up", "focus-workspace-down", "focus-window-down", "focus-window-up", "consume-window-into-column", "expel-window-from-column"]

    property bool enabled: true
    property bool osdEnabled: true
    property bool autoRotate: false
    property int fingers: 3
    property string tap: "maximize-column"
    property string tapMore: "toggle-overview"
    property string swipeMoreDown: "close-window"
    property string swipeMoreUp: "fullscreen-window"
    property bool horizontalSwipe: true
    property string holdLeft: "move-column-left"
    property string holdRight: "move-column-right"
    property string holdUp: "move-window-to-workspace-up"
    property string holdDown: "move-window-to-workspace-down"
    property string edgeLeft: "focus-column-left"
    property string edgeRight: "focus-column-right"
    property string edgeTop: ""
    property string edgeBottom: ""
    // Bottom-edge swipe drives the Overview continuously (finger-following) instead of
    // firing the bound action once past the trigger distance.
    property bool edgeBottomContinuous: true
    property string cornerTopLeft: ""
    property string cornerTopRight: ""
    property string cornerBottomLeft: ""
    property string cornerBottomRight: ""

    // Live niri-rotate.service state, only queried when the settings page opens.
    property bool autoRotateActive: false
    property bool autoRotateKnown: false

    property bool _applyQueued: false
    property string _rotateStatus: ""
    property string _applyError: ""

    function _validAction(value, fallback, allowEmpty) {
        const text = value === undefined || value === null ? "" : String(value);
        if (text === "")
            return allowEmpty ? "" : fallback;
        return root.actionNames.includes(text) ? text : fallback;
    }

    function _applyLoaded() {
        root.enabled = adapter.enabled !== false;
        root.osdEnabled = adapter.osdEnabled !== false;
        root.autoRotate = adapter.autoRotate === true;
        root.fingers = adapter.fingers === 4 ? 4 : 3;
        root.tap = root._validAction(adapter.tap, "maximize-column", true);
        root.tapMore = root._validAction(adapter.tapMore, "toggle-overview", true);
        root.swipeMoreDown = root._validAction(adapter.swipeMoreDown, "close-window", true);
        root.swipeMoreUp = root._validAction(adapter.swipeMoreUp, "fullscreen-window", true);
        root.horizontalSwipe = adapter.horizontalSwipe !== false;
        root.holdLeft = root._validAction(adapter.holdLeft, "move-column-left", true);
        root.holdRight = root._validAction(adapter.holdRight, "move-column-right", true);
        root.holdUp = root._validAction(adapter.holdUp, "move-window-to-workspace-up", true);
        root.holdDown = root._validAction(adapter.holdDown, "move-window-to-workspace-down", true);
        root.edgeLeft = root._validAction(adapter.edgeLeft, "focus-column-left", true);
        root.edgeRight = root._validAction(adapter.edgeRight, "focus-column-right", true);
        root.edgeTop = root._validAction(adapter.edgeTop, "", true);
        root.edgeBottom = root._validAction(adapter.edgeBottom, "", true);
        root.edgeBottomContinuous = adapter.edgeBottomContinuous !== false;
        root.cornerTopLeft = root._validAction(adapter.cornerTopLeft, "", true);
        root.cornerTopRight = root._validAction(adapter.cornerTopRight, "", true);
        root.cornerBottomLeft = root._validAction(adapter.cornerBottomLeft, "", true);
        root.cornerBottomRight = root._validAction(adapter.cornerBottomRight, "", true);
        if (!root.autoRotateKnown)
            root.autoRotateActive = root.autoRotate;
    }

    function _persist() {
        adapter.enabled = root.enabled;
        adapter.osdEnabled = root.osdEnabled;
        adapter.autoRotate = root.autoRotate;
        adapter.fingers = root.fingers;
        adapter.tap = root.tap;
        adapter.tapMore = root.tapMore;
        adapter.swipeMoreDown = root.swipeMoreDown;
        adapter.swipeMoreUp = root.swipeMoreUp;
        adapter.horizontalSwipe = root.horizontalSwipe;
        adapter.holdLeft = root.holdLeft;
        adapter.holdRight = root.holdRight;
        adapter.holdUp = root.holdUp;
        adapter.holdDown = root.holdDown;
        adapter.edgeLeft = root.edgeLeft;
        adapter.edgeRight = root.edgeRight;
        adapter.edgeTop = root.edgeTop;
        adapter.edgeBottom = root.edgeBottom;
        adapter.edgeBottomContinuous = root.edgeBottomContinuous;
        adapter.cornerTopLeft = root.cornerTopLeft;
        adapter.cornerTopRight = root.cornerTopRight;
        adapter.cornerBottomLeft = root.cornerBottomLeft;
        adapter.cornerBottomRight = root.cornerBottomRight;
        fileView.writeAdapter();
    }

    function scheduleApply() {
        applyTimer.restart();
    }

    function apply() {
        root._persist();
        if (applyProcess.running) {
            root._applyQueued = true;
            return;
        }
        root._applyQueued = false;
        applyProcess.running = true;
    }

    function setEnabled(value) {
        if (root.enabled === value)
            return;
        root.enabled = value;
        root._persist();
        root.scheduleApply();
    }

    function setOsdEnabled(value) {
        if (root.osdEnabled === value)
            return;
        root.osdEnabled = value;
        root._persist();
        root.scheduleApply();
    }

    function setFingers(value) {
        const count = Number(value) === 4 ? 4 : 3;
        if (root.fingers === count)
            return;
        root.fingers = count;
        root._persist();
        root.scheduleApply();
    }

    function setAction(key, action) {
        const value = root._validAction(action, "", true);
        if (root[key] === value)
            return;
        root[key] = value;
        root._persist();
        root.scheduleApply();
    }

    function setEdgeBottomContinuous(value) {
        if (root.edgeBottomContinuous === value)
            return;
        root.edgeBottomContinuous = value;
        root._persist();
        root.scheduleApply();
    }

    function setHorizontalSwipe(value) {
        if (root.horizontalSwipe === value)
            return;
        root.horizontalSwipe = value;
        root._persist();
        root.scheduleApply();
    }

    function setAutoRotate(value) {
        root.autoRotate = value;
        root._persist();
        root.autoRotateActive = value;
        root.autoRotateKnown = true;
        rotateProcess.command = ["systemctl", "--user", value ? "enable" : "disable", "--now", "niri-rotate.service"];
        rotateProcess.running = true;
    }

    function refreshAutoRotate() {
        if (statusProcess.running)
            return;
        statusProcess.running = true;
    }

    FileView {
        id: fileView

        path: root.configPath
        printErrors: false
        onLoaded: root._applyLoaded()
        onLoadFailed: error => {
            if (error !== 2)
                return;
            root._persist();
        }

        JsonAdapter {
            id: adapter

            property bool enabled: true
            property bool osdEnabled: true
            property bool autoRotate: false
            property int fingers: 3
            property string tap: "maximize-column"
            property string tapMore: "toggle-overview"
            property string swipeMoreDown: "close-window"
            property string swipeMoreUp: "fullscreen-window"
            property bool horizontalSwipe: true
            property string holdLeft: "move-column-left"
            property string holdRight: "move-column-right"
            property string holdUp: "move-window-to-workspace-up"
            property string holdDown: "move-window-to-workspace-down"
            property string edgeLeft: "focus-column-left"
            property string edgeRight: "focus-column-right"
            property string edgeTop: ""
            property string edgeBottom: ""
            property bool edgeBottomContinuous: true
            property string cornerTopLeft: ""
            property string cornerTopRight: ""
            property string cornerBottomLeft: ""
            property string cornerBottomRight: ""
        }
    }

    Timer {
        id: applyTimer

        interval: 120
        repeat: false
        onTriggered: root.apply()
    }

    Process {
        id: applyProcess

        command: ["sh", root.generatorPath]

        stderr: StdioCollector {
            onStreamFinished: root._applyError = text || ""
        }

        onExited: exitCode => {
            if (exitCode !== 0) {
                const detail = root._applyError.trim();
                ToastService.showError(I18n.tr("Could not write the niri gesture config"), detail);
            }
            if (root._applyQueued) {
                root._applyQueued = false;
                root.apply();
            }
        }
    }

    Process {
        id: statusProcess

        command: ["systemctl", "--user", "is-enabled", "niri-rotate.service"]

        stdout: StdioCollector {
            onStreamFinished: root._rotateStatus = (text || "").trim()
        }

        onExited: {
            root.autoRotateActive = root._rotateStatus === "enabled" || root._rotateStatus === "enabled-runtime";
            root.autoRotateKnown = true;
        }
    }

    Process {
        id: rotateProcess

        stderr: StdioCollector {
            onStreamFinished: root._rotateStatus = (text || "").trim()
        }

        onExited: exitCode => {
            if (exitCode === 0) {
                root.autoRotateActive = root.autoRotate;
                root.autoRotateKnown = true;
                return;
            }
            ToastService.showError(I18n.tr("Could not change auto-rotate"), root._rotateStatus);
            root.refreshAutoRotate();
        }
    }
}
