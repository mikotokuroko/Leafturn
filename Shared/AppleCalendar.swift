#if os(macOS)
import AppKit
import EventKit
import Foundation

/// EKEventStore is confined to this actor. All values leaving it are local
/// display values. Only the containing app can initiate an access request.
actor AppleCalendar {
    static let shared = AppleCalendar()
    private var source = EKEventStore()

    enum Access: Equatable { case allowed, undecided, denied }

    nonisolated static var access: Access {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: return .allowed
        case .notDetermined: return .undecided
        default: return .denied
        }
    }

    struct Result: Sendable {
        let choices: [CalendarChoice]
        let events: [AgendaEvent]
        let snapshot: AgendaSnapshot
    }

    func reset() { source.reset() }

    private func color(_ calendar: EKCalendar) -> UInt32 {
        guard let raw = calendar.cgColor, let rgb = NSColor(cgColor: raw)?.usingColorSpace(.sRGB) else {
            return 0x3282E3
        }
        func byte(_ component: CGFloat) -> UInt32 {
            UInt32((max(0, min(1, component)) * 255).rounded())
        }
        return (byte(rgb.redComponent) << 16) | (byte(rgb.greenComponent) << 8) | byte(rgb.blueComponent)
    }

    func read(preferences: AgendaPreferences, now: Date, zone: TimeZone, month: Month,
              horizon: Int = 45, includeChoices: Bool = false, focus: CivilDate? = nil,
              markersOnly: Bool = false) throws -> Result {
        guard preferences.enabled, Self.access == .allowed else { throw WidgetProblem.unavailable }
        let all = source.calendars(for: .event)
        let selected = all.filter { preferences.selected?.contains($0.calendarIdentifier) ?? true }
        let choices = includeChoices ? all.map {
            CalendarChoice(id: $0.calendarIdentifier, title: $0.title, color: color($0))
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending } : []
        let today = CivilDate(local: now, timeZone: zone)
        let from = today.interval(in: zone).start
        let until = today.adding(days: min(730, max(1, horizon))).interval(in: zone).start

        func occurrences(from start: Date, to end: Date, datesOnly: Bool = false) -> [AgendaEvent] {
            guard !selected.isEmpty, start < end else { return [] }
            // EventKit expands recurring rules, exceptions and detached instances.
            let predicate = source.predicateForEvents(withStart: start, end: end, calendars: selected)
            return source.events(matching: predicate).compactMap { event in
                guard event.status != .canceled, let start = event.startDate, let end = event.endDate else { return nil }
                if datesOnly {
                    return AgendaEvent(title: nil, start: start, end: end, allDay: event.isAllDay, color: 0)
                }
                guard let calendar = event.calendar else { return nil }
                let title = preferences.hideTitles ? nil : event.title
                return AgendaEvent(title: title, start: start, end: end, allDay: event.isAllDay,
                                   color: color(calendar))
            }
        }

        let visible = AgendaSnapshot.visibleMonths(around: month, today: today.month)
        if markersOnly {
            var marks: [AgendaEvent] = []
            if let first = visible.min(), let last = visible.max() {
                marks = occurrences(from: max(from, first.first.interval(in: zone).start),
                                    to: last.last.interval(in: zone).end, datesOnly: true)
            }
            guard Self.access == .allowed else { throw WidgetProblem.unavailable }
            let snapshot = AgendaSnapshot(events: [], now: now, zone: zone, hideTitles: true,
                                          month: month, markedEvents: marks, covering: visible)
            return Result(choices: [], events: [], snapshot: snapshot)
        }

        let events = occurrences(from: from, to: until)
        // Reuse the existing agenda and fetch only dates beyond it. A
        // distant selection requires at most one extra contiguous range.
        let nearby = min(today.month.adding(2), Month.latest)
        let local = Set((0...2).map { today.month.adding($0) }.filter { $0.isSelectable })
        let coverage = local.union(visible)
        var markedEvents = events
        let through = nearby.last.interval(in: zone).end
        if until < through {
            markedEvents += occurrences(from: until, to: through, datesOnly: true)
        }
        let distant = visible.subtracting(local)
        if let first = distant.min(), let last = distant.max() {
            markedEvents += occurrences(from: max(first.first.interval(in: zone).start, until),
                                        to: last.last.interval(in: zone).end, datesOnly: true)
        }
        guard Self.access == .allowed else { throw WidgetProblem.unavailable }
        let snapshot = AgendaSnapshot(events: events, now: now, zone: zone,
                                      hideTitles: preferences.hideTitles, month: month,
                                      markedEvents: markedEvents, covering: coverage)
        let items: [AgendaEvent]
        if let focus {
            let span = focus.interval(in: zone)
            let days = span.start >= from && span.end <= until ? events : occurrences(from: span.start, to: span.end)
            items = AgendaEvent.upcoming(days.filter { $0.overlaps(span) }, at: span.start, zone: zone)
        } else {
            items = AgendaEvent.upcoming(events, at: now, zone: zone)
        }
        return Result(choices: choices, events: items, snapshot: snapshot)
    }
}
#endif
