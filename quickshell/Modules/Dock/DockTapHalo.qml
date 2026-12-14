import QtQuick
import qs.Common

// Short-tap answer for a dock target that opens something bigger than a window
// (the drawer, the trash): the press veil is gone by the time the finger lifts,
// so the release needs a ring of its own, exactly like the app icons have.
Rectangle {
    id: root

    required property real iconSize
    // Drives the ring: 1 on the tap, then a held fade made by flash().
    property real amount: 0

    width: iconSize + Theme.spacingM
    height: width
    radius: width / 2
    color: Theme.primarySelected
    border.width: Theme.outlineWidth * 2
    border.color: Theme.primary
    visible: amount > 0.001
    opacity: Math.max(0, Math.min(1, amount))
    antialiasing: true

    // Held long enough for a 30 ms tap to be drawn, then faded. Reduced motion
    // holds the same ring without the spring.
    SequentialAnimation {
        id: flashOut

        PauseAnimation {
            duration: Timing.debounceShort
        }
        NumberAnimation {
            target: root
            property: "amount"
            from: 1
            to: 0
            duration: Theme.reduceMotion ? 0 : Timing.debounceLong
            easing.type: Easing.OutCubic
        }
    }

    function flash() {
        amount = 1;
        flashOut.restart();
    }
}
