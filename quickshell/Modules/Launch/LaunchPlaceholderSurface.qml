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

    // The rect the card is growing into. It starts as the shell's guess for the
    // next column and is replaced by niri's rect while the card is still moving,
    // so the morph never restarts from the icon.
    property rect targetFrom: Qt.rect(0, 0, 1, 1)
    property rect targetTo: Qt.rect(0, 0, 1, 1)
    property real targetBlend: 1
    readonly property rect windowRect: {
        if (!SessionService.launchPlaceholderHasTarget)
            return iconRect;
        const t = Math.max(0, Math.min(1, targetBlend));
        const x = targetFrom.x + (targetTo.x - targetFrom.x) * t;
        const y = targetFrom.y + (targetTo.y - targetFrom.y) * t;
        const w = targetFrom.width + (targetTo.width - targetFrom.width) * t;
        const h = targetFrom.height + (targetTo.height - targetFrom.height) * t;
        return Qt.rect(x, y, Math.max(1, w), Math.max(1, h));
    }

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
    // Short enough that the card catches up with the mapped window before niri
    // gives up holding it, long enough to read as a move rather than a jump.
    readonly property int retargetDuration: motionDisabled ? 0 : Math.max(90, Math.min(180, motionDuration))

    // progress is linear time. Each axis is mapped through its own AOSP path.
    property real progress: 0
    property bool fading: false
    // 0→1 on activation, so the card is visible with a lift on the very first
    // frame instead of waiting for WindowPending in an invisible state.
    property real takeoff: 0
    readonly property real xProgress: Aosp.appOpenX(progress)
    readonly property real yProgress: Aosp.emphasized(progress)
    readonly property real sizeProgress: yProgress * Aosp.bounceScale(progress, motionBounce)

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

    function serviceTargetRect() {
        if (!SessionService.launchPlaceholderHasTarget)
            return iconRect;
        return Qt.rect(
            SessionService.launchPlaceholderTargetX,
            SessionService.launchPlaceholderTargetY,
            Math.max(1, SessionService.launchPlaceholderTargetWidth),
            Math.max(1, SessionService.launchPlaceholderTargetHeight));
    }

    function startProgressAnimation(from, duration) {
        progressAnimation.stop();
        progressAnimation.from = from;
        progressAnimation.to = 1;
        progressAnimation.duration = duration !== undefined
            ? Math.max(1, Math.round(duration))
            : Math.max(1, Math.round(motionDuration * (1 - from)));
        progressAnimation.restart();
    }

    function arm() {
        progressAnimation.stop();
        blendAnimation.stop();
        takeoffAnimation.stop();
        fadeTimer.stop();
        fadeAnimation.stop();
        shownGeneration = SessionService.launchPlaceholderGeneration;
        progress = 0;
        fading = false;
        takeoff = 0;
        card.opacity = 1;
        targetBlend = 1;
        targetFrom = serviceTargetRect();
        targetTo = targetFrom;
        takeoffAnimation.restart();
        // The first frame must not depend on a reply from the app.
        if (!motionDisabled)
            startProgressAnimation(0);
    }

    // Swap in a new target rect without restarting the morph. The blend starts
    // at the rect currently on screen, so position and size stay continuous.
    function syncTarget() {
        if (!SessionService.launchPlaceholderActive)
            return;
        if (!SessionService.launchPlaceholderHasTarget)
            return;
        if (SessionService.launchPlaceholderTargetScreen
            && SessionService.launchPlaceholderTargetScreen !== SessionService.launchPlaceholderStartScreen) {
            // Do not fly a card between outputs. niri still opens the real window.
            SessionService.finishLaunchPlaceholder(shownGeneration);
            return;
        }
        const next = serviceTargetRect();
        const settled = Math.abs(next.x - targetTo.x) < 0.5 && Math.abs(next.y - targetTo.y) < 0.5
            && Math.abs(next.width - targetTo.width) < 0.5 && Math.abs(next.height - targetTo.height) < 0.5;
        if (!settled) {
            const current = windowRect;
            targetFrom = current;
            targetBlend = 0;
            targetTo = next;
            fadeTimer.stop();
            fadeAnimation.stop();
            fading = false;
            card.opacity = 1;
            if (retargetDuration <= 0) {
                targetBlend = 1;
            } else {
                blendAnimation.restart();
            }
        }
        if (motionDisabled)
            progress = 1;
        limitHandoff();
        revealAndFade();
    }

    // niri stops hiding the real window 1.5 s after it mapped, so the rest of the
    // morph must finish before that or the window would show behind the card.
    function limitHandoff() {
        if (motionDisabled || progress >= 0.999)
            return;
        const mappedAt = SessionService.launchPlaceholderMappedAt;
        if (!(mappedAt > 0))
            return;
        const budget = Math.max(80, 1200 - Math.max(0, Date.now() - mappedAt));
        const remaining = Math.round(progressAnimation.duration * (1 - progress));
        if (remaining > budget)
            startProgressAnimation(progress, budget);
    }

    function revealAndFade() {
        if (fading || !SessionService.launchPlaceholderActive)
            return;
        if (progress < 0.999 || targetBlend < 0.999)
            return;
        if (!SessionService.launchPlaceholderContentReady)
            return;
        if (!SessionService.launchPlaceholderTargetKnown) {
            SessionService.dismissLaunchPlaceholder();
            return;
        }
        fading = true;
        SessionService.revealLaunchPlaceholderWindow(shownGeneration);
        const generation = shownGeneration;
        if (motionDisabled) {
            SessionService.finishLaunchPlaceholder(generation);
            return;
        }
        fadeTimer.restart();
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
        progressAnimation.stop();
        blendAnimation.stop();
        fadeTimer.stop();
        fading = true;
        fadeAnimation.duration = Math.max(60, Math.min(80, Math.round(motionDuration * 0.4)));
        fadeAnimation.restart();
    }

    onVisibleChanged: {
        if (visible) {
            arm();
        } else {
            progressAnimation.stop();
            blendAnimation.stop();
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

        function onLaunchPlaceholderTargetRevisionChanged() {
            if (root.visible && root.onLaunchScreen)
                root.syncTarget();
        }

        function onLaunchPlaceholderContentReadyChanged() {
            if (!root.onLaunchScreen || !SessionService.launchPlaceholderContentReady
                || !SessionService.launchPlaceholderActive)
                return;
            if (root.motionDisabled)
                root.progress = 1;
            root.limitHandoff();
            root.revealAndFade();
        }

        function onLaunchPlaceholderActiveChanged() {
            if (!SessionService.launchPlaceholderActive) {
                progressAnimation.stop();
                blendAnimation.stop();
                fadeTimer.stop();
                fadeAnimation.stop();
            }
        }
    }

    NumberAnimation {
        id: progressAnimation
        target: root
        property: "progress"
        from: 0
        to: 1
        duration: 500
        easing.type: Easing.Linear
        onFinished: root.revealAndFade()
    }

    NumberAnimation {
        id: blendAnimation
        target: root
        property: "targetBlend"
        from: 0
        to: 1
        duration: root.retargetDuration
        easing.type: Easing.OutCubic
        onFinished: root.revealAndFade()
    }

    Timer {
        id: fadeTimer
        interval: 16
        onTriggered: {
            if (root.motionDisabled || root.motionDuration <= 0) {
                SessionService.finishLaunchPlaceholder(root.shownGeneration);
                return;
            }
            fadeAnimation.duration = root.motionDisabled ? 1 : Math.max(60, Math.min(80, Math.round(root.motionDuration * 0.4)));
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
        visible: root.onLaunchScreen && !root.motionDisabled
    }

    Item {
        id: card
        visible: root.targetOnLaunchScreen && !root.motionDisabled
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
            // A slow client should see its icon inside the expanded splash until handoff.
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
