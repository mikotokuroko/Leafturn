import XCTest
@testable import LeafturnCore

final class ScheduleTests: XCTestCase {
    let today = CivilDate(2026, 12, 17)
    func testReferenceAmountsAndCalendar() throws {
        let ledger = Ledger.example(on: today)
        let dec = MonthSummary(ledger: ledger, month: today.month, today: today)
        XCTAssertEqual(dec.caption, "Remaining this month")
        XCTAssertEqual(dec.open.map(\.date.day), [18,21,24,28])
        XCTAssertEqual(dec.completed.map(\.date.day), [2,6])
        XCTAssertEqual(dec.headline.minor, 5897)
        XCTAssertEqual(dec.total.minor, 7396)
        XCTAssertEqual(dec.headline.formatted, "$58.97")
        let jan = MonthSummary(ledger: ledger, month: today.month.adding(1), today: today)
        XCTAssertEqual(jan.month, Month(2027,1))
        XCTAssertEqual(jan.caption, "Due in January")
        XCTAssertEqual(jan.open.count, 6)
        XCTAssertEqual(jan.headline.minor, 7396)
        XCTAssertEqual(jan.headline.formatted, "$73.96")
        XCTAssertEqual(dec.month.grid()[0], CivilDate(2026,11,30))
        XCTAssertEqual(jan.month.grid()[4], CivilDate(2027,1,1))
        XCTAssertEqual(Month(2027,1).adding(-1), today.month)
    }

    func testMonthMathForSelectableRange() {
        for y in 1900...2200 {
            for m in 1...12 {
                let month = Month(y, m)
                let calendar = CivilDate.calendar
                let expected = calendar.range(of: .day, in: .month, for: month.first.noon(in: calendar.timeZone))!
                XCTAssertEqual(month.count, expected.count)
                for sunday in [false, true] {
                    let dates = month.grid(sundayFirst: sunday)
                    XCTAssertTrue(dates.count == 35 || dates.count == 42)
                    XCTAssertEqual(dates.first?.weekday, sunday ? 1 : 2)
                    XCTAssertEqual(dates.last?.weekday, sunday ? 7 : 1)
                    XCTAssertEqual(dates.filter { $0.month == month }.map(\.day), Array(1...month.count))
                    XCTAssertEqual(Set(dates).count, dates.count)
                }
            }
        }
        XCTAssertEqual(Month(2026, 3).grid().count, 42)
        XCTAssertEqual(Month(2021, 2).grid().count, 35)
    }

    func testNoDriftAcrossShortMonths() {
        let first = CivilDate(2023,1,31)
        for year in 2023...2033 {
            for m in 1...12 {
                let month = Month(year,m)
                XCTAssertEqual(Cycle.monthly.renewals(from: first, in: month), [month.last])
                XCTAssertEqual(Cycle.quarterly.renewals(from: first, in: month), m % 3 == 1 ? [month.last] : [])
            }
        }
        let leap = CivilDate(2024,2,29)
        XCTAssertEqual(Cycle.yearly.renewals(from: leap, in: Month(2025,2)), [CivilDate(2025,2,28)])
        XCTAssertEqual(Cycle.yearly.next(from: leap, onOrAfter: CivilDate(2027,3,1)), CivilDate(2028,2,29))
        XCTAssertEqual(Cycle.monthly.renewals(from: leap, in: Month(2023,2)), [])
        XCTAssertEqual(Cycle.quarterly.next(from: first, onOrAfter: CivilDate(2023,2,1)), CivilDate(2023,4,30))
    }

    func testWeeklyAcrossDSTAndMonthEnds() throws {
        let first = CivilDate(2026, 3, 1)
        XCTAssertEqual(Cycle.weekly.renewals(from: first, in: first.month).map(\.day), [1,8,15,22,29])
        XCTAssertEqual(Cycle.weekly.renewals(from: first, in: Month(2026,4)).map(\.day), [5,12,19,26])
        XCTAssertEqual(Cycle.weekly.next(from: first, onOrAfter: CivilDate(2026,3,30)), CivilDate(2026,4,5))
        XCTAssertEqual(Cycle.weekly.renewals(from: today, in: today.month).map(\.day), [17,24,31])
        for zone in ["America/New_York","Asia/Ho_Chi_Minh","Pacific/Auckland","America/Los_Angeles"] {
            let tz = try XCTUnwrap(TimeZone(identifier: zone))
            for d in [CivilDate(2026,3,8), CivilDate(2026,11,1), today] {
                XCTAssertEqual(CivilDate(local: d.noon(in: tz), timeZone: tz), d)
            }
        }
    }

    func testCadencesMatchBruteForce() throws {
        let first = CivilDate(2024,2,29)
        for cycle in Cycle.allCases {
            let all = (0..<61).flatMap { cycle.renewals(from: first, in: first.month.adding($0)) }
            for delta in stride(from: -2, through: 1440, by: 6) {
                let date = first.adding(days: delta)
                XCTAssertEqual(cycle.next(from: first, onOrAfter: date), all.first { $0 >= date })
            }
        }
    }

    func testCivilDateParsing() throws {
        XCTAssertNil(CivilDate(iso: "2026-02-29"))
        XCTAssertNil(CivilDate(iso: "2026-13-01"))
        XCTAssertNil(CivilDate(iso: "2026-1"))
        XCTAssertNil(CivilDate(iso: "2019-09-00"))
        XCTAssertEqual(CivilDate(iso: "2000-02-29"), CivilDate(2000,2,29))
        let data = try JSONEncoder().encode(today)
        XCTAssertEqual(String(decoding: data, as: UTF8.self), #""2026-12-17""#)
        XCTAssertEqual(try JSONDecoder().decode(CivilDate.self, from: data), today)
    }

    func testStrictAmounts() {
        XCTAssertEqual(Currency.usd.parse("12.99"), 1299)
        XCTAssertEqual(Currency.usd.parse(".5"), 50)
        XCTAssertEqual(Currency.eur.parse(" 42,6 "), 4260)
        XCTAssertEqual(Currency.jpy.parse("1200"), 1200)
        XCTAssertEqual(Currency.vnd.parse("50000"), 50000)
        XCTAssertNil(Currency.jpy.parse("12.5"))
        for s in ["", "0", "-1", "0.00", "1e2", "12x", "1,,5", "1.111", "1,000.20", "1 2", "9999999999999999999999", "$5", "٠١"] {
            XCTAssertNil(Currency.usd.parse(s), s)
        }
        for unit in Currency.allCases {
            for n in [1, 9, 100, 1001, Currency.maximumMinor] {
                XCTAssertEqual(unit.parse(unit.editable(n)), n)
            }
        }
    }
}
