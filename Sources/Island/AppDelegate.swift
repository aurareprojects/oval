import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var island: IslandController?
    private var statusItem: NSStatusItem?
    private var signalSource: DispatchSourceSignal?

    // Arrête aussi le lecteur en arrière-plan.
    func applicationWillTerminate(_ notification: Notification) { island?.stop() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        island = IslandController()

        // « pkill Island » (build.sh) doit quitter proprement, comme le menu.
        signal(SIGTERM, SIG_IGN)
        signalSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        signalSource?.setEventHandler { NSApp.terminate(nil) }
        signalSource?.resume()

        // Petite icône dans la barre des menus : sert surtout à quitter.
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "capsule.fill", accessibilityDescription: "Island")
        let menu = NSMenu()
        menu.addItem(withTitle: "Quitter Island", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }
}
