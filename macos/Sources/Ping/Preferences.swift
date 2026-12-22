import AppKit

/// How much the popover explains versus measures.
enum ViewMode: String, CaseIterable {
    case simple = "Simple"
    case details = "Details"
}

enum DisplayMode: String, CaseIterable {
    case gridMs, gridWord, gridOnly, signalMs, dotMs, msOnly

    var label: String {
        switch self {
        case .gridMs: return "Grid + ms"
        case .gridWord: return "Grid + word"
        case .gridOnly: return "Grid only"
        case .signalMs: return "Signal + ms"
        case .dotMs: return "Dot + ms"
        case .msOnly: return "ms only"
        }
    }
}

enum AppearanceMode: String, CaseIterable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    /// nil follows macOS, including its Auto (light by day, dark at night) setting.
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

struct Target {
    let host: String
    let name: String
}

enum Preferences {
    static let presetTargets = [
        Target(host: "1.1.1.1", name: "Cloudflare"),
        Target(host: "8.8.8.8", name: "Google"),
        Target(host: "9.9.9.9", name: "Quad9"),
    ]

    private static let hostKey = "target.host"
    private static let displayKey = "display.mode"
    private static let viewModeKey = "view.mode"
    private static let appearanceKey = "appearance"
    private static let defaults = UserDefaults.standard

    static var host: String {
        get { defaults.string(forKey: hostKey) ?? presetTargets[0].host }
        set { defaults.set(newValue, forKey: hostKey) }
    }

    /// nil until the user picks one, so the menu bar follows Simple/Details by default.
    static var displayMode: DisplayMode? {
        get { defaults.string(forKey: displayKey).flatMap(DisplayMode.init) }
        set { defaults.set(newValue?.rawValue, forKey: displayKey) }
    }

    static var viewMode: ViewMode {
        get { defaults.string(forKey: viewModeKey).flatMap(ViewMode.init) ?? .simple }
        set { defaults.set(newValue.rawValue, forKey: viewModeKey) }
    }

    static var appearance: AppearanceMode {
        get { defaults.string(forKey: appearanceKey).flatMap(AppearanceMode.init) ?? .system }
        set { defaults.set(newValue.rawValue, forKey: appearanceKey) }
    }

    /// The default gateway, so "Router" can be offered as a target. Distinguishes
    /// "my Wi-Fi is bad" from "my ISP is bad".
    static func defaultGateway() -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/netstat")
        process.arguments = ["-rn", "-f", "inet"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do { try process.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard let output = String(data: data, encoding: .utf8) else { return nil }
        for line in output.split(separator: "\n") {
            let fields = line.split(separator: " ", omittingEmptySubsequences: true)
            guard fields.count >= 2, fields[0] == "default" else { continue }
            let candidate = String(fields[1])
            var addr = in_addr()
            if inet_pton(AF_INET, candidate, &addr) == 1 { return candidate }
        }
        return nil
    }
}
