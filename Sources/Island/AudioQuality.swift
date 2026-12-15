import AudioToolbox
import CoreAudio
import Foundation

/// Ce que Mirror sait de la chaîne du son, pour les oreilles exigeantes : la sortie du Mac (fréquence,
/// profondeur), le volume, et surtout si Mirror lui-même retraite le son (fondus, volume général :
/// voir AppVolume, qui rejoue le son du Mac plus bas). Rien n'est modifié ici : on lit seulement.
struct AudioReport {
    var device = "—"
    var transport = ""                // « USB », « Bluetooth »…
    var sampleRate: Double = 0        // Hz
    var bits = 0                      // profondeur de la sortie (bits par voie)
    var volume: Double?               // nil : la sortie n'a pas de volume réglable par le Mac (molette)
    var muted = false
    var lossyLink = false             // Bluetooth, AirPlay : le son est compressé en route
    var mirrorTouches = false         // Mirror est dans le chemin du son en ce moment

    /// Une phrase de verdict, et son niveau : 0 parfait, 1 à vérifier, 2 dégradé.
    func verdict(sourceRate: Double?, audiophile: Bool) -> (level: Int, text: String) {
        if mirrorTouches { return (2, tr("Mirror retraite le son en ce moment (fondu ou volume général). Ce n'est pas du « bit perfect ».")) }
        if lossyLink { return (2, tr("La liaison ") + transport + tr(" compresse le son : ce n'est pas du « bit perfect », quel que soit le réglage.")) }
        if let volume, volume < 0.995 {
            return (1, tr("Le volume du Mac est à ") + "\(Int((volume * 100).rounded())) %" + tr(" : sous 100 %, macOS réduit le signal numériquement (sauf DAC à volume matériel). Pour le « bit perfect », règle le volume sur l'ampli ou le DAC et laisse le Mac à 100 %."))
        }
        if let source = sourceRate, sampleRate > 0, abs(source - sampleRate) > 1 {
            return (1, tr("Le morceau est en ") + Self.khz(source) + tr(" mais la sortie tourne à ") + Self.khz(sampleRate) + tr(" : macOS rééchantillonne. Règle la fréquence de la sortie dans « Configuration audio et MIDI »."))
        }
        return (0, tr(audiophile ? "Mirror ne touche pas au son. Rien de détecté qui altère le signal." : "Rien de détecté qui altère le signal. Pour que Mirror ne le retraite jamais, active le mode audiophile."))
    }

    static func khz(_ hz: Double) -> String { String(format: "%g kHz", hz / 1000).replacingOccurrences(of: ".", with: ",") }

    /// Lit l'état actuel de la sortie par défaut.
    static func read() -> AudioReport {
        var r = AudioReport()
        let device = AppVolume.defaultOutput()
        guard device != 0 else { return r }
        func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
            AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        }
        var name: CFString = "" as CFString
        var size = UInt32(MemoryLayout<CFString>.size)
        var a = address(kAudioObjectPropertyName)
        if AudioObjectGetPropertyData(device, &a, 0, nil, &size, &name) == noErr { r.device = name as String }
        var rate = Float64(0)
        size = UInt32(MemoryLayout<Float64>.size)
        a = address(kAudioDevicePropertyNominalSampleRate)
        if AudioObjectGetPropertyData(device, &a, 0, nil, &size, &rate) == noErr { r.sampleRate = rate }
        // La profondeur : le format physique de la première voie de sortie.
        a = address(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeOutput)
        size = 0
        if AudioObjectGetPropertyDataSize(device, &a, 0, nil, &size) == noErr, size >= 4 {
            var streams = [AudioStreamID](repeating: 0, count: Int(size) / MemoryLayout<AudioStreamID>.size)
            if AudioObjectGetPropertyData(device, &a, 0, nil, &size, &streams) == noErr, let stream = streams.first {
                var format = AudioStreamBasicDescription()
                size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
                var f = address(kAudioStreamPropertyPhysicalFormat)
                if AudioObjectGetPropertyData(stream, &f, 0, nil, &size, &format) == noErr { r.bits = Int(format.mBitsPerChannel) }
            }
        }
        var transport = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        a = address(kAudioDevicePropertyTransportType)
        if AudioObjectGetPropertyData(device, &a, 0, nil, &size, &transport) == noErr {
            switch transport {
            case kAudioDeviceTransportTypeBuiltIn: r.transport = "intégrée"
            case kAudioDeviceTransportTypeUSB: r.transport = "USB"
            case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: r.transport = "Bluetooth"; r.lossyLink = true
            case kAudioDeviceTransportTypeAirPlay: r.transport = "AirPlay"; r.lossyLink = true
            case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: r.transport = "HDMI"
            case kAudioDeviceTransportTypeThunderbolt: r.transport = "Thunderbolt"
            default: r.transport = ""
            }
        }
        var level = Float32(0)
        size = UInt32(MemoryLayout<Float32>.size)
        a = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyScopeOutput)
        if AudioObjectHasProperty(device, &a), AudioObjectGetPropertyData(device, &a, 0, nil, &size, &level) == noErr { r.volume = Double(level) }
        var mute = UInt32(0)
        size = UInt32(MemoryLayout<UInt32>.size)
        a = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput)
        if AudioObjectHasProperty(device, &a), AudioObjectGetPropertyData(device, &a, 0, nil, &size, &mute) == noErr { r.muted = mute != 0 }
        r.mirrorTouches = AppVolume.shared.touching
        return r
    }
}
