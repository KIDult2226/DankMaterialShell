import QtQuick
import qs.Common

QtObject {
    id: root

    property bool hovered: false
    property bool suppressed: false
    property bool barHosted: false
    property int position: SettingsData.Position.Bottom
    property real distance: 40
    property real offset: enabled && hovered && !suppressed ? direction * distance * 0.2 : 0
    readonly property bool enabled: !barHosted
    readonly property real direction: position === SettingsData.Position.Top || position === SettingsData.Position.Left ? 1 : -1

    Behavior on offset {
        enabled: !Theme.reduceMotion && !Theme.motionOff
        NumberAnimation {
            duration: Theme.expressiveDurations.expressiveFastSpatial
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.expressiveCurves.expressiveFastSpatial
        }
    }
}
