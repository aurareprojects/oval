import Foundation

/// Qui a le droit de compter comme une « lecture » quand tout ce qu'on sait, c'est qu'il fait du son.
/// Règles pures (aucun appel à macOS), testées par `sh tests/run.sh`.
enum SoundRules {
    /// Déjà suivies autrement, ou bruits du système.
    static let ignored = ["app.aurare.island", "com.apple.systemsoundserverd", "systemsoundserverd",
                          "com.apple.audio", "com.apple.accessibility", "com.apple.CoreSpeech",
                          "com.apple.siri", "com.apple.assistant", "com.apple.notificationcenterui"]

    /// Les seules apps d'Apple dont un son est une lecture. Tout le reste de macOS (Réglages et ses
    /// extensions, Centre de contrôle, App Store, Utilitaire de disque…) fait des bruits, pas de la musique.
    static let applePlayers = ["com.apple.quicklook", "com.apple.quicktimeplayerx", "com.apple.finder", "com.apple.preview",
                               "com.apple.podcasts", "com.apple.tv", "com.apple.imovieapp", "com.apple.garageband",
                               "com.apple.finalcut", "com.apple.voicememos", "com.apple.mobilesms", "com.apple.mail",
                               "com.apple.notes", "com.apple.iwork.", "com.apple.photos", "com.apple.logic",
                               "com.apple.motionapp", "com.apple.facetime", "com.apple.books", "com.apple.ibooksx"]

    /// Utilitaires qui sonnent en fin de tâche.
    static let utilities = ["com.macpaw."]

    /// Logiciels de musique et de montage. Ils gardent la carte son ouverte (entrée comprise) même sans rien faire,
    /// et s'arrêtent et repartent sans cesse pendant qu'on travaille.
    static func studio(_ bundle: String) -> Bool {
        ["com.ableton.", "com.apple.logic", "com.blackmagic-design."].contains { bundle.lowercased().hasPrefix($0) }
    }

    /// Un son de cette app peut-il être une lecture ? `inDock` : elle a une icône dans le Dock ;
    /// faux pour une app de barre des menus ou un agent, nil si macOS ne la connaît pas comme app.
    static func media(_ bundle: String, inDock: Bool?) -> Bool {
        guard !bundle.isEmpty else { return false }
        let id = bundle.lowercased()
        if ignored.contains(where: { id.hasPrefix($0.lowercased()) }) { return false }
        if utilities.contains(where: { id.hasPrefix($0) }) { return false }
        if id.hasPrefix("com.apple.") { return applePlayers.contains { id.hasPrefix($0) } }
        if studio(bundle) { return true }
        return inDock != false
    }

    /// Combien de temps le son doit tenir avant d'envoyer Espace à Ableton ou DaVinci.
    /// Un lecteur connu (musique, vidéo de navigateur) : tout de suite. Une app dont on n'entend
    /// que le son : le temps d'être sûr que ce n'est pas un jingle.
    static func patienceBeforeStudioStop(onlyHeard: Bool) -> TimeInterval { onlyHeard ? 2.5 : 0 }
}
