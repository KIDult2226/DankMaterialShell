import QtQuick
import qs.Services

LabelOSD {
    id: root

    osdKind: "gesture"
    autoHideInterval: 1200

    function present(text, iconName) {
        root.label = text ?? "";
        root.iconName = iconName ?? "";
        root.show();
    }

    Component.onCompleted: GestureOsdService.register(root)
    Component.onDestruction: GestureOsdService.unregister(root)
}
