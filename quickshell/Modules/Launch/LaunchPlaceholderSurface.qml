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
        const d = [
            [0, cy - (w.y + w.height)],
            [1, w.x - cx],
            [2, cx - (w.x + w.width)],
            [3, w.y - cy]
        ];
        let best = d[0];
        for (let n = 1; n < d.length; n++) {
            if (d[n][1] > best[1])
                best = d[n];
        }
        return best[0];
    }
    property real genieMorph: 1
    property bool fading: false

    readonly property bool onLaunchScreen: screen !== null
        && SessionService.launchPlaceholderScreenName === screen.name

    onVisibleChanged: {
        if (visible) {
            genieMorph = 1;
            fading = false;
            shader.opacity = 1;
            if (SessionService.launchPlaceholderHasTarget)
                genieAnimation.restart();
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
                shader.opacity = 1;
                genieAnimation.restart();
            }
        }

        function onLaunchPlaceholderContentReadyChanged() {
            if (SessionService.launchPlaceholderContentReady && SessionService.launchPlaceholderHasTarget)
                fadeTimer.restart();
        }

        function onLaunchPlaceholderActiveChanged() {
            if (!SessionService.launchPlaceholderActive) {
                genieAnimation.stop();
                fadeTimer.stop();
                fadeAnimation.stop();
            }
        }
    }

    Timer {
        id: fadeTimer
        interval: 250
        onTriggered: fadeAnimation.restart()
    }

    NumberAnimation {
        id: fadeAnimation
        target: shader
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
    }

    // Zero-delay feedback: the app icon at the click point while the app has
    // not produced a pending window rect yet. It is the Genie start point.
    Image {
        id: startIcon
        visible: root.visible && root.onLaunchScreen
            && !SessionService.launchPlaceholderHasTarget
        x: root.iconRect.x
        y: root.iconRect.y
        width: root.iconRect.width
        height: root.iconRect.height
        source: SessionService.launchPlaceholderIcon
        sourceSize: Qt.size(width, height)
        asynchronous: true
        smooth: true
        fillMode: Image.PreserveAspectFit
        scale: root.visible ? 1 : 0.72
        opacity: 1
        Behavior on scale { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
    }

    // The placeholder card content is rendered at the final window rect and
    // warped by the Genie shader; its texture is never translated.
    Item {
        id: cardContent
        width: root.windowRect.width
        height: root.windowRect.height

        Rectangle {
            anchors.fill: parent
            radius: Theme.windowRadius
            color: Theme.readableSurface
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

            fragmentShader: `
precision highp float;
varying vec2 qt_TexCoord0;
uniform sampler2D niri_tex;
uniform vec4 window_rect;
uniform vec4 target_rect;
uniform vec4 texture_rect;
uniform vec2 area_origin;
uniform vec2 effect_size;
uniform float dpr;
uniform float edge;
uniform float morph;

vec2 to_axis(vec2 p) {
    if (edge < 0.5) return p;
    if (edge < 1.5) return vec2(p.y, -p.x);
    if (edge < 2.5) return p.yx;
    return vec2(p.x, -p.y);
}
vec2 from_axis(vec2 p) {
    if (edge < 0.5) return p;
    if (edge < 1.5) return vec2(-p.y, p.x);
    if (edge < 2.5) return p.yx;
    return vec2(p.x, -p.y);
}
vec4 axis_rect(vec4 r) {
    vec2 a = to_axis(r.xy);
    vec2 b = to_axis(r.xy + r.zw);
    return vec4(min(a, b), abs(b - a));
}
float funnel_pull(float distance) {
    float u = clamp(distance, 0.0, 1.0);
    for (int i = 0; i < 4; i++) {
        float y = u * (1.35 + u * (-0.75 + 0.4 * u));
        float dy = 1.35 + u * (-1.5 + 1.2 * u);
        u = clamp(u - (y - distance) / dy, 0.0, 1.0);
    }
    return u * u * (3.0 - 2.0 * u);
}
void main() {
    vec4 w = axis_rect(window_rect);
    vec4 t = axis_rect(target_rect);
    vec2 point = to_axis(area_origin + qt_TexCoord0 * effect_size);
    float lead = smoothstep(0.0, 0.55, morph);
    float gather = smoothstep(0.0, 0.4, morph);
    float lag = smoothstep(0.38, 1.0, morph);
    float mouth = t.y + t.w * 0.5;
    float far_edge = mix(w.y, mouth, lag);
    float feed = smoothstep(0.55, 1.0, morph);
    float near_edge = mix(w.y + w.w, mouth, lead) + w.w * feed;
    float length = max(near_edge - far_edge, 0.001);
    float row = (point.y - far_edge) / length;
    float distance = clamp((point.y - w.y) / max(mouth - w.y, 0.001), 0.0, 1.0);
    float pull = funnel_pull(distance) * gather;
    float width = mix(w.z, t.z, pull);
    float center = mix(w.x + w.z * 0.5, t.x + t.z * 0.5, pull);
    float column = (point.x - center) / max(width, 0.001) + 0.5;
    vec2 src_pt = from_axis(w.xy + vec2(column, row) * w.zw);
    vec2 uv = (src_pt - window_rect.xy) / window_rect.zw;
    uv = (uv - texture_rect.xy) / texture_rect.zw;
    vec2 extent = (edge < 0.5 || edge > 2.5)
        ? vec2(width, length) : vec2(length, width);
    vec2 coverage = clamp(min(uv, 1.0 - uv) * extent * texture_rect.zw * dpr + 0.5, 0.0, 1.0);
    vec4 texture_bounds = axis_rect(vec4(window_rect.xy + texture_rect.xy * window_rect.zw,
                                        texture_rect.zw * window_rect.zw));
    float intake = mix(max(mouth, texture_bounds.y + texture_bounds.w), mouth, lead);
    float intake_coverage = clamp((intake - point.y) * dpr + 0.5, 0.0, 1.0);
    vec4 color = texture2D(niri_tex, clamp(uv, 0.0, 1.0))
        * (coverage.x * coverage.y * intake_coverage);
    gl_FragColor = color;
}
`
        }
    }
}
