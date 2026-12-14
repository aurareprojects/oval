import AppKit
import EventKit
import SwiftUI

/// Prochain évènement du Calendrier : une seule minuterie, réglée sur le rappel.
/// L'autorisation n'est demandée que si l'on active la rubrique.
final class Agenda {
    static let store = EKEventStore()
    private unowned let model: IslandModel
    private var timer: Timer?
    private var told = Set<String>()

    init(model: IslandModel) {
        self.model = model
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: Self.store, queue: .main) {
            [weak self] _ in self?.schedule()
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) {
            [weak self] _ in self?.schedule()
        }
        if Settings.shared.calendar && EKEventStore.authorizationStatus(for: .event) == .notDetermined { enable() }
        schedule()
    }

    static var allowed: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    /// Toute la journée : les évènements passés restent, en plus pâle.
    func today() -> [DayEvent] {
        let now = Date()
        let chosen = Self.store.calendars(for: .event).filter { !Settings.shared.hiddenCalendars.contains($0.calendarIdentifier) }
        let start = Calendar.current.startOfDay(for: now)
        guard !chosen.isEmpty, let end = Calendar.current.date(byAdding: .day, value: 1, to: start) else { return [] }
        let match = Self.store.predicateForEvents(withStart: start, end: end, calendars: chosen)
        let time = DateFormatter()
        time.dateFormat = "H:mm"
        return Self.store.events(matching: match).sorted { $0.startDate < $1.startDate }.map { event in
            DayEvent(id: "\(event.calendarItemIdentifier)-\(event.startDate.timeIntervalSince1970)",
                     title: Self.name(event),
                     time: event.isAllDay ? "Toute la journée"
                         : "\(time.string(from: event.startDate)) – \(time.string(from: event.endDate))",
                     color: Color(nsColor: event.calendar.color),
                     past: !event.isAllDay && event.endDate < now,
                     link: URL(string: "ical://ekevent/\(event.calendarItemIdentifier)?method=show&options=more"))
        }
    }

    /// Le titre, ou « Sans titre » s'il est vide ou fait d'espaces et de caractères invisibles.
    private static func name(_ event: EKEvent) -> String {
        let blank = CharacterSet.whitespacesAndNewlines.union(.controlCharacters)
        let text = (event.title ?? "").trimmingCharacters(in: blank)
        return text.isEmpty ? "Sans titre" : text
    }

    func enable() {
        Self.store.requestFullAccessToEvents { [weak self] _, _ in
            DispatchQueue.main.async {
                Settings.shared.objectWillChange.send()
                self?.schedule()
            }
        }
    }

    private var chime: Timer?

    private func scheduleChime() {
        chime?.invalidate()
        chime = nil
        guard Settings.shared.hourlyChime,
              let next = Calendar.current.nextDate(after: Date(), matching: DateComponents(minute: 0, second: 0),
                                                   matchingPolicy: .nextTime) else { return }
        chime = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            NSSound(named: "Tink")?.play()
            self?.scheduleChime()
        }
        RunLoop.main.add(chime!, forMode: .common)
    }

    func schedule() {
        timer?.invalidate()
        timer = nil
        let s = Settings.shared
        scheduleChime()
        guard s.calendar, Self.allowed else { return }
        let now = Date()
        let lead = s.calendarLead * 60
        let chosen = Self.store.calendars(for: .event).filter { !s.hiddenCalendars.contains($0.calendarIdentifier) }
        var next = now.addingTimeInterval(3600)      // au plus tard, on regarde à nouveau dans une heure
        if !chosen.isEmpty {
            let match = Self.store.predicateForEvents(withStart: now, end: now.addingTimeInterval(86_400), calendars: chosen)
            for event in Self.store.events(matching: match).sorted(by: { $0.startDate < $1.startDate })
            where !event.isAllDay && event.startDate > now {
                let key = "\(event.calendarItemIdentifier)-\(event.startDate.timeIntervalSince1970)"
                if told.contains(key) { continue }
                let due = event.startDate.addingTimeInterval(-lead)
                if due > now { next = min(next, due); break }
                told.insert(key)
                let minutes = max(1, Int((event.startDate.timeIntervalSince(now) / 60).rounded()))
                let tint = s.calendarColor ? Color(nsColor: event.calendar.color) : .red
                model.show(Notice(symbol: "calendar", title: Self.name(event), detail: "\(minutes) min",
                                  tint: tint), for: 6, sound: s.calendarSound)
                next = now.addingTimeInterval(10)
                break
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: max(1, next.timeIntervalSince(now)), repeats: false) {
            [weak self] _ in self?.schedule()
        }
    }
}
