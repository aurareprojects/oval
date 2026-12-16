import Foundation

/// Les « modes » de l'îlot : ce qu'il montre. Le lecteur est le premier ; les autres arrivent un par un
/// (voir docs/AUDIT.md, phases 5 et 6). Un mode inconnu d'une télécommande = elle reste sur le lecteur.
enum IslandMode: String {
    case player     // ce qui joue (défaut)
    case files      // transfert de fichiers Mac ↔ téléphone (phase 6)
}

/// Un téléphone branché en ce moment.
struct Phone: Equatable {
    let id: Int            // identifie la connexion (deux téléphones peuvent porter le même nom)
    let name: String
}

/// Un transfert de fichier en cours (ou fini), dans un sens ou dans l'autre : ce que la carte « fichiers » montre.
struct Transfer: Equatable {
    /// Fini : quand la carte s'en ira (le compte à rebours affiché).
    var closesAt: Date?
    enum Direction { case out, incoming }
    enum State { case active, done, failed }
    var name: String
    var phone: String
    var direction: Direction
    var fraction: Double = 0
    var state: State = .active
    var preparing = false       // un dossier qu'on compresse avant de l'envoyer
    var url: URL?               // le fichier (pour son icône et « Afficher »)
}
