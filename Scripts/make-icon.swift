import AppKit

// Vector artwork rendered directly at every macOS icon size, without external assets.
func render(pixels: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                  isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let transform = NSAffineTransform()
    transform.scale(by: CGFloat(pixels) / 1024)
    transform.concat()

    let tile = NSBezierPath(roundedRect: NSRect(x: 80, y: 80, width: 864, height: 864), xRadius: 190, yRadius: 190)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.20)
    shadow.shadowBlurRadius = 25
    shadow.shadowOffset = NSSize(width: 0, height: -12)
    shadow.set()
    NSColor(calibratedRed: 0.04, green: 0.35, blue: 0.55, alpha: 1).setFill()
    tile.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(colors: [NSColor(calibratedRed: 0.08, green: 0.26, blue: 0.65, alpha: 1),
                        NSColor(calibratedRed: 0.02, green: 0.68, blue: 0.68, alpha: 1)])!.draw(in: tile, angle: 65)
    NSColor.white.withAlphaComponent(0.20).setStroke()
    tile.lineWidth = 2
    tile.stroke()

    // Two soft radio arcs over a paired upload/download glyph.
    let white = NSColor(calibratedWhite: 1, alpha: 1)
    for radius: CGFloat in [265, 165] {
        let arc = NSBezierPath()
        arc.appendArc(withCenter: NSPoint(x: 512, y: 470), radius: radius,
                      startAngle: 40, endAngle: 140)
        arc.lineWidth = 49
        arc.lineCapStyle = .round
        white.setStroke()
        arc.stroke()
    }
    func line(_ points: [NSPoint], color: NSColor) {
        let path = NSBezierPath()
        path.move(to: points[0])
        for point in points.dropFirst() { path.line(to: point) }
        path.lineWidth = 48
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        color.setStroke()
        path.stroke()
    }
    line([NSPoint(x: 410, y: 481), NSPoint(x: 410, y: 282)], color: white)
    line([NSPoint(x: 348, y: 345), NSPoint(x: 410, y: 282), NSPoint(x: 472, y: 345)], color: white)
    let mint = NSColor(calibratedRed: 0.55, green: 1, blue: 0.84, alpha: 1)
    line([NSPoint(x: 614, y: 282), NSPoint(x: 614, y: 481)], color: mint)
    line([NSPoint(x: 552, y: 418), NSPoint(x: 614, y: 481), NSPoint(x: 676, y: 418)], color: mint)
    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}

let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let suffix = scale == 2 ? "@2x" : ""
        try render(pixels: size * scale).write(to: output.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
print("Generated 10 native icon representations")
