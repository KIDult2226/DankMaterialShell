import QtQuick
import Quickshell.Widgets
import qs.Common
import qs.DCommon.Common as DCommon
import qs.Modules.Sysmon

Item {
    id: root

    property var process: null
    property var appEntry: null
    property color fallbackColor: Theme.chipSurfaceNested
    property color textColor: Theme.surfaceVariantText
    property real radius: Theme.cornerRadiusXS
    property real fontSize: Theme.fontSizeSmall
    property bool mipmap: false
    property bool halo: false

    implicitWidth: ProcessListMetrics.appIconSize
    implicitHeight: implicitWidth

    readonly property string iconSource: ProcessListMetrics.appIcon(root.process, root.appEntry)
    readonly property bool iconReady: iconLoader.status === Loader.Ready && iconLoader.item && iconLoader.item.status === Image.Ready

    Loader {
        id: iconLoader
        anchors.fill: parent
        active: root.iconSource.length > 0
        sourceComponent: IconImage {
            anchors.fill: parent
            source: root.iconSource
            backer.sourceSize: {
                const size = DCommon.Paths.iconLoadSize(root.iconSource, root.width, Screen.devicePixelRatio);
                return Qt.size(size, size);
            }
            smooth: true
            mipmap: root.mipmap
            asynchronous: true
            visible: status === Image.Ready
        }
    }

    Rectangle {
        anchors.fill: parent
        visible: !root.iconReady
        radius: root.radius
        color: root.fallbackColor

        Text {
            anchors.centerIn: parent
            text: (root.process?.command ?? "").charAt(0).toUpperCase()
            font.pixelSize: root.fontSize
            font.family: DCommon.Style.fontFor("ui")
            font.weight: Theme.fontWeightMedium
            renderType: DCommon.Style.textRenderType === DCommon.Style.TextRenderType.Curve ? Text.CurveRendering : DCommon.Style.textRenderType === DCommon.Style.TextRenderType.Qt ? Text.QtRendering : Text.NativeRendering
            color: root.textColor
        }
    }
}
