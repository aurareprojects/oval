import SwiftUI

/// La pilule en mode « fichiers » : on glisse un fichier dessus, il part vers le téléphone branché.
struct FilesCard: View {
    @ObservedObject var model: IslandModel

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: model.dropActive ? "arrow.down.circle" : "iphone.and.arrow.forward")
                .font(.system(size: 30, weight: .light))
            Text(headline).font(.system(size: 15, weight: .semibold)).lineLimit(2).multilineTextAlignment(.center)
            if let detail { Text(detail).font(.system(size: 12)).foregroundStyle(.secondary) }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var headline: String {
        if model.dropActive {
            return model.phones.isEmpty ? "Aucun téléphone branché" : "Déposer pour envoyer"
        }
        return model.fileNote ?? ""
    }

    private var detail: String? {
        guard model.dropActive, !model.phones.isEmpty else { return nil }
        return "à " + model.phones.map(\.name).joined(separator: ", ")
    }
}
