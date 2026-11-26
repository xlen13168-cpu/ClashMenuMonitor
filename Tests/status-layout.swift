import AppKit

@main struct LayoutPreview {
    static func main() throws {
        // Offscreen rendering of the shipping native button image; no GUI session or route changes.
        let width = Int(StatusContentView.width)
        let height = 288
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width * 2, pixelsHigh: height * 2,
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { exit(1) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context.cgContext, flipped: true)
        context.cgContext.scaleBy(x: 2, y: 2)
        context.cgContext.translateBy(x: 0, y: CGFloat(height))
        context.cgContext.scaleBy(x: 1, y: -1)
        for row in 0..<12 {
            let appearance = NSAppearance(named: row < 6 ? .aqua : .darkAqua)!
            appearance.performAsCurrentDrawingAppearance {
                context.cgContext.saveGState()
                context.cgContext.translateBy(x: 0, y: CGFloat(row * 24))
                (row < 6 ? NSColor(white: 0.96, alpha: 1) : NSColor(white: 0.12, alpha: 1)).setFill()
                NSRect(x: 0, y: 0, width: width, height: 24).fill()
                let view = StatusContentView(frame: NSRect(x: 0, y: 0, width: width, height: 24))
                let rates: [Double?] = [5 * 1024, 54 * 1024, 154 * 1024, 99.9 * 1048576, 1e300, nil]
                let rate = rates[row % 6]
                let name = row % 6 == 3 ? "新加坡01" : row % 6 == 4 ? "超长节点名称需要缩短" : "美国05"
                view.content = .init(name: name, marker: row % 6 == 5 ? "✓" : "", color: .green,
                                     down: Display.fixedRate(rate), up: Display.fixedRate(rate))
                let image = view.image(appearance: appearance)
                precondition(image.size == NSSize(width: width, height: 22))
                image.draw(in: NSRect(x: 0, y: 1, width: width, height: 22),
                           from: .zero, operation: .sourceOver, fraction: 1,
                           respectFlipped: true, hints: nil)
                context.cgContext.restoreGState()
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "build/status-layout-preview.png"))
        print("PASS rendered native status button image: fixed \(width) pt width, stacked rates, light/dark")
    }
}
