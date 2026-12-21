import AppKit
import CoreAudio
import AudioToolbox
import AVFoundation

// Un « branchement » sur le son d'une app : l'écouter, ou le rejouer plus bas (voir AppVolume).

/// Le branchement d'une app : le tap, une entrée virtuelle qui ne contient QUE lui
/// (jamais la carte son : ses micros demanderaient l'accès au micro), et, pour régler
/// le volume, une sortie ordinaire qui rejoue le son.
@available(macOS 14.2, *)
final class Tap {
    private(set) var processes: [AudioObjectID]
    private var description: CATapDescription?
    let output: AudioDeviceID
    var gain: Float { get { wanted.pointee } set { wanted.pointee = newValue } }
    var heard: Bool { signal.pointee }
    /// Le son de l'app passe déjà par nous (environ un dixième de seconde lu).
    var ready: Bool { written.pointee > 4096 }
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
    private let primed = UnsafeMutablePointer<Bool>.allocate(capacity: 1)   // assez d'avance pour jouer
    private let wanted = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    private let current = UnsafeMutablePointer<Float>.allocate(capacity: 1)
    private let signal = UnsafeMutablePointer<Bool>.allocate(capacity: 1)
    private let last = UnsafeMutablePointer<UInt64>.allocate(capacity: 1)
    private var tap = AudioObjectID(0)
    private var device = AudioObjectID(0)
    private var proc: AudioDeviceIOProcID?
    private var engine: AVAudioEngine?
    private var observer: NSObjectProtocol?

    /// `mute: false` : on écoute seulement, l'app joue comme d'habitude.
    /// `others: true` : tout le Mac SAUF ces processus.
    init?(processes: [AudioObjectID], output: AudioDeviceID, gain: Float, mute: Bool = true, others: Bool = false) {
        self.processes = processes
        self.output = output
        ring.initialize(repeating: 0, count: Self.size * 2)
        written.initialize(to: 0); read.initialize(to: 0); primed.initialize(to: false)
        wanted.initialize(to: gain); current.initialize(to: gain)
        signal.initialize(to: false); last.initialize(to: 0)

        // Tap du flux de la sortie, avec toutes ses voies : le mélange stéréo « tout fait »
        // de macOS arrive bien trop bas sur une carte son à 26 voies (22 dB mesurés).
        guard let uid = Self.uid(output) else { return nil }
        let description = others ? CATapDescription(excludingProcesses: processes, deviceUID: uid, stream: 0)
            : CATapDescription(processes: processes, deviceUID: uid, stream: 0)
        let pair = Self.stereoPair(output)
        self.description = description
        description.name = "Mirror"
        description.isPrivate = true
        description.muteBehavior = mute ? .mutedWhenTapped : .unmuted   // muette tant qu'on lit
        guard AudioHardwareCreateProcessTap(description, &tap) == noErr else { return nil }
        var aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Mirror",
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
            let (l, r) = pair.0 < channels && pair.1 < channels ? pair : (0, 1)
            let frames = Int(source.mDataByteSize) / (MemoryLayout<Float32>.size * channels)
            for frame in 0..<frames {
                let left = samples[frame * channels + l], right = samples[frame * channels + r]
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

    /// Rend le son en douceur : l'app rejoue en direct pendant que notre copie s'efface.
    func letGo() {
        if var description {
            description.muteBehavior = .unmuted
            var address = AudioOutputs.address(kAudioTapPropertyDescription)
            AudioObjectSetPropertyData(tap, &address, 0, nil, UInt32(MemoryLayout<CATapDescription>.size), &description)
        }
        gain = 0
    }

    /// Change la liste des processus (pris, ou laissés de côté), sans rien rebrancher.
    /// Faux si macOS refuse : il faut alors rebrancher.
    func update(_ others: [AudioObjectID]) -> Bool {
        if others == processes { return true }
        guard var description else { return false }
        description.processes = others
        var address = AudioOutputs.address(kAudioTapPropertyDescription)
        let status = AudioObjectSetPropertyData(tap, &address, 0, nil, UInt32(MemoryLayout<CATapDescription>.size), &description)
        if status == noErr { processes = others }
        return status == noErr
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
        return best.flatMap(uid)
    }

    private static func uid(_ device: AudioObjectID) -> String? {
        var address = AudioOutputs.address(kAudioDevicePropertyDeviceUID)
        var value: Unmanaged<CFString>?
        var bytes = UInt32(MemoryLayout<CFString?>.size)
        guard withUnsafeMutablePointer(to: &value, { AudioObjectGetPropertyData(device, &address, 0, nil, &bytes, $0) }) == noErr else { return nil }
        return value?.takeRetainedValue() as String?
    }

    /// Les deux voies où la sortie joue la stéréo (comptées à partir de 0).
    private static func stereoPair(_ device: AudioObjectID) -> (Int, Int) {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyPreferredChannelsForStereo,
                                                 mScope: kAudioDevicePropertyScopeOutput,
                                                 mElement: kAudioObjectPropertyElementMain)
        var channels: [UInt32] = [1, 2], bytes = UInt32(8)
        AudioObjectGetPropertyData(device, &address, 0, nil, &bytes, &channels)
        return (max(Int(channels[0]) - 1, 0), max(Int(channels[1]) - 1, 0))
    }

    /// La sortie ordinaire du Mac (aucune entrée ouverte) rejoue ce que le tap entend.
    private func startPlayback() -> Bool {
        // La fréquence de NOTRE entrée virtuelle (celle des données reçues), pas celle
        // annoncée par le tap : les confondre hachait le son (48 kHz lus, 44,1 reçus).
        var rate = 0.0
        var address = AudioOutputs.address(kAudioDevicePropertyNominalSampleRate)
        var bytes = UInt32(MemoryLayout<Double>.size)
        AudioObjectGetPropertyData(device, &address, 0, nil, &bytes, &rate)
        guard let stereo = AVAudioFormat(standardFormatWithSampleRate: rate > 0 ? rate : 44100, channels: 2) else { return false }
        let ring = ring, written = written, read = read, primed = primed, wanted = wanted, current = current, size = Self.size
        let node = AVAudioSourceNode(format: stereo) { _, _, count, list in
            let outputs = UnsafeMutableAudioBufferListPointer(list)
            let frames = Int(count), ready = written.pointee
            // On garde un peu d'avance : deux horloges ne tombent jamais tout à fait juste.
            let target = frames + 1024
            var fill = ready - read.pointee
            if fill < 0 || fill > target + 8192 { read.pointee = max(ready - target, 0); fill = ready - read.pointee }
            if !primed.pointee, fill >= target { primed.pointee = true }
            if primed.pointee, fill < frames { primed.pointee = false }
            // Un peu trop d'avance : on saute un échantillon, inaudible.
            if primed.pointee, fill > target + 1024 { read.pointee += 1 }
            // Pas assez : on en rejoue un, avant de tomber à sec (un trou s'entendrait).
            if primed.pointee, fill < target - 512, read.pointee > 0 { read.pointee -= 1 }
            var gain = current.pointee
            // Pointeurs pris une fois : la boucle par échantillon ne passe plus par les collections Swift (coûteux ici).
            let left = outputs.count > 0 ? outputs[0].mData?.assumingMemoryBound(to: Float32.self) : nil
            let right = outputs.count > 1 ? outputs[1].mData?.assumingMemoryBound(to: Float32.self) : nil
            let goal = wanted.pointee
            var cursor = read.pointee
            let on = primed.pointee
            for frame in 0..<frames {
                gain += (goal - gain) * 0.002          // glisse, sans « clic »
                if on {
                    let at = cursor % size * 2
                    left?[frame] = ring[at] * gain
                    right?[frame] = ring[at + 1] * gain
                    cursor += 1
                } else {
                    left?[frame] = 0
                    right?[frame] = 0
                }
            }
            if on { read.pointee = cursor }
            current.pointee = gain
            return noErr
        }
        let engine = AVAudioEngine()
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: stereo)
        do { try engine.start() } catch { return false }
        self.engine = engine
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange,
                                                          object: engine, queue: .main) { [weak engine] _ in
            if engine?.isRunning == false { AppVolume.shared.rebuild() }
        }
        return true
    }

    deinit {
        if let proc {
            AudioDeviceStop(device, proc)
            AudioDeviceDestroyIOProcID(device, proc)
        }
        if let observer { NotificationCenter.default.removeObserver(observer) }
        engine?.stop()
        if device != 0 { AudioHardwareDestroyAggregateDevice(device) }
        if tap != 0 { AudioHardwareDestroyProcessTap(tap) }
        ring.deallocate(); written.deallocate(); read.deallocate(); primed.deallocate()
        wanted.deallocate(); current.deallocate(); signal.deallocate(); last.deallocate()
    }
}
