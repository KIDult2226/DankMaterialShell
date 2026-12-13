import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.Services
import "../../Common/CompositorAnimations.js" as CompositorAnimations
import "../../Common/AospCurves.js" as Aosp

// AOSP Launcher3 issue #75: a pure 2D container transform. The card's X axis
// follows APP_OPEN_X while Y/size/radius follow EMPHASIZED. No 3D tilt and no
// Genie funnel. Timing is read live from DMS's Open and close settings.
PanelWindow {
    id: root

    visible: SessionService.launchPlaceholderActive && onLaunchScreen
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

    readonly property int iconSize: SessionService.launchPlaceholderIconSize > 0 ? Math.round(SessionService.launchPlaceholderIconSize) : 40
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
        // niri's tile_pos_in_workspace_view is already local to this output,
        // matching the layer-shell surface coordinate system.
        SessionService.launchPlaceholderTargetX,
        SessionService.launchPlaceholderTargetY,
        Math.max(1, SessionService.launchPlaceholderTargetWidth),
        Math.max(1, SessionService.launchPlaceholderTargetHeight)) : iconRect

    readonly property var openMotion: {
        const preset = SettingsData.compositorAnimationPreset;
        const overrides = SettingsData.compositorAnimationOverrides;
        const value = CompositorAnimations.effective("niri", preset, overrides).open;
        return value || {
            "duration": 150,
            "bounce": 0
        };
    }
    readonly property real motionSlowdown: CompositorAnimations.slowdownOf(SettingsData)
    readonly property bool motionDisabled: Theme.motionOff || Theme.reduceMotion || SettingsData.reduceMotion
    readonly property int motionDuration: motionDisabled ? 0 : Math.max(1, Math.round(openMotion.duration * motionSlowdown))
    readonly property real motionBounce: motionDisabled ? 0 : openMotion.bounce

    // progress is linear time. Each axis is mapped through its own AOSP path.
    property real progress: 0
    property bool fading: false
    // 0→1 on activation, so the card is visible with a lift on the very first
    // frame instead of waiting for WindowPending in an invisible state.
    property real takeoff: 0
    readonly property real xProgress: Aosp.appOpenX(progress)
    readonly property real yProgress: Aosp.emphasized(progress)
    readonly property real sizeProgress: Aosp.emphasized(progress) * Aosp.bounceScale(progress, motionBounce)

    readonly property real pw: iconRect.width + (windowRect.width - iconRect.width) * sizeProgress
    readonly property real ph: iconRect.height + (windowRect.height - iconRect.height) * sizeProgress
    readonly property real iconCenterX: iconRect.x + iconRect.width * 0.5
    readonly property real iconCenterY: iconRect.y + iconRect.height * 0.5
    readonly property real windowCenterX: windowRect.x + windowRect.width * 0.5
    readonly property real windowCenterY: windowRect.y + windowRect.height * 0.5
    readonly property real px: iconCenterX + (windowCenterX - iconCenterX) * xProgress - pw * 0.5
    // A tiny upward lift during takeoff sells "it started on the icon" even
    // before a target rectangle is known.
    readonly property real py: iconCenterY + (windowCenterY - iconCenterY) * yProgress - ph * 0.5
        - 6 * takeoff * (1 - yProgress)
    readonly property real visualRadius: 14 + (Theme.windowRadius - 14) * yProgress
    readonly property real titleOpacity: Math.max(0, (yProgress - 0.55) / 0.45)
    readonly property real scrimOpacity: (Theme.isLightMode ? 0.18 : 0.32)
        * Aosp.decelerate15(Math.min(1, progress / 0.75))
        * (1 - Math.min(1, Math.max(0, (progress - 0.72) / 0.28)))

    // The launch this card is drawing. A new tap takes the card over mid-flight,
    // so a callback from the animation it replaced must not finish the new one.
    property int shownGeneration: 0

    function arm() {
        targetAnimation.stop();
        takeoffAnimation.stop();
        fadeTimer.stop();
        fadeAnimation.stop();
        shownGeneration = SessionService.launchPlaceholderGeneration;
        progress = 0;
        fading = false;
        takeoff = 0;
        card.opacity = 1;
        takeoffAnimation.restart();
        if (SessionService.launchPlaceholderHasTarget)
            startTargetAnimation();
    }

    function revealAndFade() {
        if (fading || !SessionService.launchPlaceholderActive)
            return;
        // WindowPending predicts a rectangle before niri can reveal the mapped window.
        if (!SessionService.launchPlaceholderContentReady || !SessionService.launchPlaceholderHasTarget || progress < 0.999)
            return;
        fading = true;
        // The compositor reveals the real window exactly now; the card may only
        // start fading after that, never before.
        SessionService.revealLaunchPlaceholderWindow(shownGeneration);
        const generation = shownGeneration;
        Qt.callLater(() => {
            if (fading && SessionService.launchPlaceholderActive && generation === SessionService.launchPlaceholderGeneration)
                fadeTimer.restart();
        });
    }

    function startTargetAnimation() {
        if (!SessionService.launchPlaceholderHasTarget)
            return;
        if (motionDuration <= 0) {
            progress = 1;
            revealAndFade();
            return;
        }
        const from = Math.max(0.001, Math.min(1, progress));
        targetAnimation.stop();
        targetAnimation.from = from;
        targetAnimation.to = 1;
        targetAnimation.duration = Math.max(1, Math.round(motionDuration * (1 - from)));
        targetAnimation.restart();
    }

    // The launch produced no window, or the one it produced is already gone.
    // Fade the card out where it is instead of leaving it parked on the icon.
    function dismiss() {
        if (!SessionService.launchPlaceholderActive)
            return;
        if (motionDisabled || motionDuration <= 0) {
            SessionService.finishLaunchPlaceholder(shownGeneration);
            return;
        }
        targetAnimation.stop();
        fadeTimer.stop();
        fading = true;
        fadeAnimation.duration = Math.max(60, Math.min(80, Math.round(motionDuration * 0.4)));
        fadeAnimation.restart();
    }

    onVisibleChanged: {
        if (visible) {
            arm();
        } else {
            targetAnimation.stop();
            takeoffAnimation.stop();
            fadeTimer.stop();
            fadeAnimation.stop();
        }
    }

    NumberAnimation {
        id: takeoffAnimation

        target: root
        property: "takeoff"
        from: 0
        to: 1
        duration: root.motionDisabled ? 0 : 110
        easing.type: Easing.OutCubic
    }

    Connections {
        target: SessionService

        function onLaunchPlaceholderGenerationChanged() {
            // A launch that replaced the card while it was still on screen.
            if (root.visible && SessionService.launchPlaceholderActive)
                root.arm();
        }

        function onLaunchPlaceholderDismissSeqChanged() {
            if (!root.onLaunchScreen)
                return;
            root.dismiss();
        }

        function onLaunchPlaceholderHasTargetChanged() {
            if (!root.onLaunchScreen || !SessionService.launchPlaceholderHasTarget)
                return;
            if (SessionService.launchPlaceholderTargetScreen
                && SessionService.launchPlaceholderTargetScreen !== SessionService.launchPlaceholderStartScreen) {
                // Do not fly a card between outputs. niri still opens the real window.
                SessionService.finishLaunchPlaceholder(root.shownGeneration);
                return;
            }
            fadeTimer.stop();
            fadeAnimation.stop();
            fading = false;
            card.opacity = 1;
            startTargetAnimation();
        }

        function onLaunchPlaceholderContentReadyChanged() {
            if (root.onLaunchScreen && SessionService.launchPlaceholderContentReady
                && SessionService.launchPlaceholderActive
                && SessionService.launchPlaceholderHasTarget)
                revealAndFade();
        }

        function onLaunchPlaceholderActiveChanged() {
            if (!SessionService.launchPlaceholderActive) {
                targetAnimation.stop();
                fadeTimer.stop();
                fadeAnimation.stop();
            }
        }
    }

    NumberAnimation {
        id: targetAnimation
        target: root
        property: "progress"
        from: 0
        to: 1
        duration: 500
        easing.type: Easing.Linear
        onFinished: revealAndFade()
    }

    Timer {
        id: fadeTimer
        interval: 16
        onTriggered: {
            if (motionDisabled || motionDuration <= 0) {
                SessionService.finishLaunchPlaceholder(root.shownGeneration);
                return;
            }
            fadeAnimation.duration = motionDisabled ? 1 : Math.max(60, Math.min(80, Math.round(motionDuration * 0.4)));
            fadeAnimation.restart();
        }
    }

    NumberAnimation {
        id: fadeAnimation
        target: card
        property: "opacity"
        to: 0
        duration: 80
        easing.type: Easing.Linear
        onFinished: SessionService.finishLaunchPlaceholder(root.shownGeneration)
    }

    Rectangle {
        anchors.fill: parent
        color: Theme.scrimColor
        opacity: root.scrimOpacity
        visible: root.onLaunchScreen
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
            color: Theme.surfaceContainer
            // Visible on the first frame through takeoff, before any target exists.
            opacity: Math.min(1, Math.max(root.takeoff * 0.55, root.yProgress * 5))
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.10 * (1 - root.yProgress))
        }

        Image {
            id: cardIcon
            anchors.centerIn: parent
            width: root.iconSize
            height: root.iconSize
            scale: 0.9 + 0.1 * root.takeoff
            opacity: 1 - Math.min(1, Math.max(0, (root.progress - 0.2) / 0.55))
            source: SessionService.launchPlaceholderIcon
            sourceSize: Qt.size(96, 96)
            asynchronous: false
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
