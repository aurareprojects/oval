import SwiftUI

/// Le cœur de Deezer : le tracé officiel (son icône « HeartFilledIcon », arcs convertis en courbes).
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
        path.move(to: p(0.9754, 0.2811))
        path.addCurve(to: p(0.8966, 0.1362), control1: p(0.9679, 0.2213), control2: p(0.9407, 0.1712))
        path.addCurve(to: p(0.7264, 0.0921), control1: p(0.8485, 0.0961), control2: p(0.7865, 0.0800))
        path.addCurve(to: p(0.6002, 0.1510), control1: p(0.6813, 0.1005), control2: p(0.6386, 0.1222))
        path.addCurve(to: p(0.5000, 0.2523), control1: p(0.5626, 0.1797), control2: p(0.5288, 0.2138))
        path.addCurve(to: p(0.3998, 0.1510), control1: p(0.4712, 0.2138), control2: p(0.4374, 0.1797))
        path.addCurve(to: p(0.2736, 0.0921), control1: p(0.3614, 0.1222), control2: p(0.3186, 0.1005))
        path.addCurve(to: p(0.1034, 0.1362), control1: p(0.2135, 0.0800), control2: p(0.1515, 0.0961))
        path.addCurve(to: p(0.0246, 0.2811), control1: p(0.0593, 0.1712), control2: p(0.0321, 0.2213))
        path.addCurve(to: p(0.1460, 0.6387), control1: p(0.0092, 0.4048), control2: p(0.0771, 0.5470))
        path.addCurve(to: p(0.2878, 0.7935), control1: p(0.1882, 0.6953), control2: p(0.2357, 0.7472))
        path.addCurve(to: p(0.4690, 0.9140), control1: p(0.3426, 0.8424), control2: p(0.4036, 0.8830))
        path.addCurve(to: p(0.5000, 0.9200), control1: p(0.4786, 0.9185), control2: p(0.4897, 0.9200))
        path.addCurve(to: p(0.5310, 0.9140), control1: p(0.5103, 0.9200), control2: p(0.5214, 0.9185))
        path.addCurve(to: p(0.7193, 0.7871), control1: p(0.5992, 0.8816), control2: p(0.6627, 0.8388))
        path.addCurve(to: p(0.8540, 0.6387), control1: p(0.7686, 0.7424), control2: p(0.8137, 0.6927))
        path.addCurve(to: p(0.9754, 0.2811), control1: p(0.9229, 0.5470), control2: p(0.9908, 0.4048))
        path.closeSubpath()
        return path
    }
}
