import Foundation

// UI can revoke permission immediately while the serial worker is awaiting a request.
final class AutomaticIntent {
    private let lock = NSLock()
    private var enabled = false
    private var revision = 0
    func set(_ value: Bool) { lock.lock(); enabled = value; revision += 1; lock.unlock() }
    func read() -> (enabled: Bool, revision: Int) { lock.lock(); defer { lock.unlock() }; return (enabled, revision) }
    func allows(_ version: Int) -> Bool { let state = read(); return state.enabled && state.revision == version }
}

struct CandidateMetric {
    var delay: Int?
    var testedAt: Date?
    var failures = 0
    var successes = 0
    var download: Double?
    var downloadAt: Date?
    var downloadAttempt: Date?
    var downloadFailed = false
    func healthy(_ now: Date) -> Bool {
        guard let delay, delay > 0, delay <= Settings.redLimit, let testedAt else { return false }
        return now.timeIntervalSince(testedAt) <= Settings.candidateFreshness
    }
    func freshDownload(_ now: Date) -> Double? {
        guard let download, download > 0, download.isFinite, let downloadAt,
              now.timeIntervalSince(downloadAt) <= Settings.downloadFreshness else { return nil }
        return download
    }
    func label(now: Date) -> String {
        guard let testedAt else { return "待测速 · 下载未测" }
        if now.timeIntervalSince(testedAt) > Settings.candidateFreshness { return "数据陈旧 · 待复测" }
        let latency = delay.map { "\($0) ms" } ?? "探测未通过"
        let speed = freshDownload(now).map { "↓" + Display.rate($0) } ?? (downloadFailed ? "下载失败" : "下载未测")
        return latency + " · " + speed
    }
}

struct CandidateRanking {
    let best: String?
    let usesDownload: Bool
    let scores: [String: Double]
    static func make(available: [String], metrics: [String: CandidateMetric], now: Date) -> Self {
        let healthy = available.filter { metrics[$0]?.healthy(now) == true }
        // Unknown throughput never becomes zero, and mixed measurements are not compared as equal coverage.
        let useDownload = !healthy.isEmpty && healthy.allSatisfy { metrics[$0]?.freshDownload(now) != nil }
        var scores: [String: Double] = [:]
        for name in healthy {
            let metric = metrics[name]!
            var score = Double(metric.delay!)
            if useDownload, let speed = metric.freshDownload(now) { score += 1_048_576 / speed * 1000 }
            scores[name] = score
        }
        let best = healthy.min { left, right in
            if scores[left] == scores[right] { return available.firstIndex(of: left)! < available.firstIndex(of: right)! }
            return scores[left]! < scores[right]!
        }
        return .init(best: best, usesDownload: useDownload, scores: scores)
    }
}

struct AutomaticPolicy {
    private var winner: String?
    private var wins = 0
    private var lastRound = Date.distantPast
    private var lastSwitch = Date.distantPast
    mutating func reset() { winner = nil; wins = 0; lastRound = .distantPast }
    mutating func switched(at now: Date) { lastSwitch = now; winner = nil; wins = 0 }
    mutating func decision(available: [String], current: String?, metrics: [String: CandidateMetric], now: Date) -> String? {
        guard !available.isEmpty,
              available.allSatisfy({ name in
                  guard let time = metrics[name]?.testedAt else { return false }
                  return time > lastRound && now.timeIntervalSince(time) <= Settings.candidateFreshness
              }) else { return nil }
        lastRound = now
        let ranking = CandidateRanking.make(available: available, metrics: metrics, now: now)
        guard let best = ranking.best, best != current else { winner = nil; wins = 0; return nil }
        if let current, let oldScore = ranking.scores[current], let newScore = ranking.scores[best] {
            guard oldScore - newScore >= 150 && newScore <= oldScore * 0.75 else { winner = nil; wins = 0; return nil }
        }
        if winner == best { wins += 1 } else { winner = best; wins = 1 }
        guard wins >= 2, now.timeIntervalSince(lastSwitch) >= Settings.autoCooldown else { return nil }
        return best
    }
}

protocol CandidateDownloading {
    func measure(node: String, authorized: () -> Bool) throws -> Double
}

final class CandidateMonitor {
    private(set) var activeNames: [String] = []
    private(set) var metrics: [String: CandidateMetric] = [:]
    private(set) var recommendation: String?
    private(set) var note = "正在逐个检测候选节点"
    var downloadsEnabled = false
    let intent: AutomaticIntent
    private let downloader: CandidateDownloading?
    private var lastProbe = Date.distantPast
    private var policy = AutomaticPolicy()
    private var lastRevision = -1
    private var expectedOrdinary: String?
    private var poolChangedAt = Date.distantPast
    private var downloadAttempts: [Date] = []
    init(intent: AutomaticIntent, downloader: CandidateDownloading?) { self.intent = intent; self.downloader = downloader }

    func tick(api: ControlAPI, graph: ProxyGraph, traffic: Traffic?, now: Date, mayProbe: Bool) -> SwitchReceipt? {
        var state = intent.read()
        if state.revision != lastRevision {
            policy.reset(); lastRevision = state.revision
            expectedOrdinary = graph.proxies[Settings.ordinary]?.now
            note = state.enabled ? "自动选择：等待连续两轮稳定结果" : "手动模式 · 逐个检测候选节点"
        }
        if state.enabled, let expectedOrdinary, graph.proxies[Settings.ordinary]?.now != expectedOrdinary {
            intent.set(false); state = intent.read(); note = "检测到外部手动选择，已退出自动"
        }
        let inventory = CandidateInventory.eligible(graph)
        metrics = metrics.filter { inventory.contains($0.key) }
        let retained = activeNames.filter { inventory.contains($0) }
        let shouldRotate = retained != activeNames || activeNames.isEmpty || now.timeIntervalSince(poolChangedAt) >= Settings.candidateRotation
            || activeNames.contains { (metrics[$0]?.failures ?? 0) >= 2 }
        if shouldRotate {
            let old = activeNames
            let ranking = CandidateRanking.make(available: inventory, metrics: metrics, now: now)
            var chosen: [String] = []
            if let current = graph.proxies[Settings.ordinary]?.now, inventory.contains(current), (metrics[current]?.failures ?? 0) < 2 { chosen.append(current) }
            let healthy = ranking.scores.keys.sorted { ranking.scores[$0]! < ranking.scores[$1]! }
            for name in healthy.prefix(3) where !chosen.contains(name) { chosen.append(name) }
            let others = inventory.filter { !chosen.contains($0) }.sorted {
                let a = metrics[$0]?.testedAt ?? .distantPast, b = metrics[$1]?.testedAt ?? .distantPast
                return a == b ? inventory.firstIndex(of: $0)! < inventory.firstIndex(of: $1)! : a < b
            }
            chosen.append(contentsOf: others.prefix(max(0, Settings.activeCandidateLimit - chosen.count)))
            activeNames = chosen
            if Set(old) != Set(activeNames) { policy.reset(); poolChangedAt = now }
            else if now.timeIntervalSince(poolChangedAt) >= Settings.candidateRotation { poolChangedAt = now }
        }
        let available = activeNames
        recommendation = CandidateRanking.make(available: available, metrics: metrics, now: now).best
        guard let traffic, !traffic.busy else { note = "线路繁忙或流量未知，暂停候选测速与自动切换"; return nil }
        if mayProbe && now.timeIntervalSince(lastProbe) >= Settings.candidateInterval,
           let node = available.min(by: { (metrics[$0]?.testedAt ?? .distantPast) < (metrics[$1]?.testedAt ?? .distantPast) }) {
            lastProbe = now
            var metric = metrics[node] ?? CandidateMetric()
            do { metric.delay = try api.delay(node: node); metric.successes += 1; metric.failures = 0 }
            catch { metric.delay = nil; metric.failures += 1; metric.successes = 0 }
            metric.testedAt = now
            downloadAttempts.removeAll { now.timeIntervalSince($0) >= Settings.downloadInterval }
            if downloadsEnabled, downloadAttempts.count < 5, let downloader, metric.delay != nil,
               now.timeIntervalSince(metric.downloadAttempt ?? .distantPast) >= Settings.downloadInterval {
                metric.downloadAttempt = now
                downloadAttempts.append(now)
                let permitted = { !state.enabled || self.intent.allows(state.revision) }
                do {
                    metric.download = try downloader.measure(node: node, authorized: permitted)
                    metric.downloadAt = now; metric.downloadFailed = false
                } catch {
                    metric.download = nil; metric.downloadAt = nil; metric.downloadFailed = true
                    if let failure = error as? MonitorError {
                        switch failure {
                        case .probeUnsafe, .probeRestore:
                            downloadsEnabled = false; intent.set(false); note = failure.errorDescription!
                        default: break
                        }
                    }
                }
            }
            metrics[node] = metric
        }
        let ranking = CandidateRanking.make(available: available, metrics: metrics, now: now)
        recommendation = ranking.best
        if !note.contains("停止") && !note.contains("退出") && !note.contains("隔离") {
            let basis = ranking.usesDownload ? "延迟 + 下载采样" : "延迟（下载未齐）"
            note = ranking.best == nil ? "暂无可用推荐，等待成功测速" : (state.enabled ? "自动：两轮明显改善才切换 · " : "推荐依据：") + basis
        }
        guard state.enabled, intent.allows(state.revision),
              let target = policy.decision(available: available, current: graph.proxies[Settings.ordinary]?.now, metrics: metrics, now: now) else { return nil }
        do {
            let receipt = try Switching.perform(.ordinary(target), api: api, beforeWrite: {
                guard self.intent.allows(state.revision) else { throw MonitorError.cancelled }
                // Do not override a manual selection made by another client during these probes.
                guard try api.proxy(Settings.ordinary).now == self.expectedOrdinary else { throw MonitorError.cancelled }
                guard self.intent.allows(state.revision) else { throw MonitorError.cancelled }
            })
            expectedOrdinary = target; policy.switched(at: now)
            note = "自动选择已确认：" + Display.shortName(receipt.actual)
            return receipt
        } catch {
            intent.set(false)
            note = "自动切换未确认，已退出自动；请刷新核对"
            return nil
        }
    }
}
