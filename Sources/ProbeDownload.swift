import Foundation

protocol ProbeAPI: ControlAPI {
    func selectProbe(node: String) throws
}

enum ProbeIsolation {
    static func listenerIsSafe(_ yaml: String) -> Bool {
        let config = Settings.configuration
        guard config.probeConfigured, let port = config.probePort else { return false }
        var inside = false
        var entries: [[String: String]] = []
        for line in yaml.components(separatedBy: .newlines) {
            if line == "listeners:" { inside = true; continue }
            guard inside else { continue }
            if !line.isEmpty && !line.hasPrefix(" ") && !line.hasPrefix("-") { break }
            let text = line.trimmingCharacters(in: .whitespaces)
            if text.hasPrefix("- ") { entries.append([:]) }
            guard !entries.isEmpty else { continue }
            let field = text.hasPrefix("- ") ? String(text.dropFirst(2)) : text
            guard let colon = field.firstIndex(of: ":") else { continue }
            let key = String(field[..<colon])
            let value = String(field[field.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if entries[entries.count - 1][key] != nil { return false }
            entries[entries.count - 1][key] = value
        }
        let probe = entries.filter { $0["port"] == String(port) || $0["name"] == config.probeListenerName }
        guard probe.count == 1, let item = probe.first else { return false }
        return item["name"] == config.probeListenerName && item["port"] == String(port) && item["listen"] == "127.0.0.1" && item["type"] == "mixed" && item["proxy"] == Settings.probe && item["users"] == "[]"
    }
    static func graphIsSafe(_ graph: ProxyGraph) -> Bool {
        guard Settings.configuration.probeConfigured else { return false }
        func referencesProbe(_ node: String, seen: inout Set<String>, depth: Int = 0) -> Bool {
            if depth > 32 || seen.count > 2048 { return true }
            if node == Settings.probe { return true }
            if !seen.insert(node).inserted { return false }
            guard let item = graph.proxies[node] else { return true }
            return (item.all ?? []).contains { referencesProbe($0, seen: &seen, depth: depth + 1) }
                || (item.now.map { referencesProbe($0, seen: &seen, depth: depth + 1) } ?? false)
        }
        return graph.proxies.keys.filter { $0 != Settings.probe && graph.proxies[$0]?.all != nil }.allSatisfy { name in
            var seen = Set<String>()
            return !referencesProbe(name, seen: &seen)
        }
    }
}

final class ProbeDownloader: CandidateDownloading {
    private let api: ProbeAPI
    private let runtime: () throws -> String
    private let transfer: () throws -> Double
    init(api: ProbeAPI, runtime: @escaping () throws -> String = { try String(contentsOfFile: Credentials.runtimePath, encoding: .utf8) },
         transfer: @escaping () throws -> Double = ProbeDownloader.download) {
        self.api = api; self.runtime = runtime; self.transfer = transfer
    }
    static func download() throws -> Double {
        guard let port = Settings.configuration.probePort, Settings.configuration.probeConfigured else { throw MonitorError.probeUnsafe }
        let result = try CurlProcess.run(arguments: ["--silent", "--show-error", "--proxy", "http://127.0.0.1:\(port)", "--noproxy", "",
            "--proto", "=https", "--connect-timeout", "2", "--max-time", "6", "--max-filesize", "1048576", "--output", "/dev/null",
            "--write-out", "%{http_code},%{size_download},%{speed_download}", "https://speed.cloudflare.com/__down?bytes=1048576"], configuration: "", timeout: 6)
        let parts = String(data: result.body, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ",") ?? []
        guard result.status == 0, parts.count == 3, parts[0] == "200", Double(parts[1]) == 1_048_576,
              let speed = Double(parts[2]), speed.isFinite, speed > 0 else { throw MonitorError.transport }
        return speed
    }
    func measure(node: String, authorized: () -> Bool) throws -> Double {
        guard authorized() else { throw MonitorError.cancelled }
        guard ProbeIsolation.listenerIsSafe(try runtime()) else { throw MonitorError.probeUnsafe }
        let before = try api.graph()
        guard CandidateInventory.eligible(before).contains(node), ProbeIsolation.graphIsSafe(before),
              before.allows(group: Settings.probe, node: node), let original = before.proxies[Settings.probe]?.now,
              before.allows(group: Settings.probe, node: original) else { throw MonitorError.probeUnsafe }
        let protected = [Settings.ordinary, Settings.codex, Settings.google].filter { !$0.isEmpty && before.proxies[$0]?.type == "Selector" }
        guard protected.allSatisfy({ before.proxies[$0]?.now != nil }) else { throw MonitorError.probeUnsafe }
        var result: Result<Double, Error>
        do {
            guard authorized() else { throw MonitorError.cancelled }
            if original != node { try api.selectProbe(node: node) }
            guard try api.proxy(Settings.probe).now == node, authorized() else { throw MonitorError.cancelled }
            let speed = try transfer()
            guard try api.proxy(Settings.probe).now == node else { throw MonitorError.probeUnsafe }
            result = .success(speed)
        } catch { result = .failure(error) }
        // Restore even after timeout/cancellation, but never overwrite a third party's different choice.
        do {
            let current = try api.proxy(Settings.probe).now
            if current == node && original != node { try api.selectProbe(node: original) }
            else if current != original { throw MonitorError.probeRestore }
            let after = try api.graph()
            guard after.proxies[Settings.probe]?.now == original,
                  protected.allSatisfy({ after.proxies[$0]?.now == before.proxies[$0]?.now }) else { throw MonitorError.probeRestore }
        } catch { throw MonitorError.probeRestore }
        return try result.get()
    }
}
