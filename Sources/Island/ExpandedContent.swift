import SwiftUI

/// Vue dépliée : titre, artiste, progression et commandes.
/// (La pochette et les barres sont posées par IslandView, pour pouvoir glisser.)
struct ExpandedContent: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var settings = Settings.shared
    let side: CGFloat
    let screen: IslandScreen

    var body: some View {
        if let track = model.shownTrack {
            VStack(spacing: track.from == nil ? 10 : 12) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        VStack(alignment: .leading, spacing: 2) {
                            TitleLine(track: track, title: cleanTitle(track.title), size: 15)
                            Button { OpenSource.open(track, .artist) } label: {
                                Text(track.artist).font(.system(size: 13)).foregroundStyle(.secondary)
                            }
                            .buttonStyle(PressStyle(scale: 0.96, anchor: .leading))
                        }
                        .opacity(model.queueLaunching ? 0 : 1)
                        .blur(radius: model.queueLaunching ? 6 : 0)
                        .overlay(alignment: .leading) {
                            if model.queueLaunching { LaunchShimmer().transition(.opacity) }
                        }
                        .animation(.easeInOut(duration: 0.35), value: model.queueLaunching)
                        SourceRow(model: model, track: track)
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .layoutPriority(-1)      // un titre long se raccourcit, jamais l'étoile ni le cœur

                    if settings.showCopy {
                        ControlButton(symbol: "doc.on.doc", size: 13) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString("\(track.title) · \(track.artist)", forType: .string)
                        }
                    }
                    if settings.showFavorite, track.favorite != nil || track.favoritePending {
                        let favorite = track.favorite == true
                        // Comme dans chaque app : étoile (Apple Music), cœur violet (Deezer),
                        // « + » puis coche verte dans un rond (Spotify).
                        let spotify = track.bundleID == Player.spotify.rawValue
                        let tint: Color? = track.bundleID == DeezerPilot.bundle ? Color(red: 162 / 255, green: 56 / 255, blue: 1)
                            : spotify ? Color(red: 30 / 255, green: 215 / 255, blue: 96 / 255) : nil
                        if track.bundleID == DeezerPilot.bundle {
                            // Le cœur de Deezer, dessiné (un peu galbé, pas un cœur parfaitement rond).
                            Button(action: model.toggleFavorite) {
                                DeezerHeart(filled: favorite)
                                    .frame(width: 15, height: 14)
                                    .frame(width: 34, height: 30)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(PressStyle())
                            .frame(height: 20)
                            .foregroundStyle(favorite ? tint ?? .white : .white)
                            .opacity(track.favoritePending ? 0.35 : 1)
                        } else {
                        ControlButton(symbol: spotify ? (favorite ? "checkmark.circle.fill" : "plus.circle")
                                          : (tint == nil ? "star" : "heart") + (favorite ? ".fill" : ""),
                                      size: spotify ? 15 : 14, action: model.toggleFavorite)
                            .frame(height: 20)
                            .foregroundStyle(favorite ? tint ?? .white : .white)
                            .opacity(track.favoritePending ? 0.35 : 1)
                        }
                    }
                }
                .frame(minHeight: 60, alignment: .top)
                .padding(.leading, model.coverBig ? 0 : track.isWide ? 108 : 72)   // place de la pochette (agrandie : elle est au-dessus)
                .padding(.trailing, 30)     // place des barres
                .padding(.top, model.coverBig ? screen.bigCover(model).height + 12 : 0)

                ProgressRow(model: model, track: track).partSpot("progress", hidden: true)

                ZStack(alignment: .trailing) {
                HStack(spacing: 16) {
                    ControlButton(symbol: "shuffle", size: 14, on: track.shuffle, action: model.toggleShuffle)
                        .opacity(track.shuffle == nil || !settings.showShuffle ? 0 : 1)
                        .disabled(!settings.showShuffle)
                    ControlButton(symbol: "backward.fill", size: 18, action: model.playerPrevious)
                    ControlButton(symbol: track.isPlaying ? "pause.fill" : "play.fill", size: 26,
                                  action: model.playerToggle)
                    ControlButton(symbol: "forward.fill", size: 18, action: model.playerNext)
                    ControlButton(symbol: track.repeatMode == .one ? "repeat.1" : "repeat", size: 14,
                                  on: track.repeatMode.map { $0 != .off }, action: model.cycleRepeat)
                        .opacity(track.repeatMode == nil || !settings.showRepeat ? 0 : 1)
                        .disabled(!settings.showRepeat)
                }
                .frame(maxWidth: .infinity)
                // Les écouteurs branchés à ce Mac : à l'opposé de « sur quel appareil », avec leur batterie.
                if model.earbuds != nil {
                    HStack {
                        // Grisé quand le son qu'on voit joue sur le téléphone : ces écouteurs sont ceux du Mac.
                        ControlButton(symbol: "airpods", size: 14, on: model.showsPhone ? false : nil) {
                            withAnimation(Theme.open) { model.earbudsOpen.toggle(); model.devicesOpen = false }
                        }
                        .offset(x: -8)
                        Spacer()
                    }
                }
                // Sur quel appareil ça joue : seulement quand un téléphone est branché.
                if !model.phones.isEmpty {
                    ControlButton(symbol: "laptopcomputer.and.iphone", size: 13) {
                        withAnimation(Theme.open) { model.devicesOpen.toggle(); model.earbudsOpen = false }
                    }
                    .offset(x: 8)
                }
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if model.devicesOpen {
                    ZStack(alignment: .bottomTrailing) {
                        Color.black.opacity(0.001)      // un clic à côté referme
                            .onTapGesture { withAnimation(Theme.close) { model.devicesOpen = false } }
                        DeviceMenu(model: model, track: track).padding(.bottom, 36)
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .bottomTrailing)))
                }
            }
            .overlay(alignment: .bottomLeading) {
                if model.earbudsOpen, let ears = model.earbuds {
                    ZStack(alignment: .bottomLeading) {
                        Color.black.opacity(0.001)
                            .onTapGesture { withAnimation(Theme.close) { model.earbudsOpen = false } }
                        EarbudsMenu(ears: ears).padding(.bottom, 36).padding(.leading, 64)      // à droite de la pochette, qui passe par-dessus
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .bottomLeading)))
                }
            }
            .task {
                // Les écouteurs se branchent et se débranchent : on relit tant que l'îlot est ouvert.
                while !Task.isCancelled, !CommandLine.arguments.contains("--snapshot") {
                    await withCheckedContinuation { next in Earbuds.read { model.earbuds = $0; next.resume() } }
                    try? await Task.sleep(nanoseconds: 20_000_000_000)
                }
            }
            .onChange(of: model.showsPhone) { _ in model.handoffDone() }      // le morceau est arrivé de l'autre côté
            .onDisappear { model.devicesOpen = false; model.earbudsOpen = false; model.bigCover = false }
            .padding(.horizontal, side)
            .foregroundStyle(.white)
        }
    }

}

/// Un mix ou un album se prépare : à la place du titre et de l'artiste, deux barres où coule une lumière irisée.
struct LaunchShimmer: View {
    private static let colors: [Color] = [0xDCC3F6, 0xC7CDF8, 0xC2E9F0, 0xD3F1C8, 0xF1EDBF, 0xF7D9BD, 0xDCC3F6].map {
        Color(red: Double($0 >> 16) / 255, green: Double($0 >> 8 & 255) / 255, blue: Double($0 & 255) / 255)
    }

    var body: some View {
        TimelineView(.animation) { time in
            let t = time.date.timeIntervalSinceReferenceDate
            let phase = t.truncatingRemainder(dividingBy: 2.4) / 2.4
            let glint = t.truncatingRemainder(dividingBy: 1.5) / 1.5
            GeometryReader { area in
                let w = area.size.width
                ZStack(alignment: .leading) {
                    // Les couleurs glissent sans fin : deux fois la palette, décalée d'une largeur.
                    LinearGradient(colors: Self.colors + Self.colors.dropFirst(), startPoint: .leading, endPoint: .trailing)
                        .frame(width: w * 2).offset(x: -w * phase)
                        .opacity(0.55 + 0.15 * sin(t * 2.6))
                    LinearGradient(colors: [.clear, .white.opacity(0.85), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: w * 0.4).offset(x: w * (glint * 1.8 - 0.5))
                }
                .frame(width: w, height: area.size.height, alignment: .leading)
                .mask(alignment: .leading) {
                    VStack(alignment: .leading, spacing: 7) {
                        Capsule().frame(width: w * 0.78, height: 11)
                        Capsule().frame(width: w * 0.5, height: 9)
                    }
                    .frame(maxHeight: .infinity)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Titre cliquable, suivi du logo de qualité.
struct TitleLine: View {
    let track: NowPlaying
    let title: String
    let size: CGFloat

    var body: some View {
        HStack(spacing: 6) {
            Button { OpenSource.open(track, .track) } label: {
                Text(title).font(.system(size: size, weight: .semibold)).lineLimit(1)
            }
            .buttonStyle(PressStyle(scale: 0.96, anchor: .leading))
        }
    }
}

/// Sans « (Remastered) », « [feat. …] », « - Radio Edit »… si demandé.
private func cleanTitle(_ title: String) -> String {
    guard Settings.shared.hideTitleExtras else { return title }
        let clean = title.replacingOccurrences(
            of: #"\s*([\(\[][^\)\]]*[\)\]]|-\s[^-]*(Remaster|Edit|Version|Mix|Live)[^-]*$)"#,
            with: "", options: [.regularExpression, .caseInsensitive])
        return clean.isEmpty ? title : clean
}

/// Les icônes des sources : celle qu'on entend en couleur, les autres en gris (un clic
/// les reprend). Un réglage de volume ou de luminosité prend leur place un instant.
private let showsOutputMenu = false

struct SourceRow: View {
    @ObservedObject var model: IslandModel
    let track: NowPlaying

    private var bundles: [String] {
        Set(model.others.map(\.bundle) + [track.bundleID]).sorted()     // ordre fixe
    }

    var body: some View {
        HStack(spacing: 6) {
            if let notice = model.notice, notice.level == nil, notice.symbol == "speaker.slash.fill" {
                // Volume touché devant Ableton ou DaVinci : à la place de la jauge.
                Image(systemName: notice.symbol).font(.system(size: 11)).frame(width: 16)
                Text(notice.title + " · " + notice.detail).font(.system(size: 10, weight: .medium)).lineLimit(1)
                    .foregroundStyle(notice.tint)
            } else if let notice = model.notice, let level = notice.level {
                Image(systemName: notice.symbol).font(.system(size: 11)).frame(width: 16)
                Capsule().fill(.white.opacity(0.22))
                    .frame(width: 70, height: 4)
                    .overlay(alignment: .leading) {
                        Capsule().fill(notice.tint).frame(width: 70 * min(max(level, 0), 1))
                    }
                    .animation(.smooth(duration: 0.15), value: level)
                Text(notice.detail).font(.system(size: 10, weight: .medium)).monospacedDigit()
                    .foregroundStyle(notice.tint)
            } else {
                // Le logo de ce qui joue, toujours au même gabarit : le site connu (YouTube…), sinon l'app.
                if let platform = track.platform { PlatformLogo(kind: platform).frame(width: 14, height: 14) }
                else if track.bundleID == "com.deezer.deezer-desktop" || track.bundleID == "phone:deezer.android.app" { PlatformLogo(kind: "deezer").frame(width: 14, height: 14) }
                else if !IslandModel.isBrowser(track.bundleID), let icon = AppIcons.of(track.bundleID) { Image(nsImage: icon).resizable().frame(width: 14, height: 14) }      // un site inconnu dans un navigateur : pas de logo du navigateur
                // Qualité (le logo officiel d'Apple Music) à gauche, sortie du son à droite, qu'on change d'un clic.
                if let badge = track.badge {
                    HStack(spacing: 4) {
                        QualityBadge(kind: badge)
                        if badge != "hifi" && !badge.hasPrefix("kbps:") {      // Deezer : le cadre « HiFi » suffit
                        Text(badge == "hires" ? "Hi-Res Lossless" : badge == "atmos" ? "Dolby Atmos" : "Lossless")
                            .font(.system(size: 10, weight: .semibold)).lineLimit(1).help(model.outputFormat)
                        }
                    }
                    .foregroundStyle(.white.opacity(0.6))
                }
                // D'où sort le son : le Mac (sa sortie) ou le téléphone (son haut-parleur, ses écouteurs). Discret, la qualité passe avant.
                // Le nom de l'appareil d'où ça joue (« MacBook Pro d'Andy », « Galaxy S25 »), pas la sortie audio : même écart de chaque côté du point.
                let out = model.showsPhone ? track.output : IslandModel.deviceName
                if let out, model.notice == nil {
                    if track.badge != nil { Circle().fill(.white.opacity(0.4)).frame(width: 2.5, height: 2.5) }
                    Text(out).font(.system(size: 10, weight: .medium)).lineLimit(1).truncationMode(.tail)
                        .foregroundStyle(.white.opacity(0.4)).layoutPriority(-1)
                }
                Spacer(minLength: 4)
                // Le sélecteur de sortie du son (OutputMenu) est gardé plus bas, caché : à remettre ici si besoin.
                if showsOutputMenu { OutputMenu(model: model) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).frame(height: 18)
    }
}

/// Une seule image par app : redemandée à chaque dessin, elle « clignotait » (SwiftUI
/// faisait un fondu entre deux copies pendant les animations).
enum AppIcons {
    private static var cache: [String: NSImage] = [:]

    /// Une app du téléphone (« phone:deezer.android.app ») : le logo de la même app sur le Mac, si elle y est installée.
    private static let phoneApps = ["deezer.android.app": "com.deezer.deezer-desktop", "com.apple.android.music": "com.apple.Music",
                                    "com.spotify.music": "com.spotify.client"]

    static func of(_ bundle: String) -> NSImage? {
        if let icon = cache[bundle] { return icon }
        var name = bundle
        if bundle.hasPrefix("phone:") { name = phoneApps[String(bundle.dropFirst(6))] ?? bundle }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: name) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        cache[bundle] = icon
        return icon
    }
}

struct SourceButton: View {
    let bundle: String
    let playing: Bool
    let name: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if let icon = AppIcons.of(bundle) {
                Image(nsImage: icon)
                    .resizable().frame(width: 17, height: 17)
                    .grayscale(playing ? 0 : 1)
                    .opacity(playing ? 1 : 0.45)
                    .contentShape(Rectangle())
            }
        }
        .buttonStyle(PressStyle())
        .help(playing ? name : "Reprendre \(name)")
    }
}

struct ProgressRow: View {
    let model: IslandModel
    let track: NowPlaying

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            let now = track.position(at: context.date)
            let total = track.duration
            HStack(spacing: 8) {
                Text(format(now)).frame(width: 34, alignment: .leading)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.18))
                        Capsule().fill(LinearGradient(colors: barColors(track).map(Color.init(nsColor:)),
                                                      startPoint: .leading, endPoint: .trailing))
                            .frame(width: g.size.width * (total > 0 ? now / total : 0))
                    }
                    .frame(height: 6)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    // Clic ou glissement = avancer / reculer.
                    .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                        model.playerScrub(to: total * drag.location.x / g.size.width)
                    }.onEnded { _ in model.playerEndScrub() })
                }
                .frame(height: 14)
                Text(format(total)).frame(width: 38, alignment: .trailing)      // la durée du morceau, pas ce qui reste (Andy, 18/12)
            }
            .font(.system(size: 11, weight: .medium).monospacedDigit())
            .foregroundStyle(.secondary)
        }
    }

    private func format(_ t: TimeInterval) -> String {
        let s = Int(max(t, 0))
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct ControlButton: View {
    let symbol: String
    let size: CGFloat
    /// Pour les réglages à bascule : allumé ou éteint.
    var on: Bool? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size))
                .contentTransition(.symbolEffect(.replace))
                .opacity(on == false ? 0.4 : 1)
                .frame(width: 34, height: 30)
                .contentShape(Rectangle())
                .partSpot(symbol)
        }
        .buttonStyle(PressStyle())
    }
}

/// Petit enfoncement au clic.
struct PressStyle: ButtonStyle {
    var scale: CGFloat = 0.82
    var anchor: UnitPoint = .center
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1, anchor: anchor)
            .animation(Theme.hover, value: configuration.isPressed)
    }
}

/// La sortie du son : son nom, et un clic ouvre la liste pour en choisir une autre.
struct OutputMenu: View {
    @ObservedObject var model: IslandModel

    var body: some View {
        Menu {
            ForEach(AudioOutput.all()) { output in
                Button { AudioOutput.choose(output); model.outputName = output.name } label: {
                    Label(output.name, systemImage: output.name == model.outputName ? "checkmark" : output.symbol)
                }
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "speaker.wave.2").font(.system(size: 9))
                Text(model.outputName.isEmpty ? tr("Sortie") : model.outputName)
                    .font(.system(size: 10, weight: .semibold)).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 7, weight: .bold))
            }
            .foregroundStyle(.white.opacity(0.6))
            .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).frame(maxWidth: 120, alignment: .trailing)
        .help(tr("Changer la sortie du son"))
    }
}

/// Le Mac et les téléphones branchés : celui qui joue est coché, un clic sur l'autre y continue le morceau.
/// La petite carte des écouteurs : leur nom et leur batterie (gauche, droite, boîtier si le Mac les connaît).
struct EarbudsMenu: View {
    let ears: Earbuds

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "airpods").font(.system(size: 14)).frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(ears.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                Text(detail).font(.system(size: 10)).foregroundStyle(.white.opacity(0.55)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .padding(6)
        .frame(width: 236)
        .background(Color(white: 0.11), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .foregroundStyle(.white)
    }

    private var detail: String {
        var parts: [String] = []
        if let l = ears.left { parts.append("\(tr("Gauche")) \(l)%") }
        if let r = ears.right { parts.append("\(tr("Droite")) \(r)%") }
        if let b = ears.box { parts.append("\(tr("Boîtier")) \(b)%") }
        if parts.isEmpty, let level = ears.level { parts.append("\(level) %") }
        return parts.isEmpty ? tr("Batterie non communiquée par ces écouteurs") : parts.joined(separator: " · ")
    }
}

struct DeviceMenu: View {
    @ObservedObject var model: IslandModel
    let track: NowPlaying

    var body: some View {
        VStack(spacing: 2) {
            row("laptopcomputer", tr("Ce Mac"),
                detail: model.showsPhone ? tr("Continuer ici") : track.isPlaying ? "\(track.title) · \(tr("en cours"))" : track.title,
                on: !model.showsPhone) {
                // En lecture ou en pause sur le téléphone, c'est le même geste : ça vient ici.
                if model.showsPhone, let shown = model.phoneTrack { model.handoffStarted(); model.takeFromPhone?(shown.sourceName) }
            }
            ForEach(model.phones, id: \.id) { phone in
                let playing = model.phoneNow?.phone == phone.name
                // Le téléphone dont on montre le morceau, même en pause : il n'y a rien à lui envoyer.
                let here = model.showsPhone && model.phoneTrack?.sourceName == phone.name
                row("iphone", phone.name,
                    detail: playing ? "\(model.phoneNow?.title ?? "") · \(tr("en cours"))" : here ? track.title : "\(tr("Continuer ici, à")) \(clock)",
                    on: here) {
                    if !playing, !model.showsPhone { model.handoffStarted(); model.sendToPhone?(phone) }
                }
            }
        }
        .padding(6)
        .frame(width: 236)
        .background(Color(white: 0.11), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var clock: String {
        let s = Int(track.position(at: Date()))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    private func row(_ symbol: String, _ name: String, detail: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button {
            action()
            withAnimation(Theme.close) { model.devicesOpen = false }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 14)).frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                    Text(detail).font(.system(size: 10)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                }
                Spacer(minLength: 4)
                if on { Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)) }
            }
            .padding(.horizontal, 10).frame(height: 42)
            .background(on ? Color.white.opacity(0.07) : .clear, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(scale: 0.96))
    }
}
