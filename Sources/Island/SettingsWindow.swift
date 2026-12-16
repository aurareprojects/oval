import AppKit
import EventKit
import SwiftUI

/// Fenêtre des préférences : barre latérale à gauche, cartes à droite.
final class SettingsWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?

    // Comme Réglages Système : largeur fixe, hauteur entre deux bornes, pas de plein écran.
    private static let width: CGFloat = 628
    private static let heights: ClosedRange<CGFloat> = 600...860

    func windowWillResize(_ sender: NSWindow, to size: NSSize) -> NSSize {
        NSSize(width: Self.width, height: min(max(size.height, Self.heights.lowerBound), Self.heights.upperBound))
    }

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 690),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "Préférences de Mirror"
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.titlebarSeparatorStyle = .none  // sinon macOS tire un trait en haut dès que la page défile
            w.toolbar = NSToolbar()          // descend les boutons rouge / jaune / vert
            w.toolbarStyle = .unified
            w.appearance = NSAppearance(named: .darkAqua)
            w.isMovableByWindowBackground = false
            w.isReleasedWhenClosed = false
            let host = NSHostingView(rootView: SettingsView(settings: .shared))
            host.sizingOptions = []
            w.contentView = host
            w.setContentSize(NSSize(width: Self.width, height: 690))
            w.contentMinSize = NSSize(width: Self.width, height: Self.heights.lowerBound)
            w.contentMaxSize = NSSize(width: Self.width, height: Self.heights.upperBound)
            w.collectionBehavior = [.fullScreenNone]
            w.delegate = self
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
    var soon = false
}

private func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r / 255, green: g / 255, blue: b / 255) }

private let general = Page(id: "general", title: "Général", symbol: "gearshape.fill", color: rgb(130, 128, 125))
private let battery = Page(id: "battery", title: "Batterie", symbol: "bolt.fill", color: rgb(232, 148, 104))
private let connectivity = Page(id: "connectivity", title: "Connectivité", symbol: "headphones", color: rgb(85, 190, 138))
private let focus = Page(id: "focus", title: "Concentration", symbol: "moon.fill", color: rgb(96, 100, 228))
private let display = Page(id: "display", title: "Écran", symbol: "sun.max.fill", color: rgb(165, 92, 232))
private let sound = Page(id: "sound", title: "Son", symbol: "speaker.wave.2.fill", color: rgb(212, 88, 222))
private let quality = Page(id: "quality", title: "Qualité audio", symbol: "waveform", color: rgb(60, 170, 200))
private let playing = Page(id: "playing", title: "Lecture en cours", symbol: "play.fill", color: rgb(224, 86, 106))
private let calendar = Page(id: "calendar", title: "Calendrier", symbol: "calendar", color: .white)
private let tray = Page(id: "tray", title: "Fichiers", symbol: "tray.fill", color: rgb(130, 128, 125), soon: true)
private let lock = Page(id: "lock", title: "Écran verrouillé", symbol: "lock.fill", color: rgb(30, 30, 32))
private let phone = Page(id: "phone", title: "Téléphone", symbol: "iphone", color: rgb(70, 140, 230))
private let about = Page(id: "about", title: "À propos", symbol: "info", color: rgb(130, 128, 125))

private let groups: [(String, [Page])] = [
    ("", [general]),
    ("Notifications", [battery, connectivity, focus, display, sound]),
    ("Audio", [quality]),
    ("Activités en direct", [playing, calendar, tray, lock]),
    ("Mirror", [phone, about]),
]

struct SettingsView: View {
    @ObservedObject var settings: Settings

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 227).background(Look.sidebar)
            Rectangle().fill(Look.line).frame(width: 1)
            detail.frame(maxWidth: .infinity)
        }
        .background(Look.background)
        .id(settings.language)          // la langue change : tout se redessine
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(.white.opacity(0.92))
        .ignoresSafeArea()
    }

    private var sidebar: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 1) {
                ForEach(groups, id: \.0) { title, pages in
                    if !title.isEmpty {
                        Text(tr(title)).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.5))
                            .padding(.leading, 8).padding(.top, 17).padding(.bottom, 6)
                    }
                    ForEach(pages) { page in
                        HStack(spacing: 9) {
                            PageIcon(symbol: page.symbol, color: page.color)
                            Text(tr(page.title)).font(.system(size: 13.5, weight: .medium))
                            Spacer()
                            if page.soon {
                                Text(tr("Bientôt")).font(.system(size: 10, weight: .semibold))
                                    .padding(.horizontal, 7).frame(height: 18)
                                    .overlay(Capsule().stroke(Look.line, lineWidth: 1))
                            }
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 37)
                        .background(settings.page == page.id ? Color.white.opacity(0.08) : .clear,
                                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .contentShape(Rectangle())
                        .opacity(page.soon ? 0.45 : 1)
                        .onTapGesture { if !page.soon { settings.page = page.id } }
                    }
                }
            }
            .padding(.horizontal, 17)
        }
        .padding(.top, 54)
    }

    private var detail: some View {
        let page = groups.flatMap(\.1).first { $0.id == settings.page } ?? general
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                PageIcon(symbol: page.symbol, color: page.color)
                Text(tr(page.title)).font(.system(size: 16, weight: .bold))
                Spacer()
            }
            .padding(.horizontal, 17)
            .frame(height: 54)
            ScrollView {
                VStack(spacing: 14) {
                    switch page.id {
                    case "battery": BatteryPage(settings: settings)
                    case "connectivity": ConnectivityPage(settings: settings)
                    case "focus": FocusPage(settings: settings)
                    case "display": DisplayPage(settings: settings)
                    case "sound": SoundPage(settings: settings)
                    case "quality": QualityPage(settings: settings)
                    case "playing": PlayingPage(settings: settings)
                    case "calendar": CalendarPage(settings: settings)
                    case "lock": LockPage()
                    case "about": AboutPage()
                    case "phone": PhonePage(settings: settings)
                    default: GeneralPage(settings: settings)
                    }
                }
                .padding(.horizontal, 17).padding(.bottom, 20)
            }
            .id(page.id)        // chaque rubrique repart du haut
        }
    }
}

private func playTink() { NSSound(named: "Tink")?.play() }

private struct GeneralPage: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Card {
            MenuRow(title: "Langue", choice: $settings.language,
                    options: [("auto", tr("Automatique") + " · " + (Tr.code == "fr" ? "Français" : "English")), ("fr", "Français"), ("en", "English")])
            SwitchRow("Ouvrir au démarrage", isOn: $settings.launchAtLogin)
            SwitchRow("Afficher dans le Dock", isOn: $settings.showInDock)
            SwitchRow("Cacher en plein écran", isOn: $settings.hideInFullscreen)
            SwitchRow("Cacher dans Mission Control", isOn: $settings.hideInMissionControl)
            SwitchRow(soon: "Cacher pendant un jeu")
            SwitchRow("Cacher des captures d'écran", isOn: $settings.hideFromCapture)
            MenuRow(title: "Afficher sur", choice: $settings.display,
                    options: [("all", "Tous les écrans"), ("auto", "L'écran à encoche"), ("main", "L'écran principal")])
            MenuRow(title: "Sans encoche", choice: $settings.externalStyle,
                    options: [("pill", "Pilule"), ("notch", "Encoche dessinée")])
            SwitchRow("Une seule musique à la fois", isOn: $settings.oneAtATime)
            SwitchRow("Reprendre la musique après une vidéo", isOn: $settings.autoResume)
            SwitchRow("Pause quand le micro s'ouvre", isOn: $settings.pauseOnMic)
            SwitchRow("Deezer : file d’attente et ajout", isOn: $settings.deezerLink)
        }
        Card(title: "Activité au repos") {
            TileRow([Tile(id: "none", title: "Aucune", symbol: "nosign"),
                     Tile(id: "playing", title: "Lecture", symbol: "play.fill"),
                     Tile(id: "calendar", title: "Calendrier", symbol: "calendar", soon: true),
                     Tile(id: "duo", title: "Duo", symbol: "rectangle.split.2x1.fill", soon: true)],
                    $settings.idleActivity, first: true)
        }
        Card(title: "Comportement") {
            SwitchRow("Contour contrasté", isOn: $settings.contrastOutline, first: true)
            SwitchRow("Flou progressif", isOn: $settings.progressiveBlur)
            SwitchRow("Retour haptique", isOn: $settings.haptics)
            SwitchRow("Déplier au survol", isOn: $settings.expandOnHover)
        }
        Card(title: "Gestes") {
            SwitchRow("Mouvement naturel", isOn: $settings.naturalMovement, first: true)
            SwitchRow("Balayer pour ouvrir et fermer", isOn: $settings.swipeToOpen)
            SwitchRow(soon: "Balayer pour changer d'activité")
            SwitchRow(soon: "Balayer pour écarter une activité")
            SwitchRow("Balayer pour changer de morceau", isOn: $settings.swipeToSkip)
        }
        Card(title: "Réglage fin") {
            SliderRow(title: "Largeur de l'encoche", value: $settings.notchWidth, range: -20...20, unit: "px", first: true)
            SliderRow(title: "Hauteur de l'encoche", value: $settings.notchHeight, range: -8...8, unit: "px")
        }
    }
}

private struct MenuRow: View {
    let title: String
    @Binding var choice: String
    let options: [(String, String)]

    var body: some View {
        Separator()
        HStack {
            Text(tr(title))
            Spacer()
            Picker("", selection: $choice) {
                ForEach(options, id: \.0) { Text(tr($0.1)).tag($0.0) }
            }
            .labelsHidden().fixedSize()
        }
        .frame(height: 42)
        .padding(.horizontal, 12)
    }
}

private struct BatteryPage: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Card {
            SwitchRow("Batterie", isOn: $settings.battery, symbol: "bolt.fill", first: true)
            SliderRow(title: "Durée", value: $settings.batteryDuration, range: 1...7, step: 0.5)
            SwitchRow("Signaler le mode économie", isOn: $settings.lowPowerNotice)
            SwitchRow("Prévenir quand la batterie est faible", isOn: $settings.lowWarning)
            SliderRow(title: "Seuil de batterie faible", value: $settings.lowThreshold, range: 10...50, step: 5, unit: "%")
            SwitchRow("Son quand elle est faible", isOn: $settings.batterySound, play: playTink)
            SwitchRow("Cacher le texte", isOn: $settings.batteryHideLabel)
            SwitchRow("Cacher le pourcentage", isOn: $settings.batteryHidePercent)
        }
        Card {
            SwitchRow("Notifications dans l'îlot", isOn: $settings.notifications, symbol: "bell.fill", first: true)
            SwitchRow("Fermer la bannière de macOS", isOn: $settings.closeBanners)
        }
    }
}

private struct ConnectivityPage: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Card {
            SwitchRow("Connectivité", isOn: $settings.connectivity, symbol: "headphones", first: true)
            SliderRow(title: "Durée", value: $settings.connectivityDuration, range: 1...7, step: 0.5)
            SwitchRow("Son à la connexion", isOn: $settings.connectivitySound, play: playTink)
            SwitchRow(soon: "Prévenir quand le casque est faible")
            TileRow([Tile(id: "3d", title: "Modèles 3D", symbol: "cube.fill", soon: true),
                     Tile(id: "symbols", title: "Symboles", symbol: "airpodspro")], .constant("symbols"))
        }
    }
}

private struct FocusPage: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Card {
            SwitchRow(soon: "Concentration", first: true)
            SliderRow(title: "Durée", value: .constant(5), range: 1...7, step: 0.5, soon: true)
            SwitchRow(soon: "Son avec « Sommeil »")
            SwitchRow(soon: "Remplacer l'onde pendant la concentration")
            SwitchRow(soon: "Cacher le texte")
        }
        Note(text: "macOS ne dit pas quel mode de concentration est actif sans « Accès complet au disque » pour Mirror. À décider.")
    }
}

/// Styles de barre communs à l'écran et au son.
private func levelTiles(_ glowTitle: String, _ glow: Color) -> [Tile] {
    [Tile(id: "white", title: "Blanc", bar: [.white]),
     Tile(id: "accent", title: "Accent", bar: [Look.accent]),
     Tile(id: "glow", title: glowTitle, bar: [glow], glow: true)]
}

private let speedTiles = [Tile(id: "smooth", title: "Doux", symbol: "tortoise.fill"),
                          Tile(id: "fast", title: "Rapide", symbol: "hare.fill"),
                          Tile(id: "instant", title: "Immédiat", symbol: "bolt.fill")]

/// Sans cet interrupteur, macOS garde ses barres et la luminosité n'apparaît pas.
private struct HudAccess: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Card {
            SwitchRow("Remplacer les barres de macOS", isOn: Binding(get: { settings.replaceHud }, set: {
                settings.replaceHud = $0
                if $0 && !HudKeys.allowed { HudKeys.ask() }
            }), first: true)
        }
        if settings.replaceHud && !HudKeys.allowed {
            Note(text: "Autorise Mirror dans Réglages Système → Confidentialité et sécurité → Accessibilité. Après une mise à jour, il faut parfois retirer puis remettre Mirror dans cette liste.")
        } else {
            Note(text: "Attrape les touches de volume et de luminosité. La luminosité ne concerne que l'écran du MacBook. Avec une carte son à molette, les touches de volume règlent l'application qui joue.")
        }
    }
}

private struct DisplayPage: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Card {
            SwitchRow("Écran", isOn: $settings.brightness, symbol: "sun.max.fill", first: true)
            SliderRow(title: "Durée", value: $settings.brightnessDuration, range: 0.5...3, step: 0.5)
            TileRow(levelTiles("Lueur", .white), $settings.brightnessStyle)
            SwitchRow("Montrer le pourcentage", isOn: $settings.brightnessPercent)
            SwitchRow("Cacher le texte", isOn: $settings.brightnessHideLabel)
            TileRow(speedTiles, $settings.brightnessSpeed)
        }
        HudAccess(settings: settings)
    }
}

private struct SoundPage: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Card {
            SwitchRow("Son", isOn: $settings.sound, symbol: "speaker.wave.2.fill", first: true)
            SliderRow(title: "Durée", value: $settings.soundDuration, range: 0.5...3, step: 0.5)
            TileRow(levelTiles("Décibel", Color(red: 0.93, green: 0.6, blue: 0.4)), $settings.soundStyle)
            SwitchRow("Montrer le pourcentage", isOn: $settings.soundPercent)
            SwitchRow("Cacher le texte", isOn: $settings.soundHideLabel)
            TileRow(speedTiles, $settings.soundSpeed)
            TileRow([Tile(id: "symbol", title: "Haut-parleur", symbol: "speaker.wave.2.fill"),
                     Tile(id: "device", title: "Appareil", symbol: "airpodspro")], $settings.soundIcon)
        }
        HudAccess(settings: settings)
    }
}

/// « Qualité audio » : la chaîne du son en clair, et le mode audiophile (Mirror ne retraite jamais le son).
private struct QualityPage: View {
    @ObservedObject var settings: Settings
    @ObservedObject var model = IslandModel.current

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.5)) { _ in
            let r = AudioReport.read()
            let verdict = r.verdict(sourceRate: model.track?.sourceRate, audiophile: settings.audiophile)
            let color: Color = [Color.green, .orange, .red][verdict.level]
            Card {
                HStack(spacing: 10) {
                    Image(systemName: verdict.level == 0 ? "checkmark.seal.fill" : "exclamationmark.triangle.fill").foregroundStyle(color)
                    Text(verdict.text).font(.system(size: 12.5)).fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
            }
            Card {
                info(tr("Sortie"), r.device + (r.transport.isEmpty ? "" : " · " + r.transport), first: true)
                info(tr("Format de sortie"), r.sampleRate > 0 ? AudioReport.khz(r.sampleRate) + (r.bits > 0 ? " · \(r.bits) bits" : "") : "—")
                info(tr("Morceau"), [model.track?.sourceRate.map(AudioReport.khz), model.track?.badge.map { $0 == "hires" ? "Hi-Res Lossless" : $0 == "lossless" ? "Lossless" : "Dolby Atmos" }]
                        .compactMap { $0 }.joined(separator: " · ").nilIfEmpty ?? tr("Rien d'indiqué par l'app"))
                info(tr("Volume du Mac"), r.muted ? tr("Muet") : r.volume.map { "\(Int(($0 * 100).rounded())) %" } ?? tr("Réglé sur la sortie (molette)"))
                info(tr("Mirror dans le chemin du son"), r.mirrorTouches ? tr("Oui") : tr("Non"))
            }
            Card {
                SwitchRow("Mode audiophile", isOn: $settings.audiophile, symbol: "waveform", first: true)
            }
            Note(text: "Mode audiophile : Mirror ne retraite jamais le son. Plus de fondu quand tu changes de source, et le volume général de Mirror (pour les cartes son à molette) est désactivé. Les sources ne s'arrêtent plus en douceur, mais le signal part tel quel vers la sortie.")
            Note(text: "À savoir : un volume du Mac sous 100 % est appliqué en numérique par macOS ; Bluetooth et AirPlay compressent toujours le son ; pour du Hi-Res, la fréquence de la sortie doit suivre celle du morceau (Configuration audio et MIDI). Mirror ne peut pas lire la fréquence réelle jouée par Apple Music en streaming : la ligne « Morceau » n'apparaît que si l'app la donne.")
        }
    }

    private func info(_ title: String, _ value: String, first: Bool = false) -> some View {
        HStack {
            Text(tr(title))
            Spacer()
            Text(value).foregroundStyle(.white.opacity(0.55)).multilineTextAlignment(.trailing)
        }
        .frame(minHeight: 42).padding(.horizontal, 12)
    }
}

private extension String { var nilIfEmpty: String? { isEmpty ? nil : self } }

private struct PlayingPage: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Card {
            SwitchRow("Lecture en cours", isOn: $settings.nowPlaying, symbol: "play.fill", first: true)
            SliderRow(title: "Délai avant de se ranger", value: $settings.idleDuration, range: 1...30)
            TileRow([Tile(id: "none", title: "Aucun", symbol: "nosign"),
                     Tile(id: "explicit", title: "Explicite", symbol: "e.square.fill", soon: true),
                     Tile(id: "format", title: "Format", symbol: "waveform")], $settings.badge)
            TileRow([Tile(id: "mono", title: "Monochrome", bar: [.gray]),
                     Tile(id: "colored", title: "Couleur", bar: [Look.accent]),
                     Tile(id: "gradient", title: "Dégradé", bar: [Look.accent, Color(red: 0.93, green: 0.6, blue: 0.4)])],
                    $settings.barStyle)
            SwitchRow(soon: "Onde du vrai son")
            SwitchRow("Pas d'onde quand l'îlot est replié", isOn: $settings.noCompactWaveform)
            SwitchRow(soon: "Pas de retournement de pochette")
            SwitchRow("Cacher quand l'app source est devant", isOn: $settings.hideWhenSourceActive)
            SwitchRow("Cacher les mentions des titres", isOn: $settings.hideTitleExtras)
            TileRow([Tile(id: "fav", title: "Favori", symbol: "star.fill"),
                     Tile(id: "shuffle", title: "Aléatoire", symbol: "shuffle"),
                     Tile(id: "repeat", title: "Répéter", symbol: "repeat"),
                     Tile(id: "copy", title: "Copier", symbol: "link")],
                    selected: { flag($0).wrappedValue }, pick: { flag($0).wrappedValue.toggle() })
        }
        Card(title: "Extension") {
            SwitchRow("Aperçu rapide au changement de titre", isOn: $settings.quickPeek, symbol: "eyeglasses", first: true)
            SliderRow(title: "Durée de l'aperçu", value: $settings.peekDuration, range: 1...6)
        }
    }

    private func flag(_ id: String) -> Binding<Bool> {
        switch id {
        case "fav": return $settings.showFavorite
        case "shuffle": return $settings.showShuffle
        case "repeat": return $settings.showRepeat
        default: return $settings.showCopy
        }
    }
}

private struct CalendarPage: View {
    @ObservedObject var settings: Settings

    private var agenda: Agenda? { (NSApp.delegate as? AppDelegate)?.model?.agenda }

    var body: some View {
        Card {
            SwitchRow("Calendrier", isOn: Binding(get: { settings.calendar }, set: {
                settings.calendar = $0
                if $0 { agenda?.enable() } else { agenda?.schedule() }
            }), symbol: "calendar.badge.clock", first: true)
            Note(text: "Dans l’îlot ouvert, la souris collée au bord droit élargit l’îlot vers la droite et montre les évènements du jour ; revenir sur le lecteur le referme.")
            SliderRow(title: "Prévenir avant l'évènement", value: Binding(get: { settings.calendarLead }, set: {
                settings.calendarLead = $0
                agenda?.schedule()
            }), range: 0...30, step: 5, unit: "min")
            SwitchRow("Son avant un évènement", isOn: $settings.calendarSound, play: playTink)
            SwitchRow("Sonner à chaque heure", isOn: Binding(get: { settings.hourlyChime }, set: {
                settings.hourlyChime = $0
                agenda?.schedule()
            }), play: playTink)
            SwitchRow("Couleur de l'agenda dans l'alerte", isOn: $settings.calendarColor)
            SwitchRow(soon: "Météo les jours vides")
            SwitchRow(soon: "Toujours la vue du mois")
        }
        Card { SwitchRow(soon: "Prévenir quand il faut partir", first: true) }
        if settings.calendar && !Agenda.allowed {
            Note(text: "Mirror n'a pas accès au Calendrier : Réglages Système → Confidentialité et sécurité → Calendriers.")
        }
        if Agenda.allowed {
            Card(title: "Agendas") {
                let calendars = Agenda.store.calendars(for: .event)
                ForEach(Array(calendars.enumerated()), id: \.element.calendarIdentifier) { index, calendar in
                    if index > 0 { Separator() }
                    let shown = !settings.hiddenCalendars.contains(calendar.calendarIdentifier)
                    HStack(spacing: 10) {
                        Image(systemName: shown ? "checkmark.square.fill" : "square")
                            .font(.system(size: 16))
                            .foregroundStyle(Color(nsColor: calendar.color))
                        Text(calendar.title)
                        Spacer()
                        Text(calendar.source.title).foregroundStyle(.white.opacity(0.4)).lineLimit(1)
                    }
                    .frame(height: 42).padding(.horizontal, 12)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        settings.hiddenCalendars.removeAll { $0 == calendar.calendarIdentifier }
                        if shown { settings.hiddenCalendars.append(calendar.calendarIdentifier) }
                        agenda?.schedule()
                    }
                }
            }
        }
    }
}

private struct LockPage: View {
    var body: some View {
        Card {
            SwitchRow(soon: "Écran verrouillé", first: true)
            SliderRow(title: "Garder éveillé", value: .constant(0), range: 0...30, step: 5, unit: "min", soon: true)
            SwitchRow(soon: "Montrer sur l'économiseur d'écran")
            SwitchRow(soon: "Son au verrouillage")
            SwitchRow(soon: "Son au déverrouillage")
        }
        Note(text: "macOS n'a rien d'officiel pour dessiner sur l'écran verrouillé. Il faudrait des fonctions privées d'Apple, qui peuvent casser à chaque mise à jour.")
    }
}

private struct PhonePage: View {
    @ObservedObject var settings: Settings

    private var app: AppDelegate? { NSApp.delegate as? AppDelegate }

    var body: some View {
        let count = UserDefaults.standard.stringArray(forKey: "phones")?.count ?? 0
        Card {
            HStack {
                Text(tr("Téléphones connectés"))
                Spacer()
                Text("\(count)").foregroundStyle(.white.opacity(0.55))
            }
            .frame(height: 42).padding(.horizontal, 12)
            Separator()
            action("Connecter un téléphone…", "plus.circle.fill", Look.accent) { app?.connectPhone() }
            Separator()
            action("Oublier les téléphones", "trash.fill", Color(red: 0.95, green: 0.42, blue: 0.42)) {
                let alert = NSAlert()
                alert.messageText = "Oublier tous les téléphones ?"
                alert.informativeText = "Il faudra les connecter de nouveau avec un code."
                alert.addButton(withTitle: "Oublier")
                alert.addButton(withTitle: "Annuler")
                if alert.runModal() == .alertFirstButtonReturn {
                    app?.forgetPhones()
                    settings.objectWillChange.send()
                }
            }
        }
        Note(text: "Le téléphone doit être sur le même réseau que le Mac.")
    }

    private func action(_ title: String, _ symbol: String, _ color: Color, run: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).foregroundStyle(color).frame(width: 18)
            Text(tr(title))
            Spacer()
        }
        .frame(height: 42).padding(.horizontal, 12)
        .contentShape(Rectangle())
        .onTapGesture(perform: run)
    }
}

private struct AboutPage: View {
    var body: some View {
        Card {
            HStack {
                Text(tr("Mirror"))
                Spacer()
                Text(Updates.current).foregroundStyle(.white.opacity(0.55))
            }
            .frame(height: 42).padding(.horizontal, 12)
        }
        Note(text: "La lecture du média système utilise mediaremote-adapter (Jonas van den Berg, licence BSD-3).")
    }
}
