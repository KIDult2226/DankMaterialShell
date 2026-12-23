import QtQuick
import qs.Common

// Small self-contained animated gesture illustration used by the fixed
// touch-gesture guide. Tap/click the demo (or its row) to replay it.
Item {
    id: root

    property string kind: "columns"
    property int fingerCount: 3
    property real progress: 0
    readonly property color accent: Theme.primary
    readonly property color cardColor: Theme.surfaceContainerHigh
    readonly property color windowColor: Theme.primary
    readonly property color lineColor: Theme.outlineVariant
    readonly property real t: progress

    implicitWidth: 282
    implicitHeight: 156
    clip: true

    function replay() {
        progress = 0;
        anim.restart();
    }

    SequentialAnimation {
        id: anim

        loops: Animation.Infinite

        NumberAnimation {
            target: root
            property: "progress"
            from: 0
            to: 1
            duration: 1100
            easing.type: Easing.InOutCubic
        }

        PauseAnimation {
            duration: 220
        }

        NumberAnimation {
            target: root
            property: "progress"
            from: 1
            to: 0
            duration: 760
            easing.type: Easing.InOutCubic
        }

        PauseAnimation {
            duration: 220
        }
    }

    Component.onCompleted: replay()

    function _windowRect() {
        switch (kind) {
        case "resize":
            return Qt.rect(50, 34, 88 + 116 * t, 78);
        case "fullscreen":
            return Qt.rect(54 - 40 * t, 42 - 24 * t, 150 + 70 * t, 78 + 42 * t);
        case "close":
            return Qt.rect(66, 38 + 30 * t, 150, 82);
        case "tap":
            return Qt.rect(64 + 18 * (t > 0.5 ? 1 : 0), 36, 150 - 36 * (t > 0.5 ? 1 : 0), 82);
        case "doubletap":
            return Qt.rect(8, 38, 160, 86);
        case "pinch":
            return Qt.rect(68, 40, 146, 82);
        default:
            return Qt.rect(60, 38, 162, 82);
        }
    }

    function _windowOpacity() {
        switch (kind) {
        case "close":
            return Math.max(0.12, 1 - 0.88 * t);
        case "pinch":
            return Math.max(0.22, 1 - 0.55 * t);
        default:
            return 1;
        }
    }

    function _fingerX(i, p) {
        const n = Math.max(1, fingerCount);
        const spread = 18;
        const center = 142;
        switch (kind) {
        case "columns":
            return center + (i - (n - 1) / 2) * spread + (p - 0.5) * 64;
        case "workspaces":
            return center + (i - (n - 1) / 2) * spread;
        case "resize":
            return center + (i - (n - 1) / 2) * spread + (p - 0.5) * 58;
        case "pinch": {
            const angle = -Math.PI * 0.75 + i * (Math.PI * 1.5 / Math.max(1, n - 1));
            const radius = 28 + 26 * p;
            return center + Math.cos(angle) * radius;
        }
        case "edge":
            return 14 + 64 * p;
        case "overview":
            return center;
        case "top":
            return 84 + 96 * (i % 2);
        default:
            return center + (i - (n - 1) / 2) * spread;
        }
    }

    function _fingerY(i, p) {
        const n = Math.max(1, fingerCount);
        switch (kind) {
        case "columns":
        case "resize":
        case "doubletap":
        case "tap":
            return 78 + (i % 2) * 22;
        case "workspaces":
            return 74 + (i - (n - 1) / 2) * 12 + (p - 0.5) * 60;
        case "fullscreen":
        case "close":
            return 86 + (i - (n - 1) / 2) * 10 + (p - 0.5) * 48;
        case "pinch": {
            const angle = -Math.PI * 0.75 + i * (Math.PI * 1.5 / Math.max(1, n - 1));
            const radius = 28 + 26 * p;
            return 84 + Math.sin(angle) * radius;
        }
        case "edge":
            return 82;
        case "overview":
            return 128 - 58 * p;
        case "top":
            return 8 + 48 * p;
        default:
            return 82;
        }
    }

    Rectangle {
        id: frame

        anchors.fill: parent
        radius: Theme.cornerRadiusM
        color: root.cardColor
        border.width: 1
        border.color: root.lineColor
        clip: true

        Rectangle {
            anchors.fill: parent
            anchors.margins: 10
            radius: 10
            color: Theme.surfaceContainerLowest
            border.width: 1
            border.color: root.lineColor

            // Columns for three-finger / edge column scrolling.
            Item {
                anchors.fill: parent
                visible: root.kind === "columns" || root.kind === "edge"

                Row {
                    id: demoColumns

                    spacing: 6
                    y: 18
                    x: -4 + (root.kind === "edge" ? Math.sin(root.t * Math.PI) * 20 : (root.t - 0.5) * 56)

                    Repeater {
                        model: 3

                        Rectangle {
                            required property int index

                            width: 64
                            height: 84
                            radius: 8
                            color: index === 1 ? Theme.withAlpha(root.accent, 0.75) : Theme.surfaceContainerHigh
                            border.width: 1
                            border.color: index === 1 ? root.accent : root.lineColor
                        }
                    }
                }
            }

            // Vertical workspace carousel.
            Item {
                anchors.fill: parent
                visible: root.kind === "workspaces"

                Column {
                    id: demoWorkspaces

                    spacing: 8
                    x: 28
                    y: 8 + (root.t - 0.5) * 58

                    Repeater {
                        model: 2

                        Rectangle {
                            required property int index

                            width: 186
                            height: 52
                            radius: 8
                            color: index === 0 ? Theme.withAlpha(root.accent, 0.55) : Theme.surfaceContainerHigh
                            border.width: 1
                            border.color: root.lineColor
                        }
                    }
                }
            }

            // Floating double-tap demo.
            Rectangle {
                visible: root.kind === "doubletap"
                x: 104 + 20 * root.t
                y: 30 + 18 * root.t
                width: 112
                height: 66
                radius: 8
                color: Theme.withAlpha(root.accent, 0.45)
                border.width: 1
                border.color: root.accent
            }

            // Main window preview for resize/fullscreen/close/tap/pinch.
            Rectangle {
                id: demoWindow

                readonly property var r: root._windowRect()

                visible: root.kind !== "columns" && root.kind !== "workspaces" && root.kind !== "edge" && root.kind !== "overview" && root.kind !== "top" && root.kind !== "doubletap"
                x: r.x
                y: r.y
                width: r.width
                height: r.height
                radius: 10
                opacity: root._windowOpacity()
                color: Theme.withAlpha(root.windowColor, 0.75)
                border.width: 1
                border.color: Theme.primary
            }

            // Pinch/expansion ring.
            Rectangle {
                visible: root.kind === "pinch"
                anchors.centerIn: parent
                width: 42 + 70 * root.t
                height: width
                radius: width / 2
                color: "transparent"
                border.width: 2
                border.color: Theme.withAlpha(root.accent, 0.55)
            }

            // Bottom edge indicator / overview drawer.
            Item {
                anchors.fill: parent
                visible: root.kind === "overview"

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: 5
                    radius: 2.5
                    color: root.accent
                }

                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 10
                    spacing: 6
                    opacity: 0.25 + 0.75 * root.t
                    y: -(root.t * 34)

                    Repeater {
                        model: 3

                        Rectangle {
                            width: 50
                            height: 36
                            radius: 6
                            color: Theme.surfaceContainerHigh
                            border.width: 1
                            border.color: root.accent
                        }
                    }
                }
            }

            // Fullscreen top-edge widgets (notifications left, quick tiles right).
            Item {
                anchors.fill: parent
                visible: root.kind === "top"

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.horizontalCenter
                    anchors.top: parent.top
                    anchors.margins: 8
                    height: 38 * root.t
                    radius: 8
                    color: Theme.withAlpha(root.accent, 0.55)
                    border.width: 1
                    border.color: root.accent
                    clip: true

                    Rectangle {
                        width: 68
                        height: 6
                        radius: 3
                        anchors.centerIn: parent
                        color: Theme.onPrimary
                    }
                }

                Rectangle {
                    anchors.left: parent.horizontalCenter
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 8
                    height: 38 * root.t
                    radius: 8
                    color: Theme.withAlpha(Theme.secondary, 0.55)
                    border.width: 1
                    border.color: Theme.secondary
                    clip: true

                    Row {
                        anchors.centerIn: parent
                        spacing: 4

                        Repeater {
                            model: 3

                            Rectangle {
                                width: 12
                                height: 12
                                radius: 3
                                color: Theme.onPrimary
                            }
                        }
                    }
                }
            }
        }

        // Touch point indicators.
        Repeater {
            model: root.fingerCount

            Rectangle {
                required property int index

                readonly property real fx: root._fingerX(index, root.t)
                readonly property real fy: root._fingerY(index, root.t)

                x: fx - width / 2
                y: fy - height / 2
                width: 18
                height: 18
                radius: 9
                color: Theme.withAlpha(Theme.onPrimary, 0.9)
                border.width: 2
                border.color: Theme.primary
                opacity: root.kind === "tap" || root.kind === "doubletap" ? 0.55 + 0.45 * Math.abs(Math.sin(root.t * Math.PI * 2)) : 0.9
            }
        }

        // Replay hint.
        Rectangle {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: 8
            width: 22
            height: 22
            radius: 11
            color: Theme.withAlpha(Theme.surfaceContainerHighest, 0.9)
            border.width: 1
            border.color: root.lineColor

            Rectangle {
                anchors.centerIn: parent
                width: 8
                height: 8
                radius: 2
                rotation: 45
                color: Theme.onSurfaceVariant
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: root.replay()
    }
}
