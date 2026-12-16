import AppKit
import Security

/// Mise à jour toute seule, depuis les « releases » GitHub. Au lancement (et de temps en temps
/// quand rien ne joue), si une version plus récente existe, on la télécharge, on la vérifie et on
/// se relance. Sécurité : seule une app signée avec LE MÊME certificat que celle-ci est installée,
/// et elle doit d'abord savoir démarrer.
enum Updates {
    static let repository = "aurareprojects/oval"
    private static let feed = URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!
    static var current: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }
    private static var busy = false

    /// `said` : ce qu'il faut répondre quand c'est toi qui demandes (rien pour un contrôle automatique).
    static func check(said: ((String) -> Void)? = nil) {
        guard !busy else { said?("Vérification déjà en cours."); return }
        busy = true
        func end(_ message: String) {
            DispatchQueue.main.async {
                busy = false
                said?(message)
            }
        }
        var request = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("Mirror", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request) { data, _, _ in
            guard let data, let release = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let tag = release["tag_name"] as? String else { return end("Impossible de vérifier pour l'instant.") }
            let version = tag.trimmingCharacters(in: CharacterSet(charactersIn: "v"))
            guard newer(version, than: current) else { return end("Mirror est à jour (\(current)).") }
            let assets = release["assets"] as? [[String: Any]] ?? []
            guard let link = assets.first(where: { $0["name"] as? String == "Oval.zip" })?["browser_download_url"] as? String,
                  let url = URL(string: link) else { return end("La version \(version) n'est pas encore prête.") }
            URLSession.shared.downloadTask(with: url) { file, _, _ in
                guard let file, install(file) else { return end("La mise à jour n'a pas pu s'installer.") }
                end("Version \(version) installée.")
                DispatchQueue.main.async { relaunch() }
            }.resume()
        }.resume()
    }

    private static func newer(_ a: String, than b: String) -> Bool {
        a.compare(b, options: .numeric) == .orderedDescending
    }

    private static func run(_ path: String, _ arguments: [String], seconds: Double = 60) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        let limit = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds, execute: limit)
        process.waitUntilExit()
        limit.cancel()
        return process.terminationStatus == 0
    }

    private static func install(_ archive: URL) -> Bool {
        let files = FileManager.default, target = Bundle.main.bundleURL
        // Ouverte depuis le DMG ou les téléchargements (copie en lecture seule) : on ne touche à rien.
        guard target.pathExtension == "app", !target.path.contains("/AppTranslocation/"),
              files.isWritableFile(atPath: target.deletingLastPathComponent().path),
              let folder = try? files.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                          appropriateFor: target, create: true) else { return false }
        defer { try? files.removeItem(at: folder) }
        // Dans l'archive, l'app garde son ancien nom « Oval.app » : les versions déjà installées la cherchent ainsi.
        let app = folder.appendingPathComponent("Oval.app")
        guard run("/usr/bin/ditto", ["-x", "-k", archive.path, folder.path]), sameSigner(app),
              let version = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?["CFBundleShortVersionString"] as? String,
              newer(version, than: current),                        // jamais de retour en arrière
              run(app.appendingPathComponent("Contents/MacOS/Oval").path, ["--check"], seconds: 15)
        else { return false }
        return (try? files.replaceItemAt(target, withItemAt: app)) != nil
    }

    /// La nouvelle app respecte-t-elle l'exigence de signature de celle-ci (même identifiant, même certificat) ?
    private static func sameSigner(_ app: URL) -> Bool {
        var me: SecCode?, mine: SecStaticCode?, requirement: SecRequirement?, other: SecStaticCode?
        guard SecCodeCopySelf([], &me) == errSecSuccess, let me,
              SecCodeCopyStaticCode(me, [], &mine) == errSecSuccess, let mine,
              SecCodeCopyDesignatedRequirement(mine, [], &requirement) == errSecSuccess, let requirement,
              SecStaticCodeCreateWithPath(app as CFURL, [], &other) == errSecSuccess, let other else { return false }
        let strict = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckNestedCode | kSecCSCheckAllArchitectures)
        return SecStaticCodeCheckValidity(other, strict, requirement) == errSecSuccess
    }

    private static func relaunch() {
        // Un petit script attend notre fin, puis rouvre l'app.
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; open \"$2\"",
                             "sh", "\(getpid())", Bundle.main.bundleURL.path]
        try? process.run()
        NSApp.terminate(nil)
    }
}
