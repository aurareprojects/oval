import SwiftUI

/// « À suivre » : la file de Music, qui sort sous le lecteur quand la souris passe en bas de l'îlot.
/// Clic : jouer. Balayer vers la droite : « En premier » / « En dernier ». Poignée : glisser pour réordonner.
/// Une pastille marque les titres qu'on a remontés soi-même.
struct UpNextPanel: View {
    @ObservedObject var model: IslandModel
    let side: CGFloat

    static let row: CGFloat = 40

    var body: some View {
        let rows = Array(model.queue.prefix(5))
        VStack(alignment: .leading, spacing: 0) {
            Text("À suivre").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.5))
                .frame(height: 22, alignment: .center)
            ZStack(alignment: .topLeading) {
                if rows.isEmpty {
                    Text("Rien de prévu").font(.system(size: 12)).foregroundStyle(.white.opacity(0.4))
                        .frame(maxWidth: .infinity, minHeight: Self.row)
                }
                ForEach(Array(rows.enumerated()), id: \.element.key) { index, item in
                    UpNextRow(model: model, item: item)
                        .offset(y: place(index, count: rows.count, key: item.key))
                        .zIndex(model.queueDrag?.key == item.key ? 1 : 0)
                }
            }
            .frame(height: Self.row * CGFloat(max(rows.count, 1)), alignment: .topLeading)
        }
        .padding(.horizontal, side)
    }

    /// Hauteur de chaque ligne : sa place, plus l'écart pris pendant qu'on en tire une autre.
    private func place(_ index: Int, count: Int, key: String) -> CGFloat {
        let base = CGFloat(index) * Self.row
        guard let drag = model.queueDrag, let target = model.queueTarget else { return base }
        if drag.key == key {
            let top = -CGFloat(drag.from) * Self.row, bottom = CGFloat(count - 1 - drag.from) * Self.row
            return base + min(max(drag.dy, top), bottom)
        }
        if drag.from < target, index > drag.from, index <= target { return base - Self.row }
        if drag.from > target, index < drag.from, index >= target { return base + Self.row }
        return base
    }
}

private struct UpNextRow: View {
    @ObservedObject var model: IslandModel
    let item: NowQueue.Item

    var body: some View {
        let dragging = model.queueDrag?.key == item.key
        let x = model.queueSwipe?.key == item.key ? model.queueSwipe!.x : (model.queueRevealed == item.key ? IslandModel.swipeWidth : 0)
        let tint = model.track?.tint.map(Color.init(nsColor:)) ?? .white

        ZStack(alignment: .leading) {
            // Derrière la ligne : les deux choix, découverts par le balayage.
            HStack(spacing: 6) {
                action("arrow.up.to.line", "En premier") { model.queueMoveFirst(item); model.queueCloseReveal() }
                action("arrow.down.to.line", "En dernier") { model.queueMoveLast(item); model.queueCloseReveal() }
            }
            .padding(.leading, 2)
            .opacity(min(x / 40, 1))

            HStack(spacing: 10) {
                Artwork(image: item.art.flatMap(NSImage.init(data:)))
                    .frame(width: 30, height: 30)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title).font(.system(size: 12, weight: .medium)).foregroundStyle(.white).lineLimit(1)
                    Text(item.artist).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                }
                Spacer(minLength: 4)
                if model.isMarked(item) {
                    Circle().fill(tint).frame(width: 6, height: 6).help("Remonté par toi")
                }
                if model.queueCanMove {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(dragging ? 0.9 : 0.4))
                        .frame(width: 28, height: UpNextPanel.row).contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0)
                            .onChanged { model.queueDragChanged(item, dy: $0.translation.height) }
                            .onEnded { _ in model.queueDragEnded() })
                }
            }
            .padding(.horizontal, 2)
            .frame(height: UpNextPanel.row)
            .background(Color.black)
            .contentShape(Rectangle())
            .offset(x: x)
            .onTapGesture {
                if model.queueRevealed != nil { model.queueCloseReveal() }
                else if model.queueCanPlay { model.queuePlay(item) }
            }
            .gesture(DragGesture(minimumDistance: 10)
                .onChanged { drag in
                    guard model.queueCanMove, abs(drag.translation.width) > abs(drag.translation.height) || model.queueSwipe != nil else { return }
                    let start: CGFloat = model.queueRevealed == item.key ? IslandModel.swipeWidth : 0
                    model.queueSwipeChanged(item, x: start + drag.translation.width)
                }
                .onEnded { _ in model.queueSwipeEnded() })
        }
        .frame(height: UpNextPanel.row)
        .background(dragging ? Color.white.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .scaleEffect(dragging ? 1.02 : 1)
        .shadow(color: .black.opacity(dragging ? 0.5 : 0), radius: 8, y: 3)
        .animation(dragging ? nil : Theme.open, value: model.queueTarget)
    }

    private func action(_ symbol: String, _ title: String, _ run: @escaping () -> Void) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol).font(.system(size: 10, weight: .semibold))
            Text(title).font(.system(size: 11, weight: .medium))
        }
        .foregroundStyle(.white)
        .frame(width: 66, height: 28)
        .background(.white.opacity(0.16), in: Capsule())
        .contentShape(Capsule())
        .onTapGesture(perform: run)
    }
}
