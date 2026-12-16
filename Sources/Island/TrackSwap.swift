import SwiftUI

// Le changement de titre : la pochette bascule sur elle-même avec un coup de flou, les barres
// s'écrasent puis se rouvrent dans la nouvelle couleur. Même dessin sur Android (CoverSwap.java).

/// Où en est le mouvement. `holding` : première moitié, l'ancienne image (ou couleur) reste.
final class SwapMotion<Value>: ObservableObject {
    @Published var held: Value?
    @Published var holding = false
    @Published var amount: CGFloat = 0      // 0 au repos, ±1 au milieu du mouvement
    private var turn = 0

    func run(from old: Value) {
        turn += 1
        let mine = turn
        if !holding { held = old }
        holding = true
        withAnimation(.easeIn(duration: 0.17).speed(Theme.speed)) { amount = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            guard let self, mine == turn else { return }
            var cut = Transaction()
            cut.disablesAnimations = true
            withTransaction(cut) { self.holding = false; self.amount = -1 }
            DispatchQueue.main.async {
                withAnimation(.spring(response: 0.42, dampingFraction: 0.68).speed(Theme.speed)) { self.amount = 0 }
            }
        }
    }
}

struct FlipArtwork: View {
    let image: NSImage?
    let key: String
    let playing: Bool
    let radius: CGFloat
    @StateObject private var motion = SwapMotion<NSImage?>()

    var body: some View {
        Artwork(image: motion.holding ? (motion.held ?? nil) : image)
            // L'arrondi avant le rétrécissement de la pause : il rétrécit avec la pochette.
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .blur(radius: abs(motion.amount) * 6)
            .rotation3DEffect(.degrees(Double(motion.amount) * 90), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            .scaleEffect(playing ? 1 : 0.92)
            .animation(.spring(response: 0.35, dampingFraction: 0.6).speed(Theme.speed), value: playing)
            // `image` vaut encore l'ancienne pochette dans cette fermeture.
            .onChange(of: key) { [image] _ in motion.run(from: image) }
    }
}

struct SwapEqualizer: View {
    let playing: Bool
    let colors: [NSColor]
    let key: String
    @StateObject private var motion = SwapMotion<[NSColor]>()

    var body: some View {
        Group {
            let shown = motion.holding ? (motion.held ?? colors) : colors
            if Theme.clock != nil { DemoBars(playing: playing, colors: shown) } else { Equalizer(playing: playing, colors: shown) }
        }
            .scaleEffect(x: 1, y: max(1 - 0.88 * abs(motion.amount), 0.08))
            .onChange(of: key) { [colors] _ in motion.run(from: colors) }
    }
}
