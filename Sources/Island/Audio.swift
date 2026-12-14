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

    private func levelChanged() {
        let (level, mute) = read()
        defer { (volume, muted) = (level, mute) }
        let s = Settings.shared
        guard s.sound, let level, mute != muted || abs(level - (volume ?? level)) > 0.001 else { return }
        let shown = mute ? 0 : Double(level)
        let tint: Color = s.soundStyle == "accent" ? .accentColor : .white
        let icon = shown == 0 ? "speaker.slash.fill" : bluetooth ? symbol
            : shown < 0.34 ? "speaker.wave.1.fill" : shown < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        model.show(Notice(symbol: icon, title: s.soundDevice ? name : "Volume",
                          detail: s.soundPercent ? "\(Int((shown * 100).rounded())) %" : "", level: shown, tint: tint),
                   for: s.soundDuration, sound: false)
    }
}
