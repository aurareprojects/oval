import SwiftUI

// Les pièces du lecteur déplié : barre de progression, boutons, menus de sortie, des écouteurs et des appareils.

struct ProgressRow: View {
    let model: IslandModel
    let track: NowPlaying

    var body: some View {
        TimelineView(.periodic(from: .now, by: track.isPlaying ? 0.5 : 3600)) { context in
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
    @ObservedObject private var spotify = SpotifyAPI.shared
    let track: NowPlaying

    /// Spotify relié : la bascule passe par Spotify Connect, et l'appareil qui joue est celui que Spotify annonce.
    private var viaSpotify: Bool { spotify.connected && (track.bundleID == Player.spotify.rawValue || track.bundleID == "phone:com.spotify.music") }

    private func connect(toPhone: Bool) {
        OneAtATime.log("Spotify Connect : demande vers \(toPhone ? "le téléphone" : "le Mac") (actif : \(spotify.activeType))")
        model.handoffStarted()
        SpotifyAPI.shared.transfer(toPhone: toPhone, play: track.isPlaying) { ok in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { model.handoffDone() }
            if !ok { model.show(Notice(symbol: "exclamationmark.triangle", title: track.title, detail: tr(toPhone ? "Spotify ne voit pas le téléphone : ouvre Spotify dessus" : "Spotify ne voit pas le Mac : ouvre Spotify dessus"), tint: .red), for: 4, sound: false) }
        }
    }

    var body: some View {
        VStack(spacing: 2) {
            row("laptopcomputer", tr("Ce Mac"),
                detail: model.showsPhone ? tr("Continuer ici") : track.isPlaying ? "\(track.title) · \(tr("en cours"))" : track.title,
                on: viaSpotify && !spotify.activeType.isEmpty ? spotify.activeType == "Computer" : !model.showsPhone) {
                if viaSpotify { return connect(toPhone: false) }
                // En lecture ou en pause sur le téléphone, c'est le même geste : ça vient ici.
                if model.showsPhone, let shown = model.phoneTrack { model.handoffStarted(); model.takeFromPhone?(shown.sourceName) }
            }
            ForEach(model.phones, id: \.id) { phone in
                let playing = model.phoneNow?.phone == phone.name
                // Le téléphone dont on montre le morceau, même en pause : il n'y a rien à lui envoyer.
                let here = model.showsPhone && model.phoneTrack?.sourceName == phone.name
                row("iphone", phone.name,
                    detail: playing ? "\(model.phoneNow?.title ?? "") · \(tr("en cours"))" : here ? track.title : "\(tr("Continuer ici, à")) \(clock)",
                    on: viaSpotify && !spotify.activeType.isEmpty ? spotify.activeType == "Smartphone" : here) {
                    if viaSpotify { return connect(toPhone: true) }
                    if !playing, !model.showsPhone { model.handoffStarted(); model.sendToPhone?(phone) }
                }
            }
        }
        .padding(6)
        .onAppear { if viaSpotify { SpotifyAPI.shared.refreshActive() } }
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
