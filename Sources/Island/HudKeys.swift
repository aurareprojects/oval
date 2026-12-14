import AppKit
import CoreAudio

// Remplacer les barres de macOS : on attrape les touches de volume et de
// luminosité, on fait le réglage nous-mêmes et on l'affiche dans l'îlot.
// Demande l'autorisation « Accessibilité ». Une touche qu'on ne sait pas
// appliquer (carte son à molette, écran externe) repart vers macOS.

final class HudKeys {
    private unowned let model: IslandModel
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var held = Set<Int>()

    // Codes des touches spéciales (IOKit, ev_keymap.h).
    private enum Key: Int { case volumeUp = 0, volumeDown = 1, brightnessUp = 2, brightnessDown = 3, mute = 7 }

    init(model: IslandModel) {
        self.model = model
        // macOS annonce quand la liste « Accessibilité » change.
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                Settings.shared.objectWillChange.send()
                self?.update()
            }
        }
        update()
    }

    static var allowed: Bool { AXIsProcessTrusted() }

    static func ask() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }

    /// Installe ou retire l'écoute selon les réglages.
    func update() {
        let s = Settings.shared
        let wanted = s.replaceHud && (s.sound || s.brightness) && Self.allowed
        if wanted, tap == nil {
            let type = CGEventType(rawValue: 14)!        // NSEvent « systemDefined »
            tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                    eventsOfInterest: 1 << type.rawValue, callback: { _, type, event, info in
                let keys = Unmanaged<HudKeys>.fromOpaque(info!).takeUnretainedValue()
                return keys.handle(type, event) ? nil : Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque())
            guard let tap else { return }
            source = CFMachPortCreateRunLoopSource(nil, tap, 0)
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        } else if !wanted, let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
            CFMachPortInvalidate(tap)
            (self.tap, source) = (nil, nil)
        }
    }

    /// Vrai si la touche est prise en charge (macOS ne la verra pas).
    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        guard let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8,
              let key = Key(rawValue: (ns.data1 & 0xFFFF0000) >> 16) else { return false }
        let down = (ns.data1 & 0xFF00) >> 8 == 0x0A
        guard down else { return held.remove(key.rawValue) != nil }
        // Maj + Option : quart de cran, comme macOS.
        let step: Float = ns.modifierFlags.isSuperset(of: [.shift, .option]) ? 1 / 64 : 1 / 16
        let done: Bool
        switch key {
        case .volumeUp: done = volume(step)
        case .volumeDown: done = volume(-step)
        case .mute: done = toggleMute()
        case .brightnessUp: done = brightness(step)
        case .brightnessDown: done = brightness(-step)
        }
        if done { held.insert(key.rawValue) }
        return done
    }

    // MARK: - Son

    private func volume(_ step: Float) -> Bool {
        guard Settings.shared.sound, let audio = model.audio else { return false }
        // Sortie sans réglage de volume (carte son à molette) : celui de l'app qui joue.
        guard let now = audio.level else { return appVolume(Int((step * 100).rounded())) }
        let new = min(max(now + step, 0), 1)
        audio.set(level: new)
        audio.showVolume(Double(new))        // même en butée, on montre la barre
        return true
    }

    private func toggleMute() -> Bool {
        guard Settings.shared.sound, let audio = model.audio else { return false }
        guard let level = audio.level else { return appVolume(nil) }
        let mute = !audio.isMuted
        audio.set(muted: mute)
        audio.showVolume(mute ? 0 : Double(level))
        return true
    }

    private var beforeMute: [String: Int] = [:]

    /// `step` en centièmes, `nil` : muet / non muet. La barre s'affiche dans l'îlot ;
    /// sans rien qui joue, la touche est avalée (pas de barre barrée de macOS).
    private func appVolume(_ step: Int?) -> Bool {
        guard let track = model.track else { return true }
        let app = track.bundleID
        func next(_ now: Int) -> Int {
            if let step { return min(max(now + step, 0), 100) }
            if now > 0 { beforeMute[app] = now; return 0 }
            return beforeMute[app] ?? 50
        }
        if let player = track.player, player.isRunning {
            let tell = "tell application id \"\(player.rawValue)\" to "
            AppleScript.run(tell + "get sound volume") { [weak self] text in
                guard let self, let now = text.flatMap({ Int($0) }) else { return }
                let level = next(now)
                AppleScript.run(tell + "set sound volume to \(level)")
                model.audio?.showVolume(Double(level) / 100)
            }
        } else {
            let level = next(Int((AppVolume.shared.level(app) * 100).rounded()))
            AppVolume.shared.set(Double(level) / 100, of: app)
            model.audio?.showVolume(Double(level) / 100)
        }
        return true
    }

    // MARK: - Luminosité (fonctions privées d'Apple : écran du MacBook seulement)

    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set_ = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private static let services = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)

    private func brightness(_ step: Float) -> Bool {
        let s = Settings.shared
        guard s.brightness, let services = Self.services,
              let get = dlsym(services, "DisplayServicesGetBrightness"),
              let set = dlsym(services, "DisplayServicesSetBrightness") else { return false }
        var displays = [CGDirectDisplayID](repeating: 0, count: 8)
        var count: UInt32 = 0
        CGGetOnlineDisplayList(8, &displays, &count)
        guard let screen = displays.prefix(Int(count)).first(where: { CGDisplayIsBuiltin($0) != 0 }) else { return false }
        var now: Float = 0
        guard unsafeBitCast(get, to: Get.self)(screen, &now) == 0 else { return false }
        let new = min(max(now + step, 0), 1)
        guard unsafeBitCast(set, to: Set_.self)(screen, new) == 0 else { return false }
        model.showBrightness(Double(new))
        return true
    }
}
