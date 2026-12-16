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
            let body = texts.dropFirst().joined(separator: " · ")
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
            model?.show(banner: Banner(title: title, body: body, icon: app?.icon ?? Self.icon(named: described.components(separatedBy: ",")[0])) {
                if AXUIElementPerformAction(banner, kAXPressAction as CFString) != .success { app?.activate() }
            })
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

/// Une notification montrée sous l'encoche.
struct Banner {
    let id = UUID()
    let title, body: String
    let icon: NSImage?
    let open: () -> Void
}

struct BannerView: View {
    let banner: Banner

    var body: some View {
        HStack(spacing: 11) {
            Group {
                if let icon = banner.icon {
                    Image(nsImage: icon).resizable().scaledToFit()
                } else {
                    Image(systemName: "bell.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
            }
            .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(banner.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                if !banner.body.isEmpty {
                    Text(banner.body).font(.system(size: 11)).foregroundStyle(.white.opacity(0.65)).lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

extension IslandModel {
    func show(banner value: Banner) {
        bannerWork?.cancel()
        withAnimation(Theme.open) { banner = value }
        let work = DispatchWorkItem { [weak self] in withAnimation(Theme.close) { self?.banner = nil } }
        bannerWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.5, execute: work)
    }

    func openBanner() {
        banner?.open()
        bannerWork?.cancel()
        withAnimation(Theme.close) { banner = nil }
    }
}
