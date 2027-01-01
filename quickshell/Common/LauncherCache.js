.pragma library

var VERSION = 1;

// Exact identity of what the cached launcher sections were built from. Names and icons can
// change when a desktop file is edited or overridden, not only when an app is installed.
function fingerprint(apps, sortAlphabetically) {
    var rows = (apps || []).map(function(app) {
        return [
            app.id || "",
            app.name || "",
            app.genericName || "",
            app.comment || "",
            app.icon || "",
            app.execString || "",
            app.categories ? app.categories.join(";") : "",
            app.isCore ? "1" : "0"
        ];
    });
    rows.sort(function(a, b) {
        var ka = a.join("\u001f");
        var kb = b.join("\u001f");
        return ka < kb ? -1 : (ka > kb ? 1 : 0);
    });
    return JSON.stringify({
        version: VERSION,
        sort: !!sortAlphabetically,
        apps: rows
    });
}

// Legacy caches are bare arrays and carry no identity, so they cannot be proven current.
function parse(text, currentFingerprint) {
    if (!text || !String(text).trim() || typeof currentFingerprint !== "string" || currentFingerprint.length === 0)
        return null;
    try {
        var cached = JSON.parse(text);
        if (!cached || Array.isArray(cached) || cached.version !== VERSION)
            return null;
        if (cached.fingerprint !== currentFingerprint)
            return null;
        if (!Array.isArray(cached.sections) || cached.sections.length === 0)
            return null;
        return cached.sections;
    } catch (e) {
        return null;
    }
}

function serialize(sections, currentFingerprint) {
    return JSON.stringify({
        version: VERSION,
        fingerprint: currentFingerprint,
        sections: sections || []
    });
}
