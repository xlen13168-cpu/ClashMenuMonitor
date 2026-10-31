import Foundation
import Darwin

enum Credentials {
    static var runtimePath: String { Settings.configuration.credentialYAMLPath }
    static var privatePath: String { ConfigurationStore.secretFile.path }

    static func validate(_ value: String) throws -> String {
        guard !value.isEmpty, value.utf8.count <= 4096,
              !value.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else { throw MonitorError.credential }
        return value
    }
    // Deliberately supports only a scalar top-level secret; rejects ambiguous YAML.
    static func parseYAML(_ text: String, key: String = "secret") throws -> String {
        let prefix = key + ":"
        let matches = text.components(separatedBy: .newlines).filter { $0.hasPrefix(prefix) }
        guard matches.count == 1 else { throw MonitorError.credential }
        var raw = String(matches[0].dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
        if raw.hasPrefix("\"") {
            // JSON quoting is a safe subset of YAML double quoting.
            var escaped = false
            var closing: String.Index?
            for i in raw.indices.dropFirst() {
                if raw[i] == "\"" && !escaped { closing = i; break }
                if raw[i] == "\\" && !escaped { escaped = true } else { escaped = false }
            }
            guard let closing else { throw MonitorError.credential }
            let tail = raw[raw.index(after: closing)...].trimmingCharacters(in: .whitespaces)
            guard tail.isEmpty || tail.hasPrefix("#"), let data = String(raw[...closing]).data(using: .utf8),
                  let value = try? JSONDecoder().decode(String.self, from: data) else { throw MonitorError.credential }
            return try validate(value)
        }
        if raw.hasPrefix("'") {
            var value = ""
            var i = raw.index(after: raw.startIndex)
            while i < raw.endIndex {
                let ch = raw[i]; let next = raw.index(after: i)
                if ch == "'" {
                    if next < raw.endIndex && raw[next] == "'" { value.append("'"); i = raw.index(after: next); continue }
                    let tail = raw[next...].trimmingCharacters(in: .whitespaces)
                    guard tail.isEmpty || tail.hasPrefix("#") else { throw MonitorError.credential }
                    return try validate(value)
                }
                value.append(ch); i = next
            }
            throw MonitorError.credential
        }
        if let comment = raw.range(of: " #") { raw = String(raw[..<comment.lowerBound]) }
        raw = raw.trimmingCharacters(in: .whitespaces)
        guard !raw.isEmpty, !["|", ">", "&", "*", "!", "{", "[", "#"].contains(String(raw.prefix(1))),
              !["null", "~"].contains(raw.lowercased()) else { throw MonitorError.credential }
        return try validate(raw)
    }
    static func load() throws -> String { try load(yamlPath: runtimePath) }
    static func load(yamlPath: String) throws -> String {
        if let data = FileManager.default.contents(atPath: yamlPath), data.count < 16 * 1024 * 1024,
           let text = String(data: data, encoding: .utf8), let secret = try? parseYAML(text) { return secret }
        guard let data = try? ConfigurationStore.privateData(ConfigurationStore.secretFile, limit: 8192),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: String], let secret = object["secret"] else { throw MonitorError.credential }
        return try validate(secret)
    }
}

enum ControllerEndpoint {
    static func resolve(runtimeText: String?, fallback: String = AppConfiguration.legacySocketPath) throws -> String {
        guard let runtimeText,
              runtimeText.components(separatedBy: .newlines).contains(where: { $0.hasPrefix("external-controller-unix:") }) else {
            return fallback
        }
        guard let path = try? Credentials.parseYAML(runtimeText, key: "external-controller-unix"),
              path.hasPrefix("/"), path.utf8.count < 104, !path.contains("://") else {
            throw MonitorError.endpointConfiguration
        }
        return path
    }
    static func load(configuration: AppConfiguration) throws -> String {
        guard configuration.usesRuntimeSocket else { return configuration.socketPath }
        let file = configuration.credentialYAMLPath
        guard FileManager.default.fileExists(atPath: file) else { return configuration.socketPath }
        guard let data = FileManager.default.contents(atPath: file), data.count < 16 * 1024 * 1024,
              let text = String(data: data, encoding: .utf8) else { throw MonitorError.endpointConfiguration }
        return try resolve(runtimeText: text, fallback: configuration.socketPath)
    }
}

struct CurlResult { let body: Data; let status: Int32 }
enum CurlProcess {
    private static let ignoreBrokenPipe: Void = { signal(SIGPIPE, SIG_IGN) }()
    static func quote(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
    static func run(arguments: [String], configuration: String, timeout: TimeInterval) throws -> CurlResult {
        _ = ignoreBrokenPipe
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
        process.arguments = ["--disable", "--config", "-"] + arguments
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { throw MonitorError.transport }
        // Hard fallback in addition to curl connect/max-time; no child can hang refresh forever.
        let watchdog = DispatchWorkItem {
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout + 1, execute: watchdog)
        defer { watchdog.cancel(); try? input.fileHandleForWriting.close(); try? output.fileHandleForReading.close() }
        do {
            try input.fileHandleForWriting.write(contentsOf: Data(configuration.utf8))
            try input.fileHandleForWriting.close()
        } catch { if process.isRunning { process.terminate() }; process.waitUntilExit(); throw MonitorError.transport }
        var body = Data()
        do {
            while let chunk = try output.fileHandleForReading.read(upToCount: 65536), !chunk.isEmpty {
                guard body.count + chunk.count <= 8 * 1024 * 1024 else {
                    if process.isRunning { process.terminate() }; process.waitUntilExit(); throw MonitorError.malformed
                }
                body.append(chunk)
            }
        } catch { if process.isRunning { process.terminate() }; process.waitUntilExit(); throw MonitorError.transport }
        process.waitUntilExit()
        return CurlResult(body: body, status: process.terminationStatus)
    }
}

final class MihomoClient: ProbeAPI {
    let socketProvider: () throws -> String
    let secretProvider: () throws -> String
    let runner: ([String], String, TimeInterval) throws -> CurlResult
    init(socket: String? = nil, socketProvider: @escaping () throws -> String = { try ControllerEndpoint.load(configuration: Settings.configuration) },
         secretProvider: @escaping () throws -> String = Credentials.load,
         runner: @escaping ([String], String, TimeInterval) throws -> CurlResult = { try CurlProcess.run(arguments: $0, configuration: $1, timeout: $2) }) {
        self.socketProvider = socket.map { path in { path } } ?? socketProvider
        self.secretProvider = secretProvider; self.runner = runner
    }
    convenience init(configuration: AppConfiguration) {
        self.init(socketProvider: { try ControllerEndpoint.load(configuration: configuration) },
                  secretProvider: { try Credentials.load(yamlPath: configuration.credentialYAMLPath) })
    }
    static func pathComponent(_ name: String) -> String {
        name.addingPercentEncoding(withAllowedCharacters: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))) ?? ""
    }
    func request(_ path: String, method: String = "GET", payload: Data? = nil, streaming: Bool = false, timeout: Double = 3) throws -> (Data, Int) {
        // Runtime paths can change after a Clash upgrade or restart; resolve on every request.
        let socket = try socketProvider()
        let secret = try Credentials.validate(secretProvider())
        let args = ["--silent", "--show-error", "--noproxy", "*", "--unix-socket", socket,
                    "--connect-timeout", "1", "--max-time", String(timeout), "--max-filesize", "8388608", "--no-buffer",
                    "--request", method, "--write-out", "\n__CMM_HTTP__:%{http_code}", "http://localhost" + path]
        var config = "header = \(CurlProcess.quote("Authorization: Bearer " + secret))\n"
        if let payload, let json = String(data: payload, encoding: .utf8) {
            config += "header = \"Content-Type: application/json\"\ndata = \(CurlProcess.quote(json))\n"
        }
        let result = try runner(args, config, timeout)
        guard let text = String(data: result.body, encoding: .utf8), let marker = text.range(of: "\n__CMM_HTTP__:", options: .backwards),
              let code = Int(text[marker.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)) else { throw MonitorError.transport }
        if code == 401 || code == 403 { throw MonitorError.unauthorized }
        guard result.status == 0 || (streaming && result.status == 28 && code == 200) else { throw MonitorError.transport }
        guard (200..<300).contains(code) else { throw MonitorError.http(code) }
        return (Data(text[..<marker.lowerBound].utf8), code)
    }
    func graph() throws -> ProxyGraph {
        let (data, _) = try request("/proxies")
        guard let envelope = try? JSONDecoder().decode(ProxyEnvelope.self, from: data), !envelope.proxies.isEmpty else { throw MonitorError.malformed }
        return ProxyGraph(proxies: envelope.proxies)
    }
    func proxy(_ name: String) throws -> Proxy {
        let (data, _) = try request("/proxies/" + Self.pathComponent(name))
        guard let value = try? JSONDecoder().decode(Proxy.self, from: data), value.type != nil else { throw MonitorError.malformed }
        return value
    }
    func select(group: String, node: String) throws {
        // Defense in depth: these are the only write destinations accepted by the client.
        guard !group.isEmpty, group == Settings.ordinary || (!Settings.stable.isEmpty && group == Settings.codex && node == Settings.stable) else { throw MonitorError.rejected }
        if group == Settings.ordinary {
            let current = try graph()
            try Settings.configuration.validate(graph: current)
            guard CandidateInventory.eligible(current).contains(node) else { throw MonitorError.missingNode }
        }
        let payload = try JSONSerialization.data(withJSONObject: ["name": node])
        let (_, code) = try request("/proxies/" + Self.pathComponent(group), method: "PUT", payload: payload)
        guard code == 204 else { throw MonitorError.rejected }
    }
    func traffic() throws -> Traffic {
        let (data, _) = try request("/traffic", streaming: true, timeout: 1.2)
        for line in data.split(separator: 10).reversed() {
            if let value = try? JSONDecoder().decode(Traffic.self, from: Data(line)), value.valid { return value }
        }
        throw MonitorError.malformed
    }
    func selectProbe(node: String) throws {
        guard Settings.configuration.probeConfigured else { throw MonitorError.probeUnsafe }
        let group = try proxy(Settings.probe)
        guard group.type == "Selector", group.all?.contains(node) == true else { throw MonitorError.probeUnsafe }
        let data = try JSONSerialization.data(withJSONObject: ["name": node])
        let (_, code) = try request("/proxies/" + Self.pathComponent(Settings.probe), method: "PUT", payload: data)
        guard code == 204 else { throw MonitorError.rejected }
    }
    func delay(node: String) throws -> Int {
        do { return try delay(node: node, testURL: "https://www.gstatic.com/generate_204") }
        catch MonitorError.credential { throw MonitorError.credential }
        catch MonitorError.unauthorized { throw MonitorError.unauthorized }
        catch { return try delay(node: node, testURL: "https://cp.cloudflare.com") }
    }
    func delay(node: String, testURL: String) throws -> Int {
        guard ["https://www.gstatic.com/generate_204", "https://cp.cloudflare.com"].contains(testURL) else { throw MonitorError.rejected }
        let (data, _) = try request("/proxies/" + Self.pathComponent(node) + "/delay?url=" + Self.pathComponent(testURL) + "&timeout=2500", timeout: 3.5)
        struct Result: Decodable { let delay: Int }
        guard let value = try? JSONDecoder().decode(Result.self, from: data), value.delay > 0 else { throw MonitorError.malformed }
        return value.delay
    }
}
