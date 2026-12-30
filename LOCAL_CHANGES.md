# Y900 桌面集成

本分支从 [duxlabs-dev/dux-shell](https://github.com/duxlabs-dev/dux-shell) 合并上游；[完整改动与待办](https://github.com/KIDult2226/DankMaterialShell/blob/master/LOCAL_CHANGES.md) 和 [配套版本](https://github.com/KIDult2226/desktop-env-forks/blob/main/stacks/desktop.json) 分开维护。

- 锁屏 `panelBlanked`/息屏、注视不息屏快速设置、竖屏时钟避让、控制中心触摸选块/调尺寸、软键盘上方 OSD 与桌面/锁屏空白双击熄屏均已恢复并保存在 `main`；旧 `Dux` `DMS_SHELL_DIR` 覆盖目录不要继续挡住新包。
- Dock 短触松手后仍显示选中环。冷启动时圆点沿环转动，减弱动效时只显示静态环；出现窗口或等待 10 秒后停止。配套 niri 可在 30 秒内从原图标展开迟到的同应用窗口。抽屉仍有独立启动占位。
- 应用抽屉和回收站分别显示按下反馈和短点确认环。由 Dock 打开的抽屉从按钮所在位置展开，关闭时沿原路返回；键盘、顶栏等入口不沿用上一次 Dock 的位置。
- 窗口先出现、应用标识随后才到时，Dock 不再临时插入「未知」图标挤开已固定的应用。等待上限为 3 秒，始终不提供标识的窗口仍可从任务栏访问。
- 同一编辑框重触通过 `TextInputRetapped` 唤回软键盘，无须切走焦点。连接实体键盘只阻止自动弹出。配套插件支持分离数字行、拖动、调整与 Fcitx5 选词。
- `0bb97151`：换壁纸引起的短暂系统动效开关不再改写桌面偏好。6 秒后按桌面原值校正，窗口外的外部修改仍会同步。
- 系统监视器性能：四页（进程/性能/磁盘/系统）只在首次打开时建页；进程行只在有内容时加载展开按钮/缺失值提示，避免排序与滚动时创建数百个控件；`ProcessListMetrics` 的索引改为随 `allProcesses` 事件重建，绑定不再逐行重复建表；首次打开时预热滚动边缘 shader。对应 CP208 / `proc205` 候选。
- niri 动画配置补全 `window-minimize` 与 `popup`（xdg/输入法弹窗几何），并写入内嵌 `niri-animations.kdl`；两者随现有动效预设和 `popups`/`open` 分组覆盖调整。
- 冷启动：内嵌 QML 解压迁移到 `$XDG_CACHE_HOME/dms/shell`（与已内嵌 Qt runtime 同策略），不再每次登录在 tmpfs 重解压整棵 UI 树；`dux-qt-runtime` 同步把 QML cache pack 恢复改为单次 `open/write/futimens/close`。
- 仍需在实际外接屏和实体键盘热插拔时复核混合输入。虚拟输出的旋转回放不代替传感器测试。
---

# 本地改动说明（KIDult2226/DankMaterialShell）

上游：`duxlabs-dev/dux-shell`（仓库名保留历史名称 DankMaterialShell）
完整汇总：<https://github.com/KIDult2226/desktop-env-forks>

## 工作分支

- 构建分支 `integration/desktop` / `dux-local`：触控、启动动画、Dock、转屏、手势设置、托盘与网络弹层。转屏联动见 [`881ee46b`](https://github.com/KIDult2226/DankMaterialShell/commit/881ee46bf8c496d466ea31514e2ac26ac4b3efd3)。
- `icc-per-output`（`a1919760`）：每输出 ICC 色彩配置 + 色温，PR `duxlabs-dev/dux-shell#3388` 已 squash 合并为 `e809733`。

## 目标

补齐 Dux Shell 在触摸屏上的交互，让应用启动/关闭与 niri 的 OpenMorph 连续，并支持每输出 ICC/色温。

## 已实现

- 自动旋转：`niri-rotate.service` 按需监听 `iio-sensor-proxy`，用 `jq` 选取唯一活动内屏。合并 100 ms 内的方向变化，取消无效方向并跳过重复值。配套 niri 在合成时旋转整个画面。打开“减少动态效果”只关闭过渡，不锁定方向；旧版 niri 不写入不支持的配置项。
- `a226402a`：Dock 记录图标起点，让 niri 负责窗口的 Genie 开合。慢启动不再铺一张遮住 Dock 的全高卡片，未被窗口接收的启动提示会失效。抽屉仍使用启动占位与窗口交接；两条路径都尊重减少动态效果。
- `269613a5`：转发 niri 的 `TextInputRetapped`，让手动收起的软键盘可在同一输入框重新唤起，不伪造失焦。连接中断或锁屏时不转发。配套 `virtualKeyboard` 仍只在没有实体键盘时自动打开，手动呼出不受限。
- Dock：放大按基础长度分配、冻结静止分配、图标中心作为启动原点、点击时先聚焦输出。
- 触摸与手势：Dock/托盘长按菜单、共享 500ms 按压时序、托盘下滑展开、手势 OSD 与设置页、niri 包装配置、i18n、指数量选择、返回按钮覆盖层不吞触摸。
- 启动器按字母分组并显示常用应用；托盘菜单按实时屏幕几何定位。
- 网络弹层逐进程网速与合计；锁屏 Gaze 人脸认证通道。
- Y900 Control Center 亮度详情：恢复自动亮度开关/暂停/写入间隔（1/5/10 秒）/标准·柔和曲线（`AmbientBrightness` 读取 `tb522fu-ambient.sock`），并在同一快速设置面板新增注视不息屏开关、移开视线释放延迟（1/2/3/5/10 秒）与实时状态（`AttentionKeepAwake`，与 `lenovoExtras` 插件设置双向共用数据并调用 `lenovo-extras-ctl`）。
- ICC：`core/internal/icc` 解析（TRC、LUT8/16、parametric、vcgt）、每输出 gamma ramp、每输出色温到 10000K、`dms icc set-temp` / `dms icc status`，以及三轮 review 的解析器越界/溢出、gamma 恢复、设置 UI 绑定等修复。
- Chromium/Thorium GTK 主题刷新：`scripts/thorium-gtk-refresh` 在 DMS 更新 `dank-colors.css` 并 patch `adw-gtk3` 后复制独立命名的主题副本、切换 `gtk-theme`，让运行中的 Chromium 重读主题；保留 `window_bg_color` / `headerbar_bg_color` 角色分离（PR #4739），并用 `00-sync-types.json` 阻止受同步的 `browser.theme.user_color` 覆盖 GTK 主题；主题副本中的 DMS 颜色引用内联为字面量，避免已启动进程缓存的旧 `gtk-3.0/gtk.css` 用户级 `@define-color` 盖住新配色。
- 弹窗/托盘/启动占位收尾（`c4c27b236`）：`DPopoutHost` 非 `resizeMotion` 弹窗直接 `_snapBody()` 消除开窗宽度抖动；`SystemTrayBar` 恢复悬停/触摸整块放大（`1.06`）并修复右键被长按/拖拽状态吞掉的问题；重新启用 `LaunchPlaceholder` 即时占位卡片（由 `NiriService` 驱动，无单例环）。

## 验证

- x86_64 隔离会话验证 Dux 写入、移除 `screen-rotation { off; }` 及 niri 重新加载后的画面。GTK 4 窗口、顶栏和虚拟键盘都参与转屏。
- Y900 的独立 Wayland 会话以合成触点和鼠标验证短点、长按、快速与慢速启动、重触和中英文混输。WeTypeX 候选栏选词后切换英文，GTK 实收 `你好ab`。实体键盘连接状态通过隔离设备列表回放，未代替真插拔。
- 历史安装记录：`dux-shell-local 2.1.0.r448.g208c0042-1` 用 `c4c27b236` 重建，不包含本次转屏改动。
- 启动动画 QML 曲线有独立测试：`quickshell/tests/aosp-curves.test.mjs`、`compositor-animations.test.mjs`。
- ICC PR 的解析器单测、`dms icc status/set-temp` 手动验证与 CI 均通过。

## TODO

- 在 Y900 确认 `monitor-sensor --accel` 四向读数和安装方向后，再启用自动旋转并验证触摸、笔和外接键盘。
- 多 output 下用真实点击验证启动占位与 niri 交接。
- 将 `dux-local` 的改动拆成上游可评审的 PR；启动动画和转屏需与 niri 侧配套提交。
- `icc` 分支上的 Dock 放大实验（`baa73bc` 等）和设置 UI 语法错误回滚（`e712642`）不属于 ICC PR，不要混入上游。
- ICC 设置页若继续做，先修 `DockTab`/设置 UI 语法错误，再补绑定测试。

## 复现

```bash
git clone --recurse-submodules -b integration/desktop https://github.com/KIDult2226/DankMaterialShell.git
```
