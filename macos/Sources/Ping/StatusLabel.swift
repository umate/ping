import SwiftUI

/// The menu bar indicator. Also used, smaller, as the previews in Menu Bar Display.
struct StatusLabel: View {
    let snapshot: Snapshot
    let display: DisplayMode
    var compact = false

    var body: some View {
        HStack(spacing: compact ? 4 : 6) {
            glyph
            text
        }
        .fixedSize()
        .accessibilityHidden(true)  // the status bar button carries the label
    }

    @ViewBuilder private var glyph: some View {
        switch display {
        case .gridMs, .gridWord, .gridOnly: grid
        case .signalMs:
            SignalBars(
                quality: snapshot.quality,
                heights: compact ? [4, 6, 8, 10] : [4, 6.5, 9.5, 12],
                width: compact ? 2 : 2.5, spacing: 1.5, radius: compact ? 0.5 : 0.7
            )
        case .dotMs:
            Circle().fill(snapshot.quality.color).frame(width: 6, height: 6)
        case .msOnly: EmptyView()
        }
    }

    /// One square per grid row: the last three minutes, oldest at the top left.
    private var grid: some View {
        VStack(spacing: 1) {
            ForEach(0..<3, id: \.self) { y in
                HStack(spacing: 1) {
                    ForEach(0..<3, id: \.self) { x in
                        let index = y * 3 + x
                        let band = index < snapshot.rows.count ? snapshot.rows[index].summary : nil
                        RoundedRectangle(cornerRadius: compact ? 0.5 : 0.8)
                            .fill(band?.color ?? Theme.text3.opacity(0.4))
                            .frame(width: compact ? 3 : 4, height: compact ? 3 : 4)
                    }
                }
            }
        }
    }

    @ViewBuilder private var text: some View {
        switch display {
        case .gridOnly: EmptyView()
        case .gridWord:
            Text(snapshot.quality.label)
                .font(.inter(compact ? 10 : 12, .medium))
                .foregroundColor(Theme.text)
        case .gridMs, .signalMs, .dotMs, .msOnly:
            // Padded so the item keeps its width as digits come and go.
            Text(compact ? milliseconds : padded(milliseconds))
                .font(.mono(compact ? 10 : 12, .medium))
                .foregroundColor(Theme.text)
        }
    }

    private var milliseconds: String {
        guard let ms = snapshot.reading else { return "— ms" }
        return ms >= 999.5 ? String(format: "%.1f s", ms / 1000) : "\(ms.msLabel) ms"
    }

    private func padded(_ text: String) -> String {
        text + String(repeating: "\u{00A0}", count: max(0, "463 ms".count - text.count))
    }
}

struct SignalBars: View {
    let quality: Quality
    var heights: [CGFloat] = [5, 8, 11, 14]
    var width: CGFloat = 3
    var spacing: CGFloat = 2
    var radius: CGFloat = 1

    var body: some View {
        HStack(alignment: .bottom, spacing: spacing) {
            ForEach(heights.indices, id: \.self) { i in
                RoundedRectangle(cornerRadius: radius)
                    .fill(i < quality.filledBars ? quality.color : Theme.text3.opacity(0.35))
                    .frame(width: width, height: heights[i])
            }
        }
    }
}
