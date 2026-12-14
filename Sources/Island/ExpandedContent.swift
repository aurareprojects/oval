import SwiftUI

/// Vue dépliée : titre, artiste, progression et commandes.
/// (La pochette et les barres sont posées par IslandView, pour pouvoir glisser.)
struct ExpandedContent: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var settings = Settings.shared
    let side: CGFloat

    var body: some View {
        if let track = model.track {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        TitleLine(track: track, title: cleanTitle(track.title), size: 15)
                        Text(track.artist).font(.system(size: 13)).foregroundStyle(.secondary)
                            .onTapGesture { OpenSource.open(track, .artist) }
                        HStack(spacing: 5) {
                            Text(track.sourceName)
                                .font(.system(size: 10, weight: .medium)).foregroundStyle(.tertiary)
                            // Les autres sources : un clic les reprend.
                            ForEach(model.others, id: \.bundle) { other in
                                SourceButton(source: other) { model.players.play(other.bundle) }
                            }
                        }
                        .frame(height: 16)
                    }
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if settings.showCopy {
                        ControlButton(symbol: "doc.on.doc", size: 13) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString("\(track.title) · \(track.artist)", forType: .string)
                        }
                    }
                    if settings.calendar && Agenda.allowed {
                        ControlButton(symbol: "calendar", size: 14, on: settings.calendarInIsland,
                                      action: model.toggleCalendar)
                    }
                    if settings.showFavorite, let favorite = track.favorite {
                        ControlButton(symbol: favorite ? "star.fill" : "star", size: 14,
                                      action: model.toggleFavorite)
                    }
                }
                .frame(minHeight: 60)
                .padding(.leading, track.isWide ? 108 : 72)   // place de la pochette
                .padding(.trailing, 30)     // place des barres

                ProgressRow(model: model, track: track)

                HStack(spacing: 20) {
                    ControlButton(symbol: "shuffle", size: 14, on: track.shuffle, action: model.toggleShuffle)
                        .opacity(track.shuffle == nil || !settings.showShuffle ? 0 : 1)
                        .disabled(!settings.showShuffle)
                    ControlButton(symbol: "backward.fill", size: 18, action: model.previous)
                    ControlButton(symbol: track.isPlaying ? "pause.fill" : "play.fill", size: 26,
                                  action: model.togglePlay)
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
            Text(title).font(.system(size: size, weight: .semibold)).lineLimit(1)
                .onTapGesture { OpenSource.open(track, .track) }
            if Settings.shared.badge == "format", let badge = track.badge { QualityBadge(kind: badge) }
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

/// L'icône d'une autre source, discrète.
struct SourceButton: View {
    let source: OtherSource
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: source.bundle) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable().frame(width: 16, height: 16)
                    .opacity(0.7)
                    .contentShape(Rectangle())
            }
        }
        .buttonStyle(PressStyle())
        .help("Reprendre \(source.name)")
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
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.82 : 1)
            .animation(Theme.hover, value: configuration.isPressed)
    }
}
