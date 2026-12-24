pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes

Item {
    id: scrim

    required property point origin
    required property real progress
    signal cancelled

    readonly property real cx: origin.x * width
    readonly property real cy: origin.y * height
    readonly property real reach: Math.hypot(Math.max(cx, width - cx), Math.max(cy, height - cy))

    // Keep the gradient stops fixed; only the radius changes during the sweep.
    Shape {
        anchors.fill: parent
        opacity: Math.min(1, scrim.progress * 4)
        ShapePath {
            strokeWidth: -1
            fillGradient: RadialGradient {
                centerX: scrim.cx
                centerY: scrim.cy
                focalX: centerX
                focalY: centerY
                centerRadius: Math.max(1, scrim.reach * (1 - scrim.progress) * 1.3)
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: 0.45; color: "transparent" }
                GradientStop { position: 1; color: "black" }
            }
            PathRectangle {
                width: scrim.width
                height: scrim.height
            }
        }
    }

    Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: Math.max(0, (scrim.progress - 0.8) * 5)
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onPressed: scrim.cancelled()
        onWheel: scrim.cancelled()
    }
}
