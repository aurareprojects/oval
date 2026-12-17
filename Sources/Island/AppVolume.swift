import AVFoundation
import CoreAudio
import Foundation

/// Le volume général de Island, pour une sortie dont le volume ne se règle pas (carte
/// son à molette) : Core Audio nous donne le son de tout le Mac (« tap »), le rend muet
/// à la sortie, et nous le rejouons plus bas. Sert aussi aux fondus d'une app.
/// Tant que du son tourne, on reste branché, même à 100 % : se brancher ou se débrancher
/// en pleine lecture fait un « clic ». On se retire quand tout s'est tu.
/// macOS 14.2+. La première fois, macOS demande à enregistrer le son du Mac.
final class AppVolume {
    static let shared = AppVolume()
    /// Laissées en direct : logiciels de son et de montage (latence, sorties multiples)
    /// et appels (écho).
    private static let untouched = ["com.ableton.", "com.apple.logic", "com.blackmagic-design.", "com.apple.FaceTime",
                                    "com.apple.avconferenced", "us.zoom.", "com.hnc.Discord", "com.microsoft.teams"]

    /// Curseur du volume général (1 : Island ne touche à rien).
    static let masterChanged = Notification.Name("MirrorMasterVolume")
    var master = UserDefaults.standard.object(forKey: "master") as? Double ?? 1 {
        didSet {
            UserDefaults.standard.set(master, forKey: "master")
            apply()
            NotificationCenter.default.post(name: Self.masterChanged, object: nil)
        }
    }
    /// Mirror est-il dans le chemin du son (un branchement « tap » rejoue le son, plus bas) ? Voir AudioQuality.
    var touching: Bool { !taps.isEmpty || everyone != nil }
    /// Mode audiophile : Mirror ne retraite jamais le son (ni fondu, ni volume général). Réglage « Qualité audio ».
    private var audiophile: Bool { Settings.shared.audiophile }
    private var faded: [String: Double] = [:]       // app -> fondu (absent : plein)
    private var ramps: [String: Timer] = [:]
    /// Fondu de pause demandé par toi : rien ne doit rendre le son avant la pause.
    var holding = Set<String>()
    private var waitingIn: [String: UUID] = [:]     // montées qui attendent le son

    /// Montée en fondu : on coupe, puis on ne monte qu'une fois le son vraiment là
    /// (lancée tout de suite, la montée passait avant le premier son).
    func fadeIn(_ bundle: String, over seconds: Double = 0.6) {
        guard !audiophile else { return }
        ramps[bundle]?.invalidate()
        holding.insert(bundle)
        faded[bundle] = 0
        apply()
        let ticket = UUID()
        waitingIn[bundle] = ticket
        // Après une courte avance : juste après une pause, l'app a encore l'air de jouer.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            self?.when({ self?.hears(bundle) ?? true }) {
                guard let self, self.waitingIn[bundle] == ticket else { return }
                self.fade(bundle, to: 1, over: seconds) { [weak self] in self?.holding.remove(bundle) }
            }
        }
    }

    /// Le son de cette app arrive-t-il, là, maintenant ? (avant notre volume)
    func hears(_ bundle: String) -> Bool {
        if #available(macOS 14.2, *), let tap = taps[bundle] as? Tap { return tap.silence < 0.15 }
        return AudioOutputs.playing(bundle)
    }

    /// Fait `then` dès que la condition est vraie, et au bout de 2 s dans tous les cas.
    func when(_ condition: @escaping () -> Bool, tries: Int = 40, then: @escaping () -> Void) {
        guard tries > 0, !condition() else { return then() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.when(condition, tries: tries - 1, then: then)
        }
    }
    private var taps: [String: Any] = [:]           // app -> Tap
    /// Branchements tout neufs qui ne lisent pas encore leur app (et depuis quand).
    private var joining: [String: Date] = [:]
    private var everyone: Any?                      // Tap de tout le reste
    private var idle: [String: DispatchWorkItem] = [:]  // débrancher une app, après un moment de calme
    private var release: DispatchWorkItem?          // le débrancher, après un moment de calme
    private var checking = false                    // on attend qu'un branchement soit prêt
    private var sweeper: Timer?                     // débranche ce qui ne sert plus, voir `sweep`
    private var settled: [String: Date] = [:]       // app (« » : le général) -> ne sert plus depuis
    private let outputs = AudioOutputs()            // prévient quand une app joue ou se tait

    private init() {
        // Nouveau processus audio, début ou fin de son, autre sortie : on revoit le branchement.
        outputs.onAny = { [weak self] in self?.apply() }
        var address = AudioOutputs.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) {
            [weak self] _, _ in self?.apply()
        }
        DispatchQueue.main.async { self.apply() }
    }

    /// La sortie actuelle a-t-elle son propre volume (casque, haut-parleurs du Mac) ?
    static var macHasVolume: Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                                 mScope: kAudioDevicePropertyScopeOutput,
                                                 mElement: kAudioObjectPropertyElementMain)
        return AudioObjectHasProperty(defaultOutput(), &address)
    }

    /// Fondu d'une app vers `target` (0 : coupée, 1 : normal).
    func fade(_ bundle: String, to target: Double, over seconds: Double, then: @escaping () -> Void = {}) {
        guard !audiophile else { return then() }      // pas de fondu : l'action suit tout de suite
        ramps[bundle]?.invalidate()
        waitingIn[bundle] = nil
        let start = faded[bundle] ?? 1
        let steps = max(Int(seconds / 0.03), 1)
        var step = 0
        // Première descente : l'app n'est pas encore branchée, et la brancher prend un instant.
        // Sans cette attente, le fondu s'entend comme une coupure nette.
        if #available(macOS 14.2, *), taps[bundle] == nil, target < start, AudioOutputs.playing(bundle) {
            faded[bundle] = 0.999
            apply()
            step = -8                              // 8 pas de 30 ms à plein volume avant de descendre
        }
        ramps[bundle] = Timer.scheduledTimer(withTimeInterval: 0.03, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            step += 1
            guard step > 0 else { return }
            let value = start + (target - start) * Double(step) / Double(steps)
            faded[bundle] = value > 0.999 ? nil : value
            apply()
            if step >= steps { timer.invalidate(); then() }
        }
    }

    /// Coupe net, ou rend le son tout de suite.
    func mute(_ bundle: String, _ on: Bool) {
        guard !audiophile else { return }
        if !on && holding.contains(bundle) { return }
        ramps[bundle]?.invalidate()
        guard (faded[bundle] != nil) != on else { return }
        faded[bundle] = on ? 0 : nil
        apply()
    }

    var mutedApps: Set<String> { Set(faded.keys) }

    /// La carte son a changé de réglage (fréquence, tampon) : tout rebrancher.
    func rebuild() {
        unplug()
        replug()
    }

    /// Débranche tout, sans rien rebrancher avant `replug`.
    func unplug() {
        unplugged = true
        taps = [:]
        everyone = nil
        joining = [:]
    }

    func replug() {
        unplugged = false
        apply()
    }
    private var unplugged = false

    /// Chaque branchement coûte cher (7 à 13 % d'un cœur à coreaudiod sur une carte son à 26 voies) et celui
    /// d'une app ne sert QUE pendant un fondu. Fondu fini depuis 3 s : on rend l'app, même si elle joue.
    /// De même, volume général remonté à 100 % : plus rien à rejouer, on lâche le branchement général.
    @available(macOS 14.2, *)
    private func sweep() {
        let now = Date()
        for (bundle, value) in taps {
            guard let tap = value as? Tap, faded[bundle] == nil, !holding.contains(bundle), joining[bundle] == nil,
                  waitingIn[bundle] == nil, ramps[bundle]?.isValid != true else { settled[bundle] = nil; continue }
            guard let since = settled[bundle] else { settled[bundle] = now; continue }
            guard now.timeIntervalSince(since) > 3 else { continue }
            settled[bundle] = nil
            taps[bundle] = nil
            idle.removeValue(forKey: bundle)?.cancel()
            // Volume général en service : c'est lui qui reprend l'app. Sinon elle rejoue en direct.
            if everyone == nil { tap.letGo() } else { tap.gain = 0 }
            apply()
            keepAwhile(tap)
        }
        let full = Self.macHasVolume || master > 0.995
        guard let tap = everyone as? Tap, full, taps.isEmpty, faded.isEmpty else { settled[""] = nil; return }
        guard let since = settled[""] else { settled[""] = now; return }
        guard now.timeIntervalSince(since) > 3 else { return }
        settled[""] = nil
        everyone = nil
        tap.letGo()
        keepAwhile(tap)
        apply()
    }

    /// Un branchement rendu vit encore un instant, le temps que le son ait repris par son nouveau chemin.
    private func keepAwhile(_ tap: AnyObject) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { _ = tap }
    }

    private func apply() {
        guard #available(macOS 14.2, *), !unplugged else { return }
        // On ne regarde que tant qu'il y a des branchements : au repos, aucun minuteur.
        defer {
            if taps.isEmpty && everyone == nil {
                sweeper?.invalidate()
                sweeper = nil
            } else if sweeper == nil {
                sweeper = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.sweep() }
                sweeper?.tolerance = 0.3
            }
        }
        if audiophile {                      // on se retire du chemin du son : plus aucun branchement
            if touching { taps = [:]; everyone = nil; faded = [:]; joining = [:] }
            return
        }
        let output = Self.defaultOutput()
        // Une sortie qui a son volume : c'est lui qui sert, pas le nôtre.
        let general = Self.macHasVolume ? 1 : master
        // Les apps en fondu ont leur propre branchement, et le GARDENT ensuite tant qu'elles
        // ont du son ouvert : passer d'un branchement à l'autre à chaque pause s'entendait.
        var fresh: [(Tap, Float)] = []
        defer { for (tap, gain) in fresh { tap.gain = gain } }   // une fois les autres écartées
        // Un branchement neuf met un instant à lire son app. Retirer l'app du « reste du Mac »
        // avant cela la laissait sortir à PLEIN volume un instant (très fort sous 100 %).
        // Tant qu'il n'est pas prêt, elle reste dans le reste et lui se tait.
        for (bundle, since) in joining where (taps[bundle] as? Tap)?.ready != false || Date().timeIntervalSince(since) > 1 {
            joining[bundle] = nil
        }
        for bundle in Set(taps.keys).union(faded.keys) {
            if faded[bundle] == nil && !AudioOutputs.playing(bundle) {
                if idle[bundle] == nil {
                    let work = DispatchWorkItem { [weak self] in
                        self?.idle[bundle] = nil
                        self?.taps[bundle] = nil
                        self?.apply()
                    }
                    idle[bundle] = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: work)
                }
            } else {
                idle.removeValue(forKey: bundle)?.cancel()
            }
            let processes = AudioOutputs.processes(of: bundle)
            let gain = Self.gain(general * (faded[bundle] ?? 1))
            if let tap = taps[bundle] as? Tap, tap.output == output, !processes.isEmpty, tap.update(processes) {
                tap.gain = joining[bundle] == nil ? gain : 0
            } else {
                taps[bundle] = nil                  // l'ancien d'abord
                // Muet au départ : sinon on s'entendrait deux fois, le temps d'écarter l'app du reste.
                if !processes.isEmpty, let tap = Tap(processes: processes, output: output, gain: 0) {
                    taps[bundle] = tap
                    if everyone == nil { fresh.append((tap, gain)) }
                    else { joining[bundle] = Date() }
                }
            }
        }
        // Tout le reste du Mac.
        let own = Self.ownProcess()
        var apart = AudioOutputs.processes { names in
            names.contains { (taps[$0] != nil || faded[$0] != nil) && joining[$0] == nil } || names.contains { name in Self.untouched.contains { name.hasPrefix($0) } }
        }
        // Island d'abord : réécouter notre propre son le doublerait (« phasing »).
        if let own, !apart.contains(own) { apart = (apart + [own]).sorted() }

        if !joining.isEmpty && !checking {
            checking = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in
                self?.checking = false
                self?.apply()
            }
        }

        release?.cancel()
        release = nil
        guard !Self.macHasVolume else { everyone = nil; return }
        // Sous 100 %, branché en permanence : sinon un son qui démarre passerait à plein volume.
        if general > 0.995 {
            // À 100 %, rien à rejouer : on ne se branche pas. Déjà branché : on attend le silence pour partir.
            guard everyone != nil, !AudioOutputs.anyPlaying(except: apart) else { return }
            let work = DispatchWorkItem { [weak self] in self?.everyone = nil }
            release = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: work)
            return
        }
        if let tap = everyone as? Tap, tap.output == output, tap.update(apart) {
            tap.gain = Self.gain(general)
        } else {
            everyone = nil
            everyone = Tap(processes: apart, output: output, gain: Self.gain(general), others: true)
        }
    }

    private static func ownProcess() -> AudioObjectID? {
        var address = AudioOutputs.address(kAudioHardwarePropertyTranslatePIDToProcessObject)
        var pid = getpid(), object = AudioObjectID(0), size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                                UInt32(MemoryLayout<pid_t>.size), &pid, &size, &object)
        return status == noErr && object != 0 ? object : nil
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
            for frame in 0..<frames {
                gain += (wanted.pointee - gain) * 0.002          // glisse, sans « clic »
                let at = read.pointee % size * 2
                for (side, buffer) in outputs.enumerated() where side < 2 {
                    buffer.mData?.assumingMemoryBound(to: Float32.self)[frame] = primed.pointee ? ring[at + side] * gain : 0
                }
                if primed.pointee { read.pointee += 1 }
            }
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
