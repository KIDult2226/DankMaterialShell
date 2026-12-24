# Dux Modular Shell

## Desktop fork: touch and pointer input

`main` is the touch-enabled desktop fork; `integration/desktop` and `dux-local` are historical branches. Tap a Dock icon to activate it. Hold still for a second (longer if your system requires it), then release for the menu or drag a pinned icon to reorder it. The Dock measures finger contact, not how long the shell took to process the tap. Swiping away cancels a tap. Right-click still opens the menu immediately; Escape dismisses the app and trash menus.

Touching the space between icons never starts widget editing. Select **Edit widgets** from an app menu, or enable right-click editing and right-click the Dock background.

On the [paired niri build](https://github.com/KIDult2226/desktop-env-forks), a Dock icon responds to a tap immediately. The window itself opens from the icon and closes back into it. The app drawer uses a launch card instead, leaving room for the Dock. A second launch replaces the card, and failed launches release their pending window. Multi-monitor handoff still needs a physical two-output test.

With the on-screen keyboard open, the Fcitx5 candidate strip follows the current input mode. Tap a word to insert it or use the arrows to change pages. Hiding the keyboard returns the candidate window to Fcitx5. With the paired keyboard plugin and niri, a new tap in the active editor can bring the keyboard back without moving focus. A connected keyboard still suppresses automatic opening.

On touchscreens, set `DMS_WARM_CONTROL_CENTER=1` in the shell's startup environment to prepare the control center before the first tap. This keeps one hidden panel in memory, not a visible window. Unset it to unload the panel after closing. Dock reordering updates the preview once per frame and uses the final release position for the drop.

The app drawer prepares the next half screen of results and follows the finger as soon as the scroll gesture wins. Swiping across apps no longer updates the next launch position on every move. Tapping a bar button leaves no mouse hover behind.

> [!IMPORTANT]
> **Y900 / 8E (SM8750) fork modifications** — maintained by [KIDult2226](https://github.com/KIDult2226) · part of the [Y900 / TB522FU Linux porting hub](https://github.com/KIDult2226/y900-porting).
>
> **通用 / Universal**
> - Dux Shell 2.x touch desktop: Dock press/drag/long-press, tray swipe, launch cards and immediate activation with niri Genie/OpenMorph handoff; app-drawer touch scroll; per-frame Dock reorder previews; touch gesture settings and niri 3/4-finger integration.
> - Control Center quick settings: touch selection and corner/edge resizing of tiles in edit mode, auto brightness and gaze keep-awake; lock screen (touch unlock, optional Gaze, portrait clock fallback, Y900 `panelBlanked` biometric gate and desktop/lock double-tap sleep); ICC colour profiles, per-output colour temperature and 3D LUT; virtual-keyboard Fcitx5 candidate strip/paging and keyboard-aware OSD placement; Network pop-out with per-process speed and Wi-Fi QR plugin capability; pinyin app-drawer sorting; Chinese localization.
>
> **Y900 / 8E (SM8750) 专用 / specific**
> - Auto-rotation via `iio-sensor-proxy` and niri output rotation; Y900 magnetic keyboard/cover detection; 3x HiDPI 3840x2560@120Hz layout; backlight/side-key and Gaze lock-screen integration; validated on the Y900 Dux/niri stack.
>
> **Branch**: `main` (`cae001ca7`). **Release**: [`desktop-2026.12.24.1`](https://github.com/KIDult2226/desktop-env-forks/releases/tag/desktop-2026.12.24.1), package `dux-shell-touch-2.2.0.r6404.gcae001ca-1` (aarch64/x86_64, GitHub-hosted build). Releases are built on GitHub-hosted runners or on the maintainer workstation; Y900 only installs prebuilt packages and never compiles.

---

## 总览 / Overview

![Y900 Dux Shell 桌面](docs/assets/y900/overview.png)

实机：Lenovo Y900 13"（TB522FU / SM8750）· Arch Linux ARM64 · Dux Shell 2.2.0 (`dux-shell-touch 2.2.0.r6395.g433abc6a-1`) · 3840×2560 @120Hz 3× HiDPI。

### 一眼看懂有什么改变 / At a glance

| 方面 | 上游原版 | Y900 / 本 fork |
| --- | --- | --- |
| Dock / 托盘 | 鼠标交互为主 | 触屏按压/长按/拖动、Dock 放大与启动动画、托盘滑动、launch placeholder 与 niri 动画衔接 |
| 控制中心 | 固定布局 | 触屏编辑模式：拖入/点击添加部件、拖动右下角缩放、完成保存并持久化 |
| 触摸手势设置 | — | Settings → 触摸手势：边缘热区、3 指点击/4 指点击/4 指上滑/Hold 绑定，写入 `~/.config/niri/cfg/gestures.kdl` 并生成手势 OSD |
| 输入法 / 键盘 | — | 虚拟键盘与 Fcitx5 候选栏；磁吸键盘检测（`keyboard_online`）自动抑制软键盘 |
| 显示 / 旋转 / 锁屏 | — | `iio-sensor-proxy` 自动旋转、3× HiDPI/120Hz、ICC/每输出色温、背光/侧键音量、Gaze 锁屏集成 |
| 中文 / 网络 / 中转站 | — | 中文界面、网络弹层进程网速、Transfer Shelf 中转站集成 |

### GIF 演示 / Demos

| 功能 | 演示 |
| --- | --- |
| Dock 触摸启动应用 | ![Dock launch](docs/assets/y900/demo-dock-launch.gif) |
| 控制中心编辑模式（编辑 → 完成 → 关闭；用户/网络等隐私区域已模糊） | ![Control center](docs/assets/y900/demo-control-center.gif) |
| 触摸手势设置页（滚动查看手势项） | ![Touch gestures settings](docs/assets/y900/demo-touch-gestures.gif) |

---

<div align="center">
  <a href="https://duxlabs.dev">
    <img src="assets/duxlogo.svg" alt="Dux Modular Shell" width="200">
  </a>

### A modern desktop shell for Wayland

Built with [Quickshell](https://quickshell.org/) and [Go](https://go.dev/), running on [dux-qt-runtime](https://github.com/duxlabs-dev/dux-qt-runtime)

[![Documentation](https://img.shields.io/badge/docs-duxlabs.dev-9ccbfb?style=for-the-badge&labelColor=101418)](https://duxlabs.dev/docs)
[![GitHub stars](https://img.shields.io/github/stars/duxlabs-dev/dux-shell?style=for-the-badge&labelColor=101418&color=ffd700)](https://github.com/duxlabs-dev/dux-shell/stargazers)
[![GitHub License](https://img.shields.io/github/license/duxlabs-dev/dux-shell?style=for-the-badge&labelColor=101418&color=b9c8da)](https://github.com/duxlabs-dev/dux-shell/blob/master/LICENSE)
[![GitHub release](https://img.shields.io/github/v/release/duxlabs-dev/dux-shell?style=for-the-badge&labelColor=101418&color=9ccbfb)](https://github.com/duxlabs-dev/dux-shell/releases)
[![Arch version](https://img.shields.io/archlinux/v/extra/x86_64/dux-shell?style=for-the-badge&labelColor=101418&color=9ccbfb)](https://archlinux.org/packages/extra/x86_64/dux-shell/)
[![AUR version (git)](<https://img.shields.io/aur/version/dux-shell-git?style=for-the-badge&labelColor=101418&color=9ccbfb&label=AUR%20(git)>)](https://aur.archlinux.org/packages/dux-shell-git)
[![Ko-Fi donate](https://img.shields.io/badge/donate-kofi?style=for-the-badge&logo=ko-fi&logoColor=ffffff&label=ko-fi&labelColor=101418&color=f16061&link=https%3A%2F%2Fko-fi.com%2Fduxlabs)](https://ko-fi.com/duxlabs)
[![Discord](https://img.shields.io/discord/1387519366651842574?style=for-the-badge&labelColor=101418&color=9ccbfb&label=Discord)](https://discord.gg/ppWTpKmPgT)

</div>

Dux Modular Shell (DMS) is a complete desktop shell for [niri](https://github.com/YaLTeR/niri), [Hyprland](https://hyprland.org/), [MangoWC](https://github.com/DreamMaoMao/mangowc), [Sway](https://swaywm.org), [labwc](https://labwc.github.io/), [Scroll](https://github.com/dawsers/scroll), [Miracle WM](https://github.com/miracle-wm-org/miracle-wm), and other Wayland compositors. It replaces waybar, swaylock, swayidle, mako, fuzzel, polkit, and everything else you'd normally stitch together to make a desktop.

## Repository Structure

This is a monorepo containing both the shell interface and the core backend services:

```
dux-shell/
├── quickshell/         # QML-based shell interface
│   ├── Modules/        # UI components (panels, widgets, overlays)
│   ├── Services/       # System integration (audio, network, bluetooth)
│   ├── Widgets/        # Reusable UI controls
│   └── Common/         # Shared resources and themes
├── core/               # Go backend and CLI
│   ├── cmd/            # dms CLI and duxinstall binaries
│   ├── internal/       # System integration, IPC, distro support
│   └── pkg/            # Shared packages
├── distro/             # Distribution packaging
│   ├── fedora/         # Fedora RPM specs
│   ├── debian/         # Debian packaging
│   └── nix/            # NixOS/home-manager modules
└── flake.nix           # Nix flake for declarative installation
```

## See it in Action

<div align="center">

https://github.com/user-attachments/assets/d310418b-cc44-4ace-ac0d-2fc0c851291d

</div>

<details><summary><strong>More Screenshots</strong></summary>

<div align="center">

<img src="https://github.com/user-attachments/assets/203a9678-c3b7-4720-bb97-853a511ac5c8" width="600" alt="Desktop" />

<img src="https://github.com/user-attachments/assets/a937cf35-a43b-4558-8c39-5694ff5fcac4" width="600" alt="Dashboard" />

<img src="https://github.com/user-attachments/assets/2da00ea1-8921-4473-a2a9-44a44535a822" width="450" alt="Launcher" />

<img src="https://github.com/user-attachments/assets/732c30de-5f4a-4a2b-a995-c8ab656cecd5" width="600" alt="Control Center" />

</div>

</details>

## Installation

```bash
curl -fsSL https://install.duxlabs.dev | sh
```

One command installs DMS and all dependencies on Arch, Fedora, Debian, Ubuntu, openSUSE, or Gentoo.

**FreeBSD:** native support is included in-tree; see [distro/freebsd/README.md](distro/freebsd/README.md) for supported integrations and setup notes.

**[Manual installation guide](https://duxlabs.dev/docs/dms/installation)**

## Features

**Dynamic Theming**
Wallpaper-based color schemes that automatically theme GTK, Qt, terminals, editors (vscode, vscodium), and more using [matugen](https://github.com/InioX/matugen) and dank16.

**System Monitoring**
Real-time CPU, RAM, GPU metrics and temperatures built into the dms daemon (powered by [dgop](https://github.com/duxlabs-dev/dux-gop)). Process list with search and management.

**Powerful Launcher**
Spotlight-style search for applications, files ([dsearch](https://github.com/duxlabs-dev/dux-search)), emojis, running windows, calculator, and commands. Extensible with plugins.

**Control Center**
Unified interface for network, Bluetooth, audio devices, display settings, and night mode.

**Smart Notifications**
Notification center with grouping, rich text support, and keyboard navigation.

**Media Integration**
MPRIS player controls, calendar sync, weather widgets, and clipboard history with image previews.

**Session Management**
Lock screen, idle detection, auto-lock/suspend with separate AC/battery settings, and a settings front-end for [dux-greeter](https://github.com/duxlabs-dev/dux-greeter).

**Plugin System**
Extend functionality with the [plugin registry](https://plugins.duxlabs.dev). DMS keeps
`~/.config/dms/plugins.lock.json` synchronized with managed plugin installs and
their exact Git commits, so the same plugins can be reproduced on another machine.

## Supported Compositors

Works best with [niri](https://github.com/YaLTeR/niri), [Hyprland](https://hyprland.org/), [Sway](https://swaywm.org/), [MangoWC](https://github.com/DreamMaoMao/mangowc), [labwc](https://labwc.github.io/), [Scroll](https://github.com/dawsers/scroll), and [Miracle WM](https://github.com/miracle-wm-org/miracle-wm) with full workspace switching, overview integration, and monitor management. Other Wayland compositors work with reduced features.

[Compositor configuration guide](https://duxlabs.dev/docs/dms/compositors)

## Command Line Interface

Control the shell from the command line or keybinds:

```bash
dms run              # Start the shell
dms ipc call spotlight toggle
dms ipc call audio setvolume 50
dms ipc call wallpaper set /path/to/image.jpg
dms brightness list  # List available displays
dms plugins search   # Browse plugin registry
dms plugins lock     # Refresh the portable plugin lockfile
dms plugins restore ~/plugins.lock.json
```

[Full CLI and IPC documentation](https://duxlabs.dev/docs/dms/keybinds-ipc)

## Documentation

- **Website:** [duxlabs.dev](https://duxlabs.dev)
- **Docs:** [duxlabs.dev/docs](https://duxlabs.dev/docs/)
- **Theming:** [Application themes](https://duxlabs.dev/docs/dms/application-themes) | [Custom themes](https://duxlabs.dev/docs/dms/custom-themes)
- **Plugins:** [Development guide](https://duxlabs.dev/docs/dms/plugins-overview)
- **Support:** [Ko-fi](https://ko-fi.com/duxlabs)

## Dux Projects

DMS is one piece of the suite. The rest lives in its own repos:

- [dux-greeter](https://github.com/duxlabs-dev/dux-greeter) - greetd login screen with the DMS aesthetic. The Greeter tab in DMS settings is the front-end for it.
- [dux-calendar](https://github.com/duxlabs-dev/dux-calendar) - Local, Google, Microsoft, and CalDAV calendars for the Dux desktop.
- [dux-files](https://github.com/duxlabs-dev/dux-files) - File manager for the Dux desktop; also serves the FileManager1 and portal file chooser D-Bus services.
- [dgop](https://github.com/duxlabs-dev/dux-gop) - System monitoring TUI and Go library; its library powers the process list and dashboard widgets inside the dms daemon.
- [dsearch](https://github.com/duxlabs-dev/dux-search) - Fast file search that powers file results in the launcher.
- [dux-qml-common](https://github.com/duxlabs-dev/dux-qml-common) - Shared QML widgets and components used by DMS, dux-greeter, dux-calendar, and dux-files.
- [dux-go](https://github.com/duxlabs-dev/dux-go) - Common Go modules behind the single binary apps.

## Development

See component-specific documentation:

- **[quickshell/](quickshell/)** - QML shell development, widgets, and modules
- **[core/](core/)** - Go backend, CLI tools, and system integration
- **[distro/](distro/)** - Distribution packaging (Fedora, Debian, NixOS)

See [CONTRIBUTING.md](CONTRIBUTING.md) for editor setup, the i18n workflow, and Go style guidelines.

### Building from Source

**Core + Duxinstall:**

```bash
cd core
make              # Build dms CLI
make duxinstall   # Build installer
```

**Shell:**

```bash
dms qs -p quickshell/
```

**NixOS:**

```nix
{
  inputs.dms.url = "github:duxlabs-dev/dux-shell";

  # Use in home-manager or NixOS configuration
  imports = [ inputs.dms.homeModules.dank-material-shell ];
}
```

## Contributing

Contributions welcome. Bug fixes, widgets, features, translation, documentation and plugins all help.

- For code contributions, see [Development](#development) and [CONTRIBUTING.md](CONTRIBUTING.md)
- Translations are managed through POEditor: [DMS on POEditor](https://poeditor.com/join/project/kyeCPTpmJM)
- For documentation contributions, see [dux-docs](https://github.com/duxlabs-dev/dux-docs)
- If you want to discuss designs or need help with contributing, join the [Discord](https://discord.gg/ppWTpKmPgT)

## Credits

- [quickshell](https://quickshell.org/) - Shell framework
- [niri](https://github.com/YaLTeR/niri) - Scrolling window manager
- [Ly-sec](http://github.com/ly-sec) - Wallpaper effects from [Noctalia](https://github.com/noctalia-dev/noctalia-shell)
- [soramanew](https://github.com/soramanew) - [Caelestia](https://github.com/caelestia-dots/shell) inspiration
- [end-4](https://github.com/end-4) - [dots-hyprland](https://github.com/end-4/dots-hyprland) inspiration
- [Reverier-Xu](https://github.com/Reverier-Xu) - [Ori-fcitx5](https://github.com/Reverier-Xu/Ori-fcitx5) inspiration for Fcitx5 theme

## Star History

[![Star History Chart](https://api.star-history.com/svg?repos=duxlabs-dev/dux-shell&type=Date&legend=top-left)](https://www.star-history.com/#duxlabs-dev/dux-shell&Date)

## License

MIT License - See [LICENSE](LICENSE) for details.
