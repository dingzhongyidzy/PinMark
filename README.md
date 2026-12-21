# PinMark

**截图画框，录屏演示，随时从晾衣绳取用。** 想指出一个按钮的位置，就在截图上加标注。想演示一次操作，就框选一块区域录下来。

PinMark for Windows and macOS. Annotate screenshots, record a silent clip and keep both on a desktop clothesline. The Windows x64 beta has a Chinese interface and is unsigned.

## 选择系统下载 · Download PinMark 0.6.2

| 系统 | 安装包 | 适用设备 | 使用说明 |
| --- | --- | --- | --- |
| **Windows** | **[下载 EXE · 测试版](https://github.com/dingzhongyidzy/PinMark/releases/download/v0.6.2/PinMark-0.6.2-Windows-x64-Setup.exe)** · [SHA-256](https://github.com/dingzhongyidzy/PinMark/releases/download/v0.6.2/PinMark-0.6.2-Windows-x64-Setup.exe.sha256) | Windows 10 2004 及以上、Windows 11，x64 | [Windows 指南](https://github.com/dingzhongyidzy/PinMark/blob/main/Windows/README.md) |
| **macOS** | **[下载 DMG · 通用版](https://github.com/dingzhongyidzy/PinMark/releases/download/v0.6.2/PinMark-0.6.2-universal.dmg)** · [SHA-256](https://github.com/dingzhongyidzy/PinMark/releases/download/v0.6.2/PinMark-0.6.2-universal.dmg.sha256) | Apple 芯片和 Intel Mac，截图 14+，录屏 15+ | [Mac 指南](https://github.com/dingzhongyidzy/PinMark/blob/main/INSTALL.md) |

两个安装包都无需编译。首次启动时选「画框和标注」，就可以截图、画箭头，复制给 AI 或同事。

| 操作 | Windows | Mac |
| --- | --- | --- |
| 框选截图 | Ctrl + Shift + 4 | ⇧⌘4 |
| 框选录屏，再按一次保存 | Ctrl + Shift + R | 轻按并松开 ⌘ + ⇧ |
| 丢弃本次录屏 | Ctrl + Shift + X | 单独轻按 Shift |
| 展开晾衣绳 | Ctrl + Alt + T | ⌃⌥T |
| 搜索卡片 | Ctrl + Alt + F | ⌃⌥F |

### Windows · 首次公开测试

运行 Setup.exe，安装后从「开始」菜单打开 PinMark，右键任务栏托盘图标可切换用途。Windows 版包含本地运行库，支持六种截图用途、可继续编辑的标注、桌面钉图、晾衣绳、区域与全屏无声录制。暂未签名，系统可能提示未知发布者。发布页的 EXE 已通过 [Windows 自动测试](https://github.com/dingzhongyidzy/PinMark/actions/runs/50742707190/job/156581437284)，包括安装、启动、重新编辑标注、晾衣绳、合成画面 MP4 编码与取消、卸载。实际桌面录制、全局快捷键和多屏操作仍需在日常使用中验证。

[Windows 源码](https://github.com/dingzhongyidzy/PinMark/tree/windows-v0.6.2-beta.1/Windows) · [反馈问题](https://github.com/dingzhongyidzy/PinMark/issues)

### macOS · 拖到应用程序

打开 DMG，把 **PinMark** 拖到右侧的 **Applications（应用程序）** 文件夹，再从「应用程序」打开 PinMark。选好截图用途后，按 **⇧⌘4** 试截第一张图。

> 此 DMG 内的应用采用临时签名，尚未经过 Apple 公证。如果首次打开时提示无法验证开发者，请先确认下载来源和文件完整性，再前往「系统设置 → 隐私与安全性」点「仍要打开」。[Apple 官方说明](https://support.apple.com/zh-cn/102445)

[安装与更新](INSTALL.md) · [录屏快捷键](#recording) · [录屏权限与排查](INSTALL.md#permissions) · [标注操作](docs/EDITING.md) · [English guide](INSTALL.md#english) · [更新记录](CHANGELOG.md)

## 可选 · 用 Codex 从源码安装 Mac 版

从源码编译需要 Xcode 和 macOS 15 或更高版本的 SDK。

直接把这句话发给能访问你这台 Mac 的 Codex。

> 帮我从 https://github.com/dingzhongyidzy/PinMark 安装 PinMark 到这台 Mac，阅读项目里的 AGENTS.md。先问我截完图最常做什么，给我几个选项。选好后帮我设置、验证，告诉我怎么试第一张截图，以及原作还有哪些功能。

> Help me install PinMark on this Mac from https://github.com/dingzhongyidzy/PinMark and read AGENTS.md, ask how I use screenshots, configure my choice, verify it and show me how to try it.

也可以[下载源码](https://github.com/dingzhongyidzy/PinMark/archive/refs/heads/main.zip)，解压后在项目根目录运行 `scripts/install.sh`。首次打开时确认保存方式。已有用户升级会保留原设置。

## 选一个常用截图动作

<img src="docs/setup.png" width="558" alt="首次使用时选择截图用途与保存方式">

| 用途 | 截图后 | 模式 |
| --- | --- | --- |
| 画框和标注 | 浮窗里直接框出要改的地方，按 ⌘C 复制 | `annotate` |
| 直接复制 | 不弹出编辑器，新图替换剪贴板内容，按 ⌘V 粘贴 | `copy` |
| 添加文字 | 点图片输入说明，回车确认，按 ⌘C | `text` |
| 钉在桌面参考 | 浮在其他窗口上，可拖动或缩放 | `pin` |
| 挂到晾衣绳 | 短暂展开晾衣绳，从卡片拖出图片 | `hang` |
| 整理和查找 | 安静收纳，默认按 ⌃⌥F 搜索绳上截图里的文字 | `find` |

菜单栏 → **截图用途** 可以改选，下一张生效。也可以告诉 Codex「把 PinMark 改成截完就能粘贴」。在「关于原作与 Codex 调整」点「复制给 Codex」，可获得含本机工具路径的提示词。PinMark 自身没有内置聊天模型，也不会自动把图发给 Codex。

<a id="recording"></a>
## Mac 录屏和快捷键 · Quick recording

**首次录屏**时，在「系统设置 → 隐私与安全 → 录屏与系统录音」的上半部分开启 **PinMark.app**，按提示退出并重新打开。授权后再按一次快捷键开始框选。[查看权限排查步骤](INSTALL.md#permissions)

| 想做什么 | 默认操作 |
| --- | --- |
| 框选区域录屏 | 同时轻按并松开 **⌘ Command + ⇧ Shift**，拖出选区，松开鼠标开始 |
| 完成并保存 | 再轻按 **⌘ + ⇧**，视频自动挂到晾衣绳 |
| **取消并丢弃本次录屏** | 录制中单独轻按 **Shift**，本次视频不会保存 |
| 退出尚未开始的框选 | **Esc** 或轻按 **Shift** |
| 录制整个屏幕 | PinMark 菜单 →「录制整个屏幕」 |
| 框选截图 | **⇧⌘4** |
| 显示或隐藏晾衣绳 | **⌃⌥T** |
| 搜索晾衣绳 | **⌃⌥F** |

录制时，选区外的半透明蒙版不影响鼠标操作。看到菜单栏计时后就可以开始演示。视频包含鼠标指针，不录麦克风和系统声音。无声 MP4 默认保存在 `~/Pictures/PinMark/录屏`。单击绳上的卡片复制文件，双击打开，长按或右键裁剪。

[完整使用说明](INSTALL.md#recording) 包括关闭录屏手势、保存位置和 macOS 14 的系统录屏入口。

**macOS 15+** · Tap and release **Command + Shift**, drag a region and release the mouse to start. Tap **Command + Shift** again to save the silent MP4 to the line. **Shift alone discards the current take.** [Permissions and full instructions](INSTALL.md#english)

## 把修改意见贴进对话

<img src="docs/annotate.png" width="612" alt="用红框和箭头指明按钮，旁边写着这个按钮往右移 12 px">

我会框住按钮，画个箭头，在旁边写「这个按钮往右移 12 px」，按 Ctrl+C（Mac 用 ⌘C），再粘贴到对话框。还要回来改？点图钉收回，长按卡片或右键选「继续编辑」。矩形、箭头和文字都能单独调整。复制导出的是合成图片，点图钉才保存可编辑版本。

## 你还想少做哪一步？

到 [Issues](https://github.com/dingzhongyidzy/PinMark/issues) 给相同需求点 👍，或[提交新的使用场景](https://github.com/dingzhongyidzy/PinMark/issues/new?template=feature_request.yml)。下一轮先看有多少人遇到同一个问题，再看它发生得有多频繁。

## 关于原作

PinMark 是基于 [Alejandro Buján 的 Tendedero v2.2.0](https://github.com/alejandrobujan/tendedero/tree/v2.2.0) 的独立改编。晾衣绳、拖放、悬浮参考和本地搜索来自原作。PinMark 加入了用途选择、快捷标注、可继续编辑的标注文件、区域与全屏录制和 Codex 配置入口。想多用一些原作功能，可以打开「更多晾衣绳选项」，或告诉 Codex 想怎样组合它们。

Independent adaptation of Tendedero by Alejandro Buján. PinMark uses its own name and icon. No upstream endorsement is implied. Original copyright and MIT terms are preserved in [LICENSE](LICENSE).
