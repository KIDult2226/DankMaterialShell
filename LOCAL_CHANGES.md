# Y900 桌面集成

本分支从 [duxlabs-dev/dux-shell](https://github.com/duxlabs-dev/dux-shell) 合并上游；[完整改动与待办](https://github.com/KIDult2226/DankMaterialShell/blob/master/LOCAL_CHANGES.md) 和 [配套版本](https://github.com/KIDult2226/desktop-env-forks/blob/main/stacks/desktop.json) 分开维护。

- Dock 短触松手后仍显示选中环。冷启动时圆点沿环转动，减弱动效时只显示静态环；出现窗口或等待 10 秒后停止。配套 niri 可在 30 秒内从原图标展开迟到的同应用窗口。抽屉仍有独立启动占位。
- 应用抽屉和回收站分别显示按下反馈和短点确认环。由 Dock 打开的抽屉从按钮所在位置展开，关闭时沿原路返回；键盘、顶栏等入口不沿用上一次 Dock 的位置。
- 窗口先出现、应用标识随后才到时，Dock 不再临时插入「未知」图标挤开已固定的应用。等待上限为 3 秒，始终不提供标识的窗口仍可从任务栏访问。
- 同一编辑框重触通过 `TextInputRetapped` 唤回软键盘，无须切走焦点。连接实体键盘只阻止自动弹出。配套插件支持分离数字行、拖动、调整与 Fcitx5 选词。
- `0bb97151`：换壁纸引起的短暂系统动效开关不再改写桌面偏好。6 秒后按桌面原值校正，窗口外的外部修改仍会同步。
- 仍需在实际外接屏和实体键盘热插拔时复核混合输入。虚拟输出的旋转回放不代替传感器测试。
