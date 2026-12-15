import AppKit

// « --check » : la mise à jour vérifie qu'une nouvelle version sait démarrer (voir Updates).
if CommandLine.arguments.contains("--check") { exit(0) }

// « --snapshot » : une image de l'îlot avec de fausses données, puis on quitte (voir Snapshot).
if CommandLine.arguments.contains("--snapshot") { Snapshot.run(CommandLine.arguments) }

// Point d'entrée : une app « accessoire » (sans Dock ni fenêtre normale).
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
Settings.shared.applyDock()
app.run()
