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
struct Page: Identifiable {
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
                        Note(text: "Expérimental, éteint par défaut : macOS ne te demande son autorisation qu’au moment où tu l’allumes.")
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

func playTink() { NSSound(named: "Tink")?.play() }
