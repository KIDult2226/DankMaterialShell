import assert from "node:assert/strict";
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import test from "node:test";

// QML rejects a second handler for the same signal in one object at load time
// ("Property value set multiple times"), which makes the whole component
// unavailable and can leave the shell without its dock. qmllint does not flag
// this, so the tree is scanned directly.
const root = fileURLToPath(new URL("../", import.meta.url));

// Blank comments and string bodies while keeping every newline, so braces inside
// them cannot move the nesting depth and reported line numbers stay real.
function stripNonCode(source) {
    let out = "";
    let i = 0;
    let state = null;
    while (i < source.length) {
        const c = source[i];
        if (state === null) {
            if (source.startsWith("//", i)) { state = "line"; out += "  "; i += 2; continue; }
            if (source.startsWith("/*", i)) { state = "block"; out += "  "; i += 2; continue; }
            if (c === '"' || c === "'" || c === "`") { state = c; out += " "; i++; continue; }
            out += c;
            i++;
            continue;
        }
        if (state === "line") {
            if (c === "\n") { state = null; out += c; } else out += " ";
            i++;
            continue;
        }
        if (state === "block") {
            if (source.startsWith("*/", i)) { state = null; out += "  "; i += 2; continue; }
            out += c === "\n" ? "\n" : " ";
            i++;
            continue;
        }
        if (c === "\\") { out += "  "; i += 2; continue; }
        if (c === state) { state = null; out += " "; i++; continue; }
        out += c === "\n" ? "\n" : " ";
        i++;
    }
    return out;
}

// A type instantiation line, e.g. `Timer {`, `qs.Common.Foo {`. Handlers and JS
// blocks follow a colon, so they never match.
const objectStart = /^\s*(?:[A-Za-z_][\w.]*|default\s+property\s+\w+\s+\w+\s*:\s*[A-Za-z_][\w.]*)\s*\{/;

export function duplicateHandlers(source) {
    const lines = stripNonCode(source).split("\n");
    const duplicates = [];
    const stack = [];
    let depth = 0;

    for (let index = 0; index < lines.length; index++) {
        const line = lines[index];
        if (objectStart.test(line))
            stack.push({ line: index + 1, depth, handlers: new Map() });

        const current = stack.length > 0 ? stack[stack.length - 1] : null;
        if (current && depth === current.depth + 1) {
            // Attached handlers (`Component.onCompleted`, `Keys.onPressed`) are plain
            // members of the same object, so a second one is just as fatal as a
            // duplicated `onFooChanged`.
            const match = line.match(/^\s*((?:[A-Z]\w*\.)?on[A-Z]\w*)\s*:/);
            if (match) {
                const name = match[1];
                if (current.handlers.has(name))
                    duplicates.push(`${name} at lines ${current.handlers.get(name)} and ${index + 1} (object starts at ${current.line})`);
                else
                    current.handlers.set(name, index + 1);
            }
        }

        for (const c of line) {
            if (c === "{") {
                depth++;
            } else if (c === "}") {
                depth--;
                while (stack.length > 0 && depth === stack[stack.length - 1].depth)
                    stack.pop();
            }
        }
    }
    return duplicates;
}

// Qt generates `<property>Changed` for every property. Declaring that signal by hand in the
// same scope is rejected at load time with "Duplicate signal name: invalid override of property
// change signal or superclass signal" (a whole singleton can fail to load this way), and neither
// qmllint nor the handler scan below catches it. Property/signal names are tracked per object.
const propertyDecl = /^\s*(?:(?:readonly|required|default)\s+)*property\s+(?:alias\s+)?[\w.]+(?:<[^>]*>)?\s+(\w+)\s*:/;
const signalDecl = /^\s*signal\s+(\w+)\s*(?:\(|$)/;

export function signalPropertyConflicts(source) {
    const lines = stripNonCode(source).split("\n");
    const issues = [];
    const stack = [{ line: 1, depth: -1, properties: new Map(), signals: new Map() }];
    let depth = 0;

    for (let index = 0; index < lines.length; index++) {
        const line = lines[index];
        if (objectStart.test(line))
            stack.push({ line: index + 1, depth, properties: new Map(), signals: new Map() });

        const current = stack[stack.length - 1];
        if (depth === current.depth + 1) {
            const property = line.match(propertyDecl);
            if (property) {
                const name = property[1];
                current.properties.set(name, index + 1);
                const signal = current.signals.get(name + "Changed");
                if (signal)
                    issues.push(`signal ${name}Changed at line ${signal} collides with property ${name} at line ${index + 1} (scope starts at line ${current.line})`);
            }

            const signal = line.match(signalDecl);
            if (signal) {
                const name = signal[1];
                current.signals.set(name, index + 1);
                if (name.endsWith("Changed")) {
                    const property = name.slice(0, -"Changed".length);
                    const declared = current.properties.get(property);
                    if (declared)
                        issues.push(`signal ${name} at line ${index + 1} collides with property ${property} at line ${declared} (scope starts at line ${current.line})`);
                }
            }
        }

        for (const c of line) {
            if (c === "{") {
                depth++;
            } else if (c === "}") {
                depth--;
                while (stack.length > 1 && depth === stack[stack.length - 1].depth)
                    stack.pop();
            }
        }

    }
    return issues;
}

function qmlFiles(directory) {
    const files = [];
    for (const entry of readdirSync(directory)) {
        const path = join(directory, entry);
        // tests/ carries fixtures whose purpose is to be malformed
        if (entry === "tests" || entry === "node_modules" || entry.startsWith("."))
            continue;
        if (statSync(path).isDirectory())
            files.push(...qmlFiles(path));
        else if (entry.endsWith(".qml"))
            files.push(path);
    }
    return files;
}

test("no QML object declares one signal handler twice", () => {
    const failures = [];
    for (const path of qmlFiles(root)) {
        for (const duplicate of duplicateHandlers(readFileSync(path, "utf8")))
            failures.push(`${path.slice(root.length)}: ${duplicate}`);
    }
    assert.deepEqual(failures, []);
});

test("no hand-written `<property>Changed` signal shadows a property", () => {
    const failures = [];
    for (const path of qmlFiles(root)) {
        for (const conflict of signalPropertyConflicts(readFileSync(path, "utf8")))
            failures.push(`${path.slice(root.length)}: ${conflict}`);
    }
    assert.deepEqual(failures, []);
});

test("scanner catches a hand-written notify signal in either order", () => {
    const after = signalPropertyConflicts(
        "Item {\n    property real edgeGestureProgress: 0\n    signal edgeGestureProgressChanged\n}\n"
    );
    assert.equal(after.length, 1);
    assert.match(after[0], /edgeGestureProgressChanged/);

    const before = signalPropertyConflicts(
        "Item {\n    signal edgeGestureProgressChanged\n    property real edgeGestureProgress: 0\n}\n"
    );
    assert.equal(before.length, 1);
});

test("scanner allows the same names in different scopes", () => {
    const source = [
        "Item {",
        "    signal contentChanged",
        "    Item {",
        "        property string content: \"\"",
        "    }",
        "}"
    ].join("\n");
    assert.deepEqual(signalPropertyConflicts(source), []);
});

test("scanner reports duplicated attached handlers", () => {
    const duplicates = duplicateHandlers(
        "Item {\n    Component.onCompleted: a()\n    Component.onCompleted: b()\n}\n"
    );
    assert.equal(duplicates.length, 1);
    assert.match(duplicates[0], /Component\.onCompleted/);
});

test("scanner reports a duplicated handler instead of passing it", () => {
    const source = [
        "import QtQuick",
        "FocusScope {",
        "    id: root",
        "    property bool open: false",
        "    onOpenChanged: {",
        "        console.log(\"first\")",
        "    }",
        "    onOpenChanged: {",
        "        console.log(\"second\")",
        "    }",
        "}"
    ].join("\n");
    assert.deepEqual(duplicateHandlers(source), ["onOpenChanged at lines 5 and 8 (object starts at 2)"]);
});

test("scanner ignores braces inside comments, strings and sibling objects", () => {
    const source = [
        "import QtQuick",
        "Item {",
        "    // onOpenChanged: nested handler text in a comment",
        "    property string text: \"} onOpenChanged: {\"",
        "    Rectangle {",
        "        onOpenChanged: { console.log(\"a\") }",
        "    }",
        "    Rectangle {",
        "        onOpenChanged: { console.log(\"b\") }",
        "    }",
        "}"
    ].join("\n");
    assert.deepEqual(duplicateHandlers(source), []);
});
