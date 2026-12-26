pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Services
import "LauncherOrigin.js" as LauncherOrigin

DLauncherV2ModalRouted {
    id: root

    readonly property var router: PopoutService.dankIslandRouter

    function _targetScreen() {
        return LauncherOrigin.resolveScreen(PopoutService.launcherOrigin, Quickshell.screens, CompositorService.getFocusedScreen());
    }

    hostOpen: router?.launcherOpen ?? false
    // Last-used routing already went through PopoutService, so a standard bar owns the launcher here.
    shouldBypassHost: () => SettingsData.sharedShortcutsFollowLastUsed(root._targetScreen())
    openHost: (query, mode) => {
        const screen = root._targetScreen();
        KeyboardFocus.focusNiriOutputForScreen(screen);
        const accepted = router?.openLauncher?.(query, mode, screen) ?? false;
        if (accepted)
            PopoutService.launcherOrigin = null;
        return accepted;
    }
    toggleHost: (query, mode) => {
        if (router?.launcherOpen ?? false) {
            const closed = router?.toggleLauncher?.(query, mode) ?? false;
            if (closed) {
                PopoutService.launcherOrigin = null;
                return true;
            }
        }
        const screen = root._targetScreen();
        KeyboardFocus.focusNiriOutputForScreen(screen);
        const accepted = router?.toggleLauncher?.(query, mode, screen) ?? false;
        if (accepted)
            PopoutService.launcherOrigin = null;
        return accepted;
    }
    closeHost: () => PopoutService.closeIslandActivity("launcher")
}
