import Foundation
import Dispatch
import XCTest
@testable import LeafturnCore

final class StoreTests: XCTestCase {
    private let today = CivilDate(2026, 12, 17)

    private func makeStore() -> CalendarStore {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("Leafturn tests \(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return CalendarStore(folder: folder)
    }

    func testOneStoreForTwoReadersAndRestart() throws {
        let setup = makeStore()
        let widget = CalendarStore(folder: setup.folder)
        XCTAssertEqual(try widget.read(), WidgetState())
        XCTAssertFalse(FileManager.default.fileExists(atPath: widget.file.path))
        let written = try setup.change {
            try $0.tryExamples(on: today)
            $0.sundayFirst = true
            $0.show(today.month.adding(1), on: today)
        }
        XCTAssertEqual(try widget.read(), written)
        let first = try XCTUnwrap(written.ledger.subscriptions.first)
        let next = try XCTUnwrap(first.nextUnpaid(onOrAfter: today))
        let paid = try widget.change { try $0.setPaid(true, id: first.id, on: next, amount: first.amount, currency: .usd) }
        let reopened = try CalendarStore(folder: setup.folder).read()
        XCTAssertEqual(reopened, paid)
        XCTAssertTrue(reopened.sundayFirst)
        XCTAssertEqual(reopened.month(on: today), Month(2027, 1))
        XCTAssertEqual(reopened.ledger.subscriptions.first?.payments.last?.date, next)
    }

    func testEditConcurrentWithWidgetPaymentDoesNotLoseRecord() throws {
        let setup = makeStore()
        let original = Subscription(name: "Study", amount: 800, currency: .usd, first: today, mark: .books)
        try setup.change { try $0.save(original, replacing: nil, currency: .usd) }
        let widget = CalendarStore(folder: setup.folder)
        try widget.change { try $0.setPaid(true, id: original.id, on: today, amount: original.amount, currency: .usd) }
        var draft = original
        draft.amount = 1500
        draft.paused = true
        let edited = try setup.change { try $0.save(draft, replacing: original, currency: .usd) }
        let plan = try XCTUnwrap(edited.ledger.subscriptions.first)
        XCTAssertEqual(plan.amount, 1500)
        XCTAssertEqual(plan.payments, [Payment(date: today, amount: 800, currency: .usd)])
        XCTAssertEqual(plan.renewals(in: today.month).first?.amount, 800)
        XCTAssertTrue(plan.renewals(in: today.month.adding(1)).isEmpty)
        XCTAssertThrowsError(try setup.change { try $0.delete(original) })
        XCTAssertThrowsError(try setup.change { try $0.save(original, replacing: original, currency: .usd) })
        try setup.change { try $0.delete(plan) }
        XCTAssertTrue(try widget.read().ledger.subscriptions.isEmpty)
    }

    func testInvalidFilesAndVersionsRemainUntouched() throws {
        let store = makeStore()
        let original = try store.change { $0.sundayFirst = true }
        let encoded = try JSONEncoder().encode(original)
        var fields = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        fields["format"] = 8
        for bytes in [Data(), Data("unreadable".utf8), try JSONSerialization.data(withJSONObject: fields)] {
            try bytes.write(to: store.file)
            XCTAssertThrowsError(try store.read())
            XCTAssertThrowsError(try store.change { $0.sundayFirst = false })
            XCTAssertEqual(try Data(contentsOf: store.file), bytes)
        }
    }

    func testFailureRollsBackBeforeWrite() throws {
        let store = makeStore()
        let plan = Subscription(name: "Wayside", amount: 99, currency: .usd, first: today)
        let original = try store.change { $0.ledger.subscriptions = [plan] }
        XCTAssertThrowsError(try store.change { $0.ledger.subscriptions.append(plan) })
        XCTAssertThrowsError(try store.change { $0.ledger.subscriptions[0].amount = -2 })
        XCTAssertThrowsError(try store.change { $0.sundayFirst = true; throw WidgetProblem.stale })
        XCTAssertThrowsError(try store.change { try $0.tryExamples(on: today) })
        XCTAssertThrowsError(try store.change { try $0.changeCurrency(to: .vnd); throw WidgetProblem.stale })
        XCTAssertThrowsError(try store.change {
            let duplicate = Payment(date: today, amount: 99, currency: .usd)
            $0.ledger.subscriptions[0].payments = [duplicate, duplicate]
        })
        XCTAssertEqual(try store.read(), original)
    }

    func testExampleRemovalKeepsEditedAndUserPlans() throws {
        let store = makeStore()
        let state = try store.change { try $0.tryExamples(on: today) }
        let original = try XCTUnwrap(state.ledger.subscriptions.first)
        var edit = original
        edit.name = "Manual"
        let myPlan = Subscription(name: "Mine", amount: 100, currency: .usd, first: today)
        let kept = try store.change {
            try $0.save(edit, replacing: original, currency: .usd)
            try $0.save(myPlan, replacing: nil, currency: .usd)
            $0.ledger.removeExamples()
        }
        XCTAssertEqual(kept.ledger.subscriptions.map(\.name), ["Manual", "Mine"])
        XCTAssertFalse(kept.ledger.hasExamples)
    }

    func testDifferentCurrencyCannotSilentlyReinterpretPrices() throws {
        let store = makeStore()
        let draft = Subscription(name: "Lessons", amount: 155_000, currency: .vnd, first: today)
        try store.change { try $0.changeCurrency(to: .vnd) }
        XCTAssertThrowsError(try store.change { try $0.save(draft, replacing: nil, currency: .usd) })
        XCTAssertThrowsError(try store.change { try $0.tryExamples(on: today) })
        let state = try store.change { try $0.save(draft, replacing: nil, currency: .vnd) }
        XCTAssertEqual(CalendarPage(state: state, today: today).headline, Currency.vnd.display(155_000))
    }

    func testParallelSavesDoNotClobberEachOther() throws {
        let store = makeStore()
        let date = today
        // Each iteration opens its own lock file descriptor, just like
        // separate calls from a widget intent and the setup window.
        DispatchQueue.concurrentPerform(iterations: 16) { index in
            let client = CalendarStore(folder: store.folder)
            let plan = Subscription(name: "Plan \(index)", amount: 100, currency: .usd, first: date)
            do {
                try client.change { try $0.save(plan, replacing: nil, currency: .usd) }
            } catch { XCTFail("Save \(index) failed: \(error)") }
        }
        let saved = try store.read()
        XCTAssertEqual(saved.ledger.subscriptions.count, 16)
        XCTAssertEqual(Set(saved.ledger.subscriptions.map(\.name)).count, 16)
        XCTAssertEqual(CalendarPage(state: saved, today: today).headline, "$16.00")
    }

    func testNavigationHintIsTransientAndBackwardCompatible() throws {
        let store = makeStore()
        let now = today.noon()
        let original = try store.change { $0 = WidgetState.preview(on: today) }
        let bytes = try Data(contentsOf: store.file)
        XCTAssertFalse(String(decoding: bytes, as: UTF8.self).contains("lastBrowseAt"))
        XCTAssertFalse(try JSONDecoder().decode(WidgetState.self, from: bytes).recentlyBrowsed(at: now))
        let shown = try store.change {
            $0.navigate(from: today.month, by: 1, on: today, today: today, at: now)
        }
        let reopened = try CalendarStore(folder: store.folder).read()
        XCTAssertEqual(shown, reopened)
        XCTAssertEqual(shown.ledger, original.ledger)
        XCTAssertTrue(shown.recentlyBrowsed(at: now.addingTimeInterval(3)))
        XCTAssertFalse(shown.recentlyBrowsed(at: now.addingTimeInterval(-1)))
        XCTAssertFalse(shown.recentlyBrowsed(at: now.addingTimeInterval(15)))
        let replay = try store.change {
            $0.navigate(from: today.month, by: 1, on: today, today: today, at: now.addingTimeInterval(10))
        }
        XCTAssertEqual(replay, shown)
        let home = try store.change {
            $0.navigate(from: today.month.adding(1), by: 0, on: today, today: today, at: now.addingTimeInterval(10))
        }
        XCTAssertNil(home.selection)
        XCTAssertTrue(home.recentlyBrowsed(at: now.addingTimeInterval(20)))
        XCTAssertEqual(home.ledger, original.ledger)
    }

    #if os(macOS)
    func testNearbyMonthChangesSkipBothServicesEvenWithMissingFX() async throws {
        let store = makeStore()
        let zone = TimeZone(identifier: "Australia/Sydney")!
        let now = today.noon(in: zone)
        let next = today.month.adding(1)
        let prefs = AgendaPreferences(enabled: true)
        let cache = AgendaCache(store: store)
        let event = AgendaEvent(title: "Synthetic event", start: now.addingTimeInterval(60),
                                end: now.addingTimeInterval(120), allDay: false, color: 0x3388EE)
        let outside = AgendaEvent(title: nil, start: next.first.noon(in: zone),
                                  end: next.last.noon(in: zone), allDay: false, color: 0)
        try cache.configure(prefs)
        let data = AgendaSnapshot(events: [event], now: now, zone: zone, hideTitles: false, month: today.month,
                                  markedEvents: [event, outside], covering: [today.month, next])
        try cache.save(data, expected: prefs)
        let original = try store.change {
            $0 = WidgetState.preview(on: today)
            $0.sundayFirst = true
            try $0.changeCurrency(to: .aud)
            $0.navigate(from: today.month, by: 1, on: today, today: today, at: now)
        }
        for rows in [false, true] {
            let inputs = try await WidgetInputs.load(store: store, zone: zone, showsMonth: !rows, showsRows: rows,
                clock: { now }, access: { .allowed },
                readCalendar: { _, _, _, _, _ in XCTFail("Unnecessary EventKit query"); throw WidgetProblem.stale },
                refreshRates: { _, _ in XCTFail("FX must never delay a button") })
            XCTAssertEqual(inputs.status, .ready)
            XCTAssertEqual(inputs.state, original)
            XCTAssertEqual(inputs.snapshot, data)
            XCTAssertEqual(inputs.plan.dates.contains(event.start), rows)
            XCTAssertEqual(inputs.plan.dates.contains(event.end), rows)
            XCTAssertTrue(inputs.plan.dates.contains(today.interval(in: zone).end))
            XCTAssertTrue(inputs.plan.dates.contains(now.addingTimeInterval(6 * 3600)))
            let shown = AgendaPresentation(status: inputs.status, snapshot: inputs.snapshot, at: now,
                                             zone: zone, eventLimit: rows ? 3 : 0)
            if rows {
                XCTAssertEqual(shown.events, [event])
            } else {
                XCTAssertTrue(shown.events.isEmpty)
                let page = CalendarPage(state: inputs.state, today: today, rates: inputs.quotes, at: now, events: shown)
                XCTAssertEqual(page.month, next)
                XCTAssertEqual(page.cells.filter { $0.active && $0.hasEvent }.count, next.count)
                XCTAssertEqual(page.balance.status, .missing)
                XCTAssertEqual(inputs.plan.nextRefresh, now.addingTimeInterval(60))
            }
        }
        XCTAssertEqual(try store.read(), original)
    }

    func testDistantPageFetchesOnlyMarkersAndPreservesTheSharedAgenda() async throws {
        let store = makeStore()
        let zone = TimeZone.current
        let now = today.noon(in: zone)
        let selected = today.month.adding(6)
        let prefs = AgendaPreferences(enabled: true, hideTitles: true, selected: ["Test"])
        let cache = AgendaCache(store: store)
        try cache.configure(prefs)
        let saved = AgendaSnapshot(events: [], now: now.addingTimeInterval(-300), zone: zone,
                                   hideTitles: true, month: today.month)
        try cache.save(saved, expected: prefs)
        try store.change {
            $0.show(selected.adding(-1), on: today)
            $0.navigate(from: selected.adding(-1), by: 1, on: today, today: today, at: now)
        }
        var calls = 0
        let inputs = try await WidgetInputs.load(store: store, zone: zone, showsMonth: true, showsRows: false,
            clock: { now }, access: { .allowed },
            readCalendar: { selection, _, _, month, markersOnly in
                XCTAssertTrue(markersOnly)
                XCTAssertEqual(selection, prefs)
                XCTAssertEqual(month, selected)
                calls += 1
                let event = AgendaEvent(title: nil, start: selected.first.noon(in: zone),
                                        end: selected.last.noon(in: zone), allDay: false, color: 0)
                return AgendaSnapshot(events: [], now: now, zone: zone, hideTitles: true, month: month,
                                      markedEvents: [event])
            }, refreshRates: { _, _ in XCTFail("Unexpected network call") })
        XCTAssertEqual(calls, 1)
        XCTAssertEqual(inputs.snapshot?.busy.count, selected.count)
        XCTAssertEqual(inputs.snapshot?.checkedAt, saved.checkedAt)
        XCTAssertEqual(cache.load(at: now, zone: zone), saved)
        XCTAssertTrue(inputs.snapshot?.events.isEmpty == true)
    }

    func testScheduledRefreshResumesAndRevokedAccessPurgesSnapshot() async throws {
        let store = makeStore()
        let zone = TimeZone.current
        let date = today.noon(in: zone)
        let now = date.addingTimeInterval(30)
        let cache = AgendaCache(store: store)
        try cache.configure(AgendaPreferences(enabled: true))
        try store.change {
            $0 = WidgetState.preview(on: today)
            try $0.changeCurrency(to: .aud)
            $0.navigate(from: today.month, by: 1, on: today, today: today, at: date)
        }
        var requested = false
        var rates = false
        let result = try await WidgetInputs.load(store: store, zone: zone, showsMonth: true, showsRows: false,
            clock: { now }, access: { .allowed },
            readCalendar: { _, _, _, month, markersOnly in
                XCTAssertFalse(markersOnly)
                requested = true
                return AgendaSnapshot(events: [], now: now, zone: zone, hideTitles: false, month: month)
            }, refreshRates: { _, _ in rates = true })
        XCTAssertTrue(requested && rates)
        XCTAssertEqual(result.snapshot, cache.load(at: now, zone: zone))
        XCTAssertEqual(result.status, .ready)
        let denied = try await WidgetInputs.load(store: store, zone: zone, showsMonth: false, showsRows: true,
            clock: { now }, access: { .denied },
            readCalendar: { _, _, _, _, _ in XCTFail("No access"); throw WidgetProblem.stale },
            refreshRates: { _, _ in XCTFail("Agenda has no billing data") })
        XCTAssertEqual(denied.status, .permission)
        XCTAssertNil(denied.snapshot)
        XCTAssertNil(cache.load(at: now, zone: zone))
    }
    #endif
}
