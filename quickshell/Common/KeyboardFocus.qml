pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Services

// Manages keyboard focus policy for popouts, modals, and Hyprland focus grabs
Singleton {
    id: root

    function keyboardFocus(active, customFocus) {
        if (PopoutManager.screenshotActive)
            return WlrKeyboardFocus.None;
        if (customFocus !== null && customFocus !== undefined)
            return customFocus;
        if (!active)
            return WlrKeyboardFocus.None;
        if (CompositorService.useHyprlandFocusGrab)
            return WlrKeyboardFocus.OnDemand;
        return WlrKeyboardFocus.Exclusive;
    }

    function wantsGrab(active, customFocus) {
        return CompositorService.useHyprlandFocusGrab && keyboardFocus(active, customFocus) === WlrKeyboardFocus.OnDemand;
    }

    // Niri resolves keyboard focus from the active output, so a layer surface
    // opened on another display (dock drawer, bar popout, edge gesture) gets no
    // keys until that output is active. Make the clicked output active before
    // the surface requests keyboard focus.
    function focusNiriOutputForScreen(screenOrName) {
        if (!CompositorService.isNiri || typeof NiriService === "undefined")
            return false;
        const name = typeof screenOrName === "string" ? screenOrName : (screenOrName?.name ?? "");
        if (!name || NiriService.currentOutput === name)
            return false;
        NiriService.focusMonitor(name);
        return true;
    }

    function captureActiveToplevel() {
        return ToplevelManager.activeToplevel;
    }

    function restoreToplevel(toplevel) {
        if (toplevel)
            Qt.callLater(() => toplevel.activate());
        return null;
    }

    property list<var> barWindows: []

    function registerBarWindow(window) {
        if (!window || barWindows.indexOf(window) !== -1)
            return;
        barWindows = barWindows.concat([window]);
    }

    function unregisterBarWindow(window) {
        const idx = barWindows.indexOf(window);
        if (idx === -1)
            return;
        const next = barWindows.slice();
        next.splice(idx, 1);
        barWindows = next;
    }

    // Popout and island focus grabs admit these, so clicking one doesn't dismiss them.
    property list<var> grabPeerWindows: []

    function registerGrabPeerWindow(window) {
        if (window && grabPeerWindows.indexOf(window) === -1)
            grabPeerWindows = grabPeerWindows.concat([window]);
    }

    function unregisterGrabPeerWindow(window) {
        grabPeerWindows = grabPeerWindows.filter(w => w !== window);
    }
}
