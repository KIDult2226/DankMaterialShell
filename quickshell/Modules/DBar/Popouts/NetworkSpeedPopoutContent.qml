// Per-process network usage dashboard, opened from the bar network pill.
// Rows are sorted by total throughput with the rx/tx split kept visible.
pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Services
import "../../../Common/Format.js" as Format

Item {
    id: root

    property bool active: false
    property real contentPadding: PopoutMetrics.contentPadding
    signal dismissRequested

    // The header sums the listed processes so it always agrees with the rows;
    // interface counters include loopback and unattributed traffic.
    readonly property real totalRx: {
        let sum = 0;
        const list = NetUsageService.processes || [];
        for (let i = 0; i < list.length; i++)
            sum += list[i].rxRate || 0;
        return sum;
    }
    readonly property real totalTx: {
        let sum = 0;
        const list = NetUsageService.processes || [];
        for (let i = 0; i < list.length; i++)
            sum += list[i].txRate || 0;
        return sum;
    }

    implicitHeight: contentColumn.implicitHeight + contentPadding * 2
    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    onActiveChanged: {
        if (active) {
            NetUsageService.refresh();
            refreshTimer.restart();
        } else {
            refreshTimer.stop();
        }
    }

    Keys.onEscapePressed: event => {
        dismissRequested();
        event.accepted = true;
    }

    Timer {
        id: refreshTimer
        interval: 1200
        repeat: true
        running: root.active
        onTriggered: NetUsageService.refresh()
    }

    function baseName(path) {
        if (!path)
            return "";
        const idx = path.lastIndexOf("/");
        return idx >= 0 ? path.substring(idx + 1) : path;
    }

    function iconForProcess(row) {
        const name = ((row.name || "") + " " + (row.command || "")).toLowerCase();
        if (name.indexOf("chrome") >= 0 || name.indexOf("firefox") >= 0 || name.indexOf("msedge") >= 0 || name.indexOf("zen") >= 0 || name.indexOf("chromium") >= 0)
            return "public";
        if (name.indexOf("curl") >= 0 || name.indexOf("wget") >= 0 || name.indexOf("aria2") >= 0)
            return "download";
        if (name.indexOf("ssh") >= 0 || name.indexOf("sftp") >= 0)
            return "terminal";
        if (name.indexOf("qq") >= 0 || name.indexOf("wechat") >= 0 || name.indexOf("discord") >= 0 || name.indexOf("telegram") >= 0)
            return "forum";
        if (name.indexOf("mihomo") >= 0 || name.indexOf("clash") >= 0 || name.indexOf("v2ray") >= 0 || name.indexOf("sing-box") >= 0)
            return "vpn_lock";
        if (name.indexOf("sync") >= 0 || name.indexOf("dropbox") >= 0 || name.indexOf("onedrive") >= 0)
            return "sync";
        if (name.indexOf("steam") >= 0 || name.indexOf("game") >= 0)
            return "sports_esports";
        if (name.indexOf("docker") >= 0 || name.indexOf("containerd") >= 0)
            return "deployed_code";
        if (name.indexOf("code") >= 0 || name.indexOf("bun") >= 0 || name.indexOf("node") >= 0)
            return "code";
        return "dns";
    }

    function rowSubtitle(row) {
        return row.pid > 0 ? "PID " + row.pid : "";
    }

    DFlickable {
        anchors.fill: parent
        clip: true
        contentHeight: root.implicitHeight

        Column {
            id: contentColumn
            x: root.contentPadding
            y: root.contentPadding
            width: parent.width - root.contentPadding * 2
            spacing: PopoutMetrics.contentGap

            DCard {
                width: parent.width
                height: headerRow.implicitHeight + pad * 2
                restRadius: Theme.cornerRadiusL

                Row {
                    id: headerRow
                    width: parent.width
                    spacing: Theme.spacingM

                    DIcon {
                        name: "network_check"
                        size: Theme.iconSize
                        color: Theme.primary
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Column {
                        width: parent.width - Theme.iconSize - parent.spacing
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.spacingXXS

                        StyledText {
                            width: parent.width
                            text: I18n.tr("Network speed monitor")
                            font.pixelSize: Theme.fontSizeLarge
                            font.weight: Theme.fontWeightMedium
                            color: Theme.onSurface
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                        }

                        Row {
                            spacing: Theme.spacingM

                            StyledText {
                                text: "↓ " + Format.formatRate(root.totalRx, 1)
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.info
                                isMonospace: true
                            }

                            StyledText {
                                text: "↑ " + Format.formatRate(root.totalTx, 1)
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.error
                                isMonospace: true
                            }
                        }
                    }
                }
            }

            DCard {
                width: parent.width
                height: listColumn.implicitHeight + pad * 2
                restRadius: Theme.cornerRadiusL

                Column {
                    id: listColumn
                    width: parent.width
                    spacing: Theme.spacingS

                    Row {
                        width: parent.width
                        spacing: Theme.spacingS

                        StyledText {
                            width: Math.max(0, parent.width - sortGroup.width - parent.spacing)
                            text: I18n.tr("Processes")
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.onSurfaceVariant
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        DButtonGroup {
                            id: sortGroup

                            size: "small"
                            checkEnabled: false
                            model: [{
                                    "text": I18n.tr("Total")
                                }, {
                                    "text": I18n.tr("Download")
                                }, {
                                    "text": I18n.tr("Upload")
                                }]
                            currentIndex: NetUsageService.sortBy === "rx" ? 1 : NetUsageService.sortBy === "tx" ? 2 : 0
                            onSelectionChanged: (index, selected) => {
                                if (!selected)
                                    return;
                                NetUsageService.sortBy = index === 1 ? "rx" : index === 2 ? "tx" : "total";
                            }
                        }
                    }

                    Rectangle {
                        width: parent.width
                        height: 1
                        color: Theme.outlineVariant
                        visible: NetUsageService.processes.length > 0
                    }

                    Column {
                        id: rowsColumn
                        width: parent.width
                        spacing: Theme.spacingXXS

                        Repeater {
                            model: NetUsageService.processes

                            Item {
                                id: rowItem

                                required property var modelData
                                required property int index

                                width: rowsColumn.width
                                height: 38
                                clip: true

                                Row {
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: Theme.spacingS

                                    DIcon {
                                        name: root.iconForProcess(rowItem.modelData)
                                        size: Theme.iconSizeSmall + 2
                                        color: Theme.onSurfaceVariant
                                        anchors.verticalCenter: parent.verticalCenter
                                    }

                                    Column {
                                        width: Math.max(0, parent.width - Theme.iconSizeSmall - 2 - rxChip.width - txChip.width - parent.spacing * 3)
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 0

                                        StyledText {
                                            width: parent.width
                                            text: rowItem.modelData.name || ("[" + rowItem.modelData.pid + "]")
                                            font.pixelSize: Theme.fontSizeSmall
                                            isMonospace: true
                                            color: Theme.onSurface
                                            wrapMode: Text.NoWrap
                                            elide: Text.ElideRight
                                        }

                                        StyledText {
                                            width: parent.width
                                            text: root.rowSubtitle(rowItem.modelData)
                                            font.pixelSize: Theme.fontSizeSmall
                                            color: Theme.onSurfaceVariant
                                            wrapMode: Text.NoWrap
                                            elide: Text.ElideRight
                                            visible: text !== ""
                                        }
                                    }

                                    Rectangle {
                                        id: rxChip

                                        width: 104
                                        height: 24
                                        radius: Theme.cornerRadiusS
                                        color: Theme.withAlpha(Theme.info, 0.16)
                                        anchors.verticalCenter: parent.verticalCenter

                                        StyledText {
                                            anchors.centerIn: parent
                                            text: "↓ " + Format.formatRate(rowItem.modelData.rxRate || 0, 1)
                                            font.pixelSize: Theme.fontSizeSmall
                                            isMonospace: true
                                            font.weight: Theme.fontWeightMedium
                                            color: Theme.info
                                        }
                                    }

                                    Rectangle {
                                        id: txChip

                                        width: 104
                                        height: 24
                                        radius: Theme.cornerRadiusS
                                        color: Theme.withAlpha(Theme.error, 0.16)
                                        anchors.verticalCenter: parent.verticalCenter

                                        StyledText {
                                            anchors.centerIn: parent
                                            text: "↑ " + Format.formatRate(rowItem.modelData.txRate || 0, 1)
                                            font.pixelSize: Theme.fontSizeSmall
                                            isMonospace: true
                                            font.weight: Theme.fontWeightMedium
                                            color: Theme.error
                                        }
                                    }
                                }
                            }
                        }
                    }

                    StyledText {
                        width: parent.width
                        visible: NetUsageService.processes.length === 0
                        text: NetUsageService.loading ? I18n.tr("Sampling…") : I18n.tr("No network activity")
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.onSurfaceVariant
                        horizontalAlignment: Text.AlignHCenter
                    }
                }
            }
        }
    }
}
