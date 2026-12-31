import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets

Item {
    id: root

    property var parentModal: null
    property bool pageActive: visible

    readonly property bool touchPreviewTop: TouchGestureService.enabled
    readonly property bool touchPreviewBottom: TouchGestureService.enabled
    readonly property bool touchPreviewLeft: TouchGestureService.enabled
    readonly property bool touchPreviewRight: TouchGestureService.enabled
    readonly property bool touchPreviewCornerTopLeft: TouchGestureService.enabled && TouchGestureService.cornerTopLeft !== ""
    readonly property bool touchPreviewCornerTopRight: TouchGestureService.enabled && TouchGestureService.cornerTopRight !== ""
    readonly property bool touchPreviewCornerBottomLeft: TouchGestureService.enabled && TouchGestureService.cornerBottomLeft !== ""
    readonly property bool touchPreviewCornerBottomRight: TouchGestureService.enabled && TouchGestureService.cornerBottomRight !== ""
    readonly property bool touchPreviewAny: touchPreviewTop || touchPreviewBottom || touchPreviewLeft || touchPreviewRight || touchPreviewCornerTopLeft || touchPreviewCornerTopRight || touchPreviewCornerBottomLeft || touchPreviewCornerBottomRight
    readonly property bool touchPreviewDrawable: root.pageActive && touchPreviewAny && root._edgePreviewWidth > 0

    property bool _edgePreviewHeld: false
    property bool _edgePreviewActive: false
    property real _edgePreviewOpacity: 0
    property real _edgePreviewWidth: 0

    function _holdEdgePreview() {
        if (!root.pageActive)
            return;
        edgePreviewHoldTimer.stop();
        edgePreviewFade.stop();
        root._edgePreviewHeld = true;
        root._edgePreviewActive = true;
        root._edgePreviewOpacity = 1;
    }

    function _flashEdgePreview() {
        edgePreviewHoldTimer.stop();
        edgePreviewFade.stop();
        root._edgePreviewHeld = false;
        if (!root.touchPreviewDrawable) {
            root._edgePreviewActive = false;
            root._edgePreviewOpacity = 0;
            return;
        }
        root._edgePreviewActive = true;
        root._edgePreviewOpacity = 1;
        edgePreviewHoldTimer.restart();
    }

    function _dismissEdgePreview() {
        edgePreviewHoldTimer.stop();
        edgePreviewFade.stop();
        root._edgePreviewHeld = false;
        root._edgePreviewActive = false;
        root._edgePreviewOpacity = 0;
    }

    readonly property var edgeZoneStore: ({
            "hasSetting": key => key === "edgeZoneWidth",
            "isDefault": keys => keys.every(key => key !== "edgeZoneWidth" || TouchGestureService.edgeZoneWidth === TouchGestureService.defaultEdgeZoneWidth),
            "resetToDefault": keys => keys.forEach(key => {
                if (key === "edgeZoneWidth") {
                    TouchGestureService.setEdgeZoneWidth(TouchGestureService.defaultEdgeZoneWidth);
                    root._flashEdgePreview();
                }
            })
        })

    onPageActiveChanged: {
        if (!pageActive)
            root._dismissEdgePreview();
    }

    onVisibleChanged: {
        if (!visible)
            root._dismissEdgePreview();
    }

    onTouchPreviewDrawableChanged: {
        if (!touchPreviewDrawable && !root._edgePreviewHeld)
            root._dismissEdgePreview();
    }

    readonly property var cornerOptions: TouchGestureService.cornerActionNames.map(name => ({
                "value": name,
                "label": TouchGestureService.cornerActionLabels[name] ?? name
            }))
    readonly property var cornerOptionLabels: cornerOptions.map(item => item.label)
    readonly property var cornerOptionValues: cornerOptions.map(item => item.value)

    readonly property var guideGroups: [
        {
            "key": "desktop",
            "title": "桌面多指手势",
            "icon": "pan_tool",
            "settingKey": "touchGesturesGuideDesktop",
            "items": [
                {
                    "kind": "columns",
                    "fingers": 3,
                    "badge": "3指",
                    "title": "三指左右滑动 · 列队列滚动",
                    "description": "左右滑动整个列队列，松手自然吸附到最近一列。"
                },
                {
                    "kind": "workspaces",
                    "fingers": 3,
                    "badge": "3指",
                    "title": "三指上下滑动 · 工作区滚动",
                    "description": "三指上滑到下一个工作区，下滑返回。松手前滑回原位可取消。"
                },
                {
                    "kind": "holdmove",
                    "fingers": 3,
                    "badge": "3指按住",
                    "title": "三指停顿后滑动 · 挪动窗口",
                    "description": "三指按住约 0.4 秒再滑：左右移动当前列顺序，上下跨工作区移动窗口。"
                },
                {
                    "kind": "pinchoverview",
                    "fingers": 3,
                    "badge": "3指捏合",
                    "title": "三指捏合 · 连续展开概览",
                    "description": "三指分开落下，再向中间收拢约四分之一。中指可以停在原位。"
                },
                {
                    "kind": "resize",
                    "fingers": 4,
                    "badge": "4指",
                    "title": "四指左右滑动 · 调整窗口宽度",
                    "description": "实时调整平铺或浮动窗口宽度，松手保留宽度。"
                },
                {
                    "kind": "fullscreen",
                    "fingers": 4,
                    "badge": "4指",
                    "title": "四指上滑 · 进入全屏",
                    "description": "普通窗口四指上滑一次进入全屏（浮动窗口同样适用）。"
                },
                {
                    "kind": "close",
                    "fingers": 4,
                    "badge": "4-5指",
                    "title": "四指 / 五指下滑 · 渐进关闭 / 退全屏",
                    "description": "下滑关闭窗口，松手前滑回可取消；全屏时先退回普通窗口，再下滑关闭。"
                },
                {
                    "kind": "pinch",
                    "fingers": 4,
                    "badge": "4-5指",
                    "title": "四指 / 五指向内收拢、向外扩张",
                    "description": "收拢关闭窗口（全屏时先退回窗口），张开设全屏。"
                },
                {
                    "kind": "tap",
                    "fingers": 4,
                    "badge": "4指",
                    "title": "四指轻点 · 最大化 / 恢复宽度",
                    "description": "在最大化与此前列宽之间来回切换。"
                },
                {
                    "kind": "doubletap",
                    "fingers": 4,
                    "badge": "4指",
                    "title": "四指双击 · 浮动 / 退出浮动",
                    "description": "四指一起轻点两次，间隔不超过约 0.38 秒，在浮动与平铺间切换。"
                }
            ]
        },
        {
            "key": "overview",
            "title": "概览内手势",
            "icon": "grid_view",
            "settingKey": "touchGesturesGuideOverview",
            "items": [
                {
                    "kind": "pinchoverview",
                    "outward": true,
                    "fingers": 3,
                    "badge": "3指张开",
                    "title": "三指向外张开 · 退出概览",
                    "description": "三指靠拢落下，再向外张开约四分之一，返回桌面。"
                },
                {
                    "kind": "overviewclose2",
                    "fingers": 2,
                    "badge": "2指",
                    "title": "双指在窗口卡片上滑 · 关闭窗口",
                    "description": "在概览卡片区域双指上滑，窗口随手指渐进关闭且不退出概览。"
                },
                {
                    "kind": "overviewclose4",
                    "fingers": 4,
                    "badge": "4-5指",
                    "title": "四指 / 五指关闭概览窗口",
                    "description": "在概览卡片区域下滑或向内收拢约四分之一，松手关闭卡片，滑回可取消。"
                }
            ]
        },
        {
            "key": "edge",
            "title": "边缘、小白条与全屏手势",
            "icon": "dock_to_bottom",
            "settingKey": "touchGesturesGuideEdge",
            "items": [
                {
                    "kind": "overview",
                    "fingers": 1,
                    "badge": "底边",
                    "title": "底部边缘上滑 · 连续呼出概览",
                    "description": "从屏幕底边向上滑。Dock 展开时，从图标两侧的空白处起滑。"
                },
                {
                    "kind": "bottomdouble",
                    "fingers": 1,
                    "badge": "全屏底边",
                    "title": "全屏两次底边上滑 · 进入概览",
                    "description": "全屏时隐藏小白条；首次上滑显示提示，2 秒内再滑进入概览。"
                },
                {
                    "kind": "pilldock",
                    "fingers": 1,
                    "badge": "小白条",
                    "title": "长按小白条 · 呼出 Dock",
                    "description": "底部 Dock 关闭后折叠为小白条，按住约 0.32 秒展开 Dock。"
                },
                {
                    "kind": "pillswitch",
                    "fingers": 1,
                    "badge": "小白条",
                    "title": "小白条左右滑 · 切换相邻列",
                    "description": "滑一次切换一次：左滑把右边窗口向左拉进来，右滑切回左边窗口。"
                },
                {
                    "kind": "bottomkbd",
                    "fingers": 2,
                    "badge": "底边2指",
                    "title": "双指底边上滑 · 开关虚拟键盘",
                    "description": "在终端/游戏等未自动弹出键盘的场景，双指从底边上滑切换软键盘。"
                },
                {
                    "kind": "edge",
                    "fingers": 1,
                    "badge": "左右边缘",
                    "title": "左右边缘单指滑动 · 列队列滚动",
                    "description": "从左右边缘向内滑动跟手滚列，队列尽头轻微跟随并回弹。"
                },
                {
                    "kind": "top",
                    "fingers": 1,
                    "badge": "全屏顶边",
                    "title": "全屏顶边两次下滑 · 显示顶栏",
                    "description": "第一次下滑出现提示，2 秒内再次下滑显示顶栏；顶栏停留 5 秒，期间可点击胶囊按钮。"
                }
            ]
        }
    ]

    SettingsPage {
        id: settingsColumn

        SettingsNoteRow {
            width: parent.width
            paintBackground: false
            visible: !CompositorService.isNiri
            text: "触摸手势需要带触摸屏手势支持的 niri。设置仍会保存，但当前合成器不会执行固定手势。"
        }

        SettingsDeferred {
            SettingsCard {
                tab: "touch_gestures"
                tags: ["touch", "gesture", "touchscreen", "enable", "osd", "feedback", "fixed"]
                title: "触摸手势"
                settingKey: "touchGesturesGeneral"
                iconName: "touch_app"

                SettingsToggleRow {
                    tags: ["touch", "gesture", "touchscreen", "enable", "disable"]
                    settingKey: "touchGesturesEnabled"
                    resetKeys: []
                    text: "启用触摸手势"
                    description: "边缘滑动、三指/四指/五指手势与手指示意"
                    checked: TouchGestureService.enabled
                    onToggled: checked => TouchGestureService.setEnabled(checked)
                }

                SettingsToggleRow {
                    tags: ["touch", "gesture", "osd", "feedback", "label", "announce"]
                    settingKey: "touchGesturesOsd"
                    resetKeys: []
                    text: "显示手势提示"
                    description: "显示全屏再次上滑提示和支持提示的四角动作"
                    checked: TouchGestureService.osdEnabled
                    onToggled: checked => TouchGestureService.setOsdEnabled(checked)
                }

                SettingsRow {
                    tags: ["touch", "gesture", "apply", "niri", "config", "reload"]
                    title: "应用到 niri"
                    subtitle: "更改会自动应用；手势开关、四角动作与全屏多指透传白名单将同步写入 %1".arg(Paths.shortenHome(TouchGestureService.niriConfigPath))
                    clickable: true
                    showChevron: true
                    onClicked: TouchGestureService.apply()
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                tab: "touch_gestures"
                tags: ["touch", "gesture", "edge", "corner", "zone", "hot", "width", "logical", "pixel", "reserve", "priority", "dock", "keyboard"]
                title: "屏幕边缘热区"
                settingKey: "touchGesturesEdges"
                iconName: "border_style"
                enabled: TouchGestureService.enabled

                SettingsSliderRow {
                    id: edgeZoneRow

                    tags: ["touch", "gesture", "edge", "corner", "zone", "hot", "width", "logical", "pixel", "reserve", "priority", "dock", "keyboard"]
                    settingKey: "touchGesturesEdgeZoneWidth"
                    resetStore: root.edgeZoneStore
                    resetKeys: ["edgeZoneWidth"]
                    text: "边缘热区宽度"
                    description: "已绑定的屏幕边缘和角落优先占用从边缘向内的逻辑像素，全屏顶边手势也使用此宽度；0 关闭边缘/角落识别但保留绑定，默认 12 px。"
                    minimumLabel: "关闭"
                    unit: " px"
                    minimum: 0
                    maximum: 48
                    step: 1
                    value: TouchGestureService.edgeZoneWidth
                    Component.onCompleted: root._edgePreviewWidth = currentValue
                    onCurrentValueChanged: root._edgePreviewWidth = currentValue
                    onSliderValueChanged: value => TouchGestureService.setEdgeZoneWidth(value, false)
                    onSliderDragFinished: value => {
                        TouchGestureService.setEdgeZoneWidth(value);
                        if (!root._edgePreviewHeld)
                            root._flashEdgePreview();
                    }
                    onDraggingChanged: {
                        if (dragging)
                            root._holdEdgePreview();
                        else if (root._edgePreviewHeld)
                            root._flashEdgePreview();
                    }
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                tab: "touch_gestures"
                tags: ["touch", "gesture", "corner", "diagonal", "mark-shot", "transfer"]
                title: "单指从任一角斜向内滑（需先选择动作）"
                settingKey: "touchGesturesCorners"
                iconName: "crop_free"

                TouchGestureDemo {
                    width: parent ? parent.width : 282
                    height: 120
                    kind: "corner"
                    fingerCount: 1
                }

                SettingsDropdownRow {
                    text: "左上角斜向内滑"
                    description: "从左上角向右下 45° 滑入"
                    emptyText: "无"
                    options: root.cornerOptionLabels
                    optionValues: root.cornerOptionValues
                    currentValue: TouchGestureService.cornerTopLeft
                    onValueChanged: value => TouchGestureService.setCornerAction("cornerTopLeft", value)
                }

                SettingsDropdownRow {
                    text: "右上角斜向内滑"
                    description: "从右上角向左下 45° 滑入"
                    emptyText: "无"
                    options: root.cornerOptionLabels
                    optionValues: root.cornerOptionValues
                    currentValue: TouchGestureService.cornerTopRight
                    onValueChanged: value => TouchGestureService.setCornerAction("cornerTopRight", value)
                }

                SettingsDropdownRow {
                    text: "左下角斜向内滑"
                    description: "从左下角向右上 45° 滑入"
                    emptyText: "无"
                    options: root.cornerOptionLabels
                    optionValues: root.cornerOptionValues
                    currentValue: TouchGestureService.cornerBottomLeft
                    onValueChanged: value => TouchGestureService.setCornerAction("cornerBottomLeft", value)
                }

                SettingsDropdownRow {
                    text: "右下角斜向内滑"
                    description: "从右下角向左上 45° 滑入"
                    emptyText: "无"
                    options: root.cornerOptionLabels
                    optionValues: root.cornerOptionValues
                    currentValue: TouchGestureService.cornerBottomRight
                    onValueChanged: value => TouchGestureService.setCornerAction("cornerBottomRight", value)
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                tab: "touch_gestures"
                tags: ["touch", "gesture", "fullscreen", "passthrough", "whitelist", "desktop"]
                title: "全屏多指透传白名单"
                settingKey: "touchGesturesFullscreenPassthrough"
                iconName: "fullscreen"

                SettingsNoteRow {
                    width: parent.width
                    paintBackground: false
                    text: "说明：默认全屏时由 niri 接管 3/4/5 指手势（方便随时退出全屏）；下方白名单默认关闭，开启某个应用后，该应用全屏时才将 3/4/5 指触摸手势完整透传给应用（适合画板、游戏等使用原生多指手势）。"
                }

                SettingsNavRow {
                    iconName: "fullscreen"
                    title: "全屏多指透传白名单"
                    hint: (TouchGestureService.fullscreenPassthroughApps?.length ?? 0) > 0
                        ? "点击进入管理白名单（当前透传 %1 个应用）".arg(TouchGestureService.fullscreenPassthroughApps.length)
                        : "点击进入选择全屏时透传 3/4/5 指触摸的应用（当前未开启透传）"
                    onClicked: keyboard => root.parentModal?.navigateTo("touch_gestures_exempt", keyboard)
                }
            }
        }

        Repeater {
            model: root.guideGroups

            delegate: SettingsDeferred {
                id: groupDeferred

                required property var modelData

                SettingsCard {
                    tab: "touch_gestures"
                    tags: ["touch", "gesture", "guide", "demo", "fixed", "touchscreen"]
                    title: "固定手势说明与演示 · %1".arg(groupDeferred.modelData.title)
                    settingKey: groupDeferred.modelData.settingKey
                    iconName: groupDeferred.modelData.icon

                    Grid {
                        id: guideGrid

                        width: parent ? parent.width : 0
                        columns: width >= 540 ? 2 : 1
                        columnSpacing: Theme.spacingM
                        rowSpacing: Theme.spacingM

                        Repeater {
                            model: groupDeferred.modelData.items

                            delegate: Rectangle {
                                id: guideCard

                                required property var modelData

                                readonly property real cardWidth: guideGrid.columns > 1
                                    ? Math.floor((guideGrid.width - guideGrid.columnSpacing * (guideGrid.columns - 1)) / guideGrid.columns)
                                    : guideGrid.width

                                width: cardWidth
                                height: cardColumn.implicitHeight + Theme.spacingM * 2
                                radius: Theme.cornerRadiusL
                                color: Theme.surfaceContainerLow
                                border.width: 1
                                border.color: Theme.outlineVariant

                                Column {
                                    id: cardColumn

                                    x: Theme.spacingM
                                    y: Theme.spacingM
                                    width: parent.width - Theme.spacingM * 2
                                    spacing: Theme.spacingS

                                    TouchGestureDemo {
                                        id: demo

                                        width: parent.width
                                        height: 140
                                        kind: guideCard.modelData.kind
                                        outward: guideCard.modelData.outward ?? false
                                        fingerCount: guideCard.modelData.fingers
                                    }

                                    Row {
                                        width: parent.width
                                        spacing: Theme.spacingS

                                        Text {
                                            width: Math.max(0, parent.width - badgeRect.width - Theme.spacingS)
                                            text: guideCard.modelData.title
                                            wrapMode: Text.Wrap
                                            font.pixelSize: Theme.fontSizeMedium
                                            font.weight: Font.DemiBold
                                            color: Theme.onSurface
                                        }

                                        Rectangle {
                                            id: badgeRect

                                            width: badgeText.implicitWidth + 12
                                            height: 22
                                            radius: 11
                                            color: Theme.withAlpha(Theme.primary, 0.14)
                                            border.width: 1
                                            border.color: Theme.withAlpha(Theme.primary, 0.35)

                                            Text {
                                                id: badgeText

                                                anchors.centerIn: parent
                                                text: guideCard.modelData.badge
                                                font.pixelSize: Theme.fontSizeSmall
                                                color: Theme.primary
                                            }
                                        }
                                    }

                                    Text {
                                        width: parent.width
                                        text: guideCard.modelData.description
                                        wrapMode: Text.Wrap
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.onSurfaceVariant
                                        lineHeight: 1.25
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: demo.replay()
                                }
                            }
                        }
                    }
                }
            }
        }

        SettingsNoteRow {
            width: parent.width
            paintBackground: false
            text: "以上核心手势为固定行为，分栏展示便于快速查阅；边缘热区宽度、四角斜向动作与全屏多指透传白名单可按需配置。点击任意示意卡片可重播动画。"
        }
    }

    Loader {
        id: edgePreviewLoader

        active: root._edgePreviewActive && root.touchPreviewDrawable

        sourceComponent: TouchEdgePreviewOverlay {
            zoneWidth: root._edgePreviewWidth
            previewOpacity: root._edgePreviewOpacity
            edgeTop: root.touchPreviewTop
            edgeBottom: root.touchPreviewBottom
            edgeLeft: root.touchPreviewLeft
            edgeRight: root.touchPreviewRight
            cornerTopLeft: root.touchPreviewCornerTopLeft
            cornerTopRight: root.touchPreviewCornerTopRight
            cornerBottomLeft: root.touchPreviewCornerBottomLeft
            cornerBottomRight: root.touchPreviewCornerBottomRight
        }
    }

    Timer {
        id: edgePreviewHoldTimer

        interval: Timing.settleLong
        repeat: false
        onTriggered: {
            if (root._edgePreviewHeld || !root._edgePreviewActive)
                return;
            if (Theme.expressiveDurations.expressiveEffects <= 0) {
                root._dismissEdgePreview();
                return;
            }
            edgePreviewFade.start();
        }
    }

    NumberAnimation {
        id: edgePreviewFade

        target: root
        property: "_edgePreviewOpacity"
        to: 0
        duration: Theme.expressiveDurations.expressiveEffects
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
        onFinished: {
            if (root._edgePreviewHeld)
                return;
            root._edgePreviewActive = false;
            root._edgePreviewOpacity = 0;
        }
    }
}
