import CoreAudio
import Foundation

/// Les apps qui ne s'annoncent pas à macOS (RAW, un aperçu dans le Finder…) : on
/// écoute simplement leur niveau, sans toucher au son. Du son : « lecture » ;
/// un silence : « pause ». Elles coupent la musique comme une vidéo.
final class SoundWatch {
    static let apps = ["app.aurare.raw", "com.apple.QuickTimePlayerX", "com.apple.Preview",
                       "com.apple.finder", "org.videolan.vlc"]

    var onChange: (_ bundle: String, _ playing: Bool) -> Void = { _, _ in }
    private var taps: [String: Any] = [:]           // app -> Tap, tant qu'elle ouvre une sortie
    private var playing = Set<String>()
    private var timer: Timer?

    /// À appeler quand les sorties son changent.
    func update(_ outputs: AudioOutputs) {
        guard #available(macOS 14.2, *) else { return }
        for bundle in Self.apps {
            if outputs.sounds(bundle) {
                if taps[bundle] == nil {
                    taps[bundle] = Tap(processes: AudioOutputs.processes(of: bundle),
                                       output: AppVolume.defaultOutput(), gain: 1, mute: false)
                }
            } else {
                taps[bundle] = nil
                report(bundle, false)
            }
        }
        if taps.isEmpty { timer?.invalidate(); timer = nil }
        else if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in self?.listen() }
        }
    }

    private func listen() {
        guard #available(macOS 14.2, *) else { return }
        for (bundle, tap) in taps {
            report(bundle, (tap as! Tap).silence < 0.6)
        }
    }

    private func report(_ bundle: String, _ on: Bool) {
        guard playing.contains(bundle) != on else { return }
        if on { playing.insert(bundle) } else { playing.remove(bundle) }
        onChange(bundle, on)
    }
}
