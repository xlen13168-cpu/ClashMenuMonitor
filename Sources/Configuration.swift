import Foundation
import Darwin

struct AppConfiguration: Codable, Equatable {
    static let legacySocketPath = "/tmp/verge/verge-mihomo.sock"
    var schemaVersion = 1
    var socketPath = "/tmp/verge/verge-mihomo.sock"
    // nil preserves decoding of v0.1.0 settings: default path migrates, custom paths stay manual.
    var discoverSocketPath: Bool?
    var usesRuntimeSocket: Bool { discoverSocketPath ?? (socketPath == Self.legacySocketPath) }
    var credentialYAMLPath = NSHomeDirectory() + "/Library/Application Support/io.github.clash-verge-rev.clash-verge-rev/clash-verge.yaml"
    var ordinaryGroup = ""
    var codexGroup = ""
    var codexRestoreTarget = ""
    var googleGroup = ""
    var probeGroup = ""
    var probeListenerName = ""
    var probePort: Int?
    var excludeHongKong = true
    var excludeHighMultiplier = true
    var excludeResidential = true

    var configured: Bool { !ordinaryGroup.isEmpty }
    var probeConfigured: Bool { !probeGroup.isEmpty && !probeListenerName.isEmpty && probePort != nil }
    var protectedGroups: [String] { [codexGroup, googleGroup].filter { !$0.isEmpty } }

    func validate(requireOrdinary: Bool = true) throws {
        guard schemaVersion == 1 else { throw ConfigurationError.invalid("配置版本不受支持") }
        func plain(_ text: String) -> Bool {
            text.utf8.count <= 1024 && !text.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
        }
        guard socketPath.hasPrefix("/"), socketPath.utf8.count < 104, plain(socketPath),
              credentialYAMLPath.hasPrefix("/"), plain(credentialYAMLPath) else {
            throw ConfigurationError.invalid("请选择本机绝对路径；控制端仅支持 Unix Socket")
        }
        let names = [ordinaryGroup, codexGroup, googleGroup, probeGroup]
        guard names.allSatisfy(plain), plain(codexRestoreTarget), plain(probeListenerName),
              !requireOrdinary || configured else { throw ConfigurationError.invalid("请选择普通代理组") }
        let active = names.filter { !$0.isEmpty }
        guard Set(active).count == active.count else { throw ConfigurationError.invalid("普通、专用和探测组必须各不相同") }
        guard codexRestoreTarget.isEmpty || (!codexGroup.isEmpty && !active.contains(codexRestoreTarget)) else {
            throw ConfigurationError.invalid("Codex 恢复目标必须是其独立子组")
        }
        let anyProbe = !probeGroup.isEmpty || !probeListenerName.isEmpty || probePort != nil
        guard !anyProbe || (probeConfigured && (1024...65535).contains(probePort!)) else {
            throw ConfigurationError.invalid("下载测速需同时填写独立探测组、已有监听名称和 1024–65535 端口")
        }
    }

    func validate(graph: ProxyGraph) throws {
        try validate()
        guard graph.proxies[ordinaryGroup]?.type == "Selector" else { throw ConfigurationError.invalid("普通组必须是可手动选择的 Selector") }
        for group in protectedGroups {
            guard graph.proxies[group]?.all != nil else { throw ConfigurationError.invalid("所选专用组不存在或不是代理组") }
            // A production route depending on the ordinary selector cannot be isolated from ordinary changes.
            guard !graph.references(root: group, target: ordinaryGroup) else {
                throw ConfigurationError.invalid("专用组依赖普通组，无法保证普通切换隔离，请选择独立组")
            }
        }
        if !codexRestoreTarget.isEmpty {
            guard graph.allows(group: codexGroup, node: codexRestoreTarget),
                  graph.proxies[codexRestoreTarget]?.all != nil else {
                throw ConfigurationError.invalid("Codex 恢复目标必须是 Codex Selector 的现有子组")
            }
        }
        if probeConfigured {
            guard graph.proxies[probeGroup]?.type == "Selector" else { throw ConfigurationError.invalid("独立探测组必须是 Selector") }
        }
    }
}

enum ConfigurationError: Error, LocalizedError {
    case invalid(String), privateFile
    var errorDescription: String? {
        switch self {
        case .invalid(let text): return text
        case .privateFile: return "本机配置无法安全读取或保存，请检查文件所有者及权限"
        }
    }
}

enum ConfigurationStore {
    static var directory: URL { URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support/ClashMenuMonitorCommunity") }
    static var file: URL { directory.appendingPathComponent("settings.json") }
    static var secretFile: URL { directory.appendingPathComponent("control.json") }

    static func privateData(_ url: URL, limit: Int = 65536) throws -> Data {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw ConfigurationError.privateFile }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_uid == getuid(), info.st_mode & 0o777 == 0o600,
              info.st_size >= 0, info.st_size <= limit else { throw ConfigurationError.privateFile }
        guard let data = try handle.read(upToCount: limit + 1), data.count <= limit else { throw ConfigurationError.privateFile }
        return data
    }
    static func load(from url: URL = file) throws -> AppConfiguration {
        var info = stat()
        if lstat(url.path, &info) != 0 {
            if errno == ENOENT { return AppConfiguration() }
            throw ConfigurationError.privateFile
        }
        do {
            let value = try JSONDecoder().decode(AppConfiguration.self, from: privateData(url))
            try value.validate()
            return value
        } catch let error as ConfigurationError { throw error }
        catch { throw ConfigurationError.invalid("配置 JSON 无效；请在设置中重新保存") }
    }
    static func save(_ value: AppConfiguration, to url: URL = file) throws {
        try value.validate()
        let folder = url.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: folder.path) {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        var info = stat()
        guard lstat(folder.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
              info.st_uid == getuid(), info.st_mode & 0o777 == 0o700 else { throw ConfigurationError.privateFile }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(value)
        let temp = folder.appendingPathComponent(".settings-\(UUID().uuidString).tmp")
        let fd = open(temp.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw ConfigurationError.privateFile }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? handle.close() }
        do {
            try handle.write(contentsOf: data)
            try handle.synchronize()
            guard rename(temp.path, url.path) == 0 else { throw ConfigurationError.privateFile }
        } catch { throw ConfigurationError.privateFile }
    }
}

extension ProxyGraph {
    func references(root: String, target: String) -> Bool {
        var seen = Set<String>()
        func walk(_ name: String, _ depth: Int) -> Bool {
            if name == target || depth > 32 || seen.count > 2048 { return true }
            if !seen.insert(name).inserted { return false }
            guard let proxy = proxies[name] else { return true }
            return (proxy.all ?? []).contains { walk($0, depth + 1) } || (proxy.now.map { walk($0, depth + 1) } ?? false)
        }
        return walk(root, 0)
    }
}
