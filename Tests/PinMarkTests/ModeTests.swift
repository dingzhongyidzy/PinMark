import SwiftUI
import XCTest

@testable import PinMark

final class ModeTests: XCTestCase {
  func testCommandAndLegacySettings() throws {
    let name = UUID().uuidString
    let d = try XCTUnwrap(UserDefaults(suiteName: name))
    defer { d.removePersistentDomain(forName: name) }
    d.set(true, forKey: "inboxOffered")
    d.set("keep", forKey: "inboxFolder")
    XCTAssertEqual(CaptureMode.current(d), .annotate)
    d.set(true, forKey: "lineFirst")
    XCTAssertEqual(CaptureMode.current(d), .hang)
    for mode in CaptureMode.allCases {
      XCTAssertEqual(CaptureMode.command(["--set-mode", mode.rawValue], defaults: d), 0)
      XCTAssertEqual(CaptureMode.current(d), mode)
      XCTAssertEqual(d.bool(forKey: "copyScreenshots"), mode == .copy)
      XCTAssertEqual(d.bool(forKey: "quietHang"), mode != .hang)
      XCTAssertEqual(d.string(forKey: "inboxFolder"), "keep")
      XCTAssertTrue(d.bool(forKey: "inboxOffered"))
    }
    let last = CaptureMode.describe(d)
    XCTAssertEqual(CaptureMode.command(["--set-mode", "unknown"], defaults: d), 64)
    XCTAssertEqual(CaptureMode.describe(d), last)
    XCTAssertNil(CaptureMode.command([]))
    XCTAssertNil(CaptureMode.command(["-psn_0_1"]))
  }

  @MainActor func testCaptureRoutes() throws {
    _ = NSApplication.shared
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: dir) }
    let prefs = UserDefaults.standard
    let keys = [
      "pegged", "kept", "byHand", "lineFirst", "copyScreenshots", "quietHang", CaptureMode.key,
    ]
    let old = keys.map { prefs.object(forKey: $0) }
    defer { for (k, v) in zip(keys, old) { prefs.set(v, forKey: k) } }
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let rep = try XCTUnwrap(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 800, pixelsHigh: 560, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0))
    let png = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
    let meta = try PropertyListSerialization.data(
      fromPropertyList: [100, 120, 400, 280], format: .binary, options: 0)
    for mode in CaptureMode.allCases {
      prefs.set([String](), forKey: "pegged")
      let app = AppDelegate(line: Line(pasteboard: board, search: SearchIndex(cacheURL: nil)))
      app.setUpLinePanel()
      mode.apply()
      let url = dir.appendingPathComponent(mode.rawValue + ".png")
      try png.write(to: url)
      XCTAssertEqual(
        meta.withUnsafeBytes {
          setxattr(
            url.path, "com.apple.metadata:kMDItemScreenCaptureGlobalRect", $0.baseAddress, $0.count,
            0, 0)
        }, 0)
      let count = board.changeCount
      app.hangCapture(url, screenshot: true)
      let item = try XCTUnwrap(app.line.items.first)
      XCTAssertEqual(item.held, mode.floats, mode.rawValue)
      XCTAssertEqual(app.line.revealed, mode == .hang, mode.rawValue)
      XCTAssertEqual(board.changeCount != count, mode == .copy, mode.rawValue)
      if mode == .copy { XCTAssertNotNil(board.data(forType: .png)) }
      XCTAssertEqual(app.editors.count, mode.edits ? 1 : 0)
      if mode.edits {
        let panel = try XCTUnwrap(app.editors[item.id])
        XCTAssertEqual(panel.canvas.tool, mode == .text ? .text : .rectangle)
        panel.dismissMark()
      }
      XCTAssertEqual(Held.heldIDs.contains(item.id), mode == .pin)
      if mode == .pin {
        Held.hangBack(item.id)
        XCTAssertTrue(app.line.revealed)
        XCTAssertFalse(app.line.items[0].held)
      }
    }
  }

  @MainActor func testSetupLayout() throws {
    _ = NSApplication.shared
    if let icon = NSImage(contentsOfFile: "build/PinMark.app/Contents/Resources/PinMark.icns") {
      NSApp.applicationIconImage = icon
    }
    let picker = ModePicker(
      first: true, selected: .annotate, instant: true, apply: { _, _ in }, cancel: {})
    let host = NSHostingView(rootView: picker)
    host.frame.size = host.fittingSize
    let window = NSWindow(
      contentRect: host.bounds, styleMask: [.titled], backing: .buffered, defer: false)
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    XCTAssertEqual(host.bounds.width, 558, accuracy: 1)
    XCTAssertGreaterThan(host.bounds.height, 430)
    if let path = ProcessInfo.processInfo.environment["PINMARK_SETUP_PREVIEW"] {
      let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
      host.cacheDisplay(in: host.bounds, to: bitmap)
      try XCTUnwrap(bitmap.representation(using: .png, properties: [:])).write(
        to: URL(fileURLWithPath: path))
    }
  }
}
