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
            print("PASS real curl Unix-socket PUT, HTTP 204, graph ACK and restoration against synthetic server")
        } catch { print("FAIL synthetic socket switch (details redacted)"); exit(1) }
    }
}
