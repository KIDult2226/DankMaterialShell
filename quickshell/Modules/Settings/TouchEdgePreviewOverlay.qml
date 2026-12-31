pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common
import "../../Common/TouchEdgeZoneGeometry.js" as ZoneGeometry

Variants {
    id: root

    property real zoneWidth: 0
    property real previewOpacity: 1
    property bool edgeTop: false
    property bool edgeBottom: false
    property bool edgeLeft: false
    property bool edgeRight: false
    property bool cornerTopLeft: false
    property bool cornerTopRight: false
    property bool cornerBottomLeft: false
    property bool cornerBottomRight: false

    readonly property color zoneColor: Theme.withAlpha(Theme.primary, 0.3)

    function zoneCells(width, height, zone) {
        return ZoneGeometry.zoneCells(width, height, zone, {
            "edgeTop": edgeTop,
            "edgeBottom": edgeBottom,
            "edgeLeft": edgeLeft,
            "edgeRight": edgeRight,
            "cornerTopLeft": cornerTopLeft,
            "cornerTopRight": cornerTopRight,
            "cornerBottomLeft": cornerBottomLeft,
            "cornerBottomRight": cornerBottomRight
        });
    }

    model: Quickshell.screens

    PanelWindow {
        id: previewWindow

        required property var modelData

        screen: modelData
        visible: true
        color: "transparent"

        WlrLayershell.namespace: "dms:touch-edge-preview"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusiveZone: -1
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        anchors {
            top: true
            bottom: true
            left: true
            right: true
        }

        mask: Region {}

        Item {
            id: zoneLayer

            anchors.fill: parent
            opacity: root.previewOpacity

            Repeater {
                model: root.zoneCells(zoneLayer.width, zoneLayer.height, root.zoneWidth)

                Rectangle {
                    required property var modelData

                    x: modelData.x
                    y: modelData.y
                    width: modelData.width
                    height: modelData.height
                    color: root.zoneColor
                }
            }
        }
    }
}
