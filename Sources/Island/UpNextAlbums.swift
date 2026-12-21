import SwiftUI

// « À suivre » : les cartes d'albums de la recherche, leur défilement, et le chargement.

/// Les albums trouvés : des pochettes carrées en tête des résultats. On les fait défiler librement au trackpad,
/// en les tirant à la souris, ou avec les flèches des bords ; elles ne s'aimantent qu'une fois lâchées.
struct AlbumCards: View {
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
                .clipShape(Search.isArtist(album.key) ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 12, style: .continuous)))
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "play.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 26, height: 26).background(.black.opacity(0.6), in: Circle()).padding(5)
                }
                .padding(.bottom, 4)
            Text(album.title).font(.system(size: 11, weight: .medium)).foregroundStyle(.white).lineLimit(1)
            Text(tr(album.artist.replacingOccurrences(of: "Album · ", with: ""))).font(.system(size: 10)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
        }
        .frame(width: Self.side, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { model.searchLaunch(album, kind: Search.isArtist(album.key) ? "mix" : "album") }
        .help(tr(Search.isArtist(album.key) ? "Lancer la station" : "Lancer l’album"))
    }
}

/// La position de la rangée d'albums, lue et posée directement sur la vue qui défile (SwiftUI ne la donne pas).
final class AlbumStrip: ObservableObject {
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

struct AlbumSpy: NSViewRepresentable {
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
struct LaunchAction: View {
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

struct LaunchGlyph: Shape {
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
struct SearchLoading: View {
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
