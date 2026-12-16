import AppKit

// Run with LaunchServices so macOS checks PinMark, not a terminal host.
// This reports the app's own access without requesting permission or recording.
if CommandLine.arguments.dropFirst().first == "--check-recording-access" {
  print(CGPreflightScreenCaptureAccess() ? "screenRecording=allowed" : "screenRecording=notGranted")
  exit(0)
}

if let status = CaptureMode.command(Array(CommandLine.arguments.dropFirst())) { exit(status) }

MainActor.assumeIsolated {
  let app = NSApplication.shared
  // Both versions manage the same macOS screenshot preferences. Let the
  // original restore its settings before PinMark takes a snapshot of them.
  if let original = NSRunningApplication.runningApplications(
    withBundleIdentifier: "app.tendedero.Tendedero"
  ).first {
    app.setActivationPolicy(.accessory)
    let alert = NSAlert()
    alert.messageText = pm("切换到 PinMark？", "Switch to PinMark?")
    alert.informativeText = pm(
      "Tendedero 正在接收截图。切换时将正常退出原版，保留它的应用和数据，避免两个浮窗同时弹出。",
      "Tendedero is running. Switching will quit it without removing the app or its data.")
    alert.addButton(withTitle: pm("切换到 PinMark", "Switch to PinMark"))
    alert.addButton(withTitle: pm("继续用原版", "Keep Tendedero"))
    app.activate(ignoringOtherApps: true)
    guard alert.runModal() == .alertFirstButtonReturn else { exit(0) }
    original.terminate()
    let until = Date().addingTimeInterval(5)
    while !original.isTerminated && Date() < until {
      RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }
    if !original.isTerminated {
      let failed = NSAlert()
      failed.messageText = pm(
        "请先从菜单栏退出 Tendedero，再打开 PinMark。",
        "Quit Tendedero from the menu bar before opening PinMark.")
      failed.runModal()
      exit(0)
    }
  }
  let delegate = AppDelegate()
  app.delegate = delegate
  app.setActivationPolicy(.accessory)
  withExtendedLifetime(delegate) { app.run() }
}
