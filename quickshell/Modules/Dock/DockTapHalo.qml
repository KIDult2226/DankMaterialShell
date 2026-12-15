import QtQuick
import qs.Common
import "../../Common/settings/DockConfig.js" as DockConfig

// Selection ring shared by every dock target. Press/release level comes from
// the button's DockPressFeedback; app icons also hand over the launch wait
// track, which fades out instead of dropping when the window arrives.
Rectangle {
    id: root

    required property real iconSize
    required property var options
    property real level: 0
    property bool waiting: false
    property real hoverScale: 1
    readonly property real trackOpacity: Theme.reduceMotion ? 0.85 : 0.35
    property real trackLevel: waiting ? trackOpacity : 0
    readonly property real shownLevel: Math.max(Math.max(0, Math.min(1, level)), Math.max(0, Math.min(1, trackLevel)))

    width: DockConfig.haloDiameter(iconSize, options, Theme.spacingM, border.width) * hoverScale
    height: width
    radius: width / 2
    color: Theme.primarySelected
    border.width: Theme.outlineWidth * 2
    border.color: Theme.primary
    antialiasing: true
    opacity: shownLevel
    visible: shownLevel > 0.001

    Behavior on trackLevel {
        enabled: !Theme.reduceMotion
        NumberAnimation {
            duration: Theme.expressiveDurations.expressiveEffects
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
        }
    }
}
