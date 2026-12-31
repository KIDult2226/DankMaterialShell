import QtQuick
import Quickshell.Io
import qs.Common
import qs.Services
import "../../Common/BatteryChargeLimit.js" as ChargeLimit
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets
import qs.Modules.DBar.Popouts

Item {
    id: root

    readonly property color batteryStatusColor: {
        if (BatteryService.isLowBattery && !BatteryService.isCharging)
            return Theme.error;
        if (BatteryService.isCharging || BatteryService.isPluggedIn)
            return Theme.primary;
        return Theme.surfaceText;
    }

    // The sysfs names DMS can write, in the order they are tried. Hardware that
    // exposes none of them, a Lenovo IdeaPad on ideapad_laptop for instance,
    // used to run the apply script to completion without writing anything, and
    // sh exiting 0 was indistinguishable from a successful write.
    readonly property string thresholdFileList: "charge_control_limit_max charge_stop_threshold charge_control_end_threshold"
    readonly property int noThresholdExitCode: 2
    // Match by type: macsmc-battery isn't named BAT*, and scope=Device skips peripherals.
    readonly property string systemBatteries: "for bat in /sys/class/power_supply/*; do [ \"$(cat \"$bat/type\" 2>/dev/null)\" = Battery ] || continue; [ \"$(cat \"$bat/scope\" 2>/dev/null)\" = Device ] && continue; "

    property string chargeLimitBackend: Qt.platform.os === "linux" ? "detecting" : "unsupported"
    property bool chargeLimitSupported: false
    property string y900ChargeLimitStatus: "checking"
    property string y900ReadError: ""
    property string y900ApplyStatus: ""
    property int appliedChargeLimit: -1
    property int y900RequestedLimit: -1
    property bool boardProbeTimedOut: false
    property bool y900ReadTimedOut: false
    property bool y900ApplyTimedOut: false
    readonly property bool y900Busy: y900LimitRead.running || y900ApplyLimitProcess.running

    function readY900Limit() {
        if (y900LimitRead.running)
            return;
        y900ReadTimedOut = false;
        y900ReadError = "";
        if (y900ChargeLimitStatus !== "configured") {
            y900ChargeLimitStatus = "checking";
            chargeLimitSupported = false;
            appliedChargeLimit = -1;
        }
        y900LimitRead.running = true;
    }

    function y900ApplyNote() {
        if (y900ApplyStatus === "pending")
            return I18n.tr("The new limit is saved, but PM5 verification or the protection service is not ready yet.", "Y900 charge limit is saved but PM5/service is not ready");
        if (y900ApplyStatus === "cancelled")
            return I18n.tr("Authentication was cancelled; the current stored value is shown.", "Y900 charge limit apply was cancelled at the authentication prompt");
        if (y900ApplyStatus === "denied")
            return I18n.tr("This change requires the active local desktop session; the current stored value is shown.", "Y900 charge limit helper rejected the desktop session caller");
        if (y900ApplyStatus === "timeout")
            return I18n.tr("The request timed out; the current stored value is shown.", "Y900 charge limit apply timed out");
        if (y900ApplyStatus === "crashed" || y900ApplyStatus === "missing" || y900ApplyStatus === "failed")
            return I18n.tr("The last apply failed; the current stored value is shown.", "Y900 charge limit apply failed; show the stored value from the helper");
        return "";
    }

    function y900StatusText() {
        if (y900ChargeLimitStatus === "checking")
            return I18n.tr("Reading the applied Y900 hardware charge limit…", "battery settings: Y900 charge limit is being read");
        const lines = [];
        if (y900ChargeLimitStatus === "unavailable") {
            if (y900ReadError === "timeout")
                lines.push(I18n.tr("The Y900 charge-limit helper is unavailable or did not respond in time. Hardware writes are disabled; no generic sysfs fallback is used. Install or update the Y900 system services to enable this feature.", "battery settings: Y900 helper missing or unresponsive, explicitly no generic sysfs fallback"));
            else if (y900ReadError === "crashed")
                lines.push(I18n.tr("The Y900 charge-limit helper stopped unexpectedly. Hardware writes are disabled; no generic sysfs fallback is used.", "battery settings: Y900 helper crashed while reading, explicitly no generic sysfs fallback"));
            else
                lines.push(I18n.tr("The Y900 charge-limit helper is unavailable. Hardware writes are disabled; no generic sysfs fallback is used. Install or update the Y900 system services to enable this feature.", "battery settings: Y900 helper missing or older version, explicitly no generic sysfs fallback"));
            if (y900ApplyStatus === "ready")
                lines.push(I18n.tr("The last apply completed, but the stored value could not be read back.", "battery settings: Y900 charge limit readback failed"));
        } else if (y900ChargeLimitStatus === "invalid") {
            lines.push(I18n.tr("The Y900 charge-limit helper returned an invalid stored value. Hardware writes are disabled; no generic sysfs fallback is used.", "battery settings: malformed Y900 configured-limit response"));
            if (y900ApplyStatus === "ready")
                lines.push(I18n.tr("The last apply completed, but the stored value could not be read back.", "battery settings: Y900 charge limit readback failed"));
        } else {
            lines.push(I18n.tr("Applied hardware charge limit: %1%", "battery settings: actual applied Y900 hardware charge limit, not the scaled display percentage").arg(appliedChargeLimit));
            if (SettingsData.batteryChargeLimit !== appliedChargeLimit)
                lines.push(I18n.tr("Selected limit %1% has not been applied yet. Press Apply to hardware to apply it.", "battery settings: slider selection differs from the applied Y900 hardware limit").arg(SettingsData.batteryChargeLimit));
            lines.push(I18n.tr("Automatic bypass starts when the battery reaches this limit (including 100%) and releases 5 percentage points below it.", "Y900 charge-limit policy: automatic bypass starts at the applied limit and releases at a five-point hysteresis"));
        }
        const note = y900ApplyNote();
        if (note !== "")
            lines.push(note);
        return lines.join("\n");
    }

    function finishY900Apply(outcome, limit, detail) {
        y900ApplyStatus = outcome;
        if (outcome === "ready") {
            ToastService.showInfo(I18n.tr("Charge limit applied successfully"), I18n.tr("Limit set to %1%", "charge limit toast detail, %1 is a percentage number").arg(limit));
        } else if (outcome === "pending") {
            ToastService.showInfo(I18n.tr("Charge limit saved; protection is not ready yet", "Y900 charge limit was saved, but PM5 verification or its service is not ready"), I18n.tr("Limit set to %1%", "charge limit toast detail, %1 is a percentage number").arg(limit));
        } else if (outcome === "cancelled") {
            ToastService.showError(I18n.tr("Authentication was cancelled", "Y900 charge limit toast title when the authentication prompt is dismissed"), I18n.tr("The charge limit was not changed.", "Y900 charge limit toast detail when authentication is cancelled"));
        } else if (outcome === "denied") {
            ToastService.showError(I18n.tr("Charge limit change was rejected", "Y900 charge limit toast title when the helper rejects the session"), I18n.tr("Change the charge limit from the active local desktop session.", "Y900 charge limit toast detail for helper exit 65"));
        } else if (outcome === "missing") {
            ToastService.showError(I18n.tr("Y900 charge-limit helper is unavailable", "Y900 charge limit toast title when the fixed helper path cannot be executed"), I18n.tr("Install or update the Y900 system services to enable charge limit changes.", "Y900 charge limit toast detail for a missing helper"));
        } else if (outcome === "timeout") {
            ToastService.showError(I18n.tr("Applying the charge limit timed out", "Y900 charge limit toast title when the apply request exceeded its time limit"), I18n.tr("The current stored value will be read again.", "Y900 charge limit toast detail after an apply timeout"));
        } else if (outcome === "crashed") {
            ToastService.showError(I18n.tr("Failed to apply charge limit to system"), I18n.tr("The charge-limit helper stopped unexpectedly.", "Y900 charge limit toast detail when the helper crashed"));
        } else {
            ToastService.showError(I18n.tr("Failed to apply charge limit to system"), detail);
        }
        readY900Limit();
    }

    function applyY900Limit() {
        if (!ChargeLimit.canApply(chargeLimitBackend, y900ChargeLimitStatus, chargeLimitSupported, y900Busy))
            return;
        const command = ChargeLimit.y900SetCommand(SettingsData.batteryChargeLimit);
        if (command === null)
            return;
        y900RequestedLimit = Number(SettingsData.batteryChargeLimit);
        y900ApplyStatus = "";
        y900ApplyTimedOut = false;
        y900ApplyLimitProcess.command = command;
        y900ApplyLimitProcess.running = true;
    }

    Component.onCompleted: {
        BatteryService.addRef();
        if (Qt.platform.os === "linux")
            boardProbe.running = true;
    }
    Component.onDestruction: BatteryService.removeRef()

    Process {
        id: boardProbe
        running: false
        command: ChargeLimit.boardProbeCommand()
        stdout: StdioCollector { id: boardOutput }
        onExited: (exitCode, exitStatus) => {
            if (root.boardProbeTimedOut) {
                root.boardProbeTimedOut = false;
                return;
            }
            root.chargeLimitBackend = ChargeLimit.backendFor(Qt.platform.os, exitCode, boardOutput.text, exitStatus);
            if (root.chargeLimitBackend === "y900")
                root.readY900Limit();
            else if (root.chargeLimitBackend === "sysfs")
                thresholdProbe.running = true;
        }
    }

    Timer {
        id: boardProbeTimeout
        interval: 5000
        repeat: false
        running: boardProbe.running
        onTriggered: {
            if (!boardProbe.running)
                return;
            root.boardProbeTimedOut = true;
            boardProbe.running = false;
            root.chargeLimitBackend = "unknown";
        }
    }

    Process {
        id: y900LimitRead
        command: ChargeLimit.y900GetCommand()
        running: false
        stdout: StdioCollector { id: y900LimitOutput }
        onExited: (exitCode, exitStatus) => {
            if (root.y900ReadTimedOut) {
                root.y900ReadTimedOut = false;
                return;
            }
            const result = ChargeLimit.readResult(exitCode, y900LimitOutput.text, exitStatus);
            root.y900ChargeLimitStatus = result.status;
            root.y900ReadError = result.reason || "";
            root.chargeLimitSupported = result.status === "configured";
            root.appliedChargeLimit = result.status === "configured" ? result.limit : -1;
        }
    }

    Timer {
        id: y900ReadTimeout
        interval: 10000
        repeat: false
        running: y900LimitRead.running
        onTriggered: {
            if (!y900LimitRead.running)
                return;
            root.y900ReadTimedOut = true;
            y900LimitRead.running = false;
            root.y900ChargeLimitStatus = "unavailable";
            root.y900ReadError = "timeout";
            root.chargeLimitSupported = false;
            root.appliedChargeLimit = -1;
        }
    }

    Process {
        id: thresholdProbe
        running: false
        command: ["sh", "-c", root.systemBatteries + "for file in " + root.thresholdFileList + "; do [ -f \"$bat/$file\" ] && exit 0; done; done; exit 1"]
        onExited: exitCode => root.chargeLimitSupported = exitCode === 0
    }

    Process {
        id: y900ApplyLimitProcess
        command: []
        running: false
        stderr: StdioCollector { id: y900ApplyErrorOutput }
        onExited: (exitCode, exitStatus) => {
            if (root.y900ApplyTimedOut) {
                root.y900ApplyTimedOut = false;
                return;
            }
            const outcome = ChargeLimit.applyOutcome(exitCode, exitStatus, false);
            let detail = (y900ApplyErrorOutput.text || "").trim();
            if (outcome === "failed" && detail === "")
                detail = I18n.tr("Process exited with code %1", "charge limit error toast detail, %1 is the exit code").arg(exitCode);
            root.finishY900Apply(outcome, root.y900RequestedLimit, detail);
        }
    }

    Timer {
        id: y900ApplyTimeout
        interval: 120000
        repeat: false
        running: y900ApplyLimitProcess.running
        onTriggered: {
            if (!y900ApplyLimitProcess.running)
                return;
            root.y900ApplyTimedOut = true;
            y900ApplyLimitProcess.running = false;
            root.finishY900Apply("timeout", root.y900RequestedLimit, "");
        }
    }

    Process {
        id: applyLimitProcess
        command: ["pkexec", "sh", "-c", "found=0\n" + root.systemBatteries + "
  for file in " + root.thresholdFileList + "; do
    if [ -f \"$bat/$file\" ]; then
      found=1
      echo " + SettingsData.batteryChargeLimit + " > \"$bat/$file\" || exit 1
      break
    fi
  done
done
[ \"$found\" = 1 ] || exit " + root.noThresholdExitCode + "
"]
        running: false
        onExited: exitCode => {
            if (exitCode === root.noThresholdExitCode) {
                root.chargeLimitSupported = false;
                ToastService.showError(I18n.tr("Charge limit not supported on this hardware", "battery settings: toast title when sysfs has no charge threshold"), I18n.tr("No writable charge threshold file was found under /sys/class/power_supply.", "battery settings: why the charge limit could not be applied"));
            } else if (exitCode !== 0) {
                ToastService.showError(I18n.tr("Failed to apply charge limit to system"), I18n.tr("Process exited with code %1", "charge limit error toast detail, %1 is the exit code").arg(exitCode));
            } else {
                ToastService.showInfo(I18n.tr("Charge limit applied successfully"), I18n.tr("Limit set to %1%", "charge limit toast detail, %1 is a percentage number").arg(SettingsData.batteryChargeLimit));
            }
        }
    }

    BatteryHistory {
        id: history
        readonly property var device: BatteryService.usePreferred ? BatteryService.preferredDevice : BatteryService.device
        active: root.visible && BatteryService.batteryAvailable
        nativePath: device?.nativePath ?? ""
    }

    SettingsPage {
        id: mainColumn

        SettingsDeferred {
            SettingsCard {
                width: parent.width
                title: I18n.tr("Status")
                settingKey: "batteryStatusCard"
                tags: ["battery", "status", "charge", "health"]

                SettingsRow {
                    body: Column {
                        width: parent.width
                        spacing: Theme.spacingM

                        Row {
                            width: parent.width
                            spacing: Theme.spacingM

                            DIcon {
                                name: BatteryService.getBatteryIcon()
                                size: Theme.iconSizeLarge
                                color: root.batteryStatusColor
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            Column {
                                spacing: Theme.spacingXS
                                width: parent.width - Theme.iconSizeLarge - Theme.spacingM
                                anchors.verticalCenter: parent.verticalCenter

                                Row {
                                    spacing: Theme.spacingS
                                    width: parent.width

                                    StyledText {
                                        text: BatteryService.batteryAvailable ? `${BatteryService.displayBatteryLevelText}%` : ""
                                        font.pixelSize: Theme.fontSizeXLarge
                                        font.weight: Theme.fontWeightMedium
                                        color: root.batteryStatusColor
                                    }

                                    StyledText {
                                        text: BatteryService.batteryStatus
                                        font.pixelSize: Theme.fontSizeLarge
                                        font.weight: Theme.fontWeightMedium
                                        color: Theme.surfaceText
                                        anchors.verticalCenter: parent.verticalCenter
                                        elide: Text.ElideRight
                                        width: Math.max(0, parent.width - 100)
                                    }
                                }

                                StyledText {
                                    text: BatteryService.isPluggedIn ? I18n.tr("AC adapter (plugged in)") : I18n.tr("Battery power")
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.surfaceTextMedium
                                    width: parent.width
                                    elide: Text.ElideRight
                                }
                            }
                        }

                        DLinearProgress {
                            width: parent.width
                            thickness: Theme.spacingXS
                            value: BatteryService.batteryAvailable ? BatteryService.displayBatteryLevel / 100 : 0
                            color: root.batteryStatusColor
                            trackColor: Theme.withAlpha(root.batteryStatusColor, Theme.tonalTintAlpha)
                            showStopIndicator: false
                        }

                        Row {
                            width: parent.width
                            spacing: Theme.spacingM

                            Item {
                                width: (parent.width - Theme.spacingM) / 2
                                height: timeColumn.implicitHeight

                                Column {
                                    id: timeColumn
                                    width: parent.width
                                    spacing: Theme.spacingXXS

                                    StyledText {
                                        text: I18n.tr("Estimated time")
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.surfaceTextMedium
                                    }

                                    StyledText {
                                        text: {
                                            const remaining = BatteryService.formatTimeRemaining();
                                            const estimated = BatteryService.formatEstimatedTime();
                                            return estimated ? `${remaining} (${estimated})` : remaining;
                                        }
                                        font.pixelSize: Theme.fontSizeMedium
                                        font.weight: Theme.fontWeightMedium
                                        color: Theme.surfaceText
                                        width: parent.width
                                        elide: Text.ElideRight
                                    }
                                }
                            }

                            Item {
                                width: (parent.width - Theme.spacingM) / 2
                                height: healthColumn.implicitHeight

                                Column {
                                    id: healthColumn
                                    width: parent.width
                                    spacing: Theme.spacingXXS

                                    StyledText {
                                        text: I18n.tr("Health", "noun, battery health percentage label")
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.surfaceTextMedium
                                    }

                                    StyledText {
                                        text: BatteryService.batteryHealth
                                        font.pixelSize: Theme.fontSizeMedium
                                        font.weight: Theme.fontWeightMedium
                                        color: Theme.surfaceText
                                        width: parent.width
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        SettingsDeferred {
            when: BatteryService.batteryAvailable && history.samples.filter(sample => sample[2] !== 0).length > 1

            SettingsCard {
                width: parent.width
                iconName: "show_chart"
                title: I18n.tr("History")
                settingKey: "batteryHistory"
                tags: ["battery", "history", "graph", "charge"]

                BatteryHistoryChart {
                    height: implicitHeight
                    color: "transparent"
                    pad: 0
                    samples: history.samples
                    rangeStart: history.rangeStart
                    rangeEnd: history.rangeEnd
                    deviceName: !BatteryService.usePreferred && BatteryService.batteries.length > 1 ? history.device?.model || history.device?.nativePath || "" : ""
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                width: parent.width
                iconName: "tune"
                title: I18n.tr("Protection", "battery settings card title for charge limit")
                settingKey: "batteryProtection"
                tags: ["battery", "protection", "charge", "limit"]

                SettingsSliderRow {
                    settingKey: "batteryChargeLimit"
                    text: I18n.tr("Charge limit")
                    value: SettingsData.batteryChargeLimit
                    minimum: 50
                    maximum: 100
                    onSliderValueChanged: newValue => SettingsData.set("batteryChargeLimit", newValue)
                }

                SettingsToggleRow {
                    settingKey: "batteryScaleToChargeLimit"
                    text: I18n.tr("Scale battery level to charge limit", "battery settings: toggle to scale the displayed percentage so the charge limit represents 100%")
                    description: I18n.tr("Only scales the displayed battery percentage; it does not change the hardware charge limit", "battery settings: display scaling is separate from the hardware charge limit")
                    checked: SettingsData.batteryScaleToChargeLimit
                    onToggled: checked => SettingsData.set("batteryScaleToChargeLimit", checked)
                }

                SettingsToggleRow {
                    settingKey: "batteryScaleAlertThresholds"
                    text: I18n.tr("Scale low and critical alert thresholds", "battery settings: toggle to apply low and critical alert thresholds to the charge-limit-scaled battery percentage")
                    description: I18n.tr("Use the scaled battery level for alert thresholds and percentages", "battery settings: explains that low and critical alerts trigger and report percentages on the scaled battery level")
                    checked: SettingsData.batteryScaleAlertThresholds
                    visible: SettingsData.batteryScaleToChargeLimit
                    onToggled: checked => SettingsData.set("batteryScaleAlertThresholds", checked)
                }

                SettingsRow {
                    visible: Qt.platform.os === "linux" && BatteryService.batteryAvailable && root.chargeLimitBackend === "unknown"
                    body: StyledText {
                        width: parent.width
                        text: I18n.tr("Could not identify this system's battery-limit backend. Hardware writes are disabled.", "battery settings: board identity detection failed, disable writes safely")
                        wrapMode: Text.WordWrap
                        color: Theme.surfaceVariantText
                        font.pixelSize: Theme.fontSizeMedium
                    }
                }

                SettingsRow {
                    visible: Qt.platform.os === "linux" && BatteryService.batteryAvailable && root.chargeLimitBackend === "sysfs" && !root.chargeLimitSupported
                    body: StyledText {
                        width: parent.width
                        text: I18n.tr("No writable charge threshold file was found under /sys/class/power_supply.", "battery settings: why the charge limit could not be applied")
                        wrapMode: Text.WordWrap
                        color: Theme.surfaceVariantText
                        font.pixelSize: Theme.fontSizeMedium
                    }
                }

                SettingsRow {
                    visible: Qt.platform.os === "linux" && BatteryService.batteryAvailable && root.chargeLimitBackend === "y900"
                    body: StyledText {
                        width: parent.width
                        text: root.y900StatusText()
                        wrapMode: Text.WordWrap
                        color: Theme.surfaceVariantText
                        font.pixelSize: Theme.fontSizeMedium
                    }
                }

                SettingsRow {
                    visible: Qt.platform.os === "linux" && BatteryService.batteryAvailable && root.chargeLimitSupported && (root.chargeLimitBackend === "sysfs" || root.chargeLimitBackend === "y900")
                    body: Row {
                        width: parent.width
                        height: applyButton.height
                        layoutDirection: I18n.isRtl ? Qt.LeftToRight : Qt.RightToLeft

                        Item {
                            width: Theme.spacingM
                            height: 1
                        }

                        DButton {
                            id: applyButton
                            text: I18n.tr("Apply to hardware")
                            iconName: "lock"
                            enabled: ChargeLimit.canApply(root.chargeLimitBackend, root.y900ChargeLimitStatus, root.chargeLimitSupported, root.y900Busy || applyLimitProcess.running)
                            onClicked: {
                                if (root.chargeLimitBackend === "y900")
                                    root.applyY900Limit();
                                else if (ChargeLimit.canApply(root.chargeLimitBackend, root.y900ChargeLimitStatus, root.chargeLimitSupported, applyLimitProcess.running))
                                    applyLimitProcess.running = true;
                            }
                        }
                    }
                }

                SettingsToggleRow {
                    settingKey: "batteryNotifyChargeLimit"
                    text: I18n.tr("Notify when limit is reached")
                    checked: SettingsData.batteryNotifyChargeLimit
                    onToggled: checked => SettingsData.set("batteryNotifyChargeLimit", checked)
                }

                SettingsButtonGroupRow {
                    settingKey: "batteryChargeLimitNotificationType"
                    text: I18n.tr("Alert style")
                    model: [I18n.tr("Toast", "noun, battery alert style option, small popup message"), I18n.tr("Notification")]
                    visible: SettingsData.batteryNotifyChargeLimit
                    currentIndex: SettingsData.batteryChargeLimitNotificationType
                    onSelectionChanged: (index, selected) => {
                        if (selected) {
                            SettingsData.set("batteryChargeLimitNotificationType", index);
                        }
                    }
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                width: parent.width
                iconName: "notifications"
                title: I18n.tr("Alerts", "noun, battery settings card title for low battery alerts")
                settingKey: "batteryAlerts"
                tags: ["battery", "alerts", "low", "warning"]

                SettingsSliderRow {
                    settingKey: "batteryLowThreshold"
                    text: I18n.tr("Low threshold")
                    value: SettingsData.batteryLowThreshold
                    minimum: 5
                    maximum: 40
                    onSliderValueChanged: newValue => SettingsData.set("batteryLowThreshold", newValue)
                }

                SettingsToggleRow {
                    settingKey: "batteryNotifyLow"
                    text: I18n.tr("Low notification")
                    checked: SettingsData.batteryNotifyLow
                    onToggled: checked => SettingsData.set("batteryNotifyLow", checked)
                }

                SettingsButtonGroupRow {
                    settingKey: "batteryLowNotificationType"
                    text: I18n.tr("Alert style")
                    model: [I18n.tr("Toast"), I18n.tr("Notification")]
                    enabled: SettingsData.batteryNotifyLow
                    currentIndex: SettingsData.batteryLowNotificationType
                    onSelectionChanged: (index, selected) => {
                        if (selected) {
                            SettingsData.set("batteryLowNotificationType", index);
                        }
                    }
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                width: parent.width
                iconName: "battery_alert"
                title: I18n.tr("Critical", "adjective, card title for critical battery level alerts")
                settingKey: "batteryCriticalAlerts"
                tags: ["battery", "critical", "alerts"]

                SettingsSliderRow {
                    settingKey: "batteryCriticalThreshold"
                    text: I18n.tr("Critical threshold")
                    value: SettingsData.batteryCriticalThreshold
                    minimum: 1
                    maximum: 30
                    onSliderValueChanged: newValue => SettingsData.set("batteryCriticalThreshold", newValue)
                }

                SettingsToggleRow {
                    settingKey: "batteryCriticalAnimation"
                    tags: ["battery", "critical", "indicator", "animation", "pulse", "blink"]
                    text: I18n.tr("Pulse animation", "critical battery indicator animation toggle")
                    checked: SettingsData.batteryCriticalAnimation
                    onToggled: checked => SettingsData.set("batteryCriticalAnimation", checked)
                }

                SettingsToggleRow {
                    settingKey: "batteryNotifyCritical"
                    text: I18n.tr("Critical notification")
                    checked: SettingsData.batteryNotifyCritical
                    onToggled: checked => SettingsData.set("batteryNotifyCritical", checked)
                }

                SettingsButtonGroupRow {
                    settingKey: "batteryCriticalNotificationType"
                    text: I18n.tr("Alert style")
                    model: [I18n.tr("Toast"), I18n.tr("Notification")]
                    enabled: SettingsData.batteryNotifyCritical
                    currentIndex: SettingsData.batteryCriticalNotificationType
                    onSelectionChanged: (index, selected) => {
                        if (selected) {
                            SettingsData.set("batteryCriticalNotificationType", index);
                        }
                    }
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                width: parent.width
                iconName: "power"
                title: I18n.tr("Power profiles")
                settingKey: "powerProfilesSaving"

                SettingsToggleRow {
                    settingKey: "batteryAutoPowerSaver"
                    text: I18n.tr("Auto power saver")
                    description: I18n.tr("Switches to power saver at the low battery threshold", "battery auto power saver toggle description")
                    checked: SettingsData.batteryAutoPowerSaver
                    onToggled: checked => SettingsData.set("batteryAutoPowerSaver", checked)
                }

                SettingsToggleRow {
                    settingKey: "lowerDisplayRefreshRateOnBattery"
                    tags: ["power", "battery", "display", "refresh", "rate", "60hz", "hz", "vrr"]
                    text: I18n.tr("Lower display refresh rate on battery")
                    visible: BatteryService.batteryAvailable
                    checked: SettingsData.lowerDisplayRefreshRateOnBattery
                    onToggled: checked => SettingsData.set("lowerDisplayRefreshRateOnBattery", checked)
                }

                SettingsDropdownRow {
                    settingKey: "acProfileName"
                    text: I18n.tr("Profile on AC")
                    options: [I18n.tr("Don't change"), Theme.getPowerProfileLabel(0), Theme.getPowerProfileLabel(1), Theme.getPowerProfileLabel(2)]
                    currentValue: {
                        const val = SettingsData.acProfileName;
                        const idx = ["", "0", "1", "2"].indexOf(val);
                        return idx >= 0 ? options[idx] : options[0];
                    }
                    onValueChanged: value => {
                        const idx = options.indexOf(value);
                        if (idx >= 0) {
                            SettingsData.set("acProfileName", ["", "0", "1", "2"][idx]);
                        }
                    }
                }

                SettingsDropdownRow {
                    settingKey: "batteryProfileName"
                    text: I18n.tr("Profile on battery")
                    options: [I18n.tr("Don't change"), Theme.getPowerProfileLabel(0), Theme.getPowerProfileLabel(1), Theme.getPowerProfileLabel(2)]
                    currentValue: {
                        const val = SettingsData.batteryProfileName;
                        const idx = ["", "0", "1", "2"].indexOf(val);
                        return idx >= 0 ? options[idx] : options[0];
                    }
                    onValueChanged: value => {
                        const idx = options.indexOf(value);
                        if (idx >= 0) {
                            SettingsData.set("batteryProfileName", ["", "0", "1", "2"][idx]);
                        }
                    }
                }
            }
        }
    }
}
