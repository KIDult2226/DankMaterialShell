pragma Singleton

import QtQuick
import Quickshell
import qs.Common
import qs.Services

Singleton {
    id: root

    // One host per screen; Variants create and destroy them as screens change.
    property var _hosts: []

    function register(host) {
        if (!host || _hosts.includes(host))
            return;
        root._hosts = root._hosts.concat([host]);
    }

    function unregister(host) {
        if (!host)
            return;
        root._hosts = root._hosts.filter(item => item !== host);
    }

    function _hostFor(screenName) {
        if (!screenName || screenName === "")
            return null;
        return root._hosts.find(host => host?.screen?.name === screenName) ?? null;
    }

    function show(text, iconName, screenName) {
        const wanted = (text ?? "").toString();
        const icon = (iconName ?? "").toString();
        if (wanted === "")
            return "GESTURE_OSD_EMPTY";
        if (SessionData.suppressOSD)
            return "GESTURE_OSD_SUPPRESSED";

        let host = root._hostFor((screenName ?? "").trim());
        if (!host)
            host = root._hostFor(CompositorService.getFocusedScreenName());
        if (!host && root._hosts.length > 0)
            host = root._hosts[0];
        if (!host)
            return "GESTURE_OSD_NO_SCREEN";

        host.present(wanted, icon);
        return "GESTURE_OSD_SHOWN";
    }
}
