import AppKit
import SwiftUI

/// Les notifications du Mac dans l'îlot. macOS ne donne pas les notifications des autres apps :
/// on lit la bannière qu'il affiche, avec l'Accessibilité. Si Apple change la bannière, ça se tait.
final class BannerWatch {
    private weak var model: IslandModel?
    private var observer: AXObserver?
    private var watched: pid_t = 0
    private var timer: Timer?
    private var seen: [String: Date] = [:]
    private var pending = false

    init(model: IslandModel) {
        self.model = model
        attach()
        // NotificationCenter redémarre parfois, et l'Accessibilité peut arriver plus tard.
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in self?.attach() }
        timer?.tolerance = 10
        timer?.tolerance = 10
    }

    private func attach() {
        guard AXIsProcessTrusted(),
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first,
              app.processIdentifier != watched else { return }
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        observer = nil
        var new: AXObserver?
        let callback: AXObserverCallback = { _, _, _, me in
            guard let me else { return }
            Unmanaged<BannerWatch>.fromOpaque(me).takeUnretainedValue().changed()
        }
        guard AXObserverCreate(app.processIdentifier, callback, &new) == .success, let new else { return }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        let me = Unmanaged.passUnretained(self).toOpaque()
        var ok = false
        for name in [kAXWindowCreatedNotification, kAXCreatedNotification, kAXLayoutChangedNotification] {
            if AXObserverAddNotification(new, element, name as CFString, me) == .success { ok = true }
        }
        guard ok else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(new), .commonModes)
        observer = new
        watched = app.processIdentifier
    }

    /// Plusieurs avis arrivent pour une même bannière : on lit une fois, un instant après.
    private func changed() {
        guard !pending, Settings.shared.notifications else { return }
        pending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.pending = false
            self?.read()
        }
    }

    /// L'app n'est pas ouverte : son icône se trouve par son nom dans les dossiers d'applications.
    private static func icon(named name: String) -> NSImage? {
        for folder in ["/Applications", "/System/Applications", "/System/Applications/Utilities"] {
            let path = "\(folder)/\(name).app"
            if FileManager.default.fileExists(atPath: path) { return NSWorkspace.shared.icon(forFile: path) }
        }
        return nil
    }

    private static func value(_ element: AXUIElement, _ key: String) -> Any? {
        var out: CFTypeRef?
        AXUIElementCopyAttributeValue(element, key as CFString, &out)
        return out
    }

    private func read() {
        let root = AXUIElementCreateApplication(watched)
        var banners: [AXUIElement] = []
        func walk(_ e: AXUIElement, _ depth: Int) {
            let sub = Self.value(e, "AXSubrole") as? String ?? ""
            if Self.value(e, "AXRole") as? String == "AXMenuBar" { return }
            if sub.hasPrefix("AXNotificationCenterBanner") || sub.hasPrefix("AXNotificationCenterAlert") { banners.append(e) }
            guard depth < 14, let kids = Self.value(e, "AXChildren") as? [AXUIElement] else { return }
            kids.forEach { walk($0, depth + 1) }
        }
        walk(root, 0)
        // Plusieurs d'un coup : c'est le centre de notifications qu'on vient d'ouvrir, pas une arrivée.
        guard !banners.isEmpty, banners.count <= 2 else { return }
        let now = Date()
        seen = seen.filter { now.timeIntervalSince($0.value) < 60 }
        for banner in banners {
            var texts: [String] = []
            func collect(_ e: AXUIElement, _ depth: Int) {
                if Self.value(e, "AXRole") as? String == "AXStaticText", let t = Self.value(e, "AXValue") as? String, !t.isEmpty { texts.append(t) }
                guard depth < 8, let kids = Self.value(e, "AXChildren") as? [AXUIElement] else { return }
                kids.forEach { collect($0, depth + 1) }
            }
            collect(banner, 0)
            guard let title = texts.first else { continue }
            // Titre seul, titre + message, ou titre + personne (ou sujet) + message.
            let body = texts.count > 1 ? texts.last! : ""
            let from = texts.count > 2 ? texts.dropFirst().dropLast().joined(separator: " · ") : ""
            // macOS donne un identifiant à chaque notification : deux fois le même texte, ça fait deux.
            let key = Self.value(banner, "AXIdentifier") as? String ?? title + "|" + body
            guard seen[key] == nil else { seen[key] = now; continue }
            seen[key] = now
            let described = Self.value(banner, "AXDescription") as? String ?? ""
            let app = NSWorkspace.shared.runningApplications.first { running in
                guard let name = running.localizedName, !name.isEmpty else { return false }
                return described.hasPrefix(name + ",") || described == name
            }
            let close = Settings.shared.closeBanners
            let name = described.components(separatedBy: ",")[0]
            var shown = Banner(app: app?.localizedName ?? name, conv: title, lines: [.init(from: from, text: body)],
                               icon: app?.icon ?? Self.icon(named: name))
            shown.open = { if AXUIElementPerformAction(banner, kAXPressAction as CFString) != .success { app?.activate() } }
            model?.show(banner: shown)
            model?.onBanner?(shown)
            if close {
                // Le temps que l'îlot soit sorti, puis on ferme celle de macOS.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                    var names: CFArray?
                    AXUIElementCopyActionNames(banner, &names)
                    if let action = (names as? [String])?.first(where: { $0.contains("Close") || $0.contains("Fermer") || $0.contains("Effacer") }) {
                        AXUIElementPerformAction(banner, action as CFString)
                    }
                }
            }
        }
    }
}

/// Une notification montrée sous l'encoche : la conversation, l'app, et le début et la fin de ce qui s'y dit.
struct Banner {
    struct Line: Equatable { let from, text: String }
    var id = UUID()
    let app, conv: String
    var lines: [Line]
    let icon: NSImage?
    var badge: NSImage?           // le logo de l'app, en petit dans le coin d'une photo de personne
    var open: () -> Void = {}
    /// Venue du téléphone : son repère là-bas, et si on peut y répondre.
    var key: String?
    var canReply = false

    init(app: String, conv: String, lines: [Line], icon: NSImage?) {
        self.app = app
        // WhatsApp écrit « Les potes (3 messages) » : sans le compteur, sinon chaque message ferait une nouvelle conversation.
        self.conv = conv.replacingOccurrences(of: #"\s*\(\d+ (nouveaux |new )?messages?\)$"#, with: "", options: .regularExpression)
        self.lines = lines.filter { !$0.text.isEmpty || !$0.from.isEmpty }
            .map { Line(from: $0.from, text: $0.text.split(whereSeparator: \.isNewline).joined(separator: " ")) }
        self.icon = icon
    }

    static let maxLines = 4
    /// Ce qu'on garde d'une conversation : toujours son premier message, puis les plus récents.
    static func kept(_ lines: [Line], _ max: Int = 30) -> [Line] {
        lines.count <= max ? lines : [lines[0]] + lines.suffix(max - 1)
    }
    /// Deux notifications de la même conversation n'en font qu'une.
    var group: String { app.lowercased() + "|" + conv.lowercased() }
    /// Le nom de l'app à droite du titre, sauf s'il ne ferait que le répéter.
    var header: String? { app.isEmpty || app.lowercased() == conv.lowercased() ? nil : app }

    /// Le dernier message a droit à deux lignes : est-ce qu'il les prend ?
    var lastWraps: Bool {
        guard let last = lines.last else { return false }
        let name = lines.count > 1 && lines[lines.count - 2].from == last.from || last.from.isEmpty ? "" : last.from + "  "
        let width = ((name + last.text) as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11.5)]).width
        return width > Theme.expandedWidth - 106
    }
    var height: CGFloat {
        let rows: CGFloat = lines.count > 3 ? 2 * 16 + 14 : CGFloat(lines.count) * 16
        return max(56, 16 + 1 + rows + (lastWraps ? 15 : 0) + 22)
    }
}

/// Les messages d'une conversation en peu de place : le premier, « … », le dernier.
struct MessageLines: View {
    let lines: [Banner.Line]
    /// Combien de messages tiennent avant de replier le milieu.
    var fits = 3
    var size: CGFloat = 11.5

    var body: some View {
        let folded = lines.count > fits
        let shown = folded ? [0, lines.count - 1] : Array(lines.indices)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(shown, id: \.self) { index in
                if folded, index > 0 {
                    let hidden = lines.count - 2
                    Text("··· " + (hidden == 1 ? tr("1 autre message") : String(format: tr("%d autres messages"), hidden)))
                        .font(.system(size: 9.5, weight: .medium)).foregroundStyle(.white.opacity(0.35))
                        .frame(height: 14)
                }
                let line = lines[index]
                let last = index == lines.count - 1
                // Le nom de la personne une seule fois quand elle enchaîne.
                let again = index > 0 && lines[index - 1].from == line.from && !folded
                (Text(line.from.isEmpty || again ? "" : line.from + "  ").foregroundColor(.white.opacity(0.92)).fontWeight(.medium)
                    + Text(line.text).foregroundColor(.white.opacity(last ? 0.72 : 0.5)))
                    .font(.system(size: size)).lineLimit(last ? 2 : 1)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 16, alignment: .leading)
                    .transition(.opacity)
            }
        }
    }
}

struct BannerView: View {
    let banner: Banner

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            Group {
                if let icon = banner.icon {
                    Image(nsImage: icon).resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                } else {
                    Image(systemName: "bell.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
            }
            .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(banner.conv).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    Spacer(minLength: 0)
                    if let header = banner.header {
                        Text(header).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.white.opacity(0.35))
                            .lineLimit(1).layoutPriority(-1)
                    }
                }
                .frame(height: 16)
                MessageLines(lines: banner.lines)
            }
        }
    }
}

extension IslandModel {
    func show(banner incoming: Banner) {
        var value = incoming
        keep(incoming)
        let now = Date()
        bannerHistory = bannerHistory.filter { now.timeIntervalSince($0.value.at) < 120 }
        if let before = bannerHistory[value.group] {
            // La même déjà reçue par l'autre appareil (Beeper sur le Mac et sur le téléphone) : une seule fois.
            if now.timeIntervalSince(before.at) < 15, before.lines.last?.text == value.lines.last?.text { return }
            var lines = before.lines
            for line in value.lines where !lines.contains(line) { lines.append(line) }
            value.lines = Banner.kept(lines)
        }
        bannerHistory[value.group] = (value.lines, now)
        if let shown = banner, shown.group == value.group { value.id = shown.id }   // la carte reste, le message s'ajoute
        bannerWork?.cancel()
        withAnimation(Theme.open) { banner = value }
        let work = DispatchWorkItem { [weak self] in withAnimation(Theme.close) { self?.banner = nil } }
        bannerWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: work)
    }

    func openBanner() {
        banner?.open()
        if let group = banner?.group { bannerHistory[group] = nil }
        bannerWork?.cancel()
        withAnimation(Theme.close) { banner = nil }
    }
}
