import AppKit
import IOKit.ps
import SwiftUI

/// Batterie : macOS prévient à chaque changement, rien n'est relu en boucle.
final class BatteryWatch {
    private unowned let model: IslandModel
    private var last: (level: Int, plugged: Bool)?

    init(model: IslandModel) {
        self.model = model
        last = Self.read()
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ context in
            Unmanaged<BatteryWatch>.fromOpaque(context!).takeUnretainedValue().changed()
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        }
        NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) {
            [weak self] _ in self?.lowPowerChanged()
        }
    }

    static func read() -> (level: Int, plugged: Bool)? {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        for source in IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef] {
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let level = d[kIOPSCurrentCapacityKey] as? Int else { continue }
            return (level, d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
        }
        return nil
    }

    private func changed() {
        guard let now = Self.read() else { return }
        defer { last = now }
        let s = Settings.shared
        guard s.battery, let last else { return }
        if now.plugged != last.plugged {
            show(now.plugged ? "En charge" : "Sur batterie", now.level, now.plugged ? .green : .white,
                 now.plugged ? "bolt.fill" : "battery.75percent")
        } else if s.lowWarning, !now.plugged, now.level <= Int(s.lowThreshold), last.level > Int(s.lowThreshold) {
            if s.batterySound { NSSound(named: "Tink")?.play() }
            show("Batterie faible", now.level, .red, "battery.25percent")
        }
    }

    private func lowPowerChanged() {
        let s = Settings.shared
        guard s.battery, s.lowPowerNotice, let now = Self.read() else { return }
        let on = ProcessInfo.processInfo.isLowPowerModeEnabled
        show(on ? "Économie" : "Normal", now.level, on ? .yellow : .white, on ? "leaf.fill" : "bolt.fill")
    }

    private func show(_ title: String, _ level: Int, _ tint: Color, _ symbol: String) {
        let s = Settings.shared
        model.show(Notice(symbol: symbol, title: s.batteryHideLabel ? "" : title,
                          detail: s.batteryHidePercent ? "" : "\(level) %", tint: tint),
                   for: s.batteryDuration, sound: false)
    }
}
