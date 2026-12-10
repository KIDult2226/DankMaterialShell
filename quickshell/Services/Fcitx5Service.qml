pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.SystemTray
import qs.Common

Singleton {
    id: root

    property int consumers: 0
    readonly property bool active: consumers > 0

    // No D-Bus event to check for IME changes, so use the system tray item to check
    readonly property var fcitxItem: findItem(SystemTray.items.values)
    readonly property bool capable: DMSService.isConnected && (DMSService.capabilities?.includes("fcitx5") ?? false)
    readonly property bool available: fcitxItem !== null
    readonly property bool configurable: capable && (DMSService.capabilities?.includes("fcitx5.running") ?? false)
    property string currentIM: ""
    readonly property string currentIMLabel: displayName(fcitxItem ? fcitxItem.tooltipTitle : "", currentIM)
    readonly property string currentIMShort: shortName(currentIM)
    readonly property string currentIMIcon: TrayMenuManager.iconSourceFor(fcitxItem)
    readonly property string trayIdentity: trayIdentityOf(fcitxItem)

    onTrayIdentityChanged: {
        if (active && configurable)
            resolveTimer.restart();
    }

    onConfigurableChanged: {
        if (active && configurable)
            resolveTimer.restart();
    }

    onActiveChanged: {
        if (active && configurable)
            resolveTimer.restart();
        if (active && capable)
            DMSService.addSubscription("fcitx5.vk");
    }

    Timer {
        id: resolveTimer

        interval: Timing.debounceShort
        repeat: false
        onTriggered: root.resolve()
    }

    function findItem(items) {
        return items.find(item => item?.id === "Fcitx") ?? null;
    }

    function trayIdentityOf(item) {
        return item ? item.icon + "\u0000" + item.tooltipTitle : "";
    }

    // Keyboard variants are like "Keyboard - English (US) - English (US, intl.)", only use the part after " - "
    function displayName(tooltipTitle, rawName) {
        const title = String(tooltipTitle ?? "").trim();
        if (title === "" || title === "Input Method")
            return rawName;
        const separator = title.lastIndexOf(" - ");
        return separator > 0 ? title.slice(separator + 3) : title;
    }

    // "keyboard-us-intl" -> "us-intl"; non-keyboard IMs keep their name
    function shortName(rawName) {
        const name = String(rawName ?? "");
        return name.startsWith("keyboard-") ? name.slice(9) : name;
    }

    // ---- Fcitx5 virtual keyboard panel bridge (on-screen keyboards) ----
    // The core claims org.fcitx.Fcitx5.VirtualKeyboard only while vkActive is
    // true, so the physical keyboard keeps fcitx5's normal candidate window.
    readonly property bool virtualKeyboardSupported: capable
    property bool vkActiveState: false
    property string preeditText: ""
    property int preeditCaret: 0
    property var candidates: []
    property int candidateCursor: -1
    property bool candidatesHasPrev: false
    property bool candidatesHasNext: false
    property string activeIM: ""
    property bool vkVisible: false

    signal vkVisibilityRequested(bool visible)

    function applyVkState(data) {
        if (!data)
            return;
        if (data.visible !== undefined) {
            const visible = !!data.visible;
            if (visible !== root.vkVisible) {
                root.vkVisible = visible;
                root.vkVisibilityRequested(visible);
            }
        }
        if (data.active !== undefined)
            root.vkActiveState = !!data.active;
        if (data.preedit !== undefined)
            root.preeditText = String(data.preedit ?? "");
        if (data.caret !== undefined)
            root.preeditCaret = Number(data.caret) || 0;
        if (data.candidates !== undefined)
            root.candidates = Array.isArray(data.candidates) ? data.candidates : [];
        if (data.cursor !== undefined)
            root.candidateCursor = Number(data.cursor) || 0;
        if (data.hasPrev !== undefined)
            root.candidatesHasPrev = !!data.hasPrev;
        if (data.hasNext !== undefined)
            root.candidatesHasNext = !!data.hasNext;
        if (data.im !== undefined)
            root.activeIM = String(data.im ?? "");
    }

    function vkSetActive(open) {
        const value = !!open;
        root.vkActiveState = value;
        // Optimistic local visibility so the state echo we publish does not
        // bounce back as another show/hide request.
        root.vkVisible = value;
        request("vkSetActive", {
            "open": value
        }, (result, error) => {
            if (error) {
                root.vkActiveState = false;
                return;
            }
            if (value)
                DMSService.addSubscription("fcitx5.vk");
        }, true);
    }

    function vkSelectCandidate(index) {
        request("vkSelectCandidate", {
            "index": Number(index)
        }, null, true);
    }

    function vkPrevPage() {
        request("vkPrevPage", {}, null, true);
    }

    function vkNextPage() {
        request("vkNextPage", {}, null, true);
    }

    function vkProcessKey(keyval, keycode, state, isRelease) {
        request("vkProcessKey", {
            "keyval": Number(keyval) || 0,
            "keycode": Number(keycode) || 0,
            "state": Number(state) || 0,
            "isRelease": !!isRelease
        }, null, true);
    }

    function refreshVkState() {
        if (!capable)
            return;
        request("vkState", {}, result => root.applyVkState(result), true);
    }

    Connections {
        target: DMSService

        function onFcitx5VkEvent(data) {
            root.applyVkState(data);
        }

        function onCapabilitiesReceived() {
            if (root.capable) {
                DMSService.addSubscription("fcitx5.vk");
                root.refreshVkState();
            }
        }
    }

    function request(method, params, callback, quiet) {
        DMSService.sendRequest("fcitx5." + method, params, response => {
            const error = response?.error ?? "";
            if (error && !quiet)
                ToastService.showError(error);
            if (callback)
                callback(response?.result ?? null, error);
        });
    }

    function getConfig(uri, callback) {
        request("getConfig", {
            "uri": uri
        }, (result, error) => {
            if (!error)
                callback(result);
        });
    }

    function setConfig(uri, tree, reload) {
        request("setConfig", {
            "uri": uri,
            "value": tree
        }, reload);
    }

    function resolve() {
        if (!active || !configurable)
            return;
        request("currentIM", {}, (result, error) => {
            const name = String(result?.name ?? "").trim();
            if (name !== "")
                root.currentIM = name;
        }, true);
    }
}
