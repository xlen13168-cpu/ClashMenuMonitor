import AppKit

final class PreferencesController: NSWindowController {
    var onRead: ((AppConfiguration, @escaping (Result<ProxyGraph, Error>) -> Void) -> Void)?
    var onSave: ((AppConfiguration) -> Void)?
    private var base = AppConfiguration()
    private var graph: ProxyGraph?
    private var generation = 0
    private var loadedSocket = ""
    private var loadedYAML = ""
    private var loadedDiscovery = false
    private var fields: [String: NSTextField] = [:]
    private var choices: [String: NSPopUpButton] = [:]
    private var checks: [String: NSButton] = [:]
    private let message = NSTextField(wrappingLabelWithString: "先连接已有的 Mihomo 控制套接字，再选择普通代理组。")
    private let readButton = NSButton(title: "连接并读取代理组", target: nil, action: nil)
    private let saveButton = NSButton(title: "保存并应用", target: nil, action: nil)

    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 660, height: 550),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Clash Menu Monitor · 设置"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        let root = window.contentView!
        let tabs = NSTabView(frame: NSRect(x: 20, y: 110, width: 620, height: 420))
        root.addSubview(tabs)
        func page(_ title: String) -> NSView {
            let item = NSTabViewItem(identifier: title); item.label = title
            let view = NSView(frame: NSRect(x: 0, y: 0, width: 590, height: 370))
            item.view = view; tabs.addTabViewItem(item); return view
        }
        let connection = page("连接与代理组")
        let discover = NSButton(checkboxWithTitle: "从运行 YAML 自动读取控制套接字", target: self, action: #selector(discoveryChanged))
        discover.frame = NSRect(x: 150, y: 350, width: 412, height: 22)
        checks["discover"] = discover; connection.addSubview(discover)
        textField("socket", title: "手动 / 备用路径", y: 315, in: connection)
        textField("yaml", title: "运行 / 密钥 YAML", y: 275, in: connection, width: 330)
        let browse = NSButton(title: "选择…", target: self, action: #selector(browseYAML))
        browse.frame = NSRect(x: 487, y: 273, width: 76, height: 28); connection.addSubview(browse)
        readButton.target = self; readButton.action = #selector(readGroups)
        readButton.frame = NSRect(x: 150, y: 240, width: 195, height: 30); connection.addSubview(readButton)
        popup("ordinary", title: "普通代理组（必选）", y: 195, in: connection)
        popup("codex", title: "Codex 组（可选）", y: 155, in: connection)
        popup("stable", title: "Codex 恢复目标", y: 115, in: connection)
        popup("google", title: "Google 组（可选）", y: 75, in: connection)
        let note = NSTextField(wrappingLabelWithString: "仅从文件安全读取密钥，界面不显示密钥。保存的是本软件设置，不修改 Clash 配置或系统代理。")
        note.frame = NSRect(x: 20, y: 10, width: 548, height: 48); note.textColor = .secondaryLabelColor; connection.addSubview(note)
        let advanced = page("筛选与下载测速")
        for (key, title, y) in [("hk", "排除香港节点", 325), ("multiplier", "排除名称标注高倍率的节点", 290), ("residential", "排除家庭宽带 / 住宅节点", 255)] {
            let button = NSButton(checkboxWithTitle: title, target: nil, action: nil)
            button.frame = NSRect(x: 20, y: y, width: 500, height: 26)
            checks[key] = button; advanced.addSubview(button)
        }
        popup("probe", title: "独立探测组（可选）", y: 195, in: advanced)
        textField("listener", title: "已有监听名称", y: 155, in: advanced)
        textField("port", title: "已有本机测速端口", y: 115, in: advanced)
        let advancedNote = NSTextField(wrappingLabelWithString: "三项留空即可使用延迟推荐和自动选择。下载测速仅借用已存在的 127.0.0.1 独立 mixed 监听；应用不会新增监听。填写后仍需在菜单单独确认开启下载。")
        advancedNote.frame = NSRect(x: 20, y: 20, width: 548, height: 70); advancedNote.textColor = .secondaryLabelColor; advanced.addSubview(advancedNote)
        message.frame = NSRect(x: 28, y: 52, width: 604, height: 46); message.font = .systemFont(ofSize: 12)
        root.addSubview(message)
        saveButton.target = self; saveButton.action = #selector(save)
        saveButton.frame = NSRect(x: 493, y: 15, width: 140, height: 30); saveButton.keyEquivalent = "\r"; root.addSubview(saveButton)
        let cancel = NSButton(title: "关闭", target: self, action: #selector(closeSettings))
        cancel.frame = NSRect(x: 398, y: 15, width: 85, height: 30); cancel.keyEquivalent = "\u{1b}"; root.addSubview(cancel)
    }
    required init?(coder: NSCoder) { fatalError("Not used") }
    private func label(_ title: String, y: Int, in view: NSView) {
        let label = NSTextField(labelWithString: title)
        label.frame = NSRect(x: 20, y: y + 2, width: 133, height: 23); label.font = .systemFont(ofSize: 12); view.addSubview(label)
    }
    private func textField(_ key: String, title: String, y: Int, in view: NSView, width: Int = 412) {
        label(title, y: y, in: view)
        let field = NSTextField(frame: NSRect(x: 150, y: y, width: width, height: 25))
        field.setAccessibilityLabel(title); fields[key] = field; view.addSubview(field)
    }
    private func popup(_ key: String, title: String, y: Int, in view: NSView) {
        label(title, y: y, in: view)
        let popup = NSPopUpButton(frame: NSRect(x: 148, y: y - 2, width: 418, height: 29))
        popup.addItem(withTitle: "未选择"); popup.setAccessibilityLabel(title)
        popup.target = self; popup.action = #selector(selectionChanged(_:))
        choices[key] = popup; view.addSubview(popup)
    }
    func present(_ config: AppConfiguration, initialMessage: String? = nil, displayWindow: Bool = true) {
        generation += 1
        base = config; graph = nil; loadedSocket = ""; loadedYAML = ""
        fields["socket"]?.stringValue = config.socketPath; fields["yaml"]?.stringValue = config.credentialYAMLPath
        checks["discover"]?.state = config.usesRuntimeSocket ? .on : .off
        fields["socket"]?.isEnabled = !config.usesRuntimeSocket
        fields["listener"]?.stringValue = config.probeListenerName; fields["port"]?.stringValue = config.probePort.map(String.init) ?? ""
        checks["hk"]?.state = config.excludeHongKong ? .on : .off
        checks["multiplier"]?.state = config.excludeHighMultiplier ? .on : .off
        checks["residential"]?.state = config.excludeResidential ? .on : .off
        for key in choices.keys { fill(key, names: [], selected: "") }
        message.stringValue = initialMessage ?? "点击连接读取代理组；普通组需要明确选择，专用组可以留空。"
        saveButton.isEnabled = false; readButton.isEnabled = true
        if displayWindow { window?.center(); showWindow(nil); NSApp.activate(ignoringOtherApps: true) }
    }
    private func fill(_ key: String, names: [String], selected: String) {
        guard let popup = choices[key] else { return }
        popup.removeAllItems(); popup.addItem(withTitle: "未选择")
        // Explicit NSMenuItems preserve distinct raw identities even if redaction produces equal labels.
        for name in names.sorted() {
            let item = NSMenuItem(title: Display.safe(name), action: nil, keyEquivalent: "")
            item.representedObject = name; popup.menu?.addItem(item)
            if name == selected { popup.select(item) }
        }
    }
    private func selected(_ key: String) -> String { choices[key]?.selectedItem?.representedObject as? String ?? "" }
    private func endpoint() -> AppConfiguration {
        var draft = AppConfiguration()
        draft.discoverSocketPath = checks["discover"]?.state == .on
        draft.socketPath = fields["socket"]!.stringValue.trimmingCharacters(in: .whitespaces)
        draft.credentialYAMLPath = fields["yaml"]!.stringValue.trimmingCharacters(in: .whitespaces)
        return draft
    }
    @objc private func discoveryChanged() {
        fields["socket"]?.isEnabled = checks["discover"]?.state != .on
        generation += 1; graph = nil
        saveButton.isEnabled = false; readButton.isEnabled = true
        message.stringValue = "连接方式已改变，请重新读取代理组。"
    }
    @objc private func readGroups() {
        let draft = endpoint()
        do { try draft.validate(requireOrdinary: false) }
        catch { message.stringValue = error.localizedDescription; return }
        readButton.isEnabled = false; saveButton.isEnabled = false
        message.stringValue = "正在读取；若监控任务正在执行，会等它结束后连接。"
        generation += 1
        let revision = generation
        onRead?(draft) { [weak self] result in
            guard let self, self.generation == revision else { return }
            self.readButton.isEnabled = true
            switch result {
            case .success(let graph):
                self.graph = graph; self.loadedSocket = draft.socketPath; self.loadedYAML = draft.credentialYAMLPath
                self.loadedDiscovery = draft.usesRuntimeSocket
                let groups = graph.proxies.keys.filter { graph.proxies[$0]?.all != nil }
                let selectors = groups.filter { graph.proxies[$0]?.type == "Selector" }
                self.fill("ordinary", names: selectors, selected: self.base.ordinaryGroup)
                self.fill("codex", names: groups, selected: self.base.codexGroup)
                self.fill("google", names: groups, selected: self.base.googleGroup)
                self.fill("probe", names: selectors, selected: self.base.probeGroup)
                self.fillRestore(selected: self.base.codexRestoreTarget)
                self.message.stringValue = "连接成功。选择普通代理组，然后保存。"
                self.saveButton.isEnabled = true
            case .failure(let error):
                self.graph = nil
                self.message.stringValue = (error as? MonitorError)?.errorDescription ?? "连接失败，请核对本机套接字及密钥来源文件。"
            }
        }
    }
    private func fillRestore(selected: String = "") {
        let members = graph?.proxies[self.selected("codex")]?.all ?? []
        fill("stable", names: members.filter { graph?.proxies[$0]?.all != nil }, selected: selected)
    }
    @objc private func selectionChanged(_ sender: NSPopUpButton) {
        if sender === choices["codex"] { fillRestore() }
    }
    @objc private func save() {
        var draft = endpoint()
        guard let graph, draft.socketPath == loadedSocket, draft.credentialYAMLPath == loadedYAML,
              draft.usesRuntimeSocket == loadedDiscovery else {
            message.stringValue = "连接路径已改变，请重新读取代理组。"; return
        }
        draft.ordinaryGroup = selected("ordinary"); draft.codexGroup = selected("codex")
        draft.googleGroup = selected("google"); draft.codexRestoreTarget = selected("stable"); draft.probeGroup = selected("probe")
        draft.probeListenerName = fields["listener"]!.stringValue.trimmingCharacters(in: .whitespaces)
        let port = fields["port"]!.stringValue.trimmingCharacters(in: .whitespaces)
        guard port.isEmpty || Int(port) != nil else { message.stringValue = "测速端口必须是数字"; return }
        draft.probePort = Int(port)
        draft.excludeHongKong = checks["hk"]?.state == .on; draft.excludeHighMultiplier = checks["multiplier"]?.state == .on
        draft.excludeResidential = checks["residential"]?.state == .on
        do { try draft.validate(graph: graph) }
        catch { message.stringValue = (error as? ConfigurationError)?.errorDescription ?? "设置无效"; return }
        onSave?(draft)
    }
    func showError(_ text: String) { message.stringValue = text }
    @objc private func browseYAML() {
        let panel = NSOpenPanel(); panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
        guard let window else { return }
        panel.beginSheetModal(for: window) { [weak self] result in
            if result == .OK, let path = panel.url?.path { self?.fields["yaml"]?.stringValue = path; self?.saveButton.isEnabled = false }
        }
    }
    @objc private func closeSettings() { close() }
}
