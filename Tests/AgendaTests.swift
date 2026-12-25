import Foundation
import XCTest
@testable import LeafturnCore

final class AgendaTests: XCTestCase {
    let zone = TimeZone(identifier: "Australia/Sydney")!
    let autumn = CivilDate(2027, 4, 4)
    let spring = CivilDate(2027, 10, 3)
    func event(_ start: Date, _ end: Date, allDay: Bool = false, name: String? = "Synthetic appointment") -> AgendaEvent {
        AgendaEvent(title: name, start: start, end: end, allDay: allDay, color: 0x3366CC)
    }

    func testAllDayExclusiveEndAndLocalDST() {
        XCTAssertEqual(autumn.interval(in: zone).duration, 25 * 3600)
        XCTAssertEqual(spring.interval(in: zone).duration, 23 * 3600)
        for day in [autumn, spring] {
            let span = day.interval(in: zone)
            let meeting = event(span.start, span.end, allDay: true)
            XCTAssertTrue(meeting.occurs(on: day, zone: zone))
            XCTAssertFalse(meeting.occurs(on: day.adding(days: -1), zone: zone))
            XCTAssertFalse(meeting.occurs(on: day.adding(days: 1), zone: zone))
            XCTAssertEqual(meeting.timeLabel(at: day.noon(in: zone), zone: zone), "All day")
            XCTAssertTrue(AgendaEvent.upcoming([meeting], at: span.end, zone: zone).isEmpty)
        }
    }

    func testPastCurrentOvernightRecurringAndMultiDay() {
        let now = autumn.noon(in: zone)
        let end = autumn.interval(in: zone).end
        let allDay = event(autumn.interval(in: zone).start, end, allDay: true)
        let ended = event(now.addingTimeInterval(-3600), now)
        let ongoing = event(now.addingTimeInterval(-120), now.addingTimeInterval(120))
        let overnight = event(end.addingTimeInterval(-600), end.addingTimeInterval(600))
        let repeatOne = event(autumn.adding(days: 7).noon(in: zone), autumn.adding(days: 7).noon(in: zone).addingTimeInterval(900))
        let repeatTwo = event(autumn.adding(days: 14).noon(in: zone), autumn.adding(days: 14).noon(in: zone).addingTimeInterval(900))
        let events = [ended, repeatTwo, repeatOne, ongoing, overnight, allDay]
        let next = AgendaEvent.upcoming(events, at: now, zone: zone)
        XCTAssertEqual(next, [allDay, ongoing, overnight, repeatOne, repeatTwo])
        XCTAssertEqual(ongoing.timeLabel(at: now, zone: zone), "Now")
        let mark = AgendaSnapshot(events: events, now: now, zone: zone, hideTitles: false, month: autumn.month)
        XCTAssertEqual(mark.busy.map(\.day).sorted(), [4, 5, 11, 18])
        XCTAssertFalse(mark.fresh(at: now, zone: TimeZone(secondsFromGMT: 0)!))
        let page = CalendarPage(state: WidgetState(), today: autumn, at: now,
            events: AgendaPresentation(status: .ready, snapshot: mark, at: now, zone: zone))
        XCTAssertEqual(page.events.events.count, 3)
        XCTAssertEqual(page.cells.filter(\.hasEvent).map(\.day.day), [4, 5, 11, 18])
        let updates = WidgetUpdates(start: now, zone: zone, agenda: mark, calendarEnabled: true, usesRates: false, rates: nil)
        XCTAssertTrue(updates.dates.contains(ongoing.end))
        XCTAssertTrue(updates.dates.contains(end))
        XCTAssertTrue(updates.dates.contains(now.addingTimeInterval(6 * 3600)))
        XCTAssertEqual(updates.nextRefresh, now.addingTimeInterval(1800))
    }

    func testAgendaCacheMinimizesAndPurgesData() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = CalendarStore(folder: folder)
        let cache = AgendaCache(store: store)
        let now = autumn.noon(in: zone)
        let items = (0..<15).map { i in
            event(now.addingTimeInterval(Double(i * 60)), now.addingTimeInterval(Double(i * 60 + 30)), name: "Meeting \(i)")
        }
        let shown = AgendaSnapshot(events: items, now: now, zone: zone, hideTitles: false, month: autumn.month)
        let hidden = AgendaSnapshot(events: items, now: now, zone: zone, hideTitles: true, month: autumn.month)
        XCTAssertEqual(shown.events.count, 6)
        XCTAssertEqual(hidden.events.first?.label, "Busy")
        XCTAssertFalse(try XCTUnwrap(String(data: JSONEncoder().encode(hidden), encoding: .utf8)).contains("Meeting"))
        XCTAssertFalse(try cache.preferences().enabled)
        let prefs = AgendaPreferences(enabled: true)
        XCTAssertNil(prefs.selected)
        try cache.configure(prefs)
        try cache.save(shown, expected: prefs)
        XCTAssertEqual(cache.load(at: now, zone: zone), shown)
        let privateMode = AgendaPreferences(enabled: true, hideTitles: true, selected: ["demo"])
        try cache.configure(privateMode)
        XCTAssertNil(cache.load(at: now, zone: zone))
        XCTAssertThrowsError(try cache.save(shown, expected: privateMode))
        XCTAssertThrowsError(try cache.save(hidden, expected: prefs))
        try cache.save(hidden, expected: privateMode)
        let later = now.addingTimeInterval(6 * 3600)
        XCTAssertNil(cache.load(at: later, zone: zone))
        XCTAssertTrue(AgendaPresentation(status: .ready, snapshot: shown, at: later, zone: zone).events.isEmpty)
        try cache.configure(AgendaPreferences(enabled: true, selected: []))
        XCTAssertEqual(try cache.preferences().selected, [])
        try cache.configure(AgendaPreferences())
        XCTAssertThrowsError(try cache.save(hidden, expected: privateMode))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.file.path))
    }

    func testTitleFreeDaysCrossMonthEndsAndOldSnapshotsRemainReadable() throws {
        let day = CivilDate(2026, 12, 30)
        let now = day.noon(in: zone)
        let january = day.month.adding(1)
        let february = day.month.adding(2)
        let span = event(day.month.last.interval(in: zone).start, january.first.interval(in: zone).end, allDay: true)
        let dates = AgendaSnapshot(events: [], now: now, zone: zone, hideTitles: true, month: day.month,
                                   markedEvents: [span], covering: [day.month, january, february])
        XCTAssertEqual(dates.busy, [day.month.last, january.first])
        XCTAssertTrue(dates.events.isEmpty)
        XCTAssertTrue(dates.covers(february))
        XCTAssertFalse(dates.covers(february.adding(1)))
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(dates)) as? [String: Any])
        old.removeValue(forKey: "coveredMonths")
        let decoded = try JSONDecoder().decode(AgendaSnapshot.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertTrue(decoded.fresh(at: now, zone: zone))
        XCTAssertEqual(decoded.busy, dates.busy)
        XCTAssertFalse(decoded.covers(january))
    }

    func testDeniedOrDisabledNeverShowsCachedEventTitles() {
        let now = autumn.noon(in: zone)
        let item = event(now, now.addingTimeInterval(600))
        let snapshot = AgendaSnapshot(events: [item], now: now, zone: zone, hideTitles: false, month: autumn.month)
        for mode in [AgendaStatus.off, .permission, .unavailable] {
            let value = AgendaPresentation(status: mode, snapshot: snapshot, at: now, zone: zone)
            XCTAssertTrue(value.events.isEmpty)
            XCTAssertTrue(value.busy.isEmpty)
        }
    }

    func testPreparedDateMarkersCoverOnlyAdjacentSelectableUpcomingMonths() {
        let now = Month(2026, 12)
        XCTAssertEqual(AgendaSnapshot.visibleMonths(around: now, today: now), [now, Month(2027, 1)])
        XCTAssertEqual(AgendaSnapshot.visibleMonths(around: now.adding(-2), today: now), [])
        XCTAssertEqual(AgendaSnapshot.visibleMonths(around: now.adding(2), today: now),
                       [Month(2027, 1), Month(2027, 2), Month(2027, 3)])
        XCTAssertEqual(AgendaSnapshot.visibleMonths(around: .latest, today: now), [Month(2200, 11), .latest])
    }

    func testFirstPageAndScheduledChangesKeepTurnsAndExpiryEntriesAreLightweight() {
        let now = autumn.noon(in: zone)
        let start = now.addingTimeInterval(600)
        let end = now.addingTimeInterval(900)
        let snapshot = AgendaSnapshot(events: [event(start, end)], now: now, zone: zone,
                                      hideTitles: false, month: autumn.month)
        let plan = WidgetUpdates(start: now, zone: zone, agenda: snapshot, calendarEnabled: true,
                                 usesRates: false, rates: nil, browsing: true)
        XCTAssertEqual(plan.dates.filter { plan.prepareNeighbors(at: $0) }, [now, start, end])
        XCTAssertTrue(plan.dates.contains(now.addingTimeInterval(21600)))
        XCTAssertTrue(plan.dates.contains(autumn.interval(in: zone).end))
        XCTAssertFalse(plan.prepareNeighbors(at: autumn.interval(in: zone).end))
    }

    func testMediumUsesRealTodayEvenWhenBrowsingAFutureMonth() throws {
        let now = autumn.noon(in: zone)
        let tomorrow = autumn.adding(days: 1)
        let future = autumn.adding(days: 4)
        let day = autumn.interval(in: zone)
        let active = event(day.start.addingTimeInterval(-300), now.addingTimeInterval(200), name: "Overnight")
        let holiday = event(tomorrow.interval(in: zone).start, tomorrow.interval(in: zone).end,
                            allDay: true, name: "Tomorrow fixture")
        let later = event(future.noon(in: zone), future.noon(in: zone).addingTimeInterval(600), name: "Later")
        let items = [later, holiday, active]
        let snapshot = AgendaSnapshot(events: items, now: now, zone: zone, hideTitles: false, month: autumn.month)
        let presentation = AgendaPresentation(status: .ready, snapshot: snapshot, at: now, zone: zone)
        var state = WidgetState()
        state.show(autumn.month.adding(2), on: autumn)
        let page = CalendarPage(state: state, today: autumn, at: now, events: presentation)
        let rows = page.events.rows(at: now, zone: zone, limit: 3)
        XCTAssertEqual(page.month, Month(2027, 6))
        XCTAssertEqual(rows.map(\.date), [autumn, tomorrow, future])
        XCTAssertEqual(rows.map(\.dayLabel), ["Today", "Tomorrow", "Thu 8 Apr"])
        XCTAssertEqual(rows[0].timeLabel, "Now")
        XCTAssertEqual(rows[1].timeLabel, "All day")
        XCTAssertFalse(rows[2].timeLabel.contains("Apr"))
        XCTAssertEqual(Leafturn.requestedDay(Leafturn.dayURL(rows[0].date)), autumn)
        XCTAssertEqual(presentation.rows(at: active.end, zone: zone, limit: 3).count, 2)
        XCTAssertTrue(page.cells.allSatisfy { !$0.hasEvent })
    }

    func testFamiliesShareEventsWithoutUnneededTitlesOrSubscriptionRows() {
        let now = autumn.noon(in: zone)
        let items = (0..<9).map { index in
            let start = now.addingTimeInterval(Double(index * 900))
            return event(start, start.addingTimeInterval(300), name: "Fixture \(index)")
        }
        let snap = AgendaSnapshot(events: items, now: now, zone: zone, hideTitles: false, month: autumn.month)
        let grid = AgendaPresentation(status: .ready, snapshot: snap, at: now, zone: zone, eventLimit: 0)
        let medium = AgendaPresentation(status: .ready, snapshot: snap, at: now, zone: zone, eventLimit: 4)
        let tall = AgendaPresentation(status: .ready, snapshot: snap, at: now, zone: zone, eventLimit: 6)
        XCTAssertTrue(grid.events.isEmpty)
        XCTAssertTrue(grid.busy.contains(autumn))
        XCTAssertEqual(medium.events.count, 4)
        XCTAssertEqual(tall.events.count, 6)
        XCTAssertEqual(medium.rows(at: now, zone: zone, limit: 4).map(\.title),
                       ["Fixture 0", "Fixture 1", "Fixture 2", "Fixture 3"])
        XCTAssertEqual(tall.rows(at: now, zone: zone, limit: 3).count, 3)
        XCTAssertTrue(tall.rows(at: now, zone: zone, limit: -1).isEmpty)
        XCTAssertEqual(tall.rows(at: now, zone: zone, limit: 99).count, 6)
        let hidden = AgendaSnapshot(events: items, now: now, zone: zone, hideTitles: true, month: autumn.month)
        let cached = AgendaPresentation(status: .cached, snapshot: hidden, at: now, zone: zone)
        XCTAssertTrue(cached.rows(at: now, zone: zone, limit: 3).allSatisfy { $0.title == "Busy" })
        XCTAssertEqual(cached.destination, Leafturn.agendaURL)
        XCTAssertEqual(AgendaPresentation.off.destination, Leafturn.calendarURL)
        XCTAssertEqual(AgendaPresentation(status: .permission).destination, Leafturn.calendarURL)
    }

    func testAgendaOnlyUsesAllFourSlotsIncludingAllDayAndLaterEvents() {
        let now = autumn.noon(in: zone)
        let next = autumn.adding(days: 1)
        let events = [
            event(autumn.interval(in: zone).start, autumn.interval(in: zone).end, allDay: true, name: "Holiday"),
            event(now.addingTimeInterval(-450), now.addingTimeInterval(300), name: "Current"),
            event(next.interval(in: zone).start, next.interval(in: zone).end, allDay: true, name: "Day off"),
            event(next.noon(in: zone), next.noon(in: zone).addingTimeInterval(300), name: "Lunch"),
            event(next.noon(in: zone).addingTimeInterval(600), next.noon(in: zone).addingTimeInterval(900), name: "Later")
        ]
        let snapshot = AgendaSnapshot(events: events, now: now, zone: zone, hideTitles: false, month: autumn.month)
        let layout = AgendaLayout(width: 344, height: 160)
        let value = AgendaPresentation(status: .ready, snapshot: snapshot, at: now, zone: zone, eventLimit: layout.limit)
        let rows = value.rows(at: now, zone: zone, limit: layout.capacity(cached: false))
        XCTAssertEqual(rows.map(\.title), ["Holiday", "Current", "Day off", "Lunch"])
        XCTAssertEqual(rows.map(\.dayLabel), ["Today", "Today", "Tomorrow", "Tomorrow"])
        XCTAssertEqual(rows.map(\.timeLabel).prefix(3), ["All day", "Now", "All day"])
        XCTAssertEqual(value.rows(at: now, zone: zone, limit: layout.capacity(cached: true)).count, 3)
        let advanced = now.addingTimeInterval(301)
        let nextRows = AgendaPresentation(status: .ready, snapshot: snapshot, at: advanced, zone: zone, eventLimit: 4)
        XCTAssertEqual(nextRows.events.last?.label, "Later")
    }

    func testAgendaGeometryFitsMediumAndPortraitCards() {
        for (width, height) in [(278.0, 130.0), (314, 150), (344, 160), (338, 158), (362, 170), (440, 190),
                                (278, 285), (344, 345), (370, 375), (440, 410)] {
            let layout = AgendaLayout(width: width, height: height)
            let unit = layout.scale
            XCTAssertEqual(layout.limit, height > width * 0.7 ? 6 : 4)
            XCTAssertGreaterThanOrEqual(layout.rowHeight, 32 * unit)
            XCTAssertLessThanOrEqual(layout.start + Double(layout.limit) * layout.rowHeight, height - 11 * unit)
            if layout.spacious {
                XCTAssertGreaterThan(layout.contentWidth - layout.dayWidth - 78 * unit, 145 * unit)
            } else {
                XCTAssertEqual(layout.headerHeight, 0)
                XCTAssertGreaterThan(layout.contentWidth - 90 * unit, 210 * unit)
                for cached in [false, true] {
                    for count in 1...layout.capacity(cached: cached) {
                        let row = layout.eventHeight(count: count, cached: cached)
                        let required = 2 * layout.top + row * Double(count) + (cached ? 18 : 0) * unit
                        XCTAssertGreaterThanOrEqual(row, 33 * unit)
                        XCTAssertLessThanOrEqual(required, height + 0.001)
                    }
                }
            }
        }
    }

    func testRenewalAndCalendarEventOnOneDayStayIndependent() throws {
        let now = autumn.noon(in: zone)
        let meeting = event(now, now.addingTimeInterval(3600))
        let snap = AgendaSnapshot(events: [meeting], now: now, zone: zone, hideTitles: false, month: autumn.month)
        let agenda = AgendaPresentation(status: .ready, snapshot: snap, at: now, zone: zone)
        var state = WidgetState()
        let plan = Subscription(name: "Example plan", amount: 230, currency: .usd, first: autumn, mark: .appleMusic)
        state.ledger.subscriptions = [plan]
        let before = CalendarPage(state: state, today: autumn, at: now, events: agenda)
        let date = try XCTUnwrap(before.cells.first { $0.today })
        XCTAssertTrue(date.hasEvent)
        XCTAssertEqual(date.sticker?.mark, .appleMusic)
        try state.setPaid(true, id: plan.id, on: autumn, amount: plan.amount, currency: plan.currency)
        let after = CalendarPage(state: state, today: autumn, at: now, events: agenda)
        XCTAssertTrue(after.cells.contains { $0.today && $0.hasEvent && $0.sticker?.allPaid == true })
        XCTAssertEqual(after.events.rows(at: now, zone: zone, limit: 3).map(\.title), [meeting.label])
        XCTAssertEqual(after.headline, "$0.00")
    }
}
