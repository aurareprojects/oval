import SwiftUI

/// Ce qui joue, tel que le lecteur le donne. `nil` = l'app ne propose pas ce réglage.
struct NowPlaying {
    enum Repeat: String { case off, all, one }

    /// Music ou Spotify ; `nil` pour les autres sources (commandes par le système).
    var player: Player?
    /// App que macOS ne met pas en avant : les commandes doivent la viser.
    var detached = false
    /// La pochette n'est pas encore là : `artwork` est l'icône de l'app.
    var placeholder = false
    /// La pochette du nouveau titre n'est pas arrivée : `artwork` est encore celle de ce titre-là, et la bascule attend.
    var platform: String?       // le site qui joue dans un navigateur (« youtube ») : son logo remplace celui du navigateur
    var coverOf: String?
    /// Ce qui déclenche la bascule de la pochette.
    var coverKey: String { bundleID + "|" + (coverOf ?? title) }
    /// Plus rien ne joue : c'est le dernier morceau, gardé (voir LastPlayed).
    var remembered = false
    var sourceName: String
    var bundleID = ""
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
    /// Spotify : le like pas encore lu. Le bouton reste en place, grisé.
    var favoritePending = false
    /// D'où vient la lecture, quand l'app le dit (« la playlist », « Chill du soir »).
    var from: Origin?
    /// Deezer : les pages de l'album et de l'artiste, pour les clics.
    var albumPath = "", artistPath = ""
    struct Origin: Equatable {
        let kind, name: String
        var path = ""                // Deezer : « playlist/123 »
    }
    var quality: String?
    var sourceRate: Double?     // fréquence du fichier en cours (Hz), si l'app la donne
    var badge: String?          // « lossless » ou « hires »
    var output: String?         // d'où sort le son, quand c'est le téléphone qui joue (son haut-parleur ou ses écouteurs)
    var artwork: NSImage?
    var tint: NSColor?

    /// Rien de visible n'a changé : inutile de redessiner.
    func looksLike(_ o: NowPlaying) -> Bool {
        remembered == o.remembered && coverOf == o.coverOf && title == o.title && artist == o.artist && sourceName == o.sourceName && isPlaying == o.isPlaying
            && duration == o.duration && shuffle == o.shuffle && repeatMode == o.repeatMode
            && favorite == o.favorite && favoritePending == o.favoritePending && from == o.from && albumPath == o.albumPath && artistPath == o.artistPath && quality == o.quality && badge == o.badge && artwork === o.artwork
            && abs(position(at: Date()) - o.position(at: Date())) < 1.5
    }

    /// Miniature de vidéo (16:9) plutôt que pochette carrée.
    var isWide: Bool { artwork.map { $0.size.width > $0.size.height * 1.3 } ?? false }

    func position(at date: Date) -> TimeInterval {
        let p = isPlaying ? position + date.timeIntervalSince(updatedAt) : position
        return min(max(p, 0), duration)
    }
}
