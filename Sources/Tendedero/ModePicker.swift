import AppKit
import SwiftUI

struct ModePicker: View {
  let first: Bool
  var preselected = false
  @State var selected: CaptureMode
  @State var instant: Bool
  let apply: (CaptureMode, Bool) -> Void
  let cancel: () -> Void
  private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible())]

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack(spacing: 10) {
        Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 44, height: 44)
        VStack(alignment: .leading, spacing: 3) {
          Text(
            preselected
              ? pm("确认你的截图设置", "Confirm your screenshot settings")
              : pm("截完图，你最常做什么？", "What do you do after a screenshot?")
          )
          .font(.system(size: 21, weight: .semibold))
          Text(
            preselected
              ? pm(
                "已选好常用动作。确认保存方式后就可以开始了。",
                "Your action is selected. Review how captures are saved below.")
              : pm(
                "先选一个常用动作。以后可以从菜单栏或通过 Codex 更改。",
                "Pick one action. Change it later in the menu bar or with Codex.")
          )
          .foregroundStyle(.secondary).font(.callout)
        }
      }
      LazyVGrid(columns: columns, spacing: 10) {
        ForEach(CaptureMode.allCases) { mode in
          let active = selected == mode
          Button(action: { selected = mode }) {
            VStack(alignment: .leading, spacing: 6) {
              HStack(spacing: 8) {
                Image(systemName: mode.symbol).frame(width: 20)
                  .foregroundStyle(active ? Color.blue : Color.secondary)
                Text(mode.title).font(.system(size: 14, weight: .semibold))
                Spacer()
                Image(systemName: active ? "checkmark.circle.fill" : "circle")
                  .foregroundStyle(active ? Color.blue : Color.secondary.opacity(0.45))
              }
              Text(mode.hint).font(.system(size: 12)).foregroundStyle(.secondary)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
            .background(
              active ? Color.blue.opacity(0.085) : Color(nsColor: .controlBackgroundColor),
              in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay(
              RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(
                  active ? Color.blue : Color.secondary.opacity(0.18), lineWidth: active ? 1.6 : 0.7
                )
            )
            .contentShape(Rectangle())
          }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
        }
      }
      if first {
        VStack(alignment: .leading, spacing: 5) {
          Toggle(pm("截图后立即响应", "Respond immediately"), isOn: $instant)
          Text(
            instant
              ? pm(
                "运行时将系统截图和录屏存到「图片 / PinMark」，关闭系统缩略图。退出时恢复。",
                "Save captures and recordings to Pictures / PinMark and hide macOS thumbnails while running. Restore settings on quit."
              )
              : pm(
                "保留系统设置。等截图保存为文件后生效，仅存入剪贴板的截图不会触发。",
                "Keep macOS settings. Requires screenshots saved as files. Clipboard-only captures are skipped."
              )
          )
          .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
      }
      HStack(spacing: 6) {
        Image(systemName: "camera.viewfinder")
        Text(pm("按 ⇧⌘4 框选屏幕即可试用。", "Try it with ⇧⌘4."))
        if selected == .find {
          Text((Shortcut.search?.display ?? "") + " " + L("Search the line")).bold()
        }
        if selected == .copy {
          Text(pm("新截图会替换剪贴板内容。", "Replaces your clipboard.")).foregroundStyle(.secondary)
        }
      }.font(.callout)
      Divider()
      HStack(spacing: 10) {
        VStack(alignment: .leading, spacing: 3) {
          Link("Tendedero · Alejandro Buján ↗", destination: CaptureMode.upstream)
          Text(pm("基于原作独立改编 · 更多功能见晾衣绳选项", "Independent adaptation · More line options"))
            .foregroundStyle(.secondary)
        }.font(.caption)
        Spacer()
        Button(first ? pm("退出", "Quit") : pm("取消", "Cancel"), action: cancel)
          .keyboardShortcut(.cancelAction)
        Button(first ? pm("开始使用", "Get started") : pm("保存", "Save")) { apply(selected, instant) }
          .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
      }
    }
    .padding(24).frame(width: 558)
    .background(Color(nsColor: .windowBackgroundColor))
  }
}

@MainActor
enum ModeDialog {
  static func choose(first: Bool) -> (CaptureMode, Bool)? {
    var result: (CaptureMode, Bool)?
    let picker = ModePicker(
      first: first,
      preselected: first && UserDefaults.standard.string(forKey: CaptureMode.key) != nil,
      selected: .current(), instant: first || Inbox.isEnabled,
      apply: { mode, instant in
        result = (mode, instant)
        NSApp.stopModal()
      },
      cancel: { NSApp.stopModal() })
    let host = NSHostingView(rootView: picker)
    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: host.fittingSize),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.title = "PinMark"
    window.contentView = host
    window.isReleasedWhenClosed = false
    window.center()
    NSApp.activate(ignoringOtherApps: true)
    NSApp.runModal(for: window)
    window.orderOut(nil)
    return result
  }
}
