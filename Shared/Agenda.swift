import Foundation

struct AgendaPreferences: Codable, Equatable, Sendable {
    var enabled = false
    var hideTitles = false
    /// Nil follows every calendar, including newly added ones. An explicitly
    /// empty set must never be passed to EventKit as "all calendars".
    var selected: Set<String>?
}

struct CalendarChoice: Identifiable, Sendable {
    let id: String
    let title: String
    let color: UInt32
}

struct AgendaEvent: Codable, Equatable, Sendable {
    let title: String?
    let start: Date
    let end: Date
    let allDay: Bool
    let color: UInt32

    init(title: String?, start: Date, end: Date, allDay: Bool, color: UInt32) {
        let clean = title?.split(whereSeparator: \.isWhitespace).joined(separator: " ") ?? ""
        self.title = clean.isEmpty ? nil : String(clean.prefix(120))
        self.start = start
        self.end = max(start, end)
        self.allDay = allDay
        self.color = color
    }

    var label: String { title ?? "Busy" }
    var effectiveEnd: Date { max(end, start.addingTimeInterval(1)) }

    func overlaps(_ interval: DateInterval) -> Bool {
        start < interval.end && effectiveEnd > interval.start
    }

    /// EventKit's all-day end is exclusive. Day boundaries are based on
    /// the display zone and can be 23 or 25 hours apart.
    func occurs(on day: CivilDate, zone: TimeZone) -> Bool {
        overlaps(day.interval(in: zone))
    }

    func removingTitle() -> AgendaEvent {
        AgendaEvent(title: nil, start: start, end: end, allDay: allDay, color: color)
    }

    func timeLabel(at now: Date, zone: TimeZone = .current) -> String {
        let current = CivilDate(local: now, timeZone: zone)
        let eventDay = CivilDate(local: start, timeZone: zone)
        var formatter = Date.FormatStyle(date: .omitted, time: .shortened)
        formatter.timeZone = zone
        let time = start.formatted(formatter)
        if eventDay <= current {
            if allDay { return "All day" }
            return start <= now && now < effectiveEnd ? "Now" : time
        }
        let date = eventDay == current.adding(days: 1) ? "Tomorrow" : eventDay.compact
        return allDay ? "\(date) · All day" : "\(date) · \(time)"
    }

    static func upcoming(_ events: [AgendaEvent], at now: Date, zone: TimeZone) -> [AgendaEvent] {
        let current = CivilDate(local: now, timeZone: zone)
        return events.filter { $0.effectiveEnd > now }.sorted {
            let a = max(current, CivilDate(local: $0.start, timeZone: zone))
            let b = max(current, CivilDate(local: $1.start, timeZone: zone))
            if a != b { return a < b }
            if $0.allDay != $1.allDay { return $0.allDay }
            if $0.start != $1.start { return $0.start < $1.start }
            if $0.end != $1.end { return $0.end < $1.end }
            return $0.label < $1.label
        }
    }
}

extension CivilDate {
    var compact: String { "\(day) \(Self.calendar.shortMonthSymbols[month.month - 1])" }
    func interval(in zone: TimeZone) -> DateInterval {
        var cal = Self.calendar
        cal.timeZone = zone
        return cal.dateInterval(of: .day, for: noon(in: zone))!
    }
}

/// The shared snapshot contains only enough upcoming items for a few
/// widget transitions and a set of busy civil dates. Contacts, calendar
/// names, identifiers, notes, locations and URLs never enter the snapshot.
struct AgendaSnapshot: Codable, Equatable, Sendable {
    let checkedAt: Date
    let zoneID: String
    let events: [AgendaEvent]
    private(set) var busy: Set<CivilDate>

    // An earlier cache may contain a single month without coverage metadata.
    // Never infer that a missing dot in an unqueried month means "free".
    private let coveredMonths: Set<Month>?

    /// Date-only markers cover the visible month and its two available
    /// turns. Avoid the intervening months on a distant selection.
    static func visibleMonths(around selected: Month, today: Month) -> Set<Month> {
        Set((-1...1).map { selected.adding($0) }.filter { $0 >= today && $0.isSelectable })
    }

    init(events: [AgendaEvent], now: Date, zone: TimeZone, hideTitles: Bool, month: Month,
         markedEvents: [AgendaEvent]? = nil, covering months: Set<Month>? = nil) {
        self.checkedAt = now
        self.zoneID = zone.identifier
        let upcoming = AgendaEvent.upcoming(events, at: now, zone: zone)
        self.events = upcoming.prefix(6).map { hideTitles ? $0.removingTitle() : $0 }
        let today = CivilDate(local: now, timeZone: zone)
        let coverage = months ?? [month]
        coveredMonths = coverage
        var marked = Set<CivilDate>()
        for event in markedEvents ?? events {
            let first = max(CivilDate(local: event.start, timeZone: zone), today)
            let last = CivilDate(local: event.effectiveEnd.addingTimeInterval(-0.001), timeZone: zone)
            for target in coverage where first.month <= target && last.month >= target {
                let a = max(first, target.first)
                let b = min(last, target.last)
                guard a <= b else { continue }
                for day in a.day...b.day { marked.insert(CivilDate(target, day)) }
            }
        }
        busy = marked
    }

    func covers(_ month: Month) -> Bool { coveredMonths?.contains(month) == true }

    /// A distant month needs dates only. Keep the original agenda's expiry
    /// and never write a partial result over a newer shared snapshot.
    func includingMarkers(_ days: Set<CivilDate>) -> AgendaSnapshot {
        var copy = self
        copy.busy.formUnion(days)
        return copy
    }

    func fresh(at now: Date, zone: TimeZone) -> Bool {
        zone.identifier == zoneID && checkedAt <= now && now.timeIntervalSince(checkedAt) < 6 * 3600
    }
}

enum AgendaStatus: Sendable { case off, ready, cached, permission, unavailable }

struct AgendaPresentation: Sendable {
    let status: AgendaStatus
    let events: [AgendaEvent]
    let busy: Set<CivilDate>
    let checkedAt: Date?
    static let off = AgendaPresentation(status: .off)
    var enabled: Bool { status != .off }

    init(status: AgendaStatus, snapshot: AgendaSnapshot? = nil,
         at now: Date = Date(), zone: TimeZone = .current, eventLimit: Int = 3) {
        guard status == .ready || status == .cached else {
            self.status = status
            events = []
            busy = []
            checkedAt = nil
            return
        }
        guard let snapshot, snapshot.fresh(at: now, zone: zone) else {
            self.status = .unavailable
            events = []
            busy = []
            checkedAt = nil
            return
        }
        self.status = status
        self.events = eventLimit <= 0 ? [] :
            Array(AgendaEvent.upcoming(snapshot.events, at: now, zone: zone).prefix(min(6, eventLimit)))
        self.busy = snapshot.busy
        self.checkedAt = snapshot.checkedAt
    }
}

struct AgendaCache: Sendable {
    let store: CalendarStore
    private var preferencesFile: URL { store.folder.appendingPathComponent("calendar-options.json") }
    private var snapshotFile: URL { store.folder.appendingPathComponent("calendar-upcoming.json") }

    private func readPreferences() throws -> AgendaPreferences {
        guard FileManager.default.fileExists(atPath: preferencesFile.path) else { return AgendaPreferences() }
        return try JSONDecoder().decode(AgendaPreferences.self, from: Data(contentsOf: preferencesFile))
    }

    func preferences() throws -> AgendaPreferences {
        try store.locked(exclusive: false) { try readPreferences() }
    }

    private func clearLocked() throws {
        if FileManager.default.fileExists(atPath: snapshotFile.path) {
            try FileManager.default.removeItem(at: snapshotFile)
        }
    }

    func configure(_ prefs: AgendaPreferences) throws {
        try store.locked(exclusive: true) {
            try clearLocked()
            try JSONEncoder().encode(prefs).write(to: preferencesFile, options: .atomic)
        }
    }

    func purge() throws {
        try store.locked(exclusive: true) { try clearLocked() }
    }

    func save(_ snapshot: AgendaSnapshot, expected: AgendaPreferences) throws {
        try store.locked(exclusive: true) {
            guard expected.enabled, try readPreferences() == expected,
                  !expected.hideTitles || snapshot.events.allSatisfy({ $0.title == nil }) else {
                throw WidgetProblem.stale
            }
            try JSONEncoder().encode(snapshot).write(to: snapshotFile, options: .atomic)
        }
    }

    func load(at now: Date, zone: TimeZone) -> AgendaSnapshot? {
        try? store.locked(exclusive: true) {
            let prefs = try readPreferences()
            guard prefs.enabled, let data = try? Data(contentsOf: snapshotFile),
                  let snapshot = try? JSONDecoder().decode(AgendaSnapshot.self, from: data),
                  snapshot.fresh(at: now, zone: zone),
                  !prefs.hideTitles || snapshot.events.allSatisfy({ $0.title == nil }) else {
                try clearLocked()
                return nil
            }
            return snapshot
        }
    }
}

/// A widget row is always dated relative to the actual local day. Browsing
/// the month in a second copy of Leafturn cannot advance the agenda.
struct AgendaLine: Identifiable, Sendable {
    let id: Int
    let date: CivilDate
    let dayLabel: String
    let timeLabel: String
    let title: String
    let color: UInt32

    init(event: AgendaEvent, position: Int, at now: Date, zone: TimeZone) {
        id = position
        let today = CivilDate(local: now, timeZone: zone)
        date = max(today, CivilDate(local: event.start, timeZone: zone))
        if date == today {
            dayLabel = "Today"
        } else if date == today.adding(days: 1) {
            dayLabel = "Tomorrow"
        } else {
            dayLabel = "\(CivilDate.calendar.shortWeekdaySymbols[date.weekday - 1]) \(date.compact)"
        }
        if event.allDay {
            timeLabel = "All day"
        } else if event.start <= now && now < event.effectiveEnd {
            timeLabel = "Now"
        } else {
            var style = Date.FormatStyle(date: .omitted, time: .shortened)
            style.timeZone = zone
            timeLabel = event.start.formatted(style)
        }
        title = event.label
        color = event.color
    }
}

extension AgendaPresentation {
    func rows(at now: Date, zone: TimeZone = .current, limit: Int) -> [AgendaLine] {
        events.lazy.filter { $0.effectiveEnd > now }
            .prefix(max(0, min(6, limit))).enumerated().map { index, event in
                AgendaLine(event: event, position: index, at: now, zone: zone)
            }
    }

    var destination: URL {
        switch status {
        case .off, .permission: return Leafturn.calendarURL
        case .ready, .cached, .unavailable: return Leafturn.agendaURL
        }
    }

    var emptyMessage: String {
        switch status {
        case .off: return "Connect Apple Calendar"
        case .permission: return "Check Calendar access"
        case .unavailable: return "Open Leafturn to refresh"
        case .ready, .cached: return "No upcoming events"
        }
    }
}

/// Both agenda sizes reserve all available width for the event list.
struct AgendaLayout: Sendable {
    let scale: Double
    let rowHeight: Double
    let limit: Int
    let headerHeight: Double
    let width: Double
    let height: Double
    let spacious: Bool

    var side: Double { 20 * scale }
    var top: Double { (spacious ? 17 : 13) * scale }
    var contentWidth: Double { width - side * 2 }
    var headerGap: Double { spacious ? 10 * scale : 0 }
    var start: Double { top + headerHeight + headerGap }
    var dayWidth: Double { 72 * scale }
    func capacity(cached: Bool) -> Int {
        !spacious && cached ? 3 : limit
    }

    func eventHeight(count: Int, cached: Bool) -> Double {
        let content = height - 2 * top - (cached ? 18 * scale : 0)
        return min(56 * scale, content / Double(max(1, count)))
    }

    init(width: Double, height: Double) {
        self.width = width
        self.height = height
        let scale = min(width / 344, height / 160)
        self.scale = scale
        let expanded = height > 232 * scale
        spacious = expanded
        limit = expanded ? 6 : 4
        headerHeight = expanded ? 26 * scale : 0
        let chrome = (expanded ? 72 : 26) * scale
        rowHeight = min((expanded ? 55 : 39) * scale, (height - chrome) / Double(limit))
    }
}
