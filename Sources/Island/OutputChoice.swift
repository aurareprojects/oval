import CoreAudio
import Foundation

/// Les sorties du son du Mac (haut-parleurs, écouteurs, carte son…) et le choix de celle qui joue.
struct AudioOutput: Identifiable, Equatable {
    let id: AudioObjectID
    let name: String
    let transport: UInt32

    /// Symbole SF du type de sortie.
    var symbol: String {
        switch transport {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "headphones"
        case kAudioDeviceTransportTypeAirPlay: return "airplayaudio"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "tv"
        case kAudioDeviceTransportTypeBuiltIn: return "laptopcomputer"
        default: return "hifispeaker"
        }
    }

    private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    /// Tout ce qui sait sortir du son (hors périphériques agrégés cachés).
    static func all() -> [AudioOutput] {
        var a = address(kAudioHardwarePropertyDevices)
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            var out = address(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput)
            var streams = UInt32(0)
            guard AudioObjectGetPropertyDataSize(id, &out, 0, nil, &streams) == noErr, streams > 0 else { return nil }
            var name: CFString = "" as CFString
            var n = UInt32(MemoryLayout<CFString>.size)
            var nameAddress = address(kAudioObjectPropertyName)
            guard AudioObjectGetPropertyData(id, &nameAddress, 0, nil, &n, &name) == noErr else { return nil }
            var transport = UInt32(0)
            var t = UInt32(MemoryLayout<UInt32>.size)
            var transportAddress = address(kAudioDevicePropertyTransportType)
            _ = AudioObjectGetPropertyData(id, &transportAddress, 0, nil, &t, &transport)
            if transport == kAudioDeviceTransportTypeAggregate || transport == kAudioDeviceTransportTypeVirtual { return nil }
            return AudioOutput(id: id, name: name as String, transport: transport)
        }
    }

    /// Fait de cette sortie la sortie du système.
    static func choose(_ output: AudioOutput) {
        var device = output.id
        var a = address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &device)
    }
}
