import AppKit

extension Stroke {
  static var textAttributes: [NSAttributedString.Key: Any] {
    [.font: font, .foregroundColor: red]
  }
  static var textOptions: NSString.DrawingOptions { [.usesLineFragmentOrigin, .usesFontLeading] }

  func textBox(in size: CGSize) -> CGRect {
    let a = points[0]
    let width = max(1, size.width - 10)
    let box = (label as NSString).boundingRect(
      with: CGSize(width: width, height: .greatestFiniteMagnitude),
      options: Self.textOptions, attributes: Self.textAttributes)
    let w = min(width, ceil(box.width) + 1)
    let h = min(size.height, ceil(box.height) + 1)
    return CGRect(
      x: max(0, min(a.x, size.width - w - 5)), y: max(0, min(a.y - h / 2, size.height - h - 3)),
      width: w, height: h)
  }

  func extent(in size: CGSize) -> CGRect {
    if tool == .text { return textBox(in: size) }
    return points.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
  }

  func handles(in size: CGSize) -> [CGPoint] {
    switch tool {
    case .arrow, .segment: return [points[0], points[points.count - 1]]
    case .rectangle, .ellipse:
      let r = extent(in: size)
      return [
        .init(x: r.minX, y: r.minY), .init(x: r.maxX, y: r.minY),
        .init(x: r.maxX, y: r.maxY), .init(x: r.minX, y: r.maxY),
      ]
    default: return []
    }
  }

  func hit(_ p: CGPoint, in size: CGSize, tolerance d: CGFloat, inside: Bool) -> Bool {
    let r = extent(in: size)
    guard r.insetBy(dx: -d, dy: -d).contains(p) else { return false }
    switch tool {
    case .text: return true
    case .rectangle:
      return inside || r.width <= 2 * d || r.height <= 2 * d || !r.insetBy(dx: d, dy: d).contains(p)
    case .ellipse:
      let angle = atan2((p.y - r.midY) * r.width, (p.x - r.midX) * r.height)
      let dx = p.x - r.midX
      let dy = p.y - r.midY
      if inside && hypot(dx / max(r.width / 2, 1), dy / max(r.height / 2, 1)) <= 1 { return true }
      return hypot(dx - cos(angle) * r.width / 2, dy - sin(angle) * r.height / 2) <= d
    case .arrow, .segment, .pen:
      return zip(points, points.dropFirst()).contains { a, b in
        let dx = b.x - a.x
        let dy = b.y - a.y
        let t = min(
          1, max(0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / max(0.001, dx * dx + dy * dy)))
        return hypot(p.x - a.x - t * dx, p.y - a.y - t * dy) <= d
      }
    }
  }

  func moved(dx: CGFloat, dy: CGFloat, in size: CGSize) -> Stroke {
    let r = extent(in: size)
    let x = min(size.width - r.maxX, max(-r.minX, dx))
    let y = min(size.height - r.maxY, max(-r.minY, dy))
    var copy = self
    if tool == .text {
      copy.points = [CGPoint(x: r.minX + x, y: r.midY + y)]
    } else {
      copy.points = points.map { CGPoint(x: $0.x + x, y: $0.y + y) }
    }
    return copy
  }

  func resized(handle: Int, to p: CGPoint, in size: CGSize) -> Stroke {
    var copy = self
    if tool == .arrow || tool == .segment {
      copy.points[handle] = p
    } else {
      copy.points = [handles(in: size)[(handle + 2) % 4], p]
    }
    let r = copy.extent(in: size)
    return max(r.width, r.height) < 2 ? self : copy
  }

  func drawSelection(in size: CGSize, unit: CGFloat) {
    let blue = NSColor.systemBlue
    if tool != .arrow && tool != .segment {
      let box = NSBezierPath(
        roundedRect: extent(in: size).insetBy(dx: -4 * unit, dy: -4 * unit), xRadius: 3 * unit,
        yRadius: 3 * unit)
      box.lineWidth = unit
      box.setLineDash([4 * unit, 3 * unit], count: 2, phase: 0)
      blue.setStroke()
      box.stroke()
    }
    for p in handles(in: size) {
      let circle = NSBezierPath(
        ovalIn: CGRect(x: p.x - 4 * unit, y: p.y - 4 * unit, width: 8 * unit, height: 8 * unit))
      NSColor.white.setFill()
      circle.fill()
      blue.setStroke()
      circle.lineWidth = 1.8 * unit
      circle.stroke()
    }
  }
}
