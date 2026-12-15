import AppKit

// Keep an in-progress annotation safe. A menu bar process without visible
// document windows can quit normally and restore the screenshot preferences.
let target = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath()
for app in NSRunningApplication.runningApplications(withBundleIdentifier: "local.dingwawa.PinMark")
{
  guard app.bundleURL?.resolvingSymlinksInPath().path == target.path,
    let windows = CGWindowListCopyWindowInfo(.optionAll, kCGNullWindowID) as? [[String: Any]],
    !windows.contains(where: { w in
      guard w[kCGWindowOwnerPID as String] as? Int32 == app.processIdentifier,
        let bounds = w[kCGWindowBounds as String] as? [String: Double]
      else { return false }
      return (bounds["Height"] ?? 0) > 60
        && (w[kCGWindowIsOnscreen as String] as? Bool == true
          || (w[kCGWindowLayer as String] as? Int) == Int(CGWindowLevelForKey(.floatingWindow)) - 1)
    })
  else {
    print("Save pending edits and quit PinMark from the menu bar, then retry.")
    exit(1)
  }
  _ = app.terminate()
  let deadline = Date().addingTimeInterval(6)
  while !app.isTerminated && Date() < deadline {
    RunLoop.current.run(until: Date().addingTimeInterval(0.1))
  }
  guard app.isTerminated else {
    print("Could not quit PinMark safely.")
    exit(1)
  }
}
