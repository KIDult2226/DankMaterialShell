pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.Services

Variants {
    id: root

    readonly property real radius: Math.min(SettingsData.screenCornerRadius, ShellLayout.screenCornerLimit) + 1
    readonly property real extent: Math.ceil(radius) + 2

    // One tiny window per screen corner instead of a full-screen transparent
    // overlay. The overlay had to be composited over every damaged region in
    // the middle of the output even though only the four corner cutouts paint.
    readonly property var corners: {
        const list = [];
        for (const screen of ShellLayout.realScreens) {
            for (const corner of ["topLeft", "topRight", "bottomLeft", "bottomRight"])
                list.push({
                    screen,
                    corner
                });
        }
        return list;
    }

    model: corners

    delegate: PanelWindow {
        id: win

        required property var modelData

        readonly property string corner: modelData.corner
        readonly property bool topCorner: corner === "topLeft" || corner === "topRight"
        readonly property bool leftCorner: corner === "topLeft" || corner === "bottomLeft"
        readonly property bool frameOnScreen: FrameTransitionState.effectiveFrameEnabled && SettingsData.isScreenInPreferences(modelData.screen, SettingsData.frameScreenPreferences)
        readonly property bool fullscreenOnScreen: !SettingsData.screenCornersOverFullscreen && (CompositorService.fullscreenToplevelOnScreen(modelData.screen) || CompositorService.visibleNiriFullscreenToplevelOnScreen(modelData.screen))

        screen: modelData.screen
        visible: !frameOnScreen && !fullscreenOnScreen
        color: "transparent"
        mask: Region {}

        WlrLayershell.namespace: "dms:screen-corners"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

        anchors.top: topCorner
        anchors.bottom: !topCorner
        anchors.left: leftCorner
        anchors.right: !leftCorner

        implicitWidth: root.extent
        implicitHeight: root.extent

        ScreenCornerShape {
            corner: win.corner
            extent: root.extent
        }
    }
}
