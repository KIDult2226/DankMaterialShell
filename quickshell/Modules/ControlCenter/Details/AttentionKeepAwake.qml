pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Modules.ControlCenter.Widgets
import qs.Services
import qs.DCommon.Widgets

// Y900-specific Quick Settings section for the original AON gaze keep-awake
// service. Settings live in the same lenovoExtras plugin keys as the plugin
// settings page so the daemon, settings page and this widget stay in sync.
CcGroup {
    id: root

    readonly property string ctlPath: "/usr/local/bin/lenovo-extras-ctl"
    readonly property var intervals: ["1", "2", "3", "5", "10"]
    readonly property var labels: ["1 秒", "2 秒", "3 秒", "5 秒", "10 秒"]

    property bool ready: false
    property bool available: false
    property bool failed: false
    property bool busy: false
    property bool attentionEnabled: false
    property bool saving: false
    property string timeout: "3"
    property var attention: ({})

    function loadSettings() {
        const savedEnabled = PluginService.loadPluginData("lenovoExtras", "attentionEnabled", false);
        const savedTimeout = String(PluginService.loadPluginData("lenovoExtras", "attentionTimeout", "3"));
        attentionEnabled = !!savedEnabled;
        timeout = intervals.indexOf(savedTimeout) !== -1 ? savedTimeout : "3";
    }

    function attentionStatusText() {
        if (!ready)
            return "正在读取状态…";
        if (failed || !available)
            return "控制服务不可用";
        const att = attention || {};
        if (!att.active)
            return "已启用 · 等待 AON 服务启动";
        const state = String(att.state || "");
        if (state === "streaming") {
            if (att.inhibitor_held || att.gaze_detected)
                return "原厂 AON 注视中 · 已抑制息屏 · 移开视线 " + timeout + " 秒后释放";
            if (att.powered)
                return "原厂 AON 已上电 · 等待有效注视 · 移开视线 " + timeout + " 秒后释放";
            return "原厂 AON 运行中 · 移开视线 " + timeout + " 秒后释放";
        }
        if (state === "waiting")
            return "已启用 · 待机（锁屏/面板熄灭，AON 已下电）";
        if (state === "starting")
            return "原厂 AON 启动中";
        if (state === "error")
            return "原厂 AON 异常：" + String(att.last_error || "未知错误");
        return "原厂 AON 运行中";
    }

    function attentionDescription() {
        if (!attentionEnabled)
            return "使用原厂 AON 摄像头保持息屏抑制";
        return attentionStatusText();
    }

    function refreshStatus() {
        if (busy)
            return;
        busy = true;
        loadSettings();
        Proc.runCommand("lenovoExtras.quick.attention.status", [ctlPath, "status"], function(out, code) {
            root.busy = false;
            if (code !== 0) {
                root.failed = true;
                root.available = false;
                root.ready = true;
                return;
            }
            try {
                const state = JSON.parse(out);
                const att = state.attention || {};
                root.attention = att;
                root.available = !!att.available;
                root.failed = false;
                root.ready = true;
            } catch (e) {
                root.attention = ({});
                root.available = false;
                root.failed = true;
                root.ready = true;
            }
        }, 0, 5000, root);
    }

    function applyAttention(enable, releaseTimeout) {
        const nextEnabled = !!enable;
        const nextTimeout = intervals.indexOf(String(releaseTimeout)) !== -1 ? String(releaseTimeout) : "3";
        attentionEnabled = nextEnabled;
        timeout = nextTimeout;
        saving = true;
        PluginService.savePluginData("lenovoExtras", "attentionEnabled", nextEnabled);
        PluginService.savePluginData("lenovoExtras", "attentionTimeout", nextTimeout);
        Quickshell.execDetached([ctlPath, "attention", "apply", nextEnabled ? "1" : "0", nextTimeout]);
        applyTimer.restart();
    }


    onVisibleChanged: {
        if (visible)
            refreshStatus();
    }

    Component.onCompleted: {
        loadSettings();
        if (visible)
            refreshStatus();
    }

    Timer {
        id: applyTimer
        interval: 450
        repeat: false
        running: false
        onTriggered: {
            root.saving = false;
            root.refreshStatus();
        }
    }

    Timer {
        interval: 2000
        repeat: true
        running: root.visible
        onTriggered: root.refreshStatus()
    }

    CcListRow {
        visible: !root.ready || root.failed || !root.available
        iconName: root.ready && !root.failed && !root.available ? "visibility_off" : "error"
        title: "注视不息屏"
        subtitle: {
            if (!root.ready)
                return "正在读取状态…";
            if (root.failed)
                return "控制服务未连接，点按重试";
            return "原厂 AON 服务不可用";
        }
        clickable: root.ready
        onClicked: {
            if (!root.ready)
                return;
            root.ready = false;
            root.failed = false;
            root.refreshStatus();
        }
    }

    CcToggleRow {
        visible: root.ready && root.available
        iconName: "visibility"
        iconColor: checked ? Theme.primary : Theme.surfaceText
        text: "注视不息屏"
        checked: root.attentionEnabled
        toggling: root.saving
        description: root.attentionDescription()
        onToggled: checked => root.applyAttention(checked, root.timeout)
    }

    CcListRow {
        visible: root.ready && root.available && root.attentionEnabled
        title: "移开视线后释放"
        subtitle: "默认 3 秒；锁屏或面板熄灭时自动下电"
        DButtonGroup {
            anchors.verticalCenter: parent.verticalCenter
            size: "small"
            model: root.labels
            currentIndex: Math.max(0, root.intervals.indexOf(root.timeout))
            onSelectionChanged: (index, selected) => {
                if (selected && index !== currentIndex)
                    root.applyAttention(root.attentionEnabled, root.intervals[index]);
            }
        }
    }
}
