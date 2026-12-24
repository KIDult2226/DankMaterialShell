pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Modules.ControlCenter.Widgets
import qs.DCommon.Widgets

CcGroup {
    id: root

    // This view has no settings store: display only the daemon's replies.
    property var policy: null
    property bool saving: false
    property bool failed: false
    readonly property var intervals: [1, 5, 10]
    readonly property var curves: ["standard", "soft"]

    function change(patch) {
        if (!channel.connected || !policy || saving)
            return;
        failed = false;
        saving = true;
        channel.write(JSON.stringify(patch) + "\n");
        channel.flush();
    }

    function disconnectView() {
        policy = null;
        saving = false;
        failed = true;
    }

    Socket {
        id: channel
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/tb522fu-ambient.sock"
        connected: root.visible
        onConnectionStateChanged: {
            if (!connected)
                root.disconnectView();
        }
        onError: root.disconnectView()
        parser: SplitParser {
            splitMarker: "\n"
            onRead: data => {
                const reply = JSON.parse(data);
                if (!root.policy || reply.ack !== undefined) {
                    root.saving = false;
                    root.failed = reply.ack === false;
                }
                root.policy = reply;
            }
        }
    }

    CcListRow {
        visible: !root.policy
        iconName: "brightness_auto"
        title: "自动亮度"
        subtitle: root.failed ? "服务未连接，点按重试" : "正在连接…"
        clickable: root.failed
        onClicked: {
            root.failed = false;
            channel.connected = true;
        }
    }

    CcToggleRow {
        visible: !!root.policy
        iconName: "brightness_auto"
        iconColor: checked ? Theme.primary : Theme.surfaceText
        text: "自动亮度"
        checked: root.policy?.enabled ?? false
        toggling: root.saving
        descriptionColor: root.failed ? Theme.error : Theme.surfaceVariantText
        description: {
            if (root.failed)
                return "未能保存，请重试";
            if (!checked)
                return "内屏亮度由你调节";
            return root.policy?.paused ? "已暂停，保持当前亮度" : "随环境光调节内屏，手动调节后暂停";
        }
        onToggled: checked => root.change({enabled: checked})
    }

    CcListRow {
        visible: root.policy?.enabled ?? false
        clickable: !root.saving
        active: root.policy?.paused ?? false
        iconName: active ? "play_arrow" : "pause"
        title: active ? "恢复自动亮度" : "暂停自动亮度"
        onClicked: root.change({paused: !root.policy.paused})
    }

    CcListRow {
        visible: !!root.policy
        title: "最短写入间隔"
        subtitle: "感光防抖固定为 350 毫秒"
        DButtonGroup {
            anchors.verticalCenter: parent.verticalCenter
            size: "small"
            model: root.intervals.map(n => n + " 秒")
            currentIndex: root.intervals.indexOf(root.policy?.interval)
            onSelectionChanged: (index, selected) => {
                if (selected && index !== currentIndex)
                    root.change({interval: root.intervals[index]});
            }
        }
    }

    CcListRow {
        visible: !!root.policy
        title: "感光曲线"
        subtitle: "柔和模式下，室内亮度变化更小"
        DButtonGroup {
            anchors.verticalCenter: parent.verticalCenter
            size: "small"
            model: ["标准", "柔和"]
            currentIndex: root.curves.indexOf(root.policy?.curve)
            onSelectionChanged: (index, selected) => {
                if (selected && index !== currentIndex)
                    root.change({curve: root.curves[index]});
            }
        }
    }
}
