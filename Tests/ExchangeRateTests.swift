import Foundation
import XCTest
@testable import LeafturnCore

final class ExchangeRateTests: XCTestCase {
    private let day = CivilDate(2027, 1, 4)
    private var now: Date { day.noon(in: ReferenceRates.marketZone) }
    private var xml: String {
        """
        <gesmes:Envelope xmlns:gesmes="http://www.gesmes.org/xml/2002-08-01"
          xmlns="http://www.ecb.int/vocabulary/2002-08-01/eurofxref">
          <gesmes:Sender><gesmes:name>European Central Bank</gesmes:name></gesmes:Sender>
          <Cube><Cube time="2027-01-04">
            <Cube currency="USD" rate="1.2"/><Cube currency="AUD" rate="1.8"/>
            <Cube currency="JPY" rate="150"/><Cube currency="CHF" rate="0.96"/>
          </Cube></Cube>
        </gesmes:Envelope>
        """
    }

    private func fixture() throws -> ReferenceRates { try ReferenceRates.parse(Data(xml.utf8), now: now) }

    func testWidgetFooterLabelsKeepEstimatesWithoutRepeatingMonth() throws {
        let rates = try fixture()
        var state = WidgetState()
        state.ledger.currency = .aud
        state.ledger.subscriptions = [Subscription(name: "Fixture", amount: 200, currency: .usd,
                                                   first: day.adding(days: -40), mark: .chatGPT)]
        for offset in [-1, 0, 1] {
            state.show(day.month.adding(offset), on: day)
            let page = CalendarPage(state: state, today: day, rates: rates, at: now)
            XCTAssertEqual(page.footerLabel, offset < 0 ? "Est. total" : "Est. due")
            XCTAssertEqual(page.headline, "≈ A$3.00")
            let missing = CalendarPage(state: state, today: day, at: now)
            XCTAssertEqual(missing.footerLabel, "AUD")
            XCTAssertEqual(missing.headline, "Rate unavailable")
        }
    }

    #if os(macOS)
    func testPageTurnKeepsFreshEstimatesAndSuppressesExpiredRatesWithoutDownloading() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = CalendarStore(folder: root)
        let zone = ReferenceRates.marketZone
        let cache = RateCache(store: store)
        let reference = try fixture()
        _ = try await cache.refresh(now: now, download: { reference })
        try store.change {
            $0.ledger = Ledger(currency: .aud, subscriptions: [
                Subscription(name: "Foreign fixture", amount: 399, currency: .usd, first: day, mark: .appleMusic)])
        }
        for daysLater in [0, 5] {
            let date = day.adding(days: daysLater)
            let instant = date.noon(in: zone)
            try store.change {
                $0.navigate(from: date.month, by: 1, on: date, today: date, at: instant)
            }
            let inputs = try await WidgetInputs.load(store: store, zone: zone, showsMonth: true, showsRows: false,
                clock: { instant }, access: { .denied },
                readCalendar: { _, _, _, _, _ in XCTFail("Calendar disabled"); throw WidgetProblem.unavailable },
                refreshRates: { _, _ in XCTFail("Month change attempted a download") })
            let page = CalendarPage(state: inputs.state, today: date, rates: inputs.quotes, at: instant)
            XCTAssertEqual(page.month, date.month.adding(1))
            if daysLater == 0 {
                XCTAssertEqual(page.footerLabel, "Est. due")
                XCTAssertEqual(page.headline, "≈ A$5.99")
                XCTAssertTrue(inputs.plan.dates.contains(day.adding(days: 5).interval(in: zone).start))
            } else {
                XCTAssertEqual(page.balance.status, .stale)
                XCTAssertNil(page.balance.minor)
                XCTAssertEqual(page.footerLabel, "AUD")
                XCTAssertEqual(inputs.plan.nextRefresh, instant.addingTimeInterval(60))
            }
        }
    }
    #endif

    func testCrossRateDirectionFractionalAndZeroDecimalCurrencies() throws {
        let rates = try fixture()
        XCTAssertEqual(rates.quote(from: .usd, to: .aud), Decimal(string: "1.5"))
        XCTAssertEqual(rates.quote(from: .eur, to: .usd), Decimal(string: "1.2"))
        XCTAssertTrue(try XCTUnwrap(rates.quoteLabel(from: .usd, to: .aud)).hasPrefix("1 USD ≈ 1.5"))
        let aud = PriceConverter(display: .aud, rates: rates, now: now)
        XCTAssertEqual(aud.total([.usd: 1]).minor, 2)
        XCTAssertEqual(aud.total([.usd: 2]).minor, 3)
        XCTAssertEqual(aud.total([.aud: 1000, .usd: 398, .jpy: 100]).minor, 1717)
        XCTAssertEqual(aud.total([.aud: 1000]).status, .exact)
        XCTAssertEqual(aud.total([.usd: 1]).status, .estimate)
        let yen = PriceConverter(display: .jpy, rates: rates, now: now)
        XCTAssertEqual(yen.total([.usd: 100]).minor, 125)
        XCTAssertEqual(yen.total([.usd: 2]).minor, 3)
        XCTAssertEqual(aud.total([:]).formatted, "A$0.00")
    }

    func testNeverShowsPartialTotalsOrStaleAmounts() throws {
        let rates = try fixture()
        let prices: [Currency: Decimal] = [.usd: 399, .aud: 15000]
        XCTAssertNil(PriceConverter(display: .aud, rates: nil, now: now).total(prices).minor)
        XCTAssertEqual(PriceConverter(display: .aud, rates: nil, now: now).total([.aud: 2]).minor, 2)
        let expiry = day.adding(days: 5).interval(in: ReferenceRates.marketZone).start
        let old = PriceConverter(display: .aud, rates: rates, now: expiry)
        XCTAssertTrue(rates.stale(at: expiry))
        XCTAssertFalse(rates.stale(at: expiry.addingTimeInterval(-1)))
        XCTAssertEqual(old.total(prices).status, .stale)
        XCTAssertNil(old.total(prices).minor)
        XCTAssertNil(PriceConverter(display: .aud, rates: rates, now: now).total([.aud: 99, .vnd: 200]).minor)
        XCTAssertEqual(old.total([.aud: 100]).minor, 100)
        let schedule = WidgetUpdates(start: now, zone: TimeZone(secondsFromGMT: 0)!, agenda: nil,
                                     calendarEnabled: false, usesRates: true, rates: rates)
        XCTAssertTrue(schedule.dates.contains(expiry))
    }

    func testMalformedAndUntrustedXMLRejected() throws {
        for (old, bad) in [("1.2", "1.2xyz"), ("1.8", "-1"), ("1.2", "0"), ("1.8", "1.2.3"),
                           ("AUD", "USD"), ("2027-01-04", "2027-01-05"), ("2027-01-04", "2027-02-29"),
                           ("European Central Bank", "Other"), ("eurofxref", "other"),
                           ("<gesmes:Envelope", "<!DOCTYPE html><gesmes:Envelope")] {
            let bytes = Data(xml.replacingOccurrences(of: old, with: bad).utf8)
            XCTAssertThrowsError(try ReferenceRates.parse(bytes, now: now), bad)
        }
    }

    func testCacheRetainsLastGoodRatesAndThrottlesRetries() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = CalendarStore(folder: folder)
        let cache = RateCache(store: store)
        let rates = try fixture()
        _ = try await cache.refresh(now: now) { rates }
        let other = RateCache(store: CalendarStore(folder: folder))
        XCTAssertEqual(other.read(at: now), rates)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.file.path))
        _ = try await other.refresh(now: now.addingTimeInterval(1801)) { XCTFail("Fresh rates fetched twice"); return rates }
        do {
            _ = try await cache.refresh(force: true, now: now) { throw RateError.invalid }
            XCTFail("Failure was not propagated")
        } catch RateError.invalid {}
        XCTAssertEqual(cache.read(at: now), rates)
        let earlier = ReferenceRates(date: day.adding(days: -1), fetchedAt: now, unitsPerEuro: rates.unitsPerEuro)
        do {
            _ = try await cache.refresh(force: true, now: now) { earlier }
            XCTFail("Quote moved backwards")
        } catch RateError.outdated {}
        XCTAssertEqual(cache.read(at: now), rates)
    }

    func testPaymentKeepsItsCodeWhenThePlanAndDisplayCurrencyChange() throws {
        var state = WidgetState()
        let initial = Subscription(name: "Test", amount: 200, currency: .usd, first: day)
        try state.save(initial, replacing: nil, currency: .usd)
        try state.setPaid(true, id: initial.id, on: day, amount: initial.amount, currency: .usd)
        var draft = initial
        draft.currency = .jpy
        try state.save(draft, replacing: initial, currency: .jpy)
        try state.changeCurrency(to: .aud)
        let plan = try XCTUnwrap(state.ledger.subscriptions.first)
        XCTAssertEqual(plan.amount, 200)
        XCTAssertEqual(plan.currency, .jpy)
        XCTAssertEqual(plan.payments.first?.currency, .usd)
        XCTAssertEqual(plan.renewals(in: day.month).first?.currency, .usd)
        XCTAssertEqual(plan.renewals(in: day.month.adding(1)).first?.currency, .jpy)
        XCTAssertThrowsError(try state.setPaid(false, id: initial.id, on: day, amount: 200, currency: .jpy))
        let page = CalendarPage(state: state, today: day, at: now)
        XCTAssertEqual(page.balance.status, .exact)
        XCTAssertEqual(page.headline, "A$0.00")
        XCTAssertEqual(page.cells.first(where: { $0.day == day })?.sticker?.currency, .usd)
        let future = MonthSummary(ledger: state.ledger, month: day.month.adding(1), today: day,
                                  rates: try fixture(), at: now)
        XCTAssertEqual(future.headline.minor, 240)
        XCTAssertEqual(future.headline.formatted, "≈ A$2.40")
    }

    func testTotalRoundsOnceAcrossMultiplePlans() throws {
        let plans = (1...2).map { Subscription(name: "Test \($0)", amount: 1, currency: .usd, first: day) }
        let ledger = Ledger(currency: .aud, subscriptions: plans)
        let summary = MonthSummary(ledger: ledger, month: day.month, today: day, rates: try fixture(), at: now)
        XCTAssertEqual(summary.total.minor, 3)
        XCTAssertEqual(summary.outstanding.minor, 3)
        XCTAssertEqual(summary.settled.minor, 0)
    }
}
