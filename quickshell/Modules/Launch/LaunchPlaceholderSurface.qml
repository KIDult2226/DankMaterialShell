import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.Services

// Launch card modelled on AOSP Launcher3's app-launch transition
// (QuickstepTransitionManager): the placeholder window itself grows from the
// clicked icon rect to the target tile rect in pure 2D, with the corner radius
// converging on the window radius. No separate icon card and no warp shader.
//
// The real window is already behind this overlay. It stays hidden by the card
// until niri reports the window, then the card fades out in 120 ms. This is the
// same crossfade contract md3 uses for releaseLaunchScreen().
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

    readonly property int iconSize: 40
    readonly property bool onLaunchScreen: screen !== null
        && SessionService.launchPlaceholderStartScreen === screen.name
    readonly property rect iconRect: screen ? Qt.rect(
        SessionService.launchPlaceholderOriginX - screen.x - iconSize / 2,
        SessionService.launchPlaceholderOriginY - screen.y - iconSize / 2,
        iconSize, iconSize) : Qt.rect(0, 0, iconSize, iconSize)
    readonly property bool targetOnLaunchScreen: onLaunchScreen
        && (!SessionService.launchPlaceholderHasTarget
            || SessionService.launchPlaceholderTargetScreen === SessionService.launchPlaceholderStartScreen)
    readonly property rect windowRect: SessionService.launchPlaceholderHasTarget ? Qt.rect(
        SessionService.launchPlaceholderTargetX,
        SessionService.launchPlaceholderTargetY,
        Math.max(1, SessionService.launchPlaceholderTargetWidth),
        Math.max(1, SessionService.launchPlaceholderTargetHeight)) : iconRect

    // 0 = icon rect, 1 = target tile rect. The card exists from the click, so
    // there is no gap before the launch animation becomes visible.
    property real progress: 0
    property bool fading: false

    readonly property real px: iconRect.x + (windowRect.x - iconRect.x) * progress
    readonly property real py: iconRect.y + (windowRect.y - iconRect.y) * progress
    readonly property real pw: iconRect.width + (windowRect.width - iconRect.width) * progress
    readonly property real ph: iconRect.height + (windowRect.height - iconRect.height) * progress
    readonly property real visualRadius: 14 + (Theme.windowRadius - 14) * progress
    readonly property real visualIcon: iconSize + 56 * progress
    readonly property real titleOpacity: Math.max(0, (progress - 0.55) / 0.45)

    onVisibleChanged: {
        if (visible) {
            progress = 0;
            fading = false;
            card.opacity = 1;
            fadeTimer.stop();
            fadeAnimation.stop();
            if (SessionService.launchPlaceholderHasTarget) {
                targetAnimation.from = 0;
                targetAnimation.restart();
            } else {
                kickAnimation.restart();
            }
        } else {
            kickAnimation.stop();
            targetAnimation.stop();
            fadeTimer.stop();
            fadeAnimation.stop();
        }
    }

    Connections {
        target: SessionService

        function onLaunchPlaceholderHasTargetChanged() {
            if (!SessionService.launchPlaceholderHasTarget)
                return;
            if (SessionService.launchPlaceholderTargetScreen
                && SessionService.launchPlaceholderTargetScreen !== SessionService.launchPlaceholderStartScreen) {
                // Do not fly a card between outputs. niri will still open the
                // real window; letting the overlay jump monitors is worse.
                SessionService.finishLaunchPlaceholder();
                return;
            }
            kickAnimation.stop();
            fadeTimer.stop();
            fadeAnimation.stop();
            fading = false;
            card.opacity = 1;
            targetAnimation.from = Math.max(0.001, progress);
            targetAnimation.to = 1;
            targetAnimation.restart();
        }

        function onLaunchPlaceholderContentReadyChanged() {
            // Content-ready can arrive before the target is known. Do not
            // fade the card while the expansion is still running, and do not
            // start a fade before the target animation exists.
            if (SessionService.launchPlaceholderContentReady
                && SessionService.launchPlaceholderActive
                && SessionService.launchPlaceholderHasTarget
                && !targetAnimation.running)
                fadeTimer.restart();
        }

        function onLaunchPlaceholderActiveChanged() {
            if (!SessionService.launchPlaceholderActive) {
                kickAnimation.stop();
                targetAnimation.stop();
                fadeTimer.stop();
                fadeAnimation.stop();
            }
        }
    }

    NumberAnimation {
        id: kickAnimation
        target: root
        property: "progress"
        from: 0
        to: 0.08
        duration: 140
        easing.type: Easing.OutCubic
    }

    NumberAnimation {
        id: targetAnimation
        target: root
        property: "progress"
        from: 0
        to: 1
        duration: 500
        easing.type: Easing.OutCubic
        onFinished: {
            if (SessionService.launchPlaceholderContentReady
                && SessionService.launchPlaceholderActive)
                fadeTimer.restart();
        }
    }

    Timer {
        id: fadeTimer
        interval: 16
        onTriggered: fadeAnimation.restart()
    }

    NumberAnimation {
        id: fadeAnimation
        target: card
        property: "opacity"
        from: 1
        to: 0
        duration: 120
        easing.type: Easing.OutCubic
        onFinished: SessionService.finishLaunchPlaceholder()
    }

    Item {
        id: card
        visible: root.onLaunchScreen && root.targetOnLaunchScreen
        x: root.px
        y: root.py
        width: root.pw
        height: root.ph
        opacity: 1

        Rectangle {
            anchors.fill: parent
            radius: root.visualRadius
            // At progress 0 this is exactly the clicked icon, not a card.
            // The window surface fades in as the rect grows.
            color: Theme.surfaceContainer
            opacity: Math.min(1, root.progress * 5)
            border.width: root.progress > 0.4 && root.progress < 0.98 ? 1 : 0
            border.color: Qt.rgba(1, 1, 1, 0.10)
        }

        Image {
            id: cardIcon
            anchors.centerIn: parent
            width: root.visualIcon
            height: root.visualIcon
            source: SessionService.launchPlaceholderIcon
            sourceSize: Qt.size(width, height)
            asynchronous: true
            smooth: true
            fillMode: Image.PreserveAspectFit
        }

        Text {
            anchors.top: cardIcon.bottom
            anchors.topMargin: 18
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(280, parent.width - 32)
            text: SessionService.launchPlaceholderTitle
            color: Theme.surfaceText
            font.pixelSize: Theme.fontSizeMedium
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            opacity: root.titleOpacity
            visible: text.length > 0
        }
    }
}
