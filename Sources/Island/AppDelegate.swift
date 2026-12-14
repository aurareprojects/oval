import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var island: IslandController?
    var model: IslandModel? { island?.model }
    private var statusItem: NSStatusItem?
    private var signalSource: DispatchSourceSignal?
    private var server: RemoteServer?
    private var pairing: PairingWindow?

    @objc private func connectPhone() { pairing?.show() }
    @objc private func forgetPhones() { server?.forgetPhones() }

    private let preferences = SettingsWindow()
    @objc private func showPreferences() { preferences.show() }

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
        let server = RemoteServer(model: island!.model)
        self.server = server
        pairing = PairingWindow(server: server)

        let menu = NSMenu()
        menu.addItem(withTitle: "Connecter mon téléphone…", action: #selector(connectPhone), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Oublier les téléphones", action: #selector(forgetPhones), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Préférences…", action: #selector(showPreferences), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quitter Island", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item

        // « --phone » : ouvre directement la fenêtre d'appairage.
        if CommandLine.arguments.contains("--phone") { pairing?.show() }
        if let i = CommandLine.arguments.firstIndex(of: "--preferences") {
            if i + 1 < CommandLine.arguments.count { Settings.shared.page = CommandLine.arguments[i + 1] }
            preferences.show()
        }
        // « --login » : active une fois « Ouvrir au démarrage » (réglable dans les préférences).
        if CommandLine.arguments.contains("--login") { Settings.shared.launchAtLogin = true }
    }
}
