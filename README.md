# PinMark

**截完图，你最常做什么？** 选一次，之后每次按 ⇧⌘4，PinMark 都按你的习惯处理。

A macOS menu bar app for screenshots. Pick what happens next. Annotate, copy, add text, float a reference, hang a capture or search recent images. Change your choice from the menu bar or with Codex.

[安装与更新 · Install](INSTALL.md) · [标注操作](docs/EDITING.md) · [反馈与投票 · Feedback](CONTRIBUTING.md) · [更新记录](CHANGELOG.md)

<img src="docs/setup.png" width="558" alt="首次使用时选择截图用途与保存方式">

## 用 Codex 安装

直接把这句话发给能访问你这台 Mac 的 Codex。

> 帮我从 https://github.com/dingzhongyidzy/PinMark 安装 PinMark 到这台 Mac，阅读项目里的 AGENTS.md。先问我截完图最常做什么，给我几个选项。选好后帮我设置、验证，告诉我怎么试第一张截图，以及原作还有哪些功能。

> Help me install PinMark on this Mac from https://github.com/dingzhongyidzy/PinMark and read AGENTS.md, ask how I use screenshots, configure my choice, verify it and show me how to try it.

也可以[下载源码](https://github.com/dingzhongyidzy/PinMark/archive/refs/heads/main.zip)，解压后在项目根目录运行 `scripts/install.sh`。需要 macOS 14 或更新版本和 Xcode。首次打开时确认保存方式。已有用户升级会保留原设置。

## 选一个常用动作

| 用途 | 截图后 | 模式 |
| --- | --- | --- |
| 画框和标注 | 浮窗里直接框出要改的地方，按 ⌘C 复制 | `annotate` |
| 直接复制 | 不弹出编辑器，新图替换剪贴板内容，按 ⌘V 粘贴 | `copy` |
| 添加文字 | 点图片输入说明，回车确认，按 ⌘C | `text` |
| 钉在桌面参考 | 浮在其他窗口上，可拖动或缩放 | `pin` |
| 挂到晾衣绳 | 短暂展开晾衣绳，从卡片拖出图片 | `hang` |
| 整理和查找 | 安静收纳，默认按 ⌃⌥F 搜索绳上截图里的文字 | `find` |

菜单栏 → **截图用途** 可以改选，下一张生效。也可以告诉 Codex「把 PinMark 改成截完就能粘贴」。在「关于原作与 Codex 调整」点「复制给 Codex」，可获得含本机工具路径的提示词。PinMark 自身没有内置聊天模型，也不会自动把图发给 Codex。

## 把修改意见贴进对话

<img src="docs/annotate.png" width="612" alt="用红框和箭头指明按钮，旁边写着这个按钮往右移 12 px">

我会框住按钮，画个箭头，在旁边写「这个按钮往右移 12 px」，按 ⌘C，再去对话框按 ⌘V。还要回来改？点图钉收回，长按卡片或右键选「继续编辑」。矩形、箭头和文字都能单独调整。复制导出的是合成图片，点图钉才保存可编辑版本。

## 你还想少做哪一步？

到 [Issues](https://github.com/dingzhongyidzy/PinMark/issues) 给相同需求点 👍，或[提交新的使用场景](https://github.com/dingzhongyidzy/PinMark/issues/new?template=feature_request.yml)。下一轮先看有多少人遇到同一个问题，再看它发生得有多频繁。

## 关于原作

PinMark 是基于 [Alejandro Buján 的 Tendedero v2.2.0](https://github.com/alejandrobujan/tendedero/tree/v2.2.0) 的独立改编。晾衣绳、拖放、悬浮参考和本地搜索来自原作。PinMark 加入了用途选择、快捷标注、可继续编辑的标注文件和 Codex 配置入口。想多用一些原作功能，可以打开「更多晾衣绳选项」，或告诉 Codex 想怎样组合它们。

Independent adaptation of Tendedero by Alejandro Buján. PinMark uses its own name and icon. No upstream endorsement is implied. Original copyright and MIT terms are preserved in [LICENSE](LICENSE).
