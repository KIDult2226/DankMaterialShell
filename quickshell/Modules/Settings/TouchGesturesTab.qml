import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets

Item {
    id: root

    property string appSearchQuery: ""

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
                    "description": "上下滑动切换工作区，反方向滑回可以取消。"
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
                    "description": "非全屏桌面任意位置三指向内捏合，跟手展开概览。"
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
                    "description": "窗口随手指进度实时缩小淡出；松手提交时无缝衔接关闭动画，反向滑回取消。"
                },
                {
                    "kind": "pinch",
                    "fingers": 4,
                    "badge": "4-5指",
                    "title": "四指 / 五指向内收拢、向外扩张",
                    "description": "收拢渐进关闭窗口（全屏时退出全屏），扩张进入全屏。"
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
                    "description": "四指快速双击窗口，在浮动与平铺间切换。"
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
                    "fingers": 3,
                    "badge": "3指张开",
                    "title": "三指向外张开 · 退出概览",
                    "description": "在概览内三指向外张开，跟手返回桌面。"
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
                    "description": "在概览卡片区域下滑或向内收拢，直接关闭手指下的目标窗口。"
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
                    "description": "非全屏及 Dock 折叠态下均生效，上滑跟手展开概览。"
                },
                {
                    "kind": "bottomdouble",
                    "fingers": 1,
                    "badge": "全屏底边",
                    "title": "全屏两次底边上滑 · 进入概览",
                    "description": "全屏默认透传 3/4/5 指给应用且隐藏小白条；首次上滑显示提示，2 秒内再滑进入概览。"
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
                    "title": "小白条左右滑 · 自然拖动切窗",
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
                    "title": "顶部边缘下滑 · 仅全屏时生效",
                    "description": "全屏时左半下滑打开通知中心，右半下滑打开控制中心。"
                }
            ]
        }
    ]

    readonly property var exemptAppRows: {
        // React to DesktopEntries additions/removals and saved whitelist changes.
        const entries = DesktopEntries.applications?.values ?? [];
        const saved = TouchGestureService.fullscreenExemptApps ?? [];
        const query = root.appSearchQuery.trim().toLowerCase();
        const byId = {};

        for (let i = 0; i < entries.length; i++) {
            const entry = entries[i];
            if (!entry)
                continue;
            const rawId = String(entry.id ?? "").trim().replace(/\.desktop$/i, "");
            const key = rawId.toLowerCase();
            if (!key || byId[key])
                continue;
            byId[key] = {
                "id": rawId,
                "name": String(entry.name || rawId),
                "icon": String(entry.icon || ""),
                "exempt": TouchGestureService.isFullscreenExempt(rawId)
            };
        }

        // Preserve saved IDs even if a .desktop file is missing or not installed.
        for (let j = 0; j < saved.length; j++) {
            const rawId = String(saved[j] ?? "").trim().replace(/\.desktop$/i, "");
            const key = rawId.toLowerCase();
            if (!key || byId[key])
                continue;
            byId[key] = {
                "id": rawId,
                "name": rawId,
                "icon": "",
                "exempt": true
            };
        }

        const list = Object.keys(byId).map(key => byId[key]).filter(item => {
            if (!query)
                return true;
            return item.name.toLowerCase().includes(query) || item.id.toLowerCase().includes(query);
        });

        list.sort((a, b) => {
            if (a.exempt !== b.exempt)
                return a.exempt ? -1 : 1;
            return a.name.localeCompare(b.name);
        });
        return list;
    }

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
                    description: "在手势执行时短暂显示动作提示（OSD）"
                    checked: TouchGestureService.osdEnabled
                    onToggled: checked => TouchGestureService.setOsdEnabled(checked)
                }

                SettingsRow {
                    tags: ["touch", "gesture", "apply", "niri", "config", "reload"]
                    title: "应用到 niri"
                    subtitle: "更改会自动应用；固定手势、四角动作与全屏豁免名单将同步写入 %1".arg(Paths.shortenHome(TouchGestureService.niriConfigPath))
                    clickable: true
                    showChevron: true
                    onClicked: TouchGestureService.apply()
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                tab: "touch_gestures"
                tags: ["touch", "gesture", "corner", "diagonal", "mark-shot", "transfer"]
                title: "四角 45° 斜向内滑快捷动作"
                settingKey: "touchGesturesCorners"
                iconName: "crop_free"

                TouchGestureDemo {
                    width: parent ? parent.width : 282
                    height: 120
                    kind: "corner"
                    fingerCount: 4
                }

                SettingsDropdownRow {
                    text: "左上角斜向内滑"
                    description: "从左上角向右下 45° 滑入"
                    options: root.cornerOptionLabels
                    optionValues: root.cornerOptionValues
                    currentValue: TouchGestureService.cornerTopLeft
                    onValueChanged: value => TouchGestureService.setCornerAction("cornerTopLeft", value)
                }

                SettingsDropdownRow {
                    text: "右上角斜向内滑"
                    description: "从右上角向左下 45° 滑入"
                    options: root.cornerOptionLabels
                    optionValues: root.cornerOptionValues
                    currentValue: TouchGestureService.cornerTopRight
                    onValueChanged: value => TouchGestureService.setCornerAction("cornerTopRight", value)
                }

                SettingsDropdownRow {
                    text: "左下角斜向内滑"
                    description: "从左下角向右上 45° 滑入"
                    options: root.cornerOptionLabels
                    optionValues: root.cornerOptionValues
                    currentValue: TouchGestureService.cornerBottomLeft
                    onValueChanged: value => TouchGestureService.setCornerAction("cornerBottomLeft", value)
                }

                SettingsDropdownRow {
                    text: "右下角斜向内滑"
                    description: "从右下角向左上 45° 滑入"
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
                tags: ["touch", "gesture", "fullscreen", "passthrough", "exempt", "whitelist", "desktop"]
                title: "全屏多指透传豁免（应用白名单）"
                settingKey: "touchGesturesFullscreenExempt"
                iconName: "fullscreen"

                SettingsNoteRow {
                    width: parent.width
                    paintBackground: false
                    text: "默认全屏时将 3/4/5 指手势完整透传给应用（例如画板、游戏）。开启某个应用的开关后，该应用全屏时仍由 niri 接管多指手势；新添加的 .desktop 应用会自动出现在此列表中。"
                }

                DTextField {
                    id: appSearchField

                    width: parent ? parent.width : 0
                    outlined: true
                    labelText: "搜索应用名称或 App ID"
                    text: root.appSearchQuery
                    onTextEdited: root.appSearchQuery = appSearchField.text
                }

                DListView {
                    id: exemptListView

                    width: parent ? parent.width : 0
                    height: Math.min(contentHeight, 360)
                    clip: true
                    spacing: Theme.spacingXS
                    fadeEdges: false
                    rowFadeEnabled: false
                    model: root.exemptAppRows

                    delegate: Rectangle {
                        id: appRow

                        required property var modelData

                        width: exemptListView.width
                        height: 52
                        radius: Theme.cornerRadiusM
                        color: modelData.exempt ? Theme.withAlpha(Theme.primary, 0.08) : Theme.surfaceContainerLow
                        border.width: 1
                        border.color: modelData.exempt ? Theme.withAlpha(Theme.primary, 0.35) : Theme.outlineVariant

                        Row {
                            anchors.fill: parent
                            anchors.leftMargin: Theme.spacingM
                            anchors.rightMargin: Theme.spacingM
                            spacing: Theme.spacingM

                            Item {
                                width: 28
                                height: 28
                                anchors.verticalCenter: parent.verticalCenter

                                IconImage {
                                    id: appIcon

                                    anchors.fill: parent
                                    implicitSize: 28
                                    source: appRow.modelData.icon ? Paths.resolveIconPath(appRow.modelData.icon) : ""
                                    asynchronous: true
                                    visible: appRow.modelData.icon !== "" && status === Image.Ready
                                }

                                DIcon {
                                    anchors.centerIn: parent
                                    visible: !appIcon.visible
                                    name: "apps"
                                    size: 20
                                    color: Theme.onSurfaceVariant
                                }
                            }

                            Column {
                                width: Math.max(0, parent.width - 28 - 52 - Theme.spacingM * 2)
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 1

                                Text {
                                    width: parent.width
                                    text: appRow.modelData.name
                                    elide: Text.ElideRight
                                    font.pixelSize: Theme.fontSizeMedium
                                    font.weight: Font.Medium
                                    color: Theme.onSurface
                                }

                                Text {
                                    width: parent.width
                                    text: appRow.modelData.id
                                    elide: Text.ElideRight
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.onSurfaceVariant
                                }
                            }

                            DToggle {
                                anchors.verticalCenter: parent.verticalCenter
                                checked: appRow.modelData.exempt
                                onToggled: checked => TouchGestureService.setFullscreenExempt(appRow.modelData.id, checked)
                            }
                        }
                    }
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
            text: "以上核心手势为固定行为，分栏展示便于快速查阅；四角斜向动作与全屏豁免名单可按需配置。点击任意示意卡片可重播动画。"
        }
    }
}
