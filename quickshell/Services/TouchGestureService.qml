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

    // Keep the action IDs in sync with scripts/niri-gestures-apply.
    readonly property var actionLabels: ({
            "maximize-column": I18n.tr("Maximize column"),
            "toggle-overview": I18n.tr("Toggle overview"),
            "close-window": I18n.tr("Close Window"),
            "fullscreen-window": I18n.tr("Fullscreen window"),
            "toggle-windowed-fullscreen": I18n.tr("Windowed fullscreen"),
            "move-column-left": I18n.tr("Move column left"),
            "move-column-right": I18n.tr("Move column right"),
            "move-window-to-workspace-up": I18n.tr("Move to workspace above"),
            "move-window-to-workspace-down": I18n.tr("Move to workspace below"),
            "focus-column-left": I18n.tr("Focus column left"),
            "focus-column-right": I18n.tr("Focus column right"),
            "scroll-column-left": I18n.tr("Scroll one column left without focusing"),
            "scroll-column-right": I18n.tr("Scroll one column right without focusing"),
            "focus-workspace-up": I18n.tr("Focus workspace above"),
            "focus-workspace-down": I18n.tr("Focus workspace below"),
            "focus-window-up": I18n.tr("Focus window up"),
            "focus-window-down": I18n.tr("Focus window down"),
            "consume-window-into-column": I18n.tr("Consume window into column"),
            "expel-window-from-column": I18n.tr("Expel window from column")
        })
    readonly property var actionNames: Object.keys(actionLabels)

    // Configurable 45-degree inward corner swipe actions (kept separate from fixed gestures).
    readonly property var cornerActionLabels: ({
            "": "无",
            "mark-shot": "区域截屏 (mark-shot)",
            "mark-shot-fullscreen": "全屏截屏 (mark-shot)",
            "transfer-shelf": "中转站 (Transfer Shelf)",
            "virtual-keyboard": "虚拟键盘",
            "clipboard": "剪贴板",
            "notification-center": "通知中心",
            "control-center": "控制中心",
            "launcher": "应用启动器",
            "toggle-overview": "切换概览",
            "close-window": "关闭窗口",
            "fullscreen-window": "全屏窗口",
            "maximize-column": "最大化列"
        })
    readonly property var cornerActionNames: Object.keys(cornerActionLabels)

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
    // App IDs exempted from fullscreen multi-finger passthrough (case-insensitive,
    // optional `.desktop` suffix stripped).
    property var fullscreenExemptApps: []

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

    function _validCornerAction(value) {
        const text = value === undefined || value === null ? "" : String(value);
        return root.cornerActionNames.includes(text) ? text : "";
    }

    function _normalizeAppId(appId) {
        return String(appId ?? "").trim().replace(/\.desktop$/i, "").toLowerCase();
    }

    function _normalizeExemptList(list) {
        if (!Array.isArray(list))
            return [];
        const seen = {};
        const out = [];
        for (let i = 0; i < list.length; i++) {
            const raw = String(list[i] ?? "").trim().replace(/\.desktop$/i, "");
            const key = raw.toLowerCase();
            if (!key || seen[key])
                continue;
            seen[key] = true;
            out.push(raw);
        }
        return out;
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
        root.cornerTopLeft = root._validCornerAction(adapter.cornerTopLeft);
        root.cornerTopRight = root._validCornerAction(adapter.cornerTopRight);
        root.cornerBottomLeft = root._validCornerAction(adapter.cornerBottomLeft);
        root.cornerBottomRight = root._validCornerAction(adapter.cornerBottomRight);
        root.fullscreenExemptApps = root._normalizeExemptList(adapter.fullscreenExemptApps);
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
        adapter.fullscreenExemptApps = root.fullscreenExemptApps.slice();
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

    function setCornerAction(key, action) {
        const allowed = ["cornerTopLeft", "cornerTopRight", "cornerBottomLeft", "cornerBottomRight"];
        if (!allowed.includes(key))
            return;
        const value = root._validCornerAction(action);
        if (root[key] === value)
            return;
        root[key] = value;
        root._persist();
        root.scheduleApply();
    }

    function isFullscreenExempt(appId) {
        const key = root._normalizeAppId(appId);
        if (!key)
            return false;
        return root.fullscreenExemptApps.some(item => root._normalizeAppId(item) === key);
    }

    function setFullscreenExempt(appId, exempt) {
        const cleaned = String(appId ?? "").trim().replace(/\.desktop$/i, "");
        const key = cleaned.toLowerCase();
        if (!key)
            return;
        const filtered = root.fullscreenExemptApps.filter(item => root._normalizeAppId(item) !== key);
        const next = exempt ? filtered.concat([cleaned]) : filtered;
        if (JSON.stringify(next) === JSON.stringify(root.fullscreenExemptApps))
            return;
        root.fullscreenExemptApps = next;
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
            property var fullscreenExemptApps: []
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
