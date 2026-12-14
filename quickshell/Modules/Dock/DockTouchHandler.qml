import QtQuick
import qs.Common

TapHandler {
    id: touch

    required property var strip
    property bool draggable: false
    readonly property int holdMs: Math.max(Timing.second, Qt.styleHints.mousePressAndHoldInterval)
    property double pressedAt: 0
    property bool moved: false
    property bool dragging: false
    property bool dragArmed: false
    // TapHandler invalidates timeHeld when the finger crosses its drag threshold.
    readonly property Timer armDrag: Timer {
        interval: touch.holdMs
        running: touch.draggable && touch.pressed && !touch.moved
        onTriggered: touch.dragArmed = true
    }
    signal activate(bool held)
    signal dragged(point start, point position)
    signal dragEnded(point position, bool dropped)

    acceptedDevices: PointerDevice.TouchScreen
    gesturePolicy: TapHandler.ReleaseWithinBounds
    // A delayed UI timer can't distinguish a short queued tap from a hold.
    longPressThreshold: 0

    function held(p) {
        // Signed subtraction handles the Wayland clock wrap without turning a stale release into a hold.
        return ((p.timestamp - pressedAt) | 0) >= holdMs;
    }

    // Another finger already running a gesture keeps this one out, but a stale
    // owner left behind by a destroyed delegate must not silence the press (no
    // ink, no tap) until something else clears it.
    function ownerBlocks() {
        const owner = strip?.touchOwner ?? null;
        return !!owner && owner !== touch && owner.pressed === true;
    }

    function pastThreshold(p) {
        return Math.hypot(p.scenePosition.x - p.scenePressPosition.x, p.scenePosition.y - p.scenePressPosition.y) >= dragThreshold;
    }

    onPressedChanged: {
        if (pressed) {
            dragArmed = false;
            moved = ownerBlocks();
            if (!moved && strip)
                strip.touchOwner = touch;
        } else if (strip?.touchOwner === touch) {
            strip.touchOwner = null;
        }
    }
    onPointChanged: {
        if (!pressed)
            return;
        if (!moved && pastThreshold(point)) {
            moved = true;
            // HandlerPoint lacks timestamps. Only commit on the timestamped release event.
            dragging = draggable && dragArmed;
        }
        if (dragging)
            dragged(point.pressPosition, point.position);
    }
    onTapped: p => {
        if (!moved && !pastThreshold(p))
            activate(held(p));
    }
    // A pinned icon may be dropped outside the source button, where tapped is not emitted.
    onGrabChanged: (transition, p) => {
        if (transition === PointerDevice.GrabExclusive) {
            pressedAt = p.timestamp;
            return;
        }
        if (!dragging || (transition !== PointerDevice.UngrabExclusive && transition !== PointerDevice.CancelGrabExclusive))
            return;
        dragging = false;
        dragEnded(p.position, transition === PointerDevice.UngrabExclusive && p.state === EventPoint.Released && held(p));
    }
}
