import SwiftUI

/// Ce qui joue, tel que le lecteur le donne. `nil` = l'app ne propose pas ce réglage.
struct NowPlaying {
    enum Repeat: String { case off, all, one }

    /// Music ou Spotify ; `nil` pour les autres sources (commandes par le système).
    var player: Player?
    var sourceName: String
    var title: String
    var artist: String
    var album: String
    var duration: TimeInterval = 0
    var isPlaying = false
    /// Position (s) au moment `updatedAt` : on calcule la suite, sans minuterie.
    var position: TimeInterval = 0
    var updatedAt = Date()
    var shuffle: Bool?
    var repeatMode: Repeat?
    var favorite: Bool?
    var quality: String?
    var artwork: NSImage?
    var tint: NSColor?

    /// Miniature de vidéo (16:9) plutôt que pochette carrée.
    var isWide: Bool { artwork.map { $0.size.width > $0.size.height * 1.3 } ?? false }

    func position(at date: Date) -> TimeInterval {
        let p = isPlaying ? position + date.timeIntervalSince(updatedAt) : position
        return min(max(p, 0), duration)
    }
}

final class IslandModel: ObservableObject {
    @Published var expanded = false
    @Published var hovering = false
    @Published var track: NowPlaying?
    /// Taille de l'encoche (vraie ou dessinée).
    @Published var notch = CGSize(width: 185, height: 32)
    /// Vrai pendant qu'on fait glisser la barre de progression.
    var scrubbing = false
    lazy var players = MediaPlayers(model: self)

    /// Taille de l'îlot dans son état actuel (coins évasés compris).
    var size: CGSize {
        if expanded {
            return CGSize(width: Theme.expandedWidth, height: notch.height + Theme.expandedExtraHeight)
        }
        // Sans musique, pas d'« ailes » : l'îlot se cache derrière l'encoche.
        let wing = track == nil ? 0 : Theme.wing
        let base = CGSize(width: notch.width + 2 * (wing + Theme.collapsedCorners.top), height: notch.height)
        guard hovering else { return base }
        return CGSize(width: base.width + Theme.hoverGrow.width, height: base.height + Theme.hoverGrow.height)
    }

    // MARK: - Commandes

    /// Change l'affichage tout de suite, puis envoie la commande : par script à
    /// Music / Spotify, sinon par le système (`code` : voir SystemSource).
    private func command(_ script: String, code: Int? = nil, _ change: (inout NowPlaying) -> Void = { _ in }) {
        guard var t = track else { return }
        t.position = t.position(at: Date())
        t.updatedAt = Date()
        change(&t)
        track = t
        if let player = t.player { players.send(script, to: player) }
        else if let code { players.system.send(code) }
    }

    func togglePlay() { command("playpause", code: 2) { $0.isPlaying.toggle() } }
    func next() { command("next track", code: 4) }
    func previous() { command(track?.player == .music ? "back track" : "previous track", code: 5) }

    // Shuffle, répétition et favori : seulement Music et Spotify.

    func toggleShuffle() {
        guard let t = track, let on = t.shuffle else { return }
        let word = t.player == .music ? "shuffle enabled" : "shuffling"
        command("set \(word) to \(!on)") { $0.shuffle = !on }
    }

    func cycleRepeat() {
        guard let t = track, let mode = t.repeatMode else { return }
        if t.player == .spotify {
            let on = mode == .off
            command("set repeating to \(on)") { $0.repeatMode = on ? .all : .off }
        } else {
            let next: NowPlaying.Repeat = mode == .off ? .all : mode == .all ? .one : .off
            command("set song repeat to \(next.rawValue)") { $0.repeatMode = next }
        }
    }

    func toggleFavorite() {
        guard let on = track?.favorite else { return }
        command("set favorited of current track to \(!on)") { $0.favorite = !on }
    }

    /// Pendant le glissement : affichage seul.
    func scrub(to time: TimeInterval) {
        scrubbing = true
        track?.position = min(max(time, 0), track?.duration ?? 0)
        track?.updatedAt = Date()
    }

    /// Au relâchement : on envoie la position.
    func endScrub() {
        scrubbing = false
        guard let t = track else { return }
        if let player = t.player { players.send("set player position to \(Int(t.position))", to: player) }
        else { players.system.seek(to: t.position) }
    }
}
