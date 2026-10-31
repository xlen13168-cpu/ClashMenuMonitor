import AppKit

@main struct PreferencesTests {
    static func main() throws {
        _ = NSApplication.shared
        let prefs = PreferencesController()
        var writes: [AppConfiguration] = []
        let graph = ProxyGraph(proxies: [
            "Choose": Proxy(type: "Selector", now: "Sample-A", all: ["Sample-A", "Sample-B"]),
            "Dedicated": Proxy(type: "Selector", now: "Automatic", all: ["Automatic"]),
            "Automatic": Proxy(type: "URLTest", now: "Sample-B", all: ["Sample-B"]),
            "Sample-A": Proxy(type: "Shadowsocks"), "Sample-B": Proxy(type: "Shadowsocks")
        ])
        prefs.onRead = { _, finish in finish(.success(graph)) }
        prefs.onSave = { writes.append($0) }
        var config = AppConfiguration()
        config.socketPath = "/tmp/example-mihomo.sock"
        config.credentialYAMLPath = "/tmp/example-runtime.yaml"
        prefs.present(config, displayWindow: false)
        let content = prefs.window!.contentView!
        func descendants(_ view: NSView) -> [NSView] {
            var views = [view] + view.subviews.flatMap(descendants)
            if let tabs = view as? NSTabView {
                views += tabs.tabViewItems.compactMap(\.view).flatMap(descendants)
            }
            return views
        }
        func button(_ title: String) -> NSButton { descendants(content).compactMap { $0 as? NSButton }.first { $0.title == title }! }
        func popup(_ label: String) -> NSPopUpButton {
            descendants(content).compactMap { $0 as? NSPopUpButton }.first { $0.accessibilityLabel() == label }!
        }
        func choose(_ label: String, _ value: String) {
            let control = popup(label)
            if value.isEmpty { control.selectItem(at: 0); return }
            control.select(control.itemArray.first { $0.representedObject as? String == value })
            if let action = control.action { NSApp.sendAction(action, to: control.target, from: control) }
        }
        precondition(!button("保存并应用").isEnabled)
        button("连接并读取代理组").performClick(nil)
        precondition(button("保存并应用").isEnabled)
        precondition(popup("普通代理组（必选）").itemArray.count == 3)
        button("保存并应用").performClick(nil)
        precondition(writes.isEmpty, "No implicit group selection")
        choose("普通代理组（必选）", "Choose")
        button("保存并应用").performClick(nil)
        precondition(writes.count == 1 && writes[0].ordinaryGroup == "Choose" && writes[0].codexGroup.isEmpty && !writes[0].probeConfigured)
        choose("Codex 组（可选）", "Dedicated")
        choose("Codex 恢复目标", "Automatic")
        button("保存并应用").performClick(nil)
        precondition(writes.count == 2 && writes[1].codexRestoreTarget == "Automatic")
        choose("Google 组（可选）", "Choose")
        button("保存并应用").performClick(nil)
        precondition(writes.count == 2, "Duplicate production groups rejected")
        choose("Google 组（可选）", "")

        let discovery = button("从运行 YAML 自动读取控制套接字")
        precondition(discovery.state == .off, "Custom v0.1.0 paths remain manual")
        discovery.performClick(nil)
        precondition(!button("保存并应用").isEnabled, "Mode changes invalidate loaded groups")
        button("连接并读取代理组").performClick(nil)
        choose("普通代理组（必选）", "Choose")
        button("保存并应用").performClick(nil)
        precondition(writes.last?.discoverSocketPath == true)
        prefs.present(AppConfiguration(), displayWindow: false)
        precondition(discovery.state == .on, "Default settings discover runtime endpoint")

        prefs.present(config, displayWindow: false)
        button("连接并读取代理组").performClick(nil)
        choose("普通代理组（必选）", "Choose")
        let output = URL(fileURLWithPath: "build")
        func savePreview(_ name: String, appearance: NSAppearance.Name) throws {
            let look = NSAppearance(named: appearance)!
            NSApp.appearance = look
            prefs.window?.appearance = look
            content.appearance = look
            descendants(content).forEach { $0.needsDisplay = true }
            content.layoutSubtreeIfNeeded()
            var png: Data!
            look.performAsCurrentDrawingAppearance {
                let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds)!
                content.cacheDisplay(in: content.bounds, to: bitmap)
                let flattened = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: bitmap.pixelsWide, pixelsHigh: bitmap.pixelsHigh,
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: flattened)
                let rect = NSRect(x: 0, y: 0, width: bitmap.pixelsWide, height: bitmap.pixelsHigh)
                (appearance == .darkAqua ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.94, alpha: 1)).setFill(); rect.fill()
                let image = NSImage(size: rect.size); image.addRepresentation(bitmap)
                image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
                NSGraphicsContext.restoreGraphicsState()
                png = flattened.representation(using: .png, properties: [:])!
            }
            try png.write(to: output.appendingPathComponent(name))
        }
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            try savePreview("preferences-\(name).png", appearance: appearance)
        }
        try savePreview("preferences-light.png", appearance: .aqua)
        if let tabs = descendants(content).compactMap({ $0 as? NSTabView }).first {
            tabs.selectTabViewItem(at: 1)
            try savePreview("preferences-advanced.png", appearance: .aqua)
        }
        print("PASS native setup: explicit ordinary choice, optional groups, restore choices, duplicate rejection; 3 offscreen previews")
    }
}
