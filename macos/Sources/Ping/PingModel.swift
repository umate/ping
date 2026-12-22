import AppKit
import Combine
import Network
import ServiceManagement

/// State shared by the menu bar item and the popover, and the only writer of `Preferences`.
final class PingModel: ObservableObject {
    @Published private(set) var snapshot = Snapshot()
    @Published private(set) var host = Preferences.host
    @Published private(set) var gateway = Preferences.defaultGateway()
    /// "Wi‑Fi", "Ethernet"…
    @Published private(set) var network: String?
    /// Typical response time of the servers that aren't being monitored, by host.
    @Published private(set) var typicalMs: [String: Double] = [:]
    @Published private(set) var launchAtLogin = false

    @Published var viewMode = Preferences.viewMode {
        didSet { Preferences.viewMode = viewMode }
    }
    @Published var appearance = Preferences.appearance {
        didSet { Preferences.appearance = appearance }
    }
    @Published private var chosenDisplay = Preferences.displayMode {
        didSet { Preferences.displayMode = chosenDisplay }
    }
    var display: DisplayMode {
        get { chosenDisplay ?? (viewMode == .simple ? .gridWord : .gridMs) }
        set { chosenDisplay = newValue }
    }

    private let pinger = ICMPPinger()
    private let history = PingHistory()
    private var probes: [String: ICMPPinger] = [:]
    private var probeReplies: [String: [Double]] = [:]

    func start() {
        pinger.onSample = { [weak self] sample in
            guard let self else { return }
            self.history.append(sample)
            self.refresh()
        }
        pinger.onPathChange = { [weak self] path in
            guard let self else { return }
            self.history.pathIsDown = path.status != .satisfied
            self.network = Self.networkName(path)
            self.refresh()
        }
        pinger.start(host: host)
        // The ping timer runs on wall-clock time, so it would stall if the clock went back.
        NotificationCenter.default.addObserver(
            forName: .NSSystemClockDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.history.clear()
            self.refresh()
            self.pinger.start(host: self.host)
        }
    }

    func stop() {
        pinger.stop()
        stopProbes()
    }

    /// A socket that survived a sleep is usually dead; rebuild it.
    func handleWake() {
        history.clear()
        refresh()
        pinger.reset()
    }

    func switchTo(host newHost: String) {
        guard newHost != host else { return }
        Preferences.host = newHost
        host = newHost
        history.clear()
        refresh()
        pinger.start(host: newHost)
    }

    func refresh() {
        snapshot = history.snapshot()
    }

    /// Things that can change while the popover is closed.
    func prepareForDisplay() {
        gateway = Preferences.defaultGateway()
        launchAtLogin = canManageLoginItem && SMAppService.mainApp.status == .enabled
        refresh()
    }

    // MARK: - Target

    var targetName: String {
        if let preset = Preferences.presetTargets.first(where: { $0.host == host }) {
            return preset.name
        }
        return host == gateway ? "Router" : host
    }

    var isCustomHost: Bool {
        host != gateway && !Preferences.presetTargets.contains { $0.host == host }
    }

    func typical(_ target: String) -> Double? {
        target == host ? snapshot.reading : typicalMs[target]
    }

    /// Pings the other servers, only while the Ping Target submenu is open.
    func startProbes() {
        // Old numbers may be from another network, or a server that's since gone away.
        probeReplies = [:]
        typicalMs = [:]
        let hosts = Preferences.presetTargets.map(\.host) + [gateway].compactMap { $0 }
        for target in hosts where target != host {
            let probe = probes[target] ?? ICMPPinger()
            probes[target] = probe
            probe.onSample = { [weak self] sample in
                guard let self, let rtt = sample.rtt else { return }
                let replies = (self.probeReplies[target, default: []] + [rtt]).suffix(10)
                self.probeReplies[target] = Array(replies)
                self.typicalMs[target] = replies.median
            }
            probe.start(host: target)
        }
    }

    func stopProbes() {
        probes.values.forEach { $0.stop() }
    }

    private static func networkName(_ path: NWPath) -> String? {
        guard path.status == .satisfied else { return nil }
        if path.usesInterfaceType(.wifi) { return "Wi‑Fi" }
        if path.usesInterfaceType(.wiredEthernet) { return "Ethernet" }
        if path.usesInterfaceType(.cellular) { return "Cellular" }
        return nil
    }

    // MARK: - Login item

    /// `SMAppService.mainApp` only works for a real bundle, so the row is hidden when
    /// running the bare SwiftPM binary during development.
    let canManageLoginItem =
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app"

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't change the login item"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: - Diagnostics

    func copyDiagnostics() {
        let s = snapshot
        func ms(_ value: Double?) -> String { value?.msLabel ?? "—" }
        let lines = [
            "Ping diagnostics",
            "Target:        \(host)",
            "Status:        \(s.quality.label)",
            "Response time: \(ms(s.reading)) ms",
            "Last 3 min:    \(ms(s.avg)) ms avg (min \(ms(s.min)), max \(ms(s.max)))",
            "Jitter (1m):   \(ms(s.jitter)) ms",
            "Loss (1m):     \(Int((s.lossPct ?? 0).rounded()))% (\(s.sent - s.received)/\(s.sent))",
        ]
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
    }
}
