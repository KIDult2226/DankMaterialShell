import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.Services

// Full-screen, input-transparent launch card. The compositor skips its own
// open animation for this window; this card is the visible transition until
// the app's first buffer arrives, then it expands to the exact window rect.
PanelWindow {
    id: root

    visible: SessionService.launchPlaceholderActive
    color: "transparent"
    anchors {
        top: true
        left: true
        right: true
        bottom: true
    }
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "dms:launch-placeholder"
    WlrLayershell.exclusiveZone: -1
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    mask: Region {}

    readonly property real cardWidth: 248
    readonly property real cardHeight: 164
    readonly property real startX: screen ? SessionService.launchPlaceholderOriginX - screen.x - cardWidth / 2 : 0
    readonly property real startY: screen ? SessionService.launchPlaceholderOriginY - screen.y - cardHeight / 2 : 0
    readonly property real targetX: SessionService.launchPlaceholderTargetX
    readonly property real targetY: SessionService.launchPlaceholderTargetY
    readonly property real targetWidth: Math.max(1, SessionService.launchPlaceholderTargetWidth)
    readonly property real targetHeight: Math.max(1, SessionService.launchPlaceholderTargetHeight)

    readonly property bool onLaunchScreen: screen !== null
        && SessionService.launchPlaceholderScreenName === screen.name

    // Set while snapping back to the icon so the reset does not animate from
    // the previous launch's expanded rect.
    property bool resetInstant: false
    property bool cardShown: false

    function snapToState() {
        if (!SessionService.launchPlaceholderActive)
            return;
        card.opacity = 1;
        if (!onLaunchScreen) {
            fadeTimer.stop();
            fadeOut.stop();
            return;
        }
        if (SessionService.launchPlaceholderHasTarget) {
            if (!root.cardShown) {
                root.resetInstant = true;
                card.x = root.targetX;
                card.y = root.targetY;
                card.width = root.targetWidth;
                card.height = root.targetHeight;
                root.resetInstant = false;
                root.cardShown = true;
            } else {
                card.x = root.targetX;
                card.y = root.targetY;
                card.width = root.targetWidth;
                card.height = root.targetHeight;
            }
            card.opacity = 1;
            if (SessionService.launchPlaceholderContentReady)
                fadeTimer.restart();
            else
                fadeTimer.stop();
        } else {
            root.cardShown = false;
            root.resetInstant = true;
            card.x = root.startX;
            card.y = root.startY;
            card.width = root.cardWidth;
            card.height = root.cardHeight;
            root.resetInstant = false;
            fadeTimer.stop();
            fadeOut.stop();
        }
    }

    onVisibleChanged: {
        if (visible)
            snapToState();
    }

    Connections {
        target: SessionService

        function onLaunchPlaceholderHasTargetChanged() {
            if (root.visible && root.onLaunchScreen && SessionService.launchPlaceholderHasTarget)
                root.snapToState();
        }

        function onLaunchPlaceholderContentReadyChanged() {
            if (root.visible && root.onLaunchScreen && SessionService.launchPlaceholderContentReady)
                root.snapToState();
        }

        function onLaunchPlaceholderActiveChanged() {
            if (SessionService.launchPlaceholderActive)
                root.snapToState();
            else {
                fadeTimer.stop();
                fadeOut.stop();
                card.opacity = 0;
                root.cardShown = false;
            }
        }
    }

    Item {
        id: card
        visible: root.onLaunchScreen && SessionService.launchPlaceholderHasTarget
        x: root.startX
        y: root.startY
        width: root.cardWidth
        height: root.cardHeight
        opacity: 1

        Behavior on x {
            enabled: !root.resetInstant
            NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
        }
        Behavior on y {
            enabled: !root.resetInstant
            NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
        }
        Behavior on width {
            enabled: !root.resetInstant
            NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
        }
        Behavior on height {
            enabled: !root.resetInstant
            NumberAnimation { duration: 300; easing.type: Easing.OutCubic }
        }

        Rectangle {
            anchors.fill: parent
            radius: SessionService.launchPlaceholderHasTarget ? 4 : Theme.windowRadius
            color: Theme.readableSurface
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.10)
        }

        Item {
            id: content
            anchors.centerIn: parent
            width: Math.min(96, parent.width - 32)
            height: 130

            SequentialAnimation on opacity {
                running: !SessionService.launchPlaceholderHasTarget
                loops: Animation.Infinite
                NumberAnimation { from: 0.78; to: 1; duration: 700; easing.type: Easing.InOutQuad }
                NumberAnimation { from: 1; to: 0.78; duration: 700; easing.type: Easing.InOutQuad }
            }

            Image {
                id: appIcon
                anchors.horizontalCenter: parent.horizontalCenter
                y: 8
                width: 64
                height: 64
                source: SessionService.launchPlaceholderIcon
                sourceSize.width: 128
                sourceSize.height: 128
                smooth: true
                asynchronous: true
                fillMode: Image.PreserveAspectFit
                visible: source != ""
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 12
                text: SessionService.launchPlaceholderTitle.charAt(0)
                visible: appIcon.source == ""
                color: Theme.surfaceText
                font.pixelSize: 40
                font.weight: Font.DemiBold
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 96
                width: parent.width
                text: SessionService.launchPlaceholderTitle
                color: Theme.surfaceText
                font.pixelSize: 14
                font.weight: Font.Medium
                elide: Text.ElideRight
                horizontalAlignment: Text.AlignHCenter
                visible: !SessionService.launchPlaceholderHasTarget
            }
        }

        Rectangle {
            id: loadingBar
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 18
            width: 72
            height: 3
            radius: 2
            color: Theme.primary
            opacity: SessionService.launchPlaceholderHasTarget ? 0 : 0.7
        }
    }

    Timer {
        id: fadeTimer
        interval: 250
        onTriggered: fadeOut.start()
    }

    NumberAnimation {
        id: fadeOut
        target: card
        property: "opacity"
        to: 0
        duration: 150
        onFinished: SessionService.finishLaunchPlaceholder()
    }
}
