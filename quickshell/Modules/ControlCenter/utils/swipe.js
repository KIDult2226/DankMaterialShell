.pragma library
.import "../../../DCommon/Widgets/ScrollConstants.js" as Scroll

// How far the page follows the finger past either end; the rest is rubber band.
function overscrolled(value, last, rate) {
    if (value < 0)
        return value * rate;
    if (value > last)
        return last + (value - last) * rate;
    return value;
}

// Recycle an expired point on a steady swipe instead of rebuilding the trace.
function addSample(samples, travel, now) {
    let point;
    while (samples.length && now - samples[0].time >= Scroll.velocitySampleWindowMs)
        point = samples.shift();
    if (!point)
        point = {};
    point.x = travel;
    point.time = now;
    samples.push(point);
    return samples;
}

// A pause before release can make the beginning of the trace stale.
function velocity(samples, now) {
    const newest = samples[samples.length - 1];
    if (!newest || now - newest.time >= Scroll.velocitySampleWindowMs)
        return 0;
    let i = 0;
    while (now - samples[i].time >= Scroll.velocitySampleWindowMs)
        i++;
    const oldest = samples[i];
    const span = newest.time - oldest.time;
    return span > 0 ? (newest.x - oldest.x) / span * 1000 : 0;
}

// The page a released swipe lands on. A flick beats how far the finger got, the direction is
// the reading direction, and either end keeps the page it is already on.
function settlePage(currentIndex, count, travel, stride, velocity, isRtl, flickVelocity, distance) {
    const last = Math.max(0, count - 1);
    const flick = Math.abs(velocity) > flickVelocity;
    if (!flick && Math.abs(travel) <= stride * distance)
        return Math.max(0, Math.min(last, currentIndex));
    const toward = flick ? velocity : travel;
    const step = Math.sign(isRtl ? -toward : toward);
    return Math.max(0, Math.min(last, currentIndex - step));
}
