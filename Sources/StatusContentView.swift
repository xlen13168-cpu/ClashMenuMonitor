import AppKit

// Fixed geometry prevents both speed fields and adjacent system items from moving.
final class StatusContentView: NSView {
    static let width: CGFloat = 102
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
            NSBezierPath(ovalIn: NSRect(x: 2, y: bounds.midY - 3.5, width: 7, height: 7)).fill()
        }
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        func label(_ value: String, x: CGFloat, width: CGFloat, midY: CGFloat,
                   font: NSFont, alignment: NSTextAlignment = .left) {
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = alignment
            paragraph.lineBreakMode = .byTruncatingTail
            let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: textColor, .paragraphStyle: paragraph]
            let height = ceil((value as NSString).size(withAttributes: attributes).height)
            (value as NSString).draw(in: NSRect(x: x, y: midY - height / 2, width: width, height: height),
                                     withAttributes: attributes)
        }
        // Feedback shares the indicator slot instead of reserving an empty column.
        if !content.marker.isEmpty {
            label(content.marker, x: 0, width: 12, midY: bounds.midY, font: font, alignment: .center)
        }
        label(content.name, x: 12, width: 46, midY: bounds.midY, font: font)
        let rateFont = NSFont.monospacedSystemFont(ofSize: 10, weight: .medium)
        func rate(_ value: Display.RateParts, arrow: String, midY: CGFloat) {
            label(arrow, x: 60, width: 8, midY: midY, font: rateFont)
            label(value.number, x: 68, width: 25, midY: midY, font: rateFont, alignment: .right)
            label(value.unit, x: 94, width: 8, midY: midY, font: rateFont)
        }
        rate(content.down, arrow: "↓", midY: bounds.midY - 5.5)
        rate(content.up, arrow: "↑", midY: bounds.midY + 5.5)
    }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }
}
