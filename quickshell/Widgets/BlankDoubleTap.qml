import QtQuick

TapHandler {
    id: root

    required property var acceptPoint
    property bool firstAccepted: false
    property bool pressAccepted: false

    signal doubleTap(real nx, real ny)

    acceptedButtons: Qt.LeftButton
    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad | PointerDevice.TouchScreen
    gesturePolicy: TapHandler.DragThreshold

    function clearPair() {
        firstAccepted = false;
        pressAccepted = false;
    }

    onEnabledChanged: clearPair()
    onCanceled: clearPair()
    onLongPressed: clearPair()
    onPressedChanged: {
        if (pressed)
            pressAccepted = acceptPoint(point.position.x, point.position.y);
    }
    onTapped: eventPoint => {
        const p = eventPoint.position;
        const valid = pressAccepted && acceptPoint(p.x, p.y);
        if (tapCount === 1) {
            firstAccepted = valid;
            return;
        }
        const emitPair = tapCount === 2 && firstAccepted && valid;
        clearPair();
        if (emitPair)
            doubleTap(p.x / parent.width, p.y / parent.height);
    }
}
