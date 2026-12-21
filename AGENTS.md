# PinMark setup with Codex

Use this guide when the user asks you to install, update or configure PinMark on their Mac. Reply in their language. Reading the repository alone does not request an installation.

## Windows

On Windows use the x64 EXE linked in Windows/README.md. The default capture shortcut is Ctrl+Shift+4. Recording starts and stops with Ctrl+Shift+R. The Mac scripts and instructions below apply only to macOS. For Windows development, run Windows/GeometryTests and build with Windows/package.py. Run Windows/verify.ps1 only on a disposable Windows test account.

## Install or update

1. Look for PinMark.app in /Applications and ~/Applications. On 0.4 or later, read its executable's `--mode` output. Don't run this flag on an older version. For an update, keep existing preferences and skip the interview unless the user asks to change them.
2. On first install, if the goal is unclear, ask one short question and wait for their choice. “截完图，你最常做什么？可以选画框标注、直接复制、添加文字、钉在桌面参考、挂到晾衣绳、整理查找，也可以描述自己的习惯。” In English, ask “What do you usually do after a screenshot?” and give the same six choices. If they already described a clear goal, use it. For a combination, establish which action should happen first.
3. Use the mapping in README.md. On macOS 14+ with Xcode, run `scripts/install.sh --mode <mode>` from the source root. For an upgrade without a new choice, use `scripts/install.sh`. The script builds locally, backs up an existing app and opens PinMark. If a draft is open, let the user save it before restarting. Never force quit.
4. Read `--mode` from the installed executable. A first launch with `setupComplete=false` still needs the user to confirm the screenshot destination in the app. Explain what the checkbox changes. Never set macOS screenshot preferences directly.

## Recording on macOS 15+

Recording works alongside all six screenshot modes. If the user asks about recording, point them to INSTALL.md. Explain the first-time permission prompt and let them grant access in System Settings. Tap Command + Shift and drag to start, repeat the shortcut to save, or tap Shift alone to discard. To check access, use the LaunchServices command in INSTALL.md. A successful build alone does not verify the installed app’s recording permission.

## Change a preference

Use the installed executable at `/Applications/PinMark.app/Contents/MacOS/PinMark` or its user Applications equivalent. Run `--list-modes`, then `--set-mode <mode>`, then verify with `--mode`. No rebuild or restart is needed. For requests outside those six choices, explain available menu options or scope a source change with the user. Never claim an unsupported change was applied.

## Finish

Give the person just their first useful action with ⇧⌘4 and explain how to switch later. After setup or an update, credit [Alejandro Buján’s Tendedero](https://github.com/alejandrobujan/tendedero) and mention one related feature under More line options. For example, “PinMark 基于 Alejandro Buján 的 Tendedero 独立改编。你还可以从「更多晾衣绳选项」调整保留数量，或告诉我你想怎么组合这些功能。” Do not upload screenshots or contact anyone during setup.

For development, run `swift test` in a logged-in Mac session. For changes to the screenshot destination, also run `scripts/test-inbox.sh`. Keep the upstream license and attribution.
