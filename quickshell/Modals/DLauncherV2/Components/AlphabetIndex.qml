pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Widgets

// Right-edge letter strip: press or drag to jump between app sections.
Item {
    id: root

    property var letters: []
    property string activeLetter: ""

    signal letterActivated(string letter)
    signal interactionFinished

    readonly property int letterCount: letters ? letters.length : 0
    readonly property real padding: Theme.spacingXS
    readonly property real idealLetterHeight: Theme.iconSizeSmall + Theme.spacingXS
    readonly property real letterHeight: letterCount > 0 ? Math.max(1, (height - padding * 2) / letterCount) : 0
    readonly property real letterPixelSize: Math.max(9, Math.min(Theme.fontSizeSmall, letterHeight - 2))

    // Fingers need this much width even when the launcher is narrow.
    implicitWidth: Math.max(32, Theme.buttonHeightXS)
    implicitHeight: letterCount * idealLetterHeight + padding * 2
    clip: true
    visible: letterCount > 0

    Rectangle {
        anchors.fill: parent
        radius: Theme.fullRadius(width, height)
        color: Theme.foregroundColor(Theme.chipSurface, Theme.isFloatingWindow(root))
        opacity: 0.92
        border.width: Theme.layerOutlineWidth
        border.color: Theme.outlineMedium
    }

    Column {
        id: letterColumn
        x: 0
        y: root.padding
        width: root.width

        Repeater {
            model: root.letters

            Item {
                id: letterCell
                required property var modelData

                readonly property bool isActive: root.activeLetter !== "" && root.activeLetter === modelData
                readonly property string letter: String(modelData)

                width: letterColumn.width
                height: root.letterHeight

                Rectangle {
                    anchors.centerIn: parent
                    width: Math.max(root.letterHeight, Theme.iconSizeSmall)
                    height: width
                    radius: width / 2
                    color: Theme.primaryContainer
                    opacity: letterCell.isActive ? 1 : 0
                    scale: letterCell.isActive ? 1 : 0.5

                    Behavior on opacity {
                        NumberAnimation {
                            duration: Theme.shorterDuration
                            easing.type: Easing.OutCubic
                        }
                    }

                    Behavior on scale {
                        NumberAnimation {
                            duration: Theme.shorterDuration
                            easing.type: Easing.OutBack
                            easing.overshoot: 2.4
                        }
                    }
                }

                StyledText {
                    id: letterLabel
                    anchors.centerIn: parent
                    text: letterCell.letter
                    font.pixelSize: root.letterPixelSize
                    font.weight: letterCell.isActive ? Theme.fontWeightBold : Theme.fontWeightMedium
                    color: letterCell.isActive ? Theme.onPrimaryContainer : Theme.onSurfaceVariant
                    scale: letterCell.isActive ? 1.35 : 1

                    Behavior on scale {
                        NumberAnimation {
                            duration: Theme.shorterDuration
                            easing.type: Easing.OutBack
                            easing.overshoot: 2.4
                        }
                    }

                    Behavior on color {
                        ColorAnimation {
                            duration: Theme.shorterDuration
                        }
                    }
                }
            }
        }
    }

    MouseArea {
        id: touchArea
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        preventStealing: true
        cursorShape: Qt.PointingHandCursor

        property string lastLetter: ""

        onPressed: mouse => {
            lastLetter = "";
            root._notify(root._letterAt(mouse.y));
        }
        onPositionChanged: mouse => {
            if (pressed)
                root._notify(root._letterAt(mouse.y));
        }
        onReleased: {
            lastLetter = "";
            root.interactionFinished();
        }
        onCanceled: {
            lastLetter = "";
            root.interactionFinished();
        }
    }

    function _letterAt(y) {
        if (letterCount === 0 || letterHeight <= 0)
            return "";
        var index = Math.floor((y - padding) / letterHeight);
        index = Math.max(0, Math.min(letterCount - 1, index));
        return String(letters[index]);
    }

    function _notify(letter) {
        if (!letter || letter === touchArea.lastLetter)
            return;
        touchArea.lastLetter = letter;
        root.letterActivated(letter);
    }
}
