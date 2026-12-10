# 本地改动说明（KIDult2226/DankMaterialShell）

上游：`duxlabs-dev/dux-shell`（仓库名保留历史名称 DankMaterialShell）  
完整汇总：<https://github.com/KIDult2226/desktop-env-forks>

## 工作分支

- `dux-local`（`c4c27b236`）：相对 `upstream/master` 64 个提交，Dux Shell 的触控、启动动画、Dock、手势设置、托盘与网络弹层。
- `icc-per-output`（`a1919760`）：每输出 ICC 色彩配置 + 色温，PR `duxlabs-dev/dux-shell#3388` 已 squash 合并为 `e809733`。

## 目标

补齐 Dux Shell 在触摸屏上的交互，让应用启动/关闭与 niri 的 OpenMorph 连续，并支持每输出 ICC/色温。

## 已实现

- AOSP 启动占位与 niri 交接：壳层启动卡片、Dock/抽屉图标起点、多输出目标矩形、Genie QSB、launch hint、占位遮罩、内容就绪后拆除、绑定环与 motion-off/reduceMotion 修复。
- Dock：放大按基础长度分配、冻结静止分配、图标中心作为启动原点、点击时先聚焦输出。
- 触摸与手势：Dock/托盘长按菜单、共享 500ms 按压时序、托盘下滑展开、手势 OSD 与设置页、niri 包装配置、i18n、指数量选择、返回按钮覆盖层不吞触摸。
- 启动器按字母分组并显示常用应用；托盘菜单按实时屏幕几何定位。
- 网络弹层逐进程网速与合计；锁屏 Gaze 人脸认证通道。
- ICC：`core/internal/icc` 解析（TRC、LUT8/16、parametric、vcgt）、每输出 gamma ramp、每输出色温到 10000K、`dms icc set-temp` / `dms icc status`，以及三轮 review 的解析器越界/溢出、gamma 恢复、设置 UI 绑定等修复。
- 弹窗/托盘/启动占位收尾（`c4c27b236`）：`DPopoutHost` 非 `resizeMotion` 弹窗直接 `_snapBody()` 消除开窗宽度抖动；`SystemTrayBar` 恢复悬停/触摸整块放大（`1.06`）并修复右键被长按/拖拽状态吞掉的问题；重新启用 `LaunchPlaceholder` 即时占位卡片（由 `NiriService` 驱动，无单例环）。

## 验证

- 已安装 `dux-shell-local 2.1.0.r448.g208c0042-1`（PKGBUILD 的 `pkgver` 固定为 `r448.g208c0042`；本次是用 `c4c27b236` 重建安装并重启 `dms.service`，无新的 QML 错误）。
- 启动动画 QML 曲线有独立测试：`quickshell/tests/aosp-curves.test.mjs`、`compositor-animations.test.mjs`。
- ICC PR 的解析器单测、`dms icc status/set-temp` 手动验证与 CI 均通过。

## TODO

- 多 output 下用真实点击验证启动占位与 niri 交接。
- 64 个提交集中在 `dux-local`，尚未拆成上游可评审的 PR；启动动画需要和 niri 侧 patch 成对提交。
- `icc` 分支上的 Dock 放大实验（`baa73bc` 等）和设置 UI 语法错误回滚（`e712642`）不属于 ICC PR，不要混入上游。
- ICC 设置页若继续做，先修 `DockTab`/设置 UI 语法错误，再补绑定测试。

## 复现

```bash
git clone -b dux-local      https://github.com/KIDult2226/DankMaterialShell.git
git clone -b icc-per-output https://github.com/KIDult2226/DankMaterialShell.git
```
