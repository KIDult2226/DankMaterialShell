import QtQuick
import qs.Common

// Shared hit/selection feedback for every dock target. The icon dips under the
// pointer while the veil here and the sibling DockTapHalo ring fade in; an
// accepted activation completes the ring and fades it out on one continuous
// curve, with no fixed hold. Every animation runs from the current level, so a
// new press or tap can interrupt wherever it is.
Rectangle {
    id: root

    required property real iconSize
    required property bool pressed
    property bool round: false
    // 0..1 press/selection amount. Drives the veil here and DockTapHalo.level.
    property real level: 0
    // The dip is a render-only press answer; never the hit area or origin.
    property real dipLevel: 0
    readonly property real pressScale: Theme.reduceMotion ? 1 : 1 - 0.1 * dipLevel
    readonly property int pressInDuration: Theme.expressiveDurations.expressiveFastEffects
    readonly property int fadeOutDuration: Theme.expressiveDurations.expressiveEffects
    property int pulseRiseDuration: pressInDuration

    width: iconSize
    height: iconSize
    radius: round ? width / 2 : Math.max(Theme.cornerRadiusS, iconSize * 0.22)
    color: Theme.withAlpha(Theme.primary, Theme.stateLayerPressed * (Theme.reduceMotion ? 3 : (round ? 2.4 : 2)))
    opacity: Math.max(0, Math.min(1, level))
    visible: opacity > 0.001
    antialiasing: true

    Behavior on dipLevel {
        enabled: !Theme.reduceMotion
        NumberAnimation {
            duration: Timing.debounceShort
            easing.type: Easing.OutCubic
        }
    }

    onPressedChanged: {
        dipLevel = pressed ? 1 : 0;
        if (pressed) {
            press();
            return;
        }
        if (!pulse.running)
            release();
    }

    NumberAnimation {
        id: pressIn
        target: root
        property: "level"
        to: 1
        duration: root.pressInDuration
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
    }

    NumberAnimation {
        id: releaseOut
        target: root
        property: "level"
        to: 0
        duration: root.fadeOutDuration
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
    }

    // Quick taps finish to full first, then fade: one bell, no plateau.
    SequentialAnimation {
        id: pulse
        NumberAnimation {
            id: pulseRise
            target: root
            property: "level"
            to: 1
            duration: root.pulseRiseDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.expressiveCurves.expressiveFastEffects
        }
        NumberAnimation {
            target: root
            property: "level"
            from: 1
            to: 0
            duration: root.fadeOutDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.expressiveCurves.expressiveEffects
        }
    }

    function stopMotion() {
        pressIn.stop();
        releaseOut.stop();
        pulse.stop();
    }

    function press() {
        stopMotion();
        if (Theme.reduceMotion) {
            level = 1;
            return;
        }
        pressIn.from = level;
        pressIn.restart();
    }

    function release() {
        stopMotion();
        if (Theme.reduceMotion) {
            level = 0;
            return;
        }
        releaseOut.from = level;
        releaseOut.restart();
    }

    // Accepted activation. The rise lasts only as long as the level still
    // lacks, so a finger that lifts early still gets a complete ring that
    // fades from a drawn peak instead of jumping or pausing.
    function flash() {
        stopMotion();
        if (Theme.reduceMotion) {
            level = 0;
            return;
        }
        const remaining = Math.max(0, 1 - level);
        pulseRise.from = level;
        pulseRiseDuration = remaining > 0.001 ? Math.max(Timing.frame, Math.round(root.pressInDuration * remaining)) : 0;
        pulse.restart();
    }
}
