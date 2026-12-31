pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.Common
import qs.Modals.DLauncherV2
import qs.Modals.DLauncherV2.Components
import qs.Services
import qs.Widgets
import "../../Common/FluidGeometry.js" as FluidGeometry
import qs.Modules.SurfaceWidgets
import qs.Modules.DBar
import qs.Modules.DBar.Widgets as BarWidgets
import "../../Common/settings/DockConfig.js" as DockConfig

FocusScope {
    id: dock

    required property var hostWindow
    required property var config
    required property var modelData
    readonly property var screen: modelData
    property bool editMode: false
    property bool widgetLibraryOpen: false
    onEditModeChanged: {
        widgetLibraryOpen = false;
        if (!editMode)
            return;
        closeLauncher();
        closeExpansion();
        dockTooltip.hide();
        forceActiveFocus();
    }
    function addWidget(widgetId) {
        SettingsData.updateDockConfig(config.id, {
            widgets: config.widgets.concat([
                {
                    id: config.id + "_" + Date.now(),
                    widgetId,
                    enabled: true
                }
            ])
        });
    }
    function closeWidgetLibrary() {
        widgetLibraryOpen = false;
        forceActiveFocus();
    }
    function reorderUnits(from, to) {
        const strip = appProvider.item?.stripItem ?? null;
        const apps = strip?.items ?? [];
        const current = DockConfig.unitList(config.widgets, DockConfig.pinUnits(apps), config.order);
        const next = DockConfig.move(current, current.indexOf(from), current.indexOf(to));
        if (next === current)
            return;
        const pins = strip ? DockConfig.reorderPins(strip.pinnedApps, apps, next) : null;
        if (pins)
            strip.setPinnedApps(pins);
        SettingsData.updateDockConfig(config.id, {
            order: next
        });
    }
    function removeWidget(instanceId) {
        SettingsData.updateDockConfig(config.id, {
            widgets: config.widgets.filter(item => item.id !== instanceId)
        });
    }
    function openWidgetSettings() {
        editMode = false;
        SettingsUiState.dockHubSelection = config.id;
        PopoutService.openSettingsWithTab("dock_widgets");
    }
    property var expansionOwner: null
    property bool launcherOpen: false
    property bool _launcherClosing: false
    property real _launcherSavedPrimary: 0
    property string _launcherPendingQuery: ""
    property string _launcherPendingMode: ""
    readonly property bool dockLauncherExpanded: launcherOpen || _launcherClosing
    readonly property real _launcherTargetWidth: {
        const maxW = Math.max(240, (screen?.width ?? 1920) - dockGeometry.bodyEdgeMargin * 2 - Theme.spacingXL * 2);
        return Math.min(LauncherMetrics.sizeWidth(SettingsData.dankLauncherV2Size), maxW);
    }
    readonly property real _launcherTargetHeight: {
        const maxH = Math.max(200, (screen?.height ?? 1080) - dockGeometry.bodyEdgeMargin * 2 - Theme.spacingXL * 2);
        return Math.min(LauncherMetrics.sizeHeight(SettingsData.dankLauncherV2Size, 0, false), maxH);
    }
    readonly property real _dockLauncherProgress: {
        if (!dockLauncherExpanded)
            return 0;
        const dockCross = effectiveBarThickness;
        const launcherCross = isVertical ? _launcherTargetWidth : _launcherTargetHeight;
        const span = launcherCross - dockCross;
        if (Math.abs(span) < 1)
            return launcherOpen ? 1 : 0;
        const curCross = isVertical ? surfaceMotion.currentWidth : surfaceMotion.currentHeight;
        return Math.max(0, Math.min(1, (curCross - dockCross) / span));
    }

    function _finishLauncherClose() {
        _launcherClosing = false;
        _launcherSavedPrimary = 0;
        if (effectiveAutoHide || smartAutoHideActive) {
            revealSticky = true;
            revealHold.restart();
        }
    }

    function openLauncher(query, mode) {
        if (!hasApps || (!config?.enabled && !pillCollapsedMode) || usesConnectedFrameChrome || hiddenForFullscreen)
            return false;
        if (expansionOwner)
            closeExpansion();
        editMode = false;
        _launcherClosing = false;
        _launcherPendingQuery = query || "";
        _launcherPendingMode = mode || "";
        if (launcherOpen) {
            launcherLoader.item?.openSession(true);
            return true;
        }
        _launcherSavedPrimary = dockBackground.targetPrimary;
        ModalManager.closeAllModalsExcept(null);
        PopoutManager.closeAllPopouts();
        TrayMenuManager.closeAllMenus();
        launcherOpen = true;
        return true;
    }

    function closeLauncher() {
        if (!launcherOpen)
            return;
        launcherLoader.item?.closeTransientUi?.();
        _launcherClosing = true;
        launcherOpen = false;
        if (!surfaceMotion.running)
            _finishLauncherClose();
    }

    Connections {
        target: ModalManager
        function onCloseAllModalsExcept() {
            if (dock.launcherOpen)
                dock.closeLauncher();
        }
    }

    onHiddenForFullscreenChanged: if (hiddenForFullscreen && launcherOpen) closeLauncher()
    on_ModalRetractActiveChanged: if (_modalRetractActive && launcherOpen) closeLauncher()

    readonly property string chromeOwnerId: dockLease.claimId
    readonly property real expansionExtent: expansionOwner ? Math.min(320, (isVertical ? screen.width : screen.height) / 2) : 0
    readonly property real effectiveBarThickness: DockConfig.effectiveThickness(config)
    readonly property real widgetThickness: config.iconSize
    // Bar widgets size off bar metrics, so hand them the bar thickness matching the dock icon size.
    readonly property var widgetConfig: Object.assign({}, config, {
        fontScale: (config.iconSize / 40) * Theme.fontSizeMedium / Theme.barTextSize(widgetThickness),
        iconScale: 1.6
    })
    property alias axis: dockAxis
    property var clockButtonRef: null
    property var controlCenterButtonRef: null
    property var systemUpdateButtonRef: null
    readonly property bool interactionActive: editMode || expansionOwner !== null || widgetStrip.interactionActive || (appProvider.item?.interactionActive ?? false)

    function revealWidgetItem(item) {
        revealSticky = true;
        revealHold.restart();
        if (item)
            widgetStrip.revealItem(item);
    }
    function openExpansion(item) {
        if (!item?.attachedContent)
            return false;
        if (launcherOpen)
            closeLauncher();
        if (expansionOwner === item) {
            closeExpansion();
            return true;
        }
        expansionOwner = item;
        item.forceActiveFocus();
        return true;
    }
    function closeExpansion() {
        const owner = expansionOwner;
        expansionOwner = null;
        owner?.forceActiveFocus();
    }
    Keys.onEscapePressed: event => {
        if (launcherOpen)
            closeLauncher();
        else if (expansionOwner)
            closeExpansion();
        else
            editMode = false;
        event.accepted = true;
    }
    onConfigChanged: {
        if (expansionOwner && !config.widgets.some(item => item.enabled !== false && item.id === expansionOwner.widgetInstanceId))
            closeExpansion();
        if (!config?.enabled && launcherOpen)
            closeLauncher();
        dock._resetDockPillGesture();
        dock._syncPeekZone();
    }
    AxisContext {
        id: dockAxis
        edge: dock.connectedBarSide
    }
    // Widget pills fill the content lane exactly, so nothing overhangs the padding.
    SurfaceContext {
        id: widgetContext
        kind: "dock"
        host: dock
        config: dock.widgetConfig
        thickness: dock.widgetThickness
    }
    SurfaceWidgetFactory {
        id: widgetFactory
        surfaceContext: widgetContext
    }

    Loader {
        id: appProvider
        readonly property var widget: dock.config.widgets.find(item => item.widgetId === "appsDock" && item.enabled !== false) ?? null
        active: widget !== null
        visible: false
        sourceComponent: BarWidgets.AppsDock {
            surfaceContext: widgetContext
            widgetData: appProvider.widget
            barConfig: dock.config
            parentScreen: dock.screen
            axis: dock.axis
            barThickness: dock.widgetThickness
            widgetThickness: dock.widgetThickness
            renderItems: false
            mixedStrip: widgetStrip
        }
    }

    property var contextMenu
    property var trashContextMenu

    readonly property real primaryStartInset: {
        if (isVertical && config.mode === "taskbar")
            return 0;
        return Math.max(config.mode === "taskbar" ? 0 : dockGeometry.frameInset, SettingsData.taskbarInsetForEdge(screen, isVertical ? "top" : "left"));
    }
    readonly property real primaryEndInset: {
        if (isVertical && config.mode === "taskbar")
            return 0;
        return Math.max(config.mode === "taskbar" ? 0 : dockGeometry.frameInset, SettingsData.taskbarInsetForEdge(screen, isVertical ? "bottom" : "right"));
    }
    readonly property real availablePrimary: Math.max(0, (isVertical ? height : width) - (dockGeometry.margin + (usesConnectedFrameChrome ? 0 : borderThickness) + notchRadius) * 2 - primaryStartInset - primaryEndInset)
    readonly property var shapeTarget: ({
            width: dockBackground.targetWidth,
            height: dockBackground.targetHeight,
            offsetAlong: 0,
            offsetCross: 0,
            topLeftRadius: surfaceTopLeftRadius,
            topRightRadius: surfaceTopRightRadius,
            bottomLeftRadius: surfaceBottomLeftRadius,
            bottomRightRadius: surfaceBottomRightRadius
        })
    onShapeTargetChanged: surfaceMotion.setTarget(shapeTarget)
    readonly property bool slideRunning: slideXSpring.running || slideYSpring.running
    readonly property bool motionRunning: surfaceMotion.running || slideRunning
    VectorSpringMotion {
        id: surfaceMotion
        enabled: dock.visible
        stiffness: dock.slideSpringParams.stiffness
        // Intentionally critically damp dock resize regardless of springBounce so icon strips never overshoot and shiver.
        damping: Math.max(dock.slideSpringParams.damping, 2 * Math.sqrt(dock.slideSpringParams.stiffness))
        Component.onCompleted: snapTo(dock.shapeTarget)
        onRunningChanged: {
            if (!running && !dock.launcherOpen && dock._launcherClosing)
                dock._finishLauncherClose();
            dockChromeSync.schedule();
        }
    }
    readonly property bool isVertical: dock.config.position === SettingsData.Position.Left || dock.config.position === SettingsData.Position.Right

    readonly property bool smartAutoHideActive: dock.config.smartAutoHide && CompositorService.supportsSmartDock
    readonly property bool pillCollapsedMode: !dock.config.enabled && dock.config.position === SettingsData.Position.Bottom
    property bool autoHide: dock.config.autoHide || smartAutoHideActive
    readonly property bool effectiveAutoHide: dock.autoHide || dock.pillCollapsedMode
    property real backgroundTransparency: SettingsData.barTransparency(dock.config)
    property bool groupByApp: dock.config.groupByApp
    readonly property bool notch: SettingsData.dockUsesNotch(dock.screen, dock.config)
    readonly property bool edgeAttached: usesConnectedFrameChrome || notch
    readonly property real notchRadius: notch ? Math.floor(Math.min(Theme.windowRadius, effectiveBarThickness / 2)) : 0
    readonly property real hoverPad: Math.max(dock.config.spacing, notchRadius)
    readonly property bool atFarEdge: dock.config.position === SettingsData.Position.Bottom || dock.config.position === SettingsData.Position.Right
    onNotchChanged: Qt.callLater(() => surfaceMotion.snapTo(dock.shapeTarget))
    readonly property int borderThickness: dock.config.borderEnabled && !notch ? dock.config.borderThickness : 0
    readonly property string connectedBarSide: dock.config.position === SettingsData.Position.Top ? "top" : dock.config.position === SettingsData.Position.Bottom ? "bottom" : dock.config.position === SettingsData.Position.Left ? "left" : "right"
    readonly property bool frameDockExclusionActive: dockGeometry.frameExclusionActive
    readonly property real connectedJoinInset: dockGeometry.connectedJoinInset
    readonly property real dockFrameInset: dockGeometry.frameInset
    readonly property real animatedSurfaceRadius: Math.max(0, surfaceMotion.currentTopLeftRadius, surfaceMotion.currentTopRightRadius, surfaceMotion.currentBottomLeftRadius, surfaceMotion.currentBottomRightRadius)
    onAnimatedSurfaceRadiusChanged: dockChromeSync.schedule()
    readonly property real surfaceRadius: config.mode === "taskbar" ? (usesConnectedFrameChrome ? Theme.connectedSurfaceRadius : 0) : Theme.windowRadius
    readonly property color surfaceColor: usesConnectedFrameChrome ? Theme.connectedSurfaceColor : Theme.withAlpha(Theme.hostSurface, backgroundTransparency)
    readonly property real surfaceTopLeftRadius: edgeAttached && (dock.config.position === SettingsData.Position.Top || dock.config.position === SettingsData.Position.Left) ? 0 : surfaceRadius
    readonly property real surfaceTopRightRadius: edgeAttached && (dock.config.position === SettingsData.Position.Top || dock.config.position === SettingsData.Position.Right) ? 0 : surfaceRadius
    readonly property real surfaceBottomLeftRadius: edgeAttached && (dock.config.position === SettingsData.Position.Bottom || dock.config.position === SettingsData.Position.Left) ? 0 : surfaceRadius
    readonly property real surfaceBottomRightRadius: edgeAttached && (dock.config.position === SettingsData.Position.Bottom || dock.config.position === SettingsData.Position.Right) ? 0 : surfaceRadius
    readonly property real horizontalConnectorExtent: usesConnectedFrameChrome && !isVertical ? Theme.connectedCornerRadius : 0
    readonly property real verticalConnectorExtent: usesConnectedFrameChrome && isVertical ? Theme.connectedCornerRadius : 0

    readonly property bool hasApps: widgetStrip.preferredLength > 0

    readonly property real effectiveBarHeight: dockGeometry.visualThickness

    readonly property real barSpacing: ShellLayout.dockAdjacentThickness(screen, connectedBarSide)

    readonly property real adjacentTopBarHeight: isVertical && !autoHide ? ShellLayout.dockAdjacentThickness(screen, "top") : 0
    readonly property real adjacentLeftBarWidth: !isVertical && !autoHide ? ShellLayout.dockAdjacentThickness(screen, "left") : 0

    readonly property real dockMargin: dock.config.margin
    readonly property real effectiveDockMargin: dockGeometry.effectiveMargin
    readonly property real joinedEdgeMargin: dockGeometry.joinedEdgeMargin
    readonly property real _dpr: (dock.screen && dock.screen.devicePixelRatio) ? dock.screen.devicePixelRatio : 1
    readonly property real screenScale: CompositorService.getScreenScale(dock.screen)
    DockGeometry {
        id: dockGeometry

        screen: dock.screen || dock.modelData
        edge: dock.connectedBarSide
        dockVisible: dock.visible
        autoHide: dock.autoHide
        thickness: dock.effectiveBarThickness + dock.expansionExtent
        reserveThickness: dock.effectiveBarThickness
        overlay: dock.config.useOverlayLayer
        borderThickness: dock.borderThickness
        exclusiveOffset: dock.config.mode === "taskbar" ? 0 : dock.config.bottomGap
        margin: dock.config.mode === "taskbar" || dock.notch ? 0 : dock.config.margin
        barSpacing: dock.barSpacing
        dpr: dock._dpr
    }

    // Dock window origin in screen-relative coordinates (FrameWindow space).
    function _dockWindowOriginX() {
        if (!dock.isVertical)
            return 0;
        if (dock.config.position === SettingsData.Position.Right)
            return (dock.screen ? dock.screen.width : 0) - dock.width;
        return 0;
    }
    function _dockWindowOriginY() {
        if (dock.isVertical)
            return 0;
        if (dock.config.position === SettingsData.Position.Bottom)
            return (dock.screen ? dock.screen.height : 0) - dock.height;
        return 0;
    }

    readonly property string _dockScreenName: dock.modelData ? dock.modelData.name : (dock.screen ? dock.screen.name : "")
    readonly property bool usesConnectedFrameChrome: !dock.config.useOverlayLayer && CompositorService.usesConnectedFrameChromeForScreen(dock._dockScreenName)
    readonly property bool usesOverlayLayer: CompositorService.framePeerSurfacesUseOverlayForScreen(dock._dockScreenName) || dock.config.useOverlayLayer
    readonly property bool fullscreenOnScreen: CompositorService.fullscreenToplevelOnScreen(dock._dockScreenName)
    readonly property bool hiddenForFullscreen: usesOverlayLayer && fullscreenOnScreen && !dock.config.showOnFullscreen
    readonly property bool geometryReady: dock.width > 0 && dock.height > 0 && dockBackground.width > 0 && dockBackground.height > 0

    readonly property rect surfaceBounds: Qt.rect(_dockWindowOriginX() + dockBackground.x + dockContainer.x + dockMouseArea.x + dockCore.x + dockSlide.x, _dockWindowOriginY() + dockBackground.y + dockContainer.y + dockMouseArea.y + dockCore.y + dockSlide.y, dockBackground.width, dockBackground.height)

    function _syncDockChromeState() {
        const currentDockId = dock.config?.id ?? "";
        if (dockLease.dockId !== currentDockId) {
            dockLease.release();
            dockLease.dockId = currentDockId;
        }
        const presented = dock.geometryReady && !(dock.usesConnectedFrameChrome && dock._switchingPosition) && (hostWindow?.visible ?? true) && (dock.reveal || dock.slideRunning) && dock.hasApps && !dock._launcherMorphActive;
        const phase = !presented ? "hidden" : ((!dock.reveal && dock.slideRunning) ? "closing" : (dock.slideRunning ? "opening" : "open"));
        const bodyX = dock._dockWindowOriginX() + dockBackground.x + dockContainer.x + dockMouseArea.x + dockCore.x;
        const bodyY = dock._dockWindowOriginY() + dockBackground.y + dockContainer.y + dockMouseArea.y + dockCore.y;
        const bodyW = dock.hasApps ? dockBackground.width : 0;
        const bodyH = dock.hasApps ? dockBackground.height : 0;
        dockLease.publish({
            "kind": "dock",
            "screenName": dock._dockScreenName,
            "phase": phase,
            "visible": presented,
            "presented": presented,
            "reveal": presented,
            "barSide": dock.connectedBarSide,
            "bodyRect": {
                "x": bodyX,
                "y": bodyY,
                "width": bodyW,
                "height": bodyH
            },
            "animationOffset": {
                "x": dockSlide.x,
                "y": dockSlide.y
            },
            "scale": 1,
            "surfaceRadius": dock.animatedSurfaceRadius,
            "opacity": Theme.connectedSurfaceColor.a,
            "bodyX": bodyX,
            "bodyY": bodyY,
            "bodyW": bodyW,
            "bodyH": bodyH,
            "slideX": dockSlide.x,
            "slideY": dockSlide.y
        });
    }

    function _syncDockSlide() {
        if (!dock._dockScreenName || !dock.usesConnectedFrameChrome)
            return;
        dockLease.updateAnim(dockSlide.x, dockSlide.y);
    }

    ConnectedSurfaceLease {
        id: dockLease
        property string dockId: dock.config?.id ?? ""
        property bool superseded: false
        claimPrefix: "dock"
        slot: ConnectedModeState.surfaceSlot("dock", dockId)
        screenName: dock._dockScreenName
        enabled: dock.usesConnectedFrameChrome
        active: dock.hasApps
        isCurrentOwner: name => {
            const owner = ConnectedModeState.surfaceOwnerId(name, slot);
            if (claimId && owner && owner !== claimId)
                superseded = true;
            return !superseded;
        }
        onRecoveryRequested: dockChromeSync.schedule()
    }

    DeferredAction {
        id: dockChromeSync
        onTriggered: dock._syncDockChromeState()
    }

    onSlideRunningChanged: {
        dock._syncDockChromeState();
        if (!slideRunning)
            dock.showTooltipForHoveredButton();
    }

    readonly property var slideSpringParams: Theme.springPreset(dock.usesConnectedFrameChrome ? "defaultSpatial" : "fastSpatial")

    SpringMotion {
        id: slideXSpring
        positionEpsilon: 0.05
        velocityEpsilon: 0.05
        stiffness: dock.slideSpringParams.stiffness
        damping: dock.slideSpringParams.damping
        value: dockSlide.targetX
    }

    SpringMotion {
        id: slideYSpring
        positionEpsilon: 0.05
        velocityEpsilon: 0.05
        stiffness: dock.slideSpringParams.stiffness
        damping: dock.slideSpringParams.damping
        value: dockSlide.targetY
    }

    property bool contextMenuOpen: !!(widgetStrip.interactionActive || (dock.contextMenu && dock.contextMenu.visible && dock.contextMenu.surfaceContext?.host === dock) || (dock.trashContextMenu && dock.trashContextMenu.visible && dock.trashContextMenu.surfaceContext?.host === dock))
    property bool revealSticky: false

    readonly property bool shouldHideForWindows: {
        if (!smartAutoHideActive)
            return false;
        CompositorService.windowStateRevision;
        return CompositorService.windowsOverlapDock(dock.modelData?.name ?? "", dock.config.position, dockGeometry.motionThickness, dock.screen?.width ?? 0, dock.screen?.height ?? 0);
    }

    Timer {
        id: revealHold
        interval: Timing.settle
        repeat: false
        onTriggered: dock.revealSticky = false
    }

    // Flip `reveal` false when a modal claims this edge; reuses the slide animation
    readonly property bool _modalRetractActive: {
        if (!dock._dockScreenName)
            return false;
        return ConnectedModeState.dockRetractActiveForSide(dock._dockScreenName, dock.connectedBarSide);
    }

    // Launcher morphing from this edge keeps the dock anchored while hiding its duplicate chrome and cross-fading icons in lockstep with the morph spring.
    readonly property bool _launcherMorphActive: {
        if (!dock._dockScreenName)
            return false;
        return ConnectedModeState.dockMorphActiveForSide(dock._dockScreenName, dock.connectedBarSide, dockLease.claimId);
    }
    readonly property real _launcherMorphProgress: {
        if (!dock._launcherMorphActive)
            return 0;
        return ConnectedModeState.dockMorphProgressForSide(dock._dockScreenName, dock.connectedBarSide, dockLease.claimId);
    }
    // Reclaim the FrameWindow dock silhouette synchronously when morph ends so there is no blank handoff frame.
    on_LauncherMorphActiveChanged: {
        if (!_launcherMorphActive) {
            if (autoHide || smartAutoHideActive) {
                revealSticky = true;
                revealHold.restart();
            }
            dock._syncDockChromeState();
        } else {
            dockChromeSync.schedule();
        }
    }

    property bool startupRevealDone: false

    Timer {
        id: startupRevealTimer
        interval: Timing.settle
        running: true
        onTriggered: dock.startupRevealDone = true
    }

    readonly property bool overviewReveal: dock.config.openOnOverview && CompositorService.overviewActiveForScreen(dock._dockScreenName)
    readonly property bool windowPreviewOpen: appProvider.item?.stripItem?.previewOpen ?? false
    property var _activePopout: null
    readonly property bool popoutPinsReveal: dock.config.widgetExpansion === "inline" && !!(_activePopout?.sourceDock === dock && _activePopout?.shouldBeVisible)

    function _syncActivePopout() {
        _activePopout = PopoutManager.currentPopoutsByScreen[dock._dockScreenName] ?? null;
    }

    Connections {
        target: PopoutManager
        function onPopoutChanged() {
            dock._syncActivePopout();
        }
    }

    property bool _overviewSnapPending: false

    // A finger never hovers, so an auto-hidden dock stayed unreachable: the only input
    // region was the 1px sliver the retracted body leaves. The peek pill at the screen
    // edge is a real touch target that latches a reveal, and the latch expires a beat
    // after the last interaction so a launched app or a tap outside retracts the dock.
    // Bottom dock cannot be completely removed: disabling it collapses it to a persistent pill.
    property bool fullscreenHintVisible: false

    Timer {
        id: fullscreenHintTimer
        interval: 2000
        repeat: false
        onTriggered: dock.fullscreenHintVisible = false
    }

    Connections {
        target: NiriService
        function onDockRevealRequested(output) {
            if (output && output !== dock._dockScreenName)
                return;
            dock._resetDockPillGesture();
            if (!dock.effectiveAutoHide || dock.fullscreenOnScreen)
                return;
            dock.holdTouchReveal();
            dock.releaseTouchReveal(4000);
        }
        function onDockPillGesture(output, kind, phase, progress) {
            dock._handleDockPillGesture(output, kind, phase, progress);
        }
        function onEdgeGestureHintReceived(output, zone, hint) {
            if (output && output !== dock._dockScreenName)
                return;
            if (dock.config.position !== SettingsData.Position.Bottom)
                return;
            if (hint === "fullscreen-overview-confirm") {
                dock.fullscreenHintVisible = true;
                fullscreenHintTimer.restart();
            }
        }
    }

    property bool touchReveal: false

    function holdTouchReveal() {
        if (!effectiveAutoHide)
            return;
        touchReveal = true;
        touchRevealHold.stop();
    }

    function releaseTouchReveal(graceMs) {
        if (!effectiveAutoHide)
            return;
        touchReveal = true;
        touchRevealHold.interval = graceMs > 0 ? graceMs : Timing.hold;
        touchRevealHold.restart();
    }

    function clearTouchReveal() {
        touchRevealHold.stop();
        touchReveal = false;
    }

    Timer {
        id: touchRevealHold
        interval: Timing.hold
        repeat: false
        onTriggered: dock.touchReveal = false
    }

    onInteractionActiveChanged: {
        if (!touchReveal)
            return;
        if (interactionActive)
            holdTouchReveal();
        else
            releaseTouchReveal();
    }

    // Merged: QML rejects two handlers for the same signal in one object, and both the
    // touch-latch expiry and the pointer-hover sticky reveal run on menu close.
    onContextMenuOpenChanged: {
        if (contextMenuOpen)
            return;
        if (touchReveal && !interactionActive)
            releaseTouchReveal();
        if (autoHide && !dock.pointerHovered) {
            revealSticky = true;
            revealHold.restart();
        }
    }

    // Qt synthesizes mouse events for a tap, so containsMouse can stay latched after a
    // finger lifts and hold a hidden dock open forever. The probe lives on the dock's
    // narrow input band, not this root item: the dock surface spans the whole screen,
    // so a root-level hover would report true anywhere and the dock would never hide.
    readonly property bool pointerHovered: dockMouseArea.pointerHovered

    function _clampPillValue(value, fallback, minimum, maximum) {
        const number = Number(value);
        return Number.isFinite(number) ? Math.max(minimum, Math.min(maximum, number)) : fallback;
    }

    readonly property real pillWidthValue: dock._clampPillValue(dock.config?.pillWidth, 56, 24, 120)
    readonly property real pillHeightValue: dock._clampPillValue(dock.config?.pillHeight, 3, 2, 24)
    readonly property real pillReserveSpaceValue: dock._clampPillValue(dock.config?.pillReserveSpace, 8, 0, 128)
    readonly property real peekThickness: dock.pillHeightValue
    readonly property real peekLength: dock.pillWidthValue
    readonly property bool isBottomDock: !isVertical && dock.config.position === SettingsData.Position.Bottom
    // Fullscreen hides the pill completely; only a first upward swipe briefly reveals it via fullscreenHintVisible.
    readonly property bool peekVisible: effectiveAutoHide && !reveal && startupRevealDone && !hiddenForFullscreen && !fullscreenOnScreen && dock.hasApps && !_modalRetractActive
    readonly property real peekX: isVertical ? (dock.config.position === SettingsData.Position.Right ? width - peekThickness - 2 : 2) : Math.round((width - peekLength) / 2)
    readonly property real peekY: isVertical ? Math.round((height - peekLength) / 2) : (dock.config.position === SettingsData.Position.Top ? 2 : height - peekThickness - 2)
    readonly property real peekWidth: isVertical ? peekThickness : peekLength
    readonly property real peekHeight: isVertical ? peekLength : peekThickness

    readonly property bool hoverOrActive: dock.pointerHovered || dock.touchReveal || dock.interactionActive || contextMenuOpen || revealSticky || windowPreviewOpen || popoutPinsReveal

    // Finger-following pull of the peek strip. The dock is already "revealed" while pulling,
    // so `peekPullOffset` translates it back down by the remaining distance: the body then
    // tracks the finger linearly instead of springing out on the first pixel of travel.
    property bool peekPulling: false
    property real peekPullProgress: 1
    readonly property real peekPullDistance: dockGeometry.motionThickness + 10
    readonly property real peekPullOffset: {
        if (!dock.peekPulling)
            return 0;
        const distance = (1 - dock.peekPullProgress) * dock.peekPullDistance;
        return dock.config.position === SettingsData.Position.Top || dock.config.position === SettingsData.Position.Left ? -distance : distance;
    }

    function beginPeekPull() {
        peekPullProgress = 0;
        peekPulling = true;
        holdTouchReveal();
    }

    /// Release the strip at `progress` (0..1). A long pull or a quick flick commits and keeps
    /// the dock out; anything shorter animates back to the strip and hides the dock.
    function finishPeekPull(progress, elapsedMs) {
        if (!peekPulling)
            return;
        const flick = elapsedMs < 350 && progress > 0.08;
        if (progress >= 0.4 || flick) {
            peekPullProgress = 1;
            peekPulling = false;
            holdTouchReveal();
            return;
        }
        peekPullCancelAnimation.restart();
    }

    NumberAnimation {
        id: peekPullCancelAnimation
        target: dock
        property: "peekPullProgress"
        to: 0
        duration: 180
        easing.type: Easing.OutCubic
        onFinished: {
            if (!dock.peekPulling)
                return;
            dock.peekPulling = false;
            dock.clearTouchReveal();
        }
    }

    property bool dockPillGestureActive: false
    property string dockPillGestureKind: ""
    property string dockPillGesturePhase: ""
    property real dockPillGestureProgress: 0
    property real pillHoldProgress: 0
    property real pillUpProgress: 0
    property real pillSideOffset: 0

    function _resetDockPillGesture() {
        dock.dockPillGestureActive = false;
        dock.dockPillGestureKind = "";
        dock.dockPillGesturePhase = "";
        dock.dockPillGestureProgress = 0;
        dock.pillHoldProgress = 0;
        dock.pillUpProgress = 0;
        dock.pillSideOffset = 0;
    }

    function _handleDockPillGesture(output, kind, phase, progress) {
        if (!dock.isBottomDock || output !== dock._dockScreenName)
            return;
        if (!dock.peekVisible) {
            dock._resetDockPillGesture();
            return;
        }
        const raw = Number(progress);
        const value = Number.isFinite(raw) ? Math.max(0, Math.min(1, raw)) : 0;
        if (phase === "end" || phase === "cancel" || (phase !== "begin" && phase !== "update")) {
            dock._resetDockPillGesture();
            return;
        }
        if (kind !== "hold" && kind !== "up" && kind !== "left" && kind !== "right") {
            dock._resetDockPillGesture();
            return;
        }
        dock.dockPillGestureActive = true;
        dock.dockPillGestureKind = kind;
        dock.dockPillGesturePhase = phase;
        dock.dockPillGestureProgress = value;
        if (kind === "hold") {
            dock.pillHoldProgress = value;
            dock.pillUpProgress = 0;
            dock.pillSideOffset = 0;
        } else if (kind === "up") {
            dock.pillHoldProgress = 0;
            dock.pillSideOffset = 0;
            dock.pillUpProgress = value;
        } else {
            dock.pillHoldProgress = 0;
            dock.pillUpProgress = 0;
            dock.pillSideOffset = value === 0 ? 0 : (kind === "left" ? -1 : 1) * value * 22;
        }
    }

    Behavior on pillHoldProgress {
        enabled: !Theme.reduceMotion
        NumberAnimation {
            duration: dock.dockPillGestureActive ? 70 : 220
            easing.type: Easing.OutCubic
        }
    }

    Behavior on pillUpProgress {
        enabled: !Theme.reduceMotion
        NumberAnimation {
            duration: dock.dockPillGestureActive ? 40 : 180
            easing.type: Easing.OutCubic
        }
    }

    Behavior on pillSideOffset {
        enabled: !Theme.reduceMotion
        NumberAnimation {
            duration: dock.dockPillGestureActive ? 45 : 260
            easing.type: dock.dockPillGestureActive ? Easing.OutCubic : Easing.OutBack
            easing.overshoot: 1.4
        }
    }

    readonly property real pillHoldScale: Theme.reduceMotion ? 1 : 1 + 0.65 * dock.pillHoldProgress
    readonly property real pillScaleX: Theme.reduceMotion ? 1 : dock.pillHoldScale * (1 + 0.55 * dock.pillUpProgress)
    readonly property real pillScaleY: Theme.reduceMotion ? 1 : dock.pillHoldScale * (1 - 0.2 * dock.pillUpProgress)
    readonly property real pillLift: Theme.reduceMotion ? 0 : 18 * dock.pillUpProgress
    readonly property real pillGestureOpacity: Theme.reduceMotion ? 1 : Math.max(0, 1 - dock.pillUpProgress)
    readonly property real pillSideTilt: Theme.reduceMotion ? 0 : Math.max(-14, Math.min(14, dock.pillSideOffset * 0.6))

    // Tell niri where the bottom pill is. Niri owns bottom-edge touch gestures
    // (swipe up Overview, pill L/R single-step switch, pill long-press reveal,
    // and two-finger bottom-edge virtual keyboard), clearing the zone when revealed
    // or in fullscreen.
    function _syncPeekZone() {
        const screenName = dock.screen?.name ?? "";
        if (!screenName)
            return;
        const active = dock.peekVisible && dock.config.position === SettingsData.Position.Bottom && dock.effectiveAutoHide;
        NiriService.setDockPeekZone(screenName, dock.peekX, dock.peekX + dock.peekWidth, active);
    }

    onPeekVisibleChanged: {
        dock._syncPeekZone();
        if (!peekVisible)
            dock._resetDockPillGesture();
    }
    onPeekXChanged: dock._syncPeekZone()
    onPeekYChanged: dock._syncPeekZone()
    onPeekWidthChanged: dock._syncPeekZone()
    onPeekHeightChanged: dock._syncPeekZone()
    onPeekLengthChanged: dock._syncPeekZone()
    onPeekThicknessChanged: dock._syncPeekZone()
    onAutoHideChanged: dock._syncPeekZone()
    onEffectiveAutoHideChanged: {
        dock._syncPeekZone();
        dock._resetDockPillGesture();
    }
    onFullscreenOnScreenChanged: {
        if (!fullscreenOnScreen)
            dock.fullscreenHintVisible = false;
        dock._resetDockPillGesture();
        dock._syncPeekZone();
    }


    onOverviewRevealChanged: {
        if (overviewReveal)
            dock._resetDockPillGesture();
        _overviewSnapPending = overviewReveal && usesConnectedFrameChrome && !reveal && !_modalRetractActive
        if (overviewReveal && usesConnectedFrameChrome) {
            slideXSpring.snapTo(dockSlide.targetX);
            slideYSpring.snapTo(dockSlide.targetY);
            dock._syncDockChromeState();
        }
    }

    property bool reveal: {
        if ((!startupRevealDone && !overviewReveal) || !dock.geometryReady || !(hostWindow?.visible ?? true))
            return false;

        if (_modalRetractActive)
            return false;

        if (overviewReveal)
            return true;

        if (hiddenForFullscreen)
            return false;

        if (!dock.config.enabled)
            return dock.pillCollapsedMode && dock.touchReveal;

        if (_launcherMorphActive || dockLauncherExpanded)
            return true;

        if (smartAutoHideActive)
            return !shouldHideForWindows || hoverOrActive;

        return !autoHide || hoverOrActive;
    }

    onWindowPreviewOpenChanged: {
        if (!windowPreviewOpen && autoHide && !dock.pointerHovered) {
            revealSticky = true;
            revealHold.restart();
        }
    }

    Component.onCompleted: {
        dockChromeSync.schedule();
        dock._syncActivePopout();
        dock._syncPeekZone();
    }
    Component.onDestruction: {
        dockChromeSync.cancel();
        dockLease.release();
        const screenName = dock.screen?.name ?? "";
        if (screenName)
            NiriService.setDockPeekZone(screenName, 0, 0, false);
    }

    on_DockScreenNameChanged: {
        dockChromeSync.schedule();
        dock._syncActivePopout();
    }
    onRevealChanged: {
        if (reveal)
            dock._resetDockPillGesture();
        if (!reveal)
            editMode = false;
        dockChromeSync.schedule();
        if (!reveal) {
            dockTooltip.hide();
            return;
        }
        Qt.callLater(dock.showTooltipForHoveredButton);
    }
    onHoveredButtonChanged: showTooltipForHoveredButton()
    onWidthChanged: dock._syncDockChromeState()
    onHeightChanged: dock._syncDockChromeState()
    onVisibleChanged: {
        if (!visible && _launcherClosing)
            _finishLauncherClose();
        dock._syncDockChromeState();
    }
    onHasAppsChanged: dock._syncDockChromeState()
    property bool _switchingPosition: false

    onConnectedBarSideChanged: {
        dock._switchingPosition = true;
        if (dock.usesConnectedFrameChrome)
            dock._syncDockChromeState();
        slideXSpring.snapTo(dock.isVertical ? dockSlide.targetX : 0);
        slideYSpring.snapTo(!dock.isVertical ? dockSlide.targetY : 0);
        dockChromeSync.schedule();
        Qt.callLater(() => {
            if (dock.notch || dock.usesConnectedFrameChrome)
                surfaceMotion.snapTo(dock.shapeTarget);
            dock._switchingPosition = false;
            if (dock.usesConnectedFrameChrome)
                dock._syncDockChromeState();
        });
    }
    onUsesConnectedFrameChromeChanged: {
        if (usesConnectedFrameChrome && launcherOpen)
            closeLauncher();
        dock._syncDockChromeState();
    }

    Connections {
        target: BarWidgetService
        function onDockEditRequested(dockId) {
            if (dockId === dock.config.id)
                dock.editMode = true;
        }
    }

    readonly property bool settingsConnectedFrameModeActive: SettingsData.connectedFrameModeActive

    onSettingsConnectedFrameModeActiveChanged: {
        dock._syncDockChromeState();
    }

    readonly property bool pillReserveActive: dock.isBottomDock && dock.effectiveAutoHide && !dock.usesConnectedFrameChrome && !dock.frameDockExclusionActive && dock.pillReserveSpaceValue > 0
    readonly property real pillReserveThickness: Theme.px(dock.pillReserveSpaceValue, dock._dpr)
    readonly property real dockReserveZone: dock.pillReserveActive ? dock.pillReserveThickness : dockGeometry.reserveZone
    readonly property bool shouldReserveDockSpace: dock.pillReserveActive || (dock.config.enabled && !dock.effectiveAutoHide && dockGeometry.shouldReserveSpace)

    readonly property real surfaceExclusiveZone: {
        if (!dock.shouldReserveDockSpace)
            return -1;
        if (dock.frameDockExclusionActive)
            return -1;
        return dock.dockReserveZone;
    }

    readonly property real restHeadroom: Math.ceil(dock.config.iconSize * 0.35)
    // Reach of a fully magnified icon past the dock edge, with its hover bounce of a fifth of the icon.
    property real animationHeadroom: dock.config.magnification ? Math.max(restHeadroom, Math.ceil(dock.config.iconSize * (widgetStrip.maxMagnification * 1.2 - 1) - dock.config.spacing)) : restHeadroom
    readonly property real stripOverflow: animationHeadroom + dock.config.spacing

    readonly property real _baseImplicitWidth: Theme.px(dockGeometry.surfaceThickness + dock.config.iconSize * 0.3, _dpr) + animationHeadroom
    readonly property real _baseImplicitHeight: Theme.px(dockGeometry.surfaceThickness + dock.config.iconSize * 0.3, _dpr) + animationHeadroom
    readonly property real surfaceImplicitWidth: isVertical ? (dockLauncherExpanded ? (screen?.width ?? _baseImplicitWidth) : _baseImplicitWidth) : 0
    readonly property real surfaceImplicitHeight: !isVertical ? (dockLauncherExpanded ? (screen?.height ?? _baseImplicitHeight) : _baseImplicitHeight) : 0

    readonly property real blurX: dockBackground.x + dockContainer.x + dockMouseArea.x + dockCore.x + dockSlide.x
    readonly property real blurY: dockBackground.y + dockContainer.y + dockMouseArea.y + dockCore.y + dockSlide.y
    readonly property real blurWidth: dock.hasApps && (dock.reveal || dock.slideRunning) ? dockBackground.width : 0
    readonly property real blurHeight: dock.hasApps && (dock.reveal || dock.slideRunning) ? dockBackground.height : 0
    readonly property real blurRadius: dock.animatedSurfaceRadius
    readonly property real iconBlurOriginX: blurX - dockBackground.x + widgetStrip.x
    readonly property real iconBlurOriginY: blurY - dockBackground.y + widgetStrip.y
    property var iconBlurRegions: []
    readonly property Region iconBlurRegion: Region {
        regions: dock.iconBlurRegions.concat([stripClip])
    }

    Region {
        id: stripClip
        readonly property rect bounds: widgetStrip.clipRect
        readonly property bool clipped: bounds.width > 0

        intersection: Intersection.Intersect
        x: clipped ? Math.round(dock.iconBlurOriginX + bounds.x) : 0
        y: clipped ? Math.round(dock.iconBlurOriginY + bounds.y) : 0
        width: clipped ? Math.round(bounds.width) : dock.width
        height: clipped ? Math.round(bounds.height) : dock.height
    }

    Instantiator {
        active: !dock.usesConnectedFrameChrome
        model: ScriptModel {
            values: widgetStrip.blurSlots
        }
        onObjectAdded: (index, region) => dock.iconBlurRegions = dock.iconBlurRegions.concat([region])
        onObjectRemoved: (index, region) => dock.iconBlurRegions = dock.iconBlurRegions.filter(other => other !== region)

        Region {
            required property var modelData
            readonly property rect tileRect: modelData ? modelData.blurRect : Qt.rect(0, 0, 0, 0)
            readonly property bool shown: dock.blurWidth > 0 && tileRect.width > 0

            x: Math.round(dock.iconBlurOriginX + tileRect.x)
            y: Math.round(dock.iconBlurOriginY + tileRect.y)
            width: shown ? Math.round(tileRect.width) : 0
            height: shown ? Math.round(tileRect.height) : 0
            radius: shown ? Math.round(modelData.blurRadius) : 0
        }
    }

    Item {
        id: maskItem
        visible: false
        readonly property bool expanded: dock.reveal
        readonly property bool chrome: dock.usesConnectedFrameChrome
        readonly property bool atEndEdge: dock.config.position === SettingsData.Position.Bottom || dock.config.position === SettingsData.Position.Right
        // Not animationHeadroom: a taller band would take clicks meant for the window behind.
        readonly property real innerReach: borderThickness + restHeadroom
        readonly property real bodyX: dockBackground.x + dockContainer.x + dockMouseArea.x + dockCore.x + dockSlide.x
        readonly property real bodyY: dockBackground.y + dockContainer.y + dockMouseArea.y + dockCore.y + dockSlide.y

        readonly property real bodyMaskX: {
            if (chrome) {
                const baseX = dockCore.x + dockMouseArea.x;
                if (isVertical && atEndEdge)
                    return baseX - (expanded ? restHeadroom + borderThickness + dock.horizontalConnectorExtent : 0);
                return baseX - (expanded ? borderThickness + dock.horizontalConnectorExtent : 0);
            }
            if (!isVertical)
                return dockCore.x + dockMouseArea.x - (expanded ? borderThickness : 0);
            if (!atEndEdge)
                return 0;
            return expanded ? Math.min(bodyX - innerReach, dock.width - 1) : dock.width - 1;
        }
        readonly property real bodyMaskY: {
            if (chrome) {
                const baseY = dockCore.y + dockMouseArea.y;
                if (!isVertical && atEndEdge)
                    return baseY - (expanded ? restHeadroom + borderThickness + dock.verticalConnectorExtent : 0);
                return baseY - (expanded ? borderThickness + dock.verticalConnectorExtent : 0);
            }
            if (isVertical)
                return dockCore.y + dockMouseArea.y - (expanded ? borderThickness : 0);
            if (!atEndEdge)
                return 0;
            return expanded ? Math.min(bodyY - innerReach, dock.height - 1) : dock.height - 1;
        }
        readonly property real bodyMaskWidth: {
            if (dock.hiddenForFullscreen && !expanded)
                return 0;
            if (chrome)
                return dockMouseArea.width + (isVertical && expanded ? restHeadroom : 0) + (expanded ? borderThickness * 2 + dock.horizontalConnectorExtent * 2 : 0);
            if (!isVertical)
                return dockMouseArea.width + (expanded ? borderThickness * 2 : 0);
            if (!expanded)
                return 1;
            return atEndEdge ? dock.width - bodyMaskX : Math.max(bodyX + dockBackground.width + innerReach, 1);
        }
        readonly property real bodyMaskHeight: {
            if (dock.hiddenForFullscreen && !expanded)
                return 0;
            if (chrome)
                return dockMouseArea.height + (!isVertical && expanded ? restHeadroom : 0) + (expanded ? borderThickness * 2 + dock.verticalConnectorExtent * 2 : 0);
            if (isVertical)
                return dockMouseArea.height + (expanded ? borderThickness * 2 : 0);
            if (!expanded)
                return 1;
            return atEndEdge ? dock.height - bodyMaskY : Math.max(bodyY + dockBackground.height + innerReach, 1);
        }

        // The retracted body leaves a 1px sliver; the peek pill is the real touch target,
        // so the input region has to grow to cover it. Keep the band thin: the region
        // swallows clicks that would otherwise reach a window behind the dock.
        readonly property real peekPadLong: Theme.spacingM
        // Both axes need thumb-sized padding: a 3px strip with 4px of slack is not a
        // target a finger can reliably hit when the dock is the only way back.
        readonly property real peekPadShort: Theme.spacingM
        readonly property real peekInputX: Math.max(0, dock.peekX - (dock.isVertical ? peekPadShort : peekPadLong))
        readonly property real peekInputY: Math.max(0, dock.peekY - (dock.isVertical ? peekPadLong : peekPadShort))
        readonly property real peekInputW: Math.min(dock.width, dock.peekX + dock.peekWidth + (dock.isVertical ? peekPadShort : peekPadLong)) - peekInputX
        readonly property real peekInputH: Math.min(dock.height, dock.peekY + dock.peekHeight + (dock.isVertical ? peekPadLong : peekPadShort)) - peekInputY
        readonly property bool unionWithPeek: dock.peekVisible && !expanded && !dock.isBottomDock
        x: unionWithPeek ? Math.min(bodyMaskX, peekInputX) : bodyMaskX
        y: unionWithPeek ? Math.min(bodyMaskY, peekInputY) : bodyMaskY
        width: unionWithPeek ? Math.max(bodyMaskX + bodyMaskWidth, peekInputX + peekInputW) - x : bodyMaskWidth
        height: unionWithPeek ? Math.max(bodyMaskY + bodyMaskHeight, peekInputY + peekInputH) - y : bodyMaskHeight
    }

    readonly property alias inputMaskItem: maskItem

    readonly property var hoveredButton: widgetStrip.hoveredButton
    readonly property real hoveredButtonOffset: dock.hoveredButton?.hoverAnimOffset ?? 0
    onHoveredButtonOffsetChanged: {
        if (dockTooltip.shown && dock.config.magnification)
            showTooltipForHoveredButton();
    }

    DTooltip {
        id: dockTooltip
        targetScreen: dock.screen
        persistent: dock.config.enabled && (dock.hostWindow?.visible ?? false) && !dock.fullscreenOnScreen
    }

    // Repositioned in place: the magnified offset changes every frame, and hiding it first
    // would drop and re-add the tooltip's nodes on each of those frames.
    function showTooltipForHoveredButton() {
        const button = dock.hoveredButton;
        if (dock.editMode || !button || button.showsWindowPreview || !dock.reveal || dock.slideRunning) {
            dockTooltip.hide();
            return;
        }

        const btnW = button.width;
        const btnH = button.height;
        const buttonCenter = button.mapToItem(null, btnW / 2, btnH / 2);
        const tooltipText = button.tooltipText || "";
        if (!tooltipText) {
            dockTooltip.hide();
            return;
        }

        const gap = Theme.spacingS;
        const bgMargin = dockGeometry.bodyEdgeMargin;
        const magnificationScale = dock.config.magnification ? Math.max(1.05, Math.min(2.0, (dock.config.magnificationScale ?? 130) / 100)) : 1.0;
        const magnificationOverhang = ((dock.isVertical ? btnW : btnH) + Math.abs(dock.hoveredButtonOffset)) * (magnificationScale - 1.0);

        if (!dock.isVertical) {
            const isBottom = dock.config.position === SettingsData.Position.Bottom;
            const screenHeight = dock.screen ? dock.screen.height : 0;
            const tooltipX = buttonCenter.x + adjacentLeftBarWidth;
            const tooltipHeight = dockTooltip.tooltipHeight;
            const totalFromEdge = bgMargin + dockBackground.height + dock.borderThickness + gap + magnificationOverhang;
            const screenRelativeY = isBottom ? (screenHeight - totalFromEdge - tooltipHeight) : totalFromEdge;
            dockTooltip.show(tooltipText, tooltipX, screenRelativeY, dock.screen, false, false);
            return;
        }

        const isLeft = dock.config.position === SettingsData.Position.Left;
        const screenWidth = dock.screen ? dock.screen.width : 0;
        const totalFromEdge = bgMargin + dockBackground.width + dock.borderThickness + gap + magnificationOverhang;
        const tooltipX = isLeft ? totalFromEdge : (screenWidth - totalFromEdge);
        const screenRelativeY = buttonCenter.y + adjacentTopBarHeight;
        dockTooltip.show(tooltipText, tooltipX, screenRelativeY, dock.screen, isLeft, !isLeft);
    }

    MouseArea {
        anchors.fill: parent
        enabled: dock.launcherOpen
        visible: dock.launcherOpen
        onClicked: dock.closeLauncher()
    }

    // Edge peek pill: the only touch target of a hidden auto-hide dock. It stays in
    // the input region, so a swipe up/down on it (or a tap) latches the reveal, and
    // the held latch is what lets the finger drag the dock out.
    Rectangle {
        id: peekPill

        x: dock.peekX
        y: dock.peekY
        width: dock.peekWidth
        height: dock.peekHeight
        radius: Math.min(width, height) / 2
        color: Theme.primary
        opacity: ((dock.peekVisible || dock.fullscreenHintVisible || peekArea.pressed) ? (peekArea.pressed ? 1 : (dock.peekVisible ? 0.85 : 0.55)) : 0) * dock.pillGestureOpacity
        visible: opacity > 0 || peekArea.pressed
        z: 20

        transform: [
            Translate {
                x: dock.pillSideOffset
                y: -dock.pillLift
            },
            Scale {
                origin.x: peekPill.width / 2
                origin.y: peekPill.height / 2
                xScale: dock.pillScaleX
                yScale: dock.pillScaleY
            },
            Rotation {
                origin.x: peekPill.width / 2
                origin.y: peekPill.height / 2
                angle: dock.pillSideTilt
            }
        ]

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.reduceMotion ? 0 : Theme.expressiveDurations.expressiveFastEffects
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
            }
        }

        Rectangle {
            id: peekPillGlow

            anchors.fill: parent
            anchors.margins: -(4 + 8 * dock.pillHoldProgress)
            radius: height / 2
            color: Theme.withAlpha(Theme.primary, 0.35)
            opacity: Math.min(1, dock.pillHoldProgress)
            visible: opacity > 0
            z: -1
        }

        Rectangle {
            id: peekPillFill

            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            width: parent.width * (0.25 + 0.75 * dock.pillHoldProgress)
            height: parent.height
            radius: height / 2
            color: Theme.withAlpha(Theme.onPrimary, 0.55)
            opacity: dock.pillHoldProgress
            visible: opacity > 0
        }

        MouseArea {
            id: peekArea

            anchors.fill: parent
            // Bottom dock touch gestures are owned directly by niri so there is no
            // grab conflict with Overview swipe-up, pill L/R switching, or long-press reveal.
            enabled: !dock.isBottomDock
            // A thumb is much wider than the 3px strip: widen the hit area as far as the
            // input mask goes so the one touch target of a hidden dock is actually usable.
            anchors.margins: -Theme.spacingM
            acceptedButtons: Qt.LeftButton
            preventStealing: true

            property real pressY: 0
            property real pressX: 0
            property real pressTime: 0

            // Press starts the finger-following pull; the dock is laid out at full size and
            // translated down by the remaining distance, so it slides out exactly as far as
            // the finger has travelled.
            onPressed: mouse => {
                pressY = mouse.y;
                pressX = mouse.x;
                pressTime = Date.now();
                dock.beginPeekPull();
            }
            onPositionChanged: mouse => {
                if (!dock.peekPulling)
                    return;
                const travel = dock.isVertical ? pressX - mouse.x : pressY - mouse.y;
                dock.peekPullProgress = Math.max(0, Math.min(1, travel / Math.max(1, dock.peekPullDistance)));
            }
            onReleased: dock.finishPeekPull(dock.peekPullProgress, Date.now() - pressTime)
            onCanceled: dock.finishPeekPull(dock.peekPullProgress, Date.now() - pressTime)
        }
    }

    Rectangle {
        id: editScrim
        anchors.fill: parent
        color: Theme.withAlpha(Theme.backdropColor, Theme.scrimAlpha)
        opacity: dock.editMode ? 1 : 0
        visible: opacity > 0

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.expressiveDurations.expressiveFastEffects
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
            }
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onClicked: dock.editMode = false
        }
    }

    Item {
        id: dockCore
        anchors.fill: parent
        x: isVertical && dock.config.position === SettingsData.Position.Right ? animationHeadroom : 0
        y: !isVertical && dock.config.position === SettingsData.Position.Bottom ? animationHeadroom : 0

        MouseArea {
            id: dockMouseArea

            HoverHandler {
                id: bodyPointerHover
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            }
            readonly property bool pointerHovered: bodyPointerHover.hovered && !widgetStrip.applicationStrip?.touchOwner

            onContainsMouseChanged: {
                // Touch-synthesized hover must not pin the dock; pointerHovered gates that.
                if (containsMouse && dock.pointerHovered) {
                    dock.revealSticky = true;
                    revealHold.stop();
                } else {
                    if (dock.autoHide && !dock.contextMenuOpen && !dock.touchReveal) {
                        revealHold.restart();
                    }
                }
            }
            property var currentScreen: modelData ? modelData : dock.screen
            property real screenWidth: currentScreen ? currentScreen.width : 1920
            property real screenHeight: currentScreen ? currentScreen.height : 1080
            property real maxDockWidth: screenWidth * 0.98
            property real maxDockHeight: screenHeight * 0.98

            height: {
                if (dock.isVertical) {
                    const h = dockBackground.height;
                    return Math.min(h + dock.hoverPad * 2, dock.availablePrimary + dock.notchRadius * 2);
                }
                return dock.reveal ? Theme.px(dockGeometry.motionThickness, _dpr) : 1;
            }
            width: {
                if (dock.isVertical) {
                    return dock.reveal ? Theme.px(dockGeometry.motionThickness, _dpr) : 1;
                }
                const w = dockBackground.width;
                return Math.min(w + dock.hoverPad * 2, dock.availablePrimary + dock.notchRadius * 2);
            }
            x: !dock.isVertical ? Math.round((parent.width - width + dock.primaryStartInset - dock.primaryEndInset) / 2) : (dock.config.position === SettingsData.Position.Right ? parent.width - width : 0)
            y: dock.isVertical ? Math.round((parent.height - height + dock.primaryStartInset - dock.primaryEndInset) / 2) : (dock.config.position === SettingsData.Position.Bottom ? parent.height - height : 0)
            hoverEnabled: true
            acceptedButtons: dock.config.editOnRightClick && !dock.dockLauncherExpanded ? Qt.RightButton : Qt.NoButton
            // Qt can synthesize a click on an unclaimed touch even with NoButton.
            onClicked: mouse => {
                if (dock.config.editOnRightClick && !dock.dockLauncherExpanded && mouse.button === Qt.RightButton && mouse.source === Qt.MouseEventNotSynthesized)
                    dock.editMode = !dock.editMode;
            }

            Behavior on height {
                enabled: !dock._switchingPosition && !dock.isVertical && !dock.dockLauncherExpanded
                NumberAnimation {
                    duration: Theme.expressiveDurations.expressiveDefaultSpatial
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.expressiveCurves.expressiveDefaultSpatial
                }
            }

            Behavior on width {
                enabled: !dock._switchingPosition && dock.isVertical && !dock.dockLauncherExpanded
                NumberAnimation {
                    duration: Theme.expressiveDurations.expressiveDefaultSpatial
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Theme.expressiveCurves.expressiveDefaultSpatial
                }
            }

            onXChanged: dockChromeSync.schedule()
            onYChanged: dockChromeSync.schedule()

            Item {
                id: dockContainer
                anchors.fill: parent
                clip: false
                opacity: !dock.startupRevealDone ? 0 : (dock._launcherMorphActive ? FluidGeometry.compactOpacity(dock._launcherMorphProgress) : 1)

                transform: Translate {
                    id: dockSlide

                    readonly property real targetX: {
                        if (!dock.isVertical)
                            return 0;
                        if (dock.reveal)
                            return 0;
                        if (dock.usesConnectedFrameChrome) {
                            const retractDist = dockBackground.width + dock.config.spacing + 10;
                            return dock.config.position === SettingsData.Position.Right ? retractDist : -retractDist;
                        }
                        const hideDistance = dockGeometry.motionThickness + 10;
                        if (dock.config.position === SettingsData.Position.Right) {
                            return hideDistance;
                        } else {
                            return -hideDistance;
                        }
                    }
                    readonly property real targetY: {
                        if (dock.isVertical)
                            return 0;
                        if (dock.reveal)
                            return 0;
                        if (dock.usesConnectedFrameChrome) {
                            const retractDist = dockBackground.height + dock.config.spacing + 10;
                            return dock.config.position === SettingsData.Position.Bottom ? retractDist : -retractDist;
                        }
                        const hideDistance = dockGeometry.motionThickness + 10;
                        if (dock.config.position === SettingsData.Position.Bottom) {
                            return hideDistance;
                        } else {
                            return -hideDistance;
                        }
                    }

                    // A notch has no margin to hide the spring's overshoot in, so it never passes its edge.
                    function edgeBound(value) {
                        if (!dock.notch)
                            return value;
                        return dock.atFarEdge ? Math.max(0, value) : Math.min(0, value);
                    }

                    x: dock.isVertical ? edgeBound(slideXSpring.value + dock.peekPullOffset) : 0
                    y: !dock.isVertical ? edgeBound(slideYSpring.value + dock.peekPullOffset) : 0

                    // Snap on target change rather than onOverviewRevealChanged so dock.reveal has already updated target to 0.
                    function applySlideTarget(spring, target) {
                        if (dock.reveal && dock._overviewSnapPending && dock.usesConnectedFrameChrome) {
                            dock._overviewSnapPending = false;
                            spring.snapTo(target);
                            dock._syncDockChromeState();
                        } else {
                            spring.retarget(target);
                        }
                    }

                    onTargetXChanged: applySlideTarget(slideXSpring, targetX)
                    onTargetYChanged: applySlideTarget(slideYSpring, targetY)

                    onXChanged: dock._syncDockSlide()
                    onYChanged: dock._syncDockSlide()
                }

                Item {
                    id: dockBackground
                    objectName: "dockBackground"
                    visible: dock.hasApps
                    // Magnification expansion bypasses the spring so icons and background stay in sync
                    readonly property real alongLength: (dock.isVertical ? surfaceMotion.currentHeight : surfaceMotion.currentWidth) + (dock.dockLauncherExpanded ? 0 : widgetStrip.totalMagnificationExpansion)
                    // Keep both ends on device pixels so non-notch docks do not shift on the final settle frame.
                    readonly property real alongSize: Theme.snap(alongLength, dock.screenScale)
                    // Derive the centred edge from dockCore once so mouseArea + background never suffer double rounding or parent/child lag.
                    readonly property real alongCentre: ((dock.isVertical ? dockCore.height : dockCore.width) - alongSize + dock.primaryStartInset - dock.primaryEndInset) / 2
                    readonly property real alongOrigin: dock.isVertical ? dockMouseArea.y : dockMouseArea.x
                    readonly property real alongStart: Theme.snap(alongCentre, dock.screenScale) - alongOrigin
                    x: !dock.isVertical ? alongStart : (dock.config.position === SettingsData.Position.Right ? parent.width - width - dockGeometry.bodyEdgeMargin : dockGeometry.bodyEdgeMargin)
                    y: dock.isVertical ? alongStart : (dock.config.position === SettingsData.Position.Bottom ? parent.height - height - dockGeometry.bodyEdgeMargin : dockGeometry.bodyEdgeMargin)

                    readonly property real targetPrimary: dock.config.mode === "taskbar" ? dock.availablePrimary : Math.min(widgetStrip.restLength + dock.config.spacing * 2, dock.availablePrimary)
                    readonly property real closingPrimary: dock._launcherClosing && dock._launcherSavedPrimary > 0 ? dock._launcherSavedPrimary : targetPrimary
                    readonly property real targetWidth: dock.launcherOpen ? dock._launcherTargetWidth : (dock.isVertical ? dock.effectiveBarThickness + dock.expansionExtent : closingPrimary)
                    readonly property real targetHeight: dock.launcherOpen ? dock._launcherTargetHeight : (dock.isVertical ? closingPrimary : dock.effectiveBarThickness + dock.expansionExtent)
                    implicitWidth: dock.isVertical ? surfaceMotion.currentWidth : alongSize
                    implicitHeight: dock.isVertical ? alongSize : surfaceMotion.currentHeight
                    width: implicitWidth
                    height: implicitHeight

                    clip: false

                    MorphSurface {
                        motion: surfaceMotion
                        anchors.fill: parent
                        visible: !usesConnectedFrameChrome && (!FrameTransitionState.effectiveConnectedFrameModeActive || dock.reveal || dock.slideRunning)
                        color: dock.surfaceColor
                    }

                    Loader {
                        anchors.fill: parent
                        active: dock.notch
                        sourceComponent: Item {
                            id: notchJoin
                            readonly property real crossX: dock.atFarEdge ? width - dock.notchRadius : 0
                            readonly property real crossY: dock.atFarEdge ? height - dock.notchRadius : 0

                            GothCorner {
                                radius: dock.notchRadius
                                color: dock.surfaceColor
                                corner: dock.isVertical ? (dock.atFarEdge ? "topLeft" : "topRight") : (dock.atFarEdge ? "topLeft" : "bottomLeft")
                                x: dock.isVertical ? notchJoin.crossX : -width
                                y: dock.isVertical ? -height : notchJoin.crossY
                            }

                            GothCorner {
                                radius: dock.notchRadius
                                color: dock.surfaceColor
                                corner: dock.isVertical ? (dock.atFarEdge ? "bottomLeft" : "bottomRight") : (dock.atFarEdge ? "topRight" : "bottomRight")
                                x: dock.isVertical ? notchJoin.crossX : notchJoin.width
                                y: dock.isVertical ? notchJoin.height : notchJoin.crossY
                            }
                        }
                    }

                    onXChanged: dockChromeSync.schedule()
                    onYChanged: dockChromeSync.schedule()
                    onWidthChanged: dockChromeSync.schedule()
                    onHeightChanged: dockChromeSync.schedule()
                }

                Rectangle {
                    readonly property real borderThickness: Math.max(1, dock.borderThickness)
                    x: dockBackground.x - borderThickness
                    y: dockBackground.y - borderThickness
                    width: dockBackground.width + borderThickness * 2
                    height: dockBackground.height + borderThickness * 2
                    visible: dock.config.borderEnabled && dock.hasApps && !dock.edgeAttached
                    radius: dock.surfaceRadius + borderThickness
                    color: "transparent"
                    border.width: borderThickness
                    border.color: {
                        const opacity = dock.config.borderOpacity;
                        switch (dock.config.borderColor) {
                        case "secondary":
                            return Theme.withAlpha(Theme.secondary, opacity);
                        case "primary":
                            return Theme.withAlpha(Theme.primary, opacity);
                        default:
                            return Theme.withAlpha(Theme.surfaceText, opacity);
                        }
                    }
                }

                SurfaceStrip {
                    id: widgetStrip
                    spacing: dock.config.itemSpacing ?? Theme.spacingS
                    x: dockBackground.x + (dock.isVertical && dock.config.position === SettingsData.Position.Right ? dock.expansionExtent : 0) + dock.config.spacing
                    y: dockBackground.y + (!dock.isVertical && dock.config.position === SettingsData.Position.Bottom ? dock.expansionExtent : 0) + dock.config.spacing
                    width: dock.isVertical ? dock.widgetThickness : Math.max(0, dockBackground.width - dock.config.spacing * 2)
                    height: dock.isVertical ? Math.max(0, dockBackground.height - dock.config.spacing * 2) : dock.widgetThickness
                    surfaceContext: widgetContext
                    components: widgetFactory.componentMap
                    applicationStrip: appProvider.item?.stripItem ?? null
                    model: DockConfig.surfaceItems(dock.config.widgets, (applicationStrip?.items ?? []).map(item => applicationStrip.overflowExpanded ? Object.assign({}, item, {
                            isInOverflow: false
                        }) : item), dock.config.order)
                    // Allocation must use the base dock length, never the
                    // magnification-expanded width (that fed scales back into
                    // themselves through availableSize).
                    availableSize: Math.max(0, (dock.isVertical ? dockBackground.targetHeight : dockBackground.targetWidth) - dock.config.spacing * 2)
                    expansionLimit: Math.max(0, dock.availablePrimary - widgetStrip.restLength - dock.config.spacing * 2)
                    fillAvailable: dock.config.mode === "taskbar"
                    centerUnits: fillAvailable ? DockConfig.centerGroup(DockConfig.unitList(dock.config.widgets, DockConfig.pinUnits(applicationStrip?.items ?? []), dock.config.order), dock.config.widgets) : []
                    align: dock.config.mode === "taskbar" ? dock.config.taskbarAlign : "start"
                    opacity: dock.dockLauncherExpanded ? FluidGeometry.compactOpacity(dock._dockLauncherProgress) : 1
                    visible: opacity > 0.001
                    enabled: !dock.launcherOpen
                    onReorderRequested: (from, to) => dock.reorderUnits(from, to)
                    onRemoveRequested: instanceId => dock.removeWidget(instanceId)
                }

                Loader {
                    id: launcherLoader
                    active: dock.dockLauncherExpanded
                    x: dockBackground.x
                    y: dockBackground.y
                    width: dockBackground.width
                    height: dockBackground.height
                    opacity: FluidGeometry.expandedOpacity(dock._dockLauncherProgress)
                    visible: dock.dockLauncherExpanded && opacity > 0.001
                    clip: true

                    sourceComponent: EmbeddedLauncherFace {
                        id: dockLauncherFace

                        readonly property bool launcherOpenState: dock.launcherOpen
                        property bool _sessionOpenedForCurrentState: false

                        launcherController: dockLauncherController
                        effectiveScreen: dock.screen
                        screenWidth: dock.screen?.width ?? 1920
                        screenHeight: dock.screen?.height ?? 1080
                        alignedX: dock.surfaceBounds.x
                        alignedY: dock.surfaceBounds.y
                        hostOpen: dock.launcherOpen
                        hostClosing: dock._launcherClosing
                        maxHeight: dock._launcherTargetHeight

                        function openSession(force) {
                            if (!force && _sessionOpenedForCurrentState)
                                return;
                            _sessionOpenedForCurrentState = true;
                            const pendingQuery = dock._launcherPendingQuery;
                            const pendingMode = dock._launcherPendingMode;
                            dock._launcherPendingQuery = "";
                            dock._launcherPendingMode = "";
                            initializeSession(pendingQuery, pendingMode);
                        }

                        Controller {
                            id: dockLauncherController

                            active: dock.launcherOpen
                            retainResultsOnClose: !SettingsData.dankLauncherV2UnloadOnClose
                        }

                        onCloseRequested: dock.closeLauncher()
                        onLauncherOpenStateChanged: {
                            if (launcherOpenState) {
                                openSession(false);
                                return;
                            }
                            _sessionOpenedForCurrentState = false;
                        }

                        Component.onCompleted: {
                            if (dock.launcherOpen)
                                openSession(false);
                        }
                    }
                }
                Loader {
                    id: expansion
                    active: dock.expansionOwner !== null
                    sourceComponent: dock.expansionOwner?.attachedContent ?? null
                    x: dockBackground.x + (dock.isVertical && dock.config.position === SettingsData.Position.Left ? dock.effectiveBarThickness : 0)
                    y: dockBackground.y + (!dock.isVertical && dock.config.position === SettingsData.Position.Top ? dock.effectiveBarThickness : 0)
                    width: dock.isVertical ? dock.expansionExtent : dockBackground.width
                    height: dock.isVertical ? dockBackground.height : dock.expansionExtent
                    clip: true
                }
            }
        }
    }

    // Follow the scrim's fade without binding the loader to its own item.
    Loader {
        id: editChromeLoader

        property bool chromeVisible: false

        active: dock.editMode || chromeVisible
        sourceComponent: DockEditChrome {
            readonly property real edgeInset: dockGeometry.surfaceThickness + Theme.spacingL
            title: dock.config.name
            canAdd: dock.addableWidgets.length > 0
            x: Math.round(dock.isVertical ? (dock.config.position === SettingsData.Position.Left ? edgeInset : dock.width - width - edgeInset) : (dock.width - width) / 2)
            y: Math.round(dock.isVertical ? (dock.height - height) / 2 : (dock.config.position === SettingsData.Position.Top ? edgeInset : dock.height - height - edgeInset))
            opacity: shown ? 1 : 0
            visible: opacity > 0
            onVisibleChanged: editChromeLoader.chromeVisible = visible
            onAddRequested: dock.widgetLibraryOpen = true
            onSettingsRequested: dock.openWidgetSettings()
            onFinished: dock.editMode = false
        }
    }

    readonly property var addableWidgets: {
        if (!dock.editMode)
            return [];
        const hasApps = dock.config.widgets.some(item => item.widgetId === "appsDock");
        const plugins = PluginService.getAllPluginVariants().filter(variant => variant.loaded).map(variant => ({
                    id: variant.fullId,
                    text: variant.name,
                    icon: variant.icon
                }));
        return BarWidgetCatalog.widgets.concat(plugins).filter(widget => !widget.barOnly && (widget.id !== "appsDock" || !hasApps));
    }

    MouseArea {
        anchors.fill: parent
        visible: dock.widgetLibraryOpen
        acceptedButtons: Qt.AllButtons
        onClicked: dock.closeWidgetLibrary()
    }

    Loader {
        anchors.centerIn: parent
        active: dock.widgetLibraryOpen
        Component.onCompleted: setSource("DockWidgetLibrary.qml", {
            dock: dock
        })
    }
}
