import SwiftUI

/// Le logo d'un site connu, dessiné (rien à télécharger) : un carré arrondi à ses couleurs. Le même dessin sur Android (`PlatformLogo.java`).
struct PlatformLogo: View {
    let kind: String

    var body: some View {
        GeometryReader { box in
            let s = min(box.size.width, box.size.height) * 0.84      // la marge d'une icône d'app : tous les logos paraissent de la même taille
            ZStack {
                RoundedRectangle(cornerRadius: s * 0.28, style: .continuous).fill(Color(red: 1, green: 0, blue: 0.2))
                Path { p in      // le triangle de lecture
                    p.move(to: CGPoint(x: s * 0.40, y: s * 0.30))
                    p.addLine(to: CGPoint(x: s * 0.40, y: s * 0.70))
                    p.addLine(to: CGPoint(x: s * 0.72, y: s * 0.50))
                    p.closeSubpath()
                }.fill(.white)
            }
            .frame(width: s, height: s)
        }
    }
}
