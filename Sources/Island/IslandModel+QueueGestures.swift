import SwiftUI

// « À suivre » : les gestes sur une ligne (glisser par la poignée, balayer).
extension IslandModel {
    // Geste en cours sur la liste : glisser une ligne (poignée) ou la balayer vers la droite.
    static let swipeWidth: CGFloat = Tokens.swipe
    /// Balayée à gauche comme sur iPhone : un petit balayage ouvre la corbeille, qui attend un clic ;
    /// tirée jusqu'à la moitié de la liste, elle se bloque là, en rouge : lâchée, elle est retirée.
    static let removeAt: CGFloat = 156
    /// Là où la ligne se pose quand la corbeille est ouverte.
    static let removeStop: CGFloat = Tokens.action + UpNextPanel.rowPad
    /// `queueRevealed` d'une ligne ouverte sur sa corbeille (à droite), et non sur ses boutons (à gauche).
    static func bin(_ key: String) -> String { "bin:" + key }

    /// Où est la ligne : sous le doigt, ouverte d'un côté, ou à sa place. `width` : ouverte sur ses boutons.
    func queueRowX(_ key: String, width: CGFloat) -> CGFloat {
        if let swipe = queueSwipe, swipe.key == key { return swipe.x }
        if queueRevealed == key { return width }
        if queueRevealed == Self.bin(key) { return -Self.removeStop }
        return 0
    }

    func queueDragChanged(_ item: NowQueue.Item, dy: CGFloat) {
        guard let from = queue.firstIndex(where: { $0.key == item.key }) else { return }
        if queueRevealed != nil { queueCloseReveal() }      // on soulève la ligne : plus de boutons ni de corbeille autour
        queueDrag = (item.key, from, dy)
    }

    /// Où la ligne tirée tomberait.
    var queueTarget: Int? {
        guard let drag = queueDrag else { return nil }
        let rows = min(queue.count, UpNextPanel.maxRows)
        return min(max(drag.from + Int((drag.dy / UpNextPanel.row).rounded()), 0), max(rows - 1, 0))
    }

    func queueDragEnded() {
        guard let drag = queueDrag, let to = queueTarget, let item = queue.first(where: { $0.key == drag.key }) else { return }
        queueDrag = nil
        if to != drag.from { queueMove(item, to: to) }
    }

    /// `drag` : de combien le doigt a bougé depuis le début du geste.
    func queueSwipeChanged(_ key: String, drag: CGFloat, width: CGFloat) {
        queueSwipeLimit = width
        // Une seule ligne découverte à la fois : en balayer une autre referme la première.
        if let open = queueRevealed, open != key, open != Self.bin(key) { withAnimation(Theme.close) { queueRevealed = nil } }
        let start: CGFloat = queueRevealed == key ? width : queueRevealed == Self.bin(key) ? -Self.removeStop : 0
        // Vers la gauche (la corbeille) : seulement pour un titre de la file, pas pour un résultat de recherche.
        // Une ligne ouverte d'un côté se referme d'abord : elle ne passe pas de l'autre dans le même geste.
        let removable = canShowQueue && !spotified && !searching && queue.contains { $0.key == key }
        var x = start + drag
        if start > 0 || !removable { x = max(x, 0) }
        if start < 0 { x = min(x, 0) }
        x = max(x, -Self.removeAt)
        // Au-delà des boutons, la ligne suit encore un peu, de moins en moins : l'élastique.
        if x > width {
            let over = x - width
            // Tirée bien au-delà : « En premier » s'allume, lâcher suffit. Pas pour le titre qui est déjà en haut.
            let armable = key.hasPrefix("history:") ? true : spotified ? (searching ? !searchAdded.contains(key) : true) : searching ? !searchAdded.contains(key) : queueCanMove && !(queue.first?.key == key && queue.first.map(isMarked) == true)
            // Elle bute vite : 42 points de plus au maximum, « En premier » s'allume à 26.
            x = width + (armable ? 42 * over / (over + 38) : 16 * over / (over + 50))
        }
        let armAt = width + Tokens.armPull
        if (x >= armAt) != ((queueSwipe?.x ?? 0) >= armAt), Settings.shared.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
        queueSwipe = (key, x)
    }

    func queueSwipeEnded() {
        guard let swipe = queueSwipe else { return }
        if swipe.x <= -Self.removeAt, let item = queue.first(where: { $0.key == swipe.key }) {
            queueSwipe = nil
            queueRevealed = nil
            return queueRemove(item)
        }
        if swipe.x >= queueSwipeLimit + Tokens.armPull {
            // Elle se referme d'abord, puis le titre remonte.
            withAnimation(Theme.open) { queueSwipe = nil; queueRevealed = nil }
            let key = swipe.key
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                guard let self else { return }
                if key.hasPrefix("history:") {
                    if let item = history.first(where: { $0.key == key }) { historyPick(item, .first) }
                } else if searching {
                    if let hit = searchHits.first(where: { $0.key == key }), !Search.isAlbum(key) { searchAdd(hit, last: false) }
                } else if let item = queue.first(where: { $0.key == key }) { if spotified { queueMoveLast(item) } else { queueMoveFirst(item) } }
            }
            return
        }
        // Le même petit rebond que la pilule qui s'ouvre.
        withAnimation(Theme.open) {
            if swipe.x > queueSwipeLimit * 0.4 { queueRevealed = swipe.key }
            else if swipe.x < -Self.removeStop * 0.5 { queueRevealed = Self.bin(swipe.key) }
            else { queueRevealed = nil }
            queueSwipe = nil
        }
    }

    func queueCloseReveal() { withAnimation(Theme.open) { queueRevealed = nil } }


}
