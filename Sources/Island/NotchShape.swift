import SwiftUI

/// La silhouette noire : coins du haut évasés vers l'écran, coins du bas arrondis.
struct NotchShape: Shape {
    var top: CGFloat
    var bottom: CGFloat
    /// Pilule façon iPhone : les quatre coins arrondis (rayon `bottom`).
    var pill = false

    // Permet à SwiftUI d'animer les coins en même temps que la taille.
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(top, bottom) }
        set { top = newValue.first; bottom = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        if pill {
            let radius = min(bottom, r.height / 2)
            return Path(roundedRect: r, cornerRadius: radius, style: .continuous)
        }
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + top, y: r.minY + top),
                       control: CGPoint(x: r.minX + top, y: r.minY))
        // En bas, de vrais arrondis (une courbe simple paraissait bien plus serrée, à rayon égal, que la pilule).
        let b = min(bottom, r.height - top), k = b * 0.42
        p.addLine(to: CGPoint(x: r.minX + top, y: r.maxY - b))
        p.addCurve(to: CGPoint(x: r.minX + top + b, y: r.maxY),
                   control1: CGPoint(x: r.minX + top, y: r.maxY - k), control2: CGPoint(x: r.minX + top + k, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - top - b, y: r.maxY))
        p.addCurve(to: CGPoint(x: r.maxX - top, y: r.maxY - b),
                   control1: CGPoint(x: r.maxX - top - k, y: r.maxY), control2: CGPoint(x: r.maxX - top, y: r.maxY - k))
        p.addLine(to: CGPoint(x: r.maxX - top, y: r.minY + top))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY),
                       control: CGPoint(x: r.maxX - top, y: r.minY))
        p.closeSubpath()
        return p
    }
}
