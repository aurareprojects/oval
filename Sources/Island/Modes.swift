import Foundation

/// Les « modes » de l'îlot : ce qu'il montre. Le lecteur est le premier ; les autres arrivent un par un
/// (voir docs/AUDIT.md, phases 5 et 6). Un mode inconnu d'une télécommande = elle reste sur le lecteur.
enum IslandMode: String {
    case player     // ce qui joue (défaut)
    case files      // transfert de fichiers Mac ↔ téléphone (phase 6)
}

/// Un téléphone branché en ce moment.
struct Phone: Equatable {
    let name: String
}

/// Un transfert de fichier en cours (ou fini), dans un sens ou dans l'autre : ce que la carte « fichiers » montre.
struct Transfer: Equatable {
    enum Direction { case out, incoming }
    enum State { case active, done, failed }
    var name: String
    var phone: String
    var direction: Direction
    var fraction: Double = 0
    var state: State = .active
    var url: URL?               // le fichier (pour son icône et « Afficher »)
}
