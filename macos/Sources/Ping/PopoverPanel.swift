import AppKit
import SwiftUI

/// A borderless window that takes key focus without activating the app.
final class PopoverPanel: NSPanel {
    init(rootView: some View, size: NSSize) {
        super.init(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        level = .popUpMenu
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false  // SwiftUI draws it, so it follows the animated shape
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        setAccessibilityLabel("Ping")
        let hosting = NSHostingView(rootView: rootView)
        hosting.sizingOptions = []
        contentView = hosting
    }

    override var canBecomeKey: Bool { true }

    /// The shadow margins may hang off-screen; don't let AppKit push the window back.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}
