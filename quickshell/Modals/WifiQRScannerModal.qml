import QtQuick
import qs.Common
import qs.Modals.Common
import qs.Modules.Network
import qs.Services

DModal {
    id: root
    visible: false
    layerNamespace: "dms:wifi-qr-scanner"

    property bool disablePopupTransparency: true
    modalWidth: 460
    modalHeight: Math.min(dialog.implicitHeight, screenHeight - Theme.spacingXL * 2)
    directContent: dialog
    onBackgroundClicked: hide()
    onDialogClosed: dialog.stopScanning()

    function show() {
        open();
    }

    function hide() {
        dialog.stopScanning();
        close();
    }

    WifiQRScannerDialog {
        id: dialog
        onRejected: root.hide()
        onDismissRequested: root.hide()
        onPasswordRequested: ssid => {
            root.hide();
            Qt.callLater(() => PopoutService.showWifiPasswordModal(ssid));
        }
    }

    onOpened: {
        Qt.callLater(() => dialog.forceActiveFocus());
        dialog.startScanning();
    }
}
