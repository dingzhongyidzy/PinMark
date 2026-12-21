# 更新记录 · Changelog

## Windows 0.6.2 Beta 1

- First Windows x64 build, distributed as a per-user EXE with the .NET runtime included. [Windows guide](Windows/README.md)
- Six capture modes, a floating editor with editable layers, pinned references, a searchable clothesline and silent region or full-screen recording.
- Separate source tag `windows-v0.6.2-beta.1`. The macOS 0.6.2 DMG is unchanged.


## PinMark 0.6.2 · 区域录屏与全屏录制

本次公开版汇总了 0.4.0 之后的录屏更新。截图、标注和继续编辑的用法保持不变。

- **区域录屏**　轻按并松开 ⌘ + ⇧，拖出选区，松开鼠标开始。选区外保留半透明蒙版，菜单栏显示计时。录制全屏可从 PinMark 菜单选择「录制整个屏幕」。
- **保存或取消**　再次轻按 ⌘ + ⇧，无声 MP4 自动挂到晾衣绳。录制中单独轻按 Shift 会丢弃本次录制。框选时按 Esc 可退出。⇧⌘4 仍用于截图。
- **取用视频**　单击复制文件，双击打开，长按或右键裁剪。默认保存位置为 `~/Pictures/PinMark/录屏`。
- **权限与升级**　录制前检查系统权限，避免应用报错遮挡系统授权提示。使用 Apple Development 签名的本地安装会在升级前核对签名身份。

截图需要 macOS 14+，内置录屏需要 macOS 15+。此版本发布源码和说明，在本机使用 Xcode 编译。

### English

Tap Command + Shift and drag to record a region, or record a full display from the menu bar. Tap Command + Shift again to save the silent MP4 to the line. Tap Shift alone to discard. The dim overlay stays outside the recording. PinMark checks permission before selection and verifies the signing identity when updating an Apple Development build.

[录屏操作](INSTALL.md#recording) · [权限设置](INSTALL.md#permissions) · [English guide](INSTALL.md#english) · [反馈](https://github.com/dingzhongyidzy/PinMark/issues)

## PinMark 0.4.0

**第一次打开，选好截图后最常做的一件事。** 可选画框标注、直接复制、写文字、钉在桌面、挂绳或收纳查找。已有用户升级沿用原习惯。菜单栏随时可换，新选择从下一张截图生效。

- 通过 Codex 安装时，可以先说明用途，由 Codex 预选。之后可用自然语言请 Codex 切换模式。应用内提供配置命令和原作入口。
- 保留 0.3 的继续编辑。图钉保存底图和分开的标注，重新打开可移动、修改、删除。⌘C 仅导出合成图片。
- 这一版的起点是给 AI 说明界面修改时，反复在截图、拖图和标注之间切换。六个用途是初始选择。后续排序见 [反馈规则](CONTRIBUTING.md)。

### English

Choose what happens after a screenshot. Start with annotation, instant copy, text, a floating reference, the clothesline or quiet collection with local search. Change modes from the menu bar or ask Codex to configure the next capture. Updates retain existing settings.

Source preview for macOS 14+ and Xcode. [Installation](INSTALL.md) · [Original project by Alejandro Buján](https://github.com/alejandrobujan/tendedero/tree/v2.2.0) · [MIT license](LICENSE)
