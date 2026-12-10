import QtQuick
import qs.Common
import qs.Services
import qs.Modules.Settings.Widgets

Item {
    id: root

    readonly property var actionValues: ["", "maximize-column", "toggle-overview", "close-window", "fullscreen-window", "toggle-windowed-fullscreen", "move-column-left", "move-column-right", "move-window-to-workspace-up", "move-window-to-workspace-down", "focus-column-left", "focus-column-right", "focus-workspace-up", "focus-workspace-down", "focus-window-up", "focus-window-down", "consume-window-into-column", "expel-window-from-column"]
    readonly property var actionLabels: [I18n.tr("None"), I18n.tr("Maximize column"), I18n.tr("Toggle overview"), I18n.tr("Close window"), I18n.tr("Fullscreen window"), I18n.tr("Windowed fullscreen"), I18n.tr("Move column left"), I18n.tr("Move column right"), I18n.tr("Move to workspace above"), I18n.tr("Move to workspace below"), I18n.tr("Focus column left"), I18n.tr("Focus column right"), I18n.tr("Focus workspace above"), I18n.tr("Focus workspace below"), I18n.tr("Focus window up"), I18n.tr("Focus window down"), I18n.tr("Consume window into column"), I18n.tr("Expel window from column")]
    readonly property int fingers: TouchGestureService.fingers
    readonly property int extraFingers: fingers + 1

    SettingsPage {
        id: settingsColumn

        SettingsNoteRow {
            width: parent.width
            paintBackground: false
            visible: !CompositorService.isNiri
            text: I18n.tr("Touch gestures need niri with touchscreen gesture support. The settings are still saved.", "touch gesture settings note when the compositor is not niri")
        }

        SettingsDeferred {
            SettingsCard {
                tab: "touch_gestures"
                tags: ["touch", "gesture", "touchscreen", "enable", "osd", "feedback"]
                title: I18n.tr("Touch gestures", "settings card title for touchscreen gestures")
                settingKey: "touchGesturesGeneral"
                iconName: "touch_app"

                SettingsToggleRow {
                    tags: ["touch", "gesture", "touchscreen", "enable", "disable"]
                    settingKey: "touchGesturesEnabled"
                    resetKeys: []
                    text: I18n.tr("Enable touch gestures", "toggle that turns touchscreen gestures on")
                    description: I18n.tr("Edge swipes and multi-finger gestures on the touchscreen")
                    checked: TouchGestureService.enabled
                    onToggled: checked => TouchGestureService.setEnabled(checked)
                }

                SettingsToggleRow {
                    tags: ["touch", "gesture", "osd", "feedback", "label", "announce"]
                    settingKey: "touchGesturesOsd"
                    resetKeys: []
                    text: I18n.tr("Show gesture feedback", "toggle that shows an on-screen label for touch gestures")
                    description: I18n.tr("Announce the gesture and its action in a short on-screen display")
                    checked: TouchGestureService.osdEnabled
                    onToggled: checked => TouchGestureService.setOsdEnabled(checked)
                }


                SettingsRow {
                    tags: ["touch", "gesture", "apply", "niri", "config", "reload"]
                    title: I18n.tr("Apply to niri")
                    subtitle: I18n.tr("Changes are applied automatically. Writes %1").arg(Paths.shortenHome(TouchGestureService.niriConfigPath))
                    clickable: true
                    showChevron: true
                    onClicked: TouchGestureService.apply()
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                tab: "touch_gestures"
                tags: ["touch", "gesture", "fingers", "tap", "swipe", "three", "finger", "maximize", "overview", "close", "fullscreen", "resize"]
                title: I18n.tr("Multi-finger gestures", "settings card title for three-finger touchscreen gestures")
                settingKey: "touchGesturesFingers"
                iconName: "back_hand"
                enabled: TouchGestureService.enabled

                SettingsDropdownRow {
                    tags: ["touch", "gesture", "fingers", "count", "three", "four"]
                    text: I18n.tr("Finger count")
                    description: I18n.tr("Base count for taps and swipes; extra-finger actions use one more.")
                    options: ["3", "4"]
                    optionValues: ["3", "4"]
                    currentValue: "" + TouchGestureService.fingers
                    onValueChanged: value => TouchGestureService.setFingers(Number(value))
                }

                SettingsDropdownRow {
                    tags: ["touch", "tap", "finger", "maximize"]
                    text: I18n.tr("%1-finger tap").arg(root.fingers)
                    options: root.actionLabels
                    optionValues: root.actionValues
                    currentValue: TouchGestureService.tap
                    onValueChanged: value => TouchGestureService.setAction("tap", value)
                }

                SettingsDropdownRow {
                    tags: ["touch", "tap", "finger", "overview", "more", "extra"]
                    text: I18n.tr("%1-finger tap (extra finger)").arg(root.extraFingers)
                    description: I18n.tr("Runs for a tap with one finger more than the base count.")
                    options: root.actionLabels
                    optionValues: root.actionValues
                    currentValue: TouchGestureService.tapMore
                    onValueChanged: value => TouchGestureService.setAction("tapMore", value)
                }

                SettingsDropdownRow {
                    tags: ["touch", "swipe", "up", "finger", "fullscreen", "extra"]
                    text: I18n.tr("%1-finger swipe up").arg(root.extraFingers)
                    description: I18n.tr("The base %1-finger vertical swipe moves between workspaces.").arg(root.fingers)
                    options: root.actionLabels
                    optionValues: root.actionValues
                    currentValue: TouchGestureService.swipeMoreUp
                    onValueChanged: value => TouchGestureService.setAction("swipeMoreUp", value)
                }

                SettingsDropdownRow {
                    tags: ["touch", "swipe", "down", "finger", "close", "extra"]
                    text: I18n.tr("%1-finger swipe down").arg(root.extraFingers)
                    options: root.actionLabels
                    optionValues: root.actionValues
                    currentValue: TouchGestureService.swipeMoreDown
                    onValueChanged: value => TouchGestureService.setAction("swipeMoreDown", value)
                }

                SettingsToggleRow {
                    tags: ["touch", "horizontal", "swipe", "resize", "column", "drag"]
                    settingKey: "touchGesturesHorizontalSwipe"
                    resetKeys: []
                    text: I18n.tr("Horizontal swipe resizes columns")
                    description: I18n.tr("Extra-finger horizontal swipes always resize; enable this to make the base %1-finger horizontal swipe resize too.").arg(root.fingers)
                    checked: TouchGestureService.horizontalSwipe
                    onToggled: checked => TouchGestureService.setHorizontalSwipe(checked)
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                tab: "touch_gestures"
                tags: ["touch", "gesture", "hold", "drag", "move", "column", "workspace", "left", "right", "up", "down"]
                title: I18n.tr("Hold and drag", "settings card title for held touchscreen gestures")
                settingKey: "touchGesturesHold"
                iconName: "swipe"
                enabled: TouchGestureService.enabled

                SettingsDropdownRow {
                    tags: ["touch", "hold", "left", "column", "move"]
                    text: I18n.tr("Hold left")
                    description: I18n.tr("%1-finger hold, then drag; the direction picks the action.").arg(root.fingers)
                    options: root.actionLabels
                    optionValues: root.actionValues
                    currentValue: TouchGestureService.holdLeft
                    onValueChanged: value => TouchGestureService.setAction("holdLeft", value)
                }

                SettingsDropdownRow {
                    tags: ["touch", "hold", "right", "column", "move"]
                    text: I18n.tr("Hold right")
                    options: root.actionLabels
                    optionValues: root.actionValues
                    currentValue: TouchGestureService.holdRight
                    onValueChanged: value => TouchGestureService.setAction("holdRight", value)
                }

                SettingsDropdownRow {
                    tags: ["touch", "hold", "up", "workspace", "move"]
                    text: I18n.tr("Hold up")
                    options: root.actionLabels
                    optionValues: root.actionValues
                    currentValue: TouchGestureService.holdUp
                    onValueChanged: value => TouchGestureService.setAction("holdUp", value)
                }

                SettingsDropdownRow {
                    tags: ["touch", "hold", "down", "workspace", "move"]
                    text: I18n.tr("Hold down")
                    options: root.actionLabels
                    optionValues: root.actionValues
                    currentValue: TouchGestureService.holdDown
                    onValueChanged: value => TouchGestureService.setAction("holdDown", value)
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                tab: "touch_gestures"
                tags: ["touch", "gesture", "edge", "swipe", "left", "right", "top", "bottom", "focus", "column", "workspace"]
                title: I18n.tr("Screen edges", "settings card title for touchscreen edge swipes")
                settingKey: "touchGesturesEdges"
                iconName: "border_style"
                enabled: TouchGestureService.enabled

                SettingsDropdownRow {
                    tags: ["touch", "edge", "left", "focus", "column"]
                    text: I18n.tr("Swipe from the left edge")
                    description: I18n.tr("Single-finger swipe from the edge.")
                    options: root.actionLabels
                    optionValues: root.actionValues
                    currentValue: TouchGestureService.edgeLeft
                    onValueChanged: value => TouchGestureService.setAction("edgeLeft", value)
                }

                SettingsDropdownRow {
                    tags: ["touch", "edge", "right", "focus", "column"]
                    text: I18n.tr("Swipe from the right edge")
                    options: root.actionLabels
                    optionValues: root.actionValues
                    currentValue: TouchGestureService.edgeRight
                    onValueChanged: value => TouchGestureService.setAction("edgeRight", value)
                }

                SettingsDropdownRow {
                    tags: ["touch", "edge", "top", "workspace"]
                    text: I18n.tr("Swipe from the top edge")
                    options: root.actionLabels
                    optionValues: root.actionValues
                    currentValue: TouchGestureService.edgeTop
                    onValueChanged: value => TouchGestureService.setAction("edgeTop", value)
                }

                SettingsDropdownRow {
                    tags: ["touch", "edge", "bottom", "workspace"]
                    text: I18n.tr("Swipe from the bottom edge")
                    description: I18n.tr("Ignored while the continuous Overview gesture is on and nothing else is bound.", "touchscreen bottom edge action, ignored when continuous overview drives it")
                    options: root.actionLabels
                    optionValues: root.actionValues
                    currentValue: TouchGestureService.edgeBottom
                    onValueChanged: value => TouchGestureService.setAction("edgeBottom", value)
                }

                SettingsToggleRow {
                    tags: ["touch", "edge", "bottom", "overview", "continuous", "gesture"]
                    text: I18n.tr("Pull the Overview out of the bottom edge", "settings toggle for the continuous bottom-edge overview gesture")
                    description: I18n.tr("A swipe from the bottom edge drags the Overview open with the finger and lets you drag it back. Only binds to anything else when the swipe above is set to a different action.")
                    settingKey: "touchGesturesContinuousBottomOverview"
                    resetKeys: []
                    checked: TouchGestureService.edgeBottomContinuous
                    onToggled: checked => TouchGestureService.setEdgeBottomContinuous(checked)
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                tab: "touch_gestures"
                tags: ["touch", "gesture", "corner", "diagonal", "swipe", "top", "bottom", "left", "right"]
                title: I18n.tr("Screen corners", "settings card title for touchscreen corner diagonal swipes")
                settingKey: "touchGesturesCorners"
                iconName: "rounded_corner"
                enabled: TouchGestureService.enabled

                SettingsDropdownRow {
                    tags: ["touch", "corner", "top", "left"]
                    text: I18n.tr("Swipe from the top-left corner")
                    description: I18n.tr("Single-finger diagonal swipe inward from a corner.")
                    options: root.actionLabels
                    optionValues: root.actionValues
                    currentValue: TouchGestureService.cornerTopLeft
                    onValueChanged: value => TouchGestureService.setAction("cornerTopLeft", value)
                }

                SettingsDropdownRow {
                    tags: ["touch", "corner", "top", "right"]
                    text: I18n.tr("Swipe from the top-right corner")
                    options: root.actionLabels
                    optionValues: root.actionValues
                    currentValue: TouchGestureService.cornerTopRight
                    onValueChanged: value => TouchGestureService.setAction("cornerTopRight", value)
                }

                SettingsDropdownRow {
                    tags: ["touch", "corner", "bottom", "left"]
                    text: I18n.tr("Swipe from the bottom-left corner")
                    options: root.actionLabels
                    optionValues: root.actionValues
                    currentValue: TouchGestureService.cornerBottomLeft
                    onValueChanged: value => TouchGestureService.setAction("cornerBottomLeft", value)
                }

                SettingsDropdownRow {
                    tags: ["touch", "corner", "bottom", "right"]
                    text: I18n.tr("Swipe from the bottom-right corner")
                    options: root.actionLabels
                    optionValues: root.actionValues
                    currentValue: TouchGestureService.cornerBottomRight
                    onValueChanged: value => TouchGestureService.setAction("cornerBottomRight", value)
                }
            }
        }
    }
}
