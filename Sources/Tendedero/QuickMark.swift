import AppKit

enum MarkTool: Int, CaseIterable, Codable {
  case rectangle, ellipse, arrow, segment, pen, text
  var symbol: String {
    ["rectangle", "circle", "arrow.up.right", "line.diagonal", "pencil.tip", "textformat"][rawValue]
  }
  var title: String {
    [
      pm("矩形", "Rectangle"), pm("画圈", "Ellipse"), pm("箭头", "Arrow"), pm("直线", "Line"),
      pm("画笔", "Pen"), pm("文字", "Text"),
    ][rawValue]
  }
}

/// Points are in the original canvas's coordinate system, regardless of
/// display scaling. Preview and output use the same drawing path.
struct Stroke: Codable, Equatable {
  var tool: MarkTool
  var points: [CGPoint]
  var label = ""
  static let red = NSColor(srgbRed: 0.98, green: 0.145, blue: 0.19, alpha: 1)
  static let font = NSFont.systemFont(ofSize: 17, weight: .semibold)

  func draw(in size: CGSize) {
    guard let a = points.first, let b = points.last else { return }
    let rect = CGRect(
      x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
    let path: NSBezierPath
    switch tool {
    case .text:
      let area = textBox(in: size)
      NSColor.white.withAlphaComponent(0.94).setFill()
      NSBezierPath(roundedRect: area.insetBy(dx: -4, dy: -2), xRadius: 4, yRadius: 4).fill()
      (label as NSString).draw(
        with: area, options: Self.textOptions, attributes: Self.textAttributes)
      return
    case .rectangle: path = NSBezierPath(rect: rect)
    case .ellipse: path = NSBezierPath(ovalIn: rect)
    case .segment, .pen, .arrow:
      path = NSBezierPath()
      path.move(to: a)
      for p in points.dropFirst() { path.line(to: p) }
      if tool == .arrow {
        let angle = atan2(b.y - a.y, b.x - a.x)
        let length = min(16, hypot(b.y - a.y, b.x - a.x) * 0.42)
        for theta in [angle - 0.52, angle + 0.52] {
          path.move(to: b)
          path.line(to: CGPoint(x: b.x - length * cos(theta), y: b.y - length * sin(theta)))
        }
      }
    }
    path.lineCapStyle = .round
    path.lineJoinStyle = .round
    NSColor.white.withAlphaComponent(0.8).setStroke()
    path.lineWidth = 4.4
    path.stroke()
    Self.red.setStroke()
    path.lineWidth = 3
    path.stroke()
  }
}

@MainActor
final class MarkCanvas: NSView, NSTextFieldDelegate {
  let image: CGImage
  var tool: MarkTool? = .rectangle {
    didSet {
      selected = nil
      needsDisplay = true
      window?.invalidateCursorRects(for: self)
      changed()
    }
  }
  var changed: () -> Void = {}
  private(set) var marks: [Stroke] = []
  private var working: Stroke?
  private var field: NSTextField?
  private var textOrigin = CGPoint.zero
  private var past: [[Stroke]] = []
  private var future: [[Stroke]] = []
  private var editing: Int?
  private(set) var selected: Int? { didSet { needsDisplay = true } }
  private var drag: (start: CGPoint, original: Stroke, handle: Int?)?
  private let initial: [Stroke]
  private let basePNG: Data?
  var canUndo: Bool { !past.isEmpty || field != nil }
  var modified: Bool { marks != initial }
  private var unit: CGFloat { bounds.width / max(1, frame.width) }

  init(image: CGImage, size: CGSize, document: MarkDocument? = nil) {
    self.image = image
    self.initial = document?.strokes ?? []
    self.marks = self.initial
    self.basePNG = document?.basePNG
    super.init(frame: NSRect(origin: .zero, size: size))
    if let document {
      bounds.size = document.size
      if !marks.isEmpty { tool = nil }
    }
    toolTip = pm(
      "点击标注选中，拖动移位，双击文字改字，按 Delete 删除", "Drag to move, double-click to edit text, Delete to remove")
    wantsLayer = true
    layer?.masksToBounds = true
    layer?.cornerRadius = previewRadius
    layer?.cornerCurve = .continuous
  }
  required init?(coder: NSCoder) { fatalError() }
  override var acceptsFirstResponder: Bool { true }
  override var mouseDownCanMoveWindow: Bool { false }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func resetCursorRects() {
    addCursorRect(bounds, cursor: tool == nil ? .arrow : (tool == .text ? .iBeam : .crosshair))
  }
  private var previewRadius: CGFloat { min(13, min(bounds.width, bounds.height) / 2) }
  override func draw(_ dirtyRect: NSRect) {
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSBezierPath(roundedRect: bounds, xRadius: previewRadius, yRadius: previewRadius).addClip()
    NSGraphicsContext.current?.cgContext.draw(image, in: bounds)
    for (i, mark) in marks.enumerated() where i != editing { mark.draw(in: bounds.size) }
    if let selected, selected != editing {
      marks[selected].drawSelection(in: bounds.size, unit: unit)
    }
    working?.draw(in: bounds.size)
  }

  private func point(_ event: NSEvent) -> CGPoint {
    let p = convert(event.locationInWindow, from: nil)
    return CGPoint(x: max(0, min(bounds.width, p.x)), y: max(0, min(bounds.height, p.y)))
  }
  override func mouseDown(with event: NSEvent) {
    window?.makeKey()
    commitText()
    window?.makeFirstResponder(self)
    if event.modifierFlags.contains(.option) {
      window?.performDrag(with: event)
      return
    }
    let p = point(event)
    if let i = selected,
      let index = marks[i].handles(in: bounds.size).firstIndex(where: {
        hypot(p.x - $0.x, p.y - $0.y) <= 9 * unit
      })
    {
      drag = (p, marks[i], index)
      return
    }
    if let i = hit(p) {
      selected = i
      if marks[i].tool == .text && event.clickCount >= 2 {
        beginText(marks[i].points[0], editing: i)
      } else {
        drag = (p, marks[i], nil)
      }
      return
    }
    selected = nil
    guard let tool else { return }
    if tool == .text {
      beginText(p)
      return
    }
    working = Stroke(tool: tool, points: [p])
  }

  private func hit(_ p: CGPoint) -> Int? {
    // Edges and labels win over the interior of an overlapping box.
    if let index = marks.indices.reversed().first(where: {
      marks[$0].hit(p, in: bounds.size, tolerance: 6 * unit, inside: false)
    }) {
      return index
    }
    guard tool == nil else { return nil }
    return marks.indices.reversed().first {
      marks[$0].hit(p, in: bounds.size, tolerance: 6 * unit, inside: true)
    }
  }

  override func mouseDragged(with event: NSEvent) {
    let p = point(event)
    if let drag, let i = selected {
      let dx = p.x - drag.start.x
      let dy = p.y - drag.start.y
      if hypot(dx, dy) < unit {
        marks[i] = drag.original
      } else if let handle = drag.handle {
        let start = drag.original.handles(in: bounds.size)[handle]
        let end = CGPoint(
          x: min(bounds.width, max(0, start.x + dx)), y: min(bounds.height, max(0, start.y + dy)))
        marks[i] = drag.original.resized(handle: handle, to: end, in: bounds.size)
      } else {
        marks[i] = drag.original.moved(dx: dx, dy: dy, in: bounds.size)
      }
      needsDisplay = true
      return
    }
    guard let a = working?.points.first else { return }
    if tool == .pen { working?.points.append(p) } else { working?.points = [a, p] }
    needsDisplay = true
  }
  override func mouseUp(with event: NSEvent) {
    if let drag, let i = selected {
      mouseDragged(with: event)
      self.drag = nil
      if marks[i] != drag.original {
        var prior = marks
        prior[i] = drag.original
        remember(prior)
      }
      return
    }
    guard working != nil else { return }
    mouseDragged(with: event)
    defer {
      working = nil
      needsDisplay = true
    }
    guard let mark = working, let a = mark.points.first,
      mark.points.contains(where: { hypot($0.x - a.x, $0.y - a.y) > 1 })
    else { return }
    append(mark)
  }
  private func remember(_ previous: [Stroke]) {
    guard previous != marks else { return }
    past.append(previous)
    if past.count > 100 { past.removeFirst() }
    future.removeAll()
    needsDisplay = true
    changed()
  }
  func append(_ mark: Stroke) {
    let previous = marks
    selected = nil
    marks.append(mark)
    remember(previous)
  }
  func step(back: Bool) {
    commitText()
    drag = nil
    selected = nil
    if back, let previous = past.popLast() {
      future.append(marks)
      marks = previous
    }
    if !back, let next = future.popLast() {
      past.append(marks)
      marks = next
    }
    needsDisplay = true
    changed()
  }
  @objc func removeSelection() {
    guard let selected else { return }
    let before = marks
    drag = nil
    self.selected = nil
    marks.remove(at: selected)
    remember(before)
  }
  override func rightMouseDown(with event: NSEvent) {
    window?.makeKey()
    commitText()
    window?.makeFirstResponder(self)
    guard let i = hit(point(event)) else { return }
    selected = i
    let menu = NSMenu()
    if marks[i].tool == .text {
      menu.addItem(
        ClosureMenuItem(pm("编辑文字", "Edit text")) { [weak self] in
          guard let self, let index = self.selected else { return }
          self.beginText(self.marks[index].points[0], editing: index)
        })
    }
    menu.addItem(
      ClosureMenuItem(pm("删除标注", "Delete mark")) { [weak self] in self?.removeSelection() })
    NSMenu.popUpContextMenu(menu, with: event, for: self)
  }
  override func keyDown(with event: NSEvent) {
    guard let selected else {
      super.keyDown(with: event)
      return
    }
    switch event.keyCode {
    case 51, 117: removeSelection()
    case 53: self.selected = nil
    case 36, 76:
      if marks[selected].tool == .text {
        beginText(marks[selected].points[0], editing: selected)
      } else {
        super.keyDown(with: event)
      }
    case 123...126:
      let distance: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
      let dx: CGFloat = event.keyCode == 123 ? -distance : (event.keyCode == 124 ? distance : 0)
      let dy: CGFloat = event.keyCode == 125 ? -distance : (event.keyCode == 126 ? distance : 0)
      let previous = marks
      marks[selected] = marks[selected].moved(dx: dx, dy: dy, in: bounds.size)
      remember(previous)
    default: super.keyDown(with: event)
    }
  }

  private func beginText(_ p: CGPoint, editing index: Int? = nil) {
    editing = index
    textOrigin = p
    let p =
      index.map {
        CGPoint(
          x: marks[$0].textBox(in: bounds.size).minX, y: marks[$0].textBox(in: bounds.size).midY)
      } ?? p
    needsDisplay = true
    let w = min(bounds.width, max(160, bounds.width - p.x))
    let input = NSTextField(
      frame: NSRect(
        x: min(p.x, bounds.width - w),
        y: max(0, min(bounds.height - 28, p.y - 14)), width: w, height: 28))
    input.font = Stroke.font
    input.textColor = Stroke.red
    input.backgroundColor = .white
    input.placeholderString = pm("输入说明，回车确认", "Type, then press Return")
    input.usesSingleLineMode = true
    if let index { input.stringValue = marks[index].label }
    input.delegate = self
    addSubview(input)
    field = input
    window?.makeFirstResponder(input)
    changed()
  }
  func commitText(cancel: Bool = false) {
    guard let input = field else { return }
    field = nil
    input.delegate = nil
    let text = (input.currentEditor()?.string ?? input.stringValue).trimmingCharacters(
      in: .whitespacesAndNewlines)
    input.removeFromSuperview()
    window?.makeFirstResponder(self)
    if let index = editing {
      editing = nil
      if !cancel {
        if text.isEmpty {
          removeSelection()
        } else {
          let previous = marks
          marks[index].label = text
          remember(previous)
        }
      }
    } else if !cancel, !text.isEmpty {
      append(Stroke(tool: .text, points: [textOrigin], label: text))
    }
    needsDisplay = true
    changed()
  }
  func controlTextDidEndEditing(_ obj: Notification) { commitText() }
  func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector)
    -> Bool
  {
    switch commandSelector {
    case #selector(NSResponder.cancelOperation(_:)): commitText(cancel: true)
    case #selector(NSResponder.insertNewline(_:)): commitText()
    default: return false
    }
    return true
  }
  func png() -> Data? {
    commitText()
    if marks.isEmpty {
      return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }
    guard
      let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: image.width, pixelsHigh: image.height,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0), let output = NSGraphicsContext(bitmapImageRep: bitmap)
    else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = output
    output.cgContext.scaleBy(
      x: CGFloat(image.width) / bounds.width, y: CGFloat(image.height) / bounds.height)
    output.cgContext.draw(image, in: bounds)
    marks.forEach { $0.draw(in: bounds.size) }
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])
  }
  func snapshot() throws -> MarkSave? {
    commitText()
    guard modified else { return nil }
    guard let preview = png(),
      let original = basePNG
        ?? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    else { throw CocoaError(.fileWriteUnknown) }
    return MarkSave(
      preview: preview, document: MarkDocument(basePNG: original, size: bounds.size, strokes: marks)
    )
  }
  func copyImage(to board: NSPasteboard) -> Bool {
    guard let data = png() else { return false }
    let item = NSPasteboardItem()
    guard item.setData(data, forType: .png) else { return false }
    item.setData(Data(), forType: selfCopyType)
    // File URLs would make some clients paste the unmarked original.
    board.clearContents()
    return board.writeObjects([item])
  }
}

private final class ToolButton: NSButton {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// A borderless NSButton keeps the full visible pill clickable, including on
/// macOS versions where a rounded bezel is capped at the regular control size.
private final class CopyPill: NSButton {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func draw(_ dirtyRect: NSRect) {
    let radius = bounds.height / 2
    let pill = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
    NSColor(srgbRed: 0.10, green: 0.56, blue: 1, alpha: 1).setFill()
    pill.fill()
    if isHighlighted {
      NSColor.black.withAlphaComponent(0.15).setFill()
      pill.fill()
    }
    let label = NSAttributedString(
      string: title,
      attributes: [
        .foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 15, weight: .semibold),
      ])
    let size = label.size()
    label.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2))
  }
}

private final class MarkSurface: NSVisualEffectView {
  func roundBackdrop() {
    let radius: CGFloat = 20
    let size = bounds.size
    // Clip the window-server backdrop as well as the local layer. Clipping
    // only CALayer leaves the rectangular blur visible outside the corners.
    maskImage = NSImage(size: size, flipped: false) { rect in
      NSColor.black.setFill()
      NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
      return true
    }
    wantsLayer = true
    layer?.cornerRadius = radius
    layer?.masksToBounds = true
    layer?.borderWidth = 0.6
    layer?.borderColor = NSColor.white.withAlphaComponent(0.5).cgColor
  }

  override var mouseDownCanMoveWindow: Bool { true }
  override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
}

/// Reuse the nonactivating Held panel so copying hands input back to the
/// previous app. Its glass border and toolbar are outside the exported image.
final class MarkPanel: HeldPanel {
  let canvas: MarkCanvas
  private let undoButton = ToolButton()
  private var tools: [ToolButton] = []
  private var onDone: (() -> Void)?
  private let board: NSPasteboard
  private let copyButton = CopyPill()
  var onReturnToLine: ((MarkSave?, CGRect) throws -> Void)?

  init(
    image: CGImage, screen: NSScreen, source: CGRect?, board: NSPasteboard = .general,
    document: MarkDocument? = nil,
    onDone: @escaping () -> Void
  ) {
    self.board = board
    self.onDone = onDone
    let available = screen.visibleFrame.insetBy(dx: 12, dy: 12)
    let w = CGFloat(image.width)
    let h = CGFloat(image.height)
    let natural = source.map { $0.width / w } ?? 1 / screen.backingScaleFactor
    let scale = min(
      max(natural, min(320 / w, 170 / h)), (available.width - 12) / w, (available.height - 64) / h)
    let size = CGSize(width: w * scale, height: h * scale)
    let width = max(518, ceil(size.width) + 12)
    let height = ceil(size.height) + 64
    let origin = CGPoint(
      x: max(
        available.minX, min(available.maxX - width, (source?.midX ?? available.midX) - width / 2)),
      y: max(
        available.minY,
        min(available.maxY - height, (source?.midY ?? available.midY) - height / 2 - 26)))
    let frame = CGRect(origin: origin, size: CGSize(width: width, height: height))
    let root = MarkSurface(frame: CGRect(origin: .zero, size: frame.size))
    root.material = .popover
    root.state = .active
    root.blendingMode = .behindWindow
    let host = NSView(frame: root.frame)
    host.wantsLayer = true
    host.addSubview(root)
    root.roundBackdrop()
    canvas = MarkCanvas(image: image, size: size, document: document)
    super.init(content: host, resizable: false)
    setFrame(frame, display: false)
    invalidateShadow()
    title = pm("PinMark · 截图标注", "PinMark · Annotate")
    isMovableByWindowBackground = false
    canvas.setFrameOrigin(CGPoint(x: (width - size.width) / 2, y: 58))
    root.addSubview(canvas)
    let start = (width - 494) / 2
    func icon(_ b: ToolButton, _ symbol: String, _ tip: String, _ x: CGFloat, _ action: Selector) {
      b.frame = CGRect(x: x, y: 12, width: 32, height: 34)
      b.title = ""
      b.isBordered = false
      b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)
      b.imagePosition = .imageOnly
      b.symbolConfiguration = .init(pointSize: 15, weight: .medium)
      b.toolTip = tip
      b.setAccessibilityLabel(tip)
      b.target = self
      b.action = action
      b.wantsLayer = true
      b.layer?.cornerRadius = 10
      b.layer?.cornerCurve = .continuous
      root.addSubview(b)
    }
    let pin = ToolButton()
    icon(
      pin, "pin.fill", pm("取消钉住，带标注收回晾衣绳", "Save edits and return to the line"), start,
      #selector(unpinMark))
    pin.identifier = .init("return-to-line")
    pin.contentTintColor = .systemBlue
    pin.layer?.backgroundColor = NSColor.systemBlue.withAlphaComponent(0.14).cgColor
    pin.setAccessibilityValue(1)
    for offset: CGFloat in [40, 294] {
      let divider = NSBox(frame: NSRect(x: start + offset, y: 19, width: 1, height: 20))
      divider.boxType = .separator
      root.addSubview(divider)
    }
    let pointer = ToolButton()
    pointer.tag = -1
    icon(
      pointer, "cursorarrow",
      pm("选择和移动 · 双击文字编辑 · Delete 删除", "Select or move · Double-click to edit · Delete to remove"),
      start + 49, #selector(selectTool(_:)))
    tools.append(pointer)
    for tool in MarkTool.allCases {
      let b = ToolButton()
      b.tag = tool.rawValue
      icon(
        b, tool.symbol, tool.title, start + 83 + CGFloat(tool.rawValue) * 34,
        #selector(selectTool(_:)))
      tools.append(b)
    }
    icon(
      undoButton, "arrow.uturn.backward", pm("撤销  ⌘Z", "Undo  ⌘Z"), start + 303, #selector(undoMark)
    )
    icon(
      ToolButton(), "xmark", pm("放弃本次标注并收起  Esc", "Discard changes  Esc"), start + 337,
      #selector(dismissMark))
    copyButton.frame = CGRect(x: start + 382, y: 11, width: 112, height: 36)
    copyButton.isBordered = false
    copyButton.title = pm("复制  ⌘C", "Copy  ⌘C")
    copyButton.setAccessibilityLabel(pm("复制图片并收起", "Copy and close"))
    copyButton.target = self
    copyButton.action = #selector(copyMark)
    copyButton.toolTip = pm("复制图片并收起", "Copy and close")
    root.addSubview(copyButton)
    canvas.changed = { [weak self] in self?.updateTools() }
    onEscape = { [weak self] in self?.dismissMark() }
    onCopy = { [weak self] in self?.copyMark() }
    updateTools()
  }

  func presentMark() {
    makeKeyAndOrderFront(nil)
    makeFirstResponder(canvas)
  }

  private func updateTools() {
    for b in tools {
      let selected = b.tag == (canvas.tool?.rawValue ?? -1)
      b.contentTintColor = selected ? Stroke.red : .labelColor
      b.layer?.backgroundColor = selected ? Stroke.red.withAlphaComponent(0.14).cgColor : nil
      b.setAccessibilityValue(selected ? 1 : 0)
    }
    undoButton.isEnabled = canvas.canUndo
  }
  @objc private func selectTool(_ button: NSButton) {
    canvas.commitText()
    canvas.tool = MarkTool(rawValue: button.tag)
    makeFirstResponder(canvas)
    invalidateCursorRects(for: canvas)
    updateTools()
  }
  @objc private func undoMark() { canvas.step(back: true) }
  @objc func unpinMark() {
    guard let onReturnToLine else { return }
    canvas.commitText()
    do {
      let data = try canvas.snapshot()
      let photo = convertToScreen(canvas.convert(canvas.bounds, to: nil))
      try onReturnToLine(data, photo)
      onDone = nil
      self.onReturnToLine = nil
      close()
    } catch {
      let alert = NSAlert()
      alert.messageText = pm("未能收回晾衣绳，已保留当前标注", "Could not save. Your edits are still open.")
      alert.informativeText = error.localizedDescription
      alert.beginSheetModal(for: self)
    }
  }
  @objc func dismissMark() {
    let completion = onDone
    onDone = nil
    close()
    completion?()
  }
  @objc func copyMark() {
    guard canvas.copyImage(to: board) else {
      NSSound.beep()
      copyButton.title = pm("重试复制", "Retry copy")
      return
    }
    dismissMark()
  }
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
    guard flags == .command || flags == [.command, .shift] else {
      return super.performKeyEquivalent(with: event)
    }
    let text = firstResponder as? NSTextView
    switch event.charactersIgnoringModifiers?.lowercased() {
    case "w": dismissMark()
    case "z":
      if let text, let undo = text.undoManager {
        if flags.contains(.shift) { undo.redo() } else { undo.undo() }
      } else {
        canvas.step(back: !flags.contains(.shift))
      }
    case "v" where text != nil: text?.paste(nil)
    case "x" where text != nil: text?.cut(nil)
    default: return super.performKeyEquivalent(with: event)
    }
    return true
  }
  override func keyDown(with event: NSEvent) {
    switch event.keyCode {
    case 53: dismissMark()
    case 36, 76: copyMark()
    default: super.keyDown(with: event)
    }
  }
}
