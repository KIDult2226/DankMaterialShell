import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Common as DCommon
import qs.DCommon.Widgets
import "ProcessColumns.js" as ProcessColumns
import "../../Services/ProcessSort.js" as ProcessSort

Rectangle {
    id: root

    required property var process
    property real rowHeight: ProcessListMetrics.rowHeight
    property bool isExpanded: false
    property bool groupOpen: false
    property bool firstInGroup: true
    property bool lastInGroup: true
    property var keyForwardTargets: []
    property bool isSelected: false
    readonly property string command: process?.command ?? ""
    readonly property string fullCommand: process?.fullCommand ?? command

    property var columns: ProcessColumns.DEFAULT_COLUMNS
    readonly property int childCount: process?.childCount ?? 0
    readonly property bool member: process?.memberOf !== undefined
    readonly property var appEntry: ProcessListMetrics.appEntry(process)
    readonly property string displayName: ProcessListMetrics.displayName(process, appEntry)

    // The part of a sideways-scrolling table that is on screen; the details stay inside it.
    property real detailX: 0
    property real detailWidth: -1

    signal actionRequested(string action)
    signal groupToggled
    signal expansionSettled
    signal clicked
    signal contextMenuRequested(real mouseX, real mouseY)

    readonly property bool visualFocus: activeFocus
    readonly property color surfaceColor: DCommon.Style.foregroundColor(DCommon.Style.cardSurface, DCommon.Style.isFloatingWindow(root))
    readonly property color contentColor: isSelected || visualFocus ? DCommon.Style.onSelectedContainer : DCommon.Style.onSurface
    readonly property color supportingContentColor: isSelected || visualFocus ? DCommon.Style.onSelectedContainer : DCommon.Style.onSurfaceVariant
    readonly property string uiFont: DCommon.Style.fontFor("ui")
    readonly property int uiWeight: DCommon.Style.fontWeightFor("ui")
    readonly property int uiTextRenderType: {
        switch (DCommon.Style.textRenderType) {
        case DCommon.Style.TextRenderType.Qt:
            return Text.QtRendering;
        case DCommon.Style.TextRenderType.Curve:
            return Text.CurveRendering;
        default:
            return Text.NativeRendering;
        }
    }
    readonly property int uiTextRenderQuality: {
        switch (DCommon.Style.textRenderQuality) {
        case DCommon.Style.TextRenderQuality.Low:
            return Text.LowRenderTypeQuality;
        case DCommon.Style.TextRenderQuality.Normal:
            return Text.NormalRenderTypeQuality;
        case DCommon.Style.TextRenderQuality.High:
            return Text.HighRenderTypeQuality;
        case DCommon.Style.TextRenderQuality.VeryHigh:
            return Text.VeryHighRenderTypeQuality;
        default:
            return Text.DefaultRenderTypeQuality;
        }
    }
    readonly property var tnumFeatures: ({
            "tnum": 1
        })

    readonly property real leadWidth: ProcessListMetrics.expanderWidth + (member ? ProcessListMetrics.appIconSize : 0) + ProcessListMetrics.appIconSize + Theme.spacingS
    readonly property real cellsWidth: columns.reduce((sum, id) => sum + ProcessListMetrics.columnWidth(id) + Theme.spacingXS, 0)
    readonly property bool paused: ProcessActions.isPaused(process)
    readonly property real nameWidth: Math.max(0, cells.width - leadWidth - Theme.spacingXS - cellsWidth - (paused ? Theme.iconSizeSmall + cells.spacing : 0))

    color: surfaceColor
    border.width: DCommon.Style.layerOutlineWidth
    border.color: DCommon.Style.outlineMedium
    radius: DCommon.Style.groupedListInnerRadius
    topLeftRadius: firstInGroup ? DCommon.Style.groupedListOuterRadius : radius
    topRightRadius: topLeftRadius
    bottomLeftRadius: lastInGroup ? DCommon.Style.groupedListOuterRadius : radius
    bottomRightRadius: bottomLeftRadius

    // Reused rows stay hidden in the pool so they cannot paint over live rows
    // while ScriptModel reorders a sample.
    ListView.onPooled: {
        root._pooled = true;
        root.visible = false;
        root.clearCellTip();
    }
    ListView.onReused: {
        root._pooled = false;
        root.visible = true;
        root.opacity = 1;
        root.clearCellTip();
    }
    property bool _pooled: false
    property string _tipText: ""
    property var _tipCell: null

    height: root.rowHeight + (isExpanded && details.item ? details.item.implicitHeight + Theme.spacingXS + Theme.spacingS : 0)
    // No clip: a clip rectangle that changes every frame makes the scene graph rebatch the whole strip each frame.
    // The open row draws over the rows sliding out from under its strip instead.
    z: height > rowHeight ? 1 : 0

    // Opening one strip closes another; animating both shows where the selection went.
    Behavior on height {
        NumberAnimation {
            id: heightSlide
            duration: Theme.expressiveDurations.expressiveDefaultSpatial
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.expressiveCurves.expressiveDefaultSpatial
            onRunningChanged: {
                if (running)
                    return;
                Qt.callLater(details.release);
                if (root.isExpanded)
                    root.expansionSettled();
            }
        }
    }

    onIsExpandedChanged: {
        if (isExpanded)
            return;
        details.keepAlive = true;
        Qt.callLater(details.release);
    }
    Accessible.role: Accessible.ListItem
    Accessible.selected: isSelected
    Accessible.name: paused ? nameText.text + ", " + I18n.tr("Paused", "process state: stopped by the user") : nameText.text
    Accessible.description: fullCommand

    Rectangle {
        anchors.fill: parent
        topLeftRadius: root.topLeftRadius
        topRightRadius: root.topRightRadius
        bottomLeftRadius: root.bottomLeftRadius
        bottomRightRadius: root.bottomRightRadius
        color: Theme.selectedContainer
        visible: root.isSelected || root.visualFocus
    }

    Rectangle {
        anchors.fill: parent
        topLeftRadius: root.topLeftRadius
        topRightRadius: root.topRightRadius
        bottomLeftRadius: root.bottomLeftRadius
        bottomRightRadius: root.bottomRightRadius
        color: DCommon.Style.withAlpha(root.contentColor, DCommon.Style.stateLayerHover)
        visible: rowMouse.containsMouse && !root.isSelected && !root.visualFocus
    }

    MouseArea {
        id: rowMouse
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor

        function updateCellTip(mouseX, mouseY) {
            if (!containsMouse || mouseY >= root.rowHeight) {
                root.clearCellTip();
                return;
            }
            for (let i = 0; i < cells.children.length; ++i) {
                const item = cells.children[i];
                if (!item || !item.isCell || !item.absent)
                    continue;
                const left = cells.x + item.x;
                if (mouseX >= left && mouseX <= left + item.width) {
                    if (root._tipCell === item)
                        return;
                    root._tipCell = item;
                    root._tipText = ProcessListMetrics.absentTip(item.modelData, root.process);
                    return;
                }
            }
            root.clearCellTip();
        }
        onPositionChanged: mouse => updateCellTip(mouse.x, mouse.y)
        onExited: root.clearCellTip()
        onContainsMouseChanged: {
            if (!containsMouse)
                root.clearCellTip();
        }
        onClicked: mouse => {
            if (mouse.button === Qt.RightButton)
                root.contextMenuRequested(mouse.x, mouse.y);
            else
                root.clicked();
        }
    }

    function clearCellTip() {
        if (root._tipText.length > 0) {
            root._tipText = "";
            root._tipCell = null;
        }
    }

    Keys.forwardTo: root.keyForwardTargets

    Loader {
        id: expandButton
        readonly property real buttonSize: Theme.spacingL + Theme.spacingXS
        anchors.left: parent.left
        anchors.leftMargin: (Theme.spacingL + ProcessListMetrics.expanderWidth - buttonSize) / 2
        y: (root.rowHeight - height) / 2
        width: buttonSize
        height: buttonSize
        active: root.childCount > 0 && (root.process?.children?.length ?? 0) > 0
        visible: active
        sourceComponent: DActionButton {
            activeFocusOnTab: false
            buttonSize: expandButton.buttonSize
            iconSize: Theme.iconSizeSmall
            iconName: I18n.isRtl ? "chevron_left" : "chevron_right"
            rotation: root.groupOpen ? (I18n.isRtl ? -90 : 90) : 0
            tooltipText: root.groupOpen ? I18n.tr("Collapse") : I18n.tr("Expand")
            onClicked: root.groupToggled()
        }
    }

    Row {
        id: cells
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: Theme.spacingL
        anchors.rightMargin: Theme.spacingL
        height: root.rowHeight
        spacing: Theme.spacingXS
        opacity: root.paused ? Theme.pendingOpacity : 1

        Item {
            width: root.leadWidth
            height: root.rowHeight

            ProcessAppIcon {
                anchors.right: parent.right
                anchors.rightMargin: Theme.spacingS
                anchors.verticalCenter: parent.verticalCenter
                process: root.process
                appEntry: root.appEntry
            }
        }

        Loader {
            active: root.paused
            visible: active
            height: root.rowHeight
            sourceComponent: DIcon {
                name: "pause"
                size: Theme.iconSizeSmall
                color: root.supportingContentColor
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        Text {
            id: nameText
            width: root.nameWidth
            height: root.rowHeight
            verticalAlignment: Text.AlignVCenter
            text: root.childCount > 0 ? root.displayName + " (" + (root.childCount + 1) + ")" : root.displayName
            font.pixelSize: Theme.fontSizeMedium
            font.family: root.uiFont
            font.weight: root.uiWeight
            renderType: root.uiTextRenderType
            renderTypeQuality: root.uiTextRenderQuality
            color: root.contentColor
            textFormat: Text.PlainText
            maximumLineCount: 1
            elide: Text.ElideRight
        }

        Repeater {
            model: root.columns

            Text {
                id: cell

                required property string modelData
                property bool isCell: true
                readonly property var col: ProcessColumns.column(modelData) ?? ({})
                readonly property var rawValue: ProcessSort.rawValue(modelData, root.process ?? ({}))
                readonly property string raw: ProcessColumns.formatRaw(modelData, root.process ?? ({}), rawValue)
                readonly property bool absent: rawValue === null
                readonly property bool waiting: absent && DgopService.unlockLoading
                readonly property bool zero: !cell.absent && rawValue === 0

                width: ProcessListMetrics.columnWidth(modelData)
                height: root.rowHeight
                rightPadding: Theme.spacingS
                verticalAlignment: Text.AlignVCenter
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
                maximumLineCount: 1
                font.pixelSize: Theme.fontSizeSmall
                font.family: root.uiFont
                font.weight: root.uiWeight
                font.features: root.tnumFeatures
                renderType: root.uiTextRenderType
                renderTypeQuality: root.uiTextRenderQuality
                color: cell.absent || cell.zero ? Theme.surfaceVariantText : cell.col.meter ? root.contentColor : root.supportingContentColor
                text: cell.waiting ? "" : cell.absent ? "—" : cell.modelData === "nice" ? ProcessActions.priorityPreset(Number(cell.raw)).label : cell.modelData === "status" ? ProcessListMetrics.statusLabel(cell.raw) : cell.raw
            }
        }
    }

    Loader {
        id: rowTipLoader
        active: root._tipText.length > 0
        sourceComponent: DTooltipHost {
            text: root._tipText
            multiline: true
            target: root._tipCell ?? root
            hoverArea: rowMouse
        }
    }

    Loader {
        id: details
        x: root.detailX + Theme.spacingL
        width: (root.detailWidth >= 0 ? root.detailWidth : root.width) - Theme.spacingL * 2
        anchors.top: parent.top
        anchors.topMargin: root.rowHeight + Theme.spacingXS
        // Kept while the row slides closed, released on a later event loop turn: releasing it changes root.height,
        // so a binding that read height or the slide state here looped.
        property bool keepAlive: false
        active: root.isExpanded || keepAlive
        asynchronous: true

        function release() {
            if (!heightSlide.running)
                keepAlive = false;
        }
        opacity: root.isExpanded ? 1 : 0

        Behavior on opacity {
            NumberAnimation {
                duration: Theme.expressiveDurations.expressiveDefaultSpatial
                easing.type: Easing.BezierSpline
                easing.bezierCurve: Theme.expressiveCurves.expressiveDefaultSpatial
            }
        }

        sourceComponent: ProcessDetailStrip {
            process: root.process
            onActionRequested: action => root.actionRequested(action)
        }
    }
}
