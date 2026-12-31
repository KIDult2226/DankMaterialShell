import QtQuick
import qs.Common

// Self-contained animated gesture illustration used by the fixed touch-gesture
// guide and corner shortcut card. Tap/click the demo (or its card) to replay it.
Item {
    id: root

    property string kind: "columns"
    property int fingerCount: 3
    property real progress: 0
    property bool outward: false
    readonly property color accent: Theme.primary
    readonly property color cardColor: Theme.surfaceContainerHigh
    readonly property color windowColor: Theme.primary
    readonly property color lineColor: Theme.outlineVariant
    readonly property real t: outward ? 1 - progress : progress
    // Base logical canvas matches the original 282x156 artwork and scales cleanly
    // inside both 2-column grid cards and full-width previews.
    readonly property real canvasWidth: 282
    readonly property real canvasHeight: 156
    readonly property real canvasScale: Math.min(Math.max(0.1, width / canvasWidth), Math.max(0.1, height / canvasHeight))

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
            duration: 1200
            easing.type: Easing.InOutCubic
        }

        PauseAnimation {
            duration: root.kind === "top" ? 1600 : 240
        }

        NumberAnimation {
            target: root
            property: "progress"
            from: 1
            to: 0
            duration: root.kind === "pinch" ? 780 : 0
            easing.type: Easing.InOutCubic
        }

        PauseAnimation {
            duration: 240
        }
    }

    Component.onCompleted: replay()

    function _isWindowOnlyKind() {
        return kind === "resize" || kind === "fullscreen" || kind === "close"
            || kind === "tap" || kind === "pinch";
    }

    function _windowRect() {
        switch (kind) {
        case "resize":
            return Qt.rect(50, 34, 88 + 116 * t, 78);
        case "fullscreen":
            return Qt.rect(54 - 40 * t, 42 - 24 * t, 150 + 70 * t, 78 + 42 * t);
        case "close":
            return Qt.rect(66, 38 + 20 * t, 150, 82);
        case "tap":
            return Qt.rect(64 + 18 * (t > 0.5 ? 1 : 0), 36, 150 - 36 * (t > 0.5 ? 1 : 0), 82);
        case "pinch":
            return Qt.rect(68, 40 + 10 * t, 146, 82);
        default:
            return Qt.rect(60, 38, 162, 82);
        }
    }

    function _windowScale() {
        switch (kind) {
        case "close":
            return 1 - 0.28 * t;
        case "pinch":
            return 1 - 0.26 * t;
        default:
            return 1;
        }
    }

    function _windowOpacity() {
        switch (kind) {
        case "close":
            return Math.max(0.08, 1 - 0.85 * t);
        case "pinch":
            return Math.max(0.14, 1 - 0.78 * t);
        default:
            return 1;
        }
    }

    function _fingerX(i, p) {
        const n = Math.max(1, fingerCount);
        const spread = 18;
        const center = 141;
        switch (kind) {
        case "columns":
            return center + (i - (n - 1) / 2) * spread + (p - 0.5) * 64;
        case "workspaces":
            return center + (i - (n - 1) / 2) * spread;
        case "holdmove": {
            const move = Math.max(0, (p - 0.35) / 0.65);
            return center - 34 + move * 72 + (i - (n - 1) / 2) * spread;
        }
        case "pinchoverview": {
            const angle = -Math.PI * 0.75 + i * (Math.PI * 1.5 / Math.max(1, n - 1));
            const radius = 50 - 28 * p;
            return center + Math.cos(angle) * radius;
        }
        case "resize":
            return center + (i - (n - 1) / 2) * spread + (p - 0.5) * 58;
        case "pinch": {
            const angle = -Math.PI * 0.75 + i * (Math.PI * 1.5 / Math.max(1, n - 1));
            const radius = 52 - 28 * p;
            return center + Math.cos(angle) * radius;
        }
        case "overviewclose2":
            return center + (i === 0 ? -12 : 12);
        case "overviewclose4":
            return center + (i - (n - 1) / 2) * 14;
        case "edge":
            return 18 + 62 * p;
        case "overview":
        case "bottomdouble":
        case "pilldock":
            return center;
        case "pillswitch":
            return center + 34 - 72 * p;
        case "bottomkbd":
            return center + (i === 0 ? -16 : 16);
        case "top":
            return center;
        case "corner": {
            const left = i % 2 === 0;
            return left ? (18 + 38 * p) : (264 - 38 * p);
        }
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
            return 78 + (i % 2) * 20;
        case "holdmove":
            return 82 + (i % 2) * 14;
        case "workspaces":
            return 74 + (i - (n - 1) / 2) * 12 + (p - 0.5) * 58;
        case "fullscreen":
            return 94 + (i - (n - 1) / 2) * 8 - 44 * p;
        case "close":
            return 58 + (i - (n - 1) / 2) * 8 + 48 * p;
        case "pinch":
        case "pinchoverview": {
            const angle = -Math.PI * 0.75 + i * (Math.PI * 1.5 / Math.max(1, n - 1));
            const radius = (kind === "pinchoverview" ? 50 : 52) - 28 * p;
            return 78 + Math.sin(angle) * radius;
        }
        case "overviewclose2":
            return 96 - 46 * p;
        case "overviewclose4":
            return 56 + 44 * p;
        case "edge":
            return 82;
        case "overview":
            return 134 - 58 * p;
        case "bottomdouble": {
            const first = Math.min(1, p * 2.2);
            const second = Math.max(0, (p - 0.45) / 0.55);
            const lift = p < 0.45 ? first * 28 : second * 58;
            return 136 - lift;
        }
        case "pilldock":
            return 134;
        case "pillswitch":
            return 132;
        case "bottomkbd":
            return 134 - 54 * p;
        case "top": {
            const first = Math.min(1, p / 0.30);
            const second = Math.max(0, Math.min(1, (p - 0.55) / 0.27));
            return 4 + 44 * (p < 0.45 ? first : second);
        }
        case "corner": {
            const top = i < 2;
            return top ? (18 + 30 * p) : (138 - 30 * p);
        }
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

        Item {
            id: stage

            width: root.canvasWidth
            height: root.canvasHeight
            anchors.centerIn: parent
            scale: root.canvasScale

            Rectangle {
                anchors.fill: parent
                anchors.margins: 10
                radius: 10
                color: Theme.surfaceContainerLowest
                border.width: 1
                border.color: root.lineColor
                clip: true

                // Columns for three-finger / edge column scrolling & pill switching.
                Item {
                    anchors.fill: parent
                    visible: root.kind === "columns" || root.kind === "edge" || root.kind === "pillswitch"

                    Row {
                        spacing: 6
                        y: 22
                        x: {
                            if (root.kind === "edge")
                                return 22 + Math.sin(root.t * Math.PI) * 20;
                            if (root.kind === "pillswitch")
                                return 32 - 70 * (root.t > 0.35 ? Math.min(1, (root.t - 0.35) / 0.5) : 0);
                            return 28 + (root.t - 0.5) * 56;
                        }

                        Repeater {
                            model: 3

                            Rectangle {
                                required property int index

                                width: 64
                                height: 82
                                radius: 8
                                color: {
                                    const activeIdx = root.kind === "pillswitch" && root.t > 0.55 ? 2 : 1;
                                    return index === activeIdx ? Theme.withAlpha(root.accent, 0.78) : Theme.surfaceContainerHigh;
                                }
                                border.width: 1
                                border.color: {
                                    const activeIdx = root.kind === "pillswitch" && root.t > 0.55 ? 2 : 1;
                                    return index === activeIdx ? root.accent : root.lineColor;
                                }
                            }
                        }
                    }

                    // Bottom pill for pill-switch demo.
                    Rectangle {
                        visible: root.kind === "pillswitch"
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 6
                        width: 68
                        height: 4
                        radius: 2
                        color: root.accent
                    }
                }

                // Vertical workspace carousel.
                Item {
                    anchors.fill: parent
                    visible: root.kind === "workspaces"

                    Column {
                        spacing: 8
                        x: 38
                        y: 12 + (root.t - 0.5) * 56

                        Repeater {
                            model: 2

                            Rectangle {
                                required property int index

                                width: 186
                                height: 52
                                radius: 8
                                color: index === 0 ? Theme.withAlpha(root.accent, 0.58) : Theme.surfaceContainerHigh
                                border.width: 1
                                border.color: root.lineColor
                            }
                        }
                    }
                }

                // 3-finger hold + swipe move window across columns.
                Item {
                    anchors.fill: parent
                    visible: root.kind === "holdmove"

                    Row {
                        anchors.centerIn: parent
                        spacing: 10

                        Repeater {
                            model: 3

                            Rectangle {
                                required property int index

                                width: 64
                                height: 78
                                radius: 8
                                color: index === 1 ? "transparent" : Theme.surfaceContainerHigh
                                border.width: 1
                                border.color: index === 1 ? Theme.withAlpha(root.accent, 0.45) : root.lineColor
                            }
                        }
                    }

                    Rectangle {
                        readonly property real move: Math.max(0, (root.t - 0.35) / 0.65)
                        x: 24 + move * 74
                        y: 29
                        width: 64
                        height: 78
                        radius: 8
                        color: Theme.withAlpha(root.accent, 0.82)
                        border.width: 1.5
                        border.color: root.accent
                        scale: root.t > 0.1 && root.t < 0.9 ? 1.05 : 1.0
                    }

                    Rectangle {
                        visible: root.t > 0.05 && root.t < 0.42
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 8
                        width: 56
                        height: 16
                        radius: 8
                        color: Theme.withAlpha(root.accent, 0.2)
                        border.width: 1
                        border.color: root.accent

                        Text {
                            anchors.centerIn: parent
                            text: "按住"
                            font.pixelSize: 10
                            color: root.accent
                        }
                    }
                }

                // 3-finger pinch to enter / spread to exit Overview.
                Item {
                    anchors.fill: parent
                    visible: root.kind === "pinchoverview"

                    Rectangle {
                        anchors.centerIn: parent
                        width: 210 - 110 * root.t
                        height: 106 - 46 * root.t
                        radius: 8
                        opacity: 1 - 0.65 * root.t
                        color: Theme.withAlpha(root.accent, 0.72)
                        border.width: 1
                        border.color: root.accent
                    }

                    Row {
                        anchors.centerIn: parent
                        spacing: 8
                        opacity: Math.max(0, (root.t - 0.2) / 0.8)
                        scale: 0.75 + 0.25 * root.t

                        Repeater {
                            model: 3

                            Rectangle {
                                required property int index

                                width: 62
                                height: 48
                                radius: 7
                                color: index === 1 ? Theme.withAlpha(root.accent, 0.72) : Theme.surfaceContainerHigh
                                border.width: 1
                                border.color: root.accent
                            }
                        }
                    }
                }

                // Overview card close (2-finger swipe up or 4/5-finger swipe down/pinch).
                Item {
                    anchors.fill: parent
                    visible: root.kind === "overviewclose2" || root.kind === "overviewclose4"

                    Row {
                        anchors.centerIn: parent
                        spacing: 10

                        Repeater {
                            model: 3

                            Rectangle {
                                required property int index

                                width: 64
                                height: 56
                                radius: 7
                                color: index === 1 ? Theme.withAlpha(root.accent, 0.82) : Theme.surfaceContainerHigh
                                border.width: 1
                                border.color: index === 1 ? root.accent : root.lineColor
                                opacity: index === 1 ? Math.max(0.08, 1 - 0.88 * root.t) : 0.85
                                scale: index === 1 ? (1 - 0.34 * root.t) : 1
                                transform: Translate {
                                    y: index === 1 ? (root.kind === "overviewclose2" ? -24 * root.t : 18 * root.t) : 0
                                }
                            }
                        }
                    }
                }

                // Floating double-tap demo.
                Rectangle {
                    visible: root.kind === "doubletap"
                    x: 104 + 20 * root.t
                    y: 28 + 16 * root.t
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

                    visible: root._isWindowOnlyKind()
                    x: r.x - 10
                    y: r.y - 10
                    width: r.width
                    height: r.height
                    radius: 10
                    scale: root._windowScale()
                    opacity: root._windowOpacity()
                    color: Theme.withAlpha(root.windowColor, 0.78)
                    border.width: 1
                    border.color: Theme.primary
                }

                // Pinch/expansion ring.
                Rectangle {
                    visible: root.kind === "pinch" || root.kind === "pinchoverview"
                    anchors.centerIn: parent
                    width: 104 - 52 * root.t
                    height: width
                    radius: width / 2
                    color: "transparent"
                    border.width: 2
                    border.color: Theme.withAlpha(root.accent, 0.55)
                }

                // Bottom edge indicator / continuous overview drawer.
                Item {
                    anchors.fill: parent
                    visible: root.kind === "overview"

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 5
                        width: 68
                        height: 4
                        radius: 2
                        color: root.accent
                    }

                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 12
                        spacing: 6
                        opacity: 0.25 + 0.75 * root.t
                        y: -(root.t * 34)

                        Repeater {
                            model: 3

                            Rectangle {
                                width: 52
                                height: 38
                                radius: 6
                                color: Theme.surfaceContainerHigh
                                border.width: 1
                                border.color: root.accent
                            }
                        }
                    }
                }

                // Fullscreen double bottom-edge swipe to Overview with hint.
                Item {
                    anchors.fill: parent
                    visible: root.kind === "bottomdouble"

                    Rectangle {
                        anchors.fill: parent
                        radius: 8
                        color: Theme.withAlpha(root.accent, 0.22)
                        border.width: 1
                        border.color: Theme.withAlpha(root.accent, 0.5)
                        opacity: 1 - Math.max(0, (root.t - 0.5) / 0.5)
                    }

                    // Transient pill + hint after 1st swipe.
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 5
                        width: 64
                        height: 4
                        radius: 2
                        color: root.accent
                        opacity: root.t > 0.12 && root.t < 0.75 ? 0.65 : 0
                    }

                    Rectangle {
                        visible: root.t > 0.15 && root.t < 0.62
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: parent.top
                        anchors.topMargin: 12
                        width: 112
                        height: 24
                        radius: 12
                        color: Theme.surfaceContainerHighest
                        border.width: 1
                        border.color: root.accent

                        Text {
                            anchors.centerIn: parent
                            text: "再上滑一次进入概览"
                            font.pixelSize: 10
                            color: Theme.onSurface
                        }
                    }

                    Row {
                        anchors.centerIn: parent
                        spacing: 6
                        opacity: Math.max(0, (root.t - 0.52) / 0.48)
                        scale: 0.8 + 0.2 * Math.max(0, (root.t - 0.52) / 0.48)

                        Repeater {
                            model: 3

                            Rectangle {
                                width: 56
                                height: 42
                                radius: 6
                                color: Theme.surfaceContainerHigh
                                border.width: 1
                                border.color: root.accent
                            }
                        }
                    }
                }

                // Pill long-press reveals Dock.
                Item {
                    anchors.fill: parent
                    visible: root.kind === "pilldock"

                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 6
                        width: 68
                        height: 4
                        radius: 2
                        color: root.accent
                        opacity: 1 - Math.max(0, (root.t - 0.45) / 0.25)
                    }

                    // Long-press expanding ring.
                    Rectangle {
                        visible: root.t > 0.05 && root.t < 0.55
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: -8
                        width: 18 + 30 * Math.min(1, root.t / 0.45)
                        height: width
                        radius: width / 2
                        color: "transparent"
                        border.width: 2
                        border.color: Theme.withAlpha(root.accent, 0.7)
                    }

                    Rectangle {
                        readonly property real show: Math.max(0, (root.t - 0.42) / 0.58)
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 8 - 30 * (1 - show)
                        opacity: show
                        width: 168
                        height: 30
                        radius: 10
                        color: Theme.surfaceContainerHighest
                        border.width: 1
                        border.color: root.accent

                        Row {
                            anchors.centerIn: parent
                            spacing: 8

                            Repeater {
                                model: 5

                                Rectangle {
                                    width: 18
                                    height: 18
                                    radius: 5
                                    color: Theme.withAlpha(root.accent, 0.55)
                                }
                            }
                        }
                    }
                }

                // Two-finger bottom-edge swipe up toggles virtual keyboard.
                Item {
                    anchors.fill: parent
                    visible: root.kind === "bottomkbd"

                    Rectangle {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: 8
                        anchors.bottomMargin: 6 - 50 * (1 - root.t)
                        height: 48
                        radius: 8
                        opacity: 0.2 + 0.8 * root.t
                        color: Theme.surfaceContainerHighest
                        border.width: 1
                        border.color: root.accent

                        Grid {
                            anchors.centerIn: parent
                            columns: 7
                            spacing: 4

                            Repeater {
                                model: 14

                                Rectangle {
                                    width: 18
                                    height: 12
                                    radius: 3
                                    color: Theme.withAlpha(root.accent, 0.45)
                                }
                            }
                        }
                    }
                }

                // Fullscreen top-edge double swipe reveals the top bar after a confirmation hint.
                Item {
                    anchors.fill: parent
                    visible: root.kind === "top"

                    readonly property real barShown: Math.max(0, Math.min(1, (root.t - 0.68) / 0.14))
                    readonly property real hintShown: root.t > 0.16 && root.t < 0.55
                        ? Math.min(1, (root.t - 0.16) / 0.06) * Math.min(1, (0.55 - root.t) / 0.06)
                        : 0

                    Rectangle {
                        id: topBarPreview

                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 8
                        height: 34 * parent.barShown
                        radius: 9
                        color: Theme.surfaceContainerHighest
                        border.width: 1
                        border.color: root.accent
                        opacity: parent.barShown
                        clip: true

                        Row {
                            anchors.centerIn: parent
                            spacing: 8

                            Repeater {
                                model: 3

                                Rectangle {
                                    required property int index

                                    width: index === 1 ? 62 : 44
                                    height: 18
                                    radius: 9
                                    color: index === 1 ? Theme.withAlpha(root.accent, 0.65) : Theme.withAlpha(root.accent, 0.22)
                                    border.width: 1
                                    border.color: index === 1 ? root.accent : Theme.withAlpha(root.accent, 0.45)
                                }
                            }
                        }
                    }

                    Rectangle {
                        visible: parent.hintShown > 0
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: parent.top
                        anchors.topMargin: 14
                        opacity: parent.hintShown
                        width: 128
                        height: 24
                        radius: 12
                        color: Theme.surfaceContainerHighest
                        border.width: 1
                        border.color: root.accent

                        Text {
                            anchors.centerIn: parent
                            text: "再下滑一次显示顶栏"
                            font.pixelSize: 10
                            color: Theme.onSurface
                        }
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.top: parent.top
                        anchors.topMargin: 48
                        text: "顶栏停留 5 秒 · 可点胶囊"
                        font.pixelSize: 10
                        color: Theme.onSurfaceVariant
                        opacity: parent.barShown
                    }
                }

                // Four-corner 45-degree diagonal inward swipe preview.
                Item {
                    anchors.fill: parent
                    visible: root.kind === "corner"

                    Repeater {
                        model: 4

                        Rectangle {
                            required property int index

                            readonly property bool isLeft: index % 2 === 0
                            readonly property bool isTop: index < 2

                            x: isLeft ? 6 : parent.width - width - 6
                            y: isTop ? 6 : parent.height - height - 6
                            width: 44
                            height: 34
                            radius: 6
                            color: Theme.withAlpha(root.accent, 0.14 + 0.25 * root.t)
                            border.width: 1
                            border.color: Theme.withAlpha(root.accent, 0.75)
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
                    color: Theme.withAlpha(Theme.onPrimary, 0.92)
                    border.width: 2
                    border.color: Theme.primary
                    opacity: root.kind === "tap" || root.kind === "doubletap"
                        ? Math.abs(Math.sin(root.t * Math.PI * (root.kind === "doubletap" ? 2 : 1)))
                        : 0.92
                }
            }

            // Replay hint badge.
            Rectangle {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 8
                width: 20
                height: 20
                radius: 10
                color: Theme.withAlpha(Theme.surfaceContainerHighest, 0.9)
                border.width: 1
                border.color: root.lineColor

                Rectangle {
                    anchors.centerIn: parent
                    width: 7
                    height: 7
                    radius: 1.5
                    rotation: 45
                    color: Theme.onSurfaceVariant
                }
            }
        }
    }

    MouseArea {
        anchors.fill: parent
        onClicked: root.replay()
    }
}
