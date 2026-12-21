import SwiftUI

// Pas de @State dans ce projet : il demande Xcode complet pour compiler.
// L'état vit dans IslandModel.

struct IslandView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var screen: IslandScreen
    @ObservedObject var settings = Settings.shared

    var body: some View {
        let open = screen.expanded
        let size = screen.size(model)
        let pill = screen.pill
        let tall = !open && model.banner != nil             // une notification : des coins à sa taille
        let corners = open ? Theme.expandedCorners : tall ? Theme.bannerCorners : Theme.collapsedCorners
        let radius = !pill ? corners.bottom : open ? Theme.pillExpandedCorner : min(size.height / 2, tall ? 30 : 22)
        let shape = NotchShape(top: corners.top, bottom: radius, pill: pill)
        // Distance entre le bord de l'îlot et la pochette ou les barres, replié.
        let side: CGFloat = pill ? 10 : Theme.collapsedCorners.top + 8
        let height = screen.adjustedNotch.height

        // Pochette et barres : une seule vue chacune, qui glisse d'une place à l'autre.
        let wide = model.shownTrack?.isWide ?? false
        // Les pages sont côte à côte : changer de page décale tout vers la gauche.
        // Notifications (-1) ◂ lecteur (0) ▸ agenda (1) : le bandeau glisse avec le doigt (`dragX`), l'îlot garde sa taille.
        let page = open ? model.page : 0
        let slide: CGFloat = open && page >= -1 ? -CGFloat(page) * Theme.expandedWidth + model.dragX : 0
        let stretch: CGFloat = open && model.paging && ((page == model.pageRange.lowerBound && model.dragX > 0) || (page == model.pageRange.upperBound && model.dragX < 0))
            ? min(abs(model.dragX) / Theme.expandedWidth, 0.3) * 0.5 : 0
        let playerWidth = open ? Theme.expandedWidth : size.width
        let lead: CGFloat = 0
        let player = !(open && model.notifsOnly)
        // La ligne « Lecture depuis… » pousse le lecteur vers le bas.
        let top = screen.topInset + screen.fromHeight(model)
        let big = open && model.coverBig
        let bigArt = screen.bigCover(model)
        let art: CGSize = big ? bigArt : wide ? (open ? CGSize(width: 96, height: 54) : CGSize(width: 22, height: 13))
                               : (open ? CGSize(width: 60, height: 60) : CGSize(width: 20, height: 20))
        let artOrigin = big
            ? CGPoint(x: (playerWidth - art.width) / 2 + slide + lead, y: top + 8)      // au milieu, titre et artiste dessous
            : open
            ? CGPoint(x: screen.sidePad + slide + lead, y: top + 8)
            : CGPoint(x: side, y: (height - art.height) / 2)
        let barsOrigin = open
            ? CGPoint(x: playerWidth - screen.sidePad - 22 + slide + lead, y: top + 11 + (big ? bigArt.height + 14 : 0))     // haut de la pochette, ou de la ligne du titre
            : CGPoint(x: size.width - side - 22, y: (height - 14) / 2)

        let banner = open ? nil : model.banner
        let notice = open || banner != nil ? nil : model.notice

        ZStack(alignment: .topLeading) {
            shape.fill(.black)

            if let banner {
                BannerView(banner: banner)
                    .padding(.horizontal, screen.sidePad)
                    .frame(width: size.width, height: banner.height, alignment: .top)
                    .offset(y: height + 6)
                    .id(banner.id)
                    .transition(.opacity)
            }

            if let notice {
                NoticeView(notice: notice, gap: screen.noticeGap, side: side + 2)
                    .frame(width: size.width, height: height)
                    .transition(.opacity)
            }

            if open, settings.notifications, model.notifsOnly || page <= 0 {
                NotifColumn(model: model)
                    .padding(.horizontal, screen.sidePad)
                    .frame(width: Theme.expandedWidth, height: size.height - model.queueHeight - screen.topInset - 28)
                    .padding(.top, screen.topInset + 2)
                    .offset(x: model.notifsOnly ? 0 : slide - Theme.expandedWidth)
                    .allowsHitTesting(model.notifsOpen)
            }

            if open, player {
                // Le lecteur est posé comme la pochette (même repère, même décalage) : dans une pile avec l'agenda,
                // il partait de travers quand l'agenda s'en allait pendant que les notifications arrivaient.
                Group {
                        if model.shownTrack != nil {
                            ExpandedContent(model: model, side: screen.sidePad, screen: screen)
                        } else {
                            Text(tr("Rien en lecture")).font(.system(size: 13)).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 100)
                        }
                    }
                .padding(.top, top + 8)
                .frame(width: Theme.expandedWidth)
                .offset(x: slide + lead)
                .transition(.modifier(active: Appear(progress: 0, blur: settings.progressiveBlur),
                                      identity: Appear(progress: 1, blur: settings.progressiveBlur)))
            }

            if open, player, model.hasPages, page >= 0 {
                CalendarColumn(events: model.events)
                    .padding(.horizontal, screen.sidePad)
                    .frame(width: Theme.expandedWidth, height: size.height - model.queueHeight - screen.topInset - 26)
                    .padding(.top, screen.topInset)
                    .offset(x: slide + Theme.expandedWidth)
                    .allowsHitTesting(model.calendarOpen)
            }

            if open, player, model.paging, model.queueHeight == 0, !model.filesShown {
                PageDots(count: model.pageRange.count, bell: Settings.shared.notifications, position: CGFloat(page - model.pageRange.lowerBound) - model.dragX / Theme.expandedWidth)
                    .frame(width: size.width, height: 12)
                    .offset(y: size.height - 24)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }

            if open, model.queueHeight > 0, !model.filesShown {
                UpNextPanel(model: model, side: screen.sidePad)
                    .frame(width: Theme.expandedWidth, alignment: .topLeading)
                    .offset(x: lead, y: size.height - model.queueHeight)
                    .opacity(1 - min(abs(model.dragX) / 90, 1))
                    .transition(.opacity)
            }

            if open, player, !model.filesShown, let track = model.shownTrack, let from = track.from {
                // Un album : la simple mention suffit, c'est la pochette qui y mène.
                let album = from.kind == "l’album"
                HStack(spacing: 3) {
                    Text("Lecture depuis \(tr(from.kind))").foregroundStyle(.secondary)
                    if !album {
                        Text(from.kind == "ta" || from.kind == "tes" ? tr(from.name) : from.name)
                            .fontWeight(.semibold).foregroundStyle(.white.opacity(0.9))
                        Image(systemName: "chevron.right").font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.system(size: 11))
                .lineLimit(1)
                .contentShape(Rectangle())
                .onTapGesture { if !album { OpenSource.open(track, .origin) } }
                .padding(.horizontal, screen.sidePad)
                .frame(width: playerWidth, height: 18)
                .offset(x: slide + lead, y: screen.topInset + 4)
                .transition(.opacity)
            }

            if !open, notice == nil, banner == nil, model.peeking, model.showsWings, let track = model.shownTrack {
                Text(track.artist.isEmpty ? track.title : "\(track.title) · \(track.artist)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                    .padding(.horizontal, 24)
                    .frame(width: size.width, height: 24)
                    .offset(y: height - 1)
                    .transition(.opacity)
            }

            if let track = model.shownTrack, (open && player) || (!open && model.showsWings && notice == nil && banner == nil) {
                Button {
                    // Ouvert : la pochette s'agrandit au milieu (ou se rend). Le titre ouvre le morceau dans son app.
                    if open { if track.artwork != nil, !track.placeholder { withAnimation(Theme.open) { model.bigCover.toggle() } } } else { expand() }
                } label: {
                    FlipArtwork(image: track.artwork, key: track.coverKey, playing: track.isPlaying || !open, radius: open ? (big ? 20 : 12) : 5)
                        .frame(width: art.width, height: art.height)
                }
                .buttonStyle(PressStyle(scale: open ? 0.94 : 0.88))
                .partSpot("cover", hidden: true)
                .offset(x: artOrigin.x, y: artOrigin.y)

                if open || !settings.noCompactWaveform {
                    SwapEqualizer(playing: track.isPlaying, colors: barColors(track), key: track.coverKey)
                        .frame(width: 22, height: 14)
                        .partSpot("bars", hidden: true)
                        .offset(x: barsOrigin.x, y: barsOrigin.y)
                        .opacity(open && (model.devicesOpen || model.filesShown) ? 0 : 1)     // vue AppKit : elle passerait par-dessus le menu des appareils
                }
            }

            if open, model.dropActive || model.transfer != nil || model.fileNote != nil {
                FilesCard(model: model, screen: screen)
                    .frame(width: size.width, height: size.height)
                    .background(shape.fill(.black))
                    .transition(.opacity)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipShape(shape)
        .scaleEffect(x: 1 + stretch, y: 1, anchor: model.dragX > 0 ? .leading : .trailing)      // tiré au bout : l'îlot s'étire
        .overlay { if settings.contrastOutline { shape.stroke(.white.opacity(0.18), lineWidth: 1) } }
        .contentShape(shape)
        .shadow(color: .black.opacity(open ? 0.45 : 0), radius: 14, y: 6)
        // Une notification à laquelle on peut répondre s'ouvre sur sa réponse ; les autres ouvrent leur app.
        .onTapGesture { if !open, let banner = model.banner, !banner.canReply { model.openBanner() } else { expand() } }
        .offset(x: screen.shift(model))          // l'agenda ouvert : l'îlot grandit vers la droite, son bord gauche reste
        .padding(.top, screen.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
        .id(settings.language)
    }

    private func expand() {
        model.expand(screen)
    }
}

/// Le contenu déplié arrive avec un léger flou, comme les animations d'Apple.
struct Appear: ViewModifier {
    var progress: CGFloat
    var blur = true
    func body(content: Content) -> some View {
        content
            .opacity(progress)
            .blur(radius: blur ? (1 - progress) * 8 : 0)
            .scaleEffect(0.9 + 0.1 * progress, anchor: .top)
    }
}

/// La pochette, ou un dessin neutre quand l'app n'en donne pas.
struct Artwork: View {
    let image: NSImage?

    var body: some View {
        GeometryReader { g in
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
                    .frame(width: g.size.width, height: g.size.height)
                    .clipped()
            } else {
                ZStack {
                    Color.white.opacity(0.12)
                    Image(systemName: "music.note")
                        .font(.system(size: g.size.width * 0.45, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
        }
    }
}

/// Barres qui dansent pendant la lecture (décoratif, pas le vrai son).
/// Animées par Core Animation : l'app ne redessine rien à chaque image.
struct Equalizer: NSViewRepresentable {
    var playing: Bool
    var colors: [NSColor]

    func makeNSView(context: Context) -> BarsView { BarsView() }
    func updateNSView(_ view: BarsView, context: Context) { view.update(playing: playing, colors: colors) }
}

final class BarsView: NSView {
    private let bars = (0..<5).map { _ in CALayer() }
    private var playing: Bool?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        for (i, bar) in bars.enumerated() {
            bar.cornerRadius = 1.25
            bar.frame = CGRect(x: 1.25 + CGFloat(i) * 4.5, y: 0, width: 2.5, height: 14)
            layer?.addSublayer(bar)
        }
    }

    required init?(coder: NSCoder) { nil }

    func update(playing: Bool, colors: [NSColor]) {
        // Une couleur, ou deux pour un dégradé d'une barre à l'autre.
        for (i, bar) in bars.enumerated() {
            let mix = colors[0].blended(withFraction: CGFloat(i) / 4, of: colors[colors.count - 1]) ?? colors[0]
            bar.backgroundColor = mix.cgColor
        }
        guard playing != self.playing else { return }
        self.playing = playing
        for (i, bar) in bars.enumerated() {
            // Play ou pause : on part de la hauteur qu'on voit, et on rejoint la danse (ou le repos) en fondu.
            // Le même mouvement sur Android (BarsView.java) et dans la pilule de l'appli (remote.js).
            let seen = bar.presentation()?.value(forKeyPath: "transform.scale.y") as? CGFloat ?? 0.2
            bar.removeAllAnimations()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            bar.transform = CATransform3DMakeScale(1, playing ? 0.5 : 0.2, 1)
            CATransaction.commit()
            let fade = CABasicAnimation(keyPath: "transform.scale.y")
            fade.duration = Tokens.barsFade
            fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            guard playing else {
                fade.fromValue = seen
                fade.toValue = 0.2
                bar.add(fade, forKey: "fade")
                continue
            }
            let wave = CABasicAnimation(keyPath: "transform.scale.y")
            wave.fromValue = 0.25
            wave.toValue = 1
            wave.duration = 0.32 + Double((i * 3) % 5) * 0.07
            wave.autoreverses = true
            wave.repeatCount = .infinity
            wave.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            // Calée sur l'heure : le Mac, le téléphone et l'appli dansent au même moment sans rien s'envoyer.
            let phase = Date().timeIntervalSince1970.truncatingRemainder(dividingBy: wave.duration * 2)
            wave.beginTime = bar.convertTime(CACurrentMediaTime(), from: nil) - phase
            wave.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 30, preferred: 30)
            bar.add(wave, forKey: "wave")
            // Ajouté par-dessus la danse : l'écart avec la hauteur de départ, qui fond jusqu'à zéro.
            let x = phase / wave.duration, v = x < 1 ? x : 2 - x
            fade.isAdditive = true
            fade.fromValue = seen - (0.25 + 0.75 * CGFloat(v * v * (3 - 2 * v)))
            fade.toValue = 0
            bar.add(fade, forKey: "fade")
        }
    }
}

/// Couleurs des barres et de la progression, selon le réglage.
func barColors(_ track: NowPlaying) -> [NSColor] {
    let tint = track.tint ?? NSColor(red: 0.545, green: 0.361, blue: 0.965, alpha: 1)   // sans pochette : le violet de Mirror
    switch Settings.shared.barStyle {
    case "mono": return [NSColor(white: 0.85, alpha: 1)]
    case "gradient": return [tint, NSColor(red: 0.95, green: 0.6, blue: 0.4, alpha: 1)]
    default: return [tint]
    }
}

/// Les petites pilules du bas : celle de la page où on est s'allonge, et s'étire avec le doigt.
/// La cloche, à gauche, est celle des notifications. Le même dessin sur Android (LiveCard).
struct PageDots: View {
    var count: Int
    var bell: Bool
    var position: CGFloat

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { i in
                let near = max(0, 1 - abs(CGFloat(i) - position))
                if bell && i == 0 {
                    Image(systemName: "bell.fill")
                        .font(.system(size: 8 + 3 * near))
                        .foregroundStyle(.white.opacity(0.25 + 0.65 * near))
                } else {
                    Capsule().fill(.white.opacity(0.25 + 0.65 * near))
                        .frame(width: 6 + 12 * near, height: 6)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
    }
}
