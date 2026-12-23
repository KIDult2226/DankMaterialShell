import QtQuick
import qs.Common
import qs.Services
import qs.Modules.Settings.Widgets

Item {
    id: root

    readonly property var guides: [
        {
            "kind": "columns",
            "fingers": 3,
            "title": "三指左右滑动 · 列队列滚动",
            "description": "左右滑动整个列队列，列会跟手移动并在松手时自然吸附到最近一列。"
        },
        {
            "kind": "workspaces",
            "fingers": 3,
            "title": "三指上下滑动 · 工作区滚动",
            "description": "上下滑动切换工作区，整个桌面跟手滚动；反方向滑回可以取消。"
        },
        {
            "kind": "resize",
            "fingers": 4,
            "title": "四指左右滑动 · 调整窗口宽度",
            "description": "在任意平铺或浮动窗口上左右滑动，实时调整窗口/列宽，松手保留宽度。"
        },
        {
            "kind": "fullscreen",
            "fingers": 4,
            "title": "四指上滑 · 进入全屏",
            "description": "在正常窗口上四指上滑一次，进入全屏；浮动窗口同样适用。"
        },
        {
            "kind": "close",
            "fingers": 4,
            "title": "四指下滑 · 退出全屏 / 关闭窗口",
            "description": "全屏窗口四指下滑退出全屏；普通窗口四指下滑关闭窗口。下滑过程会实时预览进度，松手前可反向滑回取消。"
        },
        {
            "kind": "tap",
            "fingers": 4,
            "title": "四指轻点 · 最大化 / 恢复宽度",
            "description": "四指在窗口上轻点，在最大化与最大化之前的列宽之间切换。"
        },
        {
            "kind": "doubletap",
            "fingers": 4,
            "title": "四指双击 · 浮动 / 退出浮动",
            "description": "四指快速双击窗口，在浮动窗口与平铺窗口之间切换。"
        },
        {
            "kind": "pinch",
            "fingers": 4,
            "title": "四指 / 五指向内收拢、向外扩张",
            "description": "收拢等同于下滑：全屏时退出全屏，普通窗口关闭；向外扩张进入全屏。全程实时预览，可中途反向滑回取消。"
        },
        {
            "kind": "edge",
            "fingers": 1,
            "title": "左右边缘单指滑动 · 列队列滚动",
            "description": "从左右屏幕边缘向内滑动，列队列跟手滚动；到最边缘时窗口只轻微跟随并回弹，快速滑动则快速移动并回弹，不再交换左右窗口。"
        },
        {
            "kind": "overview",
            "fingers": 1,
            "title": "底部边缘上滑 · 连续呼出概览",
            "description": "从底边向上滑动，概览随手指连续展开、可反向拖回；Dock 小白条热区保留给 Dock，不会误触。"
        },
        {
            "kind": "top",
            "fingers": 1,
            "title": "顶部边缘下滑 · 仅全屏时生效",
            "description": "仅当窗口全屏时激活：屏幕左半向下滑呼出通知部件，屏幕右半向下滑呼出磁贴/快捷控制部件。"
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
                    description: "边缘滑动、三指/四指手势与手指示意"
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
                    subtitle: "更改会自动应用；固定手势也会同步写入兼容配置。%1".arg(Paths.shortenHome(TouchGestureService.niriConfigPath))
                    clickable: true
                    showChevron: true
                    onClicked: TouchGestureService.apply()
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                tab: "touch_gestures"
                tags: ["touch", "gesture", "guide", "demo", "fixed", "touchscreen"]
                title: "固定手势说明与演示"
                settingKey: "touchGesturesFixedGuide"
                iconName: "gesture"

                Column {
                    id: guideColumn

                    width: parent ? parent.width : 0
                    spacing: Theme.spacingS

                    Repeater {
                        model: root.guides

                        delegate: SettingsRow {
                            id: guideRow

                            required property var modelData
                            required property int index

                            width: guideColumn.width
                            clickable: true
                            showChevron: false
                            title: modelData.title
                            subtitle: modelData.description

                            body: TouchGestureDemo {
                                id: demo

                                width: parent ? parent.width : 282
                                height: 156
                                kind: guideRow.modelData.kind
                                fingerCount: guideRow.modelData.fingers
                            }

                            onClicked: demo.replay()
                        }
                    }
                }
            }
        }

        SettingsNoteRow {
            width: parent.width
            paintBackground: false
            text: "以上手势为固定行为，不再提供自定义动作或开关覆盖；点击任意手势示意可重播动画。"
        }
    }
}
