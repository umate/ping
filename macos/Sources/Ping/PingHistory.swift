import Foundation

/// Response-time band. The same four are used by the grid, the scale and the menu bar.
enum Band: Int, CaseIterable {
    case fast, ok, slower, slow

    init(ms: Double) {
        switch ms {
        case ..<60: self = .fast
        case ..<150: self = .ok
        case ..<300: self = .slower
        default: self = .slow
        }
    }

    /// Response time and packet loss together, so a fast-but-lossy link isn't green.
    /// Over 5% loss can't be better than OK; over 10% is Slow. A single lost ping is ignored.
    init(ms: Double?, lost: Int, total: Int) {
        guard let ms else { self = .slow; return }
        let band = Band(ms: ms)
        let lossPct = Double(lost) / Double(total) * 100
        if lost >= 2, lossPct > 10 {
            self = .slow
        } else if lost >= 2, lossPct > PingHistory.lossAlertPct, band == .fast {
            self = .ok
        } else {
            self = band
        }
    }
}

/// Overall connection status.
enum Quality {
    case unknown  // not enough data yet
    case offline  // no path, or nothing coming back at all
    case poor, fair, good

    init(_ band: Band) {
        switch band {
        case .fast: self = .good
        case .ok, .slower: self = .fair
        case .slow: self = .poor
        }
    }

    var label: String {
        switch self {
        case .unknown: return "Checking…"
        case .offline: return "Offline"
        case .poor: return "Poor"
        case .fair: return "Fair"
        case .good: return "Good"
        }
    }

    /// Lit signal bars, out of 4.
    var filledBars: Int {
        switch self {
        case .good: return 4
        case .fair: return 2
        case .poor: return 1
        case .offline, .unknown: return 0
        }
    }
}

enum GridCell: Equatable {
    case reply(Band)
    case lost
}

/// Twenty seconds of clock time, starting at :00, :20 or :40.
struct GridRow: Identifiable, Equatable {
    static let seconds = 20

    let id: Int  // epoch second of the first slot
    var cells: [GridCell?] = Array(repeating: nil, count: seconds)
    /// The row boiled down to one square, for the 3×3 menu bar grid.
    var summary: Band?

    var start: Date { Date(timeIntervalSince1970: TimeInterval(id)) }
}

/// Everything the UI shows, computed once per ping.
struct Snapshot {
    var quality: Quality = .unknown
    /// The headline response time in ms: a steadied median, not the latest ping.
    var reading: Double?
    var jitter: Double?  // last minute
    var lossPct: Double?  // last minute
    var avg: Double?  // last 3 minutes
    var min: Double?
    var max: Double?
    var sent = 0
    var received = 0
    var rows: [GridRow] = []
    /// Epoch second of the newest result, which gets the ring.
    var newest: Int?
    /// When the current run of packet loss began; nil when loss isn't worth an alert.
    var droppingSince: Date?
}

/// The last three minutes of ping outcomes, oldest first.
final class PingHistory {
    static let rowCount = 9
    static let lossAlertPct = 5.0

    private var samples: [PingSample] = []
    private var steadied: Double?
    private var lossStart: Date?
    private var lastLoss: Date?

    /// Set when the OS reports no usable network path.
    var pathIsDown = false

    func append(_ sample: PingSample) {
        // A timeout is reported ~2 s after it was sent, behind newer replies.
        let index = (samples.lastIndex { $0.timestamp <= sample.timestamp } ?? -1) + 1
        samples.insert(sample, at: index)
        let cutoff = sample.timestamp.addingTimeInterval(-Double(Self.rowCount * GridRow.seconds))
        samples.removeAll { $0.timestamp < cutoff }

        if sample.rtt == nil {
            // Losses less than a minute apart belong to the same bad spell.
            if lastLoss.map({ sample.timestamp.timeIntervalSince($0) > 60 }) ?? true {
                lossStart = sample.timestamp
            }
            lastLoss = sample.timestamp
        } else {
            steady()
        }
    }

    func clear() {
        samples.removeAll()
        steadied = nil
        lossStart = nil
        lastLoss = nil
    }

    /// Median of the last 10 replies, held until it drifts by more than ~8% so the
    /// number doesn't flap between neighbouring values.
    private func steady() {
        guard let median = samples.compactMap(\.rtt).suffix(10).median else { return }
        if let current = steadied, abs(median - current) <= Swift.max(current * 0.08, 1) { return }
        steadied = median
    }

    func snapshot(at now: Date = Date()) -> Snapshot {
        var s = Snapshot()
        let minute = samples.filter { now.timeIntervalSince($0.timestamp) <= 60 }
        let replies = minute.compactMap(\.rtt)
        let lost = minute.count - replies.count
        s.sent = minute.count
        s.received = replies.count
        if !minute.isEmpty { s.lossPct = Double(lost) / Double(minute.count) * 100 }

        if replies.count > 1 {
            // Mean absolute difference between consecutive replies.
            let diffs = zip(replies.dropFirst(), replies).map { abs($0 - $1) }
            s.jitter = diffs.reduce(0, +) / Double(diffs.count)
        }

        let all = samples.compactMap(\.rtt)
        if !all.isEmpty { s.avg = all.reduce(0, +) / Double(all.count) }
        s.min = all.min()
        s.max = all.max()

        let recent = samples.suffix(10)
        if pathIsDown {
            s.quality = .offline
        } else if recent.allSatisfy({ $0.rtt == nil }) {
            s.quality = recent.count >= 2 ? .offline : .unknown
        } else {
            s.reading = steadied
            s.quality = Quality(Band(ms: steadied, lost: lost, total: Swift.max(minute.count, 1)))
        }

        if lost >= 2, let pct = s.lossPct, pct > Self.lossAlertPct { s.droppingSince = lossStart }
        s.newest = samples.last?.second
        s.rows = rows(at: now)
        return s
    }

    private func rows(at now: Date) -> [GridRow] {
        let second = Int(now.timeIntervalSince1970)
        let current = second - second % GridRow.seconds
        let first = current - (Self.rowCount - 1) * GridRow.seconds
        return (0..<Self.rowCount).map { index in
            var row = GridRow(id: first + index * GridRow.seconds)
            let mine = samples.filter { (row.id..<row.id + GridRow.seconds).contains($0.second) }
            for sample in mine {
                row.cells[sample.second - row.id] = sample.rtt.map { .reply(Band(ms: $0)) } ?? .lost
            }
            if !mine.isEmpty {
                let replies = mine.compactMap(\.rtt)
                row.summary = Band(
                    ms: replies.median, lost: mine.count - replies.count, total: mine.count
                )
            }
            return row
        }
    }
}

private extension PingSample {
    var second: Int { Int(timestamp.timeIntervalSince1970) }
}

extension Collection where Element == Double {
    var median: Double? {
        isEmpty ? nil : sorted()[count / 2]
    }
}

extension Date {
    /// "9:41:00", in the user's 12- or 24-hour clock.
    var clockTime: String {
        formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute().second())
    }
}

extension Double {
    /// Whole milliseconds.
    var msLabel: String {
        self < 0.5 ? "<1" : String(Int(rounded()))
    }
}
