import SwiftUI

/// Le logo d'un site connu, dessiné (rien à télécharger), comme son icône officielle : YouTube = carré blanc, bouton rouge, triangle blanc.
/// Le même dessin sur Android (`PlatformLogo.java`). Les logos des apps (Apple Music : fond blanc, note noire) sont les mêmes partout.
struct PlatformLogo: View {
    let kind: String

    var body: some View {
        GeometryReader { box in
            let s = min(box.size.width, box.size.height) * 0.84      // la marge d'une icône d'app : tous les logos paraissent de la même taille
            ZStack {
                RoundedRectangle(cornerRadius: s * 0.22, style: .continuous).fill(kind == "deezer" ? Color.black : Color.white)
                if kind == "deezer" {      // le cœur violet de 2023 (même dessin sur Android)
                    DeezerLogo.path(in: CGRect(x: s * 0.19, y: s * 0.19, width: s * 0.62, height: s * 0.62)).fill(Color(red: 0.639, green: 0.208, blue: 1))
                } else {
                    RoundedRectangle(cornerRadius: s * 0.14, style: .continuous).fill(Color(red: 1, green: 0, blue: 0))
                        .frame(width: s * 0.74, height: s * 0.52)
                    Path { p in      // le triangle de lecture
                        p.move(to: CGPoint(x: s * 0.42, y: s * 0.34))
                        p.addLine(to: CGPoint(x: s * 0.42, y: s * 0.66))
                        p.addLine(to: CGPoint(x: s * 0.68, y: s * 0.50))
                        p.closeSubpath()
                    }.fill(.white)
                }
            }
            .frame(width: s, height: s)
            .frame(width: box.size.width, height: box.size.height)
        }
    }
}
