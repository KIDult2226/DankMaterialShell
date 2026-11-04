import QtQuick

Item {
    property var command
    property var stdout
    property bool running: false
    signal exited(int exitCode)
}
