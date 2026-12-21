# PinMark for macOS · Install and use

在 Windows 上使用？[下载 Windows 安装包和查看快捷键](Windows/README.md)。

[第一次使用](#第一次使用) · [录屏与快捷键](#recording) · [权限设置与排查](#permissions) · [调整和更新](#调整和更新) · [English](#english)

**[下载 PinMark 0.6.2 · Mac 通用版 DMG](https://github.com/dingzhongyidzy/PinMark/releases/download/v0.6.2/PinMark-0.6.2-universal.dmg)**　[SHA-256 校验文件](https://github.com/dingzhongyidzy/PinMark/releases/download/v0.6.2/PinMark-0.6.2-universal.dmg.sha256)

Apple 芯片和 Intel Mac 均可安装，无需 Xcode 或 Codex。截图和标注需要 macOS 14 及以上，内置录屏需要 macOS 15 及以上。

## 第一次使用

1. 打开 DMG，把 PinMark 拖到右侧的 Applications（应用程序）文件夹。复制完成后推出磁盘映像，从「应用程序」打开 PinMark。
2. 在首次设置里选择截图用途，确认「截图后立即响应」是否合适，再点「开始使用」。若 Tendedero 正在运行，可按提示切换，原应用和数据仍在。
3. 按 ⇧⌘4 框选一块区域。直接复制模式下，去对话框按 ⌘V。标注模式下，画框后按 ⌘C，再粘贴。默认 ⌃⌥T 展开晾衣绳。以后可从菜单栏的圆形笔尖图标进入「截图用途」切换模式。

> 此 DMG 内的应用采用临时签名，尚未经过 Apple 公证。如果首次打开时提示无法验证开发者，请先确认下载来源和文件完整性，再前往「系统设置 → 隐私与安全性」点「仍要打开」。[Apple 官方说明](https://support.apple.com/zh-cn/102445)

<details>
<summary>可选 · 检查 DMG 下载是否完整</summary>

将 DMG 和同一版本的校验文件下载到「下载」文件夹，保留原文件名。在终端执行以下命令，确认结果为 <code>OK</code>。如果校验失败，请停止安装并从本项目的 Releases 页面重新下载。

```sh
cd ~/Downloads
shasum -a 256 -c PinMark-0.6.2-universal.dmg.sha256
```

</details>

如需自行编译，可使用 [README 里的 Codex 提示](README.md)，或在源码目录运行 `scripts/install.sh`。编译需要 Xcode 和 macOS 15 或更新版本的 SDK。

勾选即时响应后，运行期间 macOS 截图和录屏默认保存到「图片 / PinMark」，系统浮动缩略图关闭，正常退出后恢复原设置。取消勾选会沿用系统设置，等文件落盘后才处理。若只存入剪贴板，请用 ⇧⌘5 的「选项」改为保存到文件夹。直接复制模式仍会保留截图文件，下一张截图会覆盖剪贴板。在 PinMark 自有目录中从绳上丢弃图片可能会把文件移入废纸篓。

<a id="recording"></a>
## 第一次录屏

录屏可以搭配任意截图用途，无需更改截图预设。首次使用先按下方的[权限设置](#permissions)授权。

1. **选范围。** 同时轻按 ⌘ Command 和 ⇧ Shift，两个键都松开后，在同一块屏幕上拖动鼠标框选。松开鼠标即开始录制。也可以点菜单栏 PinMark →「框选区域录屏」。要录全屏，选「录制整个屏幕」，录制的是鼠标所在的显示器。
2. **等菜单栏开始计时。** 区域录屏时，选区保持清晰，外侧压暗。可以照常点击、滚动和拖动，蒙版不会出现在成片里。视频录入光标，使用 H.264 编码，最高 30 帧/秒，不采集麦克风或系统声音。
3. **完成并保存。** 再轻按 ⌘ + ⇧，或在菜单栏选择「停止录屏并挂到晾衣绳」。视频会自动挂上去，保留剪贴板里的原内容。
4. **取用视频。** 单击卡片复制视频文件，双击打开播放，也可以拖到支持视频的应用中。长按或右键选择「裁剪录屏…」会打开裁剪工具。保存裁剪会更新原文件，想保留原片可先复制一份。

**本次不想保留？** 正在录制时，单独轻按 Shift 或选择「取消并丢弃本次录屏」。这会删除本次临时文件，不生成卡片。若还在框选，按 Esc、单按 Shift 或点鼠标右键即可退出。

### 快捷键速查

| 当前状态 | 默认按键 | 结果 |
| --- | --- | --- |
| 待机 | ⌘ + ⇧ | 进入区域框选，拖动并松开开始 |
| 框选中 | Esc 或单按 ⇧ | 退出框选 |
| 录制中 | ⌘ + ⇧ | 保存 MP4 并挂绳 |
| 录制中 | **单按 ⇧** | **丢弃本次录制** |
| 截图 | ⇧⌘4 / ⇧⌘3 | macOS 区域截图 / 全屏截图 |
| 晾衣绳 | ⌃⌥T / ⌃⌥F | 显示或隐藏 / 搜索 |

轻按 ⌘ + ⇧ 时，两键在约半秒内松开。单独轻按 Shift 的识别时间约为 0.32 秒。按住 Shift 打字、点击鼠标或按 ⇧⌘4 截图不会触发这两个手势。如果习惯单按 Shift 切换输入法，建议在 PinMark 菜单中取消勾选「更多晾衣绳选项 → 快捷键 → 轻按 ⇧⌘ 开始或停止录屏」，改用菜单录屏。

### 存放位置

PinMark 把 MP4 保存到应用设置的截图文件夹下的「录屏」子目录，默认为 `~/Pictures/PinMark/录屏`。在 Finder 按 ⇧⌘G 并粘贴路径即可前往。自定义过截图文件夹时，也可右键视频卡片，在 Finder 中定位文件。

macOS 14 用户可以按 ⇧⌘5 打开[系统录屏工具](https://support.apple.com/zh-cn/102618)。将系统录屏保存到 PinMark 设置的截图目录，并确保应用正在监听该目录，即可自动挂绳。上面的两键录屏手势只控制 PinMark 内置录制。

<a id="permissions"></a>
## 录屏权限设置与排查

### 首次允许录屏

1. 点击菜单栏 PinMark →「框选区域录屏」。macOS 提示授权时，点「打开系统设置」。
2. 在「系统设置 → 隐私与安全 → 录屏与系统录音」中，打开**上半部分**的 **PinMark.app**。下方「仅系统录音」不能授权录制画面。PinMark 的无声录屏无需开启麦克风。
3. 若系统提示，选「退出并重新打开」。回到 PinMark 再轻按 ⌘ + ⇧。第一次请求权限不会自动开始录制。

不同系统版本的选项名称可能稍有差异，见 [Apple 录屏权限说明](https://support.apple.com/zh-cn/guide/mac-help/mchld6aa7d23/mac)。

### 开关已打开，仍提示需要权限

- **先重启应用。** 从菜单栏退出 PinMark，再打开「应用程序」中的 PinMark。确认授权的应用和正在运行的应用是同一份。
- **升级后仍不生效。** 旧版本的本地临时签名可能与新版本不匹配。在上述录屏设置中移除旧的 PinMark 条目，点「＋」重新添加当前安装的 PinMark.app，打开开关并按提示重启。只需调整 PinMark 这一项。
- **菜单能录，快捷键无反应。** 检查「更多晾衣绳选项 → 快捷键」里的录屏手势是否启用。两键轻按后要全部松开。

<details>
<summary>可选检查 · 查看 PinMark 自身的授权结果和签名说明</summary>

以下命令通过 macOS 启动已安装的 PinMark 进行检查，不录制画面。它适用于默认安装路径。若装在个人应用程序目录，把路径改为 `"$HOME/Applications/PinMark.app"`。

```sh
report=$(mktemp -t PinMarkAccess)
open -ng --stdout "$report" /Applications/PinMark.app --args --check-recording-access
for i in {1..30}; do [[ -s "$report" ]] && break; sleep 0.1; done
cat "$report"
unlink "$report"
```

`screenRecording=allowed` 表示已授权，`screenRecording=notGranted` 表示系统尚未授予当前应用录屏权限。没有输出时先检查应用路径。

从源码构建默认使用本机临时签名，升级后可能需要重新授权。已使用 Apple Development 证书的安装版本，更新脚本会沿用原签名身份并核对签名要求。缺少相应证书时会停止更新。详见 [Apple 代码签名与应用身份说明](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements)。

</details>

## 调整和更新

更改用途可从菜单栏操作，或让 Codex 执行下列命令。实际路径也可能在 `~/Applications`。切换预设会重设自动复制和新图展示选项，保留截图目录和已有标注。

```sh
tool="/Applications/PinMark.app/Contents/MacOS/PinMark"
"$tool" --list-modes
"$tool" --set-mode copy
"$tool" --mode
```

更新前先把正在编辑的图用图钉收回，从菜单栏正常退出 PinMark，让它恢复系统截图设置。使用 DMG 时，把新版拖到「应用程序」并替换旧版，再重新打开。更换签名后可能需要重新授权录屏。使用源码时，在新版源码目录运行 `scripts/install.sh`，旧应用会备份在当前项目的 `build/` 下。卸载时退出后移除应用即可，个人图片和标注数据保留。

## English

[Download the universal DMG](https://github.com/dingzhongyidzy/PinMark/releases/download/v0.6.2/PinMark-0.6.2-universal.dmg) for Apple silicon and Intel Macs. Requires macOS 14+ for screenshots or 15+ for recording. No Xcode or Codex required. Open the DMG, drag PinMark into Applications and launch it from there. The app is ad hoc signed and has not been notarized by Apple. If macOS cannot verify the developer, verify the source and checksum before following [Apple’s instructions](https://support.apple.com/en-us/102445).

Pick an action, review the storage checkbox and click Get started. Try ⇧⌘4. The immediate option temporarily saves screenshots and recordings to Pictures/PinMark and hides floating thumbnails. Quit normally to restore your settings. With the option off, save screenshots to a folder so the app can see them. Copy mode also saves a file and replaces the clipboard. Discarding an image from a PinMark-managed folder can move it to Trash.

Use After capture in the menu bar or the commands above to switch actions. Before updating, return drafts to the line with the pin button. Quit PinMark and replace it in Applications using the new DMG. For source builds, run `scripts/install.sh` from the new source directory with Xcode and the macOS 15 SDK or newer. Codex is optional and external. The app does not automatically send your images to a model.

### Recording and permissions · macOS 15+

1. Choose **Record selected area** in PinMark. In **System Settings → Privacy & Security → Screen & System Audio Recording**, enable PinMark in the screen recording section. Audio-only access does not grant screen access. Quit and reopen if prompted. Granting permission does not start a recording.
2. Tap and release **Command + Shift**, drag across one display and release the mouse. The area stays clear, with a dim overlay outside it. Wait for the menu bar timer. For a full display, choose **Record entire display**.
3. Tap **Command + Shift** again to save. **Tapping Shift alone while recording discards the take.** Esc cancels the selection before recording starts. Use the menu to finish or discard if you turn off the gesture under More line options → Shortcut.
4. The silent H.264 MP4 includes the pointer and appears on the line. No microphone or system audio is captured. The default folder is `~/Pictures/PinMark/录屏`. Click to copy the file, double-click to open, or hold to trim. Saving a trim changes the original.

If access stops working after a local rebuild, quit PinMark and reopen the installed app. If necessary, remove only the old PinMark entry from the screen recording settings, add the current app and enable it again. The optional check above reports the app’s own permission status. On macOS 14, use **Shift + Command + 5** for system recording.
