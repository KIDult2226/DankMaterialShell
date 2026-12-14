import QtQuick
import qs.Common

// Draw above the artwork. Scale the artwork, never its hit target or launch origin.
Rectangle {
    id: root

    required property real iconSize
    required property bool pressed
    property bool round: false
    property real pressScale: pressed && !Theme.reduceMotion ? 0.9 : 1

    Behavior on pressScale {
        enabled: !Theme.reduceMotion
        NumberAnimation {
            duration: Timing.debounceShort
            easing.type: Easing.OutCubic
        }
    }

    width: iconSize
    height: iconSize
    radius: root.round ? width / 2 : Math.max(Theme.cornerRadiusS, iconSize * 0.22)
    color: Theme.withAlpha(Theme.primary, Theme.stateLayerPressed * (Theme.reduceMotion ? 3 : (round ? 2.4 : 2)))
    opacity: pressed ? 1 : 0
    visible: opacity > 0.001
    antialiasing: true

    // Hold the tint briefly so a quick tap can still be seen on the next frame.
    Behavior on opacity {
        SequentialAnimation {
            PauseAnimation { duration: root.pressed ? 0 : Timing.debounceShort / 2 }
            NumberAnimation {
                duration: root.pressed || Theme.reduceMotion ? 0 : Timing.debounceShort / 2
                easing.type: Easing.OutCubic
            }
        }
    }
}
