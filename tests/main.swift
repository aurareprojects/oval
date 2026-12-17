import Foundation

var failed = 0
func check(_ ok: Bool, _ what: String) {
    if !ok { failed += 1; print("RATÉ : \(what)") }
}
func media(_ id: String, _ dock: Bool? = true) -> Bool { SoundRules.media(id, inDock: dock) }

// Le cas du 17/12 : Réglages > Stockage a fait une seconde de son et a arrêté Ableton.
check(!media("com.apple.settings.Storage", nil), "extension Stockage")
check(!media("com.apple.settings.Storage", false), "extension Stockage, agent")
check(!media("com.apple.systempreferences"), "Réglages Système")
check(!media("com.apple.controlcenter", false), "Centre de contrôle")
check(!media("com.apple.AppStore"), "App Store")
check(!media("com.apple.DiskUtility"), "Utilitaire de disque")
check(!media("com.apple.systemsoundserverd", nil), "sons système")
check(!media("com.macpaw.CleanMyMac5"), "CleanMyMac")
check(!media("com.macpaw.CleanMyMac5.HealthMonitor", false), "CleanMyMac, barre des menus")
check(!media("com.exemple.minuteur", false), "app de barre des menus")
check(!media("", nil), "sans nom")
check(!media("app.aurare.island", false), "Mirror")

// Ce qui doit continuer à compter.
check(media("com.apple.quicklook.QuickLookUIService", nil), "aperçu du Finder")
check(media("com.apple.QuickTimePlayerX"), "QuickTime")
check(media("com.apple.VoiceMemos"), "Dictaphone")
check(media("com.apple.MobileSMS"), "message vocal iMessage")
check(media("app.aurare.raw"), "RAW")
check(media("org.videolan.vlc"), "VLC")
check(media("com.ableton.live"), "Ableton")
check(media("com.blackmagic-design.DaVinciResolve"), "DaVinci")
check(media("com.apple.logic10"), "Logic")

check(SoundRules.patienceBeforeStudioStop(onlyHeard: true) >= 2, "un son court n'envoie pas Espace")
check(SoundRules.patienceBeforeStudioStop(onlyHeard: false) == 0, "un lecteur arrête le studio tout de suite")

if failed > 0 { print("\(failed) test(s) raté(s)"); exit(1) }
print("Règles du son : tout est bon")
