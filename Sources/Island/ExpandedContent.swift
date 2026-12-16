import SwiftUI

/// Vue dépliée : titre, artiste, progression et commandes.
/// (La pochette et les barres sont posées par IslandView, pour pouvoir glisser.)
struct ExpandedContent: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var settings = Settings.shared
    let side: CGFloat

    var body: some View {
        if let track = model.track {
            VStack(spacing: track.from == nil ? 10 : 12) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        TitleLine(track: track, title: cleanTitle(track.title), size: 15)
                        Button { OpenSource.open(track, .artist) } label: {
                            Text(track.artist).font(.system(size: 13)).foregroundStyle(.secondary)
                        }
                        .buttonStyle(PressStyle(scale: 0.96, anchor: .leading))
                        SourceRow(model: model, track: track)
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)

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
                .padding(.leading, track.isWide ? 108 : 72)   // place de la pochette
                .padding(.trailing, 30)     // place des barres

                ProgressRow(model: model, track: track)

                HStack(spacing: 20) {
                    ControlButton(symbol: "shuffle", size: 14, on: track.shuffle, action: model.toggleShuffle)
                        .opacity(track.shuffle == nil || !settings.showShuffle ? 0 : 1)
                        .disabled(!settings.showShuffle)
                    ControlButton(symbol: "backward.fill", size: 18, action: model.previous)
                    ControlButton(symbol: track.isPlaying ? "pause.fill" : "play.fill", size: 26,
                                  action: { model.togglePlay() })
                    ControlButton(symbol: "forward.fill", size: 18, action: model.next)
                    ControlButton(symbol: track.repeatMode == .one ? "repeat.1" : "repeat", size: 14,
                                  on: track.repeatMode.map { $0 != .off }, action: model.cycleRepeat)
                        .opacity(track.repeatMode == nil || !settings.showRepeat ? 0 : 1)
                        .disabled(!settings.showRepeat)
                }
            }
            .padding(.horizontal, side)
            .foregroundStyle(.white)
        }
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
                Spacer(minLength: 4)
                // Un téléphone joue : on le dit, et un clic reprend ce titre sur le Mac.
                if let phone = model.phoneNow {
                    // Simple information (la reprise sur le Mac est mise de côté : télécommande + liste d'attente seulement).
                    Text("\(phone.phone) : \(phone.title)").font(.system(size: 10, weight: .semibold)).lineLimit(1)
                        .foregroundStyle(.white.opacity(0.6))
                }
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

    static func of(_ bundle: String) -> NSImage? {
        if let icon = cache[bundle] { return icon }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return nil }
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
                        model.scrub(to: total * drag.location.x / g.size.width)
                    }.onEnded { _ in model.endScrub() })
                }
                .frame(height: 14)
                Text("-" + format(total - now)).frame(width: 38, alignment: .trailing)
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
