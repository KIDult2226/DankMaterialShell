pragma Singleton
import QtQuick

QtObject {
    property string shellDir: "/test"

    function env(name) {
        return name === "USER" ? "tester" : "";
    }
}
