import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets

Item {
    id: root

    property string appSearchQuery: ""

    readonly property var passthroughAppRows: {
        // React to DesktopEntries additions/removals and saved whitelist changes.
        const entries = DesktopEntries.applications?.values ?? [];
        const saved = TouchGestureService.fullscreenPassthroughApps ?? [];
        const query = root.appSearchQuery.trim().toLowerCase();
        const byId = {};

        for (let i = 0; i < entries.length; i++) {
            const entry = entries[i];
            if (!entry)
                continue;
            const rawId = String(entry.id ?? "").trim().replace(/\.desktop$/i, "");
            const key = rawId.toLowerCase();
            if (!key || byId[key])
                continue;
            byId[key] = {
                "id": rawId,
                "name": String(entry.name || rawId),
                "icon": String(entry.icon || ""),
                "passthrough": TouchGestureService.isFullscreenPassthrough(rawId)
            };
        }

        // Preserve saved IDs even if a .desktop file is missing or not installed.
        for (let j = 0; j < saved.length; j++) {
            const rawId = String(saved[j] ?? "").trim().replace(/\.desktop$/i, "");
            const key = rawId.toLowerCase();
            if (!key || byId[key])
                continue;
            byId[key] = {
                "id": rawId,
                "name": rawId,
                "icon": "",
                "passthrough": true
            };
        }

        const list = Object.keys(byId).map(key => byId[key]).filter(item => {
            if (!query)
                return true;
            return item.name.toLowerCase().includes(query) || item.id.toLowerCase().includes(query);
        });

        list.sort((a, b) => {
            if (a.passthrough !== b.passthrough)
                return a.passthrough ? -1 : 1;
            return a.name.localeCompare(b.name);
        });
        return list;
    }

    SettingsPage {
        id: settingsColumn

        SettingsDeferred {
            SettingsCard {
                tab: "touch_gestures_exempt"
                tags: ["touch", "gesture", "fullscreen", "passthrough", "whitelist", "info"]
                title: "全屏多指透传说明"
                settingKey: "touchGesturesPassthroughInfo"
                iconName: "info"

                SettingsNoteRow {
                    width: parent.width
                    paintBackground: false
                    text: "此白名单控制全屏多指透传：默认全屏时由 niri 接管 3/4/5 指手势（方便随时退出全屏）；白名单默认关闭，开启某个应用后，该应用全屏时才将 3/4/5 指触摸手势完整透传给应用（适合画板、游戏等使用原生多指手势）。新安装的 .desktop 应用会自动同步到此列表。"
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                tab: "touch_gestures_exempt"
                tags: ["touch", "gesture", "fullscreen", "passthrough", "whitelist", "desktop", "apps"]
                title: "应用透传白名单"
                settingKey: "touchGesturesPassthroughApps"
                iconName: "apps"

                DTextField {
                    id: appSearchField

                    width: parent ? parent.width : 0
                    outlined: true
                    labelText: "搜索应用名称或 App ID"
                    text: root.appSearchQuery
                    onTextEdited: root.appSearchQuery = appSearchField.text
                }

                SettingsRow {
                    visible: root.passthroughAppRows.length === 0
                    title: "没有匹配的应用"
                    subtitle: "请尝试其他名称或 App ID"
                    resetKeys: []
                }

                Repeater {
                    model: root.passthroughAppRows

                    delegate: SettingsRow {
                        id: appRow

                        required property var modelData

                        title: modelData.name
                        singleLineTitle: true
                        subtitle: modelData.id
                        clickable: true
                        resetKeys: []
                        onClicked: TouchGestureService.setFullscreenPassthrough(appRow.modelData.id, !appRow.modelData.passthrough)

                        leading: Item {
                            width: 28
                            height: 28

                            IconImage {
                                id: appIcon

                                anchors.fill: parent
                                implicitSize: 28
                                source: appRow.modelData.icon ? Paths.resolveIconPath(appRow.modelData.icon) : ""
                                asynchronous: true
                                visible: appRow.modelData.icon !== "" && status === Image.Ready
                            }

                            DIcon {
                                anchors.centerIn: parent
                                visible: !appIcon.visible
                                name: "apps"
                                size: 20
                                color: Theme.onSurfaceVariant
                            }
                        }

                        DToggle {
                            id: passthroughToggle

                            anchors.verticalCenter: parent.verticalCenter
                            hideText: true
                            text: appRow.modelData.name
                            checked: appRow.modelData.passthrough
                            onToggled: checked => TouchGestureService.setFullscreenPassthrough(appRow.modelData.id, checked)
                        }
                    }
                }
            }
        }
    }
}
