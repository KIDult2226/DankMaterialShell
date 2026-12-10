import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

// The placeholder must be visible on the first frame and must only start fading
// after the compositor has been told to reveal the real window: otherwise the
// client pokes out from behind the card ("真窗口比动画更早出现").
const service = readFileSync(new URL("../Services/SessionService.qml", import.meta.url), "utf8");
const niri = readFileSync(new URL("../Services/NiriService.qml", import.meta.url), "utf8");
const surface = readFileSync(new URL("../Modules/Launch/LaunchPlaceholderSurface.qml", import.meta.url), "utf8");

function body(source, startMarker, endMarker) {
    const start = source.indexOf(startMarker);
    assert.ok(start >= 0, `${startMarker} not found`);
    const end = source.indexOf(endMarker, start + startMarker.length);
    assert.ok(end > start, `end of ${startMarker} not found`);
    return source.slice(start, end);
}

test("compositor reveal is issued from SessionService", () => {
    assert.match(niri, /function requestFinishLaunchPlaceholder\(windowId\)/);
    assert.match(niri, /"FinishLaunchPlaceholder"/);
    const reveal = body(service, "function revealLaunchPlaceholderWindow()", "\n    }");
    assert.match(reveal, /NiriService\.requestFinishLaunchPlaceholder\(root\.launchPlaceholderWindowId\)/);
    // A timeout or failure still releases the compositor's hold.
    const finish = body(service, "function finishLaunchPlaceholder()", "\n    }");
    assert.match(finish, /requestFinishLaunchPlaceholder/);
});

test("the card fades only after the reveal, never before", () => {
    const revealFade = body(surface, "function revealAndFade()", "\n    }");
    const revealIndex = revealFade.indexOf("revealLaunchPlaceholderWindow");
    const fadeIndex = revealFade.indexOf("fadeTimer.restart");
    assert.ok(revealIndex >= 0, "reveal call missing");
    assert.ok(fadeIndex > revealIndex, "fade must come after the reveal");
    // And the reveal requires the morph to have finished.
    assert.match(revealFade, /progress < 0\.999/);
});

test("the card is visible on the first frame (takeoff), not waiting invisible", () => {
    assert.match(surface, /property real takeoff: 0/);
    assert.match(surface, /takeoffAnimation\.restart\(\)/);
    assert.match(surface, /Math\.max\(root\.takeoff \* 0\.55, root\.yProgress \* 5\)/);
    assert.match(surface, /scale: 0\.9 \+ 0\.1 \* root\.takeoff/);
});

test("launch hint aliases cover wrapper scripts", () => {
    const hint = body(service, "function _launchHintData(", "\n    }");
    for (const key of ["startupWMClass", "execString", "desktopEntry.exec", "cmdBase"])
        assert.ok(hint.includes(key), `alias source ${key} missing`);
});
