import AppKit
import EventKit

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

    func enable() {
        Self.store.requestFullAccessToEvents { [weak self] _, _ in
            DispatchQueue.main.async {
                Settings.shared.objectWillChange.send()
                self?.schedule()
            }
        }
    }

    func schedule() {
        timer?.invalidate()
        timer = nil
        let s = Settings.shared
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
                model.show(Notice(symbol: "calendar", title: event.title ?? "Évènement", detail: "\(minutes) min",
                                  tint: .red), for: 6, sound: s.calendarSound)
                next = now.addingTimeInterval(10)
                break
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: max(1, next.timeIntervalSince(now)), repeats: false) {
            [weak self] _ in self?.schedule()
        }
    }
}
