import AppKit

// Render the shipping status button with synthetic data, never a user's desktop.
// Build with Configuration.swift, Core.swift and StatusContentView.swift.
@main struct ReadmePreview {
    static func main() throws {
        let width = 560, height = 250, scale = 2
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width * scale,
            pixelsHigh: height * scale, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context.cgContext, flipped: true)
        context.cgContext.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        context.cgContext.translateBy(x: 0, y: CGFloat(height))
        context.cgContext.scaleBy(x: 1, y: -1)
        NSColor(srgbRed: 0.94, green: 0.95, blue: 0.96, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()

        func text(_ value: String, x: CGFloat, y: CGFloat, size: CGFloat,
                  color: NSColor, weight: NSFont.Weight = .regular) {
            (value as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [
                .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color
            ])
        }
        text("Your connection, at a glance.", x: 24, y: 18, size: 23,
             color: NSColor(white: 0.12, alpha: 1), weight: .semibold)
        text("Native menu bar rendering · Example data", x: 24, y: 49, size: 12,
             color: NSColor(white: 0.38, alpha: 1))
        for (index, dark) in [false, true].enumerated() {
            let y = CGFloat(82 + index * 78)
            let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
            appearance.performAsCurrentDrawingAppearance {
                (dark ? NSColor(white: 0.12, alpha: 1) : .white).setFill()
                NSBezierPath(roundedRect: NSRect(x: 24, y: y, width: 512, height: 62),
                             xRadius: 12, yRadius: 12).fill()
                let renderer = StatusContentView(frame: NSRect(x: 0, y: 0, width: StatusContentView.width, height: 22))
                renderer.content = .init(name: "US 01", color: .green,
                    down: Display.fixedRate(128 * 1024), up: Display.fixedRate(32 * 1024))
                renderer.image(appearance: appearance).draw(
                    in: NSRect(x: 40, y: y + 9, width: StatusContentView.width * 2, height: 44),
                    from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                text(dark ? "DARK" : "LIGHT", x: 464, y: y + 25, size: 10,
                     color: NSColor(white: dark ? 0.66 : 0.42, alpha: 1), weight: .medium)
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        let path = CommandLine.arguments.dropFirst().first ?? "docs/menu-bar-preview.png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
        print("Rendered native menu bar preview with synthetic data")
    }
}
