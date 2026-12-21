import SwiftUI

/// Le logo d'un site connu, dessiné (rien à télécharger), comme son icône officielle : YouTube = carré blanc, bouton rouge, triangle blanc.
/// Le même dessin sur Android (`PlatformLogo.java`). Les logos des apps (Apple Music : fond blanc, note noire) sont les mêmes partout.
struct PlatformLogo: View {
    let kind: String

    var body: some View {
        GeometryReader { box in
            let s = min(box.size.width, box.size.height) * 0.84      // la marge d'une icône d'app : tous les logos paraissent de la même taille
            ZStack {
                RoundedRectangle(cornerRadius: s * 0.22, style: .continuous).fill(.white)
                if kind == "deezer" {      // cinq barres en escalier, les couleurs de Deezer (même dessin sur Android)
                    let colors: [Color] = [Color(red: 0.25, green: 0.67, blue: 0.36), Color(red: 0.93, green: 0.76, blue: 0), Color(red: 0.93, green: 0.48, blue: 0.11), Color(red: 0.9, green: 0.17, blue: 0.35), Color(red: 0.55, green: 0.3, blue: 0.69)]
                    let tops: [CGFloat] = [0.62, 0.52, 0.40, 0.28, 0.18]
                    let bw = s * 0.12, gap = s * 0.025
                    ZStack { ForEach(0..<5, id: \.self) { i in
                        RoundedRectangle(cornerRadius: bw * 0.2).fill(colors[i])
                            .frame(width: bw, height: s * (0.80 - tops[i]))
                            .position(x: (s - (5 * bw + 4 * gap)) / 2 + CGFloat(i) * (bw + gap) + bw / 2, y: s * tops[i] + s * (0.80 - tops[i]) / 2)
                    } }.frame(width: s, height: s)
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
