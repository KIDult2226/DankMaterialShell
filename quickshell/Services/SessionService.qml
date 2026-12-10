pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.I3
import qs.Common
import qs.Services
import "../Common/SleepLock.js" as SleepLock
import "../Common/LaunchUnit.js" as LaunchUnit

Singleton {
    id: root
    readonly property var log: Log.scoped("SessionService")

    // Qt.platform.os is "unix" on the BSDs (qtdeclarative qqmlplatform.cpp)
    readonly property bool isBSD: Qt.platform.os === "unix"
    property bool hasUwsm: false
    property bool isElogind: false
    property bool loginctlCommandAvailable: false
    property bool systemctlCommandAvailable: false
    property bool userManagerAvailable: false
    property bool hibernateSupported: false
    readonly property bool softRebootSupported: systemctlCommandAvailable
    // The firmware advertises boot-to-setup in OsIndicationsSupported, the same bit logind checks
    property bool firmwareSetupAdvertised: false
    readonly property bool firmwareSetupSupported: !isBSD && firmwareSetupAdvertised && (systemctlCommandAvailable || loginctlCommandAvailable)
    property bool inhibitorAvailable: true
    // Shell-managed launch placeholder card: appears immediately on click and
    // morphs into the real window rect once niri reports it.
    readonly property bool launchPlaceholderEnabled: true
    property bool idleInhibited: false
    property string inhibitReason: "Keep system awake"
    property string nvidiaCommand: ""

    // Shell-managed launch placeholder. The overlay surface reads these while
    // the app's first buffer is still pending.
    property bool launchPlaceholderActive: false
    property string launchPlaceholderAppId: ""
    property string launchPlaceholderTitle: ""
    property string launchPlaceholderIcon: ""
    property real launchPlaceholderOriginX: 0
    property real launchPlaceholderOriginY: 0
    property real launchPlaceholderIconSize: 40
    property string launchPlaceholderStartScreen: ""
    property real launchPlaceholderRequestedX: 0
    property real launchPlaceholderRequestedY: 0
    property real launchPlaceholderRequestedIconSize: 0
    property var launchPlaceholderRequestedScreen: null
    property double launchPlaceholderRequestedAt: 0
    property string launchPlaceholderHintFile: ""
    property string launchPlaceholderTargetScreen: ""
    property bool launchPlaceholderHasTarget: false
    property bool launchPlaceholderContentReady: false
    property int launchPlaceholderWindowId: -1
    property bool launchPlaceholderRevealed: false
    property bool _launchPlaceholderExact: false
    property var _launchPlaceholderPendingTarget: null
    property real launchPlaceholderTargetX: 0
    property real launchPlaceholderTargetY: 0
    property real launchPlaceholderTargetWidth: 0
    property real launchPlaceholderTargetHeight: 0
    property var _launchPlaceholderBaseline: []
    property double _launchPlaceholderStartedAt: 0
    readonly property string launchPlaceholderScreenName: launchPlaceholderHasTarget ? launchPlaceholderTargetScreen : launchPlaceholderStartScreen

    property bool loginctlAvailable: false
    property string sessionId: ""
    property string sessionPath: ""
    property bool locked: false
    property int lockRequests: 0
    property bool active: false
    property bool idleHint: false
    property bool lockedHint: false
    property bool preparingForSleep: false
    property bool sleepRequested: false
    property string sessionType: ""
    property string userName: ""
    property string seat: ""
    property string display: ""

    signal sessionLocked
    signal sessionUnlocked
    signal sessionResumed
    signal lockEditorRequested
    signal greeterEditorRequested
    signal lidOpened
    signal loginctlStateChanged

    property bool stateInitialized: false
    property string prepareForSleepSubscriptionId: ""
    property bool prepareForSleepSubscriptionPending: false
    property string lidSubscriptionId: ""
    property bool lidSubscriptionPending: false
    property double lastResumeSignalTimestamp: 0
    property var pendingSleepFn: null

    readonly property string socketPath: Quickshell.env("DMS_SOCKET")

    Timer {
        id: sessionInitTimer
        interval: Timing.settle
        running: true
        repeat: false
        onTriggered: {
            detectEnvironmentProcess.running = true;
            if (!SettingsData.loginctlLockIntegration) {
                log.debug("loginctl lock integration disabled by user");
                return;
            }
            if (socketPath && socketPath.length > 0) {
                checkDMSCapabilities();
            } else {
                log.debug("DMS_SOCKET not set");
            }
        }
    }

    Timer {
        id: lockBeforeSleepFallback
        // Custom lockers never set WlSessionLock.secure.
        interval: Timing.hold
        repeat: false
        onTriggered: root.flushPendingSleep()
    }

    Timer {
        id: sleepRequestTimeout
        // A refused sleep or a command that skips logind never sends PrepareForSleep.
        interval: Timing.timeout
        repeat: false
        onTriggered: root.sleepRequested = false
    }

    onPreparingForSleepChanged: {
        if (!preparingForSleep)
            return;
        sleepRequestTimeout.stop();
        sleepRequested = false;
    }

    Process {
        id: detectEnvironmentProcess
        running: false
        command: ["sh", "-c", `uwsm=0; command -v uwsm >/dev/null 2>&1 && systemctl --user is-active --quiet 'wayland-wm@*.service' 2>/dev/null && uwsm=1
elogind=0; ps -eo comm= | grep -qE '^(elogind|elogind-daemon)$' && elogind=1
loginctl=0; command -v loginctl >/dev/null 2>&1 && loginctl=1
systemctl=0; usermgr=0
if command -v systemctl >/dev/null 2>&1; then systemctl=1; systemctl --user --no-pager show-environment >/dev/null 2>&1 && usermgr=1; fi
hibernate=0; grep -q disk /sys/power/state 2>/dev/null && hibernate=1
fwsetup=0; b=$(od -An -tu1 -j4 -N1 /sys/firmware/efi/efivars/OsIndicationsSupported-8be4df61-93ca-11d2-aa0d-00e098032b8c 2>/dev/null); [ -n "$b" ] && [ $(($b & 1)) = 1 ] && fwsetup=1
nvidia=; command -v prime-run >/dev/null 2>&1 && nvidia=prime-run
[ -z "$nvidia" ] && command -v nvidia-offload >/dev/null 2>&1 && nvidia=nvidia-offload
printf 'uwsm=%s\nelogind=%s\nloginctl=%s\nsystemctl=%s\nusermgr=%s\nhibernate=%s\nfwsetup=%s\nnvidia=%s\n' "$uwsm" "$elogind" "$loginctl" "$systemctl" "$usermgr" "$hibernate" "$fwsetup" "$nvidia"`]

        stdout: SplitParser {
            splitMarker: "\n"
            onRead: line => {
                const eq = line.indexOf("=");
                if (eq <= 0)
                    return;
                const value = line.substring(eq + 1).trim();
                switch (line.substring(0, eq)) {
                case "uwsm":
                    root.hasUwsm = value === "1";
                    return;
                case "elogind":
                    root.isElogind = value === "1";
                    return;
                case "loginctl":
                    root.loginctlCommandAvailable = value === "1";
                    return;
                case "systemctl":
                    root.systemctlCommandAvailable = value === "1";
                    return;
                case "usermgr":
                    root.userManagerAvailable = value === "1";
                    return;
                case "hibernate":
                    root.hibernateSupported = !root.isBSD && value === "1";
                    return;
                case "fwsetup":
                    root.firmwareSetupAdvertised = value === "1";
                    return;
                case "nvidia":
                    root.nvidiaCommand = value;
                    return;
                }
            }
        }
    }

    Process {
        id: hibernateProcess
        running: false

        property string errorOutput: ""

        stderr: SplitParser {
            splitMarker: "\n"
            onRead: data => hibernateProcess.errorOutput += data.trim()
        }

        onExited: function (exitCode) {
            if (exitCode === 0) {
                errorOutput = "";
                return;
            }
            ToastService.showError(I18n.tr("Hibernate failed"), errorOutput);
            errorOutput = "";
        }
    }

    Process {
        id: uwsmLogout
        property bool notRunning: false
        command: ["uwsm", "stop"]
        running: false

        stdout: SplitParser {
            splitMarker: "\n"
            onRead: data => {
                if (data.trim().toLowerCase().includes("not running"))
                    uwsmLogout.notRunning = true;
            }
        }

        onExited: function (exitCode) {
            if (exitCode === 0 && !notRunning) {
                return;
            }
            _logout();
        }
    }

    function escapeShellArg(arg) {
        return "'" + arg.replace(/'/g, "'\\''") + "'";
    }

    function needsShellExecution(prefix) {
        if (!prefix || prefix.length === 0)
            return false;
        return /[;&|<>()$`\\"']/.test(prefix);
    }

    function parseEnvVars(envVarsStr) {
        if (!envVarsStr || envVarsStr.trim().length === 0)
            return {};
        const envObj = {};
        const pairs = envVarsStr.trim().split(/\s+/);
        for (const pair of pairs) {
            const eqIndex = pair.indexOf("=");
            if (eqIndex > 0) {
                const key = pair.substring(0, eqIndex);
                const value = pair.substring(eqIndex + 1);
                envObj[key] = value;
            }
        }
        return envObj;
    }

    function splitShellArgs(str) {
        const args = [];
        let current = "";
        let hasToken = false;
        let quote = "";
        let escaped = false;
        for (const ch of str) {
            if (escaped) {
                current += ch;
                escaped = false;
                continue;
            }
            switch (quote) {
            case "'":
                if (ch === "'") {
                    quote = "";
                    continue;
                }
                current += ch;
                continue;
            case "\"":
                switch (ch) {
                case "\"":
                    quote = "";
                    continue;
                case "\\":
                    escaped = true;
                    continue;
                }
                current += ch;
                continue;
            }
            switch (ch) {
            case "\\":
                escaped = true;
                continue;
            case "'":
            case "\"":
                quote = ch;
                hasToken = true;
                continue;
            case " ":
            case "\t":
            case "\n":
                if (!hasToken && current.length === 0)
                    continue;
                args.push(current);
                current = "";
                hasToken = false;
                continue;
            }
            current += ch;
        }
        if (current.length > 0 || hasToken)
            args.push(current);
        return args;
    }

    // Restore pre-wrap Qt paths (Nix) so launched apps use their own.
    function restoreWrapperEnv(env) {
        const restore = (target, snapshot) => {
            const orig = Quickshell.env(snapshot);
            if (orig === null)
                return;
            env[target] = orig.length > 0 ? orig : null;
        };
        restore("NIXPKGS_QT6_QML_IMPORT_PATH", "DMS_ORIG_NIXPKGS_QT6_QML_IMPORT_PATH");
        restore("QT_PLUGIN_PATH", "DMS_ORIG_QT_PLUGIN_PATH");
        return env;
    }

    function resolveDesktopId(desktopId) {
        if (!desktopId)
            return null;
        const entry = DesktopEntries.heuristicLookup(desktopId);
        if (entry || !desktopId.endsWith(".desktop"))
            return entry;
        return DesktopEntries.heuristicLookup(desktopId.slice(0, -8));
    }

    // xdg-open's generic opener ignores Terminal=true, so resolve the handler here and launch it ourselves
    function openPath(path) {
        if (!path)
            return;
        const fallback = () => Qt.openUrlExternally("file://" + path);
        if (!DMSService.isConnected) {
            fallback();
            return;
        }
        DMSService.sendRequest("mime.getDefault", {
            "path": path
        }, response => {
            const entry = resolveDesktopId(response?.result?.desktopId);
            if (!entry) {
                fallback();
                return;
            }
            launchDesktopEntry(entry, false, [path]);
        });
    }

    function spawnApp(command, workingDirectory, environment) {
        Quickshell.execDetached({
            command,
            workingDirectory,
            environment,
            xdgActivation: true
        });
    }

    function _normalizeLaunchAppId(id) {
        return String(id || "").toLowerCase().replace(/\.desktop$/, "");
    }

    function rememberLaunchOrigin(gx, gy, screen, iconSize) {
        if (!Number.isFinite(gx) || !Number.isFinite(gy))
            return;
        root.launchPlaceholderRequestedX = gx;
        root.launchPlaceholderRequestedY = gy;
        root.launchPlaceholderRequestedIconSize = (Number.isFinite(iconSize) && iconSize > 0) ? iconSize : 0;
        root.launchPlaceholderRequestedScreen = screen || _screenAt(gx, gy);
        root.launchPlaceholderRequestedAt = Date.now();
    }

    function rememberLaunchOriginFromItem(item, modal) {
        if (!item || item.width <= 0 || item.height <= 0)
            return;
        // Modal content lives inside a positioned popout surface. Mapping to
        // the window scene includes that surface origin only by accident of
        // the current full-screen host; use the modal's content root and its
        // alignedX/alignedY so this matches LauncherContent's HoverHandler.
        const ref = modal?.contentLoader?.item ?? null;
        if (ref && Number.isFinite(modal.alignedX) && Number.isFinite(modal.alignedY)) {
            const p = item.mapToItem(ref, item.width / 2, item.height / 2);
            if (!p)
                return;
            rememberLaunchOrigin(modal.alignedX + p.x, modal.alignedY + p.y, modal.screen ?? null);
            return;
        }
        const win = item.Window ? item.Window.window : null;
        const scr = win?.screen ?? null;
        const p = item.mapToItem(null, item.width / 2, item.height / 2);
        if (!p)
            return;
        rememberLaunchOrigin(p.x + (scr?.x ?? 0), p.y + (scr?.y ?? 0), scr);
    }

    function _screenAt(gx, gy) {
        for (let i = 0; i < Quickshell.screens.length; i++) {
            const s = Quickshell.screens[i];
            if (gx >= s.x && gx < s.x + s.width && gy >= s.y && gy < s.y + s.height)
                return s;
        }
        return null;
    }

    function finishLaunchPlaceholder() {
        // If the animation ended without covering the window (timeout/failure),
        // still release niri's placeholder hold so the client is never stuck.
        if (root.launchPlaceholderActive && !root.launchPlaceholderRevealed && typeof NiriService !== "undefined")
            NiriService.requestFinishLaunchPlaceholder(root.launchPlaceholderWindowId);
        root.launchPlaceholderActive = false;
        root.launchPlaceholderHasTarget = false;
        root.launchPlaceholderContentReady = false;
        root.launchPlaceholderWindowId = -1;
        root.launchPlaceholderRevealed = false;
        root._launchPlaceholderExact = false;
        root._launchPlaceholderPendingTarget = null;
        launchPlaceholderApplyTimer.stop();
        launchPlaceholderTimer.stop();
    }

    // Called by the placeholder card the instant it covers the target rectangle.
    // niri reveals the real window at exactly that point; the card then fades.
    function revealLaunchPlaceholderWindow() {
        if (root.launchPlaceholderRevealed || !root.launchPlaceholderActive)
            return;
        root.launchPlaceholderRevealed = true;
        if (typeof NiriService !== "undefined")
            NiriService.requestFinishLaunchPlaceholder(root.launchPlaceholderWindowId);
    }

    function _startLaunchPlaceholder(desktopEntry, gx, gy) {
        if (!desktopEntry)
            return false;
        const hasRequested = root.launchPlaceholderRequestedAt > 0
            && Date.now() - root.launchPlaceholderRequestedAt < 1000;
        if (hasRequested) {
            gx = root.launchPlaceholderRequestedX;
            gy = root.launchPlaceholderRequestedY;
        } else if (Date.now() - PopoutManager.hoverCursorUpdatedAt > 2000) {
            return false;
        }
        if (gx === 0 && gy === 0)
            return false;
        const screen = (hasRequested && root.launchPlaceholderRequestedScreen)
            ? root.launchPlaceholderRequestedScreen
            : _screenAt(gx, gy);
        if (!screen)
            return false;
        root.launchPlaceholderRequestedAt = 0;

        // Reset every geometry field before flipping active; otherwise the
        // surface sees the previous launch's target on the active change and
        // animates the old large card back down to the icon.
        root.launchPlaceholderHasTarget = false;
        root.launchPlaceholderContentReady = false;
        root.launchPlaceholderWindowId = -1;
        root.launchPlaceholderRevealed = false;
        root._launchPlaceholderExact = false;
        root._launchPlaceholderPendingTarget = null;
        launchPlaceholderApplyTimer.stop();
        root.launchPlaceholderAppId = _normalizeLaunchAppId(desktopEntry.id || desktopEntry.execString || "");
        root.launchPlaceholderTitle = desktopEntry.name || root.launchPlaceholderAppId;
        root.launchPlaceholderIcon = Paths.getAppIcon(desktopEntry.id || root.launchPlaceholderAppId, desktopEntry) || "";
        root.launchPlaceholderOriginX = gx;
        root.launchPlaceholderOriginY = gy;
        root.launchPlaceholderIconSize = (hasRequested && root.launchPlaceholderRequestedIconSize > 0)
            ? root.launchPlaceholderRequestedIconSize : 48;
        root.launchPlaceholderStartScreen = screen.name;
        root.launchPlaceholderHintFile = "";
        root.launchPlaceholderTargetScreen = "";
        root._launchPlaceholderBaseline = NiriService.windows.map(w => w.id);
        root._launchPlaceholderStartedAt = Date.now();
        launchPlaceholderTimer.restart();
        root.launchPlaceholderActive = true;
        return true;
    }

    function _launchHintData(desktopEntry, gx, gy, iconSize, shellPlaceholder) {
        const runtime = Quickshell.env("XDG_RUNTIME_DIR") || "";
        if (!runtime)
            return null;
        const dir = runtime + "/niri/launch-hints";
        const file = dir + "/" + Date.now() + "-" + Math.floor(Math.random() * 1000000) + ".json";
        const appId = desktopEntry.id || desktopEntry.execString || "";
        // niri matches these against the client's app_id. Wrapper scripts (wechat,
        // steam, flatpak-adjacent launchers) often report a different id than the
        // desktop file, so seed every plausible spelling.
        const aliases = [];
        const addAlias = value => {
            const candidate = String(value || "").trim();
            if (!candidate)
                return;
            const lower = candidate.toLowerCase();
            if (!aliases.some(existing => existing.toLowerCase() === lower))
                aliases.push(candidate);
        };
        const cmd0 = desktopEntry.command && desktopEntry.command.length > 0 ? String(desktopEntry.command[0]) : "";
        const cmdBase = cmd0 ? cmd0.split("/").pop() : "";
        addAlias(appId);
        addAlias(String(appId).replace(/\.desktop$/, ""));
        addAlias(desktopEntry.startupWMClass);
        addAlias(cmdBase);
        addAlias(cmd0);
        addAlias(desktopEntry.exec);
        addAlias(desktopEntry.execString);
        for (const arg of (desktopEntry.command || [])) {
            const text = String(arg || "");
            if (text.indexOf("/") > 0)
                addAlias(text.split("/").pop());
        }
        const payload = {
            app_id: appId,
            aliases: aliases,
            origin: [gx, gy],
            shell_placeholder: !!shellPlaceholder,
            created: Date.now()
        };
        if (Number.isFinite(iconSize) && iconSize > 0)
            payload.icon_size = Math.round(iconSize);
        return {
            "dir": dir,
            "file": file,
            "payload": JSON.stringify(payload)
        };
    }

    function _prepareLaunchOriginAndHint(desktopEntry, allowOrigin, envOut) {
        if (!allowOrigin || !desktopEntry)
            return null;
        const hasRequested = root.launchPlaceholderRequestedAt > 0
            && Date.now() - root.launchPlaceholderRequestedAt < 1000;
        const gx = hasRequested ? root.launchPlaceholderRequestedX : PopoutManager.hoverCursorGlobalX;
        const gy = hasRequested ? root.launchPlaceholderRequestedY : PopoutManager.hoverCursorGlobalY;
        const hoverFresh = !hasRequested && Date.now() - PopoutManager.hoverCursorUpdatedAt <= 2000;
        if ((!hasRequested && !hoverFresh) || (gx === 0 && gy === 0))
            return null;
        const screen = (hasRequested && root.launchPlaceholderRequestedScreen)
            ? root.launchPlaceholderRequestedScreen
            : _screenAt(gx, gy);
        if (!screen)
            return null;

        const iconSize = (hasRequested && root.launchPlaceholderRequestedIconSize > 0)
            ? root.launchPlaceholderRequestedIconSize : 48;
        const placeholderStarted = root.launchPlaceholderEnabled && _startLaunchPlaceholder(desktopEntry, gx, gy);
        if (!placeholderStarted && hasRequested)
            root.launchPlaceholderRequestedAt = 0;

        const hintX = placeholderStarted ? root.launchPlaceholderOriginX : gx;
        const hintY = placeholderStarted ? root.launchPlaceholderOriginY : gy;
        const hintIconSize = placeholderStarted ? root.launchPlaceholderIconSize : iconSize;
        const launchHint = _launchHintData(desktopEntry, hintX, hintY, hintIconSize, placeholderStarted);
        if (placeholderStarted)
            root.launchPlaceholderHintFile = launchHint?.file || "";
        if (envOut) {
            if (placeholderStarted)
                envOut["DMS_LAUNCH_PLACEHOLDER"] = "1";
            envOut["DMS_LAUNCH_ORIGIN"] = Math.round(hintX) + "," + Math.round(hintY);
            envOut["DMS_LAUNCH_ICON_SIZE"] = String(Math.round(hintIconSize));
        }
        return launchHint;
    }

    // Write the launch hint in the same shell before exec'ing the app.
    // A separate asynchronous hint write races the app's initial configure,
    // so niri could miss it and open the real window before the placeholder.
    function _hintLaunchCommand(cmd, hint) {
        if (!hint)
            return cmd;
        return ["sh", "-c", "mkdir -p \"$1\" && printf '%s' \"$2\" > \"$3\" && shift 3 && exec \"$@\"", "sh", hint.dir, hint.payload, hint.file].concat(cmd);
    }

    function _queueLaunchPlaceholderTarget(data, exact) {
        if (!root.launchPlaceholderActive || !data || !data.tile_pos || !data.tile_size)
            return;
        // Let the real mapped window geometry (`exact`) refine a predicted
        // WindowPending rect once, while ignoring duplicate events afterwards.
        if (root._launchPlaceholderExact || (root.launchPlaceholderHasTarget && !exact))
            return;
        if (exact)
            root._launchPlaceholderExact = true;
        // Apply the target immediately: delaying it makes niri's alpha fade
        // expose the real window before the morph starts.
        root.launchPlaceholderTargetScreen = data.output || root.launchPlaceholderStartScreen;
        root.launchPlaceholderTargetX = data.tile_pos[0];
        root.launchPlaceholderTargetY = data.tile_pos[1];
        root.launchPlaceholderTargetWidth = data.tile_size[0];
        root.launchPlaceholderTargetHeight = data.tile_size[1];
        root.launchPlaceholderHasTarget = true;
        launchPlaceholderNoWindowTimer.stop();
    }

    function _applyLaunchPlaceholderTarget() {
        const pending = root._launchPlaceholderPendingTarget;
        if (!pending || !root.launchPlaceholderActive || root.launchPlaceholderHasTarget)
            return;
        const data = pending.data;
        root.launchPlaceholderTargetScreen = data.output || root.launchPlaceholderStartScreen;
        root.launchPlaceholderTargetX = data.tile_pos[0];
        root.launchPlaceholderTargetY = data.tile_pos[1];
        root.launchPlaceholderTargetWidth = data.tile_size[0];
        root.launchPlaceholderTargetHeight = data.tile_size[1];
        root.launchPlaceholderHasTarget = true;
    }

    function _matchLaunchPlaceholderPending(data) {
        if (!root.launchPlaceholderActive || root.launchPlaceholderContentReady)
            return;
        const pendingId = _normalizeLaunchAppId(data.app_id || "");
        const wanted = root.launchPlaceholderAppId;
        if (pendingId && wanted
            && pendingId !== wanted
            && !pendingId.includes(wanted)
            && !wanted.includes(pendingId))
            return;
        root._queueLaunchPlaceholderTarget(data, false);
    }


    function _matchLaunchPlaceholderWindow() {
        if (!root.launchPlaceholderActive)
            return;
        // WindowPending carries geometry but no id; once the mapped event
        // arrives, remember the real id so the reveal names it explicitly.
        if (root.launchPlaceholderContentReady) {
            if (root.launchPlaceholderWindowId >= 0)
                return;
            const baseline = root._launchPlaceholderBaseline;
            for (let i = 0; i < NiriService.windows.length; i++) {
                const w = NiriService.windows[i];
                if (baseline.indexOf(w.id) >= 0)
                    continue;
                const id = _normalizeLaunchAppId(w.app_id);
                const wantedId = root.launchPlaceholderAppId;
                if (id === wantedId || (id && wantedId && (id.indexOf(wantedId) >= 0 || wantedId.indexOf(id) >= 0))) {
                    root.launchPlaceholderWindowId = w.id;
                    return;
                }
            }
            return;
        }
        const wanted = root.launchPlaceholderAppId;
        let match = null;
        for (let i = 0; i < NiriService.windows.length; i++) {
            const w = NiriService.windows[i];
            if (root._launchPlaceholderBaseline.indexOf(w.id) >= 0)
                continue;
            const id = _normalizeLaunchAppId(w.app_id);
            if (id === wanted || (id && wanted && (id.indexOf(wanted) >= 0 || wanted.indexOf(id) >= 0))) {
                match = w;
                break;
            }
        }
        if (!match) {
            for (let i = 0; i < NiriService.windows.length; i++) {
                if (root._launchPlaceholderBaseline.indexOf(NiriService.windows[i].id) < 0) {
                    match = NiriService.windows[i];
                    break;
                }
            }
        }
        if (!match)
            return;

        root.launchPlaceholderWindowId = match.id;

        const ws = NiriService.workspaces[match.workspace_id];
        const layout = match.layout || {};
        const pos = layout.tile_pos_in_workspace_view;
        const size = layout.tile_size || layout.window_size;
        if (!pos || !size) {
            finishLaunchPlaceholder();
            return;
        }

        root.launchPlaceholderContentReady = true;
        root._queueLaunchPlaceholderTarget({
            "output": ws?.output || root.launchPlaceholderStartScreen,
            "tile_pos": pos,
            "tile_size": size
        }, true);
    }

    Timer {
        id: launchPlaceholderNoWindowTimer
        interval: 4000
        onTriggered: {
            if (root.launchPlaceholderActive && !root.launchPlaceholderHasTarget && !root.launchPlaceholderContentReady)
                root.finishLaunchPlaceholder();
        }
    }

    Timer {
        id: launchPlaceholderTimer
        interval: 12000
        onTriggered: root.finishLaunchPlaceholder()
    }

    Timer {
        id: launchPlaceholderApplyTimer
        interval: 100
        onTriggered: root._applyLaunchPlaceholderTarget()
    }

    Connections {
        target: NiriService
        function onWindowsChanged() {
            root._matchLaunchPlaceholderWindow();
        }

        function onWindowPending(data) {
            root._matchLaunchPlaceholderPending(data);
        }
    }

    function launchDesktopEntry(desktopEntry, useNvidia, args, applyOverride = true) {
        if (!desktopEntry || !desktopEntry.command)
            return;
        CompositorService.closeOverviewOnWindowFocus();
        let cmd = args?.length ? [...desktopEntry.command, ...args] : desktopEntry.command;

        const appId = desktopEntry.id || desktopEntry.execString || desktopEntry.exec || "";
        const override = applyOverride ? SessionData.getAppOverride(appId) : null;

        const dgpu = useNvidia || (override?.launchOnDgpu && nvidiaCommand);
        if (dgpu && nvidiaCommand)
            cmd = [nvidiaCommand].concat(cmd);

        if (override?.extraFlags) {
            cmd = cmd.concat(splitShellArgs(override.extraFlags));
        }

        const userPrefix = SettingsData.launchPrefix?.trim() || "";
        const defaultPrefix = Quickshell.env("DMS_DEFAULT_LAUNCH_PREFIX") || "";
        const prefix = userPrefix.length > 0 ? userPrefix : defaultPrefix;
        const workDir = desktopEntry.workingDirectory || Quickshell.env("HOME");
        const cursorEnv = typeof SettingsData.getCursorEnvironment === "function" ? SettingsData.getCursorEnvironment() : {};

        const overrideEnv = override?.envVars ? parseEnvVars(override.envVars) : {};
        const finalEnv = restoreWrapperEnv(Object.assign({}, cursorEnv, overrideEnv));
        const launchHint = _prepareLaunchOriginAndHint(desktopEntry, !args?.length, finalEnv);

        if (desktopEntry.runInTerminal) {
            const terminal = SessionData.resolveTerminal() || "xterm";
            const escapedCmd = cmd.map(arg => escapeShellArg(arg)).join(" ");
            const shellCmd = prefix.length > 0 ? `${prefix} ${escapedCmd}` : escapedCmd;
            spawnApp(_hintLaunchCommand([terminal, "-e", "sh", "-c", shellCmd], launchHint), workDir, finalEnv);
            return;
        }

        if (prefix.length > 0 && needsShellExecution(prefix)) {
            const escapedCmd = cmd.map(arg => escapeShellArg(arg)).join(" ");
            spawnApp(_hintLaunchCommand(["sh", "-c", `${prefix} ${escapedCmd}`], launchHint), workDir, finalEnv);
            return;
        }

        if (prefix.length > 0)
            cmd = LaunchUnit.prefixArgs(prefix, desktopEntry.id, LaunchUnit.randomSuffix()).concat(cmd);

        spawnApp(_hintLaunchCommand(cmd, launchHint), workDir, finalEnv);
    }

    function launchDesktopAction(desktopEntry, action, useNvidia) {
        if (!desktopEntry || !action || !action.command)
            return;
        CompositorService.closeOverviewOnWindowFocus();
        let cmd = action.command;

        const appId = desktopEntry.id || desktopEntry.execString || desktopEntry.exec || "";
        const override = SessionData.getAppOverride(appId);
        const dgpu = useNvidia || (override?.launchOnDgpu && nvidiaCommand);
        if (dgpu && nvidiaCommand)
            cmd = [nvidiaCommand].concat(cmd);

        const userPrefix = SettingsData.launchPrefix?.trim() || "";
        const defaultPrefix = Quickshell.env("DMS_DEFAULT_LAUNCH_PREFIX") || "";
        const prefix = userPrefix.length > 0 ? userPrefix : defaultPrefix;
        const workDir = desktopEntry.workingDirectory || Quickshell.env("HOME");
        const cursorEnv = typeof SettingsData.getCursorEnvironment === "function" ? SettingsData.getCursorEnvironment() : {};
        const finalEnv = restoreWrapperEnv(Object.assign({}, cursorEnv));
        const launchHint = _prepareLaunchOriginAndHint(desktopEntry, true, finalEnv);

        if (prefix.length > 0 && needsShellExecution(prefix)) {
            const escapedCmd = cmd.map(arg => escapeShellArg(arg)).join(" ");
            spawnApp(_hintLaunchCommand(["sh", "-c", `${prefix} ${escapedCmd}`], launchHint), workDir, finalEnv);
            return;
        }

        if (prefix.length > 0)
            cmd = LaunchUnit.prefixArgs(prefix, desktopEntry.id, LaunchUnit.randomSuffix()).concat(cmd);

        spawnApp(_hintLaunchCommand(cmd, launchHint), workDir, finalEnv);
    }

    // * Session management
    function logout() {
        if (hasUwsm) {
            if (uwsmLogout.running)
                return;
            uwsmLogout.notRunning = false;
            uwsmLogout.running = true;
            return;
        }
        _logout();
    }

    function _logout() {
        if (SettingsData.customPowerActionLogout.length === 0) {
            if (CompositorService.isNiri) {
                NiriService.quit();
                return;
            }

            if (CompositorService.isMango) {
                MangoService.quit();
                return;
            }

            if (CompositorService.isLabwc) {
                LabwcService.quit();
                return;
            }

            if (CompositorService.isUmbriel) {
                UmbrielService.action("session-quit", "skip-confirmation");
                return;
            }

            if (CompositorService.isSway || CompositorService.isScroll || CompositorService.isMiracle) {
                try {
                    I3.dispatch("exit");
                } catch (_) {}
                return;
            }

            if (CompositorService.isHyprland) {
                HyprlandService.exit();
                return;
            }

            DMSService.sendRequest("loginctl.terminate", null, response => {
                if (response.error)
                    log.warn("Failed to terminate session:", response.error);
            });
        } else {
            Quickshell.execDetached(customActionCommand(SettingsData.customPowerActionLogout));
        }
    }

    // systemd-run escapes the shell's cgroup so session teardown can't kill the command mid-run (#3250)
    function customActionCommand(cmd) {
        if (!userManagerAvailable)
            return ["sh", "-c", cmd];
        return ["systemd-run", "--user", "--scope", "--collect", "--quiet", "sh", "-c", cmd];
    }

    function powerManagerCommand(action) {
        if (isBSD)
            return bsdPowerCommand(action);
        const useLoginctl = isElogind || (loginctlCommandAvailable && !systemctlCommandAvailable);
        return [useLoginctl ? "loginctl" : "systemctl", action];
    }

    function bsdPowerCommand(action) {
        switch (action) {
        case "suspend":
        case "suspend-then-hibernate":
            return ["acpiconf", "-s", "3"];
        case "hibernate":
            return ["acpiconf", "-s", "4"];
        case "reboot":
            return ["shutdown", "-r", "now"];
        default:
            return ["shutdown", "-p", "now"];
        }
    }

    function cancelPendingSleep() {
        lockBeforeSleepFallback.stop();
        pendingSleepFn = null;
    }

    function flushPendingSleep() {
        lockBeforeSleepFallback.stop();
        const run = pendingSleepFn;
        pendingSleepFn = null;
        if (run)
            run();
    }

    function onSessionLockSecured() {
        if (pendingSleepFn)
            flushPendingSleep();
    }

    function runSleepAction(run) {
        cancelPendingSleep();
        sleepRequested = true;
        sleepRequestTimeout.restart();
        if (!SleepLock.shouldWaitForLock(SettingsData.lockBeforeSuspend, IdleService.isSessionLockSecure)) {
            run();
            return;
        }
        // Custom hibernate skips logind PrepareForSleep; dump RAM only after the lock is up.
        // Assign before lockRequested: a synchronous secure must see this closure.
        // A second call before the first runs drops the first (last wins).
        pendingSleepFn = run;
        IdleService.lockRequested();
        lockBeforeSleepFallback.restart();
    }

    function suspend() {
        runSleepAction(() => {
            if (SettingsData.customPowerActionSuspend.length === 0) {
                Quickshell.execDetached(powerManagerCommand("suspend"));
            } else {
                Quickshell.execDetached(["sh", "-c", SettingsData.customPowerActionSuspend]);
            }
        });
    }

    function hibernate() {
        runSleepAction(() => {
            hibernateProcess.errorOutput = "";
            if (SettingsData.customPowerActionHibernate.length > 0) {
                hibernateProcess.command = ["sh", "-c", SettingsData.customPowerActionHibernate];
            } else {
                hibernateProcess.command = powerManagerCommand("hibernate");
            }
            hibernateProcess.running = true;
        });
    }

    function suspendThenHibernate() {
        runSleepAction(() => {
            Quickshell.execDetached(powerManagerCommand("suspend-then-hibernate"));
        });
    }

    function suspendWithBehavior(behavior) {
        if (behavior === SettingsData.SuspendBehavior.Hibernate) {
            hibernate();
        } else if (behavior === SettingsData.SuspendBehavior.SuspendThenHibernate) {
            suspendThenHibernate();
        } else {
            suspend();
        }
    }

    function reboot() {
        if (SettingsData.customPowerActionReboot.length === 0) {
            Quickshell.execDetached(powerManagerCommand("reboot"));
        } else {
            Quickshell.execDetached(customActionCommand(SettingsData.customPowerActionReboot));
        }
    }

    function softReboot() {
        Quickshell.execDetached(["systemctl", "soft-reboot"]);
    }

    // Skips customPowerActionReboot: no systemctl or loginctl command sets the firmware flag without also rebooting.
    function rebootToFirmwareSetup() {
        firmwareSetupProcess.running = true;
    }

    Process {
        id: firmwareSetupProcess
        running: false
        command: root.powerManagerCommand("reboot").concat(["--firmware-setup"])

        stderr: StdioCollector {
            id: firmwareSetupErrors
        }

        onExited: exitCode => {
            if (exitCode === 0)
                return;
            ToastService.showError(I18n.tr("Failed to reboot to firmware setup", "error toast, firmware setup is the UEFI/BIOS settings screen"), firmwareSetupErrors.text.trim());
        }
    }

    function poweroff() {
        if (SettingsData.customPowerActionPowerOff.length === 0) {
            Quickshell.execDetached(powerManagerCommand("poweroff"));
        } else {
            Quickshell.execDetached(customActionCommand(SettingsData.customPowerActionPowerOff));
        }
    }

    // Actions added in settings, listed after the built-in ones: firmware setup, boot entries, then custom buttons.
    // The boot entry and custom lists line up index for index with their setting.
    readonly property var bootEntryActions: (SettingsData.powerMenuBootEntries || []).map(entry => "bootnext:" + entry.id)
    readonly property var firmwareSetupActions: SettingsData.powerMenuFirmwareSetup && firmwareSetupSupported ? ["firmwaresetup"] : []
    readonly property var customPowerActions: (SettingsData.customPowerButtons || []).map((button, i) => "custom:" + i)
    readonly property var extraPowerActions: firmwareSetupActions.concat(bootEntryActions, customPowerActions)

    function isPowerActionSupported(action) {
        switch (action) {
        case "hibernate":
            return hibernateSupported;
        case "softreboot":
            return softRebootSupported;
        default:
            return true;
        }
    }

    function executePowerAction(action) {
        const customIndex = customPowerActions.indexOf(action);
        if (customIndex >= 0) {
            const button = SettingsData.customPowerButtons[customIndex];
            if (!button?.command)
                return false;
            Quickshell.execDetached(customActionCommand(button.command));
            return true;
        }
        const bootIndex = bootEntryActions.indexOf(action);
        if (bootIndex >= 0) {
            BootEntryService.rebootTo(SettingsData.powerMenuBootEntries[bootIndex]);
            return true;
        }
        switch (action) {
        case "logout":
            logout();
            return true;
        case "suspend":
            suspend();
            return true;
        case "hibernate":
            hibernate();
            return true;
        case "reboot":
            reboot();
            return true;
        case "softreboot":
            softReboot();
            return true;
        case "firmwaresetup":
            if (!firmwareSetupSupported)
                return false;
            rebootToFirmwareSetup();
            return true;
        case "poweroff":
            poweroff();
            return true;
        case "restart":
            Quickshell.execDetached(["dms", "restart"]);
            return true;
        default:
            return false;
        }
    }

    function getPowerActionData(action) {
        const customIndex = customPowerActions.indexOf(action);
        if (customIndex >= 0) {
            const button = SettingsData.customPowerButtons[customIndex];
            return {
                "icon": button?.icon || "terminal",
                "label": button?.label || button?.command || "",
                "key": ""
            };
        }
        const bootIndex = bootEntryActions.indexOf(action);
        if (bootIndex >= 0) {
            // Boot entries take the digit keys in the order they were added
            return {
                "icon": "restart_alt",
                "label": I18n.tr("Reboot to %1", "power menu action, %1 is a boot entry such as Windows Boot Manager").arg(SettingsData.powerMenuBootEntries[bootIndex].label),
                "key": bootIndex < 9 ? String(bootIndex + 1) : ""
            };
        }
        switch (action) {
        case "reboot":
            return {
                "icon": "restart_alt",
                "label": I18n.tr("Reboot", "verb, power menu action"),
                "key": "R"
            };
        case "softreboot":
            return {
                "icon": "autorenew",
                "label": I18n.tr("Soft reboot"),
                "key": "B"
            };
        case "firmwaresetup":
            return {
                "icon": "developer_board",
                "label": I18n.tr("Reboot to firmware setup", "power menu action, firmware setup is the UEFI/BIOS settings screen"),
                "key": "F"
            };
        case "logout":
            return {
                "icon": "logout",
                "label": I18n.tr("Log out"),
                "key": "X"
            };
        case "poweroff":
            return {
                "icon": "power_settings_new",
                "label": I18n.tr("Power off"),
                "key": "P"
            };
        case "lock":
            return {
                "icon": "lock",
                "label": I18n.tr("Lock", "verb, power menu action that locks the screen"),
                "key": "L"
            };
        case "suspend":
            return {
                "icon": "bedtime",
                "label": I18n.tr("Suspend", "verb, power menu action"),
                "key": "S"
            };
        case "hibernate":
            return {
                "icon": "ac_unit",
                "label": I18n.tr("Hibernate", "verb, power menu action"),
                "key": "H"
            };
        case "restart":
            return {
                "icon": "refresh",
                "label": I18n.tr("Restart DMS"),
                "key": "D"
            };
        case "switchuser":
            return {
                "icon": "switch_account",
                "label": I18n.tr("Switch User"),
                "key": "U"
            };
        default:
            return {
                "icon": "help",
                "label": action,
                "key": "?"
            };
        }
    }

    // * Idle Inhibitor
    signal inhibitorChanged

    readonly property int _maxExpireInterval: 86400000

    Timer {
        id: inhibitExpireTimer
        repeat: false
        running: false
        onTriggered: root._armExpireTimer()
    }

    // Timers use a monotonic clock that stops across suspend, so the deadline is
    // re-checked against the wall clock on resume and after each chunk.
    function _armExpireTimer() {
        inhibitExpireTimer.stop();
        if (!idleInhibited || SessionData.idleInhibitedUntil <= 0)
            return;
        const remaining = SessionData.idleInhibitedUntil - Date.now();
        if (remaining <= 0) {
            disableIdleInhibit();
            return;
        }
        inhibitExpireTimer.interval = Math.min(remaining, _maxExpireInterval);
        inhibitExpireTimer.start();
    }

    onSessionResumed: _armExpireTimer()

    function _setIdleInhibited(enabled) {
        if (idleInhibited === enabled)
            return;
        idleInhibited = enabled;
        inhibitorChanged();
        syncKeepAwake();
    }

    // Both entry points are deliberate: the singletons are created lazily in no fixed order, so
    // whichever of these runs once the session is loaded does the restore; the other no-ops.
    function _restoreIdleInhibit() {
        if (!SessionData._hasLoaded)
            return;
        _setIdleInhibited(SessionData.idleInhibited);
        _armExpireTimer();
    }

    Connections {
        target: SessionData

        function onLoaded() {
            root._restoreIdleInhibit();
        }
    }

    Component.onCompleted: _restoreIdleInhibit()

    function enableIdleInhibit(durationMinutes) {
        SessionData.setIdleInhibited(true, durationMinutes);
        _setIdleInhibited(true);
        _armExpireTimer();
    }

    function disableIdleInhibit() {
        SessionData.setIdleInhibited(false);
        _setIdleInhibited(false);
        _armExpireTimer();
    }

    function toggleIdleInhibit(durationMinutes) {
        if (idleInhibited) {
            disableIdleInhibit();
        } else {
            enableIdleInhibit(durationMinutes);
        }
    }

    function setInhibitReason(reason) {
        inhibitReason = reason;
    }

    Connections {
        target: DMSService

        function onConnectionStateChanged() {
            if (DMSService.isConnected) {
                checkDMSCapabilities();
            } else {
                clearPowerSubscriptionState();
            }
        }

        function onCapabilitiesReceived() {
            syncSleepInhibitor();
            syncKeepAwake();
        }
    }

    Connections {
        target: DMSService
        enabled: DMSService.isConnected

        function onCapabilitiesChanged() {
            checkDMSCapabilities();
        }

        function onDbusSignalReceived(subscriptionId, data) {
            if (subscriptionId === prepareForSleepSubscriptionId) {
                handlePrepareForSleepSignal(data);
            } else if (subscriptionId === lidSubscriptionId) {
                handleLidPropertiesChanged(data);
            }
        }
    }

    Connections {
        target: SettingsData

        function onLoginctlLockIntegrationChanged() {
            if (SettingsData.loginctlLockIntegration) {
                if (socketPath && socketPath.length > 0 && loginctlAvailable) {
                    if (!stateInitialized) {
                        stateInitialized = true;
                        getLoginctlState();
                        syncLockBeforeSuspend();
                    }
                }
            } else {
                stateInitialized = false;
            }
            syncSleepInhibitor();
        }

        function onLockBeforeSuspendChanged() {
            if (SettingsData.loginctlLockIntegration) {
                syncLockBeforeSuspend();
            }
            syncSleepInhibitor();
        }

        function onKeepAwakeBlocksSleepChanged() {
            syncKeepAwake();
        }
    }

    Connections {
        target: DMSService
        enabled: SettingsData.loginctlLockIntegration

        function onLoginctlStateUpdate(data) {
            updateLoginctlState(data);
        }
    }

    function checkDMSCapabilities() {
        if (!DMSService.isConnected) {
            return;
        }

        if (DMSService.capabilities.length === 0) {
            return;
        }

        if (DMSService.capabilities.includes("loginctl")) {
            loginctlAvailable = true;
            if (SettingsData.loginctlLockIntegration && !stateInitialized) {
                stateInitialized = true;
                getLoginctlState();
                syncLockBeforeSuspend();
            }
        } else {
            loginctlAvailable = false;
            log.debug("loginctl capability not available in DMS");
        }

        if (DMSService.capabilities.includes("dbus")) {
            ensurePrepareForSleepSubscription();
            ensureLidSubscription();
        } else {
            clearPowerSubscriptionState();
        }
    }

    function clearPowerSubscriptionState() {
        prepareForSleepSubscriptionId = "";
        prepareForSleepSubscriptionPending = false;
        lidSubscriptionId = "";
        lidSubscriptionPending = false;
    }

    function ensureLidSubscription() {
        if (!DMSService.isConnected || !DMSService.capabilities.includes("dbus"))
            return;
        if (lidSubscriptionId || lidSubscriptionPending)
            return;

        lidSubscriptionPending = true;
        DMSService.dbusSubscribe("system", "org.freedesktop.UPower", "/org/freedesktop/UPower", "org.freedesktop.DBus.Properties", "PropertiesChanged", response => {
            lidSubscriptionPending = false;
            if (response.error) {
                log.warn("Failed to subscribe to lid changes:", response.error);
                return;
            }
            lidSubscriptionId = response.result?.subscriptionId || "";
        });
    }

    function handleLidPropertiesChanged(data) {
        if (data?.path !== "/org/freedesktop/UPower" || data.body?.[0] !== "org.freedesktop.UPower")
            return;
        const lidClosed = data.body?.[1]?.LidIsClosed;
        if (lidClosed === false)
            lidOpened();
        else if (lidClosed === true)
            lockOnLidCloseWhileKeepingAwake();
    }

    // Keep Awake blocks the suspend that would have locked the session.
    function lockOnLidCloseWhileKeepingAwake() {
        if (!idleInhibited || !SettingsData.keepAwakeBlocksSleep || !SettingsData.lockBeforeSuspend || locked)
            return;
        if (Quickshell.screens.some(screen => !/^(eDP|LVDS|DSI)/.test(screen.name)))
            return;
        IdleService.lockRequested();
    }

    function ensurePrepareForSleepSubscription() {
        if (!DMSService.isConnected || !DMSService.capabilities.includes("dbus")) {
            return;
        }

        if (prepareForSleepSubscriptionId || prepareForSleepSubscriptionPending) {
            return;
        }

        prepareForSleepSubscriptionPending = true;
        DMSService.dbusSubscribe("system", "org.freedesktop.login1", "/org/freedesktop/login1", "org.freedesktop.login1.Manager", "PrepareForSleep", response => {
            prepareForSleepSubscriptionPending = false;

            if (response.error) {
                log.warn("Failed to subscribe to PrepareForSleep:", response.error);
                return;
            }

            prepareForSleepSubscriptionId = response.result?.subscriptionId || "";
        });
    }

    function emitSessionResumedOnce() {
        const now = Date.now();
        if ((now - lastResumeSignalTimestamp) < 1000) {
            return;
        }
        lastResumeSignalTimestamp = now;
        log.info("Session resumed");
        sessionResumed();
    }

    function handlePrepareForSleepSignal(data) {
        if (!data?.body || data.body.length === 0) {
            return;
        }

        const wasSleeping = preparingForSleep;
        preparingForSleep = data.body[0] === true;

        if (wasSleeping && !preparingForSleep) {
            emitSessionResumedOnce();
        }
    }

    function getLoginctlState() {
        if (!loginctlAvailable)
            return;
        DMSService.sendRequest("loginctl.getState", null, response => {
            if (response.result) {
                updateLoginctlState(response.result);
            }
        });
    }

    function syncLockBeforeSuspend() {
        if (!loginctlAvailable)
            return;
        DMSService.sendRequest("loginctl.setLockBeforeSuspend", {
            enabled: SettingsData.lockBeforeSuspend
        }, response => {
            if (response.error) {
                log.warn("Failed to sync lock before suspend:", response.error);
            } else {
                log.debug("Synced lock before suspend:", SettingsData.lockBeforeSuspend);
            }
        });
    }

    function syncSleepInhibitor() {
        if (!loginctlAvailable)
            return;
        if (!DMSService.apiVersion || DMSService.apiVersion < 4)
            return;
        DMSService.sendRequest("loginctl.setSleepInhibitorEnabled", {
            enabled: SettingsData.loginctlLockIntegration && SettingsData.lockBeforeSuspend
        }, response => {
            if (response.error) {
                log.warn("Failed to sync sleep inhibitor:", response.error);
            } else {
                log.debug("Synced sleep inhibitor:", SettingsData.loginctlLockIntegration);
            }
        });
    }

    function syncKeepAwake() {
        if (!loginctlAvailable)
            return;
        DMSService.sendRequest("loginctl.setKeepAwake", {
            enabled: idleInhibited && SettingsData.keepAwakeBlocksSleep
        }, response => {
            if (response.error)
                log.warn("Failed to sync keep awake:", response.error);
        });
    }

    function updateLoginctlState(state) {
        const wasLocked = locked;
        const wasSleeping = preparingForSleep;
        const lockRequested = lockRequests !== (state.lockRequests || 0) && !IdleService.isShellLocked;

        sessionId = state.sessionId || "";
        sessionPath = state.sessionPath || "";
        locked = state.locked || false;
        lockRequests = state.lockRequests || 0;
        active = state.active || false;
        idleHint = state.idleHint || false;
        lockedHint = state.lockedHint || false;
        preparingForSleep = state.preparingForSleep || false;
        sessionType = state.sessionType || "";
        userName = state.userName || "";
        seat = state.seat || "";
        display = state.display || "";

        if (locked && (!wasLocked || lockRequested)) {
            sessionLocked();
        } else if (!locked && wasLocked) {
            sessionUnlocked();
        }

        if (wasSleeping && !preparingForSleep) {
            emitSessionResumedOnce();
        }

        loginctlStateChanged();
    }
}
