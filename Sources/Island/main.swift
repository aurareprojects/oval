import AppKit

// Point d'entrée : une app « accessoire » (sans Dock ni fenêtre normale).
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
