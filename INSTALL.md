# 安装与更新 · Install and update

需要 macOS 14+、Xcode 和当前用户的图形桌面。源码版在本机编译并用本地签名运行。支持简体中文和英文。未提供经过 Apple 公证的安装包。

## 第一次使用

1. 在 Codex 发送 [README 中的安装提示](README.md)。也可以在终端进入项目目录运行 `scripts/install.sh`，让应用询问用途。
2. 通过 Codex 选过用途时，应用会预选对应项。确认「截图后立即响应」是否合适，再点「开始使用」。若 Tendedero 正在运行，可按提示切换，原应用和数据仍在。
3. 按 ⇧⌘4 框选一块区域。直接复制模式下，去对话框按 ⌘V。标注模式下，画框后按 ⌘C，再粘贴。默认 ⌃⌥T 展开晾衣绳。

勾选即时响应后，运行期间 macOS 截图和录屏默认保存到「图片 / PinMark」，系统浮动缩略图关闭，正常退出后恢复原设置。取消勾选会沿用系统设置，等文件落盘后才处理。若只存入剪贴板，请用 ⇧⌘5 的「选项」改为保存到文件夹。直接复制模式仍会保留截图文件，下一张截图会覆盖剪贴板。在 PinMark 自有目录中从绳上丢弃图片可能会把文件移入废纸篓。

## 调整和更新

更改用途可从菜单栏操作，或让 Codex 执行下列命令。实际路径也可能在 `~/Applications`。切换预设会重设自动复制和新图展示选项，保留截图目录和已有标注。

```sh
tool="/Applications/PinMark.app/Contents/MacOS/PinMark"
"$tool" --list-modes
"$tool" --set-mode copy
"$tool" --mode
```

更新时先把正在编辑的图用图钉收回，再从新版源码目录运行 `scripts/install.sh`。旧应用备份在当前项目的 `build/` 下。更换版本前先正常退出，以恢复系统截图设置。卸载时退出后移除应用即可，个人图片和标注数据保留。

## English

On macOS 14+ with Xcode, run `scripts/install.sh` from the source directory or use the Codex prompt in [README](README.md). This builds and signs locally for your Mac. Pick an action, review the storage checkbox and click Get started. Try ⇧⌘4. The immediate option temporarily saves screenshots and recordings to Pictures/PinMark and hides floating thumbnails. Quit normally to restore your settings. With the option off, save screenshots to a folder so the app can see them. Copy mode also saves a file and replaces the clipboard. Discarding an image from a PinMark-managed folder can move it to Trash.

Use After capture in the menu bar or the commands above to switch actions. Before updating, return drafts to the line with the pin button. Run `scripts/install.sh` from the new source directory to keep preferences and back up the previous app. Codex is optional and external. The app does not automatically send your images to a model.
