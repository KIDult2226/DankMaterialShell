import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const source = readFileSync(new URL("../Services/NiriService.qml", import.meta.url), "utf8");

test("SSD snap-picker and interactive-move events are parsed and re-emitted", () => {
    // Compositor events used by Dux Zones; unknown/compat builds simply never send them.
    assert.match(source, /case 'SsdZonePickerRequested':\s*\n\s*root\.ssdZonePickerRequested\(event\.SsdZonePickerRequested \|\| \{\}\);/);
    assert.match(source, /case 'InteractiveMove':\s*\n\s*root\.interactiveMove\(event\.InteractiveMove \|\| \{\}\);/);

    assert.match(source, /signal ssdZonePickerRequested\(var payload\)/);
    assert.match(source, /signal interactiveMove\(var payload\)/);
});

test("event payloads are forwarded untouched", () => {
    // The shell maps the fields, so the service must not drop or rename the payload.
    const picker = source.match(/case 'SsdZonePickerRequested':[\s\S]{0,200}?\n\s*break;/)[0];
    assert.match(picker, /event\.SsdZonePickerRequested/);
    const move = source.match(/case 'InteractiveMove':[\s\S]{0,200}?\n\s*break;/)[0];
    assert.match(move, /event\.InteractiveMove/);
});
