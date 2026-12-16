import AVFoundation
import AppKit
import ScreenCaptureKit
import XCTest

@testable import PinMark

final class RecordingTests: XCTestCase {
  func testModifierTapOnlyOnCleanRelease() {
    var tap = ModifierTap()
    typealias Activity = ModifierTap.Activity
    let start = Activity(keys: 41, hardwareKeys: 50, clicks: 19)
    func run(
      _ sequence: [NSEvent.ModifierFlags], end: Activity? = nil,
      duration: TimeInterval = 0.2, last: TimeInterval = 0
    ) -> ModifierTap.Action? {
      for (i, flags) in sequence.enumerated() {
        XCTAssertNil(tap.update(flags, at: 10 + Double(i) * 0.03, activity: start))
      }
      return tap.update([], at: 10 + duration, activity: end ?? start, lastKey: last)
    }
    let regular: [NSEvent.ModifierFlags] = [.command, [.command, .shift], .shift]
    XCTAssertEqual(run(regular), .toggle)
    XCTAssertEqual(run([.shift, [.command, .shift], .command]), .toggle)
    XCTAssertNil(run([.command]))
    XCTAssertEqual(run([.shift]), .cancel)
    XCTAssertNil(run([.shift], duration: 0.6))
    XCTAssertNil(run([.shift], last: 10.03))
    XCTAssertNil(run([.shift], end: Activity(keys: 42, hardwareKeys: 51, clicks: 19)))
    XCTAssertNil(run([.shift], end: Activity(keys: 41, hardwareKeys: 50, clicks: 20)))
    XCTAssertNil(run(regular, duration: 0.9))
    XCTAssertNil(run(regular, end: Activity(keys: 42, hardwareKeys: 50, clicks: 19)))
    XCTAssertNil(run(regular, end: Activity(keys: 41, hardwareKeys: 51, clicks: 19)))
    XCTAssertNil(run(regular, end: Activity(keys: 41, hardwareKeys: 50, clicks: 20)))
    XCTAssertNil(run(regular, last: 10.05))
    XCTAssertNil(run([.command, [.command, .shift, .option], [.command, .shift]]))
    XCTAssertNil(run(regular + [[.command, .shift]]))
    XCTAssertEqual(run(regular), .toggle)
  }

  @MainActor func testRecordOnlySyntheticWindowAndHangOnce() async throws {
    guard #available(macOS 15.0, *),
      ProcessInfo.processInfo.environment["PINMARK_RECORD_TEST"] == "1",
      CGPreflightScreenCaptureAccess()
    else { throw XCTSkip("Optional screen recording test needs an authorized graphical session.") }
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 80, y: 90, width: 320, height: 200), styleMask: .borderless,
      backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.backgroundColor = .systemBlue
    window.orderFrontRegardless()
    defer { window.orderOut(nil) }
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let content = try await SCShareableContent.excludingDesktopWindows(
      true, onScreenWindowsOnly: true)
    let ownWindow = try XCTUnwrap(
      content.windows.first {
        $0.windowID == CGWindowID(window.windowNumber)
          && $0.owningApplication?.processID == ProcessInfo.processInfo.processIdentifier
      })
    let recorder = ScreenRecorder()
    var saved: URL?
    var phases: [ScreenRecorder.Phase] = []
    recorder.onChange = { [weak recorder] in
      if let recorder, phases.last != recorder.phase { phases.append(recorder.phase) }
    }
    recorder.onFailure = { XCTFail($0) }
    recorder.onSaved = { saved = $0 }
    try await recorder.start(
      filter: SCContentFilter(desktopIndependentWindow: ownWindow), folder: dir)
    defer { recorder.stop() }
    for _ in 0..<50 where recorder.phase == .starting {
      try await Task.sleep(nanoseconds: 50_000_000)
    }
    XCTAssertEqual(recorder.phase, .recording)
    for n in 0..<12 {
      window.backgroundColor = n % 2 == 0 ? .systemGreen : .systemBlue
      try await Task.sleep(nanoseconds: 100_000_000)
    }
    recorder.toggle()
    recorder.stop()
    for _ in 0..<100 where recorder.phase != .idle { try await Task.sleep(nanoseconds: 50_000_000) }
    XCTAssertEqual(phases, [.starting, .recording, .finishing, .idle])
    let url = try XCTUnwrap(saved)
    let asset = AVURLAsset(url: url)
    let video = try await asset.loadTracks(withMediaType: .video)
    let audio = try await asset.loadTracks(withMediaType: .audio)
    let duration = try await asset.load(.duration)
    XCTAssertEqual(video.count, 1)
    XCTAssertTrue(audio.isEmpty)
    XCTAssertGreaterThan(duration.seconds, 0.7)
    let prefs = UserDefaults.standard
    let keys = ["pegged", "byHand", "kept", "quietHang", "copyScreenshots"]
    let before = keys.map { prefs.object(forKey: $0) }
    defer { for (k, v) in zip(keys, before) { prefs.set(v, forKey: k) } }
    prefs.set([String](), forKey: "pegged")
    prefs.set(true, forKey: "quietHang")
    prefs.set(true, forKey: "copyScreenshots")
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let count = board.changeCount
    let app = AppDelegate(line: Line(pasteboard: board, search: SearchIndex(cacheURL: nil)))
    app.setUpLinePanel()
    app.hangMovie(url)
    app.hangMovie(url)
    XCTAssertEqual(app.line.liveCount, 1)
    XCTAssertTrue(app.line.revealed)
    XCTAssertTrue(app.editors.isEmpty)
    XCTAssertEqual(board.changeCount, count)
    let item = try XCTUnwrap(app.line.items.first)
    XCTAssertTrue(item.isRecording)
    app.line.copy(item.id)
    XCTAssertEqual(board.string(forType: .fileURL), url.absoluteString)
  }

  func testRegionOnOffsetDisplay() {
    let screen = CGRect(x: -1200, y: 240, width: 1200, height: 800)
    let rect = RecordingRegion.selection(
      from: CGPoint(x: 420, y: 750), to: CGPoint(x: -22, y: 330),
      in: CGRect(origin: .zero, size: screen.size))
    let region = RecordingRegion(displayID: 1, screenFrame: screen, localRect: rect)
    XCTAssertEqual(region.sourceRect, CGRect(x: 0, y: 50, width: 420, height: 420))
    XCTAssertEqual(region.globalRect, CGRect(x: -1200, y: 570, width: 420, height: 420))
  }

  @MainActor func testRegionVideoPixelsAndDiscard() async throws {
    guard #available(macOS 15.0, *),
      ProcessInfo.processInfo.environment["PINMARK_RECORD_TEST"] == "1",
      CGPreflightScreenCaptureAccess()
    else { throw XCTSkip("Needs an authorized graphical session.") }
    _ = NSApplication.shared
    let screen = try XCTUnwrap(NSScreen.main)
    let id = try XCTUnwrap(
      screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID)
    let frame = CGRect(
      x: screen.frame.minX + 100, y: screen.frame.maxY - 360, width: 440, height: 280)
    let window = NSWindow(
      contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.hasShadow = false
    window.backgroundColor = .systemBlue
    let tile = NSView(frame: NSRect(x: 50, y: 115, width: 220, height: 130))
    tile.wantsLayer = true
    tile.layer?.backgroundColor = NSColor.systemGreen.cgColor
    window.contentView?.addSubview(tile)
    window.orderFrontRegardless()
    defer { window.orderOut(nil) }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let picker = RegionPicker()
    defer { picker.close() }
    var result: RecordingRegion?
    picker.show { result = $0 }
    let view = try XCTUnwrap(
      NSApp.windows.first { $0.isVisible && $0.screen == screen && $0.contentView is RegionView }?
        .contentView as? RegionView)
    func event(_ type: NSEvent.EventType, _ point: CGPoint) throws -> NSEvent {
      try XCTUnwrap(
        NSEvent.mouseEvent(
          with: type, location: point, modifierFlags: [], timestamp: 0,
          windowNumber: view.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
          pressure: 1))
    }
    let a = CGPoint(x: 350, y: screen.frame.height - 130)
    let b = CGPoint(x: 165, y: screen.frame.height - 230)
    view.mouseDown(with: try event(.leftMouseDown, a))
    view.mouseDragged(with: try event(.leftMouseDragged, b))
    view.displayIfNeeded()
    view.mouseUp(with: try event(.leftMouseUp, b))
    let area = try XCTUnwrap(result)
    XCTAssertFalse(picker.isSelecting)
    XCTAssertEqual(area.sourceRect, CGRect(x: 165, y: 130, width: 185, height: 100))
    let mask = try XCTUnwrap(picker.recordingMask)
    XCTAssertTrue(mask.ignoresMouseEvents)
    XCTAssertFalse(mask.isKeyWindow)
    XCTAssertEqual(mask.frame, screen.frame)
    let viewMask = try XCTUnwrap(mask.contentView)
    let bitmapMask = try XCTUnwrap(viewMask.bitmapImageRepForCachingDisplay(in: viewMask.bounds))
    viewMask.cacheDisplay(in: viewMask.bounds, to: bitmapMask)
    let ratio = CGFloat(bitmapMask.pixelsWide) / screen.frame.width
    func alpha(_ x: Int, _ y: Int) throws -> CGFloat {
      try XCTUnwrap(bitmapMask.colorAt(x: Int(CGFloat(x) * ratio), y: Int(CGFloat(y) * ratio)))
        .alphaComponent
    }
    // Sample both sides of all four edges. No border or dimming inside the movie.
    for (x, y) in [(164, 180), (350, 180), (240, 129), (240, 230), (10, 10)] {
      XCTAssertEqual(try alpha(x, y), 0.34, accuracy: 0.01)
    }
    for (x, y) in [(165, 130), (349, 229), (240, 180)] {
      XCTAssertEqual(try alpha(x, y), 0, accuracy: 0.001)
    }
    var ownWindow: SCWindow?
    var maskWindow: SCWindow?
    var target: SCDisplay?
    for _ in 0..<12 {
      try await Task.sleep(nanoseconds: 150_000_000)
      let content = try await SCShareableContent.excludingDesktopWindows(
        false, onScreenWindowsOnly: true)
      target = content.displays.first { $0.displayID == id }
      ownWindow = content.windows.first {
        $0.windowID == CGWindowID(window.windowNumber)
          && $0.owningApplication?.processID == ProcessInfo.processInfo.processIdentifier
      }
      maskWindow = content.windows.first { $0.windowID == CGWindowID(mask.windowNumber) }
      if ownWindow != nil && maskWindow != nil { break }
    }
    let own = try XCTUnwrap(ownWindow)
    let display = try XCTUnwrap(target)
    let recorder = ScreenRecorder()
    var files = [URL]()
    recorder.onSaved = { files.append($0) }
    recorder.onFailure = { XCTFail($0) }
    defer { recorder.stop() }
    for cancel in [false, true] {
      // Include the real overlay if the window server offers it, never the desktop.
      let filter = SCContentFilter(
        display: display, including: [own, maskWindow].compactMap { $0 })
      XCTAssertEqual(screen.frame.size, filter.contentRect.size)
      try await recorder.start(filter: filter, folder: folder, area: area.sourceRect)
      for _ in 0..<60 where recorder.phase == .starting {
        try await Task.sleep(nanoseconds: 50_000_000)
      }
      XCTAssertEqual(recorder.phase, .recording)
      for n in 0..<6 {
        tile.layer?.backgroundColor = (n % 2 == 0 ? NSColor.systemGreen : NSColor.green).cgColor
        try await Task.sleep(nanoseconds: 100_000_000)
      }
      let partial = try FileManager.default.contentsOfDirectory(atPath: folder.path)
      XCTAssertTrue(partial.contains(where: { $0.hasPrefix(".PinMark-") }))
      if cancel { recorder.cancel() } else { recorder.toggle() }
      for _ in 0..<120 where recorder.phase != .idle {
        try await Task.sleep(nanoseconds: 50_000_000)
      }
      XCTAssertEqual(recorder.phase, .idle)
      XCTAssertEqual(files.count, 1)
      let url = try XCTUnwrap(files.first)
      XCTAssertEqual(
        try FileManager.default.contentsOfDirectory(atPath: folder.path), [url.lastPathComponent])
      XCTAssertFalse(url.lastPathComponent.hasPrefix("."))
      if cancel { continue }
      let asset = AVURLAsset(url: url)
      let generator = AVAssetImageGenerator(asset: asset)
      let (frame, _) = try await generator.image(at: .zero)
      let bitmap = NSBitmapImageRep(cgImage: frame)
      let scale = CGFloat(filter.pointPixelScale)
      XCTAssertEqual(bitmap.pixelsWide, Int(185 * scale) / 2 * 2)
      XCTAssertEqual(bitmap.pixelsHigh, Int(100 * scale) / 2 * 2)
      for x in [4, bitmap.pixelsWide / 2, bitmap.pixelsWide - 5] {
        for y in [4, bitmap.pixelsHigh / 2, bitmap.pixelsHigh - 5] {
          let color = try XCTUnwrap(bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
          XCTAssertGreaterThan(color.greenComponent, 0.55)
          XCTAssertGreaterThan(color.greenComponent, color.blueComponent)
        }
      }
    }
    picker.close()
    XCTAssertNil(picker.recordingMask)
    XCTAssertFalse(mask.isVisible)
  }
}
