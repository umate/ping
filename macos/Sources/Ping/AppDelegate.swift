import AppKit
import Combine
import Sparkle
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let model = PingModel()
    /// Checks SUFeedURL daily (once the user agrees) and installs updates signed with Ping's key.
    private let updater = SPUStandardUpdaterController(
        startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil
    )
    private var statusItem: NSStatusItem!
    private var statusLabel: StatusLabelHost!
    private var panel: PopoverPanel?
    private var clickMonitor: Any?
    private var subscriptions: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusLabel = StatusLabelHost(rootView: StatusLabel(
            snapshot: model.snapshot, display: model.display
        ))
        if let button = statusItem.button {
            button.addSubview(statusLabel)
            button.target = self
            button.action = #selector(togglePopover)
            button.sendAction(on: [.leftMouseDown, .rightMouseDown])
        }

        // objectWillChange fires before the value lands, hence the hop.
        model.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.modelChanged() }
            .store(in: &subscriptions)
        modelChanged()
        model.start()

        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(handleWake),
            name: NSWorkspace.didWakeNotification, object: nil
        )
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.stop()
    }

    @objc private func handleWake() {
        model.handleWake()
    }

    private func modelChanged() {
        panel?.appearance = model.appearance.nsAppearance
        guard let button = statusItem.button else { return }
        statusLabel.rootView = StatusLabel(snapshot: model.snapshot, display: model.display)
        let size = statusLabel.fittingSize
        let length = size.width + 16
        if statusItem.length != length { statusItem.length = length }
        statusLabel.frame = NSRect(
            x: 8, y: ((button.bounds.height - size.height) / 2).rounded(),
            width: size.width, height: size.height
        )
        let summary = "\(model.snapshot.quality.label) · \(model.targetName)"
        button.toolTip = summary
        button.setAccessibilityLabel("Ping, \(summary)")
    }

    // MARK: - Popover

    @objc private func togglePopover() {
        panel == nil ? openPopover() : closePopover()
    }

    private func openPopover() {
        guard let button = statusItem.button, let anchor = button.window,
              let screen = anchor.screen ?? NSScreen.main
        else { return }
        model.prepareForDisplay()

        let size = PopoverView.windowSize
        let panel = PopoverPanel(
            rootView: PopoverView(
                model: model,
                onCustomHost: { [weak self] in self?.promptCustomHost() },
                onCheckForUpdates: { [weak self] in
                    self?.closePopover()
                    self?.updater.checkForUpdates(nil)
                },
                onClose: { [weak self] in self?.closePopover() }
            ),
            size: size
        )
        panel.appearance = model.appearance.nsAppearance
        panel.delegate = self

        let visible = screen.visibleFrame
        let centred = anchor.frame.midX - PopoverView.width / 2
        let left = max(visible.minX + 8, min(centred, visible.maxX - PopoverView.width - 8))
        panel.setFrameOrigin(NSPoint(
            x: left - PopoverView.insets.leading, y: anchor.frame.minY - 6 - size.height
        ))
        self.panel = panel
        fade(panel, from: 0, to: 1)
        panel.makeKeyAndOrderFront(nil)
        // After the click's own tracking, which would clear it.
        DispatchQueue.main.async { button.highlight(self.panel != nil) }

        clickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            // The status item toggles itself; closing here too would reopen it.
            if !anchor.frame.contains(NSEvent.mouseLocation) { self?.closePopover() }
        }
    }

    private func closePopover() {
        guard let panel else { return }
        self.panel = nil
        panel.delegate = nil
        clickMonitor.map(NSEvent.removeMonitor)
        clickMonitor = nil
        statusItem.button?.highlight(false)
        model.stopProbes()
        fade(panel, from: 1, to: 0) {
            panel.orderOut(nil)
            panel.contentView = nil
        }
    }

    private func fade(
        _ panel: NSPanel, from: CGFloat, to: CGFloat, then done: @escaping () -> Void = {}
    ) {
        panel.alphaValue = from
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.14
            panel.animator().alphaValue = to
        }, completionHandler: done)
    }

    func windowDidResignKey(_ notification: Notification) {
        closePopover()
    }

    private func promptCustomHost() {
        closePopover()
        let alert = NSAlert()
        alert.messageText = "Ping Target"
        alert.informativeText = "Hostname or IPv4 address to ping once per second."
        alert.addButton(withTitle: "Use")
        alert.addButton(withTitle: "Cancel")
        alert.window.appearance = model.appearance.nsAppearance

        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        field.stringValue = model.host
        field.placeholderString = "1.1.1.1"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field

        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let host = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else { return }
        model.switchTo(host: host)
    }
}

/// Lets clicks through to the status bar button underneath.
private final class StatusLabelHost: NSHostingView<StatusLabel> {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
