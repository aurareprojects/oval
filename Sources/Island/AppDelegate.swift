import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var island: IslandController?
    var model: IslandModel? { island?.model }
    private var statusItem: NSStatusItem?
    private var signalSource: DispatchSourceSignal?
    private var server: RemoteServer?
    private var pairing: PairingWindow?

    func connectPhone() { pairing?.show() }

    private var updateTimer: Timer?
    @objc private func checkUpdates() {
        Updates.check { message in
            let alert = NSAlert()
            alert.messageText = message
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }
    func forgetPhones() { server?.forgetPhones() }
    func pairedPhones() -> [(id: String, name: String, online: Bool)] { server?.pairedPhones() ?? [] }
    func forgetPhone(_ id: String) { server?.forgetPhone(id) }

    private let preferences = SettingsWindow()
    @objc private func showPreferences() { preferences.show() }

    // Arrête aussi le lecteur en arrière-plan.
    func applicationWillTerminate(_ notification: Notification) { island?.stop() }

    /// Musique en route : un fondu et la pause d'abord (jauge dans l'îlot), puis Mirror se ferme.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let island, island.needsGentleQuit else { return .terminateNow }
        var answered = false
        let reply = { if !answered { answered = true; NSApp.reply(toApplicationShouldTerminate: true) } }
        island.quitGently(then: reply)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: reply)      // jamais bloqué
        return .terminateLater
    }

    // Clic sur l'icône du Dock (si elle y est) : les préférences.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        preferences.show()
        return false
    }

    /// L'app s'appelait « Oval.app » : après sa mise à jour, elle prend son nouveau nom toute seule et se rouvre.
    private func takeNewName() -> Bool {
        let old = Bundle.main.bundleURL
        let new = old.deletingLastPathComponent().appendingPathComponent("Mirror.app")
        let files = FileManager.default
        if UserDefaults.standard.bool(forKey: "loginAfterRename") {
            UserDefaults.standard.removeObject(forKey: "loginAfterRename")
            Settings.shared.launchAtLogin = true
        }
        guard old.lastPathComponent == "Oval.app", !files.fileExists(atPath: new.path),
              !old.path.contains("/AppTranslocation/") else { return false }
        if Settings.shared.launchAtLogin { UserDefaults.standard.set(true, forKey: "loginAfterRename") }
        guard (try? files.moveItem(at: old, to: new)) != nil else { return false }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; open \"$2\"", "sh", "\(getpid())", new.path]
        try? process.run()
        NSApp.terminate(nil)
        return true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if takeNewName() { return }
        island = IslandController()

        // « pkill Island » (build.sh) doit quitter proprement, comme le menu.
        signal(SIGTERM, SIG_IGN)
        signalSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        // Pas `terminate` directement : appelé dans ce bloc de la file principale, la fermeture douce (qui attend
        // des blocs de cette même file pour répondre) ne reprenait jamais la main et Mirror restait coincé à la fermeture.
        signalSource?.setEventHandler { RunLoop.main.perform { NSApp.terminate(nil) } }
        signalSource?.resume()

        // Petite icône dans la barre des menus : sert surtout à quitter.
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "capsule.fill", accessibilityDescription: "Mirror")
        let server = RemoteServer(model: island!.model)
        island!.model.phoneCommand = { [weak server] action, value in server?.commandPhone(action, value) }
        island!.model.onSearchText = { [weak server] q in server?.tellSearch(q) }
        island!.model.phoneQueue = { [weak server] op, fields in server?.queuePhone(op, fields) }
        island!.model.takeFromPhone = { [weak server] phone in server?.pullFromPhone(named: phone) }
        island!.model.sendToPhone = { [weak server] phone in server?.handoffToPhone(phone) }
        self.server = server
        // Une pochette de Deezer arrive : l'îlot se redessine, les téléphones reçoivent la liste avec ses pochettes.
        ArtFetch.onLoad = { [weak server, weak model = island!.model] in
            model?.objectWillChange.send()
            if let server { server.show(server.upNext); server.sendSearch() }
        }
        pairing = PairingWindow(server: server)

        let menu = NSMenu()
        menu.addItem(withTitle: "Préférences…", action: #selector(showPreferences), keyEquivalent: ",").target = self
        menu.addItem(withTitle: "Rechercher une mise à jour", action: #selector(checkUpdates), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quitter Mirror", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item

        // Au lancement, puis toutes les 6 h quand rien ne joue (l'app reste ouverte des jours).
        Updates.check()
        updateTimer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            if self?.model?.track?.isPlaying != true { Updates.check() }
        }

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
