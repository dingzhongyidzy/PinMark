import AppKit
import XCTest

@testable import PinMark

final class PinMarkTests: XCTestCase {
  @MainActor
  func testEditAndCopy() throws {
    _ = NSApplication.shared
    let screen = try XCTUnwrap(NSScreen.main)
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let src = try XCTUnwrap(
      CGContext(
        data: nil, width: 1200, height: 600, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    src.setFillColor(NSColor.white.cgColor)
    src.fill(CGRect(x: 0, y: 0, width: 1200, height: 600))
    src.setFillColor(NSColor.systemBlue.cgColor)
    src.fill(CGRect(x: 100, y: 210, width: 280, height: 90))
    let image = try XCTUnwrap(src.makeImage())
    var closed = false
    let panel = MarkPanel(
      image: image, screen: screen, source: CGRect(x: 100, y: 120, width: 600, height: 300),
      board: board
    ) { closed = true }
    let canvas = panel.canvas
    XCTAssertEqual(canvas.tool, .rectangle)
    let original = try XCTUnwrap(canvas.png())
    func mouse(_ type: NSEvent.EventType, x: CGFloat, y: CGFloat) throws -> NSEvent {
      try XCTUnwrap(
        NSEvent.mouseEvent(
          with: type, location: canvas.convert(CGPoint(x: x, y: y), to: nil),
          modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil,
          eventNumber: 0, clickCount: 1, pressure: 1))
    }
    canvas.mouseDown(with: try mouse(.leftMouseDown, x: 198, y: 158))
    canvas.mouseUp(with: try mouse(.leftMouseUp, x: 42, y: 97))
    XCTAssertEqual(canvas.marks.count, 1)
    canvas.step(back: true)
    XCTAssertEqual(original, canvas.png())
    canvas.step(back: false)
    canvas.append(Stroke(tool: .arrow, points: [CGPoint(x: 293, y: 199), CGPoint(x: 205, y: 151)]))
    canvas.append(Stroke(tool: .text, points: [CGPoint(x: 297, y: 208)], label: "这个按钮往右移 12 px"))
    canvas.append(
      Stroke(tool: .ellipse, points: [CGPoint(x: 335, y: 85), CGPoint(x: 430, y: 148)]))
    canvas.append(Stroke(tool: .segment, points: [CGPoint(x: 335, y: 62), CGPoint(x: 425, y: 62)]))
    canvas.append(
      Stroke(
        tool: .pen,
        points: [CGPoint(x: 460, y: 43), CGPoint(x: 490, y: 80), CGPoint(x: 535, y: 79)]))
    XCTAssertEqual(canvas.marks.count, 6)
    canvas.tool = nil
    let clean = try XCTUnwrap(canvas.png())
    try drag(canvas, from: .init(x: 90, y: 135), to: .init(x: 90, y: 135))
    XCTAssertEqual(canvas.selected, 0)
    try drag(canvas, from: .init(x: 43, y: 98), to: .init(x: 43, y: 98))
    XCTAssertEqual(canvas.png(), clean)
    if let path = ProcessInfo.processInfo.environment["PINMARK_PREVIEW"],
      let root = panel.contentView
    {
      root.layoutSubtreeIfNeeded()
      let bitmap = try XCTUnwrap(root.bitmapImageRepForCachingDisplay(in: root.bounds))
      root.cacheDisplay(in: root.bounds, to: bitmap)
      try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
    let cmdC = try XCTUnwrap(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: .command,
        timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: "c",
        charactersIgnoringModifiers: "c",
        isARepeat: false, keyCode: 8))
    XCTAssertTrue(panel.performKeyEquivalent(with: cmdC))
    XCTAssertTrue(closed)
    XCTAssertNil(board.data(forType: .fileURL))
    let data = try XCTUnwrap(board.data(forType: .png))
    XCTAssertNotEqual(data, original)
    XCTAssertEqual(data, clean)
    let output = try XCTUnwrap(NSBitmapImageRep(data: data))
    XCTAssertEqual(output.pixelsWide, 1200)
    XCTAssertEqual(output.pixelsHigh, 600)
    let border = try XCTUnwrap(output.colorAt(x: 84, y: 350)?.usingColorSpace(.sRGB))
    XCTAssertLessThan(border.greenComponent, 0.35)
    XCTAssertGreaterThan(border.redComponent, 0.8)
    let blue = try XCTUnwrap(output.colorAt(x: 200, y: 350)?.usingColorSpace(.sRGB))
    XCTAssertGreaterThan(blue.blueComponent, blue.redComponent)
    let second = MarkPanel(image: image, screen: screen, source: nil, board: board) {}
    let count = board.changeCount
    second.cancelOperation(nil)
    XCTAssertEqual(board.changeCount, count)
    let third = MarkPanel(image: image, screen: screen, source: nil, board: board) {}
    third.copyMark()
    XCTAssertEqual(board.data(forType: .png), original)
  }

  @MainActor
  func testCaptureAndReopen() throws {
    _ = NSApplication.shared
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: dir) }
    let url = dir.appendingPathComponent("Test.png")
    let prefs = UserDefaults.standard
    let keys = ["pegged", "kept", "byHand", "lineFirst", "copyScreenshots", CaptureMode.key, "quietHang"]
    let previous = keys.map { prefs.object(forKey: $0) }
    defer { for (key, value) in zip(keys, previous) { prefs.set(value, forKey: key) } }
    prefs.set([String](), forKey: "pegged")
    prefs.removeObject(forKey: CaptureMode.key)
    prefs.set(false, forKey: "lineFirst")
    prefs.set(false, forKey: "copyScreenshots")
    let app = AppDelegate(line: Line(search: SearchIndex(cacheURL: nil)))
    app.markStore = MarkStore(directory: dir.appendingPathComponent("Edits"))
    app.markedFolder = dir.appendingPathComponent("标注", isDirectory: true)
    app.setUpLinePanel()
    let watcher = ScreenshotWatcher(
      folder: dir, onNew: { app.hangCapture($0, screenshot: true) }, onChange: {})
    watcher.start()
    defer { watcher.stop() }
    let rep = try XCTUnwrap(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 800, pixelsHigh: 560,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0))
    let raw = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
    let stage = dir.appendingPathComponent(".incoming")
    try raw.write(to: stage)
    let metadata = try PropertyListSerialization.data(
      fromPropertyList: [100, 120, 400, 280], format: .binary, options: 0)
    let status = metadata.withUnsafeBytes {
      setxattr(
        stage.path, "com.apple.metadata:kMDItemScreenCaptureGlobalRect", $0.baseAddress, $0.count,
        0, 0)
    }
    XCTAssertEqual(status, 0)
    try fm.moveItem(at: stage, to: url)
    let deadline = Date().addingTimeInterval(4)
    while app.editors.isEmpty && Date() < deadline {
      RunLoop.main.run(until: Date().addingTimeInterval(0.04))
    }
    let item = try XCTUnwrap(app.line.items.first)
    XCTAssertTrue(item.held)
    XCTAssertFalse(app.line.revealed)
    app.hangCapture(url, screenshot: true)
    XCTAssertEqual(app.line.liveCount, 1)
    let editor = try XCTUnwrap(app.editors[item.id])
    XCTAssertTrue(editor.isVisible)
    editor.dismissMark()
    XCTAssertTrue(app.editors.isEmpty)
    XCTAssertFalse(app.line.items[0].held)
    XCTAssertFalse(app.line.items[0].flying)
    app.line.markup(item.id)
    let reopened = try XCTUnwrap(app.editors[item.id])
    XCTAssertTrue(reopened.isVisible)
    let clipboard = NSPasteboard.general.changeCount
    let pin = try XCTUnwrap(
      reopened.canvas.superview?.subviews.first {
        $0.identifier?.rawValue == "return-to-line"
      } as? NSButton)
    reopened.canvas.append(
      Stroke(tool: .rectangle, points: [CGPoint(x: 20, y: 20), CGPoint(x: 140, y: 120)]))
    let expected = try XCTUnwrap(reopened.canvas.png())
    pin.performClick(nil)
    XCTAssertTrue(app.editors.isEmpty)
    XCTAssertFalse(reopened.isVisible)
    XCTAssertTrue(app.line.revealed)
    XCTAssertEqual(app.line.liveCount, 1)
    let saved = try XCTUnwrap(app.line.items.first)
    XCTAssertEqual(saved.id, item.id)
    XCTAssertFalse(saved.held)
    XCTAssertNotEqual(saved.url, url)
    XCTAssertEqual(try Data(contentsOf: saved.url), expected)
    XCTAssertEqual(try Data(contentsOf: url), raw)
    XCTAssertEqual(NSPasteboard.general.changeCount, clipboard)
    let landed = Date().addingTimeInterval(2)
    while app.line.items.first?.flying == true && Date() < landed {
      RunLoop.main.run(until: Date().addingTimeInterval(0.04))
    }
    XCTAssertFalse(app.line.items[0].flying)
    app.line.onHold?(item.id)
    let again = try XCTUnwrap(app.editors[item.id])
    let canvas = again.canvas
    XCTAssertNil(canvas.tool)
    XCTAssertEqual(canvas.marks, reopened.canvas.marks)
    XCTAssertEqual(try XCTUnwrap(canvas.png()), expected)
    XCTAssertEqual(
      try XCTUnwrap(NSBitmapImageRep(cgImage: canvas.image).colorAt(x: 40, y: 470)).alphaComponent,
      0)
    again.unpinMark()
    XCTAssertEqual(app.line.items[0].url, saved.url)
    XCTAssertEqual(try fm.contentsOfDirectory(atPath: app.markedFolder.path).count, 1)
    let fresh = AppDelegate(line: Line(search: SearchIndex(cacheURL: nil)))
    fresh.markStore = MarkStore(directory: app.markStore.directory)
    fresh.markedFolder = app.markedFolder
    fresh.setUpLinePanel()
    let restored = try XCTUnwrap(fresh.line.items.first)
    fresh.line.onHold?(restored.id)
    let panel = try XCTUnwrap(fresh.editors[restored.id])
    XCTAssertEqual(panel.canvas.marks, canvas.marks)
    try drag(panel.canvas, from: .init(x: 65, y: 60), to: .init(x: 77, y: 84))
    XCTAssertEqual(panel.canvas.marks.first?.points.first, CGPoint(x: 32, y: 44))
    panel.unpinMark()
    XCTAssertEqual(fresh.line.items.first?.url, saved.url)
    fresh.line.markup(restored.id)
    let last = try XCTUnwrap(fresh.editors[restored.id])
    XCTAssertEqual(last.canvas.marks, panel.canvas.marks)
    try drag(last.canvas, from: .init(x: 65, y: 60), to: .init(x: 65, y: 60))
    last.canvas.removeSelection()
    XCTAssertTrue(last.canvas.marks.isEmpty)
    last.unpinMark()
    let cleared = try XCTUnwrap(fresh.markStore.load(saved.url))
    XCTAssertTrue(cleared.strokes.isEmpty)
    XCTAssertEqual(try Data(contentsOf: url), raw)
    XCTAssertEqual(try fm.contentsOfDirectory(atPath: app.markedFolder.path).count, 1)
    XCTAssertEqual(try fm.contentsOfDirectory(atPath: app.markStore.directory.path).count, 1)
    try Data("changed externally".utf8).write(to: saved.url)
    XCTAssertNil(fresh.markStore.load(saved.url))
  }

  @MainActor
  private func drag(_ canvas: MarkCanvas, from start: CGPoint, to end: CGPoint, clicks: Int = 1)
    throws
  {
    func event(_ type: NSEvent.EventType, _ pt: CGPoint) throws -> NSEvent {
      try XCTUnwrap(
        NSEvent.mouseEvent(
          with: type, location: canvas.convert(pt, to: nil),
          modifierFlags: [], timestamp: 0, windowNumber: canvas.window!.windowNumber, context: nil,
          eventNumber: 0, clickCount: clicks, pressure: 1))
    }
    canvas.mouseDown(with: try event(.leftMouseDown, start))
    if start != end { canvas.mouseDragged(with: try event(.leftMouseDragged, end)) }
    canvas.mouseUp(with: try event(.leftMouseUp, end))
  }

  @MainActor
  func testObjectEditing() throws {
    _ = NSApplication.shared
    let rep = try XCTUnwrap(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 1200, pixelsHigh: 600,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    let points = [CGPoint(x: 20, y: 20), CGPoint(x: 140, y: 120)]
    let strokes = [
      Stroke(tool: .rectangle, points: points),
      Stroke(tool: .arrow, points: [.init(x: 150, y: 150), .init(x: 200, y: 200)]),
      Stroke(tool: .text, points: [.init(x: 230, y: 190)], label: "往左移"),
      Stroke(tool: .ellipse, points: [.init(x: 310, y: 55), .init(x: 375, y: 95)]),
    ]
    let doc = MarkDocument(
      basePNG: try XCTUnwrap(rep.representation(using: .png, properties: [:])),
      size: CGSize(width: 400, height: 240), strokes: strokes)
    let panel = MarkPanel(
      image: try XCTUnwrap(doc.image), screen: try XCTUnwrap(NSScreen.main),
      source: CGRect(x: 100, y: 100, width: 600, height: 300), document: doc
    ) {}
    defer { panel.dismissMark() }
    let c = panel.canvas
    XCTAssertEqual(c.bounds.size, doc.size)
    XCTAssertNil(try c.snapshot())
    try drag(c, from: .init(x: 50, y: 65), to: .init(x: 60, y: 75))
    XCTAssertEqual(c.marks[0].points, [CGPoint(x: 30, y: 30), CGPoint(x: 150, y: 130)])
    try drag(c, from: .init(x: 150, y: 130), to: .init(x: 170, y: 140))
    XCTAssertEqual(c.marks[0].points, [CGPoint(x: 30, y: 30), CGPoint(x: 170, y: 140)])
    try drag(c, from: .init(x: 175, y: 175), to: .init(x: 180, y: 180))
    XCTAssertEqual(c.marks[1].points, [CGPoint(x: 155, y: 155), CGPoint(x: 205, y: 205)])
    try drag(c, from: .init(x: 205, y: 205), to: .init(x: 213, y: 210))
    XCTAssertEqual(c.marks[1].points.last, CGPoint(x: 213, y: 210))
    try drag(c, from: .init(x: 242, y: 190), to: .init(x: 252, y: 170))
    XCTAssertEqual(c.marks[2].points.first, CGPoint(x: 240, y: 170))
    try drag(c, from: .init(x: 252, y: 170), to: .init(x: 252, y: 170), clicks: 2)
    let field = try XCTUnwrap(c.subviews.compactMap { $0 as? NSTextField }.first)
    if let text = field.currentEditor() {
      text.string = "向右移动 8 px"
    } else {
      field.stringValue = "向右移动 8 px"
    }
    c.commitText()
    XCTAssertEqual(c.marks[2].label, "向右移动 8 px")
    let beforeDeletion = c.marks
    c.keyDown(
      with: try XCTUnwrap(
        NSEvent.keyEvent(
          with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
          windowNumber: panel.windowNumber, context: nil, characters: "",
          charactersIgnoringModifiers: "", isARepeat: false, keyCode: 51)))
    XCTAssertEqual(c.marks.count, 3)
    c.step(back: true)
    XCTAssertEqual(c.marks, beforeDeletion)
    c.step(back: false)
    XCTAssertEqual(c.marks.count, 3)
    XCTAssertEqual(c.marks.last, strokes.last)
    let png = try XCTUnwrap(c.png())
    try drag(c, from: .init(x: 340, y: 75), to: .init(x: 340, y: 75))
    XCTAssertEqual(c.selected, 2)
    XCTAssertEqual(c.png(), png)
    XCTAssertEqual(try XCTUnwrap(c.snapshot()).document.strokes, c.marks)
  }
}
