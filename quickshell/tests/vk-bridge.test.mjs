import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const fcitx = readFileSync(new URL("../Services/Fcitx5Service.qml", import.meta.url), "utf8");
const dms = readFileSync(new URL("../Services/DMSService.qml", import.meta.url), "utf8");
const go = readFileSync(new URL("../../core/internal/server/fcitx5/vk.go", import.meta.url), "utf8");

test("Fcitx5Service exposes the virtual keyboard API", () => {
    for (const fn of ["vkSetActive", "vkSelectCandidate", "vkPrevPage", "vkNextPage", "vkProcessKey"])
        assert.match(fcitx, new RegExp("function " + fn + "\\("), fn + " missing");
    for (const prop of ["preeditText", "candidates", "candidateCursor", "candidatesHasPrev", "candidatesHasNext", "vkVisible", "activeIM"])
        assert.match(fcitx, new RegExp("property (?:var |int |bool |string )?" + prop), prop + " missing");
    assert.match(fcitx, /signal vkVisibilityRequested\(bool visible\)/);
});

test("candidate state is applied from composer events", () => {
    for (const field of ["preedit", "caret", "candidates", "cursor", "hasPrev", "hasNext", "im", "visible"])
        assert.match(fcitx, new RegExp("data\\." + field), field + " not mapped");
});

test("DMSService routes the fcitx5.vk subscription", () => {
    assert.match(dms, /signal fcitx5VkEvent\(var data\)/);
    assert.match(dms, /service === "fcitx5\.vk"/);
    assert.match(dms, /fcitx5VkEvent\(data\)/);
});

test("Go bridge uses the fcitx5 5.1.24 interface names", () => {
    for (const literal of [
        '"org.fcitx.Fcitx5.VirtualKeyboard"',
        '"/org/fcitx/virtualkeyboard/impanel"',
        '"org.fcitx.Fcitx5.VirtualKeyboard1"',
        '"org.fcitx.Fcitx5.VirtualKeyboardBackend"',
        '"/virtualkeyboard"',
        '"org.fcitx.Fcitx5.VirtualKeyboardBackend1"'
    ])
        assert.ok(go.includes(literal), literal + " missing");
    for (const method of ["UpdatePreeditArea", "UpdatePreeditCaret", "UpdateCandidateArea", "ShowVirtualKeyboard", "HideVirtualKeyboard", "SelectCandidate", "PrevPage", "NextPage", "ProcessKeyEvent"])
        assert.ok(go.includes(method), method + " missing");
});
