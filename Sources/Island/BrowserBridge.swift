import Foundation
import Network

/// Parle à l'extension Island de Dia (dossier `dia/`, voir PROTOCOL.md) : elle seule
/// peut mettre en pause une vidéo du navigateur quand une autre app a démarré après.
final class BrowserBridge {
    static let bundle = "company.thebrowser.dia"

    private var listener: NWListener?
    private var extensions: [NWConnection] = []
    private var timer: Timer?

    init() {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: 8768)   // ce Mac seulement
        let options = NWProtocolWebSocket.Options()
        options.autoReplyPing = true
        options.maximumMessageSize = 1024
        // Une page web peut aussi viser 127.0.0.1 : seules les extensions passent.
        options.setClientRequestHandler(.main) { _, headers in
            let ours = headers.contains { $0.name.lowercased() == "origin" && $0.value.hasPrefix("chrome-extension://") }
            return NWProtocolWebSocket.Response(status: ours ? .accept : .reject, subprotocol: nil)
        }
        parameters.defaultProtocolStack.applicationProtocols.insert(options, at: 0)
        listener = try? NWListener(using: parameters)
        listener?.newConnectionHandler = { [weak self] in self?.accept($0) }
        listener?.start(queue: .main)
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in self?.send("ping") }
    }

    /// Demande la pause ; faux si l'extension n'est pas là.
    func pause() -> Bool {
        send("pause")
        return !extensions.isEmpty
    }

    private func accept(_ connection: NWConnection) {
        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let self, let connection else { return }
            switch state {
            case .ready:
                extensions.append(connection)
                OneAtATime.log("extension du navigateur reliée")
                receive(connection)
            case .failed, .cancelled: extensions.removeAll { $0 === connection }
            default: break
            }
        }
        connection.start(queue: .main)
    }

    // On n'attend rien : lire sert à voir la fermeture.
    private func receive(_ connection: NWConnection) {
        connection.receiveMessage { [weak self] data, context, _, error in
            let meta = context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata
            guard error == nil, meta?.opcode != .close, data != nil || meta != nil else { return connection.cancel() }
            self?.receive(connection)
        }
    }

    private func send(_ type: String) {
        let meta = NWProtocolWebSocket.Metadata(opcode: .text)
        let context = NWConnection.ContentContext(identifier: "text", metadata: [meta])
        for connection in extensions {
            connection.send(content: Data("{\"type\":\"\(type)\"}".utf8), contentContext: context,
                            isComplete: true, completion: .idempotent)
        }
    }
}
