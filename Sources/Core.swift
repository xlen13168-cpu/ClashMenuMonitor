import Foundation

enum Settings {
    // Changed only on the main thread while the serial engine is idle.
    static var configuration = AppConfiguration()
    static var socket: String { configuration.socketPath }
    static var ordinary: String { configuration.ordinaryGroup }
    static var codex: String { configuration.codexGroup }
    static var stable: String { configuration.codexRestoreTarget }
    static var google: String { configuration.googleGroup }
    static var probe: String { configuration.probeGroup }
    static let candidateInterval: TimeInterval = 15
    static let candidateFreshness: TimeInterval = 180
    static let activeCandidateLimit = 6
    static let candidateRotation: TimeInterval = 300
    static let downloadInterval: TimeInterval = 600
    static let downloadFreshness: TimeInterval = 900
    static let autoCooldown: TimeInterval = 180
    static let trafficInterval: TimeInterval = 2.5
    static let menuBarInterval: TimeInterval = 60
    static let proxiesInterval: TimeInterval = 7.5
    static let probeInterval: TimeInterval = 45
    static let staleInterval: TimeInterval = 100
    static let greenLimit = 800
    static let redLimit = 1500
    static let jitterLimit = 400
    static let busyBytes: Double = 2 * 1024 * 1024
    static let debounceCount = 2
}

enum MonitorError: Error, LocalizedError {
    case credential, privatePermissions, endpointConfiguration, transport, unauthorized, http(Int), malformed, missingNode, unresolved, rejected, isolation, uncertain, cancelled, probeUnsafe, probeRestore
    var errorDescription: String? {
        switch self {
        case .credential: return "无法安全读取控制密钥，请检查本机配置"
        case .privatePermissions: return "私有配置必须由当前用户持有，且权限为 600"
        case .endpointConfiguration: return "运行 YAML 的 Unix 控制路径无效，请检查配置或在设置中使用手动路径"
        case .transport: return "Clash 未运行、控制套接字不可用或请求超时"
        case .unauthorized: return "控制接口拒绝鉴权，请检查本机密钥"
        case .http(let code): return "控制接口返回 HTTP \(code)"
        case .malformed: return "控制接口数据缺失或格式异常"
        case .missingNode: return "节点不可用，或不属于此代理组"
        case .unresolved: return "代理组无法解析到单一实际节点"
        case .rejected: return "切换未获 ACK 确认"
        case .isolation: return "普通组已确认切换，但专用组选择同时变化，请检查 Clash"
        case .uncertain: return "切换结果不确定，请刷新核对；未自动重试"
        case .cancelled: return "已取消自动操作"
        case .probeUnsafe: return "独立测速通道未通过隔离检查，已停止下载测速"
        case .probeRestore: return "独立探测组恢复未确认，请在 Clash 核对；自动模式已停止"
        }
    }
}

enum Display {
    struct RateParts: Equatable { let number: String; let unit: String }
    // Four numeral cells plus a separate unit cell, even at unit boundaries.
    static func fixedRate(_ value: Double?) -> RateParts {
        guard let value, value.isFinite, value >= 0 else { return .init(number: "—", unit: "") }
        let units = ["B", "K", "M", "G", "T"]
        var scaled = value
        var index = 0
        while scaled.rounded() >= 1000 && index < units.count - 1 { scaled /= 1024; index += 1 }
        if scaled >= 1000 { return .init(number: "999+", unit: "T") }
        let number = index >= 2 && scaled < 99.95 ? String(format: "%.1f", scaled) : String(format: "%.0f", scaled)
        return .init(number: number, unit: units[index])
    }
    // Treat remote names as untrusted text; never display URLs, IPs or control characters.
    static func safe(_ value: String) -> String {
        var result = value
        for pattern in [#"(?i)(https?|ss|ssr|vmess|vless|trojan)://\S+"#, #"\b(?:\d{1,3}\.){3}\d{1,3}\b"#, #"(?i)(?:[0-9a-f]{0,4}:){2,}[0-9a-f:.%]+"#] {
            result = result.replacingOccurrences(of: pattern, with: "[已隐藏]", options: .regularExpression)
        }
        result = String(result.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) && !CharacterSet(charactersIn: "\u{202A}\u{202B}\u{202C}\u{202D}\u{202E}\u{2066}\u{2067}\u{2068}\u{2069}").contains($0) })
        return String(result.prefix(90))
    }
    static func shortName(_ value: String, limit: Int = 10) -> String {
        var result = safe(value)
        for prefix in ["直连-", "lite-", "pro-"] where result.hasPrefix(prefix) { result.removeFirst(prefix.count) }
        return result.count > limit ? String(result.prefix(max(0, limit - 1))) + "…" : result
    }
    static func rate(_ value: Double?, compact: Bool = false) -> String {
        guard let value, value.isFinite, value >= 0 else { return "—" }
        if value < 1024 { return "\(Int(value))" + (compact ? "B" : " B/s") }
        if value < 1024 * 1024 { return String(format: "%.0f", value / 1024) + (compact ? "K" : " KB/s") }
        return String(format: "%.1f", value / (1024 * 1024)) + (compact ? "M" : " MB/s")
    }
}

struct Proxy: Decodable {
    var type: String?
    var now: String?
    var all: [String]?
    var alive: Bool?
}
struct ProxyEnvelope: Decodable { let proxies: [String: Proxy] }
struct Traffic: Decodable {
    let up: Double
    let down: Double
    var valid: Bool { up.isFinite && down.isFinite && up >= 0 && down >= 0 }
    var busy: Bool { up + down >= Settings.busyBytes }
}

// A display-only sampler. The monitoring/health cadence remains independent.
// Call once per completed refresh with a monotonic clock, never once per redraw.
struct MenuBarTraffic {
    private(set) var displayed: Traffic?
    private var startedAt: TimeInterval?
    private var upMean: Double = 0
    private var downMean: Double = 0
    private var count = 0
    mutating func record(_ traffic: Traffic?, at time: TimeInterval) {
        if startedAt == nil {
            startedAt = time
            if let traffic, traffic.valid { displayed = traffic }
        }
        if let traffic, traffic.valid {
            count += 1
            upMean += (traffic.up - upMean) / Double(count)
            downMean += (traffic.down - downMean) / Double(count)
        }
        guard let start = startedAt, time - start >= Settings.menuBarInterval else { return }
        displayed = count > 0 ? Traffic(up: upMean, down: downMean) : nil
        startedAt = time; upMean = 0; downMean = 0; count = 0
    }
}
struct ProxyGraph {
    var proxies: [String: Proxy]
    func resolve(_ group: String) throws -> String {
        var current = group
        var seen = Set<String>()
        for _ in 0..<32 {
            guard seen.insert(current).inserted, let proxy = proxies[current] else { throw MonitorError.unresolved }
            if let next = proxy.now, !next.isEmpty { current = next; continue }
            guard proxy.all == nil, let type = proxy.type, !["Selector", "URLTest", "Fallback", "LoadBalance", "Relay"].contains(type) else { throw MonitorError.unresolved }
            return current
        }
        throw MonitorError.unresolved
    }
    func allows(group: String, node: String) -> Bool {
        proxies[group]?.type == "Selector" && proxies[group]?.all?.contains(node) == true && proxies[node] != nil
    }
}

enum CandidateInventory {
    static func excluded(_ name: String) -> Bool {
        let lower = name.lowercased()
        if ["剩余流量", "套餐到期", "订阅", "重置"].contains(where: lower.contains) { return true }
        if Settings.configuration.excludeResidential && ["家庭", "家宽", "住宅", "residential"].contains(where: lower.contains) { return true }
        if Settings.configuration.excludeHongKong {
            if ["香港", "🇭🇰", "hong kong", "hongkong"].contains(where: lower.contains) { return true }
            if lower.range(of: #"(?:^|[^a-z])hk(?:\d|[^a-z]|$)"#, options: .regularExpression) != nil { return true }
        }
        guard Settings.configuration.excludeHighMultiplier else { return false }
        if lower.contains("高倍率") { return true }
        for pattern in [#"(\d+(?:\.\d+)?)\s*(?:x|×|倍)"#, #"(?:x|×)\s*(\d+(?:\.\d+)?)"#] {
            let regex = try! NSRegularExpression(pattern: pattern)
            let ns = lower as NSString
            for match in regex.matches(in: lower, range: NSRange(location: 0, length: ns.length)) {
                if let multiplier = Double(ns.substring(with: match.range(at: 1))), multiplier > 1 { return true }
            }
        }
        return false
    }
    static func eligible(_ graph: ProxyGraph) -> [String] {
        guard graph.proxies[Settings.ordinary]?.type == "Selector" else { return [] }
        var seen = Set<String>()
        let members = (graph.proxies[Settings.ordinary]?.all ?? []).filter { name in
            guard seen.insert(name).inserted, !excluded(name), let item = graph.proxies[name], let type = item.type,
                  item.all == nil, item.now == nil else { return false }
            return !["direct", "reject", "rejectdrop", "pass", "compatible", "dns", "selector", "urltest", "fallback", "loadbalance", "relay"].contains(type.lowercased())
        }
        return members.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}

enum Health: Int { case green, yellow, red }
struct HealthReading {
    let color: Health
    let reason: String
    static func evaluate(controlOK: Bool, delay: Int?, age: TimeInterval?, failed: Bool, busy: Bool, jitter: Int?) -> Self {
        if !controlOK { return .init(color: .red, reason: "控制接口不可用") }
        if failed { return .init(color: .red, reason: "当前节点探测超时或失败") }
        if let delay, delay > Settings.redLimit { return .init(color: .red, reason: "节点延迟超过 \(Settings.redLimit) ms") }
        if busy { return .init(color: .yellow, reason: "线路繁忙，已暂停主动测速") }
        guard let delay, let age, age <= Settings.staleInterval else { return .init(color: .yellow, reason: "等待测速或测速数据已陈旧") }
        if delay > Settings.greenLimit { return .init(color: .yellow, reason: "节点延迟偏高") }
        if let jitter, jitter > Settings.jitterLimit { return .init(color: .yellow, reason: "最近两次测速抖动明显") }
        return .init(color: .green, reason: "控制接口正常，节点延迟健康")
    }
}
struct Debouncer {
    private(set) var current: Health = .yellow
    private var candidate: Health?
    private var count = 0
    mutating func observe(_ value: Health) -> Health {
        if value == current { candidate = nil; count = 0; return current }
        if candidate == value { count += 1 } else { candidate = value; count = 1 }
        if count >= Settings.debounceCount { current = value; candidate = nil; count = 0 }
        return current
    }
}

// Called on main/UI entry and cleared only after the serial worker completes.
final class WorkGate {
    private let lock = NSLock()
    private var active = false
    func enter() -> Bool { lock.lock(); defer { lock.unlock() }; if active { return false }; active = true; return true }
    func leave() { lock.lock(); active = false; lock.unlock() }
}

struct Schedule {
    var lastProxies = Date.distantPast
    var lastProbe = Date.distantPast
    func proxiesDue(_ now: Date, force: Bool) -> Bool { force || now.timeIntervalSince(lastProxies) >= Settings.proxiesInterval }
    func probeDue(_ now: Date, traffic: Traffic?) -> Bool {
        guard let traffic, !traffic.busy else { return false }
        return now.timeIntervalSince(lastProbe) >= Settings.probeInterval
    }
}

protocol ControlAPI {
    func graph() throws -> ProxyGraph
    func proxy(_ name: String) throws -> Proxy
    func select(group: String, node: String) throws
    func traffic() throws -> Traffic
    func delay(node: String) throws -> Int
}
enum SwitchAction {
    case ordinary(String), restoreCodex
    var target: (group: String, node: String) {
        switch self {
        case .ordinary(let node): return (Settings.ordinary, node)
        case .restoreCodex: return (Settings.codex, Settings.stable)
        }
    }
}
struct SwitchReceipt {
    let graph: ProxyGraph
    let actual: String
}
enum Switching {
    static func perform(_ action: SwitchAction, api: ControlAPI, beforeWrite: () throws -> Void = {}) throws -> SwitchReceipt {
        let target = action.target
        let before = try api.graph()
        try Settings.configuration.validate(graph: before)
        if case .ordinary(let node) = action, !CandidateInventory.eligible(before).contains(node) { throw MonitorError.missingNode }
        guard before.allows(group: target.group, node: target.node) else { throw MonitorError.missingNode }
        let protected = (target.group == Settings.ordinary ? [Settings.codex, Settings.google] : [Settings.ordinary, Settings.google]).filter { !$0.isEmpty }
            .filter { before.proxies[$0]?.type == "Selector" }
        guard protected.allSatisfy({ before.proxies[$0]?.now != nil }) else { throw MonitorError.unresolved }
        // Never retry writes: a timeout can mean that the server already applied the request.
        try beforeWrite()
        do { try api.select(group: target.group, node: target.node) } catch { throw MonitorError.uncertain }
        let selected: Proxy
        let after: ProxyGraph
        do { selected = try api.proxy(target.group); after = try api.graph() } catch { throw MonitorError.uncertain }
        guard selected.now == target.node, after.proxies[target.group]?.now == target.node else { throw MonitorError.rejected }
        guard protected.allSatisfy({ before.proxies[$0]?.now == after.proxies[$0]?.now }) else { throw MonitorError.isolation }
        return SwitchReceipt(graph: after, actual: try after.resolve(target.group))
    }
}
