.pragma library

const Y900_BOARD = "lenovo-tb522fu";
const Y900_COMMAND = "/usr/local/libexec/y900-charge-limit";
const Y900_BOARD_MARKER = "/etc/tb522fu/board";
const Y900_ARCH_MARKER = "/etc/y900-arch-root";

function backendFor(platform, boardExitCode, boardOutput, boardExitStatus) {
    if (platform !== "linux")
        return "unsupported";
    if (boardExitStatus !== undefined && boardExitStatus !== 0)
        return "unknown";
    if (boardExitCode === 2)
        return "sysfs";
    if (boardExitCode !== 0 || typeof boardOutput !== "string")
        return "unknown";
    return boardOutput.trim() === Y900_BOARD ? "y900" : "sysfs";
}

// Primary marker is /etc/tb522fu/board. Older Y900 images carry only
// /etc/y900-arch-root, and must still stay on the Y900 backend with no sysfs fallback.
function boardProbeCommand() {
    const script = [
        "if [ -e " + Y900_BOARD_MARKER + " ]; then",
        "  [ -r " + Y900_BOARD_MARKER + " ] || exit 1",
        "  if [ \"$(cat " + Y900_BOARD_MARKER + ")\" = \"" + Y900_BOARD + "\" ]; then",
        "    printf '" + Y900_BOARD + "\\n'",
        "    exit 0",
        "  fi",
        "fi",
        "if [ -e " + Y900_ARCH_MARKER + " ]; then",
        "  [ -r " + Y900_ARCH_MARKER + " ] || exit 1",
        "  grep -Fxq 'board=" + Y900_BOARD + "' " + Y900_ARCH_MARKER + " && printf '" + Y900_BOARD + "\\n' && exit 0",
        "fi",
        "exit 2"
    ].join("\n");
    return ["sh", "-c", script];
}

function y900GetCommand() {
    return [Y900_COMMAND, "get"];
}

function y900SetCommand(limit) {
    const value = Number(limit);
    if (!Number.isInteger(value) || value < 50 || value > 100)
        return null;
    return ["pkexec", Y900_COMMAND, "set", String(value)];
}

function parseAppliedLimit(output) {
    if (typeof output !== "string" || !/^(?:5[0-9]|[6-9][0-9]|100)\n$/.test(output))
        return null;
    return Number(output.slice(0, -1));
}

function readResult(exitCode, output, exitStatus) {
    if (exitStatus !== undefined && exitStatus !== 0)
        return { status: "unavailable", limit: -1, reason: "crashed" };
    if (exitCode !== 0)
        return { status: "unavailable", limit: -1, reason: "failed" };
    const limit = parseAppliedLimit(output);
    if (limit === null)
        return { status: "invalid", limit: -1, reason: "invalid" };
    return { status: "configured", limit, reason: "" };
}

function applyOutcome(exitCode, exitStatus, timedOut) {
    if (timedOut)
        return "timeout";
    if (exitStatus !== undefined && exitStatus !== 0)
        return "crashed";
    if (exitCode === 0)
        return "ready";
    if (exitCode === 3)
        return "pending";
    if (exitCode === 65)
        return "denied";
    if (exitCode === 126)
        return "cancelled";
    if (exitCode === 127)
        return "missing";
    return "failed";
}

function canApply(backend, y900Status, sysfsSupported, busy) {
    if (busy)
        return false;
    if (backend === "y900")
        return y900Status === "configured";
    return backend === "sysfs" && sysfsSupported;
}
