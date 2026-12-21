import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI

/// Fenêtre « Connecter mon téléphone » : QR code et code à 6 chiffres.
final class PairingWindow: NSObject, NSWindowDelegate {
    private let server: RemoteServer
    private var window: NSWindow?

    init(server: RemoteServer) { self.server = server }

    func show() {
        server.startPairing()
        server.pairingOpen = true
        if window == nil {
            // Pas de barre grise : le fond continue jusqu'en haut, les trois boutons restent.
            let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "Connecter mon téléphone"
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.appearance = NSAppearance(named: .darkAqua)
            w.backgroundColor = NSColor(red: 0.03, green: 0.03, blue: 0.04, alpha: 1)
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.contentViewController = NSHostingController(rootView: PairingView(server: server))
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { server.pairingOpen = false; server.stopPairing() }
}

struct PairingView: View {
    @ObservedObject var server: RemoteServer

    var body: some View {
        VStack(spacing: 14) {
            if let pin = server.pin, let ip = RemoteServer.address {
                let address = "http://\(ip):\(RemoteServer.port)/"
                if let code = qrCode(address + "#pin=" + pin + "&key=" + (server.fingerprint ?? "")) {
                    Image(nsImage: code).interpolation(.none).resizable()
                        .frame(width: 200, height: 200)
                        .padding(12).background(.white).clipShape(RoundedRectangle(cornerRadius: 14))
                }
                Text("Scanne ce code avec ton téléphone\n(même Wi-Fi que le Mac)").multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text(address).font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary)
                Text(pin).font(.system(size: 30, weight: .semibold, design: .monospaced))
                Text(tr("Valable 10 minutes, une seule fois.")).font(.caption).foregroundStyle(.secondary)
                // Adresse tapée à la main sur le téléphone : il demande de comparer cette empreinte avec celle qu'il montre.
                if let print = server.fingerprint, print.count >= 16 {
                    VStack(spacing: 2) {
                        Text(tr("Empreinte de ce Mac")).font(.caption).foregroundStyle(.secondary)
                        Text(stride(from: 0, to: 16, by: 4).map { i in String(print.dropFirst(i).prefix(4)).uppercased() }.joined(separator: " "))
                            .font(.system(size: 13, design: .monospaced))
                    }.padding(.top, 4)
                }
            } else if RemoteServer.address == nil {
                Text(tr("Le Mac n'est connecté à aucun réseau."))
            } else {
                // Confirmation : une grande pastille avec une coche, un titre, une phrase, et le bouton discret.
                ZStack {
                    Circle().fill(LinearGradient(colors: [Color(red: 0.55, green: 0.36, blue: 0.96), Color(red: 0.30, green: 0.11, blue: 0.58)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 84, height: 84)
                        .shadow(color: Color(red: 0.55, green: 0.36, blue: 0.96).opacity(0.5), radius: 18)
                    Image(systemName: "checkmark").font(.system(size: 34, weight: .bold)).foregroundStyle(.white)
                }
                .padding(.top, 14)
                Text(tr("Téléphone connecté")).font(.system(size: 20, weight: .semibold))
                Text(tr("Mirror est prêt : musique, notifications et fichiers entre ton Mac et ton téléphone."))
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                Button(tr("Connecter un autre téléphone")) { server.startPairing() }
                    .buttonStyle(.link).padding(.top, 6)
            }
        }
        .padding(.horizontal, 28).padding(.top, 44).padding(.bottom, 28)
        .frame(width: 340)
        .background(
            ZStack {
                Color(red: 0.03, green: 0.03, blue: 0.04)
                RadialGradient(colors: [Color(red: 0.42, green: 0.27, blue: 0.80).opacity(0.55), .clear],
                               center: UnitPoint(x: 0.5, y: 0.0), startRadius: 4, endRadius: 330)
            }.ignoresSafeArea()
        )
        .preferredColorScheme(.dark)
    }

    private func qrCode(_ text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        guard let output = filter.outputImage,
              let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return NSImage(cgImage: image, size: output.extent.size)
    }
}
