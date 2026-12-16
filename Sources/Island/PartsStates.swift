import AppKit
import SwiftUI

/// Les états que la démo du site montre. Ajouter un état ici = une image de plus pour la page
/// (rawbyaurare/components/landing/mirror/ choisit laquelle afficher, et quand).
enum PartsStates {
    static func all(model: IslandModel, screen: IslandScreen, shot: @escaping (String, () -> Void) -> Void,
                    track: @escaping (String, Bool, Bool, Bool, Double) -> NowPlaying, items: @escaping ([String]) -> [NowQueue.Item],
                    image: @escaping (String) -> NSImage?, assets: URL) {
        let cat = FileManager.default.temporaryDirectory.appendingPathComponent("el_gato.jpg")
        try? FileManager.default.removeItem(at: cat)
        try? FileManager.default.copyItem(at: assets.appendingPathComponent("cat.jpg"), to: cat)
        if let thumb = image("cat.jpg") { NSWorkspace.shared.setIcon(thumb, forFile: cat.path) }
        func hit(_ id: String, _ title: String) -> Search.Hit {
            Search.Hit(storeID: id, title: title, artist: "SDM", art: assets.appendingPathComponent(id + ".jpg").absoluteString)
        }

        for pill in [false, true] {
            let p = pill ? "pill-" : ""
            screen.pill = pill
            model.phones = [Phone(id: 1, name: "Galaxy S25")]
            for deezer in [false, true] {
                let s = deezer ? "-dz" : "-am"
                shot(p + "player-getlucky" + s) { screen.expanded = true; model.track = track("getlucky", deezer, false, true, 72) }
                shot(p + "player-getlucky-fav" + s) { model.track = track("getlucky", deezer, true, true, 74) }
                for id in ["beautiful", "flower", "bantu"] {
                    shot(p + "player-" + id + s) { model.track = track(id, deezer, false, true, 3) }
                }
                shot(p + "devices" + s) { model.track = track("flower", deezer, false, true, 6); model.devicesOpen = true }
                let q = ["ig", "sportscar", "birds", "blinding", "dance"]
                shot(p + "queue-0" + s) {
                    model.devicesOpen = false; model.track = track("flower", deezer, false, true, 12)
                    model.queue = items(q); model.queueCanMove = true; model.queueCanPlay = true; model.queueCurrentKey = "now"
                    model.queueOpen = true
                }
                shot(p + "queue-1" + s) { model.queue = items(["bantu", "blinding", "ig", "sportscar", "birds"]) }
                shot(p + "queue-2" + s) { model.queue = items(["bantu", "blinding", "ig", "birds", "dance"]) }
                shot(p + "queue-3" + s) { model.track = track("bantu", deezer, false, true, 1); model.queue = items(["blinding", "ig", "birds", "dance"]) }
                do {
                    shot(p + "search-1" + s) { model.track = track("flower", deezer, false, true, 15); model.searchActive = true; model.searchText = "s"; model.searchLoading = true }
                    shot(p + "search-2" + s) { model.searchText = "sd" }
                    shot(p + "search-3" + s) {
                        model.searchText = "sdm"; model.searchLoading = false
                        model.searchHits = [hit("bantu", "Bantu"), hit("grandpalace", "Grand Palace"), hit("ig", "I.G")]
                    }
                    shot(p + "search-added" + s) { model.searchAdded = ["bantu"] }
                }
                shot(p + "calendar" + s) {
                    model.searchActive = false; model.searchText = ""; model.searchHits = []; model.searchAdded = []; model.queueOpen = false
                    model.track = track("bantu", deezer, false, true, 30)
                    model.demoCalendar = true
                    model.events = [DayEvent(id: "1", title: "Studio session", time: "14:00 – 18:00", color: .orange),
                                    DayEvent(id: "2", title: "Dinner with friends", time: "19:30 – 21:00", color: .green),
                                    DayEvent(id: "3", title: "Justice live", time: "21:30 – 23:30", color: .purple)]
                    model.page = 1
                }
                model.page = 0
            }
            if ProcessInfo.processInfo.environment["ISLAND_PARTS_ONLY"] != nil {
                shot(p + "swipe-armed") {
                    screen.expanded = true; model.track = track("flower", false, false, true, 12)
                    model.queue = items(["ig", "sportscar", "birds", "blinding", "dance"]); model.queueCanMove = true; model.queueCanPlay = true
                    model.queueOpen = true; model.queueSwipe = ("sportscar", 210)
                }
                model.queueSwipe = nil; model.queueOpen = false; model.queue = []
            }
            shot(p + "drop") { model.dropActive = true }
            if ProcessInfo.processInfo.environment["ISLAND_PARTS_ONLY"] != nil {
                shot(p + "drop-two") { model.phones.append(Phone(id: 2, name: "Pixel 9")); model.dropIndex = 1 }
                model.phones = [Phone(id: 1, name: "Galaxy S25")]; model.dropIndex = nil
            }
            for n in 0...20 {
                shot(p + "transfer-\(n)") {
                    model.dropActive = false
                    var t = Transfer(name: "el_gato.jpg", phone: "Galaxy S25", direction: .out, url: cat)
                    t.fraction = Double(n) / 20
                    model.transfer = t
                }
            }
            shot(p + "transfer-done") { model.transfer?.state = .done }
            shot(p + "notif") {
                model.transfer = nil; screen.expanded = false
                model.banner = Banner(app: "WhatsApp", conv: "Mom", lines: [.init(from: "", text: "did you eat today? ❤️")], icon: image("whatsapp.png"))
            }
            if ProcessInfo.processInfo.environment["ISLAND_PARTS_ONLY"] != nil {     // pour se relire, pas pour le site
                shot(p + "notif-group") {
                    model.banner = Banner(app: "WhatsApp", conv: "Les vrais, rassemblés (5 messages)", lines: [
                        .init(from: "Anne 🌸", text: "vous voulez manger quoi samedi ?"), .init(from: "Anne 🌸", text: "📄 A envoyé un PDF : LE MENU EN IMAGE"),
                        .init(from: "Max", text: "miam"), .init(from: "Max", text: "ok pour moi"),
                        .init(from: "Anne 🌸", text: "toutes propositions en + selon les envies de chacun sont les bienvenues")], icon: image("whatsapp.png"))
                }
                shot(p + "notif-three") {
                    model.banner = Banner(app: "WhatsApp", conv: "Max", lines: [.init(from: "", text: "t'es là ?"), .init(from: "", text: "j'ai fini le mix")], icon: image("whatsapp.png"))
                }
                shot(p + "notif-list") {
                    for b in [Banner(app: "Messages", conv: "Mom", lines: [.init(from: "", text: "did you eat today? ❤️")], icon: nil), model.banner!,
                              Banner(app: "WhatsApp", conv: "Les vrais, rassemblés", lines: [.init(from: "Anne 🌸", text: "vous voulez manger quoi samedi ?"), .init(from: "Max", text: "miam"), .init(from: "Max", text: "ok"), .init(from: "Anne 🌸", text: "on part sur les pâtes")], icon: image("whatsapp.png"))] { model.keep(b) }
                    model.banner = nil; screen.expanded = true; model.page = -1
                    model.track = track("getlucky", false, false, true, 72)
                }
                shot(p + "notif-reply") {
                    model.page = 0; screen.expanded = false
                    model.notifs = []
                    var long = Banner(app: "WhatsApp", conv: "Max", lines: (1...9).map { .init(from: "", text: "message numéro \($0)") }, icon: image("whatsapp.png"))
                    long.key = "demo"; long.canReply = true
                    model.keep(long)
                    model.notifFocus = long.group
                    screen.expanded = true; model.page = -2
                }
                model.notifs = []; model.page = 0; screen.expanded = false; model.track = nil
            }
            shot(p + "airpods") { model.banner = nil; model.notice = Notice(symbol: "airpodspro", title: "AirPods Pro", detail: "82 %", tint: .green) }
            for n in 0...8 {
                shot(p + "volume-\(n)") { model.notice = Notice(symbol: "speaker.wave.2.fill", title: "", level: 0.38 + Double(n) * 0.05) }
            }
            shot(p + "compact") { model.notice = nil; model.track = track("getlucky", false, false, true, 72); model.queue = [] }
            shot(p + "idle") { model.track = nil }
        }
    }
}
