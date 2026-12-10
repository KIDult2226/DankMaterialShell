import QtQuick
import qs.Widgets

DPopout {
    required property SystemTrayBar tray
    readonly property bool openedByHover: tray.trayMenuOpenedByHover

    // The tray menu is remeasured per tray item, so its host must be allowed to
    // retarget width; with resizeMotion=false DPopoutHost locks the first item's
    // width and a different item's menu gets clipped inside it.
    resizeMotion: true
    layerNamespace: "dms:tray-menu"
    screen: tray.parentScreen
    popupWidth: tray.trayMenuWidth
    popupHeight: tray.trayMenuHeight
    content: tray.trayMenuContent
    contentHandlesKeys: true

    function focusInitial() {
        contentLoader.item?.forceActiveFocus();
    }

    onOpened: contentLoader.item?.entryStack?.clear()
}
