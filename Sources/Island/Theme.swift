import SwiftUI

// Toutes les tailles et les animations sont ici : c'est le fichier à modifier
// pour changer l'allure de l'îlot. Les valeurs sont en points.
enum Theme {
    // Replié : ce qui dépasse de chaque côté de l'encoche.
    static let noticeWing: CGFloat = 112
    static let wing: CGFloat = 36
    static let hoverGrow = CGSize(width: 10, height: 3)

    // Étendu.
    static let expandedWidth: CGFloat = 372
    static let expandedExtraHeight: CGFloat = 148   // sous l'encoche (sans les pilules des pages : la marge du bas est celle de 1.2.90)
    static let bigCoverSide: CGFloat = 196          // pochette agrandie par un toucher (Andy, 18/12)
    static let bigCoverGap: CGFloat = 12            // sa place en plus : la ligne du titre garde sa hauteur, la pochette ne passe plus à côté mais au-dessus
    static let fromHeight: CGFloat = 24             // « Lecture depuis… », au-dessus du titre
    static let calendarWidth: CGFloat = 270         // l'agenda, qui s'ajoute à droite du lecteur (l'îlot s'élargit)
    static let notifWidth: CGFloat = 280            // les notifications, qui s'ajoutent à gauche du lecteur
    static let pagedExtraHeight: CGFloat = 20       // de la place en plus sous les commandes quand les pilules des pages sont là (Andy, 17/12)
    static let queueTrim: CGFloat = 11              // la barre de recherche monte presque à la place des pilules (Andy, 18/12)
    static let dotsHeight: CGFloat = 10             // les points des pages, en bas

    // Coins : (haut évasé, bas arrondi)
    static let collapsedCorners: (top: CGFloat, bottom: CGFloat) = (8, 12)
    static let expandedCorners: (top: CGFloat, bottom: CGFloat) = (14, 42)
    static let bannerCorners: (top: CGFloat, bottom: CGFloat) = (10, 30)

    // Pilule (écrans sans encoche).
    static let pill = CGSize(width: 126, height: 32)
    static let pillMargin: CGFloat = 6           // sous le bord de l'écran
    static let pillExpandedTop: CGFloat = 12
    static let pillExpandedCorner: CGFloat = 42

    // Ressorts. response = durée ressentie, damping = 1 sans rebond.
    static let open = Animation.spring(response: 0.42, dampingFraction: 0.76)
    static let close = Animation.spring(response: 0.36, dampingFraction: 0.9)
    /// Lâcher au bout des pages : ça rebondit (le même élan qu'à l'ouverture, un peu plus souple).
    static let bounce = Animation.spring(response: 0.5, dampingFraction: 0.5)
    static let hover = Animation.spring(response: 0.3, dampingFraction: 0.65)
}
