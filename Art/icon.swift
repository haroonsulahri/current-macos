import AppKit

let folder = "Current.iconset"
for size in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let n = size * scale
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSGraphicsContext.current!.cgContext.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
    let box = NSBezierPath(
      roundedRect: NSRect(x: 97, y: 97, width: 830, height: 830), xRadius: 192, yRadius: 192)
    func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor {
      NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowBlurRadius = CGFloat(n) * 0.032
    shadow.shadowOffset = NSSize(width: 0, height: -CGFloat(n) * 0.02)
    shadow.shadowColor = .black.withAlphaComponent(0.4)
    shadow.set()
    NSColor.blue.setFill()
    box.fill()
    NSGraphicsContext.restoreGraphicsState()
    box.addClip()
    NSGradient(colors: [color(0.10, 0.05, 0.54), color(0.07, 0.34, 0.98), color(0.19, 0.87, 1)])!
      .draw(in: box, angle: 70)
    NSGradient(starting: .white.withAlphaComponent(0.02), ending: .white.withAlphaComponent(0.42))!
      .draw(in: NSBezierPath(ovalIn: NSRect(x: -120, y: 565, width: 1200, height: 600)), angle: 90)
    NSColor.white.withAlphaComponent(0.5).setStroke()
    box.lineWidth = 16
    box.stroke()
    let ring = NSBezierPath()
    ring.appendArc(withCenter: NSPoint(x: 512, y: 512), radius: 292, startAngle: 30, endAngle: 330)
    ring.lineWidth = 64
    ring.lineCapStyle = .round
    NSColor.cyan.withAlphaComponent(0.85).setStroke()
    ring.stroke()
    let wave = NSBezierPath()
    wave.move(to: NSPoint(x: 347, y: 500))
    for (x, y) in [(420, 500), (491, 677), (575, 353), (649, 521), (812, 521)] {
      wave.line(to: NSPoint(x: x, y: y))
    }
    wave.lineCapStyle = .round
    wave.lineJoinStyle = .round
    wave.lineWidth = 62
    NSColor.white.setStroke()
    wave.stroke()
    let url = URL(
      fileURLWithPath: "\(folder)/icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png")
    try! bitmap.representation(using: .png, properties: [:])!.write(to: url)
  }
}
