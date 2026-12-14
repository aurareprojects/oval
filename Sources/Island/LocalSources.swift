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

    private var local = Set<String>()         // apps dont le son vient d'être entendu
    private var silent = Set<String>()        // annoncées en lecture sans aucun son : ailleurs
    private var playing: [String: Bool] = [:]
    private var silentSince: [String: Date] = [:]
    private var current = ""

    mutating func judge(_ app: String, isPlaying: Bool, sounds: Bool, now: Date = Date()) -> Verdict {
        // « Fraîche » : elle se met à jouer, ou revient au premier plan.
        let fresh = !(playing[app] ?? false) || current != app
        playing[app] = isPlaying
        current = app
        if sounds {
            local.insert(app)
            silent.remove(app)
            silentSince[app] = nil
            return .here
        }
        guard isPlaying else {
            silentSince[app] = nil
            // En pause : seule une app vue « en lecture » sans son reste cachée.
            return silent.contains(app) ? .elsewhere : .here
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
        if local.contains(app) { return .here }
        // Retenue comme « ailleurs » seulement après le délai : mise en pause avant (lecture puis
        // pause coup sur coup, le son n'ayant pas eu le temps de sortir), elle disparaissait.
        guard waited else { return .pending }
        silent.insert(app)
        return .elsewhere
    }
}
