import SwiftUI

/// Un évènement à montrer dans l'îlot ouvert.
struct DayEvent: Identifiable {
    let id: String
    let title: String
    let time: String
    let color: Color
    var past = false

    /// Ce qui tient dans l'îlot : au-delà de `limit`, les passés partent d'abord.
    static let limit = 6
    static func shown(_ all: [DayEvent]) -> [DayEvent] {
        var list = all
        while list.count > limit, let i = list.firstIndex(where: \.past) { list.remove(at: i) }
        return Array(list.prefix(limit))
    }

    /// Hauteur de la colonne (date + évènements).
    static func height(_ all: [DayEvent]) -> CGFloat {
        let count = shown(all).count
        return 48 + CGFloat(max(count, 1)) * 34 + (all.count > count ? 14 : 0)
    }
}

/// Moitié droite de l'îlot ouvert : le jour et les prochains évènements.
struct CalendarColumn: View {
    let events: [DayEvent]

    private static func day(_ format: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.dateFormat = format
        return f.string(from: Date())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Self.day("EEEE").uppercased()).font(.system(size: 10, weight: .bold))
                .foregroundStyle(Color(red: 0.93, green: 0.35, blue: 0.40))
            Text(Self.day("d")).font(.system(size: 34, weight: .regular)).padding(.top, -6)
            if events.isEmpty {
                Text("Rien de prévu aujourd'hui").font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
            }
            ForEach(DayEvent.shown(events)) { event in
                HStack(spacing: 6) {
                    Capsule().fill(event.color).frame(width: 2.5)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(event.title).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(event.color)
                        Text(event.time).font(.system(size: 10.5)).foregroundStyle(event.color.opacity(0.7))
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 4).padding(.vertical, 3)
                .frame(height: 30)
                .background(event.color.opacity(0.13), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .opacity(event.past ? 0.45 : 1)
            }
            if events.count > DayEvent.shown(events).count {
                Text("+ \(events.count - DayEvent.shown(events).count) autres").font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.45))
            }
        }
        .foregroundStyle(.white)
    }
}

/// Logo de qualité à côté du titre : sans perte (onde) ou Dolby Atmos (deux D).
struct QualityBadge: View {
    let kind: String

    var body: some View {
        Group {
            if kind == "atmos" {
                Canvas { context, size in
                    let w = size.width * 0.44, h = size.height
                    var left = Path()
                    left.addArc(center: CGPoint(x: 0, y: h / 2), radius: h / 2, startAngle: .degrees(-90),
                                endAngle: .degrees(90), clockwise: false)
                    var right = Path()
                    right.addArc(center: CGPoint(x: size.width, y: h / 2), radius: h / 2, startAngle: .degrees(90),
                                 endAngle: .degrees(270), clockwise: false)
                    _ = w
                    context.fill(left, with: .foreground)
                    context.fill(right, with: .foreground)
                }
                .frame(width: 14, height: 10)
            } else {
                Canvas { context, size in
                    // Trois boucles qui se suivent, comme une onde.
                    var wave = Path()
                    let mid = size.height / 2, step = size.width / 6
                    wave.move(to: CGPoint(x: 0, y: mid))
                    for i in 0..<6 {
                        let x = CGFloat(i) * step
                        let up: CGFloat = i % 2 == 0 ? -1 : 1
                        let tall = mid * (i == 2 || i == 3 ? 1.9 : 1.2)
                        wave.addQuadCurve(to: CGPoint(x: x + step, y: mid), control: CGPoint(x: x + step / 2, y: mid + up * tall))
                    }
                    context.stroke(wave, with: .foreground, style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
                }
                .frame(width: 18, height: 11)
            }
        }
        .foregroundStyle(.white.opacity(0.55))
        .help(kind == "atmos" ? "Dolby Atmos" : kind == "hires" ? "Sans perte haute résolution" : "Sans perte")
    }
}
