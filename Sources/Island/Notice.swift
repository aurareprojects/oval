import SwiftUI

/// Alerte brève dans l'îlot replié : une icône et un titre à gauche, une valeur à droite.
struct Notice: Equatable {
    let symbol: String
    let title: String
    var detail = ""
    /// Jauge entre 0 et 1, à la place du texte de droite (volume).
    var level: Double?
    var tint: Color = .white
    var glow = false
    /// Façon dont la jauge rejoint sa nouvelle valeur.
    var speed = "fast"
}

struct NoticeView: View {
    let notice: Notice
    /// Largeur laissée à l'encoche, au milieu.
    let gap: CGFloat
    let side: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: notice.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(notice.tint)
                    .frame(width: 18)
                if !notice.title.isEmpty { Text(notice.title).lineLimit(1).truncationMode(.tail) }
                Spacer(minLength: 0)
            }
            .padding(.leading, side)
            .frame(maxWidth: .infinity)
            Color.clear.frame(width: gap)
            HStack(spacing: 6) {
                Spacer(minLength: 0)
                if let level = notice.level {
                    let motion: Animation? = notice.speed == "instant" ? nil
                        : .smooth(duration: notice.speed == "smooth" ? 0.35 : 0.15)
                    Capsule().fill(.white.opacity(0.22))
                        .frame(width: 46, height: 5)
                        .overlay(alignment: .leading) {
                            Capsule().fill(notice.tint).frame(width: 46 * min(max(level, 0), 1))
                                .shadow(color: notice.glow ? notice.tint.opacity(0.9) : .clear, radius: 5)
                        }
                        .animation(motion, value: level)
                        .transition(.opacity)
                }
                Text(notice.detail).lineLimit(1).monospacedDigit().foregroundStyle(notice.tint)
            }
            // La jauge laisse sa place à « En pause » en fondu.
            .animation(.easeInOut(duration: 0.28), value: notice.level == nil)
            .padding(.trailing, side)
            .frame(maxWidth: .infinity)
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.white)
    }
}
