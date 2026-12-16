import AppKit

Tr.install()      // la langue de l'interface (voir Tr.swift)

// « --check » : la mise à jour vérifie qu'une nouvelle version sait démarrer (voir Updates).
if CommandLine.arguments.contains("--check") { exit(0) }

// « --login » : dit si Mirror s'ouvre au démarrage du Mac (outil de test), puis on quitte.
if CommandLine.arguments.contains("--login") { print(Settings.shared.launchAtLogin); exit(0) }

// « --snapshot » : une image de l'îlot avec de fausses données, puis on quitte (voir Snapshot).
if CommandLine.arguments.contains("--snapshot") { Snapshot.run(CommandLine.arguments) }

// « --demo » : l'îlot se filme pour la vidéo du site (voir Demo.swift).
if CommandLine.arguments.contains("--demo") { Demo.run(CommandLine.arguments) }

// « --audio » : écrit ce que Mirror voit de la chaîne du son (voir AudioQuality), puis on quitte.
if CommandLine.arguments.contains("--audio") {
    let r = AudioReport.read()
    print("sortie:", r.device, r.transport, r.sampleRate, "Hz", r.bits, "bits, volume:", r.volume.map { "\($0)" } ?? "—", "muet:", r.muted)
    print("verdict:", r.verdict(sourceRate: nil, audiophile: false))
    exit(0)
}

// « --queue » : écrit les 6 premiers titres de « À suivre » (outil de test), puis on quitte.
if CommandLine.arguments.contains("--queue") {
    NowQueue.run("list", pictures: false) { state in
        print(state.items.prefix(6).map { "\($0.title) — \($0.artist)" }.joined(separator: "\n"))
        exit(0)
    }
    RunLoop.main.run()
}

// Point d'entrée : une app « accessoire » (sans Dock ni fenêtre normale).
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
Settings.shared.applyDock()
app.run()
