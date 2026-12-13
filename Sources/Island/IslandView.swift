import SwiftUI

// Pas de @State dans ce projet : il demande Xcode complet pour compiler.
// L'état vit dans IslandModel.

struct IslandView: View {
    @ObservedObject var model: IslandModel

    var body: some View {
        let open = model.expanded
        let corners = open ? Theme.expandedCorners : Theme.collapsedCorners
        let size = model.size
        let shape = NotchShape(top: corners.top, bottom: corners.bottom)

        // Pochette et barres : une seule vue chacune, qui glisse d'une place à l'autre.
        let wide = model.track?.isWide ?? false
        let art: CGSize = wide ? (open ? CGSize(width: 96, height: 54) : CGSize(width: 22, height: 13))
                               : (open ? CGSize(width: 60, height: 60) : CGSize(width: 20, height: 20))
        let artOrigin = open
            ? CGPoint(x: 32, y: model.notch.height + 8)
            : CGPoint(x: Theme.collapsedCorners.top + 8, y: (size.height - art.height) / 2)
        let barsOrigin = open
            ? CGPoint(x: size.width - 32 - 22, y: model.notch.height + 30)
            : CGPoint(x: size.width - Theme.collapsedCorners.top - 8 - 22, y: (size.height - 14) / 2)

        ZStack(alignment: .topLeading) {
            shape.fill(.black)

            if open, model.track != nil {
                ExpandedContent(model: model)
                    .padding(.top, model.notch.height + 8)
                    .frame(width: Theme.expandedWidth, alignment: .top)
                    .transition(.modifier(active: Appear(progress: 0), identity: Appear(progress: 1)))
            }

            if let track = model.track {
                Artwork(image: track.artwork)
                    .frame(width: art.width, height: art.height)
                    .clipShape(RoundedRectangle(cornerRadius: open ? 12 : 5, style: .continuous))
                    .offset(x: artOrigin.x, y: artOrigin.y)

                Equalizer(playing: track.isPlaying, tint: track.tint.map(Color.init(nsColor:)) ?? .white)
                    .frame(width: 22, height: 14)
                    .offset(x: barsOrigin.x, y: barsOrigin.y)
            } else if open {
                Text("Rien en lecture")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(width: size.width, height: size.height - model.notch.height)
                    .offset(y: model.notch.height)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .clipShape(shape)
        .contentShape(shape)
        .shadow(color: .black.opacity(open ? 0.45 : 0), radius: 14, y: 6)
        .onTapGesture {
            if !model.expanded { withAnimation(Theme.open) { model.expanded = true } }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }
}

/// Le contenu déplié arrive avec un léger flou, comme les animations d'Apple.
struct Appear: ViewModifier {
    var progress: CGFloat
    func body(content: Content) -> some View {
        content
            .opacity(progress)
            .blur(radius: (1 - progress) * 8)
            .scaleEffect(0.9 + 0.1 * progress, anchor: .top)
    }
}

/// La pochette, ou un dessin neutre quand l'app n'en donne pas.
struct Artwork: View {
    let image: NSImage?

    var body: some View {
        GeometryReader { g in
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
                    .frame(width: g.size.width, height: g.size.height)
                    .clipped()
            } else {
                ZStack {
                    Color.white.opacity(0.12)
                    Image(systemName: "music.note")
                        .font(.system(size: g.size.width * 0.45, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
        }
    }
}

/// Barres qui dansent pendant la lecture (animation décorative, pas le vrai son).
struct Equalizer: View {
    var playing: Bool
    var tint: Color

    var body: some View {
        // `paused` : aucun calcul quand rien ne joue.
        TimelineView(.animation(minimumInterval: 1 / 20, paused: !playing)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2) {
                ForEach(0..<5, id: \.self) { i in
                    let wave = abs(sin(t * (3.1 + Double(i) * 0.9) + Double(i) * 1.7))
                    Capsule()
                        .fill(tint)
                        .frame(width: 2.5, height: playing ? 4 + 10 * wave : 3)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
