import SwiftUI

/// Un évènement à montrer dans l'îlot ouvert.
struct DayEvent: Identifiable {
    let id: String
    let title: String
    let time: String
    let color: Color
    var past = false
    var link: URL?                  // l'évènement dans l'app Calendrier

    /// La hauteur de la colonne : celle du lecteur (pochette, barre, boutons).
    static let height: CGFloat = 126
}

/// La page de l'agenda : le jour à gauche, les évènements de la journée à droite.
struct CalendarColumn: View {
    let events: [DayEvent]
    @StateObject private var edges = ScrollEdges()

    private static func day(_ format: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "fr_FR")
        f.dateFormat = format
        return f.string(from: Date())
    }

    private func showNext(_ list: ScrollViewProxy) {
        // Le prochain évènement avec une heure ; à défaut, le premier pas encore fini.
        guard let next = events.firstIndex(where: { !$0.past && $0.time != "Toute la journée" })
                ?? events.firstIndex(where: { !$0.past }) ?? events.indices.last else { return }
        // Trois lignes à l'écran : s'il est dans les trois dernières, on va tout en bas
        // (viser son bord haut laisserait la liste à mi-chemin).
        let atEnd = next >= events.count - 3
        let target = atEnd ? events[events.count - 1].id : events[next].id
        // La liste n'a sa taille qu'une fois l'îlot ouvert : on recommence après l'animation.
        for delay in [0.0, 0.1, 0.45] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { list.scrollTo(target, anchor: atEnd ? .bottom : .top) }
        }
    }

    private func row(_ event: DayEvent) -> some View {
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
        .frame(height: 34)
        .background(event.color.opacity(0.13), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        .opacity(event.past ? 0.45 : 1)
        .contentShape(Rectangle())
        .onTapGesture { if let link = event.link { NSWorkspace.shared.open(link) } }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                Text(Self.day("EEEE").uppercased()).font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color(red: 0.93, green: 0.35, blue: 0.40))
                Text(Self.day("d")).font(.system(size: 34, weight: .regular))
                Text(Self.day("MMMM")).font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
            }
            .frame(width: 70, alignment: .leading)
            if events.isEmpty {
                Text(tr("Rien de prévu aujourd'hui")).font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                // Toute la journée défile ; on arrive sur le prochain évènement.
                ScrollViewReader { list in
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 4) {
                            ForEach(events) { event in row(event).id(event.id) }
                        }
                    }
                    .frame(height: 110)         // trois lignes entières, jamais une moitié
                    .modifier(EdgeFade(edges: edges))
                    .onAppear { showNext(list) }
                    .onChange(of: events.map(\.id)) { showNext(list) }
                }
            }
        }
        .frame(height: DayEvent.height)
        .foregroundStyle(.white)
    }
}

/// Ce qu'il reste à faire défiler au-dessus et en dessous.
final class ScrollEdges: ObservableObject {
    @Published var above = false
    @Published var below = false
}

/// Un fondu vers le noir du côté où la liste continue, et seulement là.
struct EdgeFade: ViewModifier {
    @ObservedObject var edges: ScrollEdges

    func body(content: Content) -> some View {
        let faded = content.mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.black.opacity(edges.above ? 0 : 1), .black], startPoint: .top, endPoint: .bottom)
                    .frame(height: 20)
                Color.black
                LinearGradient(colors: [.black, .black.opacity(edges.below ? 0 : 1)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 20)
            }
            .animation(.easeOut(duration: 0.15), value: edges.above)
            .animation(.easeOut(duration: 0.15), value: edges.below)
        }
        if #available(macOS 15, *) {
            faded.onScrollGeometryChange(for: [Bool].self) { g in
                [g.contentOffset.y > 1, g.contentOffset.y + g.containerSize.height < g.contentSize.height - 1]
            } action: { _, now in
                edges.above = now[0]
                edges.below = now[1]
            }
        } else {
            content
        }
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
                // La vague « Sans perte » d'Apple Music : trois rubans qui s'entrelacent, de plus en plus hauts
                // vers le milieu, puis qui retombent.
                Canvas { context, size in
                    let mid = size.height / 2
                    for k in 0..<3 {
                        var ribbon = Path()
                        for step in 0...40 {
                            let u = Double(step) / 40
                            let x = (u * 0.58 + Double(k) * 0.21) * size.width
                            let amplitude = 0.55 + 0.45 * sin(Double.pi * u)
                            let y = mid - CGFloat(sin(u * Double.pi * 2) * amplitude) * (mid - 0.8)
                            let point = CGPoint(x: x, y: y)
                            if step == 0 { ribbon.move(to: point) } else { ribbon.addLine(to: point) }
                        }
                        context.stroke(ribbon, with: .foreground, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                    }
                }
                .frame(width: 24, height: 14)
            }
        }
        .foregroundStyle(.white.opacity(0.55))
        .help(kind == "atmos" ? "Dolby Atmos" : kind == "hires" ? "Sans perte haute résolution" : "Sans perte")
    }
}
