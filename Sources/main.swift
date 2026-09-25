import AppKit

var startupMessage: String?
do {
    if let index = CommandLine.arguments.firstIndex(of: "--configuration"), CommandLine.arguments.indices.contains(index + 1) {
        Settings.configuration = try ConfigurationStore.load(from: URL(fileURLWithPath: CommandLine.arguments[index + 1]))
    } else { Settings.configuration = try ConfigurationStore.load() }
} catch { startupMessage = (error as? ConfigurationError)?.errorDescription ?? "本机设置读取失败" }

// Headless diagnostics exercise the exact shipping engine, without creating NSApplication.
if CommandLine.arguments.contains("--diagnose") || CommandLine.arguments.contains("--diagnose-offline") {
    let offline = CommandLine.arguments.contains("--diagnose-offline")
    let api = offline ? MihomoClient(socket: "/tmp/ClashMenuMonitor-nonexistent-\(UUID().uuidString).sock", secretProvider: { "offline-fixture" }) : MihomoClient()
    if !offline && (startupMessage != nil || !Settings.configuration.configured) { print("请先在设置中连接并选择普通代理组"); exit(1) }
    let engine = MonitorEngine(api: api)
    _ = engine.refresh(force: true)
    let snapshot = engine.refresh(force: true)
    print("mode=headless-read-only")
    print("control=\(snapshot.controlOK ? "available" : "unavailable") health=\(snapshot.color)")
    for (label, value) in [("ordinary", snapshot.ordinary), ("codex", snapshot.codex), ("google", snapshot.google)] {
        print("\(label)=\(value.map(Display.safe) ?? "unknown")")
    }
    print("download=\(Display.rate(snapshot.traffic?.down)) upload=\(Display.rate(snapshot.traffic?.up))")
    print("delay=\(snapshot.delay.map { "\($0)ms" } ?? "unknown")")
    print("status=\(snapshot.status)")
    if offline { exit(snapshot.color == .red && !snapshot.controlOK ? 0 : 1) }
    exit(snapshot.controlOK && snapshot.ordinary != nil ? 0 : 1)
} else {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    delegate.startupMessage = startupMessage
    app.delegate = delegate
    // NSApplication.delegate is weak. Keep the status item owner alive for the run loop.
    withExtendedLifetime(delegate) { app.run() }
}
