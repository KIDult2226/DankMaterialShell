# Y900 桌面集成

本分支从 [duxlabs-dev/dux-shell](https://github.com/duxlabs-dev/dux-shell) 合并上游；[完整改动与待办](https://github.com/KIDult2226/DankMaterialShell/blob/master/LOCAL_CHANGES.md) 和 [配套版本](https://github.com/KIDult2226/desktop-env-forks/blob/main/stacks/desktop.json) 分开维护。

- Dock 不因触摸间隙进入编辑，点击图标后由 niri 从图标位置展开窗口。抽屉仍有启动占位。
- 同一编辑框重触通过 `TextInputRetapped` 唤回软键盘，无须切走焦点。连接实体键盘只阻止自动弹出。配套插件支持分离数字行、拖动、调整与 Fcitx5 选词。
- `0bb97151`：换壁纸引起的短暂系统动效开关不再改写桌面偏好。6 秒后按桌面原值校正，窗口外的外部修改仍会同步。
- 仍需在实际外接屏和实体键盘热插拔时复核混合输入。虚拟输出的旋转回放不代替传感器测试。
