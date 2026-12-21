import AppKit
import ServiceManagement

/// Toutes les préférences, gardées dans les réglages de macOS (UserDefaults).
/// Pour en ajouter une : une ligne ici, une ligne dans SettingsWindow.swift.
final class Settings: ObservableObject {
    static let shared: Settings = { migrate(); return Settings() }()

    /// Les fonctions « expérimentales » (docs/DECOUPAGE.md) : éteintes par défaut, et remises à zéro une fois
    /// pour tout le monde au passage au socle « lecteur + télécommande ». Rien ne demande de droit tant qu'elles sont éteintes.
    static let experimental = ["otherSources", "files", "notifications", "closeBanners", "calendar", "replaceHud"]
    private static func migrate() {
        let defaults = UserDefaults.standard
        guard defaults.integer(forKey: "edition.reset") < 1 else { return }
        for key in experimental { defaults.set(false, forKey: key) }
        defaults.set(1, forKey: "edition.reset")
    }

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
    /// « all » (tous), « auto » (écran à encoche) ou « main » (écran principal).
    /// Sur un écran sans encoche : « pill » (façon iPhone) ou « notch ».
    @Published var externalStyle = text("externalStyle", "pill") { didSet { save(externalStyle, "externalStyle") } }
    @Published var showInDock = bool("showInDock", true) { didSet { save(showInDock, "showInDock"); applyDock() } }
    func applyDock() { NSApp.setActivationPolicy(showInDock ? .regular : .accessory) }
    @Published var autoResume = bool("autoResume", true) { didSet { save(autoResume, "autoResume") } }
    @Published var files = bool("files", false) { didSet { save(files, "files") } }      // envoyer / recevoir des fichiers (expérimental)
    @Published var otherSources = bool("otherSources", false) { didSet { save(otherSources, "otherSources") } }
    @Published var oneAtATime = bool("oneAtATime", true) { didSet { save(oneAtATime, "oneAtATime") } }
    @Published var pauseOnMic = bool("pauseOnMic", true) { didSet { save(pauseOnMic, "pauseOnMic") } }
    @Published var deezerLink = bool("deezerLink", true) { didSet { save(deezerLink, "deezerLink") } }
    @Published var display = text("display", "main") { didSet { save(display, "display") } }
    /// « playing » : la musique reste affichée en pause ; « none » : elle se range.
    @Published var idleActivity = text("idleActivity", "playing") { didSet { save(idleActivity, "idleActivity") } }
    @Published var contrastOutline = bool("contrastOutline", false) { didSet { save(contrastOutline, "contrastOutline") } }
    @Published var progressiveBlur = bool("progressiveBlur", true) { didSet { save(progressiveBlur, "progressiveBlur") } }
    @Published var haptics = bool("haptics", true) { didSet { save(haptics, "haptics") } }
    @Published var expandOnHover = bool("expandOnHover", true) { didSet { save(expandOnHover, "expandOnHover") } }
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
    @Published var quickPeek = bool("quickPeek", false) { didSet { save(quickPeek, "quickPeek") } }
    @Published var peekDuration = number("peekDuration", 2) { didSet { save(peekDuration, "peekDuration") } }

    // Alertes
    @Published var notifications = bool("notifications", false) { didSet { save(notifications, "notifications") } }
    @Published var closeBanners = bool("closeBanners", false) { didSet { save(closeBanners, "closeBanners") } }
    @Published var battery = bool("battery", true) { didSet { save(battery, "battery") } }
    @Published var batteryDuration = number("batteryDuration", 3) { didSet { save(batteryDuration, "batteryDuration") } }
    @Published var lowPowerNotice = bool("lowPowerNotice", true) { didSet { save(lowPowerNotice, "lowPowerNotice") } }
    @Published var lowThreshold = number("lowThreshold", 20) { didSet { save(lowThreshold, "lowThreshold") } }
    @Published var batterySound = bool("batterySound", false) { didSet { save(batterySound, "batterySound") } }
    @Published var connectivity = bool("connectivity", true) { didSet { save(connectivity, "connectivity") } }
    @Published var connectivityDuration = number("connectivityDuration", 3) { didSet { save(connectivityDuration, "connectivityDuration") } }
    @Published var connectivitySound = bool("connectivitySound", false) { didSet { save(connectivitySound, "connectivitySound") } }
    @Published var language = Tr.choice { didSet { Tr.choice = language } }
    @Published var audiophile = bool("audiophile", false) { didSet { save(audiophile, "audiophile"); AppVolume.shared.rebuild() } }
    @Published var sound = bool("sound", true) { didSet { save(sound, "sound") } }
    @Published var soundDuration = number("soundDuration", 2) { didSet { save(soundDuration, "soundDuration") } }
    @Published var soundStyle = text("soundStyle", "glow") { didSet { save(soundStyle, "soundStyle") } }
    @Published var soundPercent = bool("soundPercent", true) { didSet { save(soundPercent, "soundPercent") } }
    
    @Published var lowWarning = bool("lowWarning", true) { didSet { save(lowWarning, "lowWarning") } }
    @Published var batteryHideLabel = bool("batteryHideLabel", false) { didSet { save(batteryHideLabel, "batteryHideLabel") } }
    @Published var batteryHidePercent = bool("batteryHidePercent", false) { didSet { save(batteryHidePercent, "batteryHidePercent") } }
    @Published var soundHideLabel = bool("soundHideLabel", false) { didSet { save(soundHideLabel, "soundHideLabel") } }
    @Published var soundSpeed = text("soundSpeed", "fast") { didSet { save(soundSpeed, "soundSpeed") } }
    @Published var soundIcon = text("soundIcon", "device") { didSet { save(soundIcon, "soundIcon") } }
    @Published var brightness = bool("brightness", true) { didSet { save(brightness, "brightness") } }
    @Published var brightnessDuration = number("brightnessDuration", 1.5) { didSet { save(brightnessDuration, "brightnessDuration") } }
    @Published var brightnessStyle = text("brightnessStyle", "glow") { didSet { save(brightnessStyle, "brightnessStyle") } }
    @Published var brightnessPercent = bool("brightnessPercent", false) { didSet { save(brightnessPercent, "brightnessPercent") } }
    @Published var brightnessHideLabel = bool("brightnessHideLabel", false) { didSet { save(brightnessHideLabel, "brightnessHideLabel") } }
    @Published var brightnessSpeed = text("brightnessSpeed", "fast") { didSet { save(brightnessSpeed, "brightnessSpeed") } }
    /// Remplacer les barres de volume et de luminosité de macOS (demande l'Accessibilité).
    @Published var replaceHud = bool("replaceHud", false) { didSet { save(replaceHud, "replaceHud") } }

    // Calendrier
    /// Le raccourci qui ouvre l'îlot sur la recherche (« touche:modificateurs », vide : aucun). Marche partout sur le Mac.
    @Published var searchShortcut = text("searchShortcut", "") { didSet { save(searchShortcut, "searchShortcut"); GlobalShortcut.shared.set(KeyCombo(searchShortcut)) } }
    @Published var hourlyChime = bool("hourlyChime", false) { didSet { save(hourlyChime, "hourlyChime") } }
    @Published var calendarColor = bool("calendarColor", false) { didSet { save(calendarColor, "calendarColor") } }
    @Published var calendar = bool("calendar", false) { didSet { save(calendar, "calendar") } }
    @Published var calendarLead = number("calendarLead", 30) { didSet { save(calendarLead, "calendarLead") } }
    @Published var calendarSound = bool("calendarSound", false) { didSet { save(calendarSound, "calendarSound") } }
    @Published var hiddenCalendars = UserDefaults.standard.stringArray(forKey: "hiddenCalendars") ?? [] {
        didSet { save(hiddenCalendars, "hiddenCalendars") }
    }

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
