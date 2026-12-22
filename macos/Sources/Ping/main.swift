import AppKit

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
// Menu bar only — no Dock icon, no menu bar menus of our own.
app.setActivationPolicy(.accessory)
app.run()
