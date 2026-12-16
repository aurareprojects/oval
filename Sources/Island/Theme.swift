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
    static let expandedExtraHeight: CGFloat = 148   // sous l'encoche
    static let fromHeight: CGFloat = 24             // « Lecture depuis… », au-dessus du titre
    static let calendarWidth: CGFloat = 270         // l'agenda, qui s'ajoute à droite du lecteur (l'îlot s'élargit)
    static let notifWidth: CGFloat = 280            // les notifications, qui s'ajoutent à gauche du lecteur
    static let dotsHeight: CGFloat = 10             // les points des pages, en bas

    // Coins : (haut évasé, bas arrondi)
    static let collapsedCorners: (top: CGFloat, bottom: CGFloat) = (8, 12)
    static let expandedCorners: (top: CGFloat, bottom: CGFloat) = (14, 30)

    // Pilule (écrans sans encoche).
    static let pill = CGSize(width: 126, height: 32)
    static let pillMargin: CGFloat = 6           // sous le bord de l'écran
    static let pillExpandedTop: CGFloat = 12
    static let pillExpandedCorner: CGFloat = 42

    // Ressorts. response = durée ressentie, damping = 1 sans rebond.
    static var open: Animation { Animation.spring(response: 0.42, dampingFraction: 0.76).speed(speed) }
    static var close: Animation { Animation.spring(response: 0.36, dampingFraction: 0.9).speed(speed) }
    static var hover: Animation { Animation.spring(response: 0.3, dampingFraction: 0.65).speed(speed) }

    // Pour filmer la démo du site (voir Demo.swift) : 1 et nil dans l'app.
    static var speed = 1.0
    static var clock: Double?
}
