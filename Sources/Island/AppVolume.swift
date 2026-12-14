import AVFoundation
import CoreAudio
import Foundation

/// Volume d'UNE application (YouTube dans Dia, Deezer…), même sur une carte son dont
/// le volume ne se règle pas. Core Audio nous donne le son de l'app (« tap »), la rend
/// muette à la sortie, et nous la rejouons nous-mêmes, plus bas.
/// À 100 % on retire tout : le son ne passe plus par Island.
/// macOS 14.2+. La première fois, macOS demande à enregistrer le son du Mac.
final class AppVolume {
    static let shared = AppVolume()
    private var faded: [String: Double] = [:]       // app -> fondu (absent : plein)
    private var ramps: [String: Timer] = [:]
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

    /// Fondu d'une app vers `target` (0 : coupée, 1 : normal), sans toucher à son curseur.
    func fade(_ bundle: String, to target: Double, over seconds: Double, then: @escaping () -> Void = {}) {
        ramps[bundle]?.invalidate()
        let start = faded[bundle] ?? 1
        let steps = max(Int(seconds / 0.03), 1)
        var step = 0
        ramps[bundle] = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            step += 1
            let value = start + (target - start) * Double(step) / Double(steps)
            faded[bundle] = value > 0.999 ? nil : value
            apply()
            if step >= steps { timer.invalidate(); then() }
        }
    }

    /// Coupe net, ou rend le son tout de suite.
    func mute(_ bundle: String, _ on: Bool) {
        ramps[bundle]?.invalidate()
        guard (faded[bundle] != nil) != on else { return }
        faded[bundle] = on ? 0 : nil
        apply()
    }

    var mutedApps: Set<String> { Set(faded.keys) }

    private func apply() {
        guard #available(macOS 14.2, *) else { return }
        for bundle in Set(levels.keys).union(taps.keys).union(faded.keys) {
            guard levels[bundle] != nil || faded[bundle] != nil else { taps[bundle] = nil; continue }
            let gain = Self.gain(level(bundle) * (faded[bundle] ?? 1))
            let processes = AudioOutputs.processes(of: bundle)
            let output = Self.defaultOutput()
            if let tap = taps[bundle] as? Tap, tap.processes == processes, tap.output == output {
                tap.gain = gain
            } else {
                taps[bundle] = nil                  // l'ancien d'abord
                guard !processes.isEmpty,
                      let tap = Tap(processes: processes, output: output, gain: gain) else { continue }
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

    static func defaultOutput() -> AudioDeviceID {
        var address = AudioOutputs.address(kAudioHardwarePropertyDefaultOutputDevice)
        var device = AudioDeviceID(0), size = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return device
    }
}

/// Le branchement d'une app : le tap, une entrée virtuelle qui ne contient QUE lui
/// (jamais la carte son : ses micros demanderaient l'accès au micro), et, pour régler
/// le volume, une sortie ordinaire qui rejoue le son.
@available(macOS 14.2, *)
final class Tap {
    let processes: [AudioObjectID]
    let output: AudioDeviceID
    var gain: Float { get { wanted.pointee } set { wanted.pointee = newValue } }
    var heard: Bool { signal.pointee }
    /// Depuis combien de secondes l'app n'a produit aucun son.
    var silence: Double {
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        return Double(mach_absolute_time() &- last.pointee) * Double(base.numer) / Double(base.denom) / 1e9
    }

    // Lus et écrits par le fil audio : de simples cases mémoire, sans verrou.
    private static let size = 1 << 15                       // images stéréo en attente
    private let ring = UnsafeMutablePointer<Float>.allocate(capacity: (1 << 15) * 2)
    private let written = UnsafeMutablePointer<Int>.allocate(capacity: 1)
    private let read = UnsafeMutablePointer<Int>.allocate(capacity: 1)
    private let wanted = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    private let current = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    private let signal = UnsafeMutablePointer<Bool>.allocate(capacity: 1)
    private let last = UnsafeMutablePointer<UInt64>.allocate(capacity: 1)
    private var tap = AudioObjectID(0)
    private var device = AudioObjectID(0)
    private var proc: AudioDeviceIOProcID?
    private var engine: AVAudioEngine?

    /// `mute: false` : on écoute seulement, l'app joue comme d'habitude.
    init?(processes: [AudioObjectID], output: AudioDeviceID, gain: Float, mute: Bool = true) {
        self.processes = processes
        self.output = output
        ring.initialize(repeating: 0, count: Self.size * 2)
        written.initialize(to: 0); read.initialize(to: 0)
        wanted.initialize(to: gain); current.initialize(to: gain)
        signal.initialize(to: false); last.initialize(to: 0)

        let description = CATapDescription(stereoMixdownOfProcesses: processes)
        description.name = "Island"
        description.isPrivate = true
        description.muteBehavior = mute ? .mutedWhenTapped : .unmuted   // muette tant qu'on lit
        guard AudioHardwareCreateProcessTap(description, &tap) == noErr else { return nil }
        var aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Island",
            kAudioAggregateDeviceUIDKey: "app.aurare.island." + description.uuid.uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString,
                                               kAudioSubTapDriftCompensationKey: true]],
            kAudioAggregateDeviceTapAutoStartKey: true,
        ]
        // Une horloge matérielle, sans micro : sinon le tap ne rend que des zéros.
        if let clock = Self.clock() {
            aggregate[kAudioAggregateDeviceMainSubDeviceKey] = clock
            aggregate[kAudioAggregateDeviceSubDeviceListKey] = [[kAudioSubDeviceUIDKey: clock]]
        }
        guard AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device) == noErr else { return nil }

        let ring = ring, written = written, signal = signal, last = last, size = Self.size
        let status = AudioDeviceCreateIOProcIDWithBlock(&proc, device, nil) { _, input, _, out, _ in
            for buffer in UnsafeMutableAudioBufferListPointer(out) {
                if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) }
            }
            // Une seule entrée : le tap, en stéréo entrelacée.
            let sources = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            guard let source = sources.last, source.mNumberChannels >= 2,
                  let samples = source.mData?.assumingMemoryBound(to: Float32.self) else { return }
            let channels = Int(source.mNumberChannels)
            let frames = Int(source.mDataByteSize) / (MemoryLayout<Float32>.size * channels)
            for frame in 0..<frames {
                let left = samples[frame * channels], right = samples[frame * channels + 1]
                if abs(left) > 0.0005 || abs(right) > 0.0005 {
                    signal.pointee = true
                    last.pointee = mach_absolute_time()
                }
                let at = (written.pointee + frame) % size * 2
                ring[at] = left
                ring[at + 1] = right
            }
            written.pointee += frames
        }
        guard status == noErr, let proc else { return nil }
        if mute, !startPlayback() { return nil }
        guard AudioDeviceStart(device, proc) == noErr else { return nil }
    }

    /// Une sortie sans entrée (haut-parleurs du MacBook d'abord) : elle ne joue rien.
    private static func clock() -> String? {
        var list = AudioOutputs.address(kAudioHardwarePropertyDevices), size = UInt32(0)
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr else { return nil }
        var devices = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &list, 0, nil, &size, &devices) == noErr else { return nil }
        func streams(_ device: AudioObjectID, _ scope: AudioObjectPropertyScope) -> UInt32 {
            var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: scope, mElement: 0)
            var bytes = UInt32(0)
            AudioObjectGetPropertyDataSize(device, &address, 0, nil, &bytes)
            return bytes / 4
        }
        func number(_ device: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32 {
            var address = AudioOutputs.address(selector), value = UInt32(0), bytes = UInt32(4)
            AudioObjectGetPropertyData(device, &address, 0, nil, &bytes, &value)
            return value
        }
        let silent = devices.filter { streams($0, kAudioObjectPropertyScopeOutput) > 0 && streams($0, kAudioObjectPropertyScopeInput) == 0 }
        let best = silent.first { number($0, kAudioDevicePropertyTransportType) == kAudioDeviceTransportTypeBuiltIn } ?? silent.first
        guard let best else { return nil }
        var address = AudioOutputs.address(kAudioDevicePropertyDeviceUID)
        var value: Unmanaged<CFString>?
        var bytes = UInt32(MemoryLayout<CFString?>.size)
        guard withUnsafeMutablePointer(to: &value, { AudioObjectGetPropertyData(best, &address, 0, nil, &bytes, $0) }) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    /// La sortie ordinaire du Mac (aucune entrée ouverte) rejoue ce que le tap entend.
    private func startPlayback() -> Bool {
        var format = AudioStreamBasicDescription()
        var address = AudioOutputs.address(kAudioTapPropertyFormat)
        var bytes = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        AudioObjectGetPropertyData(tap, &address, 0, nil, &bytes, &format)
        guard let stereo = AVAudioFormat(standardFormatWithSampleRate: format.mSampleRate > 0 ? format.mSampleRate : 44100,
                                         channels: 2) else { return false }
        let ring = ring, written = written, read = read, wanted = wanted, current = current, size = Self.size
        let node = AVAudioSourceNode(format: stereo) { _, _, count, list in
            let outputs = UnsafeMutableAudioBufferListPointer(list)
            let frames = Int(count), ready = written.pointee
            // Trop de retard (pause, reprise…) : on recolle au direct.
            if ready - read.pointee > frames + 4096 || read.pointee > ready { read.pointee = max(ready - frames - 256, 0) }
            var gain = current.pointee
            for frame in 0..<frames {
                gain += (wanted.pointee - gain) * 0.002          // glisse, sans « clic »
                let available = read.pointee < ready
                let at = read.pointee % size * 2
                for (side, buffer) in outputs.enumerated() where side < 2 {
                    buffer.mData?.assumingMemoryBound(to: Float32.self)[frame] = available ? ring[at + side] * gain : 0
                }
                if available { read.pointee += 1 }
            }
            current.pointee = gain
            return noErr
        }
        let engine = AVAudioEngine()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: stereo)
        do { try engine.start() } catch { return false }
        self.engine = engine
        return true
    }

    deinit {
        if let proc {
            AudioDeviceStop(device, proc)
            AudioDeviceDestroyIOProcID(device, proc)
        }
        engine?.stop()
        if device != 0 { AudioHardwareDestroyAggregateDevice(device) }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap) }
        ring.deallocate(); written.deallocate(); read.deallocate()
        wanted.deallocate(); current.deallocate(); signal.deallocate(); last.deallocate()
    }
}
