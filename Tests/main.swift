import Foundation
import Darwin

let testNodes = (1...5).map { String(format: "Test-Node%02d", $0) }
func fixtureConfig() -> AppConfiguration {
    var c = AppConfiguration()
    c.ordinaryGroup = "Manual"; c.codexGroup = "Work"; c.codexRestoreTarget = "Work-auto"; c.googleGroup = "Search"
    c.probeGroup = "Probe"; c.probeListenerName = "sample-probe"; c.probePort = 17894
    return c
}
Settings.configuration = fixtureConfig()
var passed = 0
var failed = 0
func test(_ name: String, _ body: () throws -> Bool) {
    do {
        if try body() { passed += 1; print("PASS \(name)") }
        else { failed += 1; print("FAIL \(name)") }
    } catch { failed += 1; print("FAIL \(name) (redacted error)") }
}
func rejects(_ body: () throws -> Void) -> Bool { do { try body(); return false } catch { return true } }
func fixture() -> ProxyGraph {
    var proxies: [String: Proxy] = [:]
    for name in testNodes { proxies[name] = Proxy(type: "Shadowsocks") }
    proxies[Settings.ordinary] = Proxy(type: "Selector", now: testNodes[0], all: testNodes)
    proxies[Settings.codex] = Proxy(type: "Selector", now: Settings.stable, all: [Settings.stable, testNodes[1]])
    proxies[Settings.stable] = Proxy(type: "URLTest", now: testNodes[1], all: [testNodes[1]])
    proxies[Settings.google] = Proxy(type: "Selector", now: "Google-auto", all: ["Google-auto"])
    proxies["Google-auto"] = Proxy(type: "Fallback", now: testNodes[2], all: [testNodes[2]])
    proxies[Settings.probe] = Proxy(type: "Selector", now: testNodes[0], all: testNodes)
    return ProxyGraph(proxies: proxies)
}
final class FakeAPI: ProbeAPI {
    var value = fixture()
    var writes: [(String, String)] = []
    var events: [String] = []
    var offline = false
    var refuseACK = false
    var mutateProtected = false
    var writeTimeout = false
    var failProbe = false
    var probeCount = 0
    var nodeDelays: [String: Int] = [:]
    var onProxyRead: (() -> Void)?
    var probeRestoreFails = false
    var rate = Traffic(up: 1024, down: 4096)
    func graph() throws -> ProxyGraph { events.append("graph"); if offline { throw MonitorError.transport }; return value }
    func proxy(_ name: String) throws -> Proxy { events.append("proxy"); onProxyRead?(); return value.proxies[name]! }
    func selectProbe(node: String) throws {
        if probeRestoreFails && node == testNodes[0] { throw MonitorError.transport }
        try select(group: Settings.probe, node: node)
    }
    func select(group: String, node: String) throws {
        events.append("put"); writes.append((group, node))
        if !refuseACK { value.proxies[group]?.now = node }
        if mutateProtected { value.proxies[Settings.codex]?.now = testNodes[1] }
        if writeTimeout { throw MonitorError.transport }
    }
    func traffic() throws -> Traffic { events.append("traffic"); if offline { throw MonitorError.transport }; return rate }
    func delay(node: String) throws -> Int { events.append("delay"); probeCount += 1; if failProbe { throw MonitorError.transport }; return nodeDelays[node] ?? 120 }
}
func response(_ body: String, code: Int = 200, exit: Int32 = 0) -> CurlResult {
    CurlResult(body: Data((body + "\n__CMM_HTTP__:\(code)").utf8), status: exit)
}
let syntheticToken = "unit-fixture-\(UUID().uuidString)"
func client(_ result: CurlResult) -> MihomoClient {
    MihomoClient(socket: "/tmp/cmm-unit-fixture.sock", secretProvider: { syntheticToken }, runner: { _, _, _ in result })
}

test("rate B/s") { Display.rate(128) == "128 B/s" }
test("rate KB/s") { Display.rate(131072) == "128 KB/s" }
test("rate MB/s") { Display.rate(1572864) == "1.5 MB/s" }
test("missing rate stays unknown") { Display.rate(nil) == "—" && Display.rate(-1) == "—" && Display.rate(.infinity) == "—" }
test("compact rate") { Display.rate(32768, compact: true) == "32K" }
test("short node prefix") { Display.shortName("直连-美国05") == "美国05" }
test("long Unicode name bounded") { Display.shortName(String(repeating: "家庭👨‍👩‍👧‍👦", count: 10)).count <= 10 }
test("sensitive URL and IP redaction") { let s = Display.safe("https://example.invalid/sub?token=x 203.0.113.91 2001:db8::1"); return !s.contains("example") && !s.contains("203.0") && !s.contains("db8") }
test("control characters removed") { Display.safe("a\nb\u{202E}c") == "abc" }
test("recursive ordinary Codex Google leaves") { let g = fixture(); return try g.resolve(Settings.ordinary) == testNodes[0] && g.resolve(Settings.codex) == testNodes[1] && g.resolve(Settings.google) == testNodes[2] }
test("cycle rejected") { var g = fixture(); g.proxies[Settings.stable]?.now = Settings.codex; return rejects { _ = try g.resolve(Settings.codex) } }
test("missing child rejected") { var g = fixture(); g.proxies[Settings.ordinary]?.now = "missing"; return rejects { _ = try g.resolve(Settings.ordinary) } }
test("load balance not invented as node") { let g = ProxyGraph(proxies: ["g": Proxy(type: "LoadBalance", all: ["a"])]); return rejects { _ = try g.resolve("g") } }
test("malformed node rejected") { rejects { _ = try ProxyGraph(proxies: ["a": Proxy()]).resolve("a") } }
test("removed favorite unavailable") { var g = fixture(); g.proxies.removeValue(forKey: testNodes[0]); return !g.allows(group: Settings.ordinary, node: testNodes[0]) }
func health(_ delay: Int?, age: Double? = 0, fail: Bool = false, busy: Bool = false, jitter: Int? = nil) -> Health {
    HealthReading.evaluate(controlOK: true, delay: delay, age: age, failed: fail, busy: busy, jitter: jitter).color
}
test("green inclusive 800") { health(800) == .green }
test("yellow 801 and 1500") { health(801) == .yellow && health(1500) == .yellow }
test("red 1501 and timeout") { health(1501) == .red && health(nil, fail: true) == .red }
test("stale and missing yellow") { health(120, age: 101) == .yellow && health(nil) == .yellow }
test("busy and jitter yellow") { health(120, busy: true) == .yellow && health(120, jitter: 401) == .yellow }
test("two recoveries then two failures") { var d = Debouncer(); return d.observe(.green) == .yellow && d.observe(.green) == .green && d.observe(.red) == .green && d.observe(.red) == .red && d.observe(.green) == .red && d.observe(.green) == .green }
test("interleaved observations reset streak") { var d = Debouncer(); _ = d.observe(.green); _ = d.observe(.yellow); return d.observe(.green) == .yellow }
test("ordinary switch ACK and isolation") {
    let api = FakeAPI(); let before = api.value
    let receipt = try Switching.perform(.ordinary(testNodes[1]), api: api)
    return receipt.actual == testNodes[1] && api.writes.count == 1 && api.writes[0].0 == Settings.ordinary && api.value.proxies[Settings.codex]?.now == before.proxies[Settings.codex]?.now && api.value.proxies[Settings.google]?.now == before.proxies[Settings.google]?.now && api.events == ["graph", "put", "proxy", "graph"]
}
test("ACK mismatch rejected") { let api = FakeAPI(); api.refuseACK = true; return rejects { _ = try Switching.perform(.ordinary(testNodes[1]), api: api) } }
test("concurrent protected change reported") { let api = FakeAPI(); api.mutateProtected = true; return rejects { _ = try Switching.perform(.ordinary(testNodes[1]), api: api) } }
test("uncertain PUT never retried") { let api = FakeAPI(); api.writeTimeout = true; let rejected = rejects { _ = try Switching.perform(.ordinary(testNodes[1]), api: api) }; return rejected && api.writes.count == 1 }
test("unavailable switch no writes") { let api = FakeAPI(); api.value.proxies.removeValue(forKey: testNodes[1]); return rejects { _ = try Switching.perform(.ordinary(testNodes[1]), api: api) } && api.writes.isEmpty }
test("non favorite write denied") { let api = FakeAPI(); return rejects { _ = try Switching.perform(.ordinary("香港"), api: api) } && api.writes.isEmpty }
test("Codex restore changes only Codex selector") {
    let api = FakeAPI(); api.value.proxies[Settings.codex]?.now = testNodes[1]
    let receipt = try Switching.perform(.restoreCodex, api: api)
    return receipt.actual == testNodes[1] && api.writes.count == 1 && api.writes[0].0 == Settings.codex && api.writes[0].1 == Settings.stable && api.value.proxies[Settings.ordinary]?.now == testNodes[0]
}
test("raw YAML scalar and comment") { try Credentials.parseYAML("secret: fixture # comment\nother: ignored") == "fixture" }
test("quoted YAML scalar") { try Credentials.parseYAML("secret: \"fix\\\"ture\" # x") == "fix\"ture" && Credentials.parseYAML("secret: 'fix''ture' # x") == "fix'ture" }
test("ambiguous empty multiline secret rejected") { ["secret: ''", "secret: |\n  abc", "secret: a\nsecret: b", "secret: \"abc\"garbage", "secret: null", "secret: # comment"].allSatisfy { text in rejects { _ = try Credentials.parseYAML(text) } } }
test("header injection rejected") { rejects { _ = try Credentials.validate("test\r\nX-Evil: true") } }
test("runtime Unix socket overrides legacy and TCP fields") {
    try ControllerEndpoint.resolve(runtimeText: "external-controller: 127.0.0.1:9097\nexternal-controller-unix: /var/folders/unit/T/verge-mihomo.sock\n") == "/var/folders/unit/T/verge-mihomo.sock"
}
test("v0.1.0 settings migrate only the default socket to discovery") {
    let data = try JSONEncoder().encode(AppConfiguration())
    var object = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    object.removeValue(forKey: "discoverSocketPath")
    let oldDefault = try JSONDecoder().decode(AppConfiguration.self, from: JSONSerialization.data(withJSONObject: object))
    object["socketPath"] = "/tmp/custom.sock"
    let oldCustom = try JSONDecoder().decode(AppConfiguration.self, from: JSONSerialization.data(withJSONObject: object))
    return oldDefault.usesRuntimeSocket && !oldCustom.usesRuntimeSocket
}
test("explicit manual endpoint ignores runtime YAML and round trips") {
    var config = AppConfiguration(); config.discoverSocketPath = false
    config.credentialYAMLPath = "/tmp/no-runtime-required.yaml"
    let decoded = try JSONDecoder().decode(AppConfiguration.self, from: JSONEncoder().encode(config))
    let path = try ControllerEndpoint.load(configuration: decoded)
    return !decoded.usesRuntimeSocket && path == config.socketPath
}
test("runtime endpoint rejects oversized Unix paths") {
    rejects { _ = try ControllerEndpoint.resolve(runtimeText: "external-controller-unix: /" + String(repeating: "a", count: 104)) }
}
test("quoted runtime sockets preserve spaces and escaped scalars") {
    try ControllerEndpoint.resolve(runtimeText: "external-controller-unix: '/tmp/test space.sock' # comment") == "/tmp/test space.sock"
        && ControllerEndpoint.resolve(runtimeText: "external-controller-unix: \"/tmp/test.sock\" # comment") == "/tmp/test.sock"
}
test("old runtime without Unix field retains legacy path") {
    try ControllerEndpoint.resolve(runtimeText: "secret: fixture") == AppConfiguration.legacySocketPath
        && ControllerEndpoint.resolve(runtimeText: nil) == AppConfiguration.legacySocketPath
}
test("invalid explicit Unix endpoints never fall back") {
    ["''", "null", "relative.sock", "http://localhost:9097", "|\n  /tmp/a.sock", "\"/tmp/a\\n.sock\""].allSatisfy {
        value in rejects { _ = try ControllerEndpoint.resolve(runtimeText: "external-controller-unix: " + value) }
    }
}
test("duplicate Unix endpoint is rejected") {
    rejects { _ = try ControllerEndpoint.resolve(runtimeText: "external-controller-unix: /tmp/a.sock\nexternal-controller-unix: /tmp/b.sock") }
}
test("runtime socket is reread for each request after an upgrade") {
    var runtime = "external-controller-unix: /tmp/before.sock"
    var paths: [String] = []
    let api = MihomoClient(socketProvider: { try ControllerEndpoint.resolve(runtimeText: runtime) }, secretProvider: { syntheticToken }, runner: { args, _, _ in
        if let index = args.firstIndex(of: "--unix-socket") { paths.append(args[index + 1]) }
        return response("{\"up\":1,\"down\":2}")
    })
    _ = try api.traffic()
    runtime = "external-controller-unix: /tmp/after.sock"
    _ = try api.traffic()
    return paths == ["/tmp/before.sock", "/tmp/after.sock"]
}
test("explicit diagnostic socket overrides runtime discovery") {
    var path = ""
    let api = MihomoClient(socket: "/tmp/offline-fixture.sock", socketProvider: { throw MonitorError.endpointConfiguration }, secretProvider: { syntheticToken }, runner: { args, _, _ in
        if let index = args.firstIndex(of: "--unix-socket") { path = args[index + 1] }
        return response("{\"up\":1,\"down\":2}")
    })
    _ = try api.traffic()
    return path == "/tmp/offline-fixture.sock"
}
test("invalid socket config prevents transport and exposes only safe error") {
    var calls = 0
    let api = MihomoClient(socketProvider: { throw MonitorError.endpointConfiguration }, secretProvider: { syntheticToken }, runner: { _, _, _ in
        calls += 1; return response("{}")
    })
    let state = MonitorEngine(api: api).refresh(force: true)
    return calls == 0 && !state.controlOK && state.status == MonitorError.endpointConfiguration.errorDescription
}
test("Bearer only on stdin no argv token") {
    var checked = false
    let api = MihomoClient(socket: "/tmp/cmm-unit-fixture.sock", secretProvider: { syntheticToken }, runner: { args, config, _ in
        checked = !args.joined().contains(syntheticToken) && config.contains("Authorization: Bearer " + syntheticToken) && args.contains("--unix-socket") && args.contains("--noproxy")
        return response("{\"up\":1,\"down\":2}", exit: 28)
    })
    _ = try api.traffic(); return checked
}
test("stream timeout valid final traffic sample") { try client(response("{\"up\":1,\"down\":2}\n{\"up\":3,\"down\":4}\n", exit: 28)).traffic().down == 4 }
test("truncated traffic tail uses previous complete sample") { try client(response("{\"up\":1,\"down\":2}\n{\"up\":", exit: 28)).traffic().down == 2 }
test("missing negative and invalid traffic rejected") { ["{}", "{\"up\":-1,\"down\":2}", "not-json"].allSatisfy { raw in rejects { _ = try client(response(raw)).traffic() } } }
test("unauthorized response safely mapped") { do { _ = try client(response(syntheticToken, code: 401)).traffic(); return false } catch { return (error as? MonitorError)?.errorDescription?.contains(syntheticToken) == false } }
test("HTTP failure rejected") { rejects { _ = try client(response("{}", code: 500)).graph() } }
test("empty proxies rejected") { rejects { _ = try client(response("{\"proxies\":{}}")).graph() } }
test("PUT requires HTTP 204") {
    var reachedPUT = false
    let api = MihomoClient(socket: "/tmp/cmm-unit-fixture.sock", secretProvider: { syntheticToken }, runner: { args, _, _ in
        reachedPUT = args.contains("PUT")
        return response("{}", code: 200)
    })
    let rejected = rejects { try api.select(group: Settings.codex, node: Settings.stable) }
    return reachedPUT && rejected
}
test("client write whitelist blocks Google") { rejects { try client(response("", code: 204)).select(group: Settings.google, node: testNodes[1]) } }
test("encoded path no slash query injection") { let s = MihomoClient.pathComponent("a/b?x#🤖"); return !s.contains("/") && !s.contains("?") && !s.contains("#") && s.contains("%") }
test("zero delay rejected") { rejects { _ = try client(response("{\"delay\":0}")).delay(node: "a") } }
test("offline engine red after two observations") { let api = FakeAPI(); api.offline = true; let engine = MonitorEngine(api: api); _ = engine.refresh(); let s = engine.refresh(); return s.color == .red && s.ordinary == nil && s.traffic == nil }
test("recovery green after two observations") { let api = FakeAPI(); api.offline = true; let engine = MonitorEngine(api: api); _ = engine.refresh(); _ = engine.refresh(); api.offline = false; _ = engine.refresh(); return engine.refresh().color == .green }
test("refresh order serial and probe throttled even manual") { let api = FakeAPI(); let engine = MonitorEngine(api: api); let now = Date(); _ = engine.refresh(now: now); _ = engine.refresh(force: true, now: now.addingTimeInterval(5)); return api.events == ["traffic", "graph", "delay", "traffic", "graph"] && api.probeCount == 1 }
test("busy traffic pauses active probes") { let api = FakeAPI(); api.rate = Traffic(up: 0, down: Settings.busyBytes); let engine = MonitorEngine(api: api); _ = engine.refresh(); return api.probeCount == 0 && engine.snapshot.color == .yellow }
test("probe resumes after 45 seconds") { let api = FakeAPI(); let engine = MonitorEngine(api: api); let now = Date(); _ = engine.refresh(now: now); _ = engine.refresh(now: now.addingTimeInterval(46)); return api.probeCount == 2 }
test("manual switch does not bypass probe rate limit") { let api = FakeAPI(); let engine = MonitorEngine(api: api); _ = engine.refresh(); _ = engine.switchNode(.ordinary(testNodes[1])); return api.probeCount == 1 && engine.snapshot.delay == nil && engine.snapshot.feedback?.hasPrefix("✓") == true }
test("restart engine re-reads API") { let api = FakeAPI(); _ = MonitorEngine(api: api).refresh(); api.value.proxies[Settings.ordinary]?.now = testNodes[1]; return MonitorEngine(api: api).refresh().ordinary == testNodes[1] }
test("gate rejects overlap and releases") { let g = WorkGate(); let first = g.enter(); let second = g.enter(); g.leave(); return first && !second && g.enter() }
test("gate contention exactly one active owner") {
    let gate = WorkGate(); let lock = NSLock(); var admitted = 0
    DispatchQueue.concurrentPerform(iterations: 100) { _ in if gate.enter() { lock.lock(); admitted += 1; lock.unlock() } }
    gate.leave(); return admitted == 1 && gate.enter()
}
test("real curl missing socket bounded and recovered") {
    let start = Date()
    let api = MihomoClient(socket: "/tmp/cmm-test-missing-\(UUID().uuidString).sock", secretProvider: { syntheticToken })
    let rejected = rejects { _ = try api.graph() }
    return rejected && Date().timeIntervalSince(start) < 5
}
test("menu bar holds speed until sixty seconds") {
    var sample = MenuBarTraffic()
    sample.record(Traffic(up: 10, down: 100), at: 0)
    sample.record(Traffic(up: 90, down: 900), at: 59)
    return sample.displayed?.up == 10 && sample.displayed?.down == 100
}
test("menu bar publishes sampled mean at sixty seconds") {
    var sample = MenuBarTraffic()
    sample.record(Traffic(up: 10, down: 100), at: 0)
    sample.record(Traffic(up: 90, down: 900), at: 30)
    sample.record(nil, at: 60)
    return sample.displayed?.up == 50 && sample.displayed?.down == 500
}
test("menu bar resets each averaging window") {
    var sample = MenuBarTraffic()
    sample.record(Traffic(up: 10, down: 100), at: 0)
    sample.record(nil, at: 60)
    sample.record(Traffic(up: 80, down: 800), at: 61)
    let held = sample.displayed?.up == 10
    sample.record(nil, at: 120)
    return held && sample.displayed?.up == 80
}
test("missing samples are not zero and empty windows are unknown") {
    var sample = MenuBarTraffic()
    sample.record(Traffic(up: 10, down: 100), at: 0)
    sample.record(nil, at: 20)
    sample.record(Traffic(up: -1, down: 0), at: 40)
    sample.record(nil, at: 60)
    let validMean = sample.displayed?.up == 10
    sample.record(nil, at: 120)
    return validMean && sample.displayed == nil
}
test("one two three digits use separate stable unit fields") {
    [5.0, 54.0, 154.0].allSatisfy { value in
        let parts = Display.fixedRate(value * 1024)
        return parts.number == String(Int(value)) && parts.unit == "K"
    }
}
test("all speed magnitudes fit fixed numeral cells") {
    [0.0, 999, 1000, 1023, 1024, 1023 * 1024, 1048576, 99.96 * 1048576, 1e12, 1e300].allSatisfy {
        let parts = Display.fixedRate($0)
        return parts.number.count <= 4 && parts.unit.count == 1
    }
}
test("fixed display keeps unknown distinct from zero") {
    Display.fixedRate(nil).number == "—" && Display.fixedRate(0).number == "0"
}
let safeListener = "listeners:\n- name: sample-probe\n  type: mixed\n  port: 17894\n  listen: 127.0.0.1\n  users: []\n  proxy: Probe\n"
test("probe listener validated against exact existing route") {
    ProbeIsolation.listenerIsSafe(safeListener) && !ProbeIsolation.listenerIsSafe(safeListener.replacingOccurrences(of: "17894", with: "7897")) && !ProbeIsolation.listenerIsSafe(safeListener.replacingOccurrences(of: "127.0.0.1", with: "0.0.0.0"))
}
test("duplicate probe listener rejected") { !ProbeIsolation.listenerIsSafe(safeListener + "- name: sample-probe\n  port: 17894\n") }
test("production dependency on probe route rejected") {
    var graph = fixture(); graph.proxies[Settings.codex]?.all?.append(Settings.probe)
    return !ProbeIsolation.graphIsSafe(graph) && ProbeIsolation.graphIsSafe(fixture())
}
test("isolated download restores probe and never writes production groups") {
    let api = FakeAPI()
    let downloader = ProbeDownloader(api: api, runtime: { safeListener }, transfer: {
        guard api.value.proxies[Settings.probe]?.now == testNodes[1] else { throw MonitorError.rejected }
        return 500_000
    })
    let speed = try downloader.measure(node: testNodes[1], authorized: { true })
    return speed == 500_000 && api.writes.count == 2 && api.writes.allSatisfy { $0.0 == Settings.probe } && api.value.proxies[Settings.probe]?.now == testNodes[0]
}
test("failed download still restores probe") {
    let api = FakeAPI()
    let downloader = ProbeDownloader(api: api, runtime: { safeListener }, transfer: { throw MonitorError.transport })
    return rejects { _ = try downloader.measure(node: testNodes[1], authorized: { true }) } && api.value.proxies[Settings.probe]?.now == testNodes[0]
}
test("probe restoration failure explicit") {
    let api = FakeAPI(); api.probeRestoreFails = true
    let downloader = ProbeDownloader(api: api, runtime: { safeListener }, transfer: { 100 })
    do { _ = try downloader.measure(node: testNodes[1], authorized: { true }); return false }
    catch MonitorError.probeRestore { return true } catch { return false }
}
test("third party probe choice never overwritten during restoration") {
    let api = FakeAPI()
    let downloader = ProbeDownloader(api: api, runtime: { safeListener }, transfer: { api.value.proxies[Settings.probe]?.now = testNodes[2]; return 100 })
    return rejects { _ = try downloader.measure(node: testNodes[1], authorized: { true }) } && api.writes.count == 1 && api.value.proxies[Settings.probe]?.now == testNodes[2]
}
test("download permission required before any write") {
    let api = FakeAPI()
    let downloader = ProbeDownloader(api: api, runtime: { safeListener }, transfer: { 100 })
    return rejects { _ = try downloader.measure(node: testNodes[1], authorized: { false }) } && api.writes.isEmpty
}
test("unsafe listener prevents probe writes") {
    let api = FakeAPI()
    let downloader = ProbeDownloader(api: api, runtime: { "listeners: []" }, transfer: { 100 })
    return rejects { _ = try downloader.measure(node: testNodes[1], authorized: { true }) } && api.writes.isEmpty
}
test("incomplete download coverage ranks by latency explicitly") {
    let now = Date(); let a = testNodes[0], b = testNodes[1]
    let metrics = [a: CandidateMetric(delay: 100, testedAt: now), b: CandidateMetric(delay: 200, testedAt: now, download: 10_000_000, downloadAt: now)]
    let ranking = CandidateRanking.make(available: [a,b], metrics: metrics, now: now)
    return ranking.best == a && !ranking.usesDownload
}
test("full speed coverage changes recommendation using download time") {
    let now = Date(); let a = testNodes[0], b = testNodes[1]
    let metrics = [a: CandidateMetric(delay: 100, testedAt: now, download: 100_000, downloadAt: now), b: CandidateMetric(delay: 200, testedAt: now, download: 2_000_000, downloadAt: now)]
    let ranking = CandidateRanking.make(available: [a,b], metrics: metrics, now: now)
    return ranking.best == b && ranking.usesDownload
}
test("stale and failed nodes cannot be recommended") {
    let now = Date(); let a = testNodes[0], b = testNodes[1]
    let metrics = [a: CandidateMetric(delay: 1, testedAt: now.addingTimeInterval(-181)), b: CandidateMetric(delay: nil, testedAt: now)]
    return CandidateRanking.make(available: [a,b], metrics: metrics, now: now).best == nil
}
test("stale throughput not reported as current") {
    let now = Date(); let m = CandidateMetric(delay: 100, testedAt: now, download: 100_000, downloadAt: now.addingTimeInterval(-901))
    return m.freshDownload(now) == nil && m.label(now: now).contains("下载未测")
}
test("intent cancellation invalidates old authorization") { let i = AutomaticIntent(); i.set(true); let r = i.read().revision; i.set(false); i.set(true); return !i.allows(r) }
func autoFixture() -> FakeAPI {
    let api = FakeAPI(); api.nodeDelays = Dictionary(uniqueKeysWithValues: testNodes.map { ($0, 1200) })
    api.nodeDelays[testNodes[0]] = 1000; api.nodeDelays[testNodes[1]] = 100
    return api
}
test("auto requires two complete rounds and switches only ordinary") {
    let api = autoFixture(); let intent = AutomaticIntent(); intent.set(true)
    let monitor = CandidateMonitor(intent: intent, downloader: nil); let now = Date()
    for step in 0..<5 { _ = monitor.tick(api: api, graph: api.value, traffic: api.rate, now: now.addingTimeInterval(Double(step)*20), mayProbe: true) }
    let firstRoundNoWrite = api.writes.isEmpty
    for step in 5..<10 { _ = monitor.tick(api: api, graph: api.value, traffic: api.rate, now: now.addingTimeInterval(Double(step)*20), mayProbe: true) }
    return firstRoundNoWrite && api.writes.count == 1 && api.writes[0].0 == Settings.ordinary && api.writes[0].1 == testNodes[1]
}
test("small speed differences keep healthy current node") {
    let api = autoFixture(); api.nodeDelays[testNodes[0]] = 200
    let intent = AutomaticIntent(); intent.set(true); let monitor = CandidateMonitor(intent: intent, downloader: nil); let now = Date()
    for step in 0..<15 { _ = monitor.tick(api: api, graph: api.value, traffic: api.rate, now: now.addingTimeInterval(Double(step)*20), mayProbe: true) }
    return api.writes.isEmpty
}
test("manual cancellation during final preflight prevents auto PUT") {
    let api = autoFixture(); let intent = AutomaticIntent(); intent.set(true)
    let monitor = CandidateMonitor(intent: intent, downloader: nil); let now = Date()
    for step in 0..<9 { _ = monitor.tick(api: api, graph: api.value, traffic: api.rate, now: now.addingTimeInterval(Double(step)*20), mayProbe: true) }
    api.onProxyRead = { intent.set(false) }
    _ = monitor.tick(api: api, graph: api.value, traffic: api.rate, now: now.addingTimeInterval(180), mayProbe: true)
    return api.writes.isEmpty && !intent.read().enabled
}
test("external ordinary selection turns automatic mode off") {
    let api = autoFixture(); let intent = AutomaticIntent(); intent.set(true)
    let monitor = CandidateMonitor(intent: intent, downloader: nil); let now = Date()
    _ = monitor.tick(api: api, graph: api.value, traffic: api.rate, now: now, mayProbe: true)
    api.value.proxies[Settings.ordinary]?.now = testNodes[2]
    _ = monitor.tick(api: api, graph: api.value, traffic: api.rate, now: now.addingTimeInterval(20), mayProbe: true)
    return !intent.read().enabled && api.writes.isEmpty
}
test("busy traffic pauses all candidate work") {
    let api = autoFixture(); let intent = AutomaticIntent(); intent.set(true)
    let monitor = CandidateMonitor(intent: intent, downloader: nil)
    _ = monitor.tick(api: api, graph: api.value, traffic: Traffic(up: Settings.busyBytes, down: 0), now: Date(), mayProbe: true)
    return api.probeCount == 0 && api.writes.isEmpty
}
test("manual engine selection disables automatic intent") {
    let api = autoFixture(); let intent = AutomaticIntent(); intent.set(true)
    let engine = MonitorEngine(api: api, candidatesEnabled: true, intent: intent)
    _ = engine.switchNode(.ordinary(testNodes[2]))
    return !intent.read().enabled && api.value.proxies[Settings.ordinary]?.now == testNodes[2]
}
test("automatic policy enforces three minute switch cooldown") {
    var policy = AutomaticPolicy(); let now = Date(); let a = testNodes[0], b = testNodes[1]
    policy.switched(at: now)
    func values(_ at: Date) -> [String: CandidateMetric] { [a: CandidateMetric(delay: 1000, testedAt: at), b: CandidateMetric(delay: 100, testedAt: at)] }
    _ = policy.decision(available: [a,b], current: a, metrics: values(now.addingTimeInterval(10)), now: now.addingTimeInterval(10))
    let early = policy.decision(available: [a,b], current: a, metrics: values(now.addingTimeInterval(20)), now: now.addingTimeInterval(20))
    let late = policy.decision(available: [a,b], current: a, metrics: values(now.addingTimeInterval(181)), now: now.addingTimeInterval(181))
    return early == nil && late == b
}
final class FakeDownload: CandidateDownloading {
    var count = 0
    var failure: MonitorError?
    func measure(node: String, authorized: () -> Bool) throws -> Double {
        guard authorized() else { throw MonitorError.cancelled }
        count += 1; if let failure { throw failure }; return 1_000_000
    }
}
test("candidate downloads throttled for ten minutes per node") {
    let api = autoFixture(); let download = FakeDownload()
    let monitor = CandidateMonitor(intent: AutomaticIntent(), downloader: download); monitor.downloadsEnabled = true
    let now = Date()
    for step in 0..<15 { _ = monitor.tick(api: api, graph: api.value, traffic: api.rate, now: now.addingTimeInterval(Double(step)*20), mayProbe: true) }
    return download.count == 5
}
test("restore error stops download sampling and automatic switching") {
    let api = autoFixture(); let download = FakeDownload(); download.failure = .probeRestore
    let intent = AutomaticIntent(); intent.set(true)
    let monitor = CandidateMonitor(intent: intent, downloader: download); monitor.downloadsEnabled = true
    _ = monitor.tick(api: api, graph: api.value, traffic: api.rate, now: Date(), mayProbe: true)
    return !intent.read().enabled && !monitor.downloadsEnabled && api.writes.isEmpty && monitor.note.contains("恢复未确认")
}
func addNode(_ name: String, to api: FakeAPI) {
    api.value.proxies[name] = Proxy(type: "Shadowsocks")
    api.value.proxies[Settings.ordinary]?.all?.append(name)
    api.value.proxies[Settings.probe]?.all?.append(name)
}
test("inventory discovers new subscription nodes beyond original shortcuts") {
    let api = FakeAPI(); addNode("直连-美国99", to: api)
    return CandidateInventory.eligible(api.value).contains("直连-美国99")
}
test("inventory excludes Hong Kong residential and high multipliers") {
    ["直连-香港01", "HK02", "香港家宽", "US住宅", "日本-3x", "日本-x2", "日本1.5倍", "🇭🇰 HKG"].allSatisfy(CandidateInventory.excluded)
        && !CandidateInventory.excluded("美国-1x") && !CandidateInventory.excluded("lite-台湾01")
}
test("inventory rejects groups direct metadata and absent nodes") {
    let api = FakeAPI()
    api.value.proxies[Settings.ordinary]?.all?.append(contentsOf: [Settings.codex, "DIRECT", "missing", "剩余流量：20GB"])
    api.value.proxies["DIRECT"] = Proxy(type: "Direct")
    api.value.proxies["剩余流量：20GB"] = Proxy(type: "Shadowsocks")
    return CandidateInventory.eligible(api.value) == testNodes
}
test("dynamic node manual switch verifies ACK and ordinary-only write") {
    let api = FakeAPI(); addNode("直连-美国99", to: api)
    let receipt = try Switching.perform(.ordinary("直连-美国99"), api: api)
    return receipt.actual == "直连-美国99" && api.writes.count == 1 && api.writes[0].0 == Settings.ordinary
}
test("excluded node remains blocked even when in ordinary group") {
    let api = FakeAPI(); addNode("日本-5x", to: api)
    return rejects { _ = try Switching.perform(.ordinary("日本-5x"), api: api) } && api.writes.isEmpty
}
test("failed active candidates rotate to previously untested nodes") {
    let api = FakeAPI(); for number in 1...12 { addNode("新增-美国\(number)", to: api) }; api.failProbe = true
    let monitor = CandidateMonitor(intent: AutomaticIntent(), downloader: nil); let now = Date()
    _ = monitor.tick(api: api, graph: api.value, traffic: api.rate, now: now, mayProbe: true)
    let original = Set(monitor.activeNames)
    for step in 1..<20 { _ = monitor.tick(api: api, graph: api.value, traffic: api.rate, now: now.addingTimeInterval(Double(step)*20), mayProbe: true) }
    return monitor.activeNames.count == Settings.activeCandidateLimit && !Set(monitor.activeNames).subtracting(original).isEmpty && api.writes.isEmpty
}
test("full inventory remains accessible despite active pool limit") {
    let api = FakeAPI(); for number in 1...20 { addNode("新增-美国\(number)", to: api) }
    let monitor = CandidateMonitor(intent: AutomaticIntent(), downloader: nil)
    _ = monitor.tick(api: api, graph: api.value, traffic: api.rate, now: Date(), mayProbe: true)
    return CandidateInventory.eligible(api.value).count == 25 && monitor.activeNames.count == 6
}
test("removed subscription node disappears from pool and inventory") {
    let api = FakeAPI(); let monitor = CandidateMonitor(intent: AutomaticIntent(), downloader: nil); let now = Date()
    _ = monitor.tick(api: api, graph: api.value, traffic: api.rate, now: now, mayProbe: true)
    api.value.proxies.removeValue(forKey: testNodes[0])
    _ = monitor.tick(api: api, graph: api.value, traffic: api.rate, now: now.addingTimeInterval(20), mayProbe: true)
    return !monitor.activeNames.contains(testNodes[0]) && !CandidateInventory.eligible(api.value).contains(testNodes[0])
}
test("failed first delay target uses second independent target") {
    var urls: [String] = []
    let api = MihomoClient(socket: "/tmp/cmm-unit-fixture.sock", secretProvider: { syntheticToken }, runner: { args, _, _ in
        urls.append(args.last!)
        return urls.count == 1 ? response("{}", code: 503) : response("{\"delay\":140}")
    })
    let delay = try api.delay(node: "test")
    return delay == 140 && urls.count == 2 && urls[0].contains("gstatic") && urls[1].contains("cloudflare")
}
test("successful first target does not double probe") {
    var calls = 0
    let api = MihomoClient(socket: "/tmp/cmm-unit-fixture.sock", secretProvider: { syntheticToken }, runner: { _, _, _ in calls += 1; return response("{\"delay\":140}") })
    return try api.delay(node: "test") == 140 && calls == 1
}
test("authentication failure never retries alternate target") {
    var calls = 0
    let api = MihomoClient(socket: "/tmp/cmm-unit-fixture.sock", secretProvider: { syntheticToken }, runner: { _, _, _ in calls += 1; return response("{}", code: 401) })
    return rejects { _ = try api.delay(node: "test") } && calls == 1
}
test("dynamic candidates share a global five-download budget") {
    let api = FakeAPI(); for number in 1...20 { addNode("新增-美国\(number)", to: api) }
    let download = FakeDownload(); let monitor = CandidateMonitor(intent: AutomaticIntent(), downloader: download)
    monitor.downloadsEnabled = true; let now = Date()
    for step in 0..<29 { _ = monitor.tick(api: api, graph: api.value, traffic: api.rate, now: now.addingTimeInterval(Double(step)*20), mayProbe: true) }
    return download.count == 5
}

// Public configuration coverage uses only synthetic graphs and temporary files.
test("new installation has no preselected group or probe port") {
    let c = AppConfiguration()
    return !c.configured && !c.probeConfigured && c.codexGroup.isEmpty && c.googleGroup.isEmpty && c.probePort == nil
}
test("ordinary-only installation can switch with ACK") {
    var c = AppConfiguration(); c.ordinaryGroup = "Manual"; Settings.configuration = c
    defer { Settings.configuration = fixtureConfig() }
    let api = FakeAPI()
    let receipt = try Switching.perform(.ordinary(testNodes[1]), api: api)
    return receipt.actual == testNodes[1] && api.writes.count == 1 && api.writes[0].0 == "Manual"
}
test("automatic selection works without optional groups or downloader") {
    var c = AppConfiguration(); c.ordinaryGroup = "Manual"; Settings.configuration = c
    defer { Settings.configuration = fixtureConfig() }
    let api = autoFixture(); let intent = AutomaticIntent(); intent.set(true)
    let monitor = CandidateMonitor(intent: intent, downloader: nil); let now = Date()
    for step in 0..<10 { _ = monitor.tick(api: api, graph: api.value, traffic: api.rate, now: now.addingTimeInterval(Double(step)*20), mayProbe: true) }
    return api.writes.count == 1 && api.writes[0].0 == "Manual"
}
test("each exclusion can be disabled") {
    var c = fixtureConfig(); c.excludeHongKong = false; c.excludeResidential = false; c.excludeHighMultiplier = false
    Settings.configuration = c; defer { Settings.configuration = fixtureConfig() }
    return !CandidateInventory.excluded("Hong Kong 2x residential") && CandidateInventory.excluded("订阅到期")
}
test("duplicate ordinary and dedicated groups rejected") {
    var c = fixtureConfig(); c.googleGroup = c.ordinaryGroup
    return rejects { try c.validate() }
}
test("duplicate probe and production groups rejected") {
    var c = fixtureConfig(); c.probeGroup = c.ordinaryGroup
    return rejects { try c.validate() }
}
test("optional fields can all be empty") {
    var c = AppConfiguration(); c.ordinaryGroup = "Manual"
    try c.validate(graph: fixture()); return true
}
test("partial probe setup rejected") {
    var c = AppConfiguration(); c.ordinaryGroup = "Manual"; c.probePort = 17894
    return rejects { try c.validate() }
}
test("nonlocal control and newline paths rejected") {
    var c = fixtureConfig(); c.socketPath = "https://example.invalid"
    let first = rejects { try c.validate() }; c.socketPath = "/tmp/test\n.sock"
    return first && rejects { try c.validate() }
}
test("missing and automatic ordinary groups rejected") {
    var c = fixtureConfig(); c.ordinaryGroup = "absent"
    let first = rejects { try c.validate(graph: fixture()) }; c.ordinaryGroup = "Google-auto"
    return first && rejects { try c.validate(graph: fixture()) }
}
test("dedicated group dependency on ordinary blocks writes") {
    let api = FakeAPI(); api.value.proxies[Settings.codex]?.all?.append(Settings.ordinary)
    return rejects { _ = try Switching.perform(.ordinary(testNodes[1]), api: api) } && api.writes.isEmpty
}
test("restore target cannot reuse production group") {
    var c = fixtureConfig(); c.codexRestoreTarget = c.googleGroup
    return rejects { try c.validate() }
}
test("probe hidden without configuration cannot download") {
    var c = AppConfiguration(); c.ordinaryGroup = "Manual"; Settings.configuration = c
    defer { Settings.configuration = fixtureConfig() }
    return !ProbeIsolation.listenerIsSafe(safeListener) && rejects { _ = try ProbeDownloader.download() }
}
test("unmonitored group dependency also blocks isolated probe") {
    let api = FakeAPI(); api.value.proxies["Other"] = Proxy(type: "Selector", now: Settings.probe, all: [Settings.probe])
    return !ProbeIsolation.graphIsSafe(api.value)
}
let storageRoot = FileManager.default.temporaryDirectory.appendingPathComponent("cmm-config-tests-" + UUID().uuidString)
let storageFile = storageRoot.appendingPathComponent("settings.json")
test("settings save and restart roundtrip are private") {
    try ConfigurationStore.save(fixtureConfig(), to: storageFile)
    let c = try ConfigurationStore.load(from: storageFile)
    let attrs = try FileManager.default.attributesOfItem(atPath: storageFile.path)
    let dirAttrs = try FileManager.default.attributesOfItem(atPath: storageRoot.path)
    return c == fixtureConfig() && attrs[.posixPermissions] as? Int == 0o600 && dirAttrs[.posixPermissions] as? Int == 0o700
}
test("settings atomic update preserves complete JSON") {
    var c = fixtureConfig(); c.excludeHongKong = false
    try ConfigurationStore.save(c, to: storageFile)
    return try ConfigurationStore.load(from: storageFile) == c
}
test("settings contain no credential value") {
    let data = try Data(contentsOf: storageFile)
    return !String(decoding: data, as: UTF8.self).contains(syntheticToken) && !String(decoding: data, as: UTF8.self).contains("\"secret\"")
}
test("unsafe settings permissions rejected") {
    try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: storageFile.path)
    let rejected = rejects { _ = try ConfigurationStore.load(from: storageFile) }
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: storageFile.path)
    return rejected
}
test("symlink settings rejected") {
    let link = storageRoot.appendingPathComponent("link.json")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: storageFile)
    return rejects { _ = try ConfigurationStore.load(from: link) }
}
test("malformed settings do not silently configure routes") {
    let bad = storageRoot.appendingPathComponent("invalid.json")
    try Data("{}".utf8).write(to: bad); try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: bad.path)
    return rejects { _ = try ConfigurationStore.load(from: bad) }
}
test("unknown config schema rejected") {
    var c = fixtureConfig(); c.schemaVersion = 999
    return rejects { try c.validate() }
}
print("RESULT \(passed) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
