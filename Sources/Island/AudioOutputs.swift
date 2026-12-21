import AppKit
import CoreAudio

/// Quelles applications envoient du son à une sortie du Mac. macOS nous prévient
/// dès que ça change : rien n'est interrogé en boucle.
final class AudioOutputs {
    var onChange: () -> Void = {}
    /// À chaque mouvement, même si la liste était déjà relue (pour SoundWatch).
    var onAny: () -> Void = {}
    private var apps = Set<String>()
    private var watched = Set<AudioObjectID>()
    private var pending = false, follow = false, catchUp = false
    private lazy var listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        // Un navigateur chargé (Instagram, YouTube…) fait parler coreaudiod plusieurs fois par seconde : chaque appel relisait
        // tous les processus audio et saturait Mirror (18/12 : l'îlot et la file devenaient très lents). Au plus une relecture
        // toutes les 0,3 s, et une seule relecture de rattrapage ensuite.
        guard let self else { return }
        // Le premier événement d'une rafale est traité tout de suite (un micro qui s'ouvre coupe la musique sans attendre) ;
        // le reste est regroupé, avec une relecture de rattrapage à la fin.
        guard !pending else { catchUp = true; return }
        pending = true
        moved()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self else { return }
            pending = false
            if catchUp { catchUp = false; moved() }
        }
        // macOS prévient parfois avant que le son ne soit déclaré : on relit un peu après.
        guard !follow else { return }
        follow = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
            self?.follow = false
            self?.moved()
        }
    }

    private func moved() {
        if read() { onChange() }
        onAny()
    }

    init() {
        guard #available(macOS 14.2, *) else { return }
        var list = Self.address(kAudioHardwarePropertyProcessObjectList)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &list, .main, listener)
        read()
    }

    /// Cette app sort-elle du son ? (Avant macOS 14.2 on ne peut pas savoir : oui.)
    func sounds(_ bundle: String) -> Bool {
        guard #available(macOS 14.2, *) else { return true }
        return apps.contains(bundle)
    }

    /// Relit la liste ; vrai si elle a changé.
    @discardableResult func read() -> Bool {
        guard #available(macOS 14.2, *) else { return false }
        var found = Set<String>()
        for process in Self.processes() {
            if watched.insert(process).inserted {
                var output = Self.address(kAudioProcessPropertyIsRunningOutput)
                AudioObjectAddPropertyListenerBlock(process, &output, .main, listener)
                var running = Self.address(kAudioProcessPropertyIsRunning)
                AudioObjectAddPropertyListenerBlock(process, &running, .main, listener)
                var input = Self.address(kAudioProcessPropertyIsRunningInput)      // le micro
                AudioObjectAddPropertyListenerBlock(process, &input, .main, listener)
            }
            guard Self.number(process, kAudioProcessPropertyIsRunningOutput) != 0 else { continue }
            // Les navigateurs jouent par un processus annexe : on remonte à l'app responsable.
            found.formUnion(Self.owners(process))
        }
        defer { apps = found }
        return found != apps
    }

    /// Du son tourne-t-il, en dehors de ces processus ?
    static func anyPlaying(except: [AudioObjectID]) -> Bool {
        guard #available(macOS 14.2, *) else { return false }
        return processes().contains { !except.contains($0) && number($0, kAudioProcessPropertyIsRunningOutput) != 0 }
    }

    /// Les processus audio dont les noms d'app passent le test.
    static func processes(where keep: ([String]) -> Bool) -> [AudioObjectID] {
        processes().filter { keep(owners($0)) }.sorted()
    }

    /// Les apps qui ont une sortie son ouverte, une seule fois chacune (l'app responsable).
    static func playingApps() -> Set<String> {
        guard #available(macOS 14.2, *) else { return [] }
        return Set(processes().filter { number($0, kAudioProcessPropertyIsRunningOutput) != 0 }
            .compactMap { owners($0).first })
    }

    /// Les apps qui écoutent un micro (Oval mis à part : ses « taps » comptent comme une entrée).
    static func recordingApps() -> Set<String> {
        guard #available(macOS 14.2, *) else { return [] }
        let mine = "app.aurare.island"
        return Set(processes().filter { number($0, kAudioProcessPropertyIsRunningInput) != 0 }
            .map { owners($0) }.filter { !$0.contains(mine) }.flatMap { $0 })
    }

    /// Les processus audio d'une app (ses processus annexes compris).
    static func processes(of bundle: String) -> [AudioObjectID] {
        processes().filter { owners($0).contains(bundle) }.sorted()
    }

    /// Les propriétaires d'un processus ne changent pas tant que son pid est le même : on ne les redemande pas (NSRunningApplication et
    /// Core Audio, pour chaque processus de chaque navigateur, à chaque relecture, faisaient monter le processeur par à-coups).
    private static var ownersCache: [AudioObjectID: (pid: pid_t, names: [String])] = [:]

    static func owners(_ process: AudioObjectID) -> [String] {
        guard #available(macOS 14.2, *) else { return [] }
        let pid = pid_t(bitPattern: number(process, kAudioProcessPropertyPID))
        if let hit = ownersCache[process], hit.pid == pid { return hit.names }
        if ownersCache.count > 400 { ownersCache.removeAll() }
        let names = ownersRead(process, pid)
        if !names.isEmpty { ownersCache[process] = (pid, names) }
        return names
    }

    private static func ownersRead(_ process: AudioObjectID, _ pid: pid_t) -> [String] {
        var names = [responsible?(pid) ?? pid, pid].compactMap { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier }
        // Les services cachés (aperçu du Finder…) n'ont que le nom donné par Core Audio.
        var address = address(kAudioProcessPropertyBundleID)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<CFString?>.size)
        if withUnsafeMutablePointer(to: &value, { AudioObjectGetPropertyData(process, &address, 0, nil, &size, $0) }) == noErr,
           let own = value?.takeRetainedValue() as String?, !own.isEmpty { names.append(own) }
        return names
    }

    /// Un processus audio de cette app envoie-t-il du son en ce moment ?
    static func playing(_ bundle: String) -> Bool {
        guard #available(macOS 14.2, *) else { return false }
        return processes(of: bundle).contains { number($0, kAudioProcessPropertyIsRunningOutput) != 0 }
    }

    private typealias Responsible = @convention(c) (pid_t) -> pid_t
    private static let responsible = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        .map { unsafeBitCast($0, to: Responsible.self) }

    static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private static func number(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> UInt32 {
        var wanted = address(selector), value = UInt32(0), size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &wanted, 0, nil, &size, &value) == noErr ? value : 0
    }

    private static func processes() -> [AudioObjectID] {
        guard #available(macOS 14.2, *) else { return [] }
        let system = AudioObjectID(kAudioObjectSystemObject)
        var list = address(kAudioHardwarePropertyProcessObjectList), size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr else { return [] }
        var found = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &list, 0, nil, &size, &found) == noErr else { return [] }
        return found
    }
}
