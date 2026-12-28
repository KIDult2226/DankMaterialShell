pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import qs.Common
import qs.Modals.DLauncherV2.Components
import qs.Services
import qs.Widgets
import "../../Common/CompositorAnimations.js" as CompositorAnimations
import "../../Common/FluidGeometry.js" as FluidGeometry
import "LauncherOrigin.js" as LauncherOrigin

Item {
    id: root
    property bool connected: true
    property bool spotlight: false
    readonly property bool isFloatingWindowSurface: connected ? !connectedSurfaceOverride : !frameConnected
    readonly property var log: Log.scoped("DLauncherV2ModalHost")

    property bool _fluidMotionActive: false
    property var _dockMorphSnapshot: null
    readonly property bool _dockMorphActive: _dockMorphSnapshot !== null && frameOwnsConnectedChrome && _dockBlocksEmergence
    readonly property bool connectedFluidMotion: _fluidMotionActive && frameOwnsConnectedChrome
    readonly property rect fluidTarget: Qt.rect(0, 0, alignedWidth, contentSurfaceHeight)
    readonly property string fluidSide: frameOwnsConnectedChrome ? resolvedConnectedBarSide : ""
    readonly property rect fluidCollapsedRect: {
        if (!_fluidMotionActive)
            return fluidTarget;
        // A dock click grows out of the button: the same rect morph a window
        // open uses, just from the icon instead of the bar edge.
        if (dockOriginActive) {
            const size = Math.max(1, Math.min(Math.round(_dockOrigin.size || Theme.iconSize), Math.min(fluidTarget.width, fluidTarget.height)));
            return Qt.rect(Math.round(dockPointX - size / 2), Math.round(dockPointY - size / 2), size, size);
        }
        return FluidGeometry.collapsed(fluidTarget, fluidSide, fluidSide === "left" || fluidSide === "right" ? fluidTarget.height / 2 : fluidTarget.width / 2, Theme.barHeight);
    }
    readonly property rect fluidBody: {
        if (!_fluidMotionActive || connectedFluidMotion)
            return fluidTarget;
        const rect = FluidGeometry.interpolate(fluidCollapsedRect, fluidTarget, morph.value);
        // The dock lies outside the final panel. Only bound the spring's
        // overshoot, not the trip between the button and the panel.
        if (dockOriginActive && morph.value <= 1)
            return rect;
        return FluidGeometry.limitOvershoot(rect, fluidTarget, Theme.fluidOvershootLimit);
    }

    readonly property Item contentContainer: surfaceChrome.item?.contentContainer ?? null
    readonly property rect fluidTravelTarget: Qt.rect(0, 0, alignedWidth, contentSurfaceHeight)
    readonly property rect _dockMorphLocalRect: _dockMorphSnapshot ? Qt.rect(_dockMorphSnapshot.x - _connectedChromeX, _dockMorphSnapshot.y - _connectedChromeY, _dockMorphSnapshot.width, _dockMorphSnapshot.height) : fluidTarget
    readonly property rect fluidTravelCollapsedRect: _dockMorphActive ? _dockMorphLocalRect : Qt.rect(contentContainer?.collapsedMotionX ?? 0, contentContainer?.collapsedMotionY ?? 0, alignedWidth, contentSurfaceHeight)
    readonly property real connectedFluidX: connectedFluidMotion && !_dockMorphActive ? fluidMotion.value.x : 0
    readonly property real connectedFluidY: connectedFluidMotion && !_dockMorphActive ? fluidMotion.value.y : 0

    readonly property real _dockMorphProgress: {
        if (!_dockMorphActive)
            return 1;
        const dw = fluidTarget.width - _dockMorphLocalRect.width;
        const dh = fluidTarget.height - _dockMorphLocalRect.height;
        const span = Math.abs(dw) >= Math.abs(dh) ? dw : dh;
        if (Math.abs(span) < 1)
            return 1;
        const cur = Math.abs(dw) >= Math.abs(dh) ? (fluidMotion.value.width - _dockMorphLocalRect.width) : (fluidMotion.value.height - _dockMorphLocalRect.height);
        return Math.max(0, Math.min(1, cur / span));
    }

    readonly property real _dockMorphRadius: {
        if (!_dockMorphActive)
            return -1;
        const fromR = _dockMorphSnapshot.radius >= 0 ? _dockMorphSnapshot.radius : Theme.connectedSurfaceRadius;
        return fromR + (Theme.connectedSurfaceRadius - fromR) * _dockMorphProgress;
    }

    function _captureSameEdgeDock() {
        if (SettingsData.launcherStyle !== "dock" || !frameOwnsConnectedChrome || !resolvedConnectedBarSide || !_dockOccupiesSide(resolvedConnectedBarSide)) {
            _dockMorphSnapshot = null;
            return;
        }
        const screenName = _currentScreenName();
        if (!screenName) {
            _dockMorphSnapshot = null;
            return;
        }
        const list = ConnectedModeState.surfaceDescriptorsOfKind(screenName, "dock");
        const dock = list.find(d => d && d.visible && d.phase === "open" && d.barSide === resolvedConnectedBarSide && d.bodyRect && d.bodyRect.width > 0 && d.bodyRect.height > 0);
        if (!dock) {
            _dockMorphSnapshot = null;
            return;
        }
        const rect = dock.bodyRect;
        const off = dock.animationOffset;
        _dockMorphSnapshot = {
            "ownerId": dock.ownerId || "",
            "x": rect.x + (off?.x ?? 0),
            "y": rect.y + (off?.y ?? 0),
            "width": rect.width,
            "height": rect.height,
            "radius": dock.surfaceRadius
        };
    }

    function _activeModalBodyGeometry() {
        const activeBody = root._dockMorphActive ? fluidMotion.value : fluidBody;
        return {
            "x": _connectedChromeX + activeBody.x,
            "y": _connectedChromeY + activeBody.y,
            "width": Math.max(0, activeBody.width),
            "height": Math.max(0, activeBody.height),
            "surfaceRadius": root._dockMorphActive ? root._dockMorphRadius : -1
        };
    }

    on_DockBlocksEmergenceChanged: {
        if (!_dockBlocksEmergence && !isClosing)
            _dockMorphSnapshot = null;
    }

    RectSpringMotion {
        id: fluidMotion
        enabled: root.connectedFluidMotion && root.animationsEnabled && contentWindow.visible
        reducedMotion: root.launcherAnimationDuration <= 0 || Theme.reduceMotion
        positionEpsilon: 0.25 / root.dpr
        velocityEpsilon: positionEpsilon * damping / Math.max(0.001, 2 * mass)
        stiffness: Theme.springPreset("defaultSpatial").stiffness
        damping: Theme.springPreset("defaultSpatial").damping
        onValueChanged: {
            if (root._dockMorphActive)
                root._syncModalBody();
        }
        onRunningChanged: root._finishFluidClose()
    }

    SpringMotion {
        id: morph
        enabled: root.spotlight ? root._fluidMotionActive : (root.animationsEnabled && !root.connectedFluidMotion)
        reducedMotion: root.launcherAnimationDuration <= 0
        positionEpsilon: {
            const span = root.dpr * root._morphTravelPx;
            return span > 0 && span < Infinity ? Math.max(0.001, 0.25 / span) : 0.001;
        }
        velocityEpsilon: positionEpsilon * damping / Math.max(0.001, 2 * mass)
        stiffness: root._morphSpringParams.stiffness
        damping: root._morphSpringParams.damping

        Component.onCompleted: snapTo(0)
    }

    property var modalHandle: root
    property bool triggerUsesOverlayLayer: false

    visible: false

    property bool spotlightOpen: false
    readonly property bool shouldBeVisible: spotlightOpen
    readonly property string layerNamespace: spotlight ? "dms:spotlight" : "dms:launcher"
    property bool keyboardActive: false
    property bool contentVisible: false
    // SurfaceFrameGate listens to the backing QQuickWindow, not PanelWindow.
    readonly property bool floatingMotionVisible: contentVisible && frameGate.ready && (!dockOriginActive || launcherContentLoader.item !== null)
    readonly property bool launcherMotionVisible: frameOwnsConnectedChrome ? _motionActive : (Theme.isDirectionalEffect ? spotlightOpen : _motionActive)
    property var spotlightContent: launcherContentLoader.item
    property bool openedFromOverview: false
    property bool isClosing: false
    property bool _pendingInitialize: false
    property string _pendingQuery: ""
    property string _pendingMode: ""
    readonly property bool unloadContentOnClose: !spotlight && SettingsData.dankLauncherV2UnloadOnClose

    property bool animationsEnabled: true
    property bool _motionActive: false
    property bool _renderActive: connected ? ((Theme.isDirectionalEffect && !Theme.isConnectedEffect) || launcherMotionVisible) : contentVisible
    property real _frozenMotionX: 0
    property real _frozenMotionY: 0
    // The dock button this open must grow out of, in screen-local coordinates.
    // Frozen for the whole open/close pair; a keyboard or bar launch leaves it
    // null and keeps the old animation.
    property var _dockOrigin: null
    // Screen for this open/close pair. Resolved from the trigger origin (dock,
    // bar action, edge hover) so the launcher opens on the clicked display
    // instead of following keyboard focus. Keyboard/IPC opens leave it to the
    // focused output. Cleared when the close animation finishes.
    property var _openTargetScreen: null
    readonly property bool dockOriginActive: !!_dockOrigin && !connected && !connectedFluidMotion && !frameOwnsConnectedChrome && !Theme.reduceMotion
    readonly property real dockPointX: _dockOrigin ? _dockOrigin.x - _ccX : 0
    readonly property real dockPointY: _dockOrigin ? _dockOrigin.y - _ccY : 0

    // A dock launch folds the sheet through the same funnel niri uses for a
    // window opening at the icon: morph 1 is the icon end, 0 the settled panel.
    property real genieProgress: 0
    property bool genieOpening: false
    readonly property bool genieMotionEnabled: !Theme.motionOff && !Theme.reduceMotion && !SettingsData.reduceMotion
    readonly property int genieDurationMs: {
        if (!genieMotionEnabled)
            return 0;
        const motion = CompositorAnimations.effective("niri", SettingsData.compositorAnimationPreset, SettingsData.compositorAnimationOverrides).open;
        return Math.max(1, Math.round((motion?.duration ?? 150) * CompositorAnimations.slowdownOf(SettingsData)));
    }
    readonly property bool dockGenieWanted: dockOriginActive && genieDurationMs > 0
    readonly property bool dockGenieActive: dockGenieWanted && (genieOpening || isClosing) && contentWindow.visible && (surfaceChrome.item?.sheetItem ?? null) !== null
    readonly property bool dockBodyScaled: dockOriginActive && !dockGenieWanted
    readonly property real genieMorph: Math.max(0, Math.min(1, 1 - genieProgress))
    readonly property real genieIconSize: Math.max(8, _dockOrigin?.size || Theme.iconSize)
    readonly property rect geniePanelRect: Qt.rect(alignedX, alignedY, alignedWidth, alignedHeight)
    readonly property rect genieIconRect: _dockOrigin ? Qt.rect(_dockOrigin.x - genieIconSize / 2, _dockOrigin.y - genieIconSize / 2, genieIconSize, genieIconSize) : geniePanelRect
    readonly property rect genieBodyRect: {
        const p = geniePanelRect;
        const i = genieIconRect;
        const x = Math.min(p.x, i.x);
        const y = Math.min(p.y, i.y);
        return Qt.rect(x, y, Math.max(p.x + p.width, i.x + i.width) - x, Math.max(p.y + p.height, i.y + i.height) - y);
    }
    // The face the icon is displaced along, exactly like niri's launch_face.
    readonly property int genieFace: {
        const p = geniePanelRect;
        const i = genieIconRect;
        const cx = i.x + i.width / 2;
        const cy = i.y + i.height / 2;
        const bottom = cy - (p.y + p.height);
        const top = p.y - cy;
        const left = p.x - cx;
        const right = cx - (p.x + p.width);
        if (Math.max(bottom, top) >= Math.max(left, right))
            return bottom >= top ? 0 : 3;
        return left >= right ? 1 : 2;
    }

    TransientSurfaceTracker {
        id: transientSurfaces
    }

    readonly property bool useHyprlandFocusGrab: CompositorService.useHyprlandFocusGrab
    readonly property var effectiveScreen: contentWindow.screen
    readonly property real screenWidth: effectiveScreen?.width ?? Theme.mediumBreakpoint * 2
    readonly property real screenHeight: effectiveScreen?.height ?? Theme.mediumBreakpoint
    readonly property real dpr: effectiveScreen ? CompositorService.getScreenScale(effectiveScreen) : 1
    readonly property bool useBackgroundDarken: !connected && !FrameTransitionState.effectiveFrameEnabled && SettingsData.modalDarkenBackground
    readonly property bool usesOverlayLayer: useBackgroundDarken || SettingsData.launcherUseOverlayLayer || triggerUsesOverlayLayer
    readonly property var effectiveLauncherLayer: LayerShell.fromEnv("DMS_MODAL_LAYER", root.usesOverlayLayer ? WlrLayer.Overlay : WlrLayer.Top, {
        "allow": ["top", "overlay"],
        "invalidLayer": WlrLayer.Top,
        "label": "modals",
        "error": true
    })

    readonly property bool _dmenuActive: spotlightContent?.controller?.searchMode === "dmenu"
    readonly property string _dmenuSizeOverride: _dmenuActive ? (spotlightContent.controller.dmenuSize || "") : ""

    readonly property int baseWidth: LauncherMetrics.sizeWidth(_dmenuSizeOverride || SettingsData.dankLauncherV2Size)
    readonly property int baseHeight: LauncherMetrics.sizeHeight(_dmenuSizeOverride || SettingsData.dankLauncherV2Size, paintedBorderWidth, !_dmenuActive && LauncherMetrics.footerShown(SettingsData.dankLauncherV2Size))
    readonly property real _contentImplicitH: launcherContentLoader.item?.implicitHeight ?? LauncherMetrics.pillHeight
    readonly property int modalWidth: Math.min(spotlight ? (_dmenuSizeOverride ? LauncherMetrics.sizeWidth(_dmenuSizeOverride) : LauncherMetrics.spotlightWidth) : baseWidth, screenWidth - LauncherMetrics.screenMargin)
    readonly property int modalHeight: spotlight ? _contentImplicitH : Math.min(baseHeight, screenHeight - LauncherMetrics.screenMargin)

    readonly property string preferredConnectedBarSide: SettingsData.launcherEmergeSide(effectiveScreen)

    readonly property bool frameConnectedMode: connected && FrameTransitionState.effectiveFrameEnabled && Theme.isConnectedEffect && !!effectiveScreen && SettingsData.isScreenInPreferences(effectiveScreen, SettingsData.frameScreenPreferences)
    readonly property bool frameConnected: CompositorService.usesConnectedFrameChromeForScreen(effectiveScreen)

    readonly property string resolvedConnectedBarSide: frameConnectedMode ? preferredConnectedBarSide : ""

    property bool _overStackedModal: false
    readonly property bool frameOwnsConnectedChrome: frameConnectedMode && resolvedConnectedBarSide !== "" && !_overStackedModal && effectiveLauncherLayer === WlrLayer.Top && CompositorService.canShareConnectedFrameChromeForScreen(effectiveScreen)
    readonly property bool launcherArcExtenderActive: frameOwnsConnectedChrome && SettingsData.frameLauncherArcExtender && (resolvedConnectedBarSide === "top" || resolvedConnectedBarSide === "bottom")

    function _dockOccupiesSide(side) {
        return SettingsData.dockOccupiesSide(root.effectiveScreen, side);
    }

    readonly property bool _dockBlocksEmergence: frameOwnsConnectedChrome && _dockOccupiesSide(resolvedConnectedBarSide)

    function _frameEdgeInset(side) {
        if (!effectiveScreen || !frameConnected)
            return 0;
        return SettingsData.frameEdgeInsetForSide(effectiveScreen, side);
    }

    readonly property var _connectedModalPos: {
        const fallback = {
            "x": (screenWidth - modalWidth) / 2,
            "y": (screenHeight - modalHeight) / 2
        };
        switch (resolvedConnectedBarSide) {
        case "top":
        case "bottom":
            {
                const insetL = SettingsData.frameEdgeInsetForSide(effectiveScreen, "left");
                const insetR = SettingsData.frameEdgeInsetForSide(effectiveScreen, "right");
                const insetT = SettingsData.frameEdgeInsetForSide(effectiveScreen, "top");
                const insetB = SettingsData.frameEdgeInsetForSide(effectiveScreen, "bottom");
                const usable = Math.max(0, screenWidth - insetL - insetR);
                const usableH = Math.max(0, screenHeight - insetT - insetB);
                return {
                    "x": insetL + Math.max(0, (usable - modalWidth) / 2),
                    "y": launcherArcExtenderActive ? insetT + Math.max(0, (usableH - modalHeight) / 2) : (resolvedConnectedBarSide === "top" ? insetT : screenHeight - modalHeight - insetB)
                };
            }
        case "left":
        case "right":
            {
                const insetT = SettingsData.frameEdgeInsetForSide(effectiveScreen, "top");
                const insetB = SettingsData.frameEdgeInsetForSide(effectiveScreen, "bottom");
                const usable = Math.max(0, screenHeight - insetT - insetB);
                return {
                    "x": resolvedConnectedBarSide === "left" ? SettingsData.frameEdgeInsetForSide(effectiveScreen, "left") : screenWidth - modalWidth - SettingsData.frameEdgeInsetForSide(effectiveScreen, "right"),
                    "y": insetT + Math.max(0, (usable - modalHeight) / 2)
                };
            }
        }
        return fallback;
    }

    readonly property real modalX: {
        if (frameOwnsConnectedChrome)
            return _connectedModalPos.x;
        if (!spotlight)
            return (screenWidth - modalWidth) / 2;
        const insetL = _frameEdgeInset("left");
        const insetR = _frameEdgeInset("right");
        const usable = Math.max(0, screenWidth - insetL - insetR);
        return insetL + Math.max(0, (usable - modalWidth) / 2);
    }
    readonly property real modalY: {
        if (frameOwnsConnectedChrome)
            return _connectedModalPos.y;
        if (!spotlight)
            return (screenHeight - modalHeight) / 2;
        return LauncherMetrics.spotlightY(screenHeight, _frameEdgeInset("top"), _frameEdgeInset("bottom"));
    }

    readonly property bool connectedSurfaceOverride: frameOwnsConnectedChrome
    readonly property int launcherAnimationDuration: frameOwnsConnectedChrome ? Theme.popoutAnimationDuration : Theme.modalAnimationDuration
    readonly property var launcherAnimationCurve: frameOwnsConnectedChrome ? Theme.expressiveCurves.expressiveEffects : Theme.expressiveCurves.expressiveFastEffects
    readonly property bool _standardMotion: !connected && !Theme.isDirectionalEffect && !Theme.isDepthEffect && !_fluidMotionActive
    readonly property var _morphSpringParams: Theme.springPreset(dockOriginActive ? "slowSpatial" : _standardMotion ? "fastSpatial" : "defaultSpatial")
    readonly property real _floatingScaleCollapsed: 0.96
    readonly property real _morphTravelPx: Math.max(1, Math.abs(_frozenMotionX), Math.abs(_frozenMotionY), (1 - Math.min(_floatingScaleCollapsed, Theme.effectScaleCollapsed)) * Math.max(alignedWidth, alignedHeight), _fluidMotionActive ? Math.max(alignedWidth, alignedHeight) : 0)
    readonly property color backgroundColor: connectedSurfaceOverride ? Theme.connectedSurfaceColor : Theme.floatingWindowSurface
    readonly property real cornerRadius: connectedSurfaceOverride ? Theme.connectedSurfaceRadius : spotlight ? LauncherMetrics.spotlightRadius(modalWidth) : Theme.windowRadius
    readonly property real frameBottomRadius: spotlight && !connectedSurfaceOverride ? LauncherMetrics.spotlightBottomRadius(modalWidth, _contentImplicitH) : cornerRadius
    readonly property color borderColor: {
        if (!SettingsData.dankLauncherV2BorderEnabled)
            return Theme.outlineMedium;
        switch (SettingsData.dankLauncherV2BorderColor) {
        case "primary":
            return Theme.primary;
        case "secondary":
            return Theme.secondary;
        case "outline":
            return Theme.outline;
        case "surfaceText":
            return Theme.onSurface;
        default:
            return Theme.primary;
        }
    }
    readonly property int borderWidth: SettingsData.dankLauncherV2BorderEnabled && !spotlight ? SettingsData.dankLauncherV2BorderThickness : 0
    readonly property color effectiveBorderColor: connectedSurfaceOverride ? Theme.withAlpha(borderColor, 0) : borderColor
    readonly property int effectiveBorderWidth: connectedSurfaceOverride ? 0 : borderWidth
    readonly property int paintedBorderWidth: connected ? (frameOwnsConnectedChrome ? 0 : effectiveBorderWidth) : Math.max(borderWidth, BlurService.borderWidth)

    readonly property var shadowLevel: Theme.elevationLevel3
    readonly property real shadowFallbackOffset: Theme.spacingS
    readonly property real shadowRenderPadding: (!frameOwnsConnectedChrome && Theme.elevationEnabled && SettingsData.modalElevationEnabled) ? Theme.elevationRenderPadding(shadowLevel, Theme.elevationLightDirection, shadowFallbackOffset, Theme.spacingS, Theme.spacingL) : 0
    readonly property real shadowPad: Theme.snap(shadowRenderPadding, dpr)
    readonly property real alignedWidth: Theme.px(modalWidth, dpr)
    readonly property real alignedHeight: Theme.px(spotlight ? _contentImplicitH : modalHeight, dpr)
    readonly property real alignedX: Theme.snap(modalX, dpr)
    readonly property real alignedY: Theme.snap(modalY, dpr)
    readonly property real _animHeadroom: spotlight ? Theme.spacingL : 0
    readonly property real _connectedChromeX: alignedX
    readonly property real _connectedChromeY: {
        if (!launcherArcExtenderActive)
            return alignedY;
        return resolvedConnectedBarSide === "top" ? Theme.snap(SettingsData.frameEdgeInsetForSide(effectiveScreen, "top"), dpr) : alignedY;
    }
    readonly property real _connectedChromeHeight: {
        if (!launcherArcExtenderActive)
            return alignedHeight;
        if (resolvedConnectedBarSide === "top")
            return Theme.snap(Math.max(alignedHeight, alignedY + alignedHeight - SettingsData.frameEdgeInsetForSide(effectiveScreen, "top")), dpr);
        if (resolvedConnectedBarSide === "bottom")
            return Theme.snap(Math.max(alignedHeight, screenHeight - SettingsData.frameEdgeInsetForSide(effectiveScreen, "bottom") - alignedY), dpr);
        return alignedHeight;
    }
    readonly property real contentSurfaceHeight: launcherArcExtenderActive ? _connectedChromeHeight : alignedHeight

    readonly property real _ccX: _connectedChromeX
    readonly property real _ccY: _connectedChromeY

    readonly property int _openDuration: 50
    readonly property int _closeDuration: 40
    readonly property int _motionDuration: 60

    signal dialogClosed

    Timer {
        id: _syncTimer
        interval: 0
        onTriggered: root._flushSync()
    }

    property bool _fullSyncPending: false

    function _currentScreenName() {
        return effectiveScreen ? effectiveScreen.name : "";
    }

    Loader {
        id: modalChrome
        active: root.connected
        sourceComponent: ConnectedModalChrome {
            modalHandle: root.modalHandle
            claimPrefix: "dms:launcher-v2"
            surfaceKind: "launcher"
            screenName: root._currentScreenName()
            enabled: root.frameOwnsConnectedChrome
            active: root.spotlightOpen
            presented: root.spotlightOpen || contentWindow.visible
            dockBlocked: root._dockBlocksEmergence
            dockMorphOwnerId: root._dockMorphSnapshot?.ownerId ?? ""
            dockMorph: root._dockMorphActive
            dockSide: root.resolvedConnectedBarSide
            onRecoveryRequested: root._queueFullSync()
        }
    }

    function _publishModalChromeState() {
        const chrome = modalChrome.item;
        if (!chrome)
            return false;
        const presented = spotlightOpen || contentWindow.visible;
        const phase = !presented ? "hidden" : (isClosing ? "closing" : (!contentWindow.visible ? "opening" : "open"));
        const geom = root._activeModalBodyGeometry();
        const bodyRect = {
            "x": geom.x,
            "y": geom.y,
            "width": geom.width,
            "height": geom.height
        };
        const animationOffset = {
            "x": root._dockMorphActive ? 0 : (contentContainer ? contentContainer.animX : 0),
            "y": root._dockMorphActive ? 0 : (contentContainer ? contentContainer.animY : 0)
        };
        const state = {
            "kind": "launcher",
            "screenName": root._currentScreenName(),
            "phase": phase,
            "visible": presented,
            "presented": presented,
            "layer": root.effectiveLauncherLayer === WlrLayer.Overlay ? "overlay" : "top",
            "barSide": resolvedConnectedBarSide,
            "bodyRect": bodyRect,
            "animationOffset": animationOffset,
            "scale": 1,
            "surfaceRadius": geom.surfaceRadius,
            "opacity": Theme.connectedSurfaceColor.a,
            "bodyX": bodyRect.x,
            "bodyY": bodyRect.y,
            "bodyW": bodyRect.width,
            "bodyH": bodyRect.height,
            "animX": animationOffset.x,
            "animY": animationOffset.y,
            "omitStartConnector": false,
            "omitEndConnector": false,
            "dockRetractSide": root._dockBlocksEmergence ? resolvedConnectedBarSide : ""
        };
        return chrome.publish(state);
    }

    function _syncModalChromeState() {
        _publishModalChromeState();
    }

    function _queueFullSync() {
        if (!connected)
            return;
        _fullSyncPending = true;
        if (!_syncTimer.running)
            _syncTimer.restart();
    }
    function _flushSync() {
        if (!_fullSyncPending)
            return;
        _fullSyncPending = false;
        _syncModalChromeState();
    }

    function _syncModalAnim() {
        if (!frameOwnsConnectedChrome)
            return;
        if (!contentContainer)
            return;
        modalChrome.item?.updateAnim(contentContainer.animX, contentContainer.animY);
    }

    function _syncModalBody() {
        if (!frameOwnsConnectedChrome)
            return;
        const geom = root._activeModalBodyGeometry();
        modalChrome.item?.updateBody(geom.x, geom.y, geom.width, geom.height, geom.surfaceRadius);
        if (root._dockMorphActive)
            modalChrome.item?.updateDockMorphProgress(root._dockMorphProgress);
    }

    function _releaseModalChrome() {
        modalChrome.item?.release();
    }

    function _queueFullSyncWhenConnected() {
        if (!connected)
            return;
        _queueFullSync();
    }

    function _syncModalBodyWhenConnected() {
        if (!connected)
            return;
        _syncModalBody();
    }

    onFrameOwnsConnectedChromeChanged: {
        if (!connected)
            return;
        _syncModalChromeState();
    }
    onLauncherArcExtenderActiveChanged: _queueFullSyncWhenConnected()
    onResolvedConnectedBarSideChanged: _queueFullSyncWhenConnected()
    onSpotlightOpenChanged: _queueFullSyncWhenConnected()
    onAlignedXChanged: _syncModalBodyWhenConnected()
    onAlignedYChanged: _syncModalBodyWhenConnected()
    onAlignedWidthChanged: _syncModalBodyWhenConnected()
    onAlignedHeightChanged: _syncModalBodyWhenConnected()
    onFluidBodyChanged: {
        if (!connected)
            return;
        if (_fluidMotionActive && !connectedFluidMotion)
            _syncModalBody();
    }
    onFluidTravelTargetChanged: {
        if (!connected)
            return;
        if (connectedFluidMotion && contentWindow.visible)
            fluidMotion.retarget(_motionActive ? fluidTravelTarget : fluidTravelCollapsedRect);
    }
    on_MotionActiveChanged: {
        if (!connected)
            return;
        if (connectedFluidMotion)
            fluidMotion.retarget(_motionActive ? fluidTravelTarget : fluidTravelCollapsedRect);
        morph.retarget(_motionActive ? 1 : 0);
    }
    on_EdgeRetractEnabledChanged: {
        if (!connected)
            return;
        if (!_edgeRetractEnabled) {
            _edgeRetractGrace.stop();
        } else if (_edgeArmed && !_edgeBodyHover) {
            _edgeRetractGrace.restart();
        }
    }

    onContentVisibleChanged: {
        if (connected || !contentVisible)
            return;
        _renderActive = true;
    }
    onFloatingMotionVisibleChanged: {
        if (connected)
            return;
        if (dockGenieWanted) {
            // Do not spend the opening animation on an unmapped cold surface.
            if (floatingMotionVisible && genieOpening)
                _animateSheet(1);
            return;
        }
        morph.retarget(floatingMotionVisible ? 1 : 0);
    }

    function _ensureContentLoadedAndInitialize(query, mode) {
        _pendingQuery = query || "";
        _pendingMode = mode || "";
        _pendingInitialize = true;
        contentVisible = true;
        launcherContentLoader.active = true;

        if (spotlightContent && _pendingInitialize) {
            _initializeAndShow(_pendingQuery, _pendingMode);
            _pendingInitialize = false;
        }
    }

    function _initializeAndShow(query, mode) {
        if (!spotlightContent)
            return;
        contentVisible = true;
        spotlightContent.closeTransientUi?.();

        const targetQuery = query || (SettingsData.rememberLastQuery ? (SessionData.launcherLastQuery || "") : "");

        if (spotlightContent.searchField) {
            spotlightContent.searchField.text = targetQuery;
            if (!connected) {
                if (query)
                    _focusSearchField(query);
                else
                    _focusContent();
            }
        }
        if (spotlightContent.controller)
            spotlightContent.controller.openSession(targetQuery, !!query, mode || SessionData.getLauncherRestoreMode(), !spotlight || spotlightContent.showResultsWithoutQuery === true);
        if (spotlightContent.resetScroll) {
            spotlightContent.resetScroll();
        }
        if (spotlightContent.actionPanel) {
            spotlightContent.actionPanel.hide();
        }
    }

    function _focusSearchField(query) {
        const field = spotlightContent?.searchField;
        if (!field)
            return;
        field.forceActiveFocus();
        if (query) {
            field.cursorPosition = field.text.length;
            return;
        }
        field.selectAll();
    }

    function _focusContent() {
        if (spotlightContent?.blurSearchField)
            spotlightContent.blurSearchField();
        else
            spotlightContent?.forceActiveFocus?.();
    }

    // Linear time, like niri's morph_progress: the funnel shape carries the
    // motion, so any easing here would double-curve it.
    NumberAnimation {
        id: genieProgressAnim
        target: root
        property: "genieProgress"
        duration: Math.max(1, Math.round(root.genieDurationMs * Math.abs(to - from)))
        easing.type: Easing.Linear
        onFinished: {
            if (root.isClosing)
                root._finishClose();
            else
                root.genieOpening = false;
        }
    }

    function _animateSheet(target) {
        genieProgressAnim.stop();
        genieProgressAnim.from = genieProgress;
        genieProgressAnim.to = target;
        genieProgressAnim.restart();
    }

    function _resolveOpenScreen(origin) {
        return LauncherOrigin.resolveScreen(origin, Quickshell.screens, CompositorService.getFocusedScreen(), effectiveScreen);
    }

    function _openCommon(query, mode) {
        const origin = PopoutService.launcherOrigin ?? null;
        const targetScreen = _resolveOpenScreen(origin);
        // The drawer's own layer surface requests keyboard focus. Niri only
        // grants it from the active output, so focus the clicked display
        // first instead of leaving keys on the previously focused monitor.
        KeyboardFocus.focusNiriOutputForScreen(targetScreen);
        // The clicked display owns this open; keyboard/IPC opens (no origin)
        // still start on the focused output. While reversing a close with no
        // new origin, keep the screen and dock origin of the pair we are
        // reopening instead of re-resolving from focus.
        if (!spotlightOpen) {
            if (!isClosing || origin) {
                _openTargetScreen = targetScreen;
                _dockOrigin = LauncherOrigin.matchesDockOrigin(origin, targetScreen) ? origin : null;
            }
            // One shot: the next open from the keyboard must not inherit it.
            PopoutService.launcherOrigin = null;
            _fluidMotionActive = (Theme.isFluidEffect || dockOriginActive) && !dockGenieWanted;
        } else if (origin) {
            // Already open: the origin must not leak into a later keyboard open.
            PopoutService.launcherOrigin = null;
        }
        closeCleanupTimer.stop();
        if (connected) {
            _openConnected(query, mode);
            return;
        }
        _openFloating(query, mode);
    }

    function _openConnected(query, mode) {
        const targetScreen = _openTargetScreen ?? _resolveOpenScreen(null);
        const screenChanged = !!targetScreen && (contentWindow.screen?.name ?? "") !== (targetScreen.name ?? "");
        if (targetScreen)
            contentWindow.screen = targetScreen;
        const preserveFluid = _fluidMotionActive && contentWindow.visible && !screenChanged;
        isClosing = false;
        openedFromOverview = false;
        _edgeArmed = false;
        _edgeBodyHover = false;

        if (!preserveFluid)
            animationsEnabled = false;

        if (!contentWindow.visible)
            _overStackedModal = ModalManager.hasStackedModal((targetScreen ?? effectiveScreen)?.name ?? "");

        _frozenMotionX = contentContainer ? contentContainer.collapsedMotionX : 0;
        _frozenMotionY = contentContainer ? contentContainer.collapsedMotionY : (Theme.isDirectionalEffect ? Math.max(root.screenHeight - root._ccY + root.shadowPad, Theme.effectAnimOffset * 1.1) : -Theme.effectAnimOffset);

        if (!preserveFluid) {
            _captureSameEdgeDock();
            if (_dockMorphSnapshot !== null)
                _fluidMotionActive = true;
        }
        if (!preserveFluid)
            _motionActive = false;

        if (connectedFluidMotion && !preserveFluid)
            fluidMotion.snapTo(fluidTravelCollapsedRect);

        spotlightOpen = true;
        contentWindow.visible = true;
        ModalManager.openModal(modalHandle);

        _ensureContentLoadedAndInitialize(query || "", mode || "");

        Qt.callLater(() => {
            if (!root.spotlightOpen)
                return;
            root.animationsEnabled = true;
            root._motionActive = true;

            Qt.callLater(() => {
                if (!root.spotlightOpen)
                    return;
                root.keyboardActive = true;
                if (query)
                    root._focusSearchField(query);
                else
                    root._focusContent();
            });
        });
    }

    function _openFloating(query, mode) {
        const targetScreen = _openTargetScreen ?? _resolveOpenScreen(null);
        if (targetScreen && (contentWindow.screen?.name ?? "") !== (targetScreen.name ?? "")) {
            spotlightOpen = false;
            isClosing = false;
            contentWindow.visible = false;
            contentWindow.screen = targetScreen;
            Qt.callLater(() => root._finishShow(query, mode));
            return;
        }
        _finishShow(query, mode);
    }

    function _finishShow(query, mode) {
        if (dockGenieWanted) {
            genieProgressAnim.stop();
            if (!contentWindow.visible)
                genieProgress = 0;
            genieOpening = true;
        } else if (dockBodyScaled && !contentWindow.visible) {
            morph.snapTo(0);
        }
        spotlightOpen = true;
        isClosing = false;
        contentWindow.visible = true;
        openedFromOverview = false;

        keyboardActive = true;
        ModalManager.openModal(modalHandle);

        _ensureContentLoadedAndInitialize(query || "", mode || "");
    }

    function show() {
        _openCommon("", "");
    }

    function showWithQuery(query) {
        _openCommon(query, "");
    }

    function attemptUserCancel() {
        const controller = spotlightContent?.controller;
        if (controller && controller.searchMode === "dmenu" && controller.dmenuOnlyMatch)
            return;
        hide();
    }

    function hide() {
        if (!spotlightOpen)
            return;
        spotlightContent?.closeTransientUi?.();
        spotlightContent?.blurSearchField?.();
        openedFromOverview = false;
        isClosing = true;
        // A drawer opened from the keyboard may close to a newly clicked dock icon.
        if (!_dockOrigin) {
            const closingOrigin = PopoutService.launcherOrigin ?? null;
            // Match against the screen the launcher actually opened on, not
            // the current focus: focus can move to another output while open.
            const closingScreen = contentWindow.screen ?? _openTargetScreen ?? CompositorService.getFocusedScreen() ?? effectiveScreen;
            _dockOrigin = LauncherOrigin.matchesDockOrigin(closingOrigin, closingScreen) ? closingOrigin : null;
            if (dockGenieWanted) {
                _fluidMotionActive = false;
                genieProgress = 1;
            }
        }
        PopoutService.launcherOrigin = null;
        if (!connected || !Theme.isDirectionalEffect)
            contentVisible = false;

        keyboardActive = false;
        spotlightOpen = false;
        _motionActive = false;
        if (root.dockGenieWanted) {
            root.genieOpening = false;
            _animateSheet(0);
        }
        _edgeRetractGrace.stop();
        _edgeArmed = false;
        _edgeBodyHover = false;
        ModalManager.closeModal(modalHandle);
        if (!isClosing)
            return;
        closeCleanupTimer.start();
        _finishFluidClose();
    }

    function toggle() {
        spotlightOpen ? hide() : show();
    }

    function showWithMode(mode) {
        _openCommon("", mode);
    }

    function toggleWithMode(mode) {
        if (spotlightOpen) {
            hide();
        } else {
            showWithMode(mode);
        }
    }

    function toggleWithQuery(query) {
        if (spotlightOpen) {
            hide();
        } else {
            showWithQuery(query);
        }
    }

    function _finishFluidClose() {
        if (!connectedFluidMotion || fluidMotion.running)
            return;
        if (!fluidMotion.isSettled(fluidMotion.value, fluidMotion.velocity))
            return;
        _finishClose();
    }

    function _finishClose() {
        if (!isClosing || spotlightOpen)
            return;
        if (root.dockGenieActive && genieProgressAnim.running) {
            closeCleanupTimer.restart();
            return;
        }
        closeCleanupTimer.stop();
        isClosing = false;
        contentVisible = false;
        contentWindow.visible = false;
        genieProgressAnim.stop();
        genieProgress = 0;
        genieOpening = false;
        _dockOrigin = null;
        _openTargetScreen = null;
        _fluidMotionActive = false;
        _dockMorphSnapshot = null;
        _renderActive = false;
        if (unloadContentOnClose)
            launcherContentLoader.active = false;
        dialogClosed();
    }

    Timer {
        id: closeCleanupTimer
        interval: {
            if (root.connected)
                return Math.max(Theme.variantCloseInterval(root.launcherAnimationDuration), (root.connectedFluidMotion ? fluidMotion.settleDurationMs * 2 : morph.settleDurationMs) + 32);
            if (root.spotlight)
                return root._fluidMotionActive ? Math.max(Theme.modalAnimationDuration, morph.settleDurationMs) + 32 : root._motionDuration + 30;
            const base = Math.max(Theme.modalAnimationDuration + 50, Math.round(morph.settleDurationMs) + 32);
            // A folded sheet must reach the icon before the surface goes away.
            return root.dockGenieActive ? Math.max(base, root.genieDurationMs + 32) : base;
        }
        repeat: false
        onTriggered: root._finishClose()
    }

    readonly property bool _edgeRetractEnabled: connected && (modalHandle && modalHandle.edgeHoverManaged === true) && spotlightOpen && !isClosing && !transientSurfaces.active
    property bool _edgeBodyHover: false
    property bool _edgeArmed: false

    Timer {
        id: _edgeRetractGrace
        interval: Timing.debounce
        repeat: false
        onTriggered: {
            if (root._edgeRetractEnabled && root._edgeArmed && !root._edgeBodyHover)
                root.hide();
        }
    }

    function _onEdgeBodyHoverChanged(over) {
        root._edgeBodyHover = over;
        if (over) {
            root._edgeArmed = true;
            _edgeRetractGrace.stop();
        } else if (root._edgeRetractEnabled) {
            _edgeRetractGrace.restart();
        }
    }

    Connections {
        target: spotlightContent?.controller ?? null
        enabled: !root.spotlight
        function onModeChanged(mode, userInitiated) {
            if (!userInitiated || !SettingsData.rememberLastMode)
                return;
            SessionData.setLauncherLastMode(mode);
        }
    }

    KeyboardFocusState {
        id: keyboardFocusState
        active: root.keyboardActive
        windowItem: contentWindow.contentItem
    }

    HyprlandFocusGrab {
        id: focusGrab
        windows: [contentWindow].concat(transientSurfaces.focusWindows)
        active: root.useHyprlandFocusGrab && !PopoutManager.screenshotActive && (root.connected ? root.spotlightOpen : root.keyboardActive)

        onCleared: {
            if (root.spotlightOpen && !PopoutManager.screenshotActive) {
                root.hide();
            }
        }
    }

    Connections {
        target: ModalManager
        function onCloseAllModalsExcept(excludedModal) {
            if (excludedModal !== root.modalHandle && root.spotlightOpen) {
                root.hide();
            }
        }
    }

    readonly property var quickshellScreens: Quickshell.screens

    onQuickshellScreensChanged: {
        if (Quickshell.screens.length === 0)
            return;

        const screenName = contentWindow.screen?.name;
        if (screenName && Quickshell.screens.some(screen => screen.name === screenName)) {
            if (spotlightOpen)
                _queueFullSync();
            return;
        }

        if (!connected && spotlightOpen)
            hide();

        const newScreen = CompositorService.getFocusedScreen() ?? Quickshell.screens[0];
        if (!newScreen)
            return;

        _releaseModalChrome();
        contentWindow.screen = newScreen;
    }

    PanelWindow {
        id: contentWindow
        visible: false
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        onVisibleChanged: {
            if (!root.connected)
                return;
            if (visible)
                root._syncModalChromeState();
            else
                root._releaseModalChrome();
        }

        WlrLayershell.namespace: "dms:spotlight"
        WlrLayershell.layer: root.effectiveLauncherLayer
        WlrLayershell.exclusiveZone: -1
        WlrLayershell.keyboardFocus: keyboardFocusState.focus

        anchors {
            left: true
            top: true
            right: true
            bottom: true
        }

        mask: surfaceChrome.item ? surfaceChrome.item.inputRegion : null

        SurfaceFrameGate {
            id: frameGate
            surfaceVisible: contentWindow.visible
        }

        Loader {
            id: surfaceChrome
            anchors.fill: parent
            sourceComponent: root.connected ? connectedChrome : floatingChrome
        }

        // The genie sheet: snapshots the settled panel and folds it into the
        // dock icon through the shipped funnel shader. Loaded only while the
        // transition runs, so nothing per-frame stays resident afterwards.
        Loader {
            id: launcherGenie
            anchors.fill: parent
            active: root.dockGenieActive
            sourceComponent: LauncherGenie {
                source: surfaceChrome.item?.sheetItem ?? null
                windowRect: root.geniePanelRect
                targetRect: root.genieIconRect
                bodyRect: root.genieBodyRect
                morph: root.genieMorph
                live: root.genieOpening
                dpr: root.dpr
                edge: root.genieFace
            }
        }

        FocusScope {
            parent: surfaceChrome.item ? surfaceChrome.item.contentSlot : contentWindow.contentItem
            anchors.fill: parent
            focus: root.keyboardActive

            Loader {
                id: launcherContentLoader
                anchors.fill: parent
                active: (!root.spotlight && !root.unloadContentOnClose) || root.spotlightOpen || root.isClosing || root.contentVisible || root._pendingInitialize
                asynchronous: false
                sourceComponent: root.spotlight ? spotlightContentComponent : launcherContentComponent

                onLoaded: {
                    if (root._pendingInitialize) {
                        root._initializeAndShow(root._pendingQuery, root._pendingMode);
                        root._pendingInitialize = false;
                    }
                }
            }

            Keys.onPressed: event => root.spotlightContent?.activeContextMenu?.handleKey(event)

            Keys.onEscapePressed: event => {
                root.spotlightContent?.activeContextMenu?.handleKey(event);
                if (!event.accepted)
                    root.hide();
                event.accepted = true;
            }
        }
    }

    Component {
        id: launcherContentComponent
        LauncherContent {
            focus: true
            parentModal: root
            transientSurfaceTracker: transientSurfaces
        }
    }

    Component {
        id: spotlightContentComponent
        SpotlightLauncherContent {
            focus: true
            parentModal: root
            transientSurfaceTracker: transientSurfaces
        }
    }

    Component {
        id: connectedChrome

        Item {
            readonly property alias contentContainer: contentContainer
            readonly property alias inputRegion: launcherMask
            readonly property Item contentSlot: contentClip.contentItem

            WindowBlur {
                targetWindow: contentWindow
                blurEnabled: !root.frameOwnsConnectedChrome
                surfaceColor: root.backgroundColor
                readonly property real s: Math.min(1, contentContainer.scaleValue)
                readonly property bool clipDriven: root._fluidMotionActive && !root.connectedFluidMotion
                blurX: clipDriven ? (root._ccX + root.fluidBody.x) : root._ccX + root.alignedWidth * (1 - s) * 0.5 + Theme.snap(contentContainer.animX, root.dpr)
                blurY: clipDriven ? (root._ccY + root.fluidBody.y) : root._ccY + root.alignedHeight * (1 - s) * 0.5 + Theme.snap(contentContainer.animY, root.dpr)
                blurWidth: clipDriven ? (root.contentVisible ? root.fluidBody.width : 0) : (root.spotlightOpen || root.isClosing) && !root.frameOwnsConnectedChrome ? root.alignedWidth * s : 0
                blurHeight: clipDriven ? (root.contentVisible ? root.fluidBody.height : 0) : (root.spotlightOpen || root.isClosing) && !root.frameOwnsConnectedChrome ? root.alignedHeight * s : 0
                blurRadius: root.cornerRadius
                blurBottomRadius: root.frameBottomRadius
            }

            Region {
                id: launcherMask
                item: (root.spotlightOpen || root.isClosing) ? dismissArea : contentInputMask

                Region {
                    item: (root.spotlightOpen || root.isClosing) ? contentInputMask : null
                }
            }

            Item {
                id: dismissArea
                visible: false
                anchors.fill: parent
                anchors.topMargin: contentContainer.dockTop ? contentContainer.dockThicknessForEdge("top") : (typeof SettingsData !== "undefined" && SettingsData.barPosition === 0 ? Theme.px(Theme.barHeight, root.dpr) : 0)
                anchors.bottomMargin: contentContainer.dockBottom ? contentContainer.dockThicknessForEdge("bottom") : (typeof SettingsData !== "undefined" && SettingsData.barPosition === 1 ? Theme.px(Theme.barHeight, root.dpr) : 0)
                anchors.leftMargin: contentContainer.dockLeft ? contentContainer.dockThicknessForEdge("left") : (typeof SettingsData !== "undefined" && SettingsData.barPosition === 2 ? Theme.px(Theme.barHeight, root.dpr) : 0)
                anchors.rightMargin: contentContainer.dockRight ? contentContainer.dockThicknessForEdge("right") : (typeof SettingsData !== "undefined" && SettingsData.barPosition === 3 ? Theme.px(Theme.barHeight, root.dpr) : 0)
            }

            Item {
                id: contentInputMask
                visible: false
                x: contentContainer.x
                y: contentContainer.y
                width: root.alignedWidth
                height: root.contentSurfaceHeight
            }

            MouseArea {
                anchors.fill: dismissArea
                enabled: root.spotlightOpen
                z: -2
                onClicked: root.attemptUserCancel()
            }

            Item {
                id: contentContainer

                x: root._ccX
                y: root._ccY
                width: root.alignedWidth
                height: root.contentSurfaceHeight

                HoverHandler {
                    id: edgeBodyHoverHandler
                    enabled: root._edgeRetractEnabled
                    onHoveredChanged: root._onEdgeBodyHoverChanged(hovered)
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: root.spotlightOpen
                    hoverEnabled: false
                    acceptedButtons: Qt.AllButtons
                    onPressed: mouse => mouse.accepted = true
                    onClicked: mouse => mouse.accepted = true
                    z: -1
                }

                readonly property bool dockTop: SettingsData.dockOccupiesSide(root.effectiveScreen, "top")
                readonly property bool dockBottom: SettingsData.dockOccupiesSide(root.effectiveScreen, "bottom")
                readonly property bool dockLeft: SettingsData.dockOccupiesSide(root.effectiveScreen, "left")
                readonly property bool dockRight: SettingsData.dockOccupiesSide(root.effectiveScreen, "right")

                function dockThicknessForEdge(side) {
                    return Theme.px(SettingsData.dockReservationForEdge(root.effectiveScreen, side), root.dpr);
                }

                readonly property bool directionalEffect: Theme.isDirectionalEffect
                readonly property bool depthEffect: Theme.isDepthEffect
                readonly property real _connectedTravelX: Math.max(Theme.effectAnimOffset, root.alignedWidth + Theme.spacingL)
                readonly property real _connectedTravelY: root.launcherArcExtenderActive ? root._connectedChromeHeight : Math.max(Theme.effectAnimOffset, root.alignedHeight + Theme.spacingL)
                readonly property real collapsedMotionX: {
                    if (root.frameOwnsConnectedChrome) {
                        switch (root.resolvedConnectedBarSide) {
                        case "left":
                            return -_connectedTravelX;
                        case "right":
                            return _connectedTravelX;
                        }
                        return 0;
                    }
                    if (directionalEffect) {
                        if (dockLeft)
                            return -(root._ccX + root.alignedWidth + Theme.effectAnimOffset);
                        if (dockRight)
                            return root.screenWidth - root._ccX + Theme.effectAnimOffset;
                    }
                    if (depthEffect)
                        return Theme.effectAnimOffset * 0.25;
                    return 0;
                }
                readonly property real collapsedMotionY: {
                    if (root.frameOwnsConnectedChrome) {
                        switch (root.resolvedConnectedBarSide) {
                        case "top":
                            return -_connectedTravelY;
                        case "bottom":
                            return _connectedTravelY;
                        }
                        return 0;
                    }
                    if (directionalEffect) {
                        if (dockTop)
                            return -(root._ccY + root.alignedHeight + Theme.effectAnimOffset);
                        if (dockBottom)
                            return root.screenHeight - root._ccY + root.shadowPad + Theme.effectAnimOffset;
                        return 0;
                    }
                    if (depthEffect)
                        return -Math.max(Theme.effectAnimOffset * 0.85, Theme.avatarSize);
                    return -Math.max((root.shadowPad || 0) + Theme.effectAnimOffset, Theme.buttonHeightS);
                }

                readonly property real morphScale: Theme.effectScaleCollapsed + (1.0 - Theme.effectScaleCollapsed) * morph.value
                readonly property real animX: {
                    if (root.connectedFluidMotion)
                        return root.connectedFluidX;
                    if (root._fluidMotionActive)
                        return 0;
                    return root._frozenMotionX * (1 - morph.value);
                }
                readonly property real animY: {
                    if (root.connectedFluidMotion)
                        return root.connectedFluidY;
                    if (root._fluidMotionActive)
                        return 0;
                    return root._frozenMotionY * (1 - morph.value);
                }
                readonly property real scaleValue: root._fluidMotionActive ? 1 : morphScale

                onAnimXChanged: if (root.frameOwnsConnectedChrome)
                    root._syncModalAnim()
                onAnimYChanged: if (root.frameOwnsConnectedChrome)
                    root._syncModalAnim()

                Item {
                    id: directionalClipMask
                    readonly property bool shouldClip: Theme.isDirectionalEffect && (!root._fluidMotionActive || root.connectedFluidMotion)
                    readonly property real clipOversize: Math.max(root.screenWidth, root.screenHeight)
                    readonly property bool connectedClip: root.frameOwnsConnectedChrome
                    readonly property bool clipLeft: connectedClip ? root.resolvedConnectedBarSide === "left" : contentContainer.dockLeft
                    readonly property bool clipRight: connectedClip ? root.resolvedConnectedBarSide === "right" : contentContainer.dockRight
                    readonly property bool clipTop: connectedClip ? root.resolvedConnectedBarSide === "top" : contentContainer.dockTop
                    readonly property bool clipBottom: connectedClip ? root.resolvedConnectedBarSide === "bottom" : contentContainer.dockBottom

                    clip: shouldClip

                    x: shouldClip ? (clipLeft ? (connectedClip ? 0 : contentContainer.dockThicknessForEdge("left") - root._ccX) : -clipOversize) : 0
                    y: shouldClip ? (clipTop ? (connectedClip ? 0 : contentContainer.dockThicknessForEdge("top") - root._ccY) : -clipOversize) : 0

                    width: {
                        if (!shouldClip)
                            return parent.width;
                        if (connectedClip && (clipLeft || clipRight))
                            return parent.width + clipOversize;
                        return parent.width + clipOversize + (clipRight ? (root.screenWidth - contentContainer.dockThicknessForEdge("right") - root._ccX - parent.width) : clipOversize);
                    }
                    height: {
                        if (!shouldClip)
                            return parent.height;
                        if (connectedClip && (clipTop || clipBottom))
                            return parent.height + clipOversize;
                        return parent.height + clipOversize + (clipBottom ? (root.screenHeight - contentContainer.dockThicknessForEdge("bottom") - root._ccY - parent.height) : clipOversize);
                    }

                    Item {
                        id: aligner
                        x: directionalClipMask.x !== 0 ? -directionalClipMask.x : 0
                        y: directionalClipMask.y !== 0 ? -directionalClipMask.y : 0
                        width: contentContainer.width
                        height: contentContainer.height

                        ElevationShadow {
                            id: launcherShadowLayer
                            readonly property bool clipDriven: root._fluidMotionActive && !root.connectedFluidMotion
                            width: clipDriven ? root.fluidBody.width : parent.width
                            height: clipDriven ? root.fluidBody.height : parent.height
                            opacity: contentWrapper.publishedOpacity
                            scale: contentWrapper.scale
                            x: clipDriven ? root.fluidBody.x : contentWrapper.x
                            y: clipDriven ? root.fluidBody.y : contentWrapper.y
                            level: root.shadowLevel
                            fallbackOffset: root.shadowFallbackOffset
                            targetColor: root.frameOwnsConnectedChrome ? Theme.withAlpha(root.backgroundColor, 0) : root.backgroundColor
                            borderColor: root.frameOwnsConnectedChrome ? Theme.withAlpha(root.effectiveBorderColor, 0) : root.effectiveBorderColor
                            borderWidth: root.frameOwnsConnectedChrome ? 0 : root.effectiveBorderWidth
                            targetRadius: root.cornerRadius
                            bottomLeftRadius: root.frameBottomRadius
                            bottomRightRadius: root.frameBottomRadius
                            shadowEnabled: !root.frameOwnsConnectedChrome && Theme.elevationEnabled && SettingsData.modalElevationEnabled && Quickshell.env("DMS_DISABLE_LAYER") !== "true" && Quickshell.env("DMS_DISABLE_LAYER") !== "1"
                        }

                        Item {
                            id: contentWrapper
                            width: parent.width
                            height: parent.height

                            readonly property real publishedOpacity: opacity

                            opacity: root._dockMorphActive ? FluidGeometry.expandedOpacity(root._dockMorphProgress) : (root.connectedFluidMotion ? 1 : (root._fluidMotionActive ? FluidGeometry.chromeOpacity(morph.value) : ((Theme.isDirectionalEffect && !Theme.isConnectedEffect) ? 1 : (root.launcherMotionVisible ? 1 : 0))))
                            visible: root._renderActive
                            scale: contentContainer.scaleValue
                            x: Theme.snap(contentContainer.animX + (parent.width - width) * (1 - contentContainer.scaleValue) * 0.5, root.dpr)
                            y: Theme.snap(contentContainer.animY + (parent.height - height) * (1 - contentContainer.scaleValue) * 0.5, root.dpr)

                            Behavior on opacity {
                                enabled: root.animationsEnabled && !root._fluidMotionActive && (!Theme.isDirectionalEffect || Theme.isConnectedEffect)
                                NumberAnimation {
                                    easing.type: Easing.BezierSpline
                                    duration: root.launcherAnimationDuration
                                    easing.bezierCurve: root.launcherAnimationCurve
                                    onRunningChanged: if (!running && !root.launcherMotionVisible)
                                        root._renderActive = false
                                }
                            }

                            readonly property bool rootLauncherMotionVisible: root.launcherMotionVisible

                            onRootLauncherMotionVisibleChanged: {
                                if (rootLauncherMotionVisible)
                                    root._renderActive = true;
                            }

                            MouseArea {
                                anchors.fill: parent
                                onPressed: mouse => mouse.accepted = true
                            }

                            SurfaceContentClip {
                                id: contentClip
                                readonly property bool isFloatingWindowSurface: root.isFloatingWindowSurface
                                active: root._dockMorphActive || (root._fluidMotionActive && !root.connectedFluidMotion)
                                body: root._dockMorphActive ? fluidMotion.value : root.fluidBody
                                targetRect: root.fluidTarget
                            }
                        }
                    }
                }
            }
        }
    }

    Component {
        id: floatingChrome

        Item {
            id: chrome

            readonly property alias inputRegion: launcherMask
            readonly property Item contentSlot: contentClip.contentItem
            // Panel fill + content only: the full-screen scrim must not be
            // folded into the sheet, it fades with the surface instead.
            readonly property alias sheetItem: modalContainer
            readonly property int openDuration: root.spotlight ? root._openDuration : Theme.modalAnimationDuration
            readonly property int closeDuration: root.spotlight ? root._closeDuration : Theme.modalAnimationDuration

            WindowBlur {
                targetWindow: contentWindow
                // The sheet carries its own fill through the funnel; a surface
                // blur behind it would be a second, unwarped rectangle.
                blurEnabled: !root.dockGenieActive
                surfaceColor: root.backgroundColor
                readonly property real s: Math.min(1, modalContainer.publishedScale)
                readonly property real op: Math.max(0, Math.min(1, (modalContainer.opacity - 0.06) * 2))
                readonly property real visibleScale: s * op
                blurX: root._fluidMotionActive ? (modalContainer.x + root.fluidBody.x) : (root.spotlight ? modalContainer.x : modalContainer.x + modalContainer.width * (1 - visibleScale) * 0.5)
                blurY: root._fluidMotionActive ? (modalContainer.y + root.fluidBody.y) : (root.spotlight ? modalContainer.y + modalContainer.slideOffset : modalContainer.y + modalContainer.height * (1 - visibleScale) * 0.5)
                readonly property bool hasBody: root.contentVisible || root.dockGenieActive || (root.dockOriginActive && root.isClosing && morph.value > 0)
                blurWidth: !hasBody ? 0 : root._fluidMotionActive ? root.fluidBody.width : modalContainer.width * visibleScale
                blurHeight: !hasBody ? 0 : root._fluidMotionActive ? root.fluidBody.height : root.spotlight ? root._contentImplicitH * op : modalContainer.height * visibleScale
                blurRadius: root.cornerRadius
                blurBottomRadius: root.frameBottomRadius
            }

            Region {
                id: launcherMask
                item: launcherInputMask
            }

            Item {
                id: launcherInputMask
                visible: false
                anchors.fill: parent
            }

            MouseArea {
                anchors.fill: parent
                enabled: root.spotlightOpen
                z: -2
                onClicked: root.attemptUserCancel()
            }

            Rectangle {
                id: backgroundDarken
                anchors.fill: parent
                color: Theme.backdropColor
                opacity: root.floatingMotionVisible && root.useBackgroundDarken ? Theme.scrimAlpha : 0
                visible: (root.spotlightOpen || root.isClosing) && (root.useBackgroundDarken || opacity > 0)
                z: -3

                Behavior on opacity {
                    NumberAnimation {
                        easing.type: Easing.BezierSpline
                        duration: root.contentVisible ? chrome.openDuration : chrome.closeDuration
                        easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
                    }
                }
            }

            Item {
                id: modalContainer
                x: root.alignedX
                y: root.alignedY
                width: root.alignedWidth
                height: root.alignedHeight
                visible: root._renderActive || root.dockGenieActive || (root.dockOriginActive && root.isClosing && morph.value > 0)
                z: 0

                MouseArea {
                    anchors.fill: parent
                    enabled: root.spotlightOpen
                    hoverEnabled: false
                    acceptedButtons: Qt.AllButtons
                    onPressed: mouse => mouse.accepted = true
                    onClicked: mouse => mouse.accepted = true
                    z: -1
                }

                property real slideOffset: root._fluidMotionActive || root.dockGenieWanted ? 0 : (root.floatingMotionVisible ? 0 : -root._animHeadroom)
                property real publishedScale: root._fluidMotionActive || root.dockGenieWanted || root.spotlight ? 1 : root._floatingScaleCollapsed + (1 - root._floatingScaleCollapsed) * morph.value
                scale: publishedScale
                // The shader needs the settled sheet, not a second fading animation.
                opacity: root.dockOriginActive ? 1 : (root._fluidMotionActive ? FluidGeometry.chromeOpacity(morph.value) : (root.floatingMotionVisible ? 1 : 0))

                transformOrigin: Item.Center

                Behavior on opacity {
                    enabled: !root._fluidMotionActive && !root.dockGenieWanted
                    NumberAnimation {
                        easing.type: Easing.BezierSpline
                        duration: root.contentVisible ? chrome.openDuration : chrome.closeDuration
                        easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
                        onRunningChanged: if (!running && !root.contentVisible)
                            root._renderActive = false
                    }
                }

                Behavior on slideOffset {
                    enabled: !root._fluidMotionActive && !root.dockGenieWanted
                    NumberAnimation {
                        duration: root._motionDuration
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
                    }
                }

                ElevationShadow {
                    // Releasing anchors.fill leaves the previous full size in effect
                    // until the spring ticks. Use one geometry source from frame zero.
                    x: root.fluidBody.x
                    y: root._fluidMotionActive ? root.fluidBody.y : modalContainer.slideOffset
                    width: root.fluidBody.width
                    height: root.fluidBody.height
                    level: root.shadowLevel
                    fallbackOffset: root.shadowFallbackOffset
                    targetColor: root.backgroundColor
                    borderColor: root.borderColor
                    borderWidth: root.borderWidth
                    targetRadius: root.cornerRadius
                    bottomLeftRadius: root.frameBottomRadius
                    bottomRightRadius: root.frameBottomRadius
                    shadowEnabled: Theme.elevationEnabled && SettingsData.modalElevationEnabled && Quickshell.env("DMS_DISABLE_LAYER") !== "true" && Quickshell.env("DMS_DISABLE_LAYER") !== "1"
                }

                Item {
                    id: contentWrapper
                    x: root.dockBodyScaled ? root.fluidBody.x : 0
                    y: root.dockBodyScaled ? root.fluidBody.y : modalContainer.slideOffset
                    width: parent.width
                    height: root.alignedHeight
                    opacity: root.dockBodyScaled ? FluidGeometry.chromeOpacity(morph.value) : 1
                    // Keep the grid laid out at its final size. A dock launch moves
                    // that grid with the panel instead of revealing stationary rows.
                    transform: Scale {
                        xScale: root.dockBodyScaled ? root.fluidBody.width / Math.max(1, root.fluidTarget.width) : 1
                        yScale: root.dockBodyScaled ? root.fluidBody.height / Math.max(1, root.fluidTarget.height) : 1
                    }

                    MouseArea {
                        anchors.fill: parent
                        onPressed: mouse => mouse.accepted = true
                    }

                    SurfaceContentClip {
                        id: contentClip
                        readonly property bool isFloatingWindowSurface: root.isFloatingWindowSurface
                        active: root._fluidMotionActive && !root.dockOriginActive
                        body: root.fluidBody
                        targetRect: root.fluidTarget
                    }
                }

                Rectangle {
                    visible: !root.spotlight
                    x: root.fluidBody.x
                    y: root.fluidBody.y
                    width: root.fluidBody.width
                    height: root.fluidBody.height
                    radius: root.cornerRadius
                    color: "transparent"
                    border.color: BlurService.borderColor
                    border.width: BlurService.borderWidth
                }
            }
        }
    }
}
