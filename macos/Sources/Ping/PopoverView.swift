import SwiftUI

/// The popover and its submenus. They share one transparent window (see `PopoverPanel`),
/// so height changes and submenus animate in SwiftUI without resizing a window.
struct PopoverView: View {
    static let width: CGFloat = 340
    /// Room around the popover for its shadow and, on the left, a submenu.
    static let insets = EdgeInsets(top: 0, leading: 316, bottom: 80, trailing: 60)
    static let windowSize = CGSize(
        width: insets.leading + width + insets.trailing, height: 638 + insets.bottom
    )

    @ObservedObject var model: PingModel
    let onCustomHost: () -> Void
    let onCheckForUpdates: () -> Void
    let onClose: () -> Void

    @State private var submenu: Submenu?
    @State private var hover: Hover?
    @State private var isShown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Where the pointer last was. A new value each time, so re-entering a row counts.
    private struct Hover: Equatable {
        let id = UUID()
        let submenu: Submenu?
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Clicks beside the popover but inside its window.
            Color.clear.contentShape(Rectangle()).onTapGesture(perform: onClose)
            popover
                .overlay(alignment: .bottomLeading) { submenuOverlay }
                .padding(Self.insets)
                .offset(y: isShown || reduceMotion ? 0 : -8)
        }
        .frame(width: Self.windowSize.width, height: Self.windowSize.height, alignment: .topLeading)
        .onAppear { withAnimation(.easeOut(duration: 0.18)) { isShown = true } }
        .background {
            // Esc, as a shortcut: onExitCommand needs a focused view and there isn't one.
            Button("Close") { submenu == nil ? onClose() : show(nil) }
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .accessibilityHidden(true)
        }
        // A short pause lets the pointer cross other rows on its way to a submenu.
        .task(id: hover) {
            guard let hover, hover.submenu != submenu else { return }
            try? await Task.sleep(nanoseconds: 120_000_000)
            if !Task.isCancelled { show(hover.submenu) }
        }
    }

    private var popover: some View {
        VStack(spacing: 0) {
            StatusSection(model: model)
            Rectangle().fill(Theme.divider).frame(height: 1)
            MenuSection(
                model: model, openSubmenu: submenu,
                onHover: { hover = Hover(submenu: $0) }, onOpen: { show($0) },
                onCheckForUpdates: onCheckForUpdates
            )
        }
        .padding(EdgeInsets(top: 16, leading: 8, bottom: 8, trailing: 8))
        .frame(width: Self.width)
        .panelBackground(cornerRadius: 18, shadowRadius: 25, shadowY: 20)
    }

    /// Opens to the left, level with its row, but never below the popover's bottom edge.
    @ViewBuilder private var submenuOverlay: some View {
        if let submenu {
            SubmenuPanel(
                model: model, submenu: submenu, onCustomHost: onCustomHost, onDone: { show(nil) }
            )
            .onHover { if $0 { hover = Hover(submenu: submenu) } }
            .id(submenu)
            .alignmentGuide(.bottom) { $0.height + max(0, submenu.rowTop + 6 - $0.height) }
            .offset(x: -256)
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(x: 6)))
        }
    }

    private func show(_ next: Submenu?) {
        withAnimation(.easeOut(duration: 0.14)) { submenu = next }
    }
}

extension View {
    /// Native popover material under the design's tint, with its hairline and shadow.
    func panelBackground(cornerRadius: CGFloat, shadowRadius: CGFloat, shadowY: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return background {
            ZStack {
                // Shadow only outside the panel, or it would darken the material.
                shape.fill(.black)
                    .shadow(color: .black.opacity(0.33), radius: shadowRadius, y: shadowY)
                    .mask {
                        Rectangle().padding(-100)
                            .overlay(shape.blendMode(.destinationOut))
                            .compositingGroup()
                    }
                PopoverMaterial(cornerRadius: cornerRadius)
                shape.fill(Theme.popBackground)
                shape.strokeBorder(Theme.popStroke, lineWidth: 1)
            }
        }
    }
}

private struct PopoverMaterial: NSViewRepresentable {
    let cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        // A stretchable mask: behind-window blur ignores SwiftUI's clipShape.
        let side = cornerRadius * 2 + 1
        let mask = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(
            top: cornerRadius, left: cornerRadius, bottom: cornerRadius, right: cornerRadius
        )
        mask.resizingMode = .stretch
        view.maskImage = mask
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
