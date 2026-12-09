import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.Services

// Shell launch card drawn with the same Genie funnel math as niri's
// render_helpers/shaders/genie.frag. The card content is a texture; it is
// warped from the clicked icon into the predicted window rect, never moved
// with x/y/width/height animations.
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

    readonly property int iconSize: 64
    readonly property rect iconRect: screen ? Qt.rect(
        SessionService.launchPlaceholderOriginX - screen.x - iconSize / 2,
        SessionService.launchPlaceholderOriginY - screen.y - iconSize / 2,
        iconSize, iconSize) : Qt.rect(0, 0, iconSize, iconSize)
    readonly property rect windowRect: SessionService.launchPlaceholderHasTarget ? Qt.rect(
        SessionService.launchPlaceholderTargetX,
        SessionService.launchPlaceholderTargetY,
        Math.max(1, SessionService.launchPlaceholderTargetWidth),
        Math.max(1, SessionService.launchPlaceholderTargetHeight)) : iconRect
    readonly property rect genieArea: {
        const x = Math.min(windowRect.x, iconRect.x) - 20;
        const y = Math.min(windowRect.y, iconRect.y) - 20;
        const r = Math.max(windowRect.x + windowRect.width, iconRect.x + iconRect.width) + 20;
        const b = Math.max(windowRect.y + windowRect.height, iconRect.y + iconRect.height) + 20;
        return Qt.rect(x, y, Math.max(1, r - x), Math.max(1, b - y));
    }
    readonly property real edge: {
        const w = windowRect;
        const i = iconRect;
        const cx = i.x + i.width / 2;
        const cy = i.y + i.height / 2;
        // Nearest edge, not the largest signed gap. A dock icon near the
        // bottom must funnel through the bottom even when it is sideways
        // outside a narrow window.
        const d = [
            [0, Math.abs(cy - (w.y + w.height))],
            [1, Math.abs(cx - w.x)],
            [2, Math.abs(cx - (w.x + w.width))],
            [3, Math.abs(cy - w.y)]
        ];
        let best = d[0];
        for (let n = 1; n < d.length; n++) {
            if (d[n][1] < best[1])
                best = d[n];
        }
        return best[0];
    }
    property real genieMorph: 1
    property bool fading: false
    property bool genieRunning: false

    readonly property bool onLaunchScreen: screen !== null
        && SessionService.launchPlaceholderScreenName === screen.name

    onVisibleChanged: {
        if (visible) {
            genieMorph = 1;
            fading = false;
            contentRoot.opacity = 1;
            if (SessionService.launchPlaceholderHasTarget) {
                genieRunning = true;
                genieAnimation.restart();
            }
        } else {
            genieAnimation.stop();
            fadeTimer.stop();
            fadeAnimation.stop();
        }
    }

    Connections {
        target: SessionService

        function onLaunchPlaceholderHasTargetChanged() {
            if (SessionService.launchPlaceholderHasTarget) {
                genieMorph = 1;
                fading = false;
                contentRoot.opacity = 1;
                genieRunning = true;
                genieAnimation.restart();
            }
        }

        function onLaunchPlaceholderContentReadyChanged() {
            if (SessionService.launchPlaceholderContentReady && SessionService.launchPlaceholderActive && !root.genieRunning)
                fadeTimer.restart();
        }

        function onLaunchPlaceholderActiveChanged() {
            if (!SessionService.launchPlaceholderActive) {
                genieAnimation.stop();
                genieRunning = false;
                fadeTimer.stop();
                fadeAnimation.stop();
            }
        }
    }

    Timer {
        id: fadeTimer
        interval: 80
        onTriggered: fadeAnimation.restart()
    }

    NumberAnimation {
        id: fadeAnimation
        target: contentRoot
        property: "opacity"
        from: 1
        to: 0
        duration: 160
        easing.type: Easing.OutCubic
        onFinished: SessionService.finishLaunchPlaceholder()
    }

    NumberAnimation {
        id: genieAnimation
        target: root
        property: "genieMorph"
        from: 1
        to: 0
        duration: 420
        easing.type: Easing.OutCubic
        onFinished: {
            root.genieRunning = false;
            if (SessionService.launchPlaceholderContentReady)
                fadeTimer.restart();
        }
    }

    // Immediate feedback: this small card is visible from the click until
    // niri reports the window target. Without it the overlay is empty during
    // app startup, which reads as "no animation at all".
    Item {
        id: waitingCard
        visible: root.onLaunchScreen
            && SessionService.launchPlaceholderActive
            && !SessionService.launchPlaceholderHasTarget
        width: 176
        height: 132
        x: Math.max(8, Math.min(root.width - width - 8,
            root.iconRect.x + root.iconRect.width / 2 - width / 2))
        y: Math.max(8, Math.min(root.height - height - 8,
            root.iconRect.y - height - 10))
        scale: visible ? 1 : 0.72
        opacity: visible ? 1 : 0

        Behavior on scale {
            NumberAnimation {
                duration: 140
                easing.type: Easing.OutCubic
            }
        }
        Behavior on opacity {
            NumberAnimation {
                duration: 140
                easing.type: Easing.OutCubic
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: Theme.windowRadius
            color: Theme.surfaceContainer
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.10)
        }

        Image {
            id: waitingIcon
            anchors.top: parent.top
            anchors.topMargin: 16
            anchors.horizontalCenter: parent.horizontalCenter
            width: 56
            height: 56
            source: SessionService.launchPlaceholderIcon
            sourceSize: Qt.size(width, height)
            asynchronous: true
            smooth: true
            fillMode: Image.PreserveAspectFit
        }

        Text {
            anchors.top: waitingIcon.bottom
            anchors.topMargin: 10
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width - 24
            text: SessionService.launchPlaceholderTitle
            color: Theme.surfaceText
            font.pixelSize: Theme.fontSizeSmall
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            visible: text.length > 0
        }
    }

    Item {
        id: contentRoot
        anchors.fill: parent
        opacity: 1

    // The placeholder card content is rendered at the final window rect and
    // warped by the Genie shader; its texture is never translated.
    Item {
        id: cardContent
        width: root.windowRect.width
        height: root.windowRect.height

        Rectangle {
            anchors.fill: parent
            radius: Theme.windowRadius
            // The mask must hide the real window until it fades; readableSurface
            // is deliberately translucent and lets the window show through.
            color: Theme.surfaceContainer
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.10)
        }

        Image {
            id: cardIcon
            anchors.centerIn: parent
            width: Math.min(96, parent.width - 32)
            height: width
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
            visible: SessionService.launchPlaceholderTitle.length > 0
        }
    }

    Item {
        id: shader
        visible: root.onLaunchScreen
            && SessionService.launchPlaceholderHasTarget
        x: root.genieArea.x
        y: root.genieArea.y
        width: root.genieArea.width
        height: root.genieArea.height

        ShaderEffectSource {
            id: cardSource
            sourceItem: cardContent
            x: root.windowRect.x - root.genieArea.x
            y: root.windowRect.y - root.genieArea.y
            width: root.windowRect.width
            height: root.windowRect.height
            hideSource: true
            live: true
            recursive: false
        }

        ShaderEffect {
            id: genieShader
            anchors.fill: parent
            property ShaderEffectSource niri_tex: cardSource
            property vector4d window_rect: Qt.vector4d(
                root.windowRect.x, root.windowRect.y,
                root.windowRect.width, root.windowRect.height)
            property vector4d target_rect: Qt.vector4d(
                root.iconRect.x, root.iconRect.y,
                root.iconRect.width, root.iconRect.height)
            property vector4d texture_rect: Qt.vector4d(0, 0, 1, 1)
            property vector2d area_origin: Qt.vector2d(root.genieArea.x, root.genieArea.y)
            property vector2d effect_size: Qt.vector2d(root.genieArea.width, root.genieArea.height)
            property real dpr: root.screen ? root.screen.devicePixelRatio : 1
            property real edge: root.edge
            property real morph: root.genieMorph

            fragmentShader: Qt.resolvedUrl("../../Shaders/qsb/genie.frag.qsb")

        }
    }
    }
}
