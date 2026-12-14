import AppKit
import ServiceManagement

/// Toutes les préférences, gardées dans les réglages de macOS (UserDefaults).
/// Pour en ajouter une : une ligne ici, une ligne dans SettingsWindow.swift.
final class Settings: ObservableObject {
    static let shared = Settings()

    private static func bool(_ key: String, _ fallback: Bool) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? fallback
    }
    private static func number(_ key: String, _ fallback: Double) -> Double {
        UserDefaults.standard.object(forKey: key) as? Double ?? fallback
    }
    private static func text(_ key: String, _ fallback: String) -> String {
        UserDefaults.standard.string(forKey: key) ?? fallback
    }
    private func save(_ value: Any, _ key: String) { UserDefaults.standard.set(value, forKey: key) }

    // Général
    @Published var hideInFullscreen = bool("hideInFullscreen", true) { didSet { save(hideInFullscreen, "hideInFullscreen") } }
    @Published var hideInMissionControl = bool("hideInMissionControl", true) { didSet { save(hideInMissionControl, "hideInMissionControl") } }
    @Published var hideFromCapture = bool("hideFromCapture", false) { didSet { save(hideFromCapture, "hideFromCapture") } }
    @Published var simulatedNotch = bool("simulatedNotch", false) { didSet { save(simulatedNotch, "simulatedNotch") } }
    /// « all » (tous), « auto » (écran à encoche) ou « main » (écran principal).
    /// Sur un écran sans encoche : « pill » (façon iPhone) ou « notch ».
    @Published var externalStyle = text("externalStyle", "pill") { didSet { save(externalStyle, "externalStyle") } }
    @Published var oneAtATime = bool("oneAtATime", true) { didSet { save(oneAtATime, "oneAtATime") } }
    @Published var display = text("display", "all") { didSet { save(display, "display") } }
    /// « playing » : la musique reste affichée en pause ; « none » : elle se range.
    @Published var idleActivity = text("idleActivity", "playing") { didSet { save(idleActivity, "idleActivity") } }
    @Published var contrastOutline = bool("contrastOutline", false) { didSet { save(contrastOutline, "contrastOutline") } }
    @Published var progressiveBlur = bool("progressiveBlur", true) { didSet { save(progressiveBlur, "progressiveBlur") } }
    @Published var haptics = bool("haptics", true) { didSet { save(haptics, "haptics") } }
    @Published var expandOnHover = bool("expandOnHover", false) { didSet { save(expandOnHover, "expandOnHover") } }
    @Published var naturalMovement = bool("naturalMovement", false) { didSet { save(naturalMovement, "naturalMovement") } }
    @Published var swipeToOpen = bool("swipeToOpen", true) { didSet { save(swipeToOpen, "swipeToOpen") } }
    @Published var swipeToSkip = bool("swipeToSkip", true) { didSet { save(swipeToSkip, "swipeToSkip") } }
    @Published var notchWidth = number("notchWidth", 0) { didSet { save(notchWidth, "notchWidth") } }
    @Published var notchHeight = number("notchHeight", 0) { didSet { save(notchHeight, "notchHeight") } }

    // Lecture en cours
    @Published var nowPlaying = bool("nowPlaying", true) { didSet { save(nowPlaying, "nowPlaying") } }
    @Published var idleDuration = number("idleDuration", 3) { didSet { save(idleDuration, "idleDuration") } }
    @Published var badge = text("badge", "format") { didSet { save(badge, "badge") } }
    @Published var barStyle = text("barStyle", "colored") { didSet { save(barStyle, "barStyle") } }
    @Published var noCompactWaveform = bool("noCompactWaveform", false) { didSet { save(noCompactWaveform, "noCompactWaveform") } }
    @Published var hideWhenSourceActive = bool("hideWhenSourceActive", false) { didSet { save(hideWhenSourceActive, "hideWhenSourceActive") } }
    @Published var hideTitleExtras = bool("hideTitleExtras", false) { didSet { save(hideTitleExtras, "hideTitleExtras") } }
    @Published var showFavorite = bool("showFavorite", true) { didSet { save(showFavorite, "showFavorite") } }
    @Published var showShuffle = bool("showShuffle", true) { didSet { save(showShuffle, "showShuffle") } }
    @Published var showRepeat = bool("showRepeat", true) { didSet { save(showRepeat, "showRepeat") } }
    @Published var showCopy = bool("showCopy", false) { didSet { save(showCopy, "showCopy") } }
    @Published var quickPeek = bool("quickPeek", true) { didSet { save(quickPeek, "quickPeek") } }
    @Published var peekDuration = number("peekDuration", 2) { didSet { save(peekDuration, "peekDuration") } }

    // Fenêtre des préférences
    @Published var page = "general"

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch { NSAlert(error: error).runModal() }
        }
    }
}
