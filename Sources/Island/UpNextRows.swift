import SwiftUI

// « À suivre » : les lignes (file, résultat de recherche, « Précédemment ») et leurs boutons.

/// Les pochettes de la liste, décodées une seule fois par titre.
enum QueueArt {
    private static var cache: [String: NSImage] = [:]

    static func image(_ item: NowQueue.Item) -> NSImage? {
        guard let data = ArtFetch.data(for: item) else { return nil }
        let key = "\(item.track)|\(data.count)"
        if let image = cache[key] { return image }
        guard let image = NSImage(data: data) else { return nil }
        if cache.count > 200 { cache = [:] }
        cache[key] = image
        return image
    }
}

struct UpNextRow: View {
    @ObservedObject var model: IslandModel
    let item: NowQueue.Item

    var body: some View {
        let dragging = model.queueDrag?.key == item.key
        let buttons: CGFloat = model.swipeButtons
        let width = buttons * Tokens.action + (buttons - 1) * Tokens.actionGap + UpNextPanel.rowPad
        let x = model.queueRowX(item.key, width: width)
        let tint = model.track?.tint.map(Color.init(nsColor:)) ?? .white

        ZStack(alignment: .leading) {
            // Derrière la ligne : les deux choix, découverts par le balayage.
            HStack(spacing: Tokens.actionGap) {
                // Déjà en premier : c'est « En dernier » qui devient le bouton blanc.
                // Déjà en tête ET épinglé (pastille) : plus haut est impossible. Juste à la suite sans pastille, « En premier » la valide.
                let first = model.queue.first?.key == item.key && model.isMarked(item)
                if !model.spotified {
                    QueueAction(next: true, primary: !first, armed: !first && x >= width + Tokens.armPull, help: tr(Tokens.first)) { model.queueMoveFirst(item); model.queueCloseReveal() }
                        .opacity(first ? 0.4 : 1).allowsHitTesting(!first)
                }
                QueueAction(next: false, primary: first || model.spotified, armed: model.spotified && x >= width + Tokens.armPull, help: tr(Tokens.last)) { model.queueMoveLast(item); model.queueCloseReveal() }
                if model.canShowQueue {
                    LaunchAction(kind: "mix", help: tr("Lancer le mix")) { model.queueCloseReveal(); model.queueLaunch(item, kind: "mix") }
                    LaunchAction(kind: "album", help: tr("Lancer l’album")) { model.queueCloseReveal(); model.queueLaunch(item, kind: "album") }
                }
            }
            .padding(.leading, UpNextPanel.rowPad)   // alignés sur la pochette
            .opacity(min(max(x, 0) / 40, 1))

            // Balayée vers la gauche : la corbeille. Elle s'étire avec le doigt, et rougit quand lâcher suffit à retirer le titre.
            if x < 0 {
                let armed = -x >= IslandModel.removeAt
                Image(systemName: "trash.fill").font(.system(size: 12, weight: .medium)).foregroundStyle(.white)
                    .frame(width: Tokens.action, height: Tokens.action)
                    .frame(width: max(Tokens.action, -x - UpNextPanel.rowPad))
                    .background(armed ? Color.red : Color.white.opacity(0.25), in: Capsule())
                    .contentShape(Capsule())
                    .onTapGesture { model.queueCloseReveal(); model.queueRemove(item) }
                    .opacity(min(-x / 30, 1))
                    .animation(.spring(response: 0.3, dampingFraction: 0.7), value: -x >= IslandModel.removeAt)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.trailing, UpNextPanel.rowPad)
            }

            HStack(spacing: 10) {
                // Même image à chaque dessin (sinon SwiftUI la prend pour une nouvelle et la fond en fondu : les
                // pochettes « clignotaient » au relâcher d'un balayage), (sans la figer : la figer détachait la pochette de sa ligne pendant le balayage).
                Artwork(image: QueueArt.image(item))
                    .frame(width: Tokens.cover, height: Tokens.cover)
                    .clipShape(RoundedRectangle(cornerRadius: Tokens.coverRadius, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title).font(.system(size: Tokens.title, weight: .medium)).foregroundStyle(.white).lineLimit(1)
                    Text(item.artist).font(.system(size: Tokens.subtitle)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                }
                Spacer(minLength: 4)
                if model.isMarked(item) {
                    Circle().fill(tint).frame(width: Tokens.dot, height: Tokens.dot).help("Remonté par toi")
                }
                if model.queueCanMove {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(dragging ? 0.9 : 0.4))
                        .frame(width: Tokens.grip, height: UpNextPanel.row, alignment: .trailing).contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                            .onChanged { model.queueDragChanged(item, dy: $0.translation.height) }
                            .onEnded { _ in model.queueDragEnded() })
                }
            }
            .padding(.horizontal, UpNextPanel.rowPad)   // du noir de chaque côté : balayée, la ligne recouvre proprement les icônes
            .frame(height: UpNextPanel.row)
            // Soulevée, c'est la ligne qui s'éclaire : un fond derrière elle se verrait autour de la corbeille.
            .background(RoundedRectangle(cornerRadius: dragging ? 12 : 0, style: .continuous).fill(dragging ? Color(white: 0.11) : Color.black))
            .contentShape(Rectangle())
            .offset(x: x)
            .onTapGesture {
                if model.queueRevealed != nil { model.queueCloseReveal() }
                else if model.queueCanPlay { model.queuePlay(item) }
            }
            .gesture(DragGesture(minimumDistance: 10)
                .onChanged { drag in
                    guard model.queueCanSwipe, abs(drag.translation.width) > abs(drag.translation.height) || model.queueSwipe != nil else { return }
                    model.queueSwipeChanged(item.key, drag: drag.translation.width, width: width)
                }
                .onEnded { _ in model.queueSwipeEnded() })
        }
        .frame(height: UpNextPanel.row)
        .clipShape(RoundedRectangle(cornerRadius: dragging ? 12 : 0, style: .continuous))
        .scaleEffect(dragging ? 1.02 : 1)
        .shadow(color: .black.opacity(dragging ? 0.5 : 0), radius: 8, y: 3)
        .animation(dragging ? nil : Theme.open, value: model.queueTarget)
    }
}

/// Rond avec le dessin de la télécommande : des lignes et une flèche (vers le haut : en premier ; vers le bas : en dernier).
/// Le premier (« En premier ») est blanc, le second (« En dernier ») gris : on les distingue d'un coup d'œil.
struct QueueAction: View {
    let next: Bool
    /// Blanc (le choix principal) ou gris. Sans précision : « En premier » est le blanc.
    var primary: Bool? = nil
    /// La ligne est tirée jusqu'au bout : lâcher fera ce bouton, qui s'irise.
    var armed = false
    let help: String, run: () -> Void

    /// Les couleurs irisées d'aurare.
    private static let shiny = LinearGradient(colors: [0xDCC3F6, 0xC7CDF8, 0xC2E9F0, 0xD3F1C8, 0xF1EDBF, 0xF7D9BD].map {
        Color(red: Double($0 >> 16) / 255, green: Double($0 >> 8 & 255) / 255, blue: Double($0 & 255) / 255)
    }, startPoint: .topLeading, endPoint: .bottomTrailing)

    var body: some View {
        QueueGlyph(next: next)
            .stroke(primary ?? next ? Color.black : Color.white, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            .frame(width: 24, height: 24)
            .scaleEffect(0.66)
            .frame(width: Tokens.action, height: Tokens.action)
            .background(primary ?? next ? Color.white : Color.white.opacity(0.25), in: Circle())
            .overlay { if armed { Circle().fill(Self.shiny).overlay(QueueGlyph(next: next).stroke(Color.black, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)).frame(width: 24, height: 24).scaleEffect(0.66)).transition(.opacity) } }
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: armed)
            .contentShape(Circle())
            .help(help)
            .onTapGesture(perform: run)
    }
}

/// Les deux dessins de la télécommande (grille de 24 points).
struct QueueGlyph: Shape {
    let next: Bool
    func path(in rect: CGRect) -> Path {
        let k = rect.width / 24
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * k, y: rect.minY + y * k) }
        var path = Path()
        func line(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) { path.move(to: point(x1, y1)); path.addLine(to: point(x2, y2)) }
        if next {
            line(4, 13, 13, 13); line(4, 18, 13, 18); line(4, 8, 10, 8)
            line(17.5, 18, 17.5, 7); path.move(to: point(14.5, 10)); path.addLine(to: point(17.5, 6.5)); path.addLine(to: point(20.5, 10))
        } else {
            line(4, 6, 13, 6); line(4, 11, 13, 11); line(4, 16, 10, 16)
            line(17.5, 6, 17.5, 17); path.move(to: point(14.5, 14)); path.addLine(to: point(17.5, 17.5)); path.addLine(to: point(20.5, 14))
        }
        return path
    }
}

/// La barre de recherche : on tape, les résultats remplacent la liste. Même dessin que sur le téléphone
/// (coins peu arrondis, plus haute qu'une ligne).
struct QueueSearchField: View {
    @ObservedObject var model: IslandModel

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.4))
            TextField(tr(Tokens.searchPlaceholder), text: $model.searchText)
                .textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(.white)
                .onExitCommand { model.searchReset(); NSApp.keyWindow?.makeFirstResponder(nil) }
            if model.searching {
                Button { model.searchReset() } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(.white.opacity(0.4))
                }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(maxHeight: .infinity)
        .background(Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: Tokens.fieldRadius, style: .continuous))
    }
}

/// Un résultat. Balayer vers la droite : « En premier » / « En dernier », comme dans la file.
/// Le « + » à droite l'ajoute à la suite en un clic.
struct SearchRow: View {
    @ObservedObject var model: IslandModel
    let hit: Search.Hit

    var body: some View {
        let added = model.searchAdded.contains(hit.key)
        let album = Search.isAlbum(hit.key)
        let tint = model.track?.tint.map(Color.init(nsColor:)) ?? .white
        let buttons: CGFloat = model.swipeButtons
        let width = buttons * Tokens.action + (buttons - 1) * Tokens.actionGap + UpNextPanel.rowPad
        let x = model.queueRowX(hit.key, width: width)

        ZStack(alignment: .leading) {
            HStack(spacing: Tokens.actionGap) {
                if !model.spotified {
                    QueueAction(next: true, armed: x >= width + Tokens.armPull, help: tr(Tokens.first)) { model.searchAdd(hit, last: false); model.queueCloseReveal() }
                }
                QueueAction(next: false, primary: model.spotified ? true : nil, armed: model.spotified && x >= width + Tokens.armPull, help: tr(Tokens.last)) { model.searchAdd(hit, last: true); model.queueCloseReveal() }
                if model.canShowQueue {
                    LaunchAction(kind: "mix", help: tr("Lancer le mix")) { model.queueCloseReveal(); model.searchLaunch(hit, kind: "mix") }
                    LaunchAction(kind: "album", help: tr("Lancer l’album")) { model.queueCloseReveal(); model.searchLaunch(hit, kind: "album") }
                }
            }
            .padding(.leading, UpNextPanel.rowPad)
            .opacity(min(x / 40, 1))

            HStack(spacing: 10) {
                // Le même chargeur que la file (AsyncImage abandonnait quand la ligne se redessinait).
                Artwork(image: QueueArt.image(NowQueue.Item(key: hit.key, title: hit.title, artist: hit.artist, art: nil, manual: false, artURL: hit.art)))
                .frame(width: Tokens.cover, height: Tokens.cover)
                .clipShape(RoundedRectangle(cornerRadius: Tokens.coverRadius, style: .continuous))
                VStack(alignment: .leading, spacing: 1) {
                    Text(hit.title).font(.system(size: Tokens.title, weight: .medium)).foregroundStyle(.white).lineLimit(1)
                    Text(hit.artist).font(.system(size: Tokens.subtitle)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                }
                Spacer(minLength: 4)
                // Le « + » devient une coche une fois le titre ajouté.
                Button {
                    if album { model.searchLaunch(hit, kind: "album") }
                    else if !added { model.searchAdd(hit, last: true); model.queueCloseReveal() }
                } label: {
                    ZStack {
                        Image(systemName: album ? "play.fill" : "plus").foregroundStyle(.white)
                            .opacity(added ? 0 : 1).scaleEffect(added ? 0.3 : 1).rotationEffect(.degrees(added ? 90 : 0))
                        Image(systemName: "checkmark").foregroundStyle(.black)
                            .opacity(added ? 1 : 0).scaleEffect(added ? 1 : 0.3).rotationEffect(.degrees(added ? 0 : -90))
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: Tokens.action, height: Tokens.action)
                    .background(added ? Color.white : Color.white.opacity(0.12), in: Circle())
                    .contentShape(Circle())
                    .animation(.spring(response: 0.4, dampingFraction: 0.65), value: added)
                }
                .buttonStyle(.plain).help(tr(album ? "Lancer l’album" : added ? Tokens.added : Tokens.last))
            }
            .padding(.horizontal, UpNextPanel.rowPad)
            .frame(height: UpNextPanel.row)
            .background(Color.black)
            .contentShape(Rectangle())
            .offset(x: x)
            .onTapGesture {
                if model.queueRevealed != nil { model.queueCloseReveal() }
                else if album { model.searchLaunch(hit, kind: "album") }
                // Un clic sur un titre : sa radio, tout de suite. Le mettre à la suite : le glisser, ou le « + ».
                else if model.canShowQueue { model.searchLaunch(hit, kind: "mix") }
            }
            .gesture(DragGesture(minimumDistance: 10)
                .onChanged { drag in
                    guard !added, !album, abs(drag.translation.width) > abs(drag.translation.height) || model.queueSwipe != nil else { return }
                    model.queueSwipeChanged(hit.key, drag: drag.translation.width, width: width)
                }
                .onEnded { _ in model.queueSwipeEnded() })
        }
        .frame(height: UpNextPanel.row)
    }
}

/// Un titre déjà écouté. Clic : le réécouter. Balayer vers la droite : « En premier » / « En dernier », comme dans la file.
/// Le « + » le remet à la suite en un clic.
struct HistoryRow: View {
    @ObservedObject var model: IslandModel
    let item: NowQueue.Item

    var body: some View {
        let busy = model.searchAdded.contains(item.key)
        let buttons: CGFloat = model.canShowQueue ? 4 : 2
        let width = buttons * Tokens.action + (buttons - 1) * Tokens.actionGap + UpNextPanel.rowPad
        let x = model.queueRowX(item.key, width: width)

        ZStack(alignment: .leading) {
            HStack(spacing: Tokens.actionGap) {
                QueueAction(next: true, armed: x >= width + Tokens.armPull, help: tr(Tokens.first)) { model.historyPick(item, .first); model.queueCloseReveal() }
                QueueAction(next: false, help: tr(Tokens.last)) { model.historyPick(item, .last); model.queueCloseReveal() }
                if model.canShowQueue {
                    LaunchAction(kind: "mix", help: tr("Lancer le mix")) { model.queueCloseReveal(); model.historyPick(item, .mix) }
                    LaunchAction(kind: "album", help: tr("Lancer l’album")) { model.queueCloseReveal(); model.historyPick(item, .album) }
                }
            }
            .padding(.leading, UpNextPanel.rowPad)
            .opacity(min(max(x, 0) / 40, 1))

            HStack(spacing: 10) {
                HStack(spacing: 10) {
                    Artwork(image: QueueArt.image(item))
                        .frame(width: Tokens.cover, height: Tokens.cover)
                        .clipShape(RoundedRectangle(cornerRadius: Tokens.coverRadius, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title).font(.system(size: Tokens.title, weight: .medium)).foregroundStyle(.white).lineLimit(1)
                        Text(item.artist).font(.system(size: Tokens.subtitle)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                }
                .opacity(0.65)
                Button { model.historyPick(item, .last) } label: {
                    Image(systemName: busy ? "checkmark" : "plus").font(.system(size: 12, weight: .semibold)).foregroundStyle(busy ? .black : .white)
                        .frame(width: Tokens.action, height: Tokens.action)
                        .background(busy ? Color.white : Color.white.opacity(0.12), in: Circle())
                        .contentShape(Circle())
                        .animation(.spring(response: 0.4, dampingFraction: 0.65), value: busy)
                }
                .buttonStyle(.plain).help(tr(Tokens.last))
            }
            .padding(.horizontal, UpNextPanel.rowPad)
            .frame(height: UpNextPanel.row)
            .background(Color.black)
            .contentShape(Rectangle())
            .offset(x: x)
            .onTapGesture {
                if model.queueRevealed != nil { model.queueCloseReveal() }
                else { model.historyPick(item, .play) }
            }
            .gesture(DragGesture(minimumDistance: 10)
                .onChanged { drag in
                    guard abs(drag.translation.width) > abs(drag.translation.height) || model.queueSwipe != nil else { return }
                    model.queueSwipeChanged(item.key, drag: drag.translation.width, width: width)
                }
                .onEnded { _ in model.queueSwipeEnded() })
        }
        .frame(height: UpNextPanel.row)
    }
}

/// Le chevron de la liste, dans un rond gris pour « revenir en haut », seul pour les albums. Le même sur Android (`UpNext.chevron`).
struct RoundChevron: View {
    let symbol: String
    var bare = false
    let run: () -> Void

    var body: some View {
        Button(action: run) {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                .frame(width: Tokens.toTop, height: Tokens.toTop).background(Color(white: 0.22).opacity(bare ? 0 : 1), in: Circle()).contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}
