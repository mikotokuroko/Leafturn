import Foundation
import XCTest
@testable import LeafturnCore

final class MigrationTests: XCTestCase {
    let today = CivilDate(2026, 12, 24)
    let priorID = "0FBAAC0E-C12B-4C7A-815C-67504D3709A3"
    var v1: String {
        """
        {"format":1,"sundayFirst":true,"selection":{"month":"2027-01","chosenOn":"2026-12-24"},
         "ledger":{"version":1,"currency":"JPY","subscriptions":[
            {"id":"\(priorID)","name":"Test","amount":543,"first":"2026-03-18",
             "cycle":"monthly","mark":"code","paused":false,"isExample":false,
             "payments":[{"date":"2026-03-18","amount":441}]}
         ]}}
        """
    }

    func isolated(_ data: Data) throws -> CalendarStore {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = CalendarStore(folder: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        try data.write(to: store.file)
        return store
    }

    private func batch() -> SubscriptionBatch {
        SubscriptionBatch(displayCurrency: .aud, records: [
            .init(name: "Test monthly plan", amount: "2.01", currency: .usd, cycle: .monthly,
                  next: CivilDate(2027, 1, 12), mark: .books),
            .init(name: "Test storage", amount: "1.10", currency: .usd, cycle: .monthly,
                  next: CivilDate(2027, 1, 25), mark: .iCloud),
            .init(name: "Test annual plan", amount: "9.99", currency: .usd, cycle: .yearly,
                  next: CivilDate(2027, 8, 22), mark: .stressWatch)
        ])
    }

    func testReadOnlyMigrationThenIdempotentWriteAndRelaunch() throws {
        let original = Data(v1.utf8)
        let store = try isolated(original)
        let before = try store.read()
        XCTAssertEqual(try Data(contentsOf: store.file), original)
        let existing = try XCTUnwrap(before.ledger.subscriptions.first)
        XCTAssertEqual(existing.id, UUID(uuidString: priorID))
        XCTAssertEqual(existing.amount, 543)
        XCTAssertEqual(existing.currency, .jpy)
        XCTAssertEqual(existing.payments, [Payment(date: CivilDate(2026, 3, 18), amount: 441, currency: .jpy)])
        let writer = try store.change { state in
            XCTAssertEqual(try batch().apply(to: &state, on: today), 3)
        }
        XCTAssertEqual(try Data(contentsOf: store.folder.appendingPathComponent("before-currencies-v1.json")), original)
        let data = try Data(contentsOf: store.file)
        let reopened = CalendarStore(folder: store.folder)
        let state = try reopened.read()
        XCTAssertEqual(state, writer)
        XCTAssertEqual(state.ledger.subscriptions.first, existing)
        XCTAssertTrue(state.sundayFirst)
        XCTAssertEqual(state.selection, before.selection)
        XCTAssertEqual(state.ledger.currency, .aud)
        XCTAssertEqual(state.ledger.subscriptions[3].nextUnpaid(onOrAfter: today), CivilDate(2027, 8, 22))
        XCTAssertEqual(state.ledger.subscriptions[3].nextUnpaid(onOrAfter: CivilDate(2027, 9, 1)), CivilDate(2028, 8, 22))
        XCTAssertEqual(state.ledger.subscriptions[1].nextUnpaid(onOrAfter: CivilDate(2027, 1, 13)), CivilDate(2027, 2, 12))
        _ = try reopened.change { value in
            XCTAssertEqual(try batch().apply(to: &value, on: today), 0)
        }
        XCTAssertEqual(try Data(contentsOf: store.file), data)
        let page = CalendarPage(state: try store.read(), today: today)
        XCTAssertEqual(page.month, Month(2027, 1))
        XCTAssertEqual(state.ledger.subscriptions.count, 4)
        XCTAssertEqual(page.cells.compactMap(\.sticker).map(\.mark), [.books, .code, .iCloud])
        XCTAssertEqual(state.ledger.subscriptions.last?.mark, .stressWatch)
        XCTAssertEqual(page.balance.status, .missing)
        XCTAssertEqual(page.cells.compactMap(\.sticker).count, 3)
    }

    func testUnknownCurrenciesAndAmbiguousVersionsNeverWrite() throws {
        for raw in [v1.replacingOccurrences(of: "\"currency\":\"JPY\",", with: ""),
                    v1.replacingOccurrences(of: "JPY", with: "???"),
                    v1.replacingOccurrences(of: "\"amount\":441", with: "\"amount\":441,\"currency\":\"USD\""),
                    v1.replacingOccurrences(of: "\"version\":1", with: "\"version\":2"),
                    v1.replacingOccurrences(of: "\"version\":1", with: "\"version\":9")] {
            let input = Data(raw.utf8)
            let store = try isolated(input)
            XCTAssertThrowsError(try store.read())
            XCTAssertThrowsError(try store.change { try $0.changeCurrency(to: .aud) })
            XCTAssertEqual(try Data(contentsOf: store.file), input)
        }
    }

    func testDuplicateMatchAndPartialConflictSafelyAbort() throws {
        var state = WidgetState()
        let original = Subscription(name: "Archive", amount: 110, currency: .usd,
                                    first: CivilDate(2026, 1, 25), mark: .iCloud,
                                    payments: [Payment(date: CivilDate(2026, 12, 25), amount: 110, currency: .usd)])
        state.ledger.subscriptions = [original]
        let added = try batch().apply(to: &state, on: today)
        XCTAssertEqual(added, 2)
        guard state.ledger.subscriptions.count == 3 else { return XCTFail("Unexpected count") }
        XCTAssertEqual(state.ledger.subscriptions[0], original)
        state.ledger.subscriptions[0].paused = true
        state.ledger.subscriptions.removeLast(2)
        let before = state
        XCTAssertThrowsError(try batch().apply(to: &state, on: today))
        XCTAssertEqual(before, state)
    }

    func testCalendarNeverInfersPlansAndIncludesFutureFirstDates() throws {
        var state = WidgetState()
        let empty = CalendarPage(state: state, today: today)
        XCTAssertTrue(empty.cells.compactMap(\.sticker).isEmpty)
        XCTAssertFalse(empty.caption.lowercased().contains("add"))
        try batch().apply(to: &state, on: today)
        let actual = CalendarPage(state: state, today: today)
        XCTAssertEqual(state.ledger.subscriptions.compactMap { $0.nextUnpaid(onOrAfter: today) }, batch().records.map(\.next))
        XCTAssertEqual(actual.headline, "A$0.00")
        XCTAssertTrue(actual.cells.allSatisfy { $0.sticker == nil })
        state.show(Month(2027, 1), on: today)
        let first = CalendarPage(state: state, today: today)
        XCTAssertEqual(first.cells.compactMap(\.sticker).map(\.amount), [201, 110])
        XCTAssertNil(first.balance.minor)
        XCTAssertFalse(first.cells.contains { $0.sticker?.mark == .stressWatch })
        state.show(Month(2027, 8), on: today)
        let august = CalendarPage(state: state, today: today)
        XCTAssertEqual(august.cells.first { $0.sticker?.mark == .stressWatch }?.day, CivilDate(2027, 8, 22))
    }
}
