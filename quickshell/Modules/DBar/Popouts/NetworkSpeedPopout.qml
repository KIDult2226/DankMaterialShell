import QtQuick
import QtQuick.Window
import qs.Common
import qs.Widgets

DPopout {
    id: root

    layerNamespace: "dms:network-speed"
    property var triggerScreen: null

    popupWidth: 460
    popupHeight: Math.min(contentLoader.item?.implicitHeight ?? 0, Math.max(0, (screen?.height ?? Screen.height) - Theme.barHeight - Theme.spacingXL * 2))
    triggerWidth: 70
    positioning: ""
    screen: triggerScreen

    onBackgroundClicked: close()

    content: Component {
        NetworkSpeedPopoutContent {
            active: root.shouldBeVisible
            onDismissRequested: root.close()
        }
    }
}
