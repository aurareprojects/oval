import SwiftUI

/// « À suivre » : la file de Music, qui sort sous le lecteur quand la souris passe en bas de l'îlot.
/// Un clic joue le titre ; la flèche le met juste après le titre en cours.
struct UpNextPanel: View {
    @ObservedObject var model: IslandModel
    let side: CGFloat

    static let row: CGFloat = 38

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("À suivre").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.5))
                .frame(height: 22, alignment: .center)
            if model.queue.isEmpty {
                Text("Rien de prévu").font(.system(size: 12)).foregroundStyle(.white.opacity(0.4))
                    .frame(maxWidth: .infinity, minHeight: Self.row)
            }
            ForEach(Array(model.queue.prefix(5)), id: \.key) { item in
                UpNextRow(model: model, item: item)
            }
        }
        .padding(.horizontal, side)
    }
}

private struct UpNextRow: View {
    @ObservedObject var model: IslandModel
    let item: NowQueue.Item

    var body: some View {
        HStack(spacing: 9) {
            Artwork(image: item.art.flatMap(NSImage.init(data:)))
                .frame(width: 28, height: 28)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.system(size: 12, weight: .medium)).foregroundStyle(.white).lineLimit(1)
                Text(item.artist).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
            }
            Spacer(minLength: 4)
            if model.queueCanMove {
                Image(systemName: "text.line.first.and.arrowtriangle.forward")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
                    .frame(width: 26, height: 26).contentShape(Rectangle())
                    .help("Jouer ensuite")
                    .onTapGesture { model.queueMoveNext(item) }
            }
        }
        .frame(height: UpNextPanel.row)
        .contentShape(Rectangle())
        .onTapGesture { if model.queueCanPlay { model.queuePlay(item) } }
    }
}
