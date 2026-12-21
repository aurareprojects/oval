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
        if window == nil {
            let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "Connecter mon téléphone"
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.contentViewController = NSHostingController(rootView: PairingView(server: server))
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { server.stopPairing() }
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
                Text(tr("Téléphone connecté ✓")).font(.title3)
                Button("Connecter un autre téléphone") { server.startPairing() }
            }
        }
        .padding(28)
        .frame(width: 320)
    }

    private func qrCode(_ text: String) -> NSImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        guard let output = filter.outputImage,
              let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return NSImage(cgImage: image, size: output.extent.size)
    }
}
