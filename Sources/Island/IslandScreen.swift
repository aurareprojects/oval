import SwiftUI

/// L'îlot d'un écran : chaque écran a sa forme et s'ouvre de son côté.
final class IslandScreen: ObservableObject {
    @Published var expanded = false
    @Published var hovering = false
    /// Écran sans encoche : une pilule détachée du bord, comme sur iPhone.
    @Published var pill = false
    /// Taille de l'encoche, vraie ou dessinée.
    @Published var notch = CGSize(width: 185, height: 32)

    /// Espace entre le haut de l'écran et la pilule.
    var margin: CGFloat { pill ? Theme.pillMargin : 0 }

    /// Encoche corrigée par le réglage fin.
    var adjustedNotch: CGSize {
        pill ? Theme.pill : CGSize(width: notch.width + Settings.shared.notchWidth,
                                   height: notch.height + Settings.shared.notchHeight)
    }

    /// Ouvert : les coins évasés du haut, et la marge à gauche et à droite.
    var flare: CGFloat { pill ? 0 : Theme.expandedCorners.top }
    var sidePad: CGFloat { flare + (pill ? 20 : 16) }

    /// Au milieu d'une alerte : la caméra, ou presque rien sur une pilule.
    var noticeGap: CGFloat { pill ? 16 : adjustedNotch.width }

    /// Ce qu'il faut laisser vide en haut de la vue dépliée.
    var topInset: CGFloat { pill ? Theme.pillExpandedTop : adjustedNotch.height }

    /// Place de la ligne « Lecture depuis… », quand il y en a une.
    func fromHeight(_ model: IslandModel) -> CGFloat { model.track?.from == nil ? 0 : Theme.fromHeight }

    /// La pochette agrandie : carrée, ou en 16:9 pour une miniature de vidéo ; la même largeur utile que le lecteur.
    func bigCover(_ model: IslandModel) -> CGSize {
        let width = Theme.expandedWidth - 2 * sidePad
        let wide = model.shownTrack?.isWide ?? false
        return wide ? CGSize(width: width, height: (width * 9 / 16).rounded()) : CGSize(width: Theme.bigCoverSide, height: Theme.bigCoverSide)
    }

    /// L'îlot ouvert garde sa place et sa largeur : les pages (notifications, lecteur, agenda) glissent dedans.
    func shift(_ model: IslandModel) -> CGFloat { 0 }

    /// Taille de l'îlot dans son état actuel (coins compris).
    func size(_ model: IslandModel) -> CGSize {
        if expanded {
            // Même taille sur toutes les pages : les points ne bougent pas.
            // Les notifications ne changent pas la hauteur : l'îlot ne s'ouvre que sur le côté, la liste défile.
            let height = topInset + fromHeight(model) + Theme.expandedExtraHeight + (model.track?.from == nil ? 0 : 2)
                + (model.queueHeight > 0 ? Theme.pagedExtraHeight - 10 : model.paging ? Theme.pagedExtraHeight : 0)     // les pilules ne sont plus là quand la liste est ouverte
                + model.queueHeight - (model.queueHeight > 0 ? Theme.queueTrim : 0)
                + (model.coverBig ? bigCover(model).height + Theme.bigCoverGap : 0)      // la pochette agrandie pousse tout vers le bas
            // La page des notifications montre 3 ou 4 lignes (Android : pareil), pas une et demie : l'îlot s'agrandit pour elle.
            let rows = CGFloat(min(model.notifs.count, 4))
            let tall = model.notifsOpen && rows > 0 ? topInset + 30 + 28 + rows * 72 : 0
            return CGSize(width: Theme.expandedWidth, height: max(height, tall))
        }
        // Sans musique, pas d'« ailes » : la pochette et les barres se rangent.
        let wing = model.showsWings ? Theme.wing : 0
        let flare = pill ? 0 : Theme.collapsedCorners.top
        var size = CGSize(width: adjustedNotch.width + 2 * (wing + flare), height: adjustedNotch.height)
        if let banner = model.banner {
            return CGSize(width: Theme.expandedWidth, height: adjustedNotch.height + banner.height)
        }
        if model.notice != nil {
            size.width = noticeGap + 2 * (Theme.noticeWing + flare)
        } else if model.peeking && model.showsWings {
            size.width += 40
            size.height += 26
        }
        if hovering {
            size.width += Theme.hoverGrow.width
            size.height += Theme.hoverGrow.height
        }
        return size
    }
}
