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
    static func watches(_ bundle: String) -> Bool {
        !bundle.isEmpty && Player(rawValue: bundle) == nil && bundle != DeezerPilot.bundle
            && !PagePause.browsers.contains(bundle) && !ignored.contains { bundle.hasPrefix($0) }
    }

    var onChange: (_ bundle: String, _ playing: Bool) -> Void = { _, _ in }
    private var taps: [String: Any] = [:]           // app -> Tap, tant qu'elle ouvre une sortie
    private var since: [String: Date] = [:]         // début du son en cours
    private var playing = Set<String>()
    private var timer: Timer?

    /// À appeler quand les sorties son changent.
    func update() {
        guard #available(macOS 14.2, *) else { return }
        let open = AudioOutputs.playingApps().filter(Self.watches)
        for bundle in taps.keys where !open.contains(bundle) {
            taps[bundle] = nil
            since[bundle] = nil
            report(bundle, false)
        }
        for bundle in open where taps[bundle] == nil {
            taps[bundle] = Tap(processes: AudioOutputs.processes(of: bundle),
                               output: AppVolume.defaultOutput(), gain: 1, mute: false)
            OneAtATime.log("écoute de \(bundle) : \(taps[bundle] == nil ? "impossible" : "ouverte")")
        }
        if taps.isEmpty { timer?.invalidate(); timer = nil }
        else if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in self?.listen() }
        }
    }

    private func listen() {
        guard #available(macOS 14.2, *) else { return }
        for (bundle, tap) in taps {
            let silence = (tap as! Tap).silence
            if silence < 0.25 {
                // Un bip ne compte pas : il faut que ça dure.
                let start = since[bundle] ?? Date()
                since[bundle] = start
                if Date().timeIntervalSince(start) > 0.6 { report(bundle, true) }
            } else if silence > 0.45 {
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
