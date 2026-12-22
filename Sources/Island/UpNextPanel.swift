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
        let people = found.filter { Search.isArtist($0.key) }
        let albums = found.filter { Search.isAlbum($0.key) && !Search.isArtist($0.key) }
        let strips = (people.isEmpty ? 0 : 1) + (albums.isEmpty ? 0 : 1)
        let hits = found.filter { !Search.isAlbum($0.key) }
        let waiting = searching ? model.searchLoading : model.queueLaunching
        let past = searching || waiting ? [] : model.historyHere
        let base = waiting || strips > 0 ? Self.visibleRows : searching ? max(3, min(hits.count, Self.visibleRows)) : min(max(rows.count, 1), Self.visibleRows)
        let body = !searching && !waiting ? max(Self.row * CGFloat(base), model.queueExtra) : Self.row * CGFloat(base)
        let viewport = Tokens.sectionHeight + body + (strips == 2 && searching && !waiting ? AlbumCards.height : 0)
        // Ce qu'il y a au-dessus de « À suivre » : les titres déjà écoutés, qu'on découvre en remontant.
        let home = past.isEmpty ? 0 : Tokens.sectionHeight + Self.row * CGFloat(past.count)
        let cards = CGFloat(strips) * AlbumCards.height
        let list = waiting ? Self.row * CGFloat(Self.visibleRows) : searching ? cards + Self.row * CGFloat(max(hits.count, strips == 0 ? 1 : 0)) : Self.row * CGFloat(max(rows.count, 1))
        let block = max(Tokens.sectionHeight + list, viewport)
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
                    VStack(spacing: 0) {      // les artistes (en rond) au-dessus des albums
                        if !people.isEmpty { AlbumCards(model: model, albums: people) }
                        if !albums.isEmpty { AlbumCards(model: model, albums: albums) }
                    }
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
            .background(ScrollSpy(detent: home) { value in
                model.scrolled(to: value)
                if value >= home - 1 { model.queueSettled = true }
            })
                        }
            .coordinateSpace(name: "upnext")
            .onAppear { DispatchQueue.main.async { proxy.scrollTo("home", anchor: .top) } }
            .onChange(of: model.queueScrollTop) { _ in withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo("home", anchor: .top) } }
            .onChange(of: home) { _ in DispatchQueue.main.async { proxy.scrollTo("home", anchor: .top) } }
            .onChange(of: model.queueOpen) { open in model.queueSettled = false; if open { DispatchQueue.main.async { proxy.scrollTo("home", anchor: .top) } } }
            .frame(height: viewport)
            // Dégradés noirs sur les bords : ils apparaissent et disparaissent en fondu selon le défilement.
            // Le défilement n'est lu qu'ici (ScrollReader) : à chaque image, seuls ces bords se redessinent, pas tout l'îlot.
            .overlay {
                ScrollReader(state: model.scrollState) { scroll in
                    let atTop = scroll < 2
                    let atHome = abs(scroll - home) < 6
                    let atBottom = scroll > home + block - viewport - 2
                    ZStack {
                        LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .top, endPoint: .bottom)
                            .frame(height: Tokens.fadeTop).allowsHitTesting(false)
                            .opacity(atTop || (scroll > home - 2 && scroll < home + 3) ? 0 : 1)
                            // « À suivre » qui monte vers son titre collé passe devant le dégradé : celui-ci s'arrête à lui.
                            .mask(alignment: .top) { Rectangle().frame(height: scroll < home ? min(max(home - scroll - Tokens.sectionHeight, 0), Tokens.fadeTop) : Tokens.fadeTop) }
                            .padding(.top, Tokens.sectionHeight)      // sous le titre de section, qui reste collé
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                            .animation(.easeInOut(duration: 0.2), value: atTop)
                        LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom)
                            .frame(height: Tokens.fadeBottom).allowsHitTesting(false)
                            .opacity(atBottom ? 0 : 1)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                            .animation(.easeInOut(duration: 0.2), value: atBottom)
                        // Les titres de section collés en haut sont posés PAR-DESSUS la liste. Déplacés dans la liste au fil du
                        // défilement, ils avaient une image de retard : au rebond du bas, « À suivre » partait puis revenait d'un coup.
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
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        if !atHome {
                            RoundChevron(symbol: scroll < home ? "chevron.down" : "chevron.up") { model.queueScrollTop += 1 }
                                .padding(.trailing, 4 + Self.rowPad).padding(.bottom, Tokens.fieldGap).help(tr("À suivre"))
                                .transition(.opacity)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        }
                    }
                    .animation(.easeInOut(duration: 0.2), value: atHome)
                }
            }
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
            if !searching, model.canShowQueue, !model.spotified, !rows.isEmpty { ClearQueue { model.queueClear() }.padding(.trailing, Self.rowPad) }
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
struct ClearQueue: View {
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
struct ScrollSpy: NSViewRepresentable {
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

/// Où la liste « À suivre » a défilé. Tout seul (et non dans IslandModel) : un `@Published` du modèle redessinait TOUT l'îlot à chaque image du défilement.
final class QueueScrollState: ObservableObject {
    @Published var value: CGFloat = 0
}

/// Lit le défilement et ne redessine que son contenu.
struct ScrollReader<Content: View>: View {
    @ObservedObject var state: QueueScrollState
    @ViewBuilder var content: (CGFloat) -> Content
    var body: some View { content(state.value) }
}
