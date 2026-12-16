import AppKit
import EventKit
import SwiftUI

/// Fenêtre des préférences : barre latérale à gauche, cartes à droite.
final class SettingsWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?

    // Comme Réglages Système : largeur fixe, hauteur entre deux bornes, pas de plein écran.
    private static let width: CGFloat = 860
    private static let heights: ClosedRange<CGFloat> = 620...1000

    func windowWillResize(_ sender: NSWindow, to size: NSSize) -> NSSize {
        NSSize(width: Self.width, height: min(max(size.height, Self.heights.lowerBound), Self.heights.upperBound))
    }

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 760),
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
            w.setContentSize(NSSize(width: Self.width, height: 760))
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

// Les mêmes sept pages, dans le même ordre, que sur Android (web/remote.html).
private struct Page: Identifiable {
    let id, title, symbol: String
}

private let pages = [
    Page(id: "general", title: "Général", symbol: "gearshape"),
    Page(id: "playing", title: "Lecture", symbol: "play"),
    Page(id: "sound", title: "Son", symbol: "speaker.wave.2"),
    Page(id: "notifications", title: "Notifications", symbol: "bell"),
    Page(id: "calendar", title: "Calendrier", symbol: "calendar"),
    Page(id: "phone", title: "Appareils", symbol: "iphone"),
    Page(id: "about", title: "À propos", symbol: "info.circle"),
]

struct SettingsView: View {
    @ObservedObject var settings: Settings

    private var page: Page { pages.first { $0.id == settings.page } ?? pages[0] }

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 230)
            Rectangle().fill(.white.opacity(0.05)).frame(width: 1)
            detail.frame(maxWidth: .infinity)
        }
        .background(Halo())
        .id(settings.language)          // la langue change : tout se redessine
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(.white.opacity(0.92))
        .ignoresSafeArea()
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 3) {
            Wordmark().frame(height: 34).padding(.leading, 12).padding(.bottom, 24)
            ForEach(pages) { item in
                let on = item.id == page.id
                HStack(spacing: 11) {
                    Image(systemName: item.symbol).font(.system(size: 14, weight: .medium)).frame(width: 19)
                    Text(tr(item.title)).font(.system(size: 13.5, weight: .medium))
                    Spacer()
                }
                .foregroundStyle(on ? Look.lavender : .white.opacity(0.55))
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(on ? Look.lavender.opacity(0.12) : .clear, in: Capsule())
                .overlay(Capsule().stroke(on ? Look.lavender.opacity(0.25) : .clear, lineWidth: 1))
                .contentShape(Capsule())
                .onTapGesture { settings.page = item.id }
            }
            Spacer()
        }
        .padding(.horizontal, 16).padding(.top, 66)
    }

    private var detail: some View {
        VStack(spacing: 0) {
            LivePill().padding(.top, 34).padding(.bottom, 26)
            ScrollView {
                VStack(spacing: 14) {
                    Text(tr(page.title)).font(.system(size: 26, weight: .semibold))
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 2)
                    switch page.id {
                    case "playing":
                        PlayingPage(settings: settings)
                        Card(title: "Deezer") { SwitchRow("Deezer : file d’attente et ajout", isOn: $settings.deezerLink, first: true) }
                    case "sound":
                        Card(title: "Musique") {
                            SwitchRow("Une seule musique à la fois", isOn: $settings.oneAtATime, first: true)
                            SwitchRow("Reprendre la musique après une vidéo", isOn: $settings.autoResume)
                            SwitchRow("Pause quand le micro s'ouvre", isOn: $settings.pauseOnMic)
                        }
                        SoundPage(settings: settings)
                        QualityPage(settings: settings)
                    case "notifications":
                        BatteryPage(settings: settings)
                        ConnectivityPage(settings: settings)
                        DisplayPage(settings: settings)
                        FocusPage(settings: settings)
                    case "calendar": CalendarPage(settings: settings)
                    case "phone": PhonePage(settings: settings)
                    case "about": AboutPage()
                    default:
                        GeneralPage(settings: settings)
                        LockPage()
                    }
                }
                .padding(.horizontal, 36).padding(.bottom, 28)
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
                    options: [("auto", tr("Automatique") + " · " + (Tr.code == "fr" ? "Français" : "English")), ("fr", "Français"), ("en", "English")], first: true)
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
    var first = false

    var body: some View {
        if !first { Separator() }
        HStack {
            Text(tr(title))
            Spacer()
            Picker("", selection: $choice) {
                ForEach(options, id: \.0) { Text(tr($0.1)).tag($0.0) }
            }
            .labelsHidden().fixedSize()
        }
        .frame(minHeight: 50)
        .padding(.horizontal, 16)
    }
}

private struct BatteryPage: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Card {
            SwitchRow("Notifications dans l'îlot", isOn: $settings.notifications, symbol: "bell.fill", first: true)
            SwitchRow("Fermer la bannière de macOS", isOn: $settings.closeBanners)
        }
        Card(title: "Batterie") {
            SwitchRow("Batterie", isOn: $settings.battery, symbol: "bolt.fill", first: true)
            SliderRow(title: "Durée", value: $settings.batteryDuration, range: 1...7, step: 0.5)
            SwitchRow("Signaler le mode économie", isOn: $settings.lowPowerNotice)
            SwitchRow("Prévenir quand la batterie est faible", isOn: $settings.lowWarning)
            SliderRow(title: "Seuil de batterie faible", value: $settings.lowThreshold, range: 10...50, step: 5, unit: "%")
            SwitchRow("Son quand elle est faible", isOn: $settings.batterySound, play: playTink)
            SwitchRow("Cacher le texte", isOn: $settings.batteryHideLabel)
            SwitchRow("Cacher le pourcentage", isOn: $settings.batteryHidePercent)
        }
    }
}

private struct ConnectivityPage: View {
    @ObservedObject var settings: Settings

    var body: some View {
        Card(title: "Connectivité") {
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
        Card(title: "Concentration") {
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
     Tile(id: "accent", title: "Accent", bar: [Look.islandAccent]),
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
        Card(title: "Luminosité") {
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
                .padding(16)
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
        .frame(minHeight: 50).padding(.horizontal, 16)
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
                     Tile(id: "colored", title: "Couleur", bar: [Look.islandAccent]),
                     Tile(id: "gradient", title: "Dégradé", bar: [Look.islandAccent, Color(red: 0.93, green: 0.6, blue: 0.4)])],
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
                    .frame(minHeight: 50).padding(.horizontal, 16)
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
        Card(title: "Écran verrouillé") {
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
            .frame(minHeight: 50).padding(.horizontal, 16)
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
        .frame(minHeight: 50).padding(.horizontal, 16)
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
            .frame(minHeight: 50).padding(.horizontal, 16)
            Separator()
            HStack {
                Text(tr("Rechercher une mise à jour"))
                Spacer()
            }
            .frame(minHeight: 50).padding(.horizontal, 16)
            .contentShape(Rectangle())
            .onTapGesture {
                Updates.check { message in
                    let alert = NSAlert()
                    alert.messageText = message
                    alert.runModal()
                }
            }
        }
        Note(text: "La lecture du média système utilise mediaremote-adapter (Jonas van den Berg, licence BSD-3).")
    }
}
