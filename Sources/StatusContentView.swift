import AppKit

// Fixed geometry prevents both speed fields and adjacent system items from moving.
final class StatusContentView: NSView {
    static let width: CGFloat = 156
    struct Content: Equatable {
        var name = "Clash"
        var marker = ""
        var color = Health.yellow
        var down = Display.fixedRate(nil)
        var up = Display.fixedRate(nil)
    }
    var content = Content() {
        didSet { if content != oldValue { needsDisplay = true } }
    }
    override var isFlipped: Bool { true }
    // Keep NSStatusBarButton's native menu click/highlight/VoiceOver behavior.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        Self.drawContent(content, in: bounds, highlighted: false)
    }

    // Put the rendered content on the native button itself, instead of relying on
    // a child view being composited into the system-owned menu bar.
    func image(appearance: NSAppearance, highlighted: Bool = false) -> NSImage {
        let value = content
        let image = NSImage(size: NSSize(width: Self.width, height: 22), flipped: true) { rect in
            appearance.performAsCurrentDrawingAppearance {
                Self.drawContent(value, in: rect, highlighted: highlighted)
            }
            return true
        }
        image.isTemplate = false
        return image
    }

    private static func drawContent(_ content: Content, in bounds: NSRect, highlighted: Bool) {
        let textColor: NSColor = highlighted ? .selectedMenuItemTextColor : .labelColor
        let dotColor: NSColor = content.color == .green ? .systemGreen : content.color == .yellow ? .systemYellow : .systemRed
        dotColor.setFill()
        if content.marker.isEmpty {
            NSBezierPath(ovalIn: NSRect(x: 4, y: (bounds.height - 8) / 2, width: 8, height: 8)).fill()
        }
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        func label(_ value: String, x: CGFloat, width: CGFloat, alignment: NSTextAlignment = .left, numeric: Bool = false) {
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = alignment
            paragraph.lineBreakMode = .byTruncatingTail
            let height: CGFloat = 16
            (value as NSString).draw(in: NSRect(x: x, y: (bounds.height - height) / 2, width: width, height: height),
                                    withAttributes: [.font: numeric ? NSFont.monospacedSystemFont(ofSize: 11, weight: .regular) : font, .foregroundColor: textColor, .paragraphStyle: paragraph])
        }
        // Feedback shares the indicator slot instead of reserving an empty column.
        if !content.marker.isEmpty {
            label(content.marker, x: 2, width: 12, alignment: .center)
        }
        label(content.name, x: 16, width: 46)
        label("↓", x: 64, width: 9)
        label(content.down.number, x: 73, width: 27, alignment: .right, numeric: true)
        label(content.down.unit, x: 100, width: 8)
        label("↑", x: 109, width: 9)
        label(content.up.number, x: 118, width: 27, alignment: .right, numeric: true)
        label(content.up.unit, x: 145, width: 8)
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }
}
