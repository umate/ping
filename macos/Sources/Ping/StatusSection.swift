import SwiftUI

/// Everything above the menu. Simple and Details differ only here.
struct StatusSection: View {
    @ObservedObject var model: PingModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let s = model.snapshot
        VStack(alignment: .leading, spacing: 12) {
            header
            if model.viewMode == .simple {
                SimpleHero(snapshot: s).transition(.opacity)
            } else {
                DetailsReadout(snapshot: s, network: model.network).transition(.opacity)
            }
            if let since = s.droppingSince {
                AlertBanner(text: alertText(since: since, lossPct: s.lossPct ?? 0))
                    .transition(.opacity)
            }
            PingGrid(rows: s.rows, newest: s.newest)
            GridLegend()
            if model.viewMode == .details {
                StatTiles(snapshot: s).transition(.opacity)
            }
        }
        .padding(EdgeInsets(top: 0, leading: 10, bottom: 12, trailing: 10))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: model.viewMode)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: s.droppingSince == nil)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: s.quality)
    }

    private var header: some View {
        HStack(spacing: 0) {
            HStack(spacing: 7) {
                PixelP()
                Text("Ping").font(.inter(13, .semibold)).foregroundColor(Theme.text)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 7) {
                SignalBars(quality: model.snapshot.quality)
                Text(model.snapshot.quality.label)
                    .font(.inter(13, .semibold))
                    .foregroundColor(model.snapshot.quality.color)
            }
            .fixedSize()
            .padding(.trailing, 13.5)
            .accessibilityElement(children: .combine)
            ModeSwitch(selection: $model.viewMode)
        }
        .frame(height: 23)
    }

    private func alertText(since: Date, lossPct: Double) -> String {
        if model.viewMode == .details {
            return "Dropping packets since \(since.clockTime)"
        }
        let time = since.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
        let oneIn = Int((100 / lossPct).rounded())
        if lossPct > 99 { return "Since \(time), no checks got an answer" }
        return oneIn > 1
            ? "Since \(time), 1 in \(oneIn) checks got no answer"
            : "Since \(time), most checks got no answer"
    }
}

/// The app icon's P, drawn on its 2 pt pixel grid so it stays sharp at 18 pt.
private struct PixelP: View {
    private static let pixels = ["GGGG.", "G...G", "G...G", "GGGG.", "G....", "A....", "W...."]

    var body: some View {
        Canvas { context, _ in
            for (y, line) in Self.pixels.enumerated() {
                for (x, pixel) in line.enumerated() where pixel != "." {
                    let rect = CGRect(
                        x: 4.2 + Double(x) * 2, y: 2.2 + Double(y) * 2, width: 1.6, height: 1.6
                    )
                    let color = pixel == "G" ? Color(red: 0.204, green: 0.780, blue: 0.435)
                        : pixel == "A" ? Color(red: 0.886, green: 0.682, blue: 0.122) : .white
                    context.fill(Path(roundedRect: rect, cornerRadius: 0.3), with: .color(color))
                }
            }
        }
        .frame(width: 18, height: 18)
        .background(LinearGradient(
            colors: [
                Color(red: 0.165, green: 0.180, blue: 0.212),
                Color(red: 0.071, green: 0.078, blue: 0.094),
            ],
            startPoint: .top, endPoint: .bottom
        ))
        .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
        .accessibilityHidden(true)
    }
}

private struct ModeSwitch: View {
    @Binding var selection: ViewMode
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 2) {
            ForEach(ViewMode.allCases, id: \.self) { mode in
                let isOn = mode == selection
                Button { selection = mode } label: {
                    Text(mode.rawValue)
                        .font(.inter(11, isOn ? .semibold : .medium))
                        .foregroundColor(isOn ? Theme.text : Theme.text3)
                        .padding(.horizontal, 8)
                        .frame(height: 19)
                        .background {
                            if isOn {
                                RoundedRectangle(cornerRadius: 5)
                                    .fill(Theme.segmentOn)
                                    .shadow(color: .black.opacity(0.15), radius: 1, y: 1)
                                    .matchedGeometryEffect(id: "thumb", in: namespace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Theme.tile, in: RoundedRectangle(cornerRadius: 7))
        .fixedSize()
    }
}

// MARK: - Simple

private struct SimpleHero: View {
    let snapshot: Snapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(snapshot.quality.headline)
                    .font(.inter(22, .semibold))
                    .foregroundColor(Theme.text)
                    .frame(height: 27)
                Text(snapshot.quality.consequence)
                    .font(.inter(13))
                    .foregroundColor(Theme.text2)
                    .frame(height: 16)
            }
            .lineLimit(1)
            SpeedScale(reading: snapshot.reading)
        }
    }
}

private struct SpeedScale: View {
    let reading: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let width: CGFloat = 304
    private static let gap: CGFloat = 3
    private static let segment = (width - 3 * gap) / 4

    var body: some View {
        let current = reading.map(Band.init(ms:))
        VStack(spacing: 6) {
            HStack {
                Text("Response time").font(.inter(11, .medium)).foregroundColor(Theme.text2)
                Spacer()
                Text("\(seconds) · lower is better").font(.inter(11)).foregroundColor(Theme.text3)
            }
            .frame(height: 13)

            HStack(spacing: Self.gap) {
                ForEach(Band.allCases, id: \.self) { band in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(band.color.opacity(band == current ? 1 : 0.35))
                        .frame(height: band == current ? 10 : 6)
                }
            }
            .frame(height: 10)
            .overlay(alignment: .leading) {
                if let reading, let current {
                    Circle()
                        .fill(.white)
                        .overlay(Circle().stroke(current.color, lineWidth: 3))
                        .frame(width: 14, height: 14)
                        .offset(x: markerX(reading, current) - 7)
                }
            }

            HStack(spacing: Self.gap) {
                ForEach(Band.allCases, id: \.self) { band in
                    Text(band.scaleLabel)
                        .font(.inter(10, band == current ? .semibold : .regular))
                        .foregroundColor(band == current ? band.color : Theme.text3)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 12)
        }
        .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.85), value: reading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Response time")
        .accessibilityValue(current.map { "\($0.scaleLabel), \(seconds)" } ?? "No reading")
    }

    private var seconds: String {
        guard let reading else { return "— sec" }
        return reading < 5 ? "<0.01 sec" : String(format: "%.2f sec", reading / 1000)
    }

    /// Centre of the marker: how far through its own band the reading sits.
    private func markerX(_ ms: Double, _ band: Band) -> CGFloat {
        let bounds: ClosedRange<Double>
        switch band {
        case .fast: bounds = 0...60
        case .ok: bounds = 60...150
        case .slower: bounds = 150...300
        case .slow: bounds = 300...500
        }
        let t = min((ms - bounds.lowerBound) / (bounds.upperBound - bounds.lowerBound), 1)
        return CGFloat(band.rawValue) * (Self.segment + Self.gap) + 7 + t * (Self.segment - 14)
    }
}

private extension Band {
    var scaleLabel: String {
        switch self {
        case .fast: return "Fast"
        case .ok: return "OK"
        case .slower: return "Slow"
        case .slow: return "Very slow"
        }
    }
}

private extension Quality {
    var headline: String {
        switch self {
        case .good: return "Your internet is good"
        case .fair: return "Your internet is so-so"
        case .poor: return "Your internet is struggling"
        case .offline: return "Your internet is down"
        case .unknown: return "Checking your internet"
        }
    }

    var consequence: String {
        switch self {
        case .good: return "Video calls and websites will run smoothly."
        case .fair: return "Video calls may stutter. Websites will be fine."
        case .poor: return "Video calls will drop. Websites will feel slow."
        case .offline: return "Video calls and websites won't connect."
        case .unknown: return "This takes a few seconds."
        }
    }

    var verdict: String {
        switch self {
        case .good: return "Good for video calls"
        case .fair: return "Calls may stutter"
        case .poor: return "Calls will drop"
        case .offline: return "No connection"
        case .unknown: return "Checking…"
        }
    }
}

// MARK: - Details

private struct DetailsReadout: View {
    let snapshot: Snapshot
    let network: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom, spacing: 6) {
                Text(snapshot.reading?.msLabel ?? "—")
                    .font(.mono(44, .medium))
                    .kerning(-2)
                    .foregroundColor(Theme.text)
                    .contentTransition(reduceMotion ? .identity : .numericText())
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: snapshot.reading)
                    .frame(height: 58)
                Text("ms")
                    .font(.mono(15))
                    .foregroundColor(Theme.text2)
                    .padding(.bottom, 9)
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(snapshot.quality.verdict)
                        .font(.inter(12, .medium)).foregroundColor(Theme.text).frame(height: 15)
                    if let network {
                        Text(network)
                            .font(.inter(11)).foregroundColor(Theme.text3).frame(height: 13)
                    }
                }
                .padding(.bottom, 8)
            }
            .lineLimit(1)
            Text("Response time · lower is better")
                .font(.inter(11)).foregroundColor(Theme.text3).frame(height: 13)
        }
    }
}

private struct StatTiles: View {
    let snapshot: Snapshot

    var body: some View {
        let loss = snapshot.lossPct
        HStack(spacing: 8) {
            tile("Jitter", snapshot.jitter.map { "±\(Int($0.rounded()))" })
            tile(
                "Loss 1m", loss.map { "\(Int($0.rounded()))%" },
                color: (loss ?? 0) > PingHistory.lossAlertPct ? Theme.slow : Theme.text
            )
            tile("Avg 3m", snapshot.avg?.msLabel)
        }
    }

    private func tile(_ title: String, _ value: String?, color: Color = Theme.text) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.inter(10, .medium)).foregroundColor(Theme.text3).frame(height: 12)
            Text(value ?? "—").font(.mono(14, .medium)).foregroundColor(color).frame(height: 18)
        }
        .padding(EdgeInsets(top: 8, leading: 10, bottom: 8, trailing: 10))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.tile, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
    }
}

private struct AlertBanner: View {
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.slash")
                .font(.system(size: 11, weight: .medium))
                .frame(width: 14, height: 14)
                .accessibilityHidden(true)
            Text(text).font(.inter(12, .medium)).lineLimit(1)
            Spacer(minLength: 0)
        }
        .foregroundColor(Theme.slow)
        .padding(.horizontal, 10)
        .frame(height: 29)
        .background(Theme.alertBackground, in: RoundedRectangle(cornerRadius: 8))
    }
}
