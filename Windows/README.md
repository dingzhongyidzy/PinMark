# PinMark for Windows · 0.6.2 Beta

[下载 Windows x64 安装包](https://github.com/dingzhongyidzy/PinMark/releases/download/v0.6.2/PinMark-0.6.2-Windows-x64-Setup.exe) · [校验文件](https://github.com/dingzhongyidzy/PinMark/releases/download/v0.6.2/PinMark-0.6.2-Windows-x64-Setup.exe.sha256) · [macOS 版](../INSTALL.md)

适用于 Windows 10 版本 2004（内部版本 19041）及以上的 x64 电脑和 Windows 11 x64。安装包内含 .NET 桌面运行库。界面为简体中文，首次公开测试版尚未使用 Authenticode 签名，Windows 可能显示未知发布者。请只从本项目 Releases 下载，如有疑问可对比同页 SHA-256 校验文件。

## 第一次截图

1. 运行下载的 Setup.exe，按提示安装到当前用户的应用目录。完成后启动 PinMark，以后可以从「开始」菜单打开。
2. 选「画框和标注」，点「开始使用」。按 **Ctrl + Shift + 4**，在鼠标所在的屏幕上拖出截图范围。
3. 在浮窗里拖动鼠标画红框，点箭头后从起点拖向目标。按 **Ctrl + C** 复制，再到对话框按 **Ctrl + V**。
4. 想留着继续改，点左侧图钉或按 Esc 保存并收回。按 **Ctrl + Alt + T** 打开晾衣绳，右键卡片选「继续编辑」。

任务栏右下角的 PinMark 图标可能在「显示隐藏的图标」里。单击展开晾衣绳，右键可录屏、调整截图用途、打开截图文件夹、设置登录时打开或退出。PinMark 只处理自己触发的截图，Windows 自带的 Win + Shift + S 仍由系统接管。

## 快捷键

| 操作 | 按键 |
| --- | --- |
| 框选截图 / 截取鼠标所在屏幕 | Ctrl + Shift + 4 / Ctrl + Shift + 3 |
| 框选录屏，松开鼠标开始 / 停止并保存 | Ctrl + Shift + R，再按一次完成 |
| 取消并丢弃录屏 | Ctrl + Shift + X |
| 取消框选 | Esc 或鼠标右键 |
| 展开或收起晾衣绳 / 搜索 | Ctrl + Alt + T / Ctrl + Alt + F |
| 复制合成图 | Ctrl + C |
| 撤销 / 重做 | Ctrl + Z / Ctrl + Shift + Z 或 Ctrl + Y |
| 移动浮窗 / 缩放 | Alt + 拖动 / 鼠标滚轮 |

如果快捷键被其他程序占用，右键托盘图标可直接使用对应菜单。为减少与输入法和系统快捷键冲突，Windows 版用带字母的组合键控制录制，单独按 Shift 不会丢弃视频。

## 按自己的习惯使用

- **六种用途**。画框和标注、直接复制、添加文字、钉在桌面参考、挂到晾衣绳、整理和查找。右键托盘图标选择「截图用途」随时更换。
- **继续编辑**。支持矩形、椭圆、箭头、直线、手绘和文字。点击「格式」改颜色、线宽和字号。选择指针后拖动标注、拉角点调整形状或拖拽箭头端点。方向键微调，双击文字修改，Delete 删除。图钉会保留可编辑图层，复制只输出当前画面，× 放弃本次修改。
- **桌面参考**。拖动浮窗移动，滚轮缩放，双击进入标注。可同时放多张图。
- **晾衣绳**。指针在屏幕顶部中央停留片刻即可展开。单击卡片复制、双击打开、拖出文件，右键或长按查看更多操作。从绳上移除只隐藏卡片，在托盘菜单可恢复。
- **搜索**。按文件名、日期或标注文字过滤。本机 OCR 可用时，会额外尝试索引最近 150 张卡片中的截图。识别能力取决于 Windows 语言包和系统接口。
- **录屏**。一次框选一块屏幕。选区外会变暗，可以正常点击。留有空间时，选区外显示计时和完成按钮。也可从托盘录制当前整屏。视频为无声 H.264 MP4，包含指针，目标 24 帧/秒。结束后自动挂到晾衣绳，右键选「裁剪录屏」可另存副本。录屏与裁剪依赖 Windows 媒体组件，精简系统或 N 版可能缺少编码器。

## 文件、升级与卸载

原始截图在「图片」下的 `PinMark` 文件夹，合成图在其「标注」子文件夹，视频在「录屏」。设置、可编辑标注和搜索索引保存在 `%LOCALAPPDATA%\PinMark`，请保留原图文件名以便再次编辑。应用在本机处理图片，不自动上传截图或录屏。

升级前先用图钉收回正在编辑的图片，完成录制后从托盘退出。运行新版安装程序即可。可以在 Windows 的「已安装的应用」中卸载 PinMark，个人截图、视频、标注和偏好设置会保留。

## 开发与测试

使用 .NET 10 SDK、Python 3 和 NSIS 3，在仓库根目录运行以下命令。可以通过环境变量 `MAKENSIS` 指定编译器路径。

```sh
dotnet run --project Windows/GeometryTests -c Release
python Windows/package.py
```

安装包及校验文件在 `Windows/artifacts`。在没有安装过 PinMark 的一次性 Windows 测试账户中运行 `./Windows/verify.ps1`，可验证静默安装、启动、标注图层读写、晾衣绳和卸载。设置 `PINMARK_TEST_MEDIA=1` 可额外用合成色块验证视频编码与取消。

PinMark 是基于 [Alejandro Buján 的 Tendedero](https://github.com/alejandrobujan/tendedero) 的独立改编。Windows 界面及录屏实现使用 C#、WPF 和 Windows 媒体 API。保留原作者的 [MIT 许可](../LICENSE)。

### Windows 自动化验收

[测试脚本](verify.ps1) 会在独立账户中安装 EXE、运行内置自测、检查应用启动，最后卸载测试副本。可以在干净的 Windows 测试环境中用 PowerShell 运行以下命令。

```powershell
dotnet run -c Release --project Windows/GeometryTests
python Windows/package.py
./Windows/verify.ps1
```

[GitHub Actions 工作流模板](windows.yml.example) 包含 Windows 构建、测试和上传构建产物的步骤。模板自身不会执行，不会发布 Release。它只需要仓库内容读取权限。启用时由维护者通过有权提交工作流的 GitHub 账号将其保存到 `.github/workflows/windows.yml`。

手动运行时，勾选 `published` 可在另一台干净的 Windows 测试机上下载 v0.6.2 的公开 EXE，核对固定的 SHA-256 后运行安装、启动与卸载测试。勾选 `media` 还会测试合成画面的 MP4 编码与取消。实际桌面录制、全局快捷键和多屏交互仍需人工检查。
