// swift-tools-version:5.10
// S'ouvre aussi tel quel dans Xcode (Fichier > Ouvrir > ce dossier).
import PackageDescription

let package = Package(
    name: "Island",
    platforms: [.macOS(.v14)],
    targets: [.executableTarget(name: "Island", path: "Sources/Island")]
)
