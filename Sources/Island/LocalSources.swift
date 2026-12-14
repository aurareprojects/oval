import Foundation

/// Décide si la source annoncée par macOS joue vraiment sur ce Mac. Une app
/// télécommandant un autre appareil (Spotify Connect…) annonce « lecture » sans
/// sortir aucun son.
struct LocalSources {
    enum Verdict {
        case here        // on l'affiche
        case pending     // vient de démarrer sans son : on ne change rien à l'affichage
        case elsewhere   // joue ailleurs : on montre autre chose
    }
    static let patience: TimeInterval = 1.5

    private var local = Set<String>()         // apps dont on a entendu le son
    private var playing: [String: Bool] = [:]
    private var silentSince: [String: Date] = [:]
    private var current = ""
    private var started = false

    mutating func judge(_ app: String, isPlaying: Bool, sounds: Bool, now: Date = Date()) -> Verdict {
        // Au lancement d'Island, une app en pause est supposée être d'ici.
        let launching = !started
        started = true
        // « Fraîche » : elle se met à jouer, ou revient au premier plan.
        let fresh = !(playing[app] ?? false) || current != app
        playing[app] = isPlaying
        current = app
        if sounds {
            local.insert(app)
            silentSince[app] = nil
            return .here
        }
        guard isPlaying else {
            silentSince[app] = nil
            if launching { local.insert(app) }
            return local.contains(app) ? .here : .elsewhere
        }
        if fresh {
            // Elle doit refaire ses preuves : le son a pu partir sur un autre appareil.
            local.remove(app)
            silentSince[app] = now
        }
        let since = silentSince[app] ?? now
        silentSince[app] = since
        let waited = now.timeIntervalSince(since) >= Self.patience
        if waited { local.remove(app) }
        // Un blanc entre deux titres ne fait rien disparaître.
        return local.contains(app) ? .here : waited ? .elsewhere : .pending
    }
}
