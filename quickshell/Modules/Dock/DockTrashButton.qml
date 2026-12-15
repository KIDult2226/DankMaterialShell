import QtQuick
import Quickshell.Widgets
import qs.Common
import qs.Services
import qs.DCommon.Common as DCommon
import qs.DCommon.Widgets
import "../../Common/settings/DockConfig.js" as DockConfig

Item {
    id: root
    required property var options

    clip: false

    property var dockApps: null
    property var contextMenu: null
    property var parentDockScreen: null
    property real actualIconSize: 40
    readonly property real iconLoadScale: DockConfig.iconLoadScale(dockApps?.surfaceContext?.config, options)
    readonly property real hoverAnimOffset: hoverBounce.offset
    readonly property real hoverIconScale: root.options?.enlargeOnHover && root.isHovered ? (root.options?.enlargePercentage ?? 125) / 100 : 1

    DockHoverBounce {
        id: hoverBounce
        hovered: root.isHovered
        suppressed: mouseArea.pressed
        barHosted: root.dockApps?.barHosted ?? false
        position: root.options.position
        distance: root.actualIconSize
    }

    // Touch taps latch Qt's synthesized mouse hover; real pointing devices only.
    HoverHandler {
        id: pointerHover
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
    }
    readonly property bool isHovered: pointerHover.hovered && !dockApps?.touchOwner
    readonly property bool showTooltip: isHovered
    readonly property string tooltipText: TrashService.isEmpty ? I18n.tr("Trash", "noun, trash can dock button tooltip and widget name") : (I18n.tr("Trash") + " (" + TrashService.count + ")")

    readonly property bool isVertical: root.options.position === SettingsData.Position.Left || root.options.position === SettingsData.Position.Right

    function activate() {
        TrashService.openTrash(root.options);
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
                    root.contextMenu?.showForButton(root, root.height, root.parentDockScreen, root.dockApps);
                    return;
                }
                feedback.flash();
                root.activate();
            }
        }

        onClicked: mouse => {
            switch (mouse.button) {
            case Qt.LeftButton:
                feedback.flash();
                TrashService.openTrash(root.options);
                break;
            case Qt.RightButton:
                if (contextMenu)
                    contextMenu.showForButton(root, root.height, parentDockScreen, dockApps);
                break;
            }
        }
    }

    Item {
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
            width: actualIconSize - 4
            height: actualIconSize - 4
            scale: root.hoverIconScale
            transform: Scale {
                origin.x: iconSlot.width / 2
                origin.y: iconSlot.height / 2
                xScale: feedback.pressScale
                yScale: xScale
            }

            readonly property string iconPath: Paths.resolveIconPath(TrashService.isEmpty ? "user-trash" : "user-trash-full")

            IconImage {
                id: trashIcon
                anchors.fill: parent
                source: parent.iconPath
                backer.sourceSize: {
                    const size = root.iconLoadScale > 1 ? DCommon.Paths.iconSourceSize(trashIcon.source, trashIcon.actualSize, Screen.devicePixelRatio, root.iconLoadScale) : DCommon.Paths.iconLoadSize(trashIcon.source, trashIcon.actualSize, Screen.devicePixelRatio);
                    return Qt.size(size, size);
                }
                smooth: true
                mipmap: true
                asynchronous: true
                visible: status === Image.Ready
            }

            DIcon {
                anchors.centerIn: parent
                visible: parent.iconPath === "" || trashIcon.status !== Image.Ready
                name: "delete"
                size: actualIconSize - 8
                color: TrashService.isEmpty ? Theme.surfaceText : Theme.primary
                smoothTransform: root.iconLoadScale > 1
            }

            DockPressFeedback {
                id: feedback
                anchors.centerIn: parent
                iconSize: root.actualIconSize - 4
                round: true
                pressed: mouseArea.pressed || (touchHandler.pressed && !touchHandler.moved)
            }
        }
    }
}
