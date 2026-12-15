import SwiftUI

/// Pièces des préférences : cartes, interrupteurs, curseurs et tuiles.
enum Look {
    static let accent = Color(red: 0.43, green: 0.82, blue: 0.75)
    static let background = Color(red: 0.146, green: 0.150, blue: 0.178)
    static let sidebar = Color(red: 0.154, green: 0.158, blue: 0.184)
    static let card = Color.white.opacity(0.045)
    static let line = Color.white.opacity(0.10)
}

/// Carré arrondi coloré de la barre latérale et des titres.
struct PageIcon: View {
    let symbol: String
    let color: Color
    var size: CGFloat = 22

    var body: some View {
        Group {
            if symbol == "calendar" {
                VStack(spacing: 0) {
                    Color(red: 0.90, green: 0.32, blue: 0.38).frame(height: size * 0.3)
                    Text("\(Calendar.current.component(.day, from: Date()))")
                        .font(.system(size: size * 0.48, weight: .bold))
                        .foregroundStyle(.black.opacity(0.85))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .background(.white)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.52, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(color.gradient)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
    }
}

/// Carte arrondie : ses lignes sont séparées par un trait.
struct Card<Content: View>: View {
    var title: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(tr(title)).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.55))
                    .padding(.leading, 8).padding(.top, 8)
            }
            VStack(spacing: 0) { content }
                .background(Look.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Look.line, lineWidth: 1))
        }
    }
}

/// Trait entre deux lignes (au-dessus de chaque ligne sauf la première).
struct Separator: View {
    var body: some View { Rectangle().fill(Look.line).frame(height: 1) }
}

private struct SwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Capsule()
            .fill(configuration.isOn ? Look.accent : Color.white.opacity(0.10))
            .frame(width: 44, height: 20)
            .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                Capsule().fill(.white).frame(width: 26, height: 16).padding(2)
                    .shadow(color: .black.opacity(0.25), radius: 1, y: 1)
            }
            .contentShape(Capsule())
            .onTapGesture { withAnimation(.snappy(duration: 0.2)) { configuration.isOn.toggle() } }
    }
}

/// Ligne avec interrupteur. `soon` : pas encore fait, grisée.
struct SwitchRow: View {
    let title: String
    var symbol: String?
    var icon: (String, Color)?
    @Binding var isOn: Bool
    var soon = false
    var first = false
    var play: (() -> Void)?

    init(_ title: String, isOn: Binding<Bool>, symbol: String? = nil, icon: (String, Color)? = nil,
         first: Bool = false, play: (() -> Void)? = nil) {
        (self.title, _isOn, self.symbol, self.icon, self.first, self.play) = (title, isOn, symbol, icon, first, play)
    }

    /// Réglage pas encore fait.
    init(soon title: String, first: Bool = false, icon: (String, Color)? = nil) {
        (self.title, _isOn, soon, self.first, self.icon) = (title, .constant(false), true, first, icon)
    }

    var body: some View {
        if !first { Separator() }
        HStack(spacing: 10) {
            if let symbol {
                Image(systemName: symbol).foregroundStyle(Look.accent).font(.system(size: 14, weight: .semibold)).frame(width: 18)
            }
            if let icon { PageIcon(symbol: icon.0, color: icon.1, size: 20) }
            Text(tr(title))
            if let play {
                Button(action: play) { Image(systemName: "play.circle.fill").foregroundStyle(.white.opacity(0.5)) }
                    .buttonStyle(.plain)
            }
            Spacer()
            if soon { Image(systemName: "hammer.fill").font(.system(size: 11)).foregroundStyle(.white.opacity(0.35)).help("Pas encore fait") }
            Toggle("", isOn: $isOn).toggleStyle(SwitchStyle()).labelsHidden().disabled(soon)
        }
        .frame(height: 42)
        .padding(.horizontal, 12)
        .opacity(soon ? 0.45 : 1)
        .allowsHitTesting(!soon)
    }
}

/// Curseur à crans, valeur dans une pastille.
struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var step: Double = 1
    var unit = "s"
    var first = false
    var soon = false

    var body: some View {
        if !first { Separator() }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(tr(title))
                Spacer()
                Text("\(step < 1 ? String(format: "%.1f", value) : String(Int(value))) \(unit)")
                    .font(.system(size: 13, weight: .medium, design: .monospaced))
                    .padding(.horizontal, 9).frame(height: 24)
                    .overlay(Capsule().stroke(Look.line, lineWidth: 1))
            }
            GeometryReader { g in
                let knob: CGFloat = 20
                let x = CGFloat((value - range.lowerBound) / (range.upperBound - range.lowerBound)) * (g.size.width - knob)
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.12)).frame(height: 6)
                    Capsule().fill(Look.accent).frame(width: x + knob / 2, height: 6)
                    Capsule().fill(.white).frame(width: knob, height: 16).offset(x: x)
                        .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                }
                .frame(height: 16)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    let part = Double(min(max((drag.location.x - knob / 2) / (g.size.width - knob), 0), 1))
                    let raw = range.lowerBound + part * (range.upperBound - range.lowerBound)
                    let new = (raw / step).rounded() * step
                    if new != value { value = new }
                })
            }
            .frame(height: 16)
            HStack(spacing: 0) {
                let dots = min(Int((range.upperBound - range.lowerBound) / step), 9)
                ForEach(0...max(dots, 1), id: \.self) { i in
                    Circle().fill(.white.opacity(0.25)).frame(width: 2, height: 2)
                    if i < max(dots, 1) { Spacer(minLength: 0) }
                }
            }
            .padding(.horizontal, 9)
        }
        .padding(12)
        .opacity(soon ? 0.45 : 1)
        .allowsHitTesting(!soon)
    }
}

/// Une tuile à choisir : dessin au milieu, nom dessous, anneau quand elle est prise.
struct Tile: Identifiable {
    let id: String
    let title: String
    var symbol: String?
    var bar: [Color]?
    var glow = false
    var soon = false
}

struct TileRow: View {
    let tiles: [Tile]
    let selected: (String) -> Bool
    let pick: (String) -> Void
    var first = false

    var body: some View {
        if !first { Separator() }
        HStack(spacing: 12) {
            ForEach(tiles) { tile in
                let on = selected(tile.id)
                VStack(spacing: 7) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(tile.bar != nil ? Color.black : on ? Look.accent.opacity(0.2) : .white.opacity(0.06))
                        RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Look.line, lineWidth: 1)
                        if let bar = tile.bar {
                            ZStack(alignment: .leading) {
                                Capsule().fill(bar.last!.opacity(0.22)).frame(width: 70, height: 5)
                                Capsule().fill(LinearGradient(colors: bar, startPoint: .leading, endPoint: .trailing))
                                    .frame(width: 46, height: 5)
                                    .shadow(color: tile.glow ? bar.first!.opacity(0.9) : .clear, radius: 5)
                            }
                        } else if let symbol = tile.symbol {
                            Image(systemName: symbol).font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(on ? Look.accent : .white.opacity(0.55))
                        }
                    }
                    .frame(height: 40)
                    .padding(3)
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(on ? Look.accent : .clear, lineWidth: 2))
                    Text(tr(tile.title))
                        .font(.system(size: 12, weight: on ? .bold : .medium))
                        .foregroundStyle(on ? .white : .white.opacity(0.55))
                        .lineLimit(1)
                }
                .contentShape(Rectangle())
                .onTapGesture { if !tile.soon { withAnimation(.snappy(duration: 0.2)) { pick(tile.id) } } }
                .opacity(tile.soon ? 0.4 : 1)
                .help(tile.soon ? "Pas encore fait" : "")
            }
        }
        .padding(.horizontal, 9).padding(.vertical, 10)
    }

    /// Un choix parmi plusieurs.
    init(_ tiles: [Tile], _ choice: Binding<String>, first: Bool = false) {
        self.init(tiles, selected: { choice.wrappedValue == $0 }, pick: { choice.wrappedValue = $0 }, first: first)
    }

    init(_ tiles: [Tile], selected: @escaping (String) -> Bool, pick: @escaping (String) -> Void, first: Bool = false) {
        (self.tiles, self.selected, self.pick, self.first) = (tiles, selected, pick, first)
    }
}

/// Note sous une carte.
struct Note: View {
    let text: String
    var body: some View {
        Text(tr(text)).font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
    }
}
