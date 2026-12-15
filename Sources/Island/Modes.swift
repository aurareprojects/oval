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
