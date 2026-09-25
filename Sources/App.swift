import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private var timer: Timer?
    private let worker = DispatchQueue(label: "ClashMenuMonitor.control", qos: .utility)
    private let gate = WorkGate()
    private var api = MihomoClient()
    private let automaticIntent = AutomaticIntent()
    private lazy var engine = makeEngine()
    private var snapshot = Snapshot()
    private var working = false
    private var details: [String: NSMenuItem] = [:]
    private var switchItems: [NSMenuItem] = []
    private var restoreItem: NSMenuItem!
    private var refreshItem: NSMenuItem!
    private var menuBarTraffic = MenuBarTraffic()
    private var statusContent: StatusContentView!
    private var appearanceObservation: NSKeyValueObservation?
    private var automaticItem: NSMenuItem!
    private var downloadItem: NSMenuItem!
    private var pendingOperation: ((MonitorEngine) -> Snapshot)?
    private var quitting = false
    private let detailMenu = NSMenu()
    private let allNodesMenu = NSMenu()
    private var allNodesItem: NSMenuItem!
    private var allSwitchItems: [NSMenuItem] = []
    private var visibleRoster: [String] = []
    private var completeRoster: [String] = []
    private var menuTracking = false
    private let preferences = PreferencesController()
    private var pendingConfiguration: AppConfiguration?
    private var pendingDiscovery: ((MonitorEngine) -> Snapshot)?
    var startupMessage: String?

    private func makeEngine() -> MonitorEngine {
        MonitorEngine(api: api, candidatesEnabled: true,
                      downloader: Settings.configuration.probeConfigured ? ProbeDownloader(api: api) : nil,
                      intent: automaticIntent)
    }


    func applicationDidFinishLaunching(_ notification: Notification) {
        if NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "local.ClashMenuMonitor.Community").count > 1 {
            NSApp.terminate(nil); return
        }
        NSApp.setActivationPolicy(.accessory)
        statusItem = NSStatusBar.system.statusItem(withLength: StatusContentView.width)
        statusItem.isVisible = true
        if let button = statusItem.button {
            statusContent = StatusContentView(frame: NSRect(x: 0, y: 0, width: StatusContentView.width, height: 22))
            button.title = ""
            button.imagePosition = .imageOnly
            button.imageScaling = .scaleNone
            appearanceObservation = button.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
                self?.updateStatusImage()
            }
        }
        statusItem.menu = menu
        menu.delegate = self
        menu.autoenablesItems = false
        preferences.onRead = { [weak self] draft, completion in
            guard let self else { return }
            let task: (MonitorEngine) -> Snapshot = { engine in
                let result = Result { try MihomoClient(socket: draft.socketPath, secretProvider: { try Credentials.load(yamlPath: draft.credentialYAMLPath) }).graph() }
                DispatchQueue.main.async { completion(result) }
                return engine.snapshot
            }
            if self.working { self.pendingDiscovery = task } else { self.submit(task) }
        }
        preferences.onSave = { [weak self] config in
            guard let self else { return }
            self.automaticIntent.set(false)
            self.pendingOperation = nil
            if self.working {
                self.pendingConfiguration = config
                self.preferences.showError("等待当前任务结束及探测组恢复，再保存并应用。")
            } else { self.applyConfiguration(config) }
        }
        buildMenu()
        render()
        refresh()
        timer = Timer(timeInterval: Settings.trafficInterval, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(timer!, forMode: .common)
        if !Settings.configuration.configured || startupMessage != nil { showPreferences() }
    }
    func applicationWillTerminate(_ notification: Notification) { timer?.invalidate() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        statusItem?.isVisible = true
        statusItem?.length = StatusContentView.width
        updateStatusImage()
        return true
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        timer?.invalidate()
        automaticIntent.set(false)
        pendingOperation = nil
        pendingConfiguration = nil
        pendingDiscovery = nil
        quitting = true
        // A normal menu quit must allow an in-flight probe to restore its selector.
        return working ? .terminateLater : .terminateNow
    }
    func menuWillOpen(_ opened: NSMenu) {
        if opened === menu { renderMenu(); menuTracking = true }
    }
    func menuDidClose(_ closed: NSMenu) {
        if closed === menu { menuTracking = false; renderMenu() }
    }
    private func heading(_ title: String) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        item.attributedTitle = NSAttributedString(string: title, attributes: [.font: NSFont.boldSystemFont(ofSize: 12)])
        menu.addItem(item)
    }
    private func detail(_ key: String, in target: NSMenu? = nil) {
        let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        item.isEnabled = false; details[key] = item; (target ?? menu).addItem(item)
    }
    @discardableResult private func action(_ title: String, _ selector: Selector, key: String = "", in target: NSMenu? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
        item.target = self; (target ?? menu).addItem(item); return item
    }
    private func buildMenu() {
        automaticItem = action("自动选择（手动选节点即关闭）", #selector(toggleAutomatic))
        detail("recommendation")
        detail("feedback")
        allNodesItem = NSMenuItem(title: "全部可选节点", action: nil, keyEquivalent: "")
        allNodesMenu.autoenablesItems = false
        allNodesItem.submenu = allNodesMenu
        menu.addItem(allNodesItem)
        downloadItem = action("测候选下载速度…", #selector(enableDownloads))
        menu.addItem(.separator())
        let detailItem = NSMenuItem(title: "详细状态", action: nil, keyEquivalent: "")
        detailMenu.autoenablesItems = false
        for key in ["status", "ordinary", "codex", "google", "delay", "traffic", "success", "reason", "candidateNote", "filterNote"] { detail(key, in: detailMenu) }
        detailMenu.addItem(.separator())
        restoreItem = action("恢复 Codex 稳定自动组…", #selector(restoreCodex), in: detailMenu)
        restoreItem.toolTip = "仅恢复设置中指定的 Codex 组及子组目标"
        detailItem.submenu = detailMenu
        menu.addItem(detailItem)
        refreshItem = action("立即刷新", #selector(manualRefresh), key: "r")
        action("设置…", #selector(showPreferences), key: ",")
        action("打开 Clash Verge", #selector(openClash))
        action("退出 Clash Menu Monitor", #selector(quit), key: "q")
    }
    private func updateStatusImage() {
        guard let button = statusItem?.button, let content = statusContent else { return }
        button.image = content.image(appearance: button.effectiveAppearance)
        button.alternateImage = content.image(appearance: button.effectiveAppearance, highlighted: true)
    }
    private func render() {
        guard let button = statusItem.button else { return }
        let name = snapshot.ordinary.map { Display.shortName($0) } ?? (Settings.configuration.configured ? "Clash" : "待设置")
        let marker = snapshot.feedback.map { $0.hasPrefix("✓") ? "✓" : "✕" } ?? ""
        let average = snapshot.controlOK ? menuBarTraffic.displayed : nil
        statusContent?.content = .init(name: name, marker: marker, color: snapshot.color,
                                       down: Display.fixedRate(average?.down), up: Display.fixedRate(average?.up))
        updateStatusImage()
        button.setAccessibilityLabel("Clash：\(snapshot.reason)，普通节点 \(name)，分钟平均下载 \(Display.rate(average?.down))，上传 \(Display.rate(average?.up))")
        button.toolTip = (snapshot.feedback ?? snapshot.reason) + "\n网速每分钟更新采样均值；展开菜单查看实时速度。"
        renderMenu()
    }
    private func renderMenu() {
        let inventory = snapshot.graph.map(CandidateInventory.eligible) ?? []
        rebuildNodeMenus(inventory)
        details["status"]?.title = snapshot.status
        details["ordinary"]?.title = "普通  ·  " + (snapshot.ordinary.map(Display.safe) ?? "未知")
        details["codex"]?.title = "Codex  ·  " + (snapshot.codex.map(Display.safe) ?? "未知 / 无单一节点")
        details["codex"]?.isHidden = Settings.codex.isEmpty
        details["google"]?.isHidden = Settings.google.isEmpty
        details["google"]?.title = "Google  ·  " + (snapshot.google.map(Display.safe) ?? "未知 / 无单一节点")
        let age = snapshot.delayAt.map { "（\(max(0, Int(Date().timeIntervalSince($0)))) 秒前）" } ?? ""
        details["delay"]?.title = "普通节点延迟  ·  " + (snapshot.delay.map { "\($0) ms " + age } ?? "未知 / 未成功测速")
        details["traffic"]?.title = "实时全局流量  ·  ↓ \(Display.rate(snapshot.traffic?.down))   ↑ \(Display.rate(snapshot.traffic?.up))"
        let formatter = DateFormatter(); formatter.dateFormat = "HH:mm:ss"
        details["success"]?.title = "成功刷新  ·  " + (snapshot.lastSuccess.map(formatter.string) ?? "尚无成功记录")
        details["reason"]?.title = snapshot.reason
        details["feedback"]?.title = snapshot.feedback ?? ""
        details["feedback"]?.isHidden = snapshot.feedback == nil
        let automatic = automaticIntent.read().enabled
        automaticItem.state = automatic ? .on : .off
        automaticItem.title = automatic ? "自动选择已开启 · 点击关闭" : "自动选择（手动选节点即关闭）"
        automaticItem.isEnabled = automatic || (snapshot.controlOK && Settings.configuration.configured)
        details["recommendation"]?.title = snapshot.recommendation.map { "建议选择  ·  " + Display.safe($0) } ?? "建议选择  ·  等待有效测速"
        details["candidateNote"]?.title = snapshot.candidateNote
        details["filterNote"]?.title = "当前筛选后共\(inventory.count)个节点；筛选条件可在设置修改"
        downloadItem.title = snapshot.downloadsEnabled ? "下载采样已开启（每节点10分钟）" : "测候选下载速度…"
        downloadItem.isHidden = !Settings.configuration.probeConfigured
        downloadItem.isEnabled = !snapshot.downloadsEnabled && snapshot.controlOK
        for item in switchItems + allSwitchItems {
            guard let name = item.representedObject as? String else { continue }
            let available = inventory.contains(name)
            let metric = snapshot.candidateMetrics[name]?.label(now: Date()) ?? "待测速 · 下载未测"
            let recommended = snapshot.recommendation == name ? " ★ 推荐" : ""
            item.title = Display.safe(name) + (available ? "  ·  " + metric + recommended : "（节点不可用）")
            item.toolTip = "延迟与小文件下载采样分别显示；手动选择此节点会关闭自动模式。"
            item.isEnabled = available && snapshot.controlOK
            item.state = snapshot.graph?.proxies[Settings.ordinary]?.now == name ? .on : .off
        }
        restoreItem.isHidden = Settings.codex.isEmpty || Settings.stable.isEmpty
        restoreItem.isEnabled = !working && snapshot.controlOK && snapshot.graph?.allows(group: Settings.codex, node: Settings.stable) == true
        restoreItem.state = snapshot.graph?.proxies[Settings.codex]?.now == Settings.stable ? .on : .off
        refreshItem.isEnabled = !quitting
        refreshItem.title = "立即刷新"
    }
    private func rebuildNodeMenus(_ inventory: [String]) {
        // Keep the identity under the pointer stable while a native menu is open.
        guard !menuTracking else { return }
        let short = snapshot.candidateNames.isEmpty ? Array(inventory.prefix(Settings.activeCandidateLimit)) : snapshot.candidateNames.filter(inventory.contains)
        if short != visibleRoster {
            for item in switchItems { menu.removeItem(item) }
            switchItems = []
            let index = menu.index(of: allNodesItem)
            for (offset, name) in short.enumerated() {
                let item = NSMenuItem(title: Display.safe(name), action: #selector(switchOrdinary(_:)), keyEquivalent: "")
                item.target = self; item.representedObject = name
                menu.insertItem(item, at: index + offset); switchItems.append(item)
            }
            visibleRoster = short
        }
        if inventory != completeRoster {
            allNodesMenu.removeAllItems(); allSwitchItems = []
            for name in inventory {
                let item = action(Display.safe(name), #selector(switchOrdinary(_:)), in: allNodesMenu)
                item.representedObject = name; allSwitchItems.append(item)
            }
            completeRoster = inventory
        }
        allNodesItem.title = "全部可选节点（\(inventory.count)）"
        allNodesItem.isEnabled = !inventory.isEmpty
    }
    private func submit(queueIfBusy: Bool = false, _ operation: @escaping (MonitorEngine) -> Snapshot) {
        guard !quitting else { return }
        guard gate.enter() else { if queueIfBusy { pendingOperation = operation }; return }
        working = true; renderMenu()
        worker.async { [self] in
            let result = operation(engine)
            DispatchQueue.main.async { [self] in
                snapshot = result
                menuBarTraffic.record(result.traffic, at: ProcessInfo.processInfo.systemUptime)
                working = false; gate.leave(); render()
                if quitting { NSApp.reply(toApplicationShouldTerminate: true); return }
                if let config = pendingConfiguration {
                    pendingConfiguration = nil; pendingOperation = nil
                    applyConfiguration(config); return
                }
                if let discovery = pendingDiscovery { pendingDiscovery = nil; submit(discovery); return }
                if let next = pendingOperation { pendingOperation = nil; submit(next) }
            }
        }
    }
    private func refresh(force: Bool = false) {
        guard Settings.configuration.configured else { return }
        submit { $0.refresh(force: force) }
    }
    @objc private func showPreferences() { preferences.present(Settings.configuration, initialMessage: startupMessage); startupMessage = nil }
    private func applyConfiguration(_ config: AppConfiguration) {
        guard !working && !quitting else { return }
        do {
            try ConfigurationStore.save(config)
            // No worker is executing and no old operation is pending across this boundary.
            Settings.configuration = config
            api = MihomoClient(socket: config.socketPath, secretProvider: { try Credentials.load(yamlPath: config.credentialYAMLPath) })
            engine = makeEngine(); snapshot = Snapshot(); menuBarTraffic = MenuBarTraffic()
            preferences.close(); render(); refresh(force: true)
        } catch { preferences.showError((error as? ConfigurationError)?.errorDescription ?? "保存失败，请检查本机配置目录权限。") }
    }
    @objc private func manualRefresh() { if !Settings.configuration.configured { showPreferences(); return }; submit(queueIfBusy: true) { $0.refresh(force: true) } }
    @objc private func switchOrdinary(_ sender: NSMenuItem) {
        guard let node = sender.representedObject as? String else { return }
        automaticIntent.set(false)
        renderMenu()
        submit(queueIfBusy: true) { $0.switchNode(.ordinary(node)) }
    }
    private func approveDownload(automatic: Bool) -> Bool {
        let alert = NSAlert()
        alert.messageText = automatic ? "开启普通节点自动选择？" : "测候选节点下载速度？"
        alert.informativeText = "将使用已配置的独立本机测速监听，临时选择并恢复探测组。每次向 Cloudflare 下载最多 1 MiB，每 10 分钟总共最多 5 次；繁忙时暂停。不会新增监听或修改 Clash 配置文件。"
        alert.addButton(withTitle: automatic ? "开启自动选择" : "开始测速")
        alert.addButton(withTitle: "取消")
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }
    @objc private func toggleAutomatic() {
        if automaticIntent.read().enabled {
            automaticIntent.set(false); renderMenu()
            return
        }
        let alert = NSAlert()
        alert.messageText = "开启普通节点自动选择？"
        alert.informativeText = "只切换设置中选定的普通代理组。根据近期延迟和已有下载样本推荐，连续两轮明显更好才切换，至少间隔 3 分钟。手动选择立即关闭自动；退出应用后不保留自动模式。无需配置下载测速通道。"
        alert.addButton(withTitle: "开启自动选择"); alert.addButton(withTitle: "取消")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        automaticIntent.set(true); renderMenu()
        submit(queueIfBusy: true) { $0.refresh(force: true) }
    }
    @objc private func enableDownloads() {
        guard Settings.configuration.probeConfigured, approveDownload(automatic: false) else { return }
        submit(queueIfBusy: true) { $0.enableDownloads() }
    }
    @objc private func restoreCodex() {
        // This visibly separated, infrequent action requires an intentional second click.
        let alert = NSAlert()
        alert.messageText = "恢复 Codex 稳定自动组？"
        alert.informativeText = "将“\(Display.safe(Settings.codex))”指向“\(Display.safe(Settings.stable))”。新建连接将使用该子组选择的节点。"
        alert.addButton(withTitle: "恢复自动组"); alert.addButton(withTitle: "取消")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { submit { $0.switchNode(.restoreCodex) } }
    }
    @objc private func openClash() {
        let config = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/Applications/Clash Verge.app"), configuration: config) { _, error in
            if error != nil { DispatchQueue.main.async { [weak self] in self?.snapshot.feedback = "✕ 未找到 Clash Verge，请从访达打开"; self?.render() } }
        }
    }
    @objc private func quit() { NSApp.terminate(nil) }
}
