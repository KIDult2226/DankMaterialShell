.pragma library

// Keep the most frequently reopened bar popouts alive briefly after their first open.
// Cold-time construction still happens on the click; nothing is built at zero width.
const hotPopoutKeys = {
    "dankDash": true,
    "controlCenter": true,
    "notificationCenter": true
};

function unloadDelay(key, standardMs, hotMs) {
    return hotPopoutKeys[key] === true ? hotMs : standardMs;
}

function dueKeys(pending, now) {
    const due = [];
    for (const key in pending) {
        if (Object.prototype.hasOwnProperty.call(pending, key) && pending[key] <= now)
            due.push(key);
    }
    return due;
}

function nextDeadline(pending) {
    let next = null;
    for (const key in pending) {
        if (!Object.prototype.hasOwnProperty.call(pending, key))
            continue;
        const deadline = pending[key];
        if (next === null || deadline < next)
            next = deadline;
    }
    return next;
}
