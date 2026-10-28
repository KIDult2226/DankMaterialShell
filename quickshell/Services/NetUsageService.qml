// Per-process network usage (Dux fork extension).
// Polls the shell RPC dgop.processNet and keeps a sorted snapshot for the
// network speed popout.
pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.Common
import qs.Services

Singleton {
    id: root

    property var processes: []
    property bool loading: false
    property string sortBy: "total"

    onSortByChanged: reSort()

    function rateKey(process) {
        if (sortBy === "rx")
            return process.rxRate || 0;
        if (sortBy === "tx")
            return process.txRate || 0;
        return (process.rxRate || 0) + (process.txRate || 0);
    }

    function reSort() {
        const sorted = processes.slice();
        sorted.sort((a, b) => rateKey(b) - rateKey(a));
        processes = sorted;
    }

    function refresh() {
        if (loading || !DMSService.isConnected)
            return;
        loading = true;
        DMSService.sendRequest("dgop.processNet", {
            "limit": 12
        }, response => {
            loading = false;
            if (!response || response.error)
                return;
            const payload = response.result || response.data || {};
            processes = payload.processes || [];
            reSort();
        }, 4000);
    }
}
