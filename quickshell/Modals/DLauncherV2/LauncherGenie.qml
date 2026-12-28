import QtQuick
import qs.Common

// macOS-style genie funnel for the launcher sheet. Math and the side-rail Bezier
// come from niri's render_helpers/shaders/genie.frag (side rails:
// usagimaru/GenieWarpMesh, MIT). Attribution ships with the shader as
// ../../Shaders/genie.LICENSE; the effect runs the deployed
// ../../Shaders/qsb/genie.frag.qsb. Only alive while a transition runs.
//
// Fills the surface and positions its own children: the loader must not impose
// a geometry that fights the rects handed in.
Item {
    id: root

    // The panel body (fill + content) without the full-screen scrim.
    required property Item source
    // Panel rect this sheet starts as, in surface coordinates.
    required property rect windowRect
    // Dock icon rect it folds into; may sit outside windowRect.
    required property rect targetRect
    // Area the effect has to paint: windowRect ∪ targetRect.
    required property rect bodyRect
    // 0 = settled panel, 1 = swallowed by the icon. Linear in time, like niri.
    property real morph: 0
    // Live while opening so content that resolves mid-flight enters the funnel.
    property bool live: false
    property real dpr: 1
    // 0 bottom, 1 left, 2 right, 3 top - the face the icon is displaced along.
    property int edge: 0

    // The funnel only needs a visually current sheet texture, not a full-rate
    // offscreen re-render of the whole panel. Refresh the snapshot at ~30 Hz
    // while opening; closing uses the single capture already on screen.
    readonly property int snapshotIntervalMs: 33

    function scheduleSnapshot() {
        snapshot.scheduleUpdate();
    }

    onSourceChanged: Qt.callLater(root.scheduleSnapshot)
    onLiveChanged: if (root.live) Qt.callLater(root.scheduleSnapshot)
    Component.onCompleted: Qt.callLater(root.scheduleSnapshot)

    // Same ramp as niri's genie_alpha: the sheet fades only in the last 4 %
    // toward the icon, and never at the settled window end.
    readonly property real alpha: Math.max(0, Math.min(1, (1 - morph) / 0.04))
    visible: alpha > 0.001

    // Texture only. It must never draw a rectangle of its own, and it carries
    // exactly the panel, so the shader's texture_rect is (0, 0, 1, 1).
    ShaderEffectSource {
        id: snapshot

        visible: false
        x: Math.round(root.windowRect.x)
        y: Math.round(root.windowRect.y)
        width: Math.max(1, Math.round(root.windowRect.width))
        height: Math.max(1, Math.round(root.windowRect.height))
        sourceItem: root.source
        // Scheduled snapshots replace per-frame live redraws of the panel FBO.
        live: false
        hideSource: true
        smooth: true
    }

    Timer {
        id: snapshotTimer

        interval: root.snapshotIntervalMs
        repeat: true
        running: root.live
        onTriggered: root.scheduleSnapshot()
    }

    ShaderEffect {
        x: Math.round(root.bodyRect.x)
        y: Math.round(root.bodyRect.y)
        width: Math.max(1, Math.round(root.bodyRect.width))
        height: Math.max(1, Math.round(root.bodyRect.height))
        fragmentShader: Qt.resolvedUrl("../../Shaders/qsb/genie.frag.qsb")
        opacity: root.alpha

        property vector4d window_rect: Qt.vector4d(root.windowRect.x, root.windowRect.y, root.windowRect.width, root.windowRect.height)
        property vector4d target_rect: Qt.vector4d(root.targetRect.x, root.targetRect.y, root.targetRect.width, root.targetRect.height)
        property vector4d texture_rect: Qt.vector4d(0, 0, 1, 1)
        property vector2d area_origin: Qt.vector2d(root.bodyRect.x, root.bodyRect.y)
        property vector2d effect_size: Qt.vector2d(root.bodyRect.width, root.bodyRect.height)
        property real dpr: root.dpr
        property real edge: root.edge
        property real morph: root.morph
        property var niri_tex: snapshot
    }
}
