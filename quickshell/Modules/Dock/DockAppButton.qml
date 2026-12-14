import QtQuick
import QtQuick.Effects
import qs.Common
import qs.Services
import qs.DCommon.Common as DCommon
import qs.DCommon.Widgets
import qs.Widgets as Widgets
import "../../Common/settings/DockConfig.js" as DockConfig

Item {
    id: root
    required property var options

    clip: false
    property var appData
    property var contextMenu: null
    property var dockApps: null
    property int index: -1
    property var parentDockScreen: null
    property bool longPressing: false
    property bool dragging: false
    // The tap must acknowledge itself immediately; the window is still
    // starting. Colour only, so the icon keeps its size and hit target.
    readonly property bool pressFeedback: !!appData && (mouseArea.pressed || touchHandler.pressed) && !dragging
    property real launchKick: 0
    // A finger can lift again before the pressed layer is drawn once, so the
    // release carries the acknowledgement and springs back on its own. Mouse
    // presses keep their existing hover and press tint.
    property real tapPress: 0
    // The dip answers the finger and returns at once; the ring is held long
    // enough to be read after the finger is already gone.
    property real tapDip: 0
    readonly property real pressDepth: dragging ? 0 : (touchHandler.pressed ? 1 : tapDip)
    // Hand off from the tap ring to a moving track until the window maps.
    readonly property bool waitVisible: launchWaiting && !dragging && width > 0
    // Keep the track clear of the icon's rounded corners, even on the diagonal.
    readonly property real haloSize: actualIconSize + Theme.spacingM
    readonly property real waitTrackOpacity: Theme.reduceMotion ? 0.85 : 0.35
    readonly property real acknowledgementOpacity: Math.max(tapPress, waitVisible ? waitTrackOpacity : 0)
    readonly property real hoverIconScale: root.options?.enlargeOnHover && root.isHovered ? (root.options?.enlargePercentage ?? 125) / 100 : 1
    // Render-only: a 10% dip and its rebound never reach the dock layout, the
    // input region, or the launch origin (the centre does not move).
    readonly property real iconPressScale: Theme.reduceMotion ? 1 : 1 - 0.1 * pressDepth
    // Stop the busy indication even if niri can still claim a slow launch.
    property bool launchPending: false
    property string launchPendingAppId: ""
    readonly property bool launchWaiting: launchPending && !launchWindowMapped
    readonly property bool launchWindowMapped: {
        if (!launchPending)
            return false;
        // Another app took this slot: stop waiting regardless of what maps.
        if (!appData || appData.appId !== launchPendingAppId)
            return true;
        return root.hasMappedWindow(launchPendingAppId);
    }
    onLaunchWindowMappedChanged: {
        if (launchWindowMapped)
            root.endLaunchWait();
    }
    property point dragStartPos: Qt.point(0, 0)
    property real dragAxisOffset: 0
    property int targetIndex: -1
    property int originalIndex: -1
    readonly property bool isFolder: appData?.type === "folder"
    readonly property bool receivingApp: dockApps?.folderDropIndex === index && index >= 0
    readonly property bool folderRenamePending: isFolder && (dockApps?.pendingFolderRename ?? "") === appData.folder.id
    onFolderRenamePendingChanged: {
        if (!folderRenamePending)
            return;
        root.dockApps.renameHandoff.schedule();
        root.contextMenu?.showFolder(root, root.parentDockScreen, true);
    }
    property bool isVertical: root.options.position === SettingsData.Position.Left || root.options.position === SettingsData.Position.Right
    property bool showWindowTitle: false
    property string windowTitle: ""
    // Qt can synthesize hover during touch movement even with acceptedDevices set.
    HoverHandler {
        id: pointerHover
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
    }
    property bool isHovered: pointerHover.hovered && !dragging && !dockApps?.touchOwner
    property bool showTooltip: isHovered
    property var cachedDesktopEntry: dockApps?.desktopEntries[appData?.appId] ?? null
    property real actualIconSize: 40
    readonly property real iconLoadScale: DockConfig.iconLoadScale(dockApps?.surfaceContext?.config, options)
    readonly property bool indicatorAtFarEdge: root.options.position === SettingsData.Position.Bottom || root.options.position === SettingsData.Position.Right
    readonly property bool indicatorInPadding: !(root.dockApps?.barHosted ?? false)
    readonly property real indicatorThickness: indicatorInPadding ? root.options.spacing : Math.max(0, ((isVertical ? width : height) - actualIconSize) / 2)
    property bool shouldShowIndicator: {
        if (root.options.hideIndicators)
            return false;
        if (!appData)
            return false;
        if (appData.type === "window")
            return true;
        if (appData.type === "grouped")
            return appData.windowCount > 0;
        return appData.isRunning;
    }

    function updateDesktopEntry() {
        dockApps?.refreshDesktopEntries();
    }

    function updateLaunchOriginFromIcon() {
        // The window has to grow out of the dock icon itself, not the pixel
        // under the pointer (where a duplicated icon used to appear).
        // iconSlot's scene transform includes the hover magnification.
        const target = iconSlot;
        const screen = dockApps?.surfaceContext?.screen ?? null;
        // A dock click on a non-focused output must make that output the
        // launch target, otherwise niri opens the app on the previously
        // focused monitor and the launch card is hidden as cross-output.
        if (screen?.name && CompositorService.isNiri && NiriService.currentOutput !== screen.name)
            NiriService.focusMonitor(screen.name);
        const point = dockApps?.surfaceContext?.screenPoint(target, target.width / 2, target.height / 2);
        if (point) {
            const scale = target.scale || 1;
            const size = root.actualIconSize * scale;
            PopoutManager.updateHoverCursor(point.x, point.y);
            // No popup flag: the dock stays on screen, so niri morphs the real
            // window out of this origin instead of holding it for a card.
            SessionService.rememberLaunchOrigin(point.x, point.y, screen, size);
        }
    }

    // A short pop out of the icon once the launch is accepted. A render
    // transform, not a size change: the dock is never relaid out and the touch
    // target never shrinks under the finger.
    function playLaunchKick() {
        if (Theme.reduceMotion)
            return;
        kickAnimation.restart();
    }

    // Touchscreen only: a finger tap can end before the pressed tint is drawn
    // once, while a mouse press already shows the hover and press state.
    // Called from the touch activation, never on a hold, drag or cancel.
    function acknowledgeTap() {
        tapPress = 1;
        if (Theme.reduceMotion) {
            tapDip = 0;
            tapHold.restart();
            return;
        }
        tapDip = 1;
        dipReturn.restart();
        tapReturn.restart();
    }

    // The strip is the only place a mapped window shows up when a dock keeps
    // pinned and running icons apart, so the delegate's appData alone is not
    // enough to tell that the launch landed.
    function hasMappedWindow(appId) {
        if (!appId)
            return false;
        if (appData && appData.appId === appId && (appData.toplevel || (appData.windowCount ?? 0) > 0 || appData.isRunning === true))
            return true;
        const items = root.dockApps?.items ?? [];
        for (let i = 0; i < items.length; i++) {
            const item = items[i];
            if (item?.appId !== appId)
                continue;
            if (item.toplevel || (item.windowCount ?? 0) > 0 || item.isRunning === true)
                return true;
        }
        return false;
    }

    function beginLaunchWait() {
        // Core apps are shell popouts and never map a toplevel.
        if (!appData?.appId || isFolder || appData.isCoreApp)
            return;
        // launchDesktopEntry refuses an entry without a command, so it would
        // never map either.
        if (!cachedDesktopEntry?.command)
            return;
        // A running app keeps its window: only a cold start has nothing to show.
        if (root.hasMappedWindow(appData.appId))
            return;
        launchPendingAppId = appData.appId;
        launchPending = true;
        launchWaitTimeout.restart();
    }

    function endLaunchWait() {
        launchPending = false;
        launchPendingAppId = "";
        launchWaitTimeout.stop();
    }

    function launchAppInstance() {
        if (!appData?.appId || isFolder)
            return;
        root.playLaunchKick();
        root.beginLaunchWait();
        dockApps?.launchApp(appData.appId, appData.coreAppData, cachedDesktopEntry);
    }

    property bool isWindowFocused: {
        if (!appData) {
            return false;
        }

        if (appData.type === "window") {
            const toplevel = getToplevelObject();
            return isToplevelFocused(toplevel);
        }
        if (appData.type === "grouped" || appData.type === "folder")
            return getGroupedToplevels().some(toplevel => isToplevelFocused(toplevel));

        return false;
    }
    readonly property bool isMinimized: {
        if (!CompositorService.supportsMinimize || !appData) {
            return false;
        }

        switch (appData.type) {
        case "window":
            return getToplevelObject()?.minimized === true;
        case "grouped":
            {
                const toplevels = getGroupedToplevels();
                return toplevels.length > 0 && toplevels.every(t => t.minimized);
            }
        default:
            return false;
        }
    }
    property string tooltipText: {
        if (!appData || !appData.appId) {
            return "";
        }

        if (isFolder)
            return appData.folder.name || I18n.tr("Folder");

        let appName;
        if (appData.isCoreApp && appData.coreAppData) {
            appName = appData.coreAppData.name || appData.appId;
        } else {
            appName = Paths.getAppName(appData.appId, cachedDesktopEntry);
        }

        if ((appData.type === "window" && showWindowTitle) || (appData.type === "grouped" && appData.windowTitle)) {
            const title = appData.type === "window" ? windowTitle : appData.windowTitle;
            return appName + (title ? " • " + title : "");
        }

        return appName;
    }

    function getToplevelObject() {
        return appData?.toplevel || null;
    }

    function getGroupedToplevels() {
        return appData?.allWindows?.map(w => w.toplevel).filter(t => t !== null) || [];
    }

    readonly property var previewToplevels: {
        if (!WindowCaptureService.available || !appData)
            return [];
        switch (appData.type) {
        case "window":
            return appData.toplevel ? [appData.toplevel] : [];
        case "grouped":
            return getGroupedToplevels();
        default:
            return [];
        }
    }
    readonly property bool showsWindowPreview: previewToplevels.length > 0

    function activateWindow(toplevel) {
        if (restoreSpecialWorkspaceWindow(toplevel))
            return;
        CompositorService.activateToplevel(toplevel);
    }

    function isToplevelFocused(toplevel) {
        if (!toplevel)
            return false;
        if (toplevel.activated)
            return true;
        return CompositorService.overviewFocusedToplevel([toplevel]) !== null;
    }

    function restoreSpecialWorkspaceWindow(waylandToplevel) {
        if (!root.options.restoreSpecialWorkspaceOnClick || !waylandToplevel)
            return false;

        const specialName = CompositorService.specialWorkspaceName(waylandToplevel);
        if (!specialName)
            return false;

        HyprlandService.toggleSpecial(specialName);
        Qt.callLater(() => CompositorService.activateToplevel(waylandToplevel));
        return true;
    }

    function getActiveGroupedToplevelIndex(toplevels) {
        for (let i = 0; i < toplevels.length; i++) {
            if (isToplevelFocused(toplevels[i]))
                return i;
        }

        return -1;
    }

    function cycleGroupedToplevels() {
        const toplevels = getGroupedToplevels();
        if (toplevels.length === 0)
            return;

        const currentIndex = getActiveGroupedToplevelIndex(toplevels);
        const nextToplevel = toplevels[(currentIndex + 1) % toplevels.length];
        if (restoreSpecialWorkspaceWindow(nextToplevel))
            return;
        CompositorService.activateToplevel(nextToplevel);
    }

    function showContextMenu() {
        if (!contextMenu)
            return;
        if (isFolder) {
            contextMenu.showFolder(root, parentDockScreen);
            return;
        }
        const shouldHidePin = Paths.isDmsAppId(appData.appId);
        contextMenu.showForButton(root, appData, root.height, shouldHidePin, cachedDesktopEntry, parentDockScreen, dockApps);
    }
    function activate() {
        mouseArea.handleLeftClick();
    }

    Rectangle {
        anchors.fill: parent
        radius: Theme.cornerRadiusS
        color: Theme.withAlpha(root.activeColor, Theme.stateLayerPressed)
        visible: root.options.colorizeActive && root.isWindowFocused
        z: -1
    }
    readonly property color activeColor: {
        switch (root.options.activeColorMode) {
        case "secondary":
            return Theme.secondary;
        case "primaryContainer":
            return Theme.primaryContainer;
        case "error":
            return Theme.error;
        case "success":
            return Theme.success;
        default:
            return Theme.primary;
        }
    }
    StyledText {
        visible: root.options.compact === false && !root.isVertical
        x: root.actualIconSize + Theme.spacingM
        width: Math.max(0, parent.width - x - Theme.spacingS)
        anchors.verticalCenter: parent.verticalCenter
        text: root.windowTitle || root.tooltipText
        elide: Text.ElideRight
        maximumLineCount: 1
        color: Theme.surfaceText
        font.pixelSize: Theme.fontSizeSmall
    }

    function cancelDrag() {
        longPressing = false;
        dragging = false;
        dragAxisOffset = 0;
        targetIndex = -1;
        originalIndex = -1;
        if (!dockApps || dockApps.draggedIndex !== index)
            return;
        dockApps.draggedIndex = -1;
        dockApps.dropTargetIndex = -1;
    }

    MouseArea {
        id: mouseArea

        anchors.fill: parent
        hoverEnabled: true
        enabled: true
        preventStealing: mouseDrag || root.dragging || root.longPressing
        cursorShape: root.dragging || root.longPressing ? Qt.DragMoveCursor : Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        property bool mouseDrag: false
        pressAndHoldInterval: Timing.longPress

        DockTouchHandler {
            id: touchHandler
            strip: root.dockApps
            draggable: !!root.appData?.isPinned
            onActivate: held => {
                if (!root.appData)
                    return;
                if (held) {
                    root.showContextMenu();
                    return;
                }
                root.updateLaunchOriginFromIcon();
                root.acknowledgeTap();
                mouseArea.handleLeftClick();
            }
            onDragged: (start, position) => {
                if (!root.dragging) {
                    root.dragStartPos = start;
                    mouseArea.startDrag();
                }
                mouseArea.updateDrag(position);
            }
            onDragEnded: (position, dropped) => {
                if (dropped)
                    mouseArea.finishDrag(position);
                root.cancelDrag();
            }
        }

        onPressed: mouse => {
            if (mouse.button === Qt.LeftButton && appData) {
                root.longPressing = false;
                mouseDrag = !!root.dockApps?.mixedStrip && mouse.source === Qt.MouseEventNotSynthesized;
                dragStartPos = Qt.point(mouse.x, mouse.y);
            }
        }
        onPressAndHold: mouse => {
            if (mouse.button === Qt.LeftButton && mouse.source === Qt.MouseEventNotSynthesized && !root.dragging && root.appData)
                root.longPressing = true;
        }
        onCanceled: {
            mouseDrag = false;
            root.cancelDrag();
        }

        onReleased: mouse => {
            if (mouse.button !== Qt.LeftButton)
                return;
            mouseDrag = false;

            const wasDragging = dragging;
            if (wasDragging)
                finishDrag(Qt.point(mouse.x, mouse.y));

            const wasLongPressing = longPressing;
            root.cancelDrag();

            if (wasDragging || !contains(Qt.point(mouse.x, mouse.y)))
                return;

            if (wasLongPressing) {
                root.showContextMenu();
                return;
            }

            root.updateLaunchOriginFromIcon();
            handleLeftClick();
        }

        function handleLeftClick() {
            if (!appData)
                return;

            if (!root.isFolder)
                root.contextMenu?.closeFolder();
            switch (appData.type) {
            case "folder":
                root.showContextMenu();
                break;
            case "pinned":
                if (!appData.appId)
                    return;
                if (appData.isCoreApp && appData.coreAppData) {
                    AppSearchService.executeCoreApp(appData.coreAppData);
                    return;
                }
                const pinnedEntry = cachedDesktopEntry;
                if (pinnedEntry) {
                    AppUsageHistoryData.addAppUsage({
                        "id": appData.appId,
                        "name": pinnedEntry.name || appData.appId,
                        "icon": pinnedEntry.icon ? String(pinnedEntry.icon) : "",
                        "exec": pinnedEntry.exec || "",
                        "comment": pinnedEntry.comment || ""
                    });
                }
                if (pinnedEntry) {
                    root.playLaunchKick();
                    root.beginLaunchWait();
                }
                SessionService.launchDesktopEntry(pinnedEntry);
                break;
            case "window":
                const windowToplevel = getToplevelObject();
                if (windowToplevel) {
                    if (restoreSpecialWorkspaceWindow(windowToplevel))
                        return;
                    CompositorService.toggleToplevel(windowToplevel);
                }
                break;
            case "grouped":
                if (appData.windowCount === 0) {
                    if (!appData.appId)
                        return;
                    if (appData.isCoreApp && appData.coreAppData) {
                        AppSearchService.executeCoreApp(appData.coreAppData);
                        return;
                    }
                    const groupedEntry = cachedDesktopEntry;
                    if (groupedEntry) {
                        AppUsageHistoryData.addAppUsage({
                            "id": appData.appId,
                            "name": groupedEntry.name || appData.appId,
                            "icon": groupedEntry.icon ? String(groupedEntry.icon) : "",
                            "exec": groupedEntry.exec || "",
                            "comment": groupedEntry.comment || ""
                        });
                    }
                    if (groupedEntry) {
                        root.playLaunchKick();
                        root.beginLaunchWait();
                    }
                    SessionService.launchDesktopEntry(groupedEntry);
                } else if (appData.windowCount === 1) {
                    const groupedToplevel = getToplevelObject();
                    if (groupedToplevel) {
                        if (restoreSpecialWorkspaceWindow(groupedToplevel))
                            return;
                        CompositorService.toggleToplevel(groupedToplevel);
                    }
                } else {
                    root.cycleGroupedToplevels();
                }
                break;
            }
        }
        onPositionChanged: mouse => {
            if (!(pressedButtons & Qt.LeftButton) || !root.appData?.isPinned || !(mouseDrag || root.longPressing))
                return;
            if (!root.dragging && Math.hypot(mouse.x - root.dragStartPos.x, mouse.y - root.dragStartPos.y) >= drag.threshold)
                startDrag();
            if (root.dragging)
                updateDrag(Qt.point(mouse.x, mouse.y));
        }

        function startDrag() {
            root.dragging = true;
            targetIndex = index;
            originalIndex = index;
            if (dockApps) {
                dockApps.draggedIndex = index;
                dockApps.dropTargetIndex = index;
            }
        }

        function finishDrag(position) {
            if (!dockApps)
                return;
            dockApps.updateMixedDrag(mouseArea, position.x, position.y);
            dockApps.finishDrag(originalIndex, dockApps.dropTarget(targetIndex));
        }

        function updateDrag(position) {
            if (!dockApps)
                return;
            dragAxisOffset = isVertical ? position.y - dragStartPos.y : position.x - dragStartPos.x;
            dockApps.queueMixedDrag(mouseArea, position.x, position.y);

            const slotOffset = Math.round(dragAxisOffset / (dockApps.targetSize + dockApps.itemSpacing));
            const newTargetIndex = Math.max(0, Math.min(dockApps.pinnedAppCount - 1, originalIndex + slotOffset));

            if (newTargetIndex !== targetIndex) {
                targetIndex = newTargetIndex;
                dockApps.dropTargetIndex = newTargetIndex;
            }
        }
        onClicked: mouse => {
            if (!appData || (root.isFolder && mouse.button !== Qt.RightButton))
                return;

            if (mouse.button === Qt.MiddleButton) {
                root.updateLaunchOriginFromIcon();
                if (root.options.middleClickAction === "launch") {
                    root.launchAppInstance();
                    return;
                }
                switch (appData.type) {
                case "window":
                    appData.toplevel?.close();
                    break;
                case "grouped":
                    const groupedToplevels = getGroupedToplevels();
                    if (groupedToplevels.length === 0)
                        return;
                    const activeIndex = getActiveGroupedToplevelIndex(groupedToplevels);
                    const groupedToplevelToClose = groupedToplevels[activeIndex >= 0 ? activeIndex : 0];
                    groupedToplevelToClose?.close();
                    break;
                default:
                    if (!appData.appId)
                        return;
                    root.launchAppInstance();
                    break;
                }
            } else if (mouse.button === Qt.RightButton) {
                root.showContextMenu();
            }
        }
    }

    readonly property real hoverAnimOffset: hoverBounce.offset
    readonly property alias iconShift: iconTransform
    // Side of the icon pack tile drawn here; 0 for a custom icon, a glyph or the letter fallback, which have none.
    readonly property real tileSize: {
        if (isFolder)
            return actualIconSize;
        if (coreIcon.active)
            return IconThemeService.bareIconValue(coreIcon.iconValue) !== coreIcon.iconValue ? actualIconSize : 0;
        const source = iconImg.source.toString();
        return IconThemeService.bareIcon(source) !== source ? iconImg.displaySize : 0;
    }

    DockHoverBounce {
        id: hoverBounce
        hovered: root.isHovered
        suppressed: mouseArea.pressed || root.dragging
        barHosted: root.dockApps?.barHosted ?? false
        position: root.options.position
        distance: root.actualIconSize
    }

    SequentialAnimation {
        id: kickAnimation
        NumberAnimation {
            target: root
            property: "launchKick"
            from: 0
            to: 1
            duration: Theme.shorterDuration
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            target: root
            property: "launchKick"
            from: 1
            to: 0
            duration: Theme.shortDuration
            easing.type: Easing.OutQuad
        }
    }

    // Held first, then faded: a 30 ms touch gets the same legible ring as a
    // long press, and the fade starts from a frame that already drew it.
    SequentialAnimation {
        id: tapReturn
        PauseAnimation {
            duration: Timing.debounceShort
        }
        NumberAnimation {
            target: root
            property: "tapPress"
            from: 1
            to: 0
            duration: Timing.debounceLong
            easing.type: Easing.OutCubic
        }
    }

    NumberAnimation {
        id: dipReturn
        target: root
        property: "tapDip"
        from: 1
        to: 0
        duration: Timing.debounceShort
        easing.type: Easing.OutCubic
    }

    // Reduced motion keeps the acknowledgement but drops the spring.
    Timer {
        id: tapHold
        interval: Timing.settleShort
        repeat: false
        onTriggered: root.tapPress = 0
    }

    Timer {
        id: launchWaitTimeout
        interval: Timing.timeout
        repeat: false
        onTriggered: root.endLaunchWait()
    }

    Item {
        id: visualContent
        x: root.options.compact === false && !root.isVertical ? 0 : (parent.width - width) / 2
        y: (parent.height - height) / 2
        width: root.options.compact === false && !root.isVertical ? root.actualIconSize + Theme.spacingS : parent.width
        height: parent.height

        transform: Translate {
            id: iconTransform
            x: {
                if (dragging && !isVertical)
                    return dragAxisOffset;
                if (!dragging && isVertical)
                    return hoverAnimOffset;
                return 0;
            }
            y: {
                if (dragging && isVertical)
                    return dragAxisOffset;
                if (!dragging && !isVertical)
                    return hoverAnimOffset;
                return 0;
            }
        }

        Rectangle {
            anchors.fill: parent
            radius: Theme.cornerRadius
            color: Theme.primarySelected
            border.width: Theme.outlineWidth * 2
            border.color: Theme.primary
            visible: dragging || (root.receivingApp && !root.isFolder)
            z: -1
        }

        Rectangle {
            anchors.centerIn: parent
            width: root.actualIconSize + Theme.spacingXS
            height: width
            radius: Theme.cornerRadiusS
            color: Theme.withAlpha(Theme.primary, Theme.stateLayerPressed)
            visible: root.pressFeedback
        }

        // Kept past the release: the pressed tint above never lasts long enough
        // to be drawn for a quick tap, and a finger has no hover to lean on
        // while a cold start is still running. The tap ring and the wait
        // acknowledgement are the same rect; while the launch is pending it
        // becomes the track the chase runs on.
        Rectangle {
            anchors.centerIn: parent
            width: root.haloSize * root.hoverIconScale
            height: width
            radius: width / 2
            color: Theme.primarySelected
            border.width: Theme.outlineWidth * 2
            border.color: Theme.primary
            visible: root.acknowledgementOpacity > 0
            opacity: Math.max(0, Math.min(1, root.acknowledgementOpacity))
        }

        Item {
            id: waitChase

            readonly property var tail: [1, 0.78, 0.58, 0.44, 0.32, 0.24]

            anchors.centerIn: parent
            width: root.haloSize * root.hoverIconScale
            height: width
            opacity: root.waitVisible && !Theme.reduceMotion ? 1 : 0
            visible: opacity > 0.01

            Behavior on opacity {
                enabled: !Theme.reduceMotion
                NumberAnimation {
                    duration: Timing.debounceShort
                    easing.type: Easing.OutCubic
                }
            }

            RotationAnimation on rotation {
                from: 0
                to: 360
                duration: 600
                loops: Animation.Infinite
                direction: RotationAnimation.Numerical
                running: waitChase.visible
            }

            Repeater {
                model: waitChase.visible ? waitChase.tail.length : 0

                Rectangle {
                    required property int index

                    readonly property real angle: -index * 2 * Math.PI / waitChase.tail.length
                    readonly property real orbitRadius: waitChase.width / 2

                    width: Math.round(root.actualIconSize * 0.125 * (index === 0 ? 1.15 : 1))
                    height: width
                    radius: width / 2
                    antialiasing: true
                    color: Theme.primary
                    opacity: waitChase.tail[index]
                    x: waitChase.width / 2 + orbitRadius * Math.cos(angle) - width / 2
                    y: waitChase.height / 2 + orbitRadius * Math.sin(angle) - height / 2
                }
            }
        }

        Item {
            id: iconSlot

            anchors.fill: parent
            scale: root.hoverIconScale
            // Kept off `scale` so the launch origin still reports the real icon
            // size and the pop never enlarges the press target mid-tap.
            transform: Scale {
                origin.x: iconSlot.width / 2
                origin.y: iconSlot.height / 2
                xScale: (1 + 0.07 * root.launchKick) * root.iconPressScale
                yScale: (1 + 0.07 * root.launchKick) * root.iconPressScale
            }

            Loader {
                anchors.centerIn: parent
                width: root.actualIconSize
                height: root.actualIconSize
                active: root.isFolder
                sourceComponent: Widgets.AppFolderIcon {
                    members: root.dockApps.folderMembers(root.appData.folder, maxPreviewItems)
                    materialIcon: root.appData.folder.icon || ""
                    receiving: root.receivingApp
                    loadScale: root.iconLoadScale
                }
            }

            Loader {
                id: coreIcon

                readonly property string iconValue: {
                    if (!appData || root.isFolder || appData.appId === "__SEPARATOR__")
                        return "";
                    if (appData.isCoreApp && appData.coreAppData)
                        return appData.coreAppData.icon || "";
                    return Paths.appIconRendererValue(appData.appId, cachedDesktopEntry);
                }

                anchors.centerIn: parent
                active: iconValue !== ""
                visible: active
                sourceComponent: AppIconRenderer {
                    width: actualIconSize
                    height: actualIconSize
                    iconSize: actualIconSize
                    iconValue: root.options.bareIcons ? IconThemeService.bareIconValue(coreIcon.iconValue) : coreIcon.iconValue
                    fallbackText: "?"
                    loadScale: root.iconLoadScale
                }
            }

            Image {
                id: iconImg

                readonly property real displaySize: appData && Paths.isDmsAppId(appData.appId) ? actualIconSize * 0.85 : actualIconSize
                // A theme change swaps the file; the old picture stays up until the new one is decoded.
                property bool drawn: false

                retainWhileLoading: true
                onStatusChanged: {
                    if (status !== Image.Loading)
                        drawn = status === Image.Ready;
                }
                anchors.centerIn: parent
                width: displaySize
                height: displaySize
                fillMode: Image.PreserveAspectFit
                sourceSize: {
                    const size = root.iconLoadScale > 1 ? DCommon.Paths.iconSourceSize(iconImg.source, displaySize, Screen.devicePixelRatio, root.iconLoadScale) : DCommon.Paths.iconLoadSize(iconImg.source, displaySize, Screen.devicePixelRatio);
                    return Qt.size(size, size);
                }
                source: {
                    if (!appData || root.isFolder || appData.appId === "__SEPARATOR__") {
                        return "";
                    }
                    if ((appData.isCoreApp && appData.coreAppData) || coreIcon.active) {
                        return "";
                    }
                    const icon = Paths.getAppIcon(appData.appId, cachedDesktopEntry);
                    return root.options.bareIcons ? IconThemeService.bareIcon(icon) : icon;
                }
                mipmap: true
                smooth: true
                asynchronous: true
                visible: drawn && !coreIcon.active
                opacity: root.isMinimized ? 0.4 : 1
                layer.enabled: appData && Paths.isDmsAppId(appData.appId)
                layer.textureSize: Qt.size(Math.ceil(width * root.iconLoadScale * Screen.devicePixelRatio), Math.ceil(height * root.iconLoadScale * Screen.devicePixelRatio))
                layer.smooth: true
                layer.mipmap: true
                layer.effect: MultiEffect {
                    saturation: 0
                    colorization: 1
                    colorizationColor: Theme.primary
                }
            }

            Loader {
                readonly property bool missing: !root.isFolder && !coreIcon.active && !iconImg.drawn && !!appData?.appId
                anchors.centerIn: parent
                active: missing && !Paths.isSteamApp(appData.appId)
                sourceComponent: Rectangle {
                    width: actualIconSize
                    height: actualIconSize
                    opacity: root.isMinimized ? 0.4 : 1
                    color: Theme.surfaceLight
                    radius: Theme.cornerRadius
                    border.width: 1
                    border.color: Theme.primarySelected

                    StyledText {
                        anchors.centerIn: parent
                        text: {
                            if (!appData || !appData.appId) {
                                return "?";
                            }

                            let appName;
                            if (appData.isCoreApp && appData.coreAppData) {
                                appName = appData.coreAppData.name || appData.appId;
                            } else {
                                appName = Paths.getAppName(appData.appId, cachedDesktopEntry);
                            }
                            return appName.charAt(0).toUpperCase();
                        }
                        font.pixelSize: Math.max(8, parent.width * 0.35)
                        color: Theme.primary
                        font.weight: Theme.fontWeightMedium
                    }
                }
            }

            Loader {
                anchors.centerIn: parent
                active: !root.isFolder && !coreIcon.active && !iconImg.drawn && !!appData?.appId && Paths.isSteamApp(appData.appId)
                sourceComponent: DIcon {
                    size: actualIconSize
                    name: "sports_esports"
                    color: Theme.surfaceText
                    opacity: root.isMinimized ? 0.4 : 1
                    smoothTransform: root.iconLoadScale > 1
                }
            }
        }

        Item {
            id: indicatorSlot

            readonly property real cellSize: root.isVertical ? parent.width : parent.height
            readonly property real crossStart: {
                if (root.indicatorAtFarEdge)
                    return root.indicatorInPadding ? cellSize : cellSize - root.indicatorThickness;
                return root.indicatorInPadding ? -root.indicatorThickness : 0;
            }

            x: root.isVertical ? crossStart : 0
            y: root.isVertical ? 0 : crossStart
            width: root.isVertical ? root.indicatorThickness : parent.width
            height: root.isVertical ? parent.height : root.indicatorThickness

            Loader {
                anchors.centerIn: parent
                width: item ? item.implicitWidth : 0
                height: item ? item.implicitHeight : 0
                sourceComponent: root.isVertical ? columnIndicator : rowIndicator
                visible: root.shouldShowIndicator
            }
        }
    }

    Component {
        id: rowIndicator

        Row {
            spacing: Theme.spacingXXS
            width: implicitWidth
            height: implicitHeight

            Repeater {
                model: {
                    if (!appData)
                        return 0;
                    if (appData.type === "grouped") {
                        return Math.min(appData.windowCount, 4);
                    } else if (appData.type === "window" || appData.isRunning) {
                        return 1;
                    }
                    return 0;
                }

                Rectangle {
                    readonly property bool dotFocused: {
                        if (!appData)
                            return false;
                        if (appData.type !== "grouped" || appData.windowCount === 1)
                            return isWindowFocused;
                        const groupToplevels = getGroupedToplevels();
                        return index < groupToplevels.length && isToplevelFocused(groupToplevels[index]);
                    }
                    readonly property real baseWidth: {
                        if (root.options.indicatorStyle === "circle")
                            return Math.max(4, actualIconSize * 0.1);
                        return appData && appData.type === "grouped" && appData.windowCount > 1 ? Math.max(3, actualIconSize * 0.1) : Math.max(6, actualIconSize * 0.2);
                    }
                    width: dotFocused ? baseWidth * 3 : baseWidth
                    height: {
                        if (root.options.indicatorStyle === "circle") {
                            return Math.max(4, actualIconSize * 0.1);
                        }
                        return Math.max(2, actualIconSize * 0.05);
                    }
                    radius: height / 2
                    color: !appData ? "transparent" : (dotFocused ? Theme.primary : Theme.surfaceTextSecondary)

                    Behavior on width {
                        enabled: root.dockApps?.surfaceContext?.live ?? true

                        NumberAnimation {
                            duration: Theme.expressiveDurations.expressiveDefaultSpatial
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Theme.expressiveCurves.expressiveDefaultSpatial
                        }
                    }
                    Behavior on color {
                        enabled: root.dockApps?.surfaceContext?.live ?? true

                        ColorAnimation {
                            duration: Theme.expressiveDurations.expressiveFastEffects
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
                        }
                    }
                }
            }
        }
    }

    Component {
        id: columnIndicator

        Column {
            spacing: Theme.spacingXXS
            width: implicitWidth
            height: implicitHeight

            Repeater {
                model: {
                    if (!appData)
                        return 0;
                    if (appData.type === "grouped") {
                        return Math.min(appData.windowCount, 4);
                    } else if (appData.type === "window" || appData.isRunning) {
                        return 1;
                    }
                    return 0;
                }

                Rectangle {
                    readonly property bool dotFocused: {
                        if (!appData)
                            return false;
                        if (appData.type !== "grouped" || appData.windowCount === 1)
                            return isWindowFocused;
                        const groupToplevels = getGroupedToplevels();
                        return index < groupToplevels.length && isToplevelFocused(groupToplevels[index]);
                    }
                    readonly property real baseHeight: {
                        if (root.options.indicatorStyle === "circle")
                            return Math.max(4, actualIconSize * 0.1);
                        return appData && appData.type === "grouped" && appData.windowCount > 1 ? Math.max(3, actualIconSize * 0.1) : Math.max(6, actualIconSize * 0.2);
                    }
                    width: {
                        if (root.options.indicatorStyle === "circle") {
                            return Math.max(4, actualIconSize * 0.1);
                        }
                        return Math.max(2, actualIconSize * 0.05);
                    }
                    height: dotFocused ? baseHeight * 3 : baseHeight
                    radius: width / 2
                    color: !appData ? "transparent" : (dotFocused ? Theme.primary : Theme.surfaceTextSecondary)

                    Behavior on height {
                        enabled: root.dockApps?.surfaceContext?.live ?? true

                        NumberAnimation {
                            duration: Theme.expressiveDurations.expressiveDefaultSpatial
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Theme.expressiveCurves.expressiveDefaultSpatial
                        }
                    }
                    Behavior on color {
                        enabled: root.dockApps?.surfaceContext?.live ?? true

                        ColorAnimation {
                            duration: Theme.expressiveDurations.expressiveFastEffects
                            easing.type: Easing.BezierSpline
                            easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
                        }
                    }
                }
            }
        }
    }
}
