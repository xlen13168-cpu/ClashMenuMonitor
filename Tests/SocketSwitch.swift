import Foundation

@main struct SocketSwitchTest {
    static func main() {
        do {
            Settings.configuration = try ConfigurationStore.load(from: URL(fileURLWithPath: CommandLine.arguments[1]))
            let api = MihomoClient()
            let original = try api.proxy(Settings.ordinary).now!
            let receipt = try Switching.perform(.ordinary("Sample-B"), api: api)
            guard receipt.actual == "Sample-B" else { exit(1) }
            let restored = try Switching.perform(.ordinary(original), api: api)
            guard restored.actual == "Sample-A" else { exit(1) }
            if CommandLine.arguments.count == 3 {
                let yaml = Settings.configuration.credentialYAMLPath
                let replacement = CommandLine.arguments[2]
                guard yaml.hasPrefix("/tmp/cmm-socket-"), replacement.hasPrefix("/tmp/cmm-socket-") else { exit(1) }
                let originalYAML = try String(contentsOfFile: yaml, encoding: .utf8)
                let oldPath = try ControllerEndpoint.load(configuration: Settings.configuration)
                try originalYAML.replacingOccurrences(of: oldPath, with: replacement).write(toFile: yaml, atomically: false, encoding: .utf8)
                defer { try? originalYAML.write(toFile: yaml, atomically: false, encoding: .utf8) }
                let traffic = try api.traffic()
                guard traffic.down == 8192 else { exit(1) }
            }
            print("PASS real curl Unix-socket PUT, HTTP 204, graph ACK and restoration against synthetic server")
        } catch { print("FAIL synthetic socket switch (details redacted)"); exit(1) }
    }
}
