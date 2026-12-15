import SwiftUI

/// Le cœur de Deezer : deux lobes galbés qui se rejoignent en une pointe légèrement arrondie.
/// Vide (contour) ou plein selon `filled`.
struct DeezerHeart: View {
    var filled: Bool

    var body: some View {
        if filled { HeartShape().fill(.foreground) } else { HeartShape().stroke(.foreground, style: StrokeStyle(lineWidth: 1.4, lineJoin: .round)) }
    }
}

private struct HeartShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width, h = rect.height
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * w, y: rect.minY + y * h) }
        var path = Path()
        path.move(to: p(0.5, 0.95))
        // Côté gauche : de la pointe jusqu'au creux du haut, en passant par le lobe.
        path.addCurve(to: p(0.04, 0.34), control1: p(0.30, 0.80), control2: p(0.04, 0.60))
        path.addCurve(to: p(0.5, 0.22), control1: p(0.04, 0.06), control2: p(0.40, 0.04))
        path.addCurve(to: p(0.96, 0.34), control1: p(0.60, 0.04), control2: p(0.96, 0.06))
        path.addCurve(to: p(0.5, 0.95), control1: p(0.96, 0.60), control2: p(0.70, 0.80))
        path.closeSubpath()
        return path
    }
}
