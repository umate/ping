import SwiftUI

/// One square per ping, one row per 20 seconds of clock time.
struct PingGrid: View {
    let rows: [GridRow]
    let newest: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 3) {
            ForEach(rows) { row in
                GridRowView(row: row, newest: newest, reduceMotion: reduceMotion)
                    .transition(reduceMotion ? .identity : .asymmetric(
                        insertion: .move(edge: .bottom).combined(with: .opacity),
                        removal: .move(edge: .top).combined(with: .opacity)
                    ))
            }
        }
        .frame(height: 132, alignment: .bottom)
        // Only a new row moves the grid; new squares never do.
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: rows.first?.id)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Last 3 minutes")
        .accessibilityValue(summary)
    }

    private var summary: String {
        let cells = rows.flatMap(\.cells).compactMap { $0 }
        return "\(cells.count) checks, \(cells.filter { $0 == .lost }.count) with no reply"
    }
}

private struct GridRowView: View {
    let row: GridRow
    let newest: Int?
    let reduceMotion: Bool

    var body: some View {
        HStack(spacing: 0) {
            Text(row.start.clockTime)
                .font(.mono(9))
                .foregroundColor(Theme.text3)
                .frame(width: 52, alignment: .leading)
            HStack(spacing: 3) {
                ForEach(row.cells.indices, id: \.self) { i in
                    Square(
                        cell: row.cells[i], isNewest: row.id + i == newest,
                        reduceMotion: reduceMotion
                    )
                }
            }
            Spacer(minLength: 0)
        }
        .frame(height: 12)
        // Lets the ring sit over the rows above and below.
        .zIndex(newest.map { $0 >= row.id && $0 < row.id + GridRow.seconds } == true ? 1 : 0)
    }
}

private struct Square: View {
    let cell: GridCell?
    let isNewest: Bool
    let reduceMotion: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 2)
        ZStack {
            switch cell {
            case .reply(let band):
                shape.fill(band.color).transition(appear)
            case .lost:
                shape.strokeBorder(Theme.slow, lineWidth: 1.2).transition(appear)
            case nil:
                shape.fill(Theme.slot)
            }
            if isNewest {
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(Theme.text, lineWidth: 2)
                    .padding(-2)
                    .transition(.opacity)
            }
        }
        .frame(width: 9.7, height: 9.7)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: cell)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: isNewest)
        .zIndex(isNewest ? 1 : 0)
    }

    private var appear: AnyTransition {
        reduceMotion ? .identity : .scale(scale: 0.4).combined(with: .opacity)
    }
}

struct GridLegend: View {
    var body: some View {
        HStack(spacing: 5) {
            Text("1 square = 1 s").foregroundColor(Theme.text3)
            Spacer(minLength: 0)
            entry("<60") { $0.fill(Theme.fast) }
            entry("<150") { $0.fill(Theme.ok) }
            entry("<300") { $0.fill(Theme.slower) }
            entry("300+") { $0.fill(Theme.slow) }
            entry("lost") { $0.strokeBorder(Theme.slow, lineWidth: 1.2) }
        }
        .font(.mono(9))
        .frame(height: 12)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func entry(
        _ label: String, swatch: (RoundedRectangle) -> some View
    ) -> some View {
        swatch(RoundedRectangle(cornerRadius: 2)).frame(width: 7, height: 7)
        Text(label).foregroundColor(Theme.text2)
    }
}
