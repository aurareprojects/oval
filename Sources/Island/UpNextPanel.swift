import SwiftUI

/// « À suivre » : la file de Music, qui sort sous le lecteur quand la souris passe en bas de l'îlot.
/// Clic : jouer. Balayer vers la droite : « En premier » / « En dernier ». Poignée : glisser pour réordonner.
/// Une pastille marque les titres qu'on a remontés soi-même.
struct UpNextPanel: View {
    @ObservedObject var model: IslandModel
    let side: CGFloat

    static let row: CGFloat = Tokens.row
    /// Le noir d'une ligne déborde d'autant de chaque côté de la liste (pour recouvrir proprement les icônes
    /// au balayage) ; pochettes, icônes et poignée restent alignées sur la barre de recherche.
    static let rowPad: CGFloat = 8
    /// Hauteur de la barre de recherche (plus haute que la ligne d'une liste, comme sur le téléphone).
    static let field: CGFloat = Tokens.field
    /// Lignes visibles d'un coup ; la liste défile au-delà.
    static let visibleRows = 5
    static let maxRows = 100

    var body: some View {
        let searching = model.searching
        let rows = searching ? [] : Array(model.queue.prefix(Self.maxRows))
        let found = searching ? Array(model.searchHits.prefix(Self.maxRows)) : []
        let albums = found.filter { Search.isAlbum($0.key) }
        let hits = found.filter { !Search.isAlbum($0.key) }
        let waiting = searching ? model.searchLoading : model.queueLaunching
        let shown = waiting || !albums.isEmpty ? Self.visibleRows : searching ? max(3, min(hits.count, Self.visibleRows)) : min(max(rows.count, 1), Self.visibleRows)
        let viewport = Tokens.sectionHeight + Self.row * CGFloat(shown)
        let past = searching || waiting ? [] : model.historyHere
        // Ce qu'il y a au-dessus de « À suivre » : les titres déjà écoutés, qu'on découvre en remontant.
        let home = past.isEmpty ? 0 : Tokens.sectionHeight + Self.row * CGFloat(past.count)
        let cards = albums.isEmpty ? 0 : AlbumCards.height
        let list = waiting ? Self.row * CGFloat(Self.visibleRows) : searching ? cards + Self.row * CGFloat(max(hits.count, albums.isEmpty ? 1 : 0)) : Self.row * CGFloat(max(rows.count, 1))
        let block = max(Tokens.sectionHeight + list, viewport)
        let scroll = model.queueScroll
        let atTop = scroll < 2
        let atHome = abs(scroll - home) < 6
        let atBottom = scroll > home + block - viewport - 2
        VStack(alignment: .leading, spacing: 0) {
            QueueSearchField(model: model)
                .frame(height: Self.field)
                .padding(.bottom, Tokens.fieldGap)
            ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) {
                if !past.isEmpty {
                    header(tr("Précédemment"))
                    ForEach(past, id: \.key) { item in HistoryRow(model: model, item: item) }
                }
                Color.clear.frame(height: 0).id("home")
                queueHeader(searching: searching, rows: rows)
                ZStack(alignment: .topLeading) {
                    if waiting {
                        SearchLoading().background(Color.black).zIndex(2)
                    } else if rows.isEmpty && found.isEmpty {
                        Text(tr(searching ? Tokens.searchEmpty : Tokens.queueEmpty)).font(.system(size: 12)).foregroundStyle(.white.opacity(0.4))
                            .frame(maxWidth: .infinity, minHeight: Self.row)
                    }
                    if !albums.isEmpty { AlbumCards(model: model, albums: albums) }
                    ForEach(hits, id: \.key) { hit in
                        SearchRow(model: model, hit: hit)
                            .offset(y: cards + CGFloat(hits.firstIndex { $0.key == hit.key } ?? 0) * Self.row)
                    }
                    ForEach(Self.identified(rows), id: \.id) { row in
                        UpNextRow(model: model, item: row.item)
                            .offset(y: place(row.index, count: rows.count, key: row.item.key))
                            .zIndex(model.queueDrag?.key == row.item.key || model.queueJustMoved == row.item.key ? 1 : 0)
                    }
                }
                .frame(height: block - Tokens.sectionHeight, alignment: .topLeading)
            }
            .background(ScrollSpy(detent: home) { model.queueScroll = $0 })
                        }
            .coordinateSpace(name: "upnext")
            .onAppear { DispatchQueue.main.async { proxy.scrollTo("home", anchor: .top) } }
            .onChange(of: model.queueScrollTop) { _ in withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo("home", anchor: .top) } }
            .onChange(of: home) { _ in DispatchQueue.main.async { proxy.scrollTo("home", anchor: .top) } }
            .onChange(of: model.queueOpen) { open in if open { DispatchQueue.main.async { proxy.scrollTo("home", anchor: .top) } } }
            .frame(height: viewport)
            // Dégradés noirs sur les bords : ils apparaissent et disparaissent en fondu selon le défilement.
            .overlay(alignment: .top) {
                LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: Tokens.fadeTop).allowsHitTesting(false)
                    .opacity(atTop || (scroll > home - 2 && scroll < home + 3) ? 0 : 1)
                    // « À suivre » qui monte vers son titre collé passe devant le dégradé : celui-ci s'arrête à lui.
                    .mask(alignment: .top) { Rectangle().frame(height: scroll < home ? min(max(home - scroll - Tokens.sectionHeight, 0), Tokens.fadeTop) : Tokens.fadeTop) }
                    .padding(.top, Tokens.sectionHeight)      // sous le titre de section, qui reste collé
            }
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom)
                    .frame(height: Tokens.fadeBottom).allowsHitTesting(false)
                    .opacity(atBottom ? 0 : 1)
            }
            // Les titres de section collés en haut sont posés PAR-DESSUS la liste. Déplacés dans la liste au fil du
            // défilement, ils avaient une image de retard : au rebond du bas, « À suivre » partait puis revenait d'un coup.
            .overlay(alignment: .top) {
                ZStack(alignment: .top) {
                    if !past.isEmpty, scroll < home {
                        header(tr("Précédemment"))
                            .frame(maxWidth: .infinity, alignment: .leading).background(Color.black)
                            .offset(y: min(0, home - Tokens.sectionHeight - scroll))
                            .allowsHitTesting(false)
                    } else if scroll > home + 0.5 {
                        queueHeader(searching: searching, rows: rows)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: Tokens.sectionHeight, alignment: .top)
                .clipped()
            }
            .overlay(alignment: .bottomTrailing) {
                if !atHome {
                    RoundChevron(symbol: scroll < home ? "chevron.down" : "chevron.up") { model.queueScrollTop += 1 }
                    .padding(.trailing, 4 + Self.rowPad).padding(.bottom, Tokens.fieldGap).help(tr("À suivre"))
                    .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: atTop)
            .animation(.easeInOut(duration: 0.2), value: atHome)
            .animation(.easeInOut(duration: 0.2), value: atBottom)
            .padding(.horizontal, -Self.rowPad)
            }
        }
        .padding(.horizontal, side)
    }

    /// « À suivre » (ou « Résultats »), avec « Vider » à droite.
    private func queueHeader(searching: Bool, rows: [NowQueue.Item]) -> some View {
        HStack {
            header(tr(searching ? Tokens.searchTitle : Tokens.queueTitle))
            Spacer()
            if !searching, model.canShowQueue, !rows.isEmpty { ClearQueue { model.queueClear() }.padding(.trailing, Self.rowPad) }
        }
        .background(Color.black)
    }

    private func header(_ text: String) -> some View {
        Text(text).font(.system(size: Tokens.section, weight: .semibold)).foregroundStyle(.white.opacity(0.5))
            .frame(height: Tokens.sectionHeight, alignment: .center)
            .padding(.leading, Self.rowPad)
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

    /// L'identité de chaque ligne pour SwiftUI : le titre sans sa place (chez Deezer la clé est « place:numéro » et
    /// change à chaque déplacement, les lignes réapparaissaient en fondu). Un titre présent deux fois est numéroté.
    static func identified(_ rows: [NowQueue.Item]) -> [(id: String, index: Int, item: NowQueue.Item)] {
        var seen: [String: Int] = [:]
        return rows.enumerated().map { index, item in
            let track = item.track
            let n = seen[track, default: 0]
            seen[track] = n + 1
            return ("\(track)#\(n)", index, item)
        }
    }
}

/// « Vider », à droite du titre de la liste. Deux clics : le premier demande confirmation.
private struct ClearQueue: View {
    let run: () -> Void
    @StateObject private var state = Armed()

    final class Armed: ObservableObject {
        @Published var on = false
        var work: DispatchWorkItem?
    }

    var body: some View {
        Text(tr(state.on ? "Confirmer" : "Vider"))
            .font(.system(size: Tokens.section, weight: .medium))
            .foregroundStyle(state.on ? Color.red : Color.white.opacity(0.4))
            .frame(height: Tokens.sectionHeight).padding(.leading, 12).contentShape(Rectangle())
            .onTapGesture {
                state.work?.cancel()
                if state.on { state.on = false; return run() }
                withAnimation(Theme.open) { state.on = true }
                let work = DispatchWorkItem { [weak state] in withAnimation(Theme.close) { state?.on = false } }
                state.work = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: work)
            }
    }
}

/// Lit le défilement réel de la liste (la vue AppKit qui défile) : sûr, contrairement aux préférences.
private struct ScrollSpy: NSViewRepresentable {
    /// « À suivre » : un défilement parti d'en dessous s'y arrête ; il faut un second geste pour entrer dans l'historique.
    var detent: CGFloat = 0
    let changed: (CGFloat) -> Void

    func makeNSView(context: Context) -> NSView { Spy(changed) }
    func updateNSView(_ view: NSView, context: Context) {
        (view as? Spy)?.changed = changed
        (view as? Spy)?.detent = detent
    }

    final class Spy: NSView {
        var changed: (CGFloat) -> Void
        var detent: CGFloat = 0
        private var floor: CGFloat?
        private var observer: NSObjectProtocol?
        private var live: [NSObjectProtocol] = []
        init(_ changed: @escaping (CGFloat) -> Void) { self.changed = changed; super.init(frame: .zero) }
        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let scroll = enclosingScrollView else { return }
            scroll.contentView.postsBoundsChangedNotifications = true
            observer = NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification,
                                                              object: scroll.contentView, queue: .main) { [weak self, weak scroll] _ in
                guard let scroll else { return }
                let clip = scroll.contentView
                if let floor = self?.floor, clip.bounds.origin.y < floor {
                    clip.scroll(to: NSPoint(x: clip.bounds.origin.x, y: floor))
                    scroll.reflectScrolledClipView(clip)
                }
                self?.changed(clip.bounds.origin.y)
            }
            live.forEach(NotificationCenter.default.removeObserver)
            live = [
                NotificationCenter.default.addObserver(forName: NSScrollView.willStartLiveScrollNotification, object: scroll, queue: .main) { [weak self, weak scroll] _ in
                    guard let self, let scroll else { return }
                    floor = detent > 0 && scroll.contentView.bounds.origin.y > detent + 2 ? detent : nil
                },
                NotificationCenter.default.addObserver(forName: NSScrollView.didEndLiveScrollNotification, object: scroll, queue: .main) { [weak self] _ in self?.floor = nil },
            ]
        }
        deinit {
            live.forEach(NotificationCenter.default.removeObserver)
            if let observer { NotificationCenter.default.removeObserver(observer) }
        }
    }
}

/// Les pochettes de la liste, décodées une seule fois par titre.
private enum QueueArt {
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

private struct UpNextRow: View {
    @ObservedObject var model: IslandModel
    let item: NowQueue.Item

    var body: some View {
        let dragging = model.queueDrag?.key == item.key
        let buttons: CGFloat = model.canShowQueue ? 4 : 2
        let width = buttons * Tokens.action + (buttons - 1) * Tokens.actionGap + UpNextPanel.rowPad
        let x = model.queueRowX(item.key, width: width)
        let tint = model.track?.tint.map(Color.init(nsColor:)) ?? .white

        ZStack(alignment: .leading) {
            // Derrière la ligne : les deux choix, découverts par le balayage.
            HStack(spacing: Tokens.actionGap) {
                // Déjà en premier : c'est « En dernier » qui devient le bouton blanc.
                let first = model.queue.first?.key == item.key
                QueueAction(next: true, primary: !first, armed: !first && x >= width + Tokens.armPull, help: tr(Tokens.first)) { model.queueMoveFirst(item); model.queueCloseReveal() }
                    .opacity(first ? 0.4 : 1).allowsHitTesting(!first)
                QueueAction(next: false, primary: first, help: tr(Tokens.last)) { model.queueMoveLast(item); model.queueCloseReveal() }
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
                    guard model.queueCanMove, abs(drag.translation.width) > abs(drag.translation.height) || model.queueSwipe != nil else { return }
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
private struct QueueAction: View {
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
private struct QueueGlyph: Shape {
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
private struct QueueSearchField: View {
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
private struct SearchRow: View {
    @ObservedObject var model: IslandModel
    let hit: Search.Hit

    var body: some View {
        let added = model.searchAdded.contains(hit.key)
        let album = Search.isAlbum(hit.key)
        let tint = model.track?.tint.map(Color.init(nsColor:)) ?? .white
        let buttons: CGFloat = model.canShowQueue ? 4 : 2
        let width = buttons * Tokens.action + (buttons - 1) * Tokens.actionGap + UpNextPanel.rowPad
        let x = model.queueRowX(hit.key, width: width)

        ZStack(alignment: .leading) {
            HStack(spacing: Tokens.actionGap) {
                QueueAction(next: true, armed: x >= width + Tokens.armPull, help: tr(Tokens.first)) { model.searchAdd(hit, last: false); model.queueCloseReveal() }
                QueueAction(next: false, help: tr(Tokens.last)) { model.searchAdd(hit, last: true); model.queueCloseReveal() }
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
private struct HistoryRow: View {
    @ObservedObject var model: IslandModel
    let item: NowQueue.Item

    var body: some View {
        let busy = model.searchAdded.contains(item.key)
        let width = 2 * Tokens.action + Tokens.actionGap + UpNextPanel.rowPad
        let x = model.queueRowX(item.key, width: width)

        ZStack(alignment: .leading) {
            HStack(spacing: Tokens.actionGap) {
                QueueAction(next: true, armed: x >= width + Tokens.armPull, help: tr(Tokens.first)) { model.historyPick(item, .first); model.queueCloseReveal() }
                QueueAction(next: false, help: tr(Tokens.last)) { model.historyPick(item, .last); model.queueCloseReveal() }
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
private struct RoundChevron: View {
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

/// Les albums trouvés : des pochettes carrées en tête des résultats. On les fait défiler librement au trackpad,
/// en les tirant à la souris, ou avec les flèches des bords ; elles ne s'aimantent qu'une fois lâchées.
private struct AlbumCards: View {
    @ObservedObject var model: IslandModel
    let albums: [Search.Hit]
    @StateObject private var strip = AlbumStrip()

    static let side: CGFloat = 96
    static let height: CGFloat = side + 42
    static let step = side + 10

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 10) {
                ForEach(albums, id: \.key) { album in card(album) }
            }
            .background(AlbumSpy(strip: strip))
        }
        .simultaneousGesture(DragGesture(minimumDistance: 6)
            .onChanged { strip.drag($0.translation.width) }
            .onEnded { strip.release($0.predictedEndTranslation.width) })
        .overlay(alignment: .top) {
            HStack(spacing: 0) {
                edge(left: true, shown: strip.x > 4)
                Spacer(minLength: 0).allowsHitTesting(false)
                edge(left: false, shown: strip.x < strip.end - 4)
            }
            .frame(height: Self.side)
        }
        .frame(height: Self.height, alignment: .top)
        .padding(.horizontal, UpNextPanel.rowPad)      // dehors : rien ne dépasse de la barre de recherche, même en défilant
    }

    private func edge(left: Bool, shown: Bool) -> some View {
        ZStack(alignment: left ? .leading : .trailing) {
            LinearGradient(colors: [.black.opacity(0.85), .black.opacity(0)],
                           startPoint: left ? .leading : .trailing, endPoint: left ? .trailing : .leading)
                .allowsHitTesting(false)
            RoundChevron(symbol: left ? "chevron.left" : "chevron.right", bare: true) { strip.step(left ? -1 : 1) }.padding(.horizontal, 4)
        }
        .frame(width: 48)
        .opacity(shown ? 1 : 0).allowsHitTesting(shown)
        .animation(.easeInOut(duration: 0.2), value: shown)
    }

    private func card(_ album: Search.Hit) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Artwork(image: QueueArt.image(NowQueue.Item(key: album.key, title: album.title, artist: album.artist, art: nil, manual: false, artURL: album.art)))
                .frame(width: Self.side, height: Self.side)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "play.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 26, height: 26).background(.black.opacity(0.6), in: Circle()).padding(5)
                }
                .padding(.bottom, 4)
            Text(album.title).font(.system(size: 11, weight: .medium)).foregroundStyle(.white).lineLimit(1)
            Text(album.artist.replacingOccurrences(of: "Album · ", with: "")).font(.system(size: 10)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
        }
        .frame(width: Self.side, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { model.searchLaunch(album, kind: "album") }
        .help(tr("Lancer l’album"))
    }
}

/// La position de la rangée d'albums, lue et posée directement sur la vue qui défile (SwiftUI ne la donne pas).
private final class AlbumStrip: ObservableObject {
    @Published var x: CGFloat = 0
    @Published var end: CGFloat = 0
    weak var scroll: NSScrollView?
    private var dragFrom: CGFloat?

    func read() {
        guard let scroll, let content = scroll.documentView else { return }
        let now = scroll.contentView.bounds.origin.x, most = max(0, content.frame.width - scroll.contentView.bounds.width)
        if now != x { x = now }
        if most != end { end = most }
    }

    /// L'album le plus proche de `target`, ou le bout de la rangée.
    private func snapped(_ target: CGFloat) -> CGFloat {
        let step = AlbumCards.step
        if target > end - step / 2 { return end }
        return min(max((target / step).rounded() * step, 0), end)
    }

    private func move(to target: CGFloat, animated: Bool) {
        guard let scroll else { return }
        let clip = scroll.contentView, point = NSPoint(x: target, y: clip.bounds.origin.y)
        guard animated else { clip.scroll(to: point); return scroll.reflectScrolledClipView(clip) }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.28
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            clip.animator().setBoundsOrigin(point)
        }, completionHandler: { [weak self] in scroll.reflectScrolledClipView(clip); self?.read() })
    }

    func settle() { read(); if abs(snapped(x) - x) > 0.5 { move(to: snapped(x), animated: true) } }
    func step(_ by: Int) { read(); move(to: snapped(x + CGFloat(by) * AlbumCards.step), animated: true) }
    func drag(_ dx: CGFloat) {
        read()
        let from = dragFrom ?? x
        dragFrom = from
        move(to: min(max(from - dx, 0), end), animated: false)
    }
    func release(_ predicted: CGFloat) {
        let from = dragFrom ?? x
        dragFrom = nil
        move(to: snapped(from - predicted), animated: true)
    }
}

private struct AlbumSpy: NSViewRepresentable {
    let strip: AlbumStrip

    func makeNSView(context: Context) -> NSView { Spy(strip) }
    func updateNSView(_ view: NSView, context: Context) { DispatchQueue.main.async { strip.read() } }

    final class Spy: NSView {
        let strip: AlbumStrip
        private var observers: [NSObjectProtocol] = []
        init(_ strip: AlbumStrip) { self.strip = strip; super.init(frame: .zero) }
        required init?(coder: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let scroll = enclosingScrollView else { return }
            strip.scroll = scroll
            scroll.contentView.postsBoundsChangedNotifications = true
            let center = NotificationCenter.default
            observers.forEach(center.removeObserver)
            observers = [
                center.addObserver(forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main) { [weak strip] _ in strip?.read() },
                center.addObserver(forName: NSScrollView.didEndLiveScrollNotification, object: scroll, queue: .main) { [weak strip] _ in strip?.settle() },
            ]
            DispatchQueue.main.async { [weak strip] in strip?.read() }
        }
        deinit { observers.forEach(NotificationCenter.default.removeObserver) }
    }
}

/// « Lancer le mix » (des ondes) et « Lancer l’album » (une pile de disques), sur une grille de 24 points.
private struct LaunchAction: View {
    let kind, help: String, run: () -> Void

    var body: some View {
        LaunchGlyph(kind: kind)
            .stroke(Color.white, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            .frame(width: 24, height: 24)
            .scaleEffect(0.66)
            .frame(width: Tokens.action, height: Tokens.action)
            .background(Color.white.opacity(0.25), in: Circle())
            .contentShape(Circle())
            .help(help)
            .onTapGesture(perform: run)
    }
}

private struct LaunchGlyph: Shape {
    let kind: String
    func path(in rect: CGRect) -> Path {
        var path = Path()
        if kind == "album" {
            path.addRoundedRect(in: CGRect(x: 4, y: 9, width: 16, height: 12), cornerSize: CGSize(width: 3, height: 3))
            path.move(to: CGPoint(x: 6.5, y: 5.75)); path.addLine(to: CGPoint(x: 17.5, y: 5.75))
            path.move(to: CGPoint(x: 9, y: 2.5)); path.addLine(to: CGPoint(x: 15, y: 2.5))
        } else {
            path.addEllipse(in: CGRect(x: 10.5, y: 10.5, width: 3, height: 3))
            for radius in [6.0, 10.5] {
                for middle in [0.0, 180.0] {
                    let start = Angle.degrees(middle - 45)
                    path.move(to: CGPoint(x: 12 + radius * cos(start.radians), y: 12 + radius * sin(start.radians)))
                    path.addArc(center: CGPoint(x: 12, y: 12), radius: radius, startAngle: start, endAngle: .degrees(middle + 45), clockwise: false)
                }
            }
        }
        return path
    }
}

/// Pendant la recherche : trois lignes fantômes, avec un reflet qui passe dedans.
private struct SearchLoading: View {
    var body: some View {
        TimelineView(.animation) { time in
            let phase = time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.3) / 1.3
            bones.foregroundStyle(Color.white.opacity(0.09))
                .overlay(GeometryReader { area in
                    LinearGradient(colors: [.clear, .white.opacity(0.13), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: area.size.width * 0.6)
                        .offset(x: area.size.width * (phase * 1.6 - 0.6))
                }.mask(bones))
        }
        .allowsHitTesting(false)
    }

    private var bones: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<UpNextPanel.visibleRows, id: \.self) { i in
                HStack(spacing: 10) {
                    RoundedRectangle(cornerRadius: Tokens.coverRadius, style: .continuous).frame(width: Tokens.cover, height: Tokens.cover)
                    VStack(alignment: .leading, spacing: 6) {
                        Capsule().frame(width: [150, 118, 134][i % 3], height: 9)
                        Capsule().frame(width: [92, 76, 104][i % 3], height: 7)
                    }
                    Spacer()
                }
                .padding(.horizontal, UpNextPanel.rowPad)
                .frame(height: UpNextPanel.row)
            }
        }
    }
}
