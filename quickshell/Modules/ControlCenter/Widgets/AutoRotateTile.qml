import QtQuick
import qs.Common
import qs.Services

CcTile {
    iconName: "screen_rotation"
    title: I18n.tr("Auto-rotate")
    active: TouchGestureService.autoRotateActive
    available: CompositorService.isNiri

    Component.onCompleted: TouchGestureService.refreshAutoRotate()
    onClicked: TouchGestureService.setAutoRotate(!TouchGestureService.autoRotateActive)
}
