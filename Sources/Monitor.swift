import Foundation

struct Snapshot {
    var graph: ProxyGraph?
    var ordinary: String?
    var codex: String?
    var google: String?
    var traffic: Traffic?
    var delay: Int?
    var delayAt: Date?
    var lastSuccess: Date?
    var controlOK = false
    var color: Health = .yellow
    var reason = "正在连接 Clash"
    var status = "等待首次刷新"
    var feedback: String?
    var candidateMetrics: [String: CandidateMetric] = [:]
    var recommendation: String?
    var candidateNote = "正在逐个检测候选节点"
    var automatic = false
    var downloadsEnabled = false
    var candidateNames: [String] = []
}

// All mutable engine state is owned by one serial worker. UI only receives value snapshots.
final class MonitorEngine {
    let api: ControlAPI
    private(set) var snapshot = Snapshot()
    private var schedule = Schedule()
    private var debounce = Debouncer()
    private var probeFailed = false
    private var jitter: Int?
    private var feedbackUntil = Date.distantPast
    let automaticIntent: AutomaticIntent
    private let candidates: CandidateMonitor?
    init(api: ControlAPI, candidatesEnabled: Bool = false, downloader: CandidateDownloading? = nil, intent: AutomaticIntent = AutomaticIntent()) {
        self.api = api; self.automaticIntent = intent
        candidates = candidatesEnabled ? CandidateMonitor(intent: intent, downloader: downloader) : nil
    }

    private func accept(_ graph: ProxyGraph) {
        snapshot.graph = graph
        let ordinary = try? graph.resolve(Settings.ordinary)
        if ordinary != snapshot.ordinary {
            snapshot.delay = nil; snapshot.delayAt = nil; probeFailed = false; jitter = nil
            // Rate limit is global even across manual switches.
        }
        snapshot.ordinary = ordinary
        snapshot.codex = try? graph.resolve(Settings.codex)
        snapshot.google = try? graph.resolve(Settings.google)
    }

    func refresh(force: Bool = false, now: Date = Date()) -> Snapshot {
        if now > feedbackUntil { snapshot.feedback = nil }
        var errorMessage: String?
        var didProbe = false
        do { snapshot.traffic = try api.traffic() }
        catch { snapshot.traffic = nil; errorMessage = message(error) }
        if schedule.proxiesDue(now, force: force) || snapshot.graph == nil || errorMessage != nil {
            schedule.lastProxies = now
            do { accept(try api.graph()) }
            catch { snapshot.graph = nil; snapshot.ordinary = nil; snapshot.codex = nil; snapshot.google = nil; errorMessage = message(error) }
        }
        snapshot.controlOK = errorMessage == nil && snapshot.graph != nil
        if snapshot.controlOK {
            snapshot.lastSuccess = now
            snapshot.status = "Clash 控制接口正常"
            if let node = snapshot.ordinary, schedule.probeDue(now, traffic: snapshot.traffic) {
                schedule.lastProbe = now
                didProbe = true
                do {
                    let delay = try api.delay(node: node)
                    jitter = snapshot.delay.map { abs($0 - delay) }
                    snapshot.delay = delay; snapshot.delayAt = Date(); probeFailed = false
                } catch { probeFailed = true; snapshot.delay = nil; snapshot.delayAt = nil; jitter = nil }
            }
        } else { snapshot.status = errorMessage ?? "控制接口不可用" }
        if snapshot.controlOK, let graph = snapshot.graph, let candidates {
            if let receipt = candidates.tick(api: api, graph: graph, traffic: snapshot.traffic, now: now, mayProbe: !didProbe) {
                accept(receipt.graph)
                snapshot.feedback = "✓ 自动选择：" + Display.shortName(receipt.actual)
                feedbackUntil = now.addingTimeInterval(12)
            }
            snapshot.candidateMetrics = candidates.metrics
            snapshot.candidateNames = candidates.activeNames
            snapshot.recommendation = candidates.recommendation
            snapshot.candidateNote = candidates.note
            snapshot.downloadsEnabled = candidates.downloadsEnabled
        }
        snapshot.automatic = automaticIntent.read().enabled
        let reading = HealthReading.evaluate(controlOK: snapshot.controlOK, delay: snapshot.delay,
                                             age: snapshot.delayAt.map { max(0, now.timeIntervalSince($0)) }, failed: probeFailed,
                                             busy: snapshot.traffic?.busy == true, jitter: jitter)
        snapshot.color = debounce.observe(reading.color)
        snapshot.reason = snapshot.color == reading.color ? reading.reason : "状态确认中（连续两次）：" + reading.reason
        if snapshot.controlOK && snapshot.ordinary == nil { snapshot.reason = Settings.configuration.configured ? "普通组缺失、循环引用或无法解析单一节点" : "请打开设置，选择普通代理组" }
        return snapshot
    }
    func switchNode(_ action: SwitchAction) -> Snapshot {
        if case .ordinary = action { automaticIntent.set(false) }
        do {
            let receipt = try Switching.perform(action, api: api)
            accept(receipt.graph)
            snapshot.feedback = "✓ 已确认：" + Display.shortName(receipt.actual)
        } catch { snapshot.feedback = "✕ " + message(error) }
        feedbackUntil = Date().addingTimeInterval(12)
        return refresh(force: true)
    }
    func enableDownloads() -> Snapshot {
        if Settings.configuration.probeConfigured { candidates?.downloadsEnabled = true }
        return refresh(force: true)
    }
    private func message(_ error: Error) -> String {
        // Never expose arbitrary Foundation/curl/server errors; they may contain request data.
        (error as? MonitorError)?.errorDescription ?? "操作失败，请检查 Clash 状态"
    }
}
