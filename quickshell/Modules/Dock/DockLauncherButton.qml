import QtQuick
import qs.Common
import qs.Services
import qs.Widgets
import "../../Common/settings/DockConfig.js" as DockConfig

Item {
    id: root
    required property var options

    clip: false
    property var dockApps: null
    property bool isVertical: root.options.position === SettingsData.Position.Left || root.options.position === SettingsData.Position.Right
    // Touch taps latch Qt's synthesized mouse hover; real pointing devices only.
    HoverHandler {
        id: pointerHover
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
    }
    property bool isHovered: pointerHover.hovered && !dockApps?.touchOwner
    property bool showTooltip: isHovered
    property real actualIconSize: 40
    readonly property real iconLoadScale: DockConfig.iconLoadScale(dockApps?.surfaceContext?.config, options)
    readonly property real hoverIconScale: root.options?.enlargeOnHover && root.isHovered ? (root.options?.enlargePercentage ?? 125) / 100 : 1

    readonly property string tooltipText: I18n.tr("Applications")

    function activate() {
        PopoutService.openDankLauncherV2FromDock(launcherOrigin());
    }

    // Screen-local point and size of the icon this drawer must grow out of.
    // The modal's content lives in the same space once its own origin is
    // subtracted, so no other entry has to know about the dock.
    function launcherOrigin() {
        const screen = dockApps?.surfaceContext?.screen ?? null;
        const point = dockApps?.surfaceContext?.screenPoint(iconSlot, iconSlot.width / 2, iconSlot.height / 2);
        if (!screen || !point)
            return null;
        // screenPoint() is already in screen-local coordinates (LayoutResolver
        // surfaceOrigin is relative to the output); subtracting screen.x/y moves
        // the genie origin offscreen by the output's layout offset on a
        // multi-monitor desk, making the drawer fly in from another display.
        return {
            "x": point.x,
            "y": point.y,
            "size": actualIconSize * (iconSlot.scale || 1),
            "screen": screen.name
        };
    }

    function secondaryActivate() {
        CompositorService.toggleOverview(root.dockApps?.surfaceContext?.screen?.name);
    }

    MouseArea {
        id: mouseArea

        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        DockTouchHandler {
            id: touchHandler
            strip: root.dockApps
            onActivate: held => {
                if (held) {
                    root.secondaryActivate();
                    return;
                }
                feedback.flash();
                root.activate();
            }
        }
        onClicked: mouse => {
            if (mouse.button === Qt.RightButton) {
                root.secondaryActivate();
            } else {
                feedback.flash();
                root.activate();
            }
        }
    }

    readonly property real hoverAnimOffset: hoverBounce.offset

    DockHoverBounce {
        id: hoverBounce
        hovered: root.isHovered
        suppressed: mouseArea.pressed
        barHosted: root.dockApps?.barHosted ?? false
        position: root.options.position
        distance: root.actualIconSize
    }

    Item {
        id: visualContent
        anchors.fill: parent

        DockTapHalo {
            anchors.centerIn: parent
            iconSize: root.actualIconSize
            options: root.options
            hoverScale: root.hoverIconScale
            level: feedback.level
        }

        transform: Translate {
            x: isVertical ? hoverAnimOffset : 0
            y: isVertical ? 0 : hoverAnimOffset
        }

        Item {
            id: iconSlot

            anchors.centerIn: parent
            width: actualIconSize
            height: actualIconSize
            // Hover stays on scale so launcherOrigin() reports the real icon
            // size; the press dip is a render transform about the same centre.
            scale: root.hoverIconScale
            transform: Scale {
                origin.x: iconSlot.width / 2
                origin.y: iconSlot.height / 2
                xScale: feedback.pressScale
                yScale: xScale
            }

            LauncherLogo {
                anchors.centerIn: parent
                mode: root.options.launcherLogoMode
                size: actualIconSize + root.options.launcherLogoSizeOffset
                appsIconSize: actualIconSize - 4
                appsIconColor: Theme.widgetIconColor
                colorOverride: root.options.launcherLogoColorOverride
                brightness: root.options.launcherLogoBrightness
                contrast: root.options.launcherLogoContrast
                customPath: root.options.launcherLogoCustomPath
                loadScale: root.iconLoadScale
            }

            DockPressFeedback {
                id: feedback
                anchors.centerIn: parent
                iconSize: root.actualIconSize
                round: true
                pressed: mouseArea.pressed || (touchHandler.pressed && !touchHandler.moved)
            }
        }
    }
}
