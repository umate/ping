import SwiftUI

enum Submenu: String {
    case target = "Ping Target"
    case display = "Menu Bar Display"
    case appearance = "Appearance"

    /// Distance from the popover's bottom edge to the top of the row that opens it.
    var rowTop: CGFloat {
        switch self {
        case .target: return 215
        case .display: return 187
        case .appearance: return 159
        }
    }
}

/// The menu rows under the grid.
struct MenuSection: View {
    @ObservedObject var model: PingModel
    let openSubmenu: Submenu?
    /// The pointer moved onto a row; nil for rows without a submenu.
    let onHover: (Submenu?) -> Void
    let onOpen: (Submenu) -> Void
    let onCheckForUpdates: () -> Void
    @State private var copied = false

    var body: some View {
        VStack(spacing: 0) {
            submenuRow(.target, value: model.targetName)
            submenuRow(.display, value: model.display.label)
            submenuRow(.appearance, value: model.appearance.rawValue)
            if model.canManageLoginItem {
                MenuRow(onHover: { onHover(nil) }) {
                    model.setLaunchAtLogin(!model.launchAtLogin)
                } content: {
                    title("Launch at Login")
                    Spacer()
                    SwitchShape(isOn: model.launchAtLogin)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Launch at Login")
                .accessibilityValue(model.launchAtLogin ? "On" : "Off")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { model.setLaunchAtLogin(!model.launchAtLogin) }
            }
            Rectangle().fill(Theme.divider).frame(height: 1)
                .padding(.horizontal, 10).padding(.vertical, 5)
            MenuRow(onHover: { onHover(nil) }, action: copy) {
                title("Copy Diagnostics")
                Spacer()
                detail(copied ? "Copied" : "⌘C")
            }
            .keyboardShortcut("c")
            MenuRow(onHover: { onHover(nil) }, action: onCheckForUpdates) {
                title("Check for Updates…")
                Spacer()
            }
            MenuRow(onHover: { onHover(nil) }) { NSApp.terminate(nil) } content: {
                title("Quit Ping")
                Spacer()
                detail("⌘Q")
            }
            .keyboardShortcut("q")
        }
        .padding(.top, 6)
    }

    private func submenuRow(_ submenu: Submenu, value: String) -> some View {
        MenuRow(
            isHighlighted: openSubmenu == submenu,
            onHover: { onHover(submenu) }, action: { onOpen(submenu) }
        ) {
            title(submenu.rawValue)
            Spacer()
            detail(value).lineLimit(1).truncationMode(.middle)
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundColor(Theme.text3)
                .frame(width: 13, height: 13)
        }
    }

    private func title(_ text: String) -> some View {
        Text(text).font(.inter(13)).foregroundColor(Theme.text).fixedSize()
    }

    private func detail(_ text: String) -> some View {
        Text(text).font(.inter(12)).foregroundColor(Theme.text3)
    }

    private func copy() {
        model.copyDiagnostics()
        withAnimation(.easeOut(duration: 0.15)) { copied = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            withAnimation(.easeOut(duration: 0.15)) { copied = false }
        }
    }
}

/// A clickable row with the shared hover highlight.
private struct MenuRow<Content: View>: View {
    var isHighlighted = false
    var height: CGFloat = 28
    var inset: CGFloat = 10
    var spacing: CGFloat = 6
    var onHover: () -> Void = {}
    let action: () -> Void
    @ViewBuilder let content: Content
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: spacing) { content }
                .padding(.horizontal, inset)
                .frame(height: height)
                .background(
                    isHovered || isHighlighted ? Theme.hover : .clear,
                    in: RoundedRectangle(cornerRadius: 6)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover {
            isHovered = $0
            if $0 { onHover() }
        }
    }
}

private struct SwitchShape: View {
    let isOn: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Capsule()
            .fill(isOn ? Theme.toggle : Theme.text3.opacity(0.5))
            .frame(width: 28, height: 16)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle().fill(.white).frame(width: 12, height: 12).padding(2)
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: isOn)
    }
}

// MARK: - Submenus

struct SubmenuPanel: View {
    @ObservedObject var model: PingModel
    let submenu: Submenu
    let onCustomHost: () -> Void
    let onDone: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            switch submenu {
            case .target: targets
            case .display: displays
            case .appearance: appearances
            }
        }
        .padding(6)
        .frame(width: 250)
        .panelBackground(cornerRadius: 12, shadowRadius: 16, shadowY: 12)
        .onAppear { if submenu == .target { model.startProbes() } }
        .onDisappear { if submenu == .target { model.stopProbes() } }
    }

    @ViewBuilder private var targets: some View {
        section("Public DNS")
        ForEach(Preferences.presetTargets, id: \.host) { target in
            targetOption(target.name, host: target.host)
        }
        divider
        if let gateway = model.gateway {
            section("Local")
            targetOption("Router", host: gateway)
            divider
        }
        option(
            "Custom Host…", subtitle: model.isCustomHost ? model.host : nil,
            isOn: model.isCustomHost, action: onCustomHost
        )
    }

    private func targetOption(_ name: String, host: String) -> some View {
        option(name, subtitle: host, isOn: model.host == host) {
            model.switchTo(host: host)
            onDone()
        } trailing: {
            if let ms = model.typical(host) {
                Text("\(ms.msLabel) ms").font(.mono(11)).foregroundColor(Band(ms: ms).color)
            } else {
                Text("—").font(.mono(11)).foregroundColor(Theme.text3)
            }
        }
    }

    private var displays: some View {
        ForEach(DisplayMode.allCases, id: \.self) { display in
            MenuRow(height: 32, inset: 8, spacing: 8) {
                model.display = display
                onDone()
            } content: {
                check(model.display == display)
                StatusLabel(snapshot: model.snapshot, display: display, compact: true)
                    .frame(width: 84, height: 20)
                    .background(Theme.tile, in: RoundedRectangle(cornerRadius: 5))
                Text(display.label).font(.inter(13)).foregroundColor(Theme.text)
                Spacer(minLength: 0)
            }
            .accessibilityAddTraits(model.display == display ? .isSelected : [])
        }
    }

    @ViewBuilder private var appearances: some View {
        ForEach(AppearanceMode.allCases, id: \.self) { mode in
            option(
                mode.rawValue, subtitle: mode == .system ? "follows macOS" : nil,
                isOn: model.appearance == mode
            ) {
                model.appearance = mode
                onDone()
            }
            if mode == .system { divider }
        }
    }

    private func option(
        _ title: String, subtitle: String?, isOn: Bool, action: @escaping () -> Void,
        @ViewBuilder trailing: () -> some View = { EmptyView() }
    ) -> some View {
        MenuRow(
            height: subtitle == nil ? 28 : 42, inset: 8, spacing: 8, action: action
        ) {
            check(isOn)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.inter(13)).foregroundColor(Theme.text).frame(height: 16)
                if let subtitle {
                    Text(subtitle).font(.mono(10)).foregroundColor(Theme.text3)
                        .lineLimit(1).truncationMode(.middle).frame(height: 13)
                }
            }
            Spacer(minLength: 0)
            trailing()
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func check(_ isOn: Bool) -> some View {
        Image(systemName: "checkmark")
            .font(.system(size: 10, weight: .medium))
            .foregroundColor(Theme.text)
            .opacity(isOn ? 1 : 0)
            .frame(width: 12, height: 12)
            .accessibilityHidden(true)
    }

    private func section(_ title: String) -> some View {
        Text(title)
            .font(.inter(10, .semibold))
            .foregroundColor(Theme.text3)
            .frame(maxWidth: .infinity, minHeight: 12, maxHeight: 12, alignment: .leading)
            .padding(EdgeInsets(top: 6, leading: 8, bottom: 2, trailing: 8))
    }

    private var divider: some View {
        Rectangle().fill(Theme.divider).frame(height: 1)
            .padding(.horizontal, 8).padding(.vertical, 5)
    }
}
