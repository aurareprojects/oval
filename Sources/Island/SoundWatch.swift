import CoreAudio
import Foundation

/// Les apps qui ne s'annoncent pas à macOS (RAW, un aperçu du Finder, QuickTime…) :
/// on écoute simplement leur niveau, sans toucher au son. Un son qui dure : « lecture » ;
/// un silence : « pause ». Elles coupent la musique comme une vidéo.
final class SoundWatch {
    /// Déjà suivies autrement, ou bruits du système qui ne doivent rien couper.
    private static let ignored = ["app.aurare.island", "com.apple.systemsoundserverd", "systemsoundserverd",
                                  "com.apple.audio", "com.apple.accessibility", "com.apple.CoreSpeech",
                                  "com.apple.siri", "com.apple.assistant", "com.apple.notificationcenterui"]
    /// Logiciels de musique et de montage. Ils gardent la carte son ouverte (entrée comprise) même sans rien faire,
    /// et s'arrêtent et repartent sans cesse pendant qu'on travaille.
    static func studio(_ bundle: String) -> Bool {
        ["com.ableton.", "com.apple.logic", "com.blackmagic-design."].contains { bundle.lowercased().hasPrefix($0) }
    }

    static func watches(_ bundle: String) -> Bool {
        !bundle.isEmpty && Player(rawValue: bundle) == nil && bundle != DeezerPilot.bundle
            && !PagePause.browsers.contains(bundle) && !ignored.contains { bundle.hasPrefix($0) }
    }

    /// Les navigateurs s'annoncent pour les vidéos, pas pour un message vocal (Instagram, Slack…) :
    /// on écoute aussi leur son.
    static func listens(_ bundle: String) -> Bool { watches(bundle) || PagePause.browsers.contains(bundle) }

    var onChange: (_ bundle: String, _ playing: Bool) -> Void = { _, _ in }
    private var taps: [String: Any] = [:]           // app -> Tap, tant qu'elle ouvre une sortie
    private var since: [String: Date] = [:]         // début du son en cours
    private var playing = Set<String>()
    private var timer: Timer?

    private var unplugged = false

    /// Ferme toutes les écoutes, jusqu'à `replug`.
    func unplug() {
        unplugged = true
        taps = [:]
        since = [:]
        for bundle in playing { report(bundle, false) }
        timer?.invalidate()
        timer = nil
    }

    func replug() {
        unplugged = false
        update()
    }

    /// À appeler quand les sorties son changent.
    func update() {
        guard #available(macOS 14.2, *), !unplugged else { return }
        let open = AudioOutputs.playingApps().filter(Self.listens)
        for bundle in taps.keys where !open.contains(bundle) {
            taps[bundle] = nil
            since[bundle] = nil
            report(bundle, false)
        }
        // Une app déjà écoutée a pu ouvrir un nouveau processus audio (nouvel onglet…).
        for (bundle, tap) in taps where !((tap as? Tap)?.update(AudioOutputs.processes(of: bundle)) ?? true) {
            taps[bundle] = nil
        }
        for bundle in open where taps[bundle] == nil {
            taps[bundle] = Tap(processes: AudioOutputs.processes(of: bundle),
                               output: AppVolume.defaultOutput(), gain: 1, mute: false)
            OneAtATime.log("écoute de \(bundle) : \(taps[bundle] == nil ? "impossible" : "ouverte")")
        }
        if taps.isEmpty { timer?.invalidate(); timer = nil }
        else if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.listen() }
        }
    }

    private func listen() {
        guard #available(macOS 14.2, *) else { return }
        for (bundle, tap) in taps {
            let silence = (tap as! Tap).silence
            // Navigateur : quelqu'un qui parle fait des blancs entre les mots, on les laisse passer.
            let browser = PagePause.browsers.contains(bundle)
            if silence < 0.25 {
                // Un bip ne compte pas : il faut que ça dure.
                let start = since[bundle] ?? Date()
                since[bundle] = start
                // Plus long dans un navigateur : une sonnerie de notification ne doit rien couper.
                let needed = browser ? 0.8 : 0.6
                if Date().timeIntervalSince(start) > needed { report(bundle, true) }
            } else if silence > (browser ? 1.2 : 0.3) {
                since[bundle] = nil
                report(bundle, false)
            }
        }
    }

    private func report(_ bundle: String, _ on: Bool) {
        guard playing.contains(bundle) != on else { return }
        if on { playing.insert(bundle) } else { playing.remove(bundle) }
        OneAtATime.log("\(bundle) : \(on ? "du son" : "silence")")
        onChange(bundle, on)
    }
}
