import AppKit

/// Wait for both modifiers to be released. No character or key code is read.
/// Count key presses in both event streams so a macOS shortcut consumed by
/// the system (e.g. ⇧⌘4) can still cancel the gesture.
struct ModifierTap {
  enum Action { case toggle, cancel }
  private var shiftOnly = true
  struct Activity: Equatable {
    let keys: UInt32
    let hardwareKeys: UInt32
    let clicks: UInt32
    static func current() -> Self {
      Self(
        keys: CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown),
        hardwareKeys: CGEventSource.counterForEventType(.hidSystemState, eventType: .keyDown),
        clicks: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel].reduce(0) {
          $0 &+ CGEventSource.counterForEventType(.combinedSessionState, eventType: $1)
        })
    }
  }
  private var started: TimeInterval?
  private var initial: Activity?
  private var paired = false
  private var cancelled = false
  private var releasedOne = false

  mutating func update(
    _ flags: NSEvent.ModifierFlags, at time: TimeInterval, activity: Activity,
    lastKey: TimeInterval = -.infinity
  ) -> Action? {
    let held = flags.intersection([.command, .shift, .option, .control, .function])
    if held.isEmpty {
      defer { self = ModifierTap() }
      guard let started, !cancelled, initial == activity, time >= started, lastKey < started else {
        return nil
      }
      if paired && time - started <= 0.55 { return .toggle }
      if shiftOnly && time - started <= 0.32 { return .cancel }
      return nil
    }
    if held != .shift { shiftOnly = false }
    if started == nil {
      started = time
      initial = activity
    }
    if held == [.command, .shift] {
      if releasedOne { cancelled = true }
      paired = true
    } else if held == .command || held == .shift {
      if paired { releasedOne = true }
    } else {
      cancelled = true
    }
    return nil
  }
}

@MainActor
final class RecordingShortcut {
  private var gesture = ModifierTap()
  private var monitors: [Any] = []
  private let action: (ModifierTap.Action) -> Void
  init(action: @escaping (ModifierTap.Action) -> Void) { self.action = action }

  func setEnabled(_ enabled: Bool) {
    for monitor in monitors { NSEvent.removeMonitor(monitor) }
    monitors.removeAll()
    gesture = ModifierTap()
    guard enabled else { return }
    if let global = NSEvent.addGlobalMonitorForEvents(
      matching: .flagsChanged, handler: { [weak self] in self?.changed($0) })
    {
      monitors.append(global)
    }
    if let local = NSEvent.addLocalMonitorForEvents(
      matching: .flagsChanged,
      handler: { [weak self] event in
        self?.changed(event)
        return event
      })
    {
      monitors.append(local)
    }
  }

  private func changed(_ event: NSEvent) {
    let now = ProcessInfo.processInfo.systemUptime
    let last =
      now
      - min(
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown),
        CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown))
    if let result = gesture.update(
      event.modifierFlags, at: event.timestamp, activity: .current(), lastKey: last),
      now - event.timestamp < 0.35
    {
      DispatchQueue.main.async { [weak self] in self?.action(result) }
    }
  }
}
