import AudioToolbox
import SwiftUI

/// Sortie son du Mac : volume, muet, casques Bluetooth. Que des avertissements
/// de Core Audio, aucune autorisation demandée.
final class AudioWatch {
    private unowned let model: IslandModel
    private var device = AudioDeviceID(0)
    private var name = ""
    private var bluetooth = false
    private var volume: Float32?
    private var muted = false
    private lazy var changed: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.levelChanged() }

    init(model: IslandModel) {
        self.model = model
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) {
            [weak self] _, _ in self?.deviceChanged()
        }
        attach()
    }

    private static func address(_ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioDevicePropertyScopeOutput) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func get<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                               _ scope: AudioObjectPropertyScope, _ value: inout T) -> Bool {
        var address = address(selector, scope)
        var size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0) == noErr
        }
    }

    private static let watched = [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute]

    private func attach() {
        for selector in Self.watched {
            var address = Self.address(selector)
            AudioObjectRemovePropertyListenerBlock(device, &address, .main, changed)
        }
        _ = Self.get(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice,
                     kAudioObjectPropertyScopeGlobal, &device)
        var text: Unmanaged<CFString>?
        _ = Self.get(device, kAudioObjectPropertyName, kAudioObjectPropertyScopeGlobal, &text)
        name = text?.takeRetainedValue() as String? ?? "Son"
        var transport: UInt32 = 0
        _ = Self.get(device, kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal, &transport)
        bluetooth = transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
        (volume, muted) = read()
        for selector in Self.watched {
            var address = Self.address(selector)
            AudioObjectAddPropertyListenerBlock(device, &address, .main, changed)
        }
    }

    /// `volume` vaut nil sur une carte son dont le volume se règle à la molette.
    private func read() -> (Float32?, Bool) {
        var level: Float32 = 0
        var mute: UInt32 = 0
        let ok = Self.get(device, kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                          kAudioDevicePropertyScopeOutput, &level)
        _ = Self.get(device, kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput, &mute)
        return (ok ? level : nil, mute != 0)
    }

    private var symbol: String {
        let n = name.lowercased()
        if n.contains("airpods max") { return "airpodsmax" }
        if n.contains("airpods pro") { return "airpodspro" }
        if n.contains("airpods") { return "airpods" }
        return bluetooth ? "headphones" : "speaker.wave.2.fill"
    }

    private func deviceChanged() {
        let (oldName, wasBluetooth, oldSymbol) = (name, bluetooth, symbol)
        attach()
        let s = Settings.shared
        guard s.connectivity, name != oldName else { return }
        if bluetooth {
            model.show(Notice(symbol: symbol, title: name, detail: "Connecté", tint: .green),
                       for: s.connectivityDuration, sound: s.connectivitySound)
        } else if wasBluetooth {
            model.show(Notice(symbol: oldSymbol, title: oldName, detail: "Déconnecté", tint: .gray),
                       for: s.connectivityDuration, sound: s.connectivitySound)
        }
    }

    /// Prévenu à chaque changement de volume ou de sourdine (la télécommande le redit aux téléphones).
    var onChange: (() -> Void)?

    private func levelChanged() {
        onChange?()
        let (level, mute) = read()
        defer { (volume, muted) = (level, mute) }
        let s = Settings.shared
        guard s.sound, let level, mute != muted || abs(level - (volume ?? level)) > 0.001 else { return }
        showVolume(mute ? 0 : Double(level))
    }

    /// Volume réglable de la sortie actuelle, ou nil (carte son à molette).
    var level: Float32? { read().0 }
    var isMuted: Bool { read().1 }

    func set(level: Float32) {
        var address = Self.address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume)
        var value = level
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &value)
        if level > 0 && read().1 { set(muted: false) }
    }

    func set(muted: Bool) {
        var address = Self.address(kAudioDevicePropertyMute)
        var value: UInt32 = muted ? 1 : 0
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
    }

    /// Le nom du logiciel devant toi, s'il sort du son sans passer par le volume qu'on règle.
    private var unaffected: String? {
        guard Settings.shared.otherSources, !AppVolume.macHasVolume, let app = NSWorkspace.shared.frontmostApplication, let bundle = app.bundleIdentifier,
              SoundWatch.studio(bundle),
              AudioOutputs.playingApps().contains(where: { $0.caseInsensitiveCompare(bundle) == .orderedSame }) else { return nil }
        if bundle.lowercased().hasPrefix("com.ableton.") { return "Ableton" }
        if bundle.lowercased().hasPrefix("com.blackmagic-design.") { return "DaVinci" }
        return "Logic"
    }

    /// `phone` : c'est le volume du téléphone, la sortie du Mac n'a rien à y voir.
    func showVolume(_ shown: Double, phone: Bool = false) {
        let s = Settings.shared
        // Une jauge qui bouge ferait croire que ça baisse : on le dit à la place.
        if !phone, let name = unaffected {
            return model.show(Notice(symbol: "speaker.slash.fill", title: name, detail: tr("Pas concerné"), tint: .orange),
                              for: max(s.soundDuration, 1.8), sound: false)
        }
        // « Décibel » : blanc, puis orange quand c'est fort, rouge tout en haut.
        let levels: Color = shown > 0.9 ? .red : shown > 0.7 ? .orange : .white
        let tint: Color = s.soundStyle == "glow" ? levels : s.soundStyle == "accent" ? Look.accent : .white
        let speaker = shown == 0 ? "speaker.slash.fill"
            : shown < 0.34 ? "speaker.wave.1.fill" : shown < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        let icon = shown > 0 && bluetooth && s.soundIcon == "device" ? symbol : speaker
        // À zéro, Mirror met la musique en pause : on l'écrit, sinon on croirait le son juste baissé.
        if shown < 0.015, phone || model.track != nil {
            return model.show(Notice(symbol: icon, title: s.soundHideLabel ? "" : "Volume", detail: tr("En pause"), tint: tint),
                              for: s.soundDuration, sound: false)
        }
        model.show(Notice(symbol: icon, title: s.soundHideLabel ? "" : "Volume",
                          detail: s.soundPercent ? "\(Int((shown * 100).rounded())) %" : "", level: shown,
                          tint: tint, glow: s.soundStyle == "glow", speed: s.soundSpeed),
                   for: s.soundDuration, sound: false)
    }
}
