import QtQuick
import qs.DCommon.Common

// Launcher list variant of DEdgeFade. The strip is already a heavily blurred
// fade, so its offscreen passes render at half logical resolution: the visual
// falloff stays the same while the FBO and shader fill cost drop ~4x.
Item {
    id: root

    required property Flickable target
    property bool inside: false
    // The blur strip is low-frequency; half logical resolution is visually
    // indistinguishable from the full-resolution strip once blurred.
    readonly property real resolutionScale: 0.5
    readonly property bool painting: loader.item?.painting ?? false

    Loader {
        id: loader

        anchors.fill: parent
        active: Style.scrollShadowsEnabled && root.visible && root.height > 0 && root.target.contentY > root.target.originY
        sourceComponent: Item {
            id: strip

            readonly property real pixelRatio: Window.window?.devicePixelRatio ?? Screen.devicePixelRatio
            // The strip in device-aligned coordinates, ending on the pixel row
            // where the view's clip starts.
            readonly property rect grid: {
                void [root.target.contentY, root.target.contentX, root.target.x, root.target.y, root.x, root.y, width, height];
                const at = mapToItem(null, 0, 0);
                const left = Math.floor(snap(at.x * pixelRatio));
                const right = Math.ceil(snap((at.x + width) * pixelRatio) - 0.01);
                const seam = Math.round(snap((at.y + height) * pixelRatio));
                const rows = Math.max(1, Math.round(height * pixelRatio));
                return Qt.rect(left / pixelRatio - at.x, (seam - rows) / pixelRatio - at.y, Math.max(1, right - left), rows);
            }
            readonly property size texels: Qt.size(Math.max(1, Math.round(grid.width * root.resolutionScale)),
                                                   Math.max(1, Math.round(grid.height * root.resolutionScale)))
            // OpenGL textures are filled upside down, which flips how an edge through pixel centres rounds
            readonly property real tie: GraphicsInfo.api === GraphicsInfo.OpenGL ? 0.01 / pixelRatio : 0
            readonly property real strength: root.inside ? Math.min(1, (root.target.contentY - root.target.originY) / root.height) : 1
            readonly property real sigma: texels.height * 0.16 * strength
            readonly property bool painting: GraphicsInfo.api !== GraphicsInfo.Software && picture.status !== ShaderEffect.Error

            function snap(pixels) {
                return Math.round(pixels * 64) / 64;
            }

            Binding {
                target: root.target
                property: "displayMarginBeginning"
                value: root.height
                when: root.target.displayMarginBeginning !== undefined
            }

            ShaderEffectSource {
                id: content

                readonly property point origin: {
                    void [strip.grid, root.target.contentX, root.target.contentY];
                    return root.target.contentItem.mapFromItem(strip, strip.grid.x, strip.grid.y);
                }

                sourceItem: root.target.contentItem
                sourceRect: Qt.rect(origin.x, origin.y - strip.tie, picture.width, picture.height)
                textureSize: strip.texels
                visible: false
            }

            ShaderEffect {
                id: columnPass

                readonly property ShaderEffectSource source: content
                readonly property real columns: 1
                readonly property real sigma: strip.sigma
                readonly property real strength: strip.strength
                readonly property size texels: strip.texels

                width: picture.width
                height: picture.height
                visible: false
                layer.enabled: true
                layer.smooth: true
                layer.textureSize: strip.texels
                fragmentShader: Qt.resolvedUrl("../../DCommon/Shaders/qsb/edge_blur.frag.qsb")
            }

            ShaderEffect {
                id: picture

                readonly property ShaderEffectSource source: columnPass
                readonly property real columns: 0
                readonly property real sigma: strip.sigma
                readonly property real strength: strip.strength
                readonly property size texels: strip.texels

                x: strip.grid.x
                y: strip.grid.y
                width: strip.grid.width / strip.pixelRatio
                height: strip.grid.height / strip.pixelRatio
                fragmentShader: Qt.resolvedUrl("../../DCommon/Shaders/qsb/edge_blur.frag.qsb")
            }
        }
    }
}
