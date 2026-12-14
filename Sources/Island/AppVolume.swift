import CoreAudio
import Foundation

/// Volume d'UNE application (YouTube dans Dia, Deezer…), même sur une carte son dont
/// le volume ne se règle pas. Core Audio nous donne le son de l'app (« tap »), la rend
/// muette à la sortie, et nous la rejouons nous-mêmes, plus bas.
/// À 100 % on retire tout : le son ne passe plus par Island.
/// macOS 14.2+. La première fois, macOS demande à enregistrer le son du Mac.
final class AppVolume {
    static let shared = AppVolume()
    private var muted = Set<String>()               // coupées en attendant leur pause
    private var levels: [String: Double] = [:]      // app -> curseur (absent : 100 %)
    private var taps: [String: Any] = [:]           // app -> Tap
    /// Vrai dès que du son nous est parvenu une fois : l'autorisation est donnée.
    private var heard = false
    var onChange: () -> Void = {}

    private init() {
        // Nouveau processus audio (l'app relance son lecteur) ou autre sortie : on rebranche.
        for selector in [kAudioHardwarePropertyProcessObjectList, kAudioHardwarePropertyDefaultOutputDevice] {
            var address = AudioOutputs.address(selector)
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) {
                [weak self] _, _ in self?.apply()
            }
        }
    }

    func level(_ bundle: String) -> Double { levels[bundle] ?? 1 }

    func set(_ level: Double, of bundle: String) {
        levels[bundle] = level >= 0.995 ? nil : max(level, 0)
        apply()
    }

    /// Coupe (ou rend) le son d'une app sans toucher à son curseur.
    func mute(_ bundle: String, _ on: Bool) {
        guard muted.contains(bundle) != on else { return }
        if on { muted.insert(bundle) } else { muted.remove(bundle) }
        apply()
    }

    var mutedApps: Set<String> { muted }

    private func apply() {
        guard #available(macOS 14.2, *) else { return }
        for bundle in Set(levels.keys).union(taps.keys).union(muted) {
            guard let level = muted.contains(bundle) ? 0 : levels[bundle] else { taps[bundle] = nil; continue }
            let processes = AudioOutputs.processes(of: bundle)
            let output = Self.defaultOutput()
            if let tap = taps[bundle] as? Tap, tap.processes == processes, tap.output == output {
                tap.gain = Self.gain(level)
            } else {
                taps[bundle] = nil                  // l'ancien d'abord
                guard !processes.isEmpty,
                      let tap = Tap(processes: processes, output: output, gain: Self.gain(level)) else { continue }
                taps[bundle] = tap
                check(tap, bundle)
            }
        }
    }

    /// Sans l'autorisation, macOS nous donne du silence : l'app serait muette. Si rien
    /// ne nous arrive au premier essai, on lâche tout et le son revient comme avant.
    private func check(_ tap: AnyObject, _ bundle: String) {
        guard #available(macOS 14.2, *), !heard else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self, weak tap] in
            guard let self, let tap = tap as? Tap, (taps[bundle] as? Tap) === tap else { return }
            if tap.heard { heard = true; return }
            // En pause, le silence est normal : on revérifiera.
            guard AudioOutputs.playing(bundle) else { check(tap, bundle); return }
            OneAtATime.log("volume par app : aucun son reçu de \(bundle) (autorisation refusée ?)")
            set(1, of: bundle)
            onChange()
        }
    }

    /// L'oreille n'est pas linéaire : au carré, le milieu du curseur sonne « moitié ».
    private static func gain(_ level: Double) -> Float { Float(level * level) }

    private static func defaultOutput() -> AudioDeviceID {
        var address = AudioOutputs.address(kAudioHardwarePropertyDefaultOutputDevice)
        var device = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return device
    }
}

/// Le branchement d'une app : le tap, une sortie virtuelle qui réunit le tap et la
/// carte son, et la boucle qui recopie l'un vers l'autre.
@available(macOS 14.2, *)
private final class Tap {
    let processes: [AudioObjectID]
    let output: AudioDeviceID
    var gain: Float { get { wanted.pointee } set { wanted.pointee = newValue } }
    var heard: Bool { signal.pointee }

    // Lus et écrits par le fil audio : de simples cases mémoire, sans verrou.
    private let wanted = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    private let current = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    private let signal = UnsafeMutablePointer<Bool>.allocate(capacity: 1)
    private var tap = AudioObjectID(0)
    private var device = AudioObjectID(0)
    private var proc: AudioDeviceIOProcID?

    init?(processes: [AudioObjectID], output: AudioDeviceID, gain: Float) {
        self.processes = processes
        self.output = output
        wanted.initialize(to: gain)
        current.initialize(to: gain)
        signal.initialize(to: false)

        let description = CATapDescription(stereoMixdownOfProcesses: processes)
        description.name = "Island"
        description.isPrivate = true
        description.muteBehavior = .mutedWhenTapped      // muette seulement tant qu'on lit
        guard AudioHardwareCreateProcessTap(description, &tap) == noErr,
              let uid = Self.text(output, kAudioDevicePropertyDeviceUID) else { return nil }
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Island",
            kAudioAggregateDeviceUIDKey: "app.aurare.island." + description.uuid.uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceMainSubDeviceKey: uid,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: uid]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString,
                                               kAudioSubTapDriftCompensationKey: true]],
            kAudioAggregateDeviceTapAutoStartKey: true,
        ]
        guard AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device) == noErr else { return nil }

        // Paire stéréo choisie dans « Configuration audio et MIDI » (1-2 par défaut).
        var pair: [UInt32] = [1, 2]
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyPreferredChannelsForStereo,
                                                 mScope: kAudioDevicePropertyScopeOutput,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(2 * MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(output, &address, 0, nil, &size, &pair)
        let left = Int(pair[0]) - 1, right = Int(pair[1]) - 1

        let wanted = wanted, current = current, signal = signal
        let status = AudioDeviceCreateIOProcIDWithBlock(&proc, device, nil) { _, input, _, out, _ in
            let sources = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            let outputs = UnsafeMutableAudioBufferListPointer(out)
            for buffer in outputs { if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) } }
            // Le tap est la dernière entrée, après celles de la carte son. Stéréo entrelacée.
            guard let source = sources.last, source.mNumberChannels >= 2,
                  let samples = source.mData?.assumingMemoryBound(to: Float32.self) else { return }
            let frames = Int(source.mDataByteSize) / (MemoryLayout<Float32>.size * Int(source.mNumberChannels))
            var first = 0                                   // premier canal du tampon de sortie
            for buffer in outputs {
                let channels = Int(buffer.mNumberChannels)
                defer { first += channels }
                guard let data = buffer.mData?.assumingMemoryBound(to: Float32.self), channels > 0 else { continue }
                let count = min(frames, Int(buffer.mDataByteSize) / (MemoryLayout<Float32>.size * channels))
                for (side, target) in [left, right].enumerated() where target >= first && target < first + channels {
                    var gain = current.pointee
                    for frame in 0..<count {
                        gain += (wanted.pointee - gain) * 0.002       // glisse, sans « clic »
                        let sample = samples[frame * Int(source.mNumberChannels) + side]
                        if sample != 0 { signal.pointee = true }
                        data[frame * channels + target - first] = sample * gain
                    }
                    if side == 1 { current.pointee = gain }
                }
            }
        }
        guard status == noErr, let proc else { return nil }
        closeInputs()
        guard AudioDeviceStart(device, proc) == noErr else { return nil }
    }

    /// La carte son a aussi des micros : on ne les ouvre pas, seule l'entrée du tap sert.
    private func closeInputs() {
        guard let proc else { return }
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyIOProcStreamUsage,
                                                 mScope: kAudioDevicePropertyScopeInput,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr, size > 0 else { return }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: 8)
        defer { raw.deallocate() }
        let usage = raw.assumingMemoryBound(to: AudioHardwareIOProcStreamUsage.self)
        usage.pointee.mIOProc = unsafeBitCast(proc, to: UnsafeMutableRawPointer.self)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, raw) == noErr else { return }
        let count = Int(usage.pointee.mNumberStreams)
        let flags = (raw + MemoryLayout<AudioHardwareIOProcStreamUsage>.offset(of: \.mStreamIsOn)!)
            .assumingMemoryBound(to: UInt32.self)
        for stream in 0..<count { flags[stream] = stream == count - 1 ? 1 : 0 }
        AudioObjectSetPropertyData(device, &address, 0, nil, size, raw)
    }

    private static func text(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = AudioOutputs.address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<CFString?>.size)
        let status = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0)
        }
        return status == noErr ? value?.takeRetainedValue() as String? : nil
    }

    deinit {
        if let proc {
            AudioDeviceStop(device, proc)
            AudioDeviceDestroyIOProcID(device, proc)
        }
        if device != 0 { AudioHardwareDestroyAggregateDevice(device) }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap) }
        wanted.deallocate(); current.deallocate(); signal.deallocate()
    }
}
