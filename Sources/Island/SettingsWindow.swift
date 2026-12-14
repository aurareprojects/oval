import AppKit
import SwiftUI

/// Fenêtre des préférences : barre latérale et groupes de réglages.
final class SettingsWindow {
    private var window: NSWindow?

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable],
                             backing: .buffered, defer: false)
            w.title = "Préférences d'Island"
            w.isReleasedWhenClosed = false
            w.contentViewController = NSHostingController(rootView: SettingsView(settings: .shared))
            w.setContentSize(NSSize(width: 720, height: 600))
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

private struct Page: Identifiable {
    let id, title, symbol: String
    let color: Color
    var soon: String? = nil      // texte des rubriques pas encore faites
}

private let groups: [(String, [Page])] = [
    ("", [Page(id: "general", title: "Général", symbol: "gearshape.fill", color: .gray)]),
    ("Activités", [
        Page(id: "playing", title: "Lecture en cours", symbol: "play.fill", color: .pink),
        Page(id: "calendar", title: "Calendrier", symbol: "calendar", color: .red,
             soon: "Prochain évènement, délai avant rappel, sons, choix des agendas."),
        Page(id: "lock", title: "Écran verrouillé", symbol: "lock.fill", color: .black,
             soon: "Lecteur et widgets sur l'écran verrouillé. Pas certain que macOS le permette."),
    ]),
    ("Notifications", [
        Page(id: "battery", title: "Batterie", symbol: "bolt.fill", color: .orange,
             soon: "Charge, batterie faible, mode économie."),
        Page(id: "connectivity", title: "Connectivité", symbol: "headphones", color: .green,
             soon: "Connexion des AirPods et casques, avec leur batterie."),
        Page(id: "focus", title: "Concentration", symbol: "moon.fill", color: .indigo,
             soon: "Changement de mode de concentration."),
        Page(id: "display", title: "Écran", symbol: "sun.max.fill", color: .purple,
             soon: "Barre de luminosité dans l'îlot."),
        Page(id: "sound", title: "Son", symbol: "speaker.wave.2.fill", color: .pink,
             soon: "Barre de volume dans l'îlot."),
    ]),
    ("Island", [Page(id: "about", title: "À propos", symbol: "info", color: .gray)]),
]

struct SettingsView: View {
    @ObservedObject var settings: Settings

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { settings.page }, set: { settings.page = $0 ?? "general" })) {
                ForEach(groups, id: \.0) { title, pages in
                    Section(title) {
                        ForEach(pages) { page in
                            HStack(spacing: 8) {
                                Image(systemName: page.symbol)
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 22, height: 22)
                                    .background(page.color.gradient, in: RoundedRectangle(cornerRadius: 6))
                                Text(page.title)
                                Spacer()
                                if page.soon != nil { Text("Bientôt").font(.caption2).foregroundStyle(.secondary) }
                            }
                            .tag(page.id)
                        }
                    }
                }
            }
            .navigationSplitViewColumnWidth(220)
        } detail: {
            let page = groups.flatMap(\.1).first { $0.id == settings.page }
            Form {
                switch settings.page {
                case "general": GeneralSettings(settings: settings)
                case "playing": PlayingSettings(settings: settings)
                case "about":
                    Section {
                        LabeledContent("Island", value: "0.1")
                        Text("La lecture du média système utilise mediaremote-adapter (Jonas van den Berg, licence BSD-3).")
                            .foregroundStyle(.secondary)
                    }
                default:
                    Section("Bientôt") { Text(page?.soon ?? "").foregroundStyle(.secondary) }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(page?.title ?? "")
        }
        .frame(minWidth: 700, minHeight: 560)
    }
}

/// Curseur avec sa valeur affichée.
private struct ValueSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let unit: String

    var body: some View {
        VStack(alignment: .leading) {
            LabeledContent(title, value: "\(Int(value)) \(unit)")
            Slider(value: Binding(get: { value }, set: { value = $0.rounded() }), in: range)
        }
    }
}

private struct GeneralSettings: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Section {
            Toggle("Ouvrir au démarrage", isOn: $settings.launchAtLogin)
            Toggle("Une seule musique à la fois", isOn: $settings.oneAtATime)
            Toggle("Cacher en plein écran", isOn: $settings.hideInFullscreen)
            Toggle("Cacher dans Mission Control", isOn: $settings.hideInMissionControl)
            Toggle("Cacher des captures d'écran", isOn: $settings.hideFromCapture)
            Toggle("Forcer l'encoche simulée", isOn: $settings.simulatedNotch)
            Picker("Afficher sur", selection: $settings.display) {
                Text("Tous les écrans").tag("all")
                Text("L'écran à encoche").tag("auto")
                Text("L'écran principal").tag("main")
            }
            Picker("Sur un écran sans encoche", selection: $settings.externalStyle) {
                Text("Pilule, comme un iPhone").tag("pill")
                Text("Encoche dessinée").tag("notch")
            }
        }
        Section("Activité au repos") {
            Picker("En pause", selection: $settings.idleActivity) {
                Text("Aucune").tag("none")
                Text("Lecture").tag("playing")
            }
            .pickerStyle(.segmented)
        }
        Section("Comportement") {
            Toggle("Contour contrasté", isOn: $settings.contrastOutline)
            Toggle("Flou progressif", isOn: $settings.progressiveBlur)
            Toggle("Retour haptique", isOn: $settings.haptics)
            Toggle("Déplier au survol", isOn: $settings.expandOnHover)
        }
        Section("Gestes (deux doigts sur l'îlot)") {
            Toggle("Mouvement naturel (sens inversé)", isOn: $settings.naturalMovement)
            Toggle("Balayer vers le bas / haut pour ouvrir / fermer", isOn: $settings.swipeToOpen)
            Toggle("Balayer de côté pour changer de morceau", isOn: $settings.swipeToSkip)
        }
        Section("Réglage fin de l'encoche") {
            ValueSlider(title: "Largeur", value: $settings.notchWidth, range: -20...20, unit: "px")
            ValueSlider(title: "Hauteur", value: $settings.notchHeight, range: -8...8, unit: "px")
        }
    }
}

private struct PlayingSettings: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Section {
            Toggle("Lecture en cours", isOn: $settings.nowPlaying)
            ValueSlider(title: "Délai avant de se ranger (en pause)", value: $settings.idleDuration, range: 1...30, unit: "s")
            Picker("Badge", selection: $settings.badge) {
                Text("Aucun").tag("none")
                Text("Format audio").tag("format")
            }
            .pickerStyle(.segmented)
            Picker("Couleur des barres", selection: $settings.barStyle) {
                Text("Monochrome").tag("mono")
                Text("Couleur").tag("colored")
                Text("Dégradé").tag("gradient")
            }
            .pickerStyle(.segmented)
            Toggle("Pas d'onde quand l'îlot est replié", isOn: $settings.noCompactWaveform)
            Toggle("Cacher quand l'app source est devant", isOn: $settings.hideWhenSourceActive)
            Toggle("Cacher les mentions des titres (Remaster, feat…)", isOn: $settings.hideTitleExtras)
        }
        Section("Boutons en plus") {
            Toggle("Favori", isOn: $settings.showFavorite)
            Toggle("Aléatoire", isOn: $settings.showShuffle)
            Toggle("Répéter", isOn: $settings.showRepeat)
            Toggle("Copier le titre", isOn: $settings.showCopy)
        }
        Section("Aperçu rapide") {
            Toggle("Montrer le titre quand le morceau change", isOn: $settings.quickPeek)
            ValueSlider(title: "Durée", value: $settings.peekDuration, range: 1...6, unit: "s")
        }
    }
}
