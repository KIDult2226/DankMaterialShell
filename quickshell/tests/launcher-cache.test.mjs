import assert from "node:assert/strict";
import test from "node:test";
import { loadScript } from "./qml-script.mjs";

const cache = loadScript(new URL("../Common/LauncherCache.js", import.meta.url));

function app(id, extra = {}) {
    return Object.assign({
        id: id,
        name: id,
        genericName: "",
        comment: "",
        icon: id,
        execString: id + " %U",
        categories: ["Utility"]
    }, extra);
}

test("launcher cache is rejected when an application is installed or removed", () => {
    const installed = [app("firefox"), app("org.gnome.Clocks")];
    const original = cache.fingerprint(installed, false);
    const saved = cache.serialize([{ id: "apps", items: [{ id: "firefox" }] }], original);

    assert.equal(cache.parse(saved, original).length, 1);
    assert.equal(cache.parse(saved, cache.fingerprint([...installed, app("com.belmoussaoui.Authenticator")], false)), null);
    assert.equal(cache.parse(saved, cache.fingerprint([app("firefox")], false)), null);
});

test("launcher cache is rejected when a desktop entry, override or sort order changes", () => {
    const originalApps = [app("firefox"), app("org.gnome.Clocks")];
    const original = cache.fingerprint(originalApps, false);
    const saved = cache.serialize([{ id: "apps", items: [] }], original);

    assert.equal(cache.parse(saved, original).length, 1);
    for (const changed of [
        cache.fingerprint([app("firefox", { name: "Firefox Nightly" }), app("org.gnome.Clocks")], false),
        cache.fingerprint([app("firefox", { icon: "firefox-nightly" }), app("org.gnome.Clocks")], false),
        cache.fingerprint([app("firefox", { execString: "flatpak run org.mozilla.firefox" }), app("org.gnome.Clocks")], false),
        cache.fingerprint([app("firefox", { categories: ["Network"] }), app("org.gnome.Clocks")], false),
        cache.fingerprint(originalApps, true),
        cache.fingerprint([app("firefox", { name: "验证器" })], false)
    ])
        assert.equal(cache.parse(saved, changed), null);
});

test("launcher cache fingerprint ignores application order but not fields", () => {
    const a = app("firefox");
    const b = app("org.gnome.Clocks");
    assert.equal(cache.fingerprint([a, b], false), cache.fingerprint([b, a], false));
    assert.notEqual(cache.fingerprint([a, b], false), cache.fingerprint([a, app("org.gnome.Clocks", { icon: "clock" })], false));
});

test("legacy bare-array launcher caches are not trusted", () => {
    assert.equal(cache.parse(JSON.stringify([{ id: "apps", items: [] }]), cache.fingerprint([], false)), null);
    assert.equal(cache.parse("", cache.fingerprint([], false)), null);
    assert.equal(cache.parse("{bad", cache.fingerprint([], false)), null);
});
