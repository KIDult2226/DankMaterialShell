import QtQuick
import qs.Common
import qs.Modules.Frame

// Cutout edges sit 1px off-screen: on the screen edge itself the SDF antialiasing draws a faint line.
FrameBorder {
    // Full-screen mode (empty corner) keeps the single-overlay lock screen
    // behavior. Corner mode paints one corner in a small window and extends
    // the box past the other sides so only the near corner arc is evaluated.
    property string corner: ""
    property real extent: 0

    readonly property bool cornerOnly: corner !== "" && extent > 0
    readonly property bool topCorner: corner === "topLeft" || corner === "topRight"
    readonly property bool leftCorner: corner === "topLeft" || corner === "bottomLeft"
    readonly property real farInset: -extent * 4

    cutoutTopInset: !cornerOnly ? -1 : topCorner ? -1 : farInset
    cutoutBottomInset: !cornerOnly ? -1 : topCorner ? farInset : -1
    cutoutLeftInset: !cornerOnly ? -1 : leftCorner ? -1 : farInset
    cutoutRightInset: !cornerOnly ? -1 : leftCorner ? farInset : -1
    cutoutRadius: Math.min(SettingsData.screenCornerRadius, ShellLayout.screenCornerLimit) + 1
    borderColor: Theme.screenOffColor
}
