import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let n = base * scale
    let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
      bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: CGFloat(n) / 100, y: CGFloat(n) / 100)
    let tile = NSBezierPath(
      roundedRect: NSRect(x: 9, y: 9, width: 82, height: 82), xRadius: 19, yRadius: 19)
    NSGradient(
      starting: NSColor(srgbRed: 0.08, green: 0.12, blue: 0.27, alpha: 1),
      ending: NSColor(srgbRed: 0.22, green: 0.32, blue: 0.6, alpha: 1))!.draw(in: tile, angle: 60)
    NSColor.white.setStroke()
    let p = NSBezierPath()
    p.lineWidth = 5
    p.lineCapStyle = .round
    p.lineJoinStyle = .round
    p.move(to: .init(x: 73, y: 52))
    p.line(to: .init(x: 73, y: 69))
    p.line(to: .init(x: 27, y: 69))
    p.line(to: .init(x: 27, y: 31))
    p.line(to: .init(x: 44, y: 31))
    p.stroke()
    NSColor(srgbRed: 1, green: 0.36, blue: 0.33, alpha: 1).setFill()
    let arrow = NSBezierPath()
    arrow.move(to: .init(x: 40, y: 57))
    for (x, y) in [(64, 52), (57, 46), (77, 26), (71, 20), (51, 40), (45, 33)] {
      arrow.line(to: .init(x: x, y: y))
    }
    arrow.close()
    arrow.fill()
    NSGraphicsContext.restoreGraphicsState()
    let name = "icon_\(base)x\(base)\(scale == 2 ? "@2x":"").png"
    try rep.representation(using: .png, properties: [:])!.write(
      to: folder.appendingPathComponent(name))
  }
}
