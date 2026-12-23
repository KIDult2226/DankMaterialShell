import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const widget = readFileSync(new URL("../Modules/Lock/Widgets/LockAuthWidget.qml", import.meta.url), "utf8");

test("lock auth has a face unlock button wired to the face PAM lane", () => {
    assert.match(widget, /LockActionButton\s*\{\s*\n\s*id: faceButton/);
    assert.match(widget, /iconName: "face"/);
    assert.match(widget, /visible: root\.canUseFaceUnlock\(\)/);
    assert.match(widget, /enabled: visible && !\(root\.pam\?\.faceAuthenticating \?\? false\) && root\.showPasswordField/);
    assert.match(widget, /onClicked: root\.triggerFaceUnlock\(\)/);
    // The button is only shown when Gaze reports an enrolled face; password-only
    // or unenrolled installs must not render a dead button.
    assert.match(widget, /function canUseFaceUnlock\(\) \{\s*\n\s*return !demoMode && pam && \(pam\.faceAvailable \?\? false\)/);
    // Triggering it goes through retryFace, which clears stale scan messages and
    // restarts the independent Gaze lane without touching the password stack.
    assert.match(widget, /function triggerFaceUnlock\(\) \{[^}]*passwordField\.clear\(\);\s*\n\s*pam\.retryFace\(\);/s);
    // It must also be part of every action-row width and anchor chain so it
    // never overlaps the password text or the keyboard/security-key buttons.
    assert.match(widget, /if \(faceButton\.visible\)\s*\n\s*margin \+= faceButton\.width;/);
    assert.ok((widget.match(/faceButton\.visible \? faceButton\.left/g) || []).length >= 5);
});
