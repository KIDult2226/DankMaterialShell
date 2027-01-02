pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Services
import "LauncherOrigin.js" as LauncherOrigin

DLauncherV2ModalRouted {
    id: root

    function _targetScreen() {
        return LauncherOrigin.resolveScreen(PopoutService.launcherOrigin, Quickshell.screens, CompositorService.getFocusedScreen());
    }

    hostOpen: PopoutService.dockLauncherOpen
    openHost: (query, mode) => {
        const screen = root._targetScreen();
        KeyboardFocus.focusNiriOutputForScreen(screen);
        const accepted = PopoutService.openDockLauncher(query, mode, screen);
        if (accepted)
            PopoutService.launcherOrigin = null;
        return accepted;
    }
    toggleHost: (query, mode) => {
        const screen = root._targetScreen();
        KeyboardFocus.focusNiriOutputForScreen(screen);
        const accepted = PopoutService.toggleDockLauncher(query, mode, screen);
        if (accepted)
            PopoutService.launcherOrigin = null;
        return accepted;
    }
    closeHost: () => PopoutService.closeDockLauncher()
    onBeforeFallback: () => PopoutService.closeDockLauncher()
}
