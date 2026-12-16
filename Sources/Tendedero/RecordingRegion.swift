import AppKit

struct RecordingRegion {
  let displayID: CGDirectDisplayID
  let screenFrame: CGRect
  // AppKit uses the bottom left of the screen, ScreenCaptureKit the top left.
  let localRect: CGRect
  var sourceRect: CGRect {
    CGRect(
      x: localRect.minX, y: screenFrame.height - localRect.maxY,
      width: localRect.width, height: localRect.height)
  }
  var globalRect: CGRect { localRect.offsetBy(dx: screenFrame.minX, dy: screenFrame.minY) }

  static func selection(from a: CGPoint, to b: CGPoint, in bounds: CGRect) -> CGRect {
    let raw = CGRect(
      x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
    return raw.integral.intersection(bounds)
  }
}

@MainActor
final class RegionPicker {
  private var panels: [NSPanel] = []
  private(set) var recordingMask: NSPanel?
  var isSelecting: Bool { !panels.isEmpty }

  func show(onPick: @escaping (RecordingRegion) -> Void) {
    guard !isSelecting else { return }
    var home: NSPanel?
    for screen in NSScreen.screens {
      guard
        let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
          as? CGDirectDisplayID
      else { continue }
      let frame = screen.frame
      let panel = RegionPanel(
        contentRect: frame, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered,
        defer: false)
      panel.level = .screenSaver
      panel.isOpaque = false
      panel.hasShadow = false
      panel.backgroundColor = .clear
      panel.ignoresMouseEvents = false
      panel.isReleasedWhenClosed = false
      panel.hidesOnDeactivate = false
      panel.collectionBehavior = [
        .canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary,
      ]
      let view = RegionView(frame: CGRect(origin: .zero, size: frame.size))
      view.onCancel = { [weak self] in self?.close() }
      view.onPick = { [weak self] rect in
        guard let self, self.isSelecting else { return }
        let region = RecordingRegion(displayID: id, screenFrame: frame, localRect: rect)
        self.showMask(for: region)
        self.dismissSelection()
        onPick(region)
      }
      panel.contentView = view
      panels.append(panel)
      panel.orderFrontRegardless()
      if screen == LinePanel.screenUnderPointer() { home = panel }
    }
    let focus = home ?? panels.first
    focus?.makeKey()
    focus?.makeFirstResponder(focus?.contentView)
  }

  // Show the same dimming before dismissing the interactive picker. Only
  // the selected display stays shaded, and all clicks reach the app below.
  private func showMask(for region: RecordingRegion) {
    let window = RevealPreview.overlayWindow(frame: region.screenFrame)
    window.level = .screenSaver
    window.setFrame(region.screenFrame, display: false)
    window.contentView = RecordingMaskView(region: region)
    window.orderFrontRegardless()
    recordingMask = window
  }

  private func dismissSelection() {
    panels.forEach { $0.orderOut(nil) }
    panels.removeAll()
  }

  func close() {
    dismissSelection()
    recordingMask?.orderOut(nil)
    recordingMask = nil
  }
}

private final class RecordingMaskView: NSView {
  private let area: CGRect

  init(region: RecordingRegion) {
    area = region.localRect
    super.init(frame: CGRect(origin: .zero, size: region.screenFrame.size))
  }

  required init?(coder: NSCoder) { nil }

  override func draw(_ dirtyRect: NSRect) {
    Self.drawMask(in: bounds, leavingClear: area)
  }

  static func drawMask(in bounds: CGRect, leavingClear area: CGRect) {
    NSColor.black.withAlphaComponent(0.34).setFill()
    bounds.fill(using: .copy)
    guard !area.isEmpty else { return }
    NSColor.clear.setFill()
    area.fill(using: .copy)
  }
}

private final class RegionPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
}

final class RegionView: NSView {
  var onPick: ((CGRect) -> Void)?
  var onCancel: (() -> Void)?
  private var start: CGPoint?
  private var selection: CGRect = .zero
  private var tooSmall = false
  override var acceptsFirstResponder: Bool { true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
  override func cancelOperation(_ sender: Any?) { onCancel?() }
  override func keyDown(with event: NSEvent) {
    if event.keyCode == 53 { onCancel?() }
  }
  override func rightMouseDown(with event: NSEvent) { onCancel?() }
  override func mouseDown(with event: NSEvent) {
    start = convert(event.locationInWindow, from: nil)
    selection = .zero
    tooSmall = false
    needsDisplay = true
  }
  override func mouseDragged(with event: NSEvent) {
    guard let start else { return }
    selection = RecordingRegion.selection(
      from: start, to: convert(event.locationInWindow, from: nil), in: bounds)
    needsDisplay = true
  }
  override func mouseUp(with event: NSEvent) {
    guard start != nil else { return }
    mouseDragged(with: event)
    start = nil
    guard selection.width >= 16, selection.height >= 16 else {
      selection = .zero
      tooSmall = true
      needsDisplay = true
      return
    }
    onPick?(selection)
  }
  override func draw(_ dirtyRect: NSRect) {
    RecordingMaskView.drawMask(in: bounds, leavingClear: selection)
    if !selection.isEmpty {
      let path = NSBezierPath(rect: selection.insetBy(dx: -0.75, dy: -0.75))
      NSColor.white.setStroke()
      path.lineWidth = 1.5
      path.stroke()
      let size = "\(Int(selection.width)) × \(Int(selection.height))"
      let hint = size + pm("    松开开始录屏", "    Release to record")
      let y = selection.minY > 48 ? selection.minY - 24 : selection.maxY + 24
      badge(hint, at: CGPoint(x: selection.midX, y: y))
    } else {
      let hint =
        tooSmall
        ? pm("选区太小，请重新拖动    Esc 取消", "Drag a larger area    Esc to cancel")
        : pm(
          "拖动框选录屏区域，松开开始    ⇧⌘ 完成    Shift 取消",
          "Drag to record an area    ⇧⌘ Finish    Shift Cancel")
      badge(hint, at: CGPoint(x: bounds.midX, y: bounds.maxY - 78))
    }
  }
  private func badge(_ text: String, at position: CGPoint) {
    let style: [NSAttributedString.Key: Any] = [
      .foregroundColor: NSColor.white, .font: NSFont.systemFont(ofSize: 13, weight: .medium),
    ]
    let label = text as NSString
    let size = label.size(withAttributes: style)
    let w = ceil(size.width) + 32
    let rect = CGRect(
      x: max(8, min(position.x - w / 2, bounds.maxX - w - 8)),
      y: max(8, min(position.y - 18, bounds.maxY - 44)), width: w, height: 36
    ).integral
    NSColor.black.withAlphaComponent(0.8).setFill()
    NSBezierPath(roundedRect: rect, xRadius: 18, yRadius: 18).fill()
    label.draw(
      at: CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2),
      withAttributes: style)
  }
}
