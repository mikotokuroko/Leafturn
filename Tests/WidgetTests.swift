import Foundation
import XCTest
#if canImport(AppKit)
import AppKit
#endif
@testable import LeafturnCore

final class WidgetTests: XCTestCase {
    func testServiceChoicesNeverAddCharges() throws {
        XCTAssertEqual(Array(Mark.services.prefix(6)).map(\.title),
                       ["ChatGPT", "Claude", "Netflix", "iCloud+", "Apple Music", "Spotify"])
        for service in Mark.services {
            XCTAssertEqual(Mark.matching(service.title), service)
            XCTAssertEqual(Leafturn.requestedService(Leafturn.newURL(service)), service)
            XCTAssertNil(Leafturn.requestedDay(Leafturn.newURL(service)))
            XCTAssertFalse(service.symbol.isEmpty)
        }
        XCTAssertEqual(Mark.matching("  CHATGPT Plus  "), .chatGPT)
        XCTAssertEqual(Mark.matching("Apple music"), .appleMusic)
        XCTAssertEqual(Mark.matching("iCloud"), .iCloud)
        XCTAssertEqual(Mark.matching("Cloud subscription"), .cloud)
        XCTAssertEqual(Mark.matching("Claude Pro"), .claude)
        XCTAssertNil(Mark.matching("Some custom plan"))
        XCTAssertNil(Leafturn.requestedService(Leafturn.newURL(.travel)))
        XCTAssertNil(Leafturn.requestedService(try XCTUnwrap(URL(string:"leafturn-widget://add/chatGPT?price=10"))))
        XCTAssertTrue(WidgetState().ledger.subscriptions.isEmpty)
    }

    #if canImport(AppKit)
    func testOfficialArtworkIsPresentAndDecodable() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let files = Mark.services.compactMap(\.artworkFile)
        XCTAssertEqual(Set(files).count, 9)
        XCTAssertNil(Mark.cloud.artworkFile)
        for file in files {
            let image = try XCTUnwrap(NSImage(contentsOf: root.appendingPathComponent("ServiceArtwork/" + file)))
            XCTAssertGreaterThanOrEqual(image.size.width, 96)
            XCTAssertEqual(image.size.width, image.size.height)
        }
    }

    func testSymbolsAvailableOnThisMac() throws {
        for mark in Mark.allCases {
            XCTAssertNotNil(NSImage(systemSymbolName: mark.symbol, accessibilityDescription: mark.title),
                            "Invalid SF Symbol for \(mark.title)")
        }
    }
    #endif

    let today = CivilDate(2026, 12, 17)

    func testGalleryIsSeparateFromLiveCalendar() throws {
        let blank = WidgetState()
        let live = CalendarPage(state: blank, today: today)
        XCTAssertTrue(live.isEmpty)
        XCTAssertEqual(live.headline, "$0.00")
        XCTAssertTrue(live.cells.compactMap(\.sticker).isEmpty)
        let demo = CalendarPage(state: .preview(on: today), today: today)
        XCTAssertEqual(demo.headline, "$58.97")
        XCTAssertEqual(demo.cells.filter(\.today).map(\.day), [today])
        XCTAssertEqual(demo.cells.compactMap(\.sticker).count, 6)
        XCTAssertEqual(demo.cells.filter { $0.sticker?.allPaid == true }.map(\.day.day), [2, 6])
        XCTAssertEqual(demo.cells.first?.day, CivilDate(2026, 11, 30))
        XCTAssertTrue(blank.ledger.subscriptions.isEmpty)
    }

    func testBrowseAndReplayAndBackHome() {
        var state = WidgetState.preview(on: today)
        state.navigate(from: today.month, by: 1, on: today, today: today)
        let next = CalendarPage(state: state, today: today)
        XCTAssertEqual(next.month, Month(2027, 1))
        XCTAssertEqual(next.headline, "$73.96")
        XCTAssertEqual(next.caption, "Due in January")
        XCTAssertEqual(next.footerLabel, "Due")
        XCTAssertFalse(next.cells.contains(where: \.today))
        state.navigate(from: today.month, by: 1, on: today, today: today)
        XCTAssertEqual(state.month(on: today), next.month)
        state.navigate(from: next.month, by: 0, on: today, today: today)
        XCTAssertNil(state.selection)
        state.navigate(from: today.month, by: -1, on: today, today: today)
        let back = CalendarPage(state: state, today: today)
        XCTAssertEqual(back.caption, "Scheduled in November")
        XCTAssertEqual(back.footerLabel, "Total")
        XCTAssertEqual(back.headline, "$73.96")
        XCTAssertEqual(state.month(on: today.adding(days: 1)), today.month)
        XCTAssertEqual(state.month(on: CivilDate(2027, 1, 1)), Month(2027, 1))
    }

    func testNavigationRejectsStaleAndOutOfRangeInputs() {
        var state = WidgetState()
        state.navigate(from: today.month, by: 1, on: today, today: today.adding(days: 1))
        state.navigate(from: today.month, by: Int.max, on: today, today: today)
        state.navigate(from: today.month, by: Int.min, on: today, today: today)
        XCTAssertNil(state.selection)
        state.show(.earliest, on: today)
        state.navigate(from: .earliest, by: -1, on: today, today: today)
        XCTAssertEqual(state.month(on: today), .earliest)
        state.show(.latest, on: today)
        state.navigate(from: .latest, by: 1, on: today, today: today)
        XCTAssertEqual(state.month(on: today), .latest)
    }

    func testMarkPaidAndUndoAreIdempotent() throws {
        var state = WidgetState.preview(on: today)
        let day = CivilDate(2026, 12, 18)
        let bill = try XCTUnwrap(CalendarPage(state: state, today: today).cells.first { $0.day == day }?.sticker)
        for _ in 1...2 {
            try state.setPaid(true, id: bill.id, on: day, amount: bill.amount, currency: .usd)
            XCTAssertEqual(CalendarPage(state: state, today: today).headline, "$45.98")
        }
        for _ in 1...2 {
            try state.setPaid(false, id: bill.id, on: day, amount: bill.amount, currency: .usd)
            XCTAssertEqual(CalendarPage(state: state, today: today).headline, "$58.97")
        }
        XCTAssertThrowsError(try state.setPaid(true, id: bill.id, on: day, amount: 5, currency: .usd))
        XCTAssertThrowsError(try state.setPaid(true, id: bill.id, on: day, amount: bill.amount, currency: .aud))
        XCTAssertThrowsError(try state.setPaid(true, id: UUID(), on: day, amount: bill.amount, currency: .usd))
        XCTAssertThrowsError(try state.setPaid(true, id: bill.id, on: today, amount: bill.amount, currency: .usd))
    }

    func testOverlappingRenewalsAreIndependentAndPreserveToday() throws {
        var state = WidgetState()
        let a = Subscription(name: "A", amount: 499, currency: .usd, first: today, mark: .books)
        let b = Subscription(name: "B", amount: 1100, currency: .usd, first: today, mark: .cloud)
        state.ledger.subscriptions = [b, a]
        func cell(_ s: WidgetState) throws -> CalendarPage.Sticker {
            let current = try XCTUnwrap(CalendarPage(state: s, today: today).cells.first { $0.today })
            return try XCTUnwrap(current.sticker)
        }
        XCTAssertEqual(try cell(state).count, 2)
        XCTAssertEqual(try cell(state).id, a.id)
        try state.setPaid(true, id: a.id, on: today, amount: a.amount, currency: .usd)
        XCTAssertEqual(try cell(state).id, b.id)
        XCTAssertFalse(try cell(state).allPaid)
        XCTAssertEqual(CalendarPage(state: state, today: today).headline, "$11.00")
        try state.setPaid(true, id: b.id, on: today, amount: b.amount, currency: .usd)
        XCTAssertTrue(try cell(state).allPaid)
        XCTAssertEqual(CalendarPage(state: state, today: today).headline, "$0.00")
    }

    func testPermissionlessRoutingCannotMutateState() throws {
        XCTAssertEqual(Leafturn.requestedDay(Leafturn.dayURL(today)), today)
        XCTAssertNil(Leafturn.requestedDay(Leafturn.settingsURL))
        for raw in ["leafturn-widget://day/2026-02-29", "leafturn-widget://day/2026-12-17?pay=1",
                    "leafturn-widget://remove/2026-12-17", "https://day/2026-12-17",
                    "leafturn-widget://day/a/2026-12-17", "leafturn-widget://day/2300-01-01"] {
            XCTAssertNil(Leafturn.requestedDay(try XCTUnwrap(URL(string: raw))))
        }
    }

    func testTimelineUsesLocalMidnightsAndHandlesDST() throws {
        for zone in ["America/New_York", "Europe/Berlin", "Australia/Sydney", "Asia/Ho_Chi_Minh"] {
            let tz = try XCTUnwrap(TimeZone(identifier: zone))
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = tz
            for day in [CivilDate(2026, 3, 7), CivilDate(2026, 10, 31), CivilDate(2026, 12, 31)] {
                let now = day.noon(in: tz)
                let dates = RefreshPlan.dates(start: now, zone: tz)
                XCTAssertEqual(dates.count, 8)
                XCTAssertEqual(dates.first, now)
                for (index, instant) in dates.enumerated() where index > 0 {
                    XCTAssertEqual(CivilDate(local: instant, timeZone: tz), day.adding(days: index))
                    XCTAssertEqual(calendar.startOfDay(for: instant), instant)
                }
                if zone == "America/New_York" && day.month.month == 3 {
                    XCTAssertEqual(dates[2].timeIntervalSince(dates[1]), 23 * 3600)
                }
                if zone == "America/New_York" && day.month.month == 10 {
                    XCTAssertEqual(dates[2].timeIntervalSince(dates[1]), 25 * 3600)
                }
            }
        }
    }

    func testResponsiveLayoutStaysWithinEveryCell() {
        for (width, height) in [(278.0, 280.0), (320, 335), (344, 344), (338, 354), (344, 354), (365, 382), (440, 400)] {
            for rows in 5...6 {
                for footer in [true, false] {
                    let layout = CalendarLayout(width: width, height: height, rows: rows, showsBalance: footer)
                    let u = layout.scale
                    XCTAssertGreaterThanOrEqual(layout.bindingTop, 8 * u)
                    let base = layout.bindingTop + layout.bindingHeight + layout.socket / 2
                    XCTAssertLessThan(base, layout.titleCenter - layout.controlSize / 2)
                    XCTAssertLessThan(layout.titleCenter + layout.controlSize / 2, layout.weekdayCenter - 6 * u)
                    XCTAssertLessThan(layout.weekdayCenter + 6 * u, layout.dayTop)
                    XCTAssertGreaterThan(layout.cellHeight, layout.gridFont + 5 * u)
                    XCTAssertGreaterThan(layout.divider - layout.dayBottom, 6 * u)
                    for index in 0..<(7 * rows) {
                        let c = layout.center(index)
                        XCTAssertGreaterThan(c.x - layout.gridFont, layout.inset)
                        XCTAssertLessThan(c.x + layout.gridFont, width - layout.inset)
                        XCTAssertGreaterThan(c.y - layout.gridFont / 2 - 2 * u, layout.dayTop)
                        XCTAssertLessThan(c.y + layout.gridFont / 2 + 2 * u, layout.dayBottom)
                    }
                    for index in 0..<CalendarLayout.ringCount {
                        let x = layout.ring(index)
                        XCTAssertGreaterThan(x - layout.socket / 2, 32 * u)
                        XCTAssertLessThan(x + layout.socket / 2, width - 32 * u)
                        XCTAssertEqual(x + layout.ring(CalendarLayout.ringCount - 1 - index), width, accuracy: 0.001)
                    }
                    XCTAssertGreaterThan(layout.cellHeight, layout.highlight + 4 * u)
                    let angle = 7 * Double.pi / 180
                    let outer = (cos(angle) + sin(angle)) * layout.stickerSize / 2
                    XCTAssertLessThan(outer + layout.stickerInset, layout.cellHeight / 2)
                    XCTAssertLessThan(outer + layout.stickerInset, layout.cellWidth / 2)
                    XCTAssertGreaterThan(layout.stickerSize, 23 * u)
                    XCTAssertGreaterThan(layout.badgeSize, 14 * u)
                    XCTAssertLessThan(layout.badgeX + layout.badgeSize / 2, layout.cellWidth / 2)
                    XCTAssertLessThan(layout.badgeY + layout.badgeSize / 2, layout.cellHeight / 2)
                    XCTAssertGreaterThan(layout.badgeX - layout.badgeSize / 2, 0)
                    XCTAssertGreaterThan(layout.badgeY - layout.badgeSize / 2, 0)
                    XCTAssertLessThan(layout.markerY + 1.75 * u, layout.cellHeight / 2)
                    XCTAssertGreaterThan(layout.markerY - 1.75 * u, layout.stickerSize / 2 - layout.stickerInset)
                    if footer {
                        XCTAssertGreaterThan(layout.balanceCenter - 22 * u, layout.dayBottom)
                        XCTAssertLessThanOrEqual(layout.balanceCenter + 23 * u, height)
                    }
                }
            }
        }
    }

    func testStickerTiltFollowsRenewalDatesAndIsStableAcrossRedraws() {
        var state = WidgetState.preview(on: today)
        let page = CalendarPage(state: state, today: today)
        let items = page.cells.compactMap(\.sticker)
        XCTAssertEqual(items.map(\.tilt), [-7, 7, -7, 7, -7, 7])
        state.sundayFirst.toggle()
        let shifted = CalendarPage(state: state, today: today)
        XCTAssertEqual(shifted.cells.compactMap(\.sticker).map(\.tilt), items.map(\.tilt))
        let layout = CalendarLayout(width: 344, height: 344, rows: 5)
        XCTAssertEqual(layout.stickerSize, 28.4, accuracy: 0.1)
        XCTAssertEqual(layout.badgeSize, 16)
        XCTAssertEqual(layout.badgeX, 12.4, accuracy: 0.2)
        XCTAssertEqual(layout.badgeY, 11.5, accuracy: 0.2)
    }

    func testProposedMonthMatchesActualIntentForDatesDotsIconsAndBalance() {
        let zone = TimeZone(identifier: "Australia/Sydney")!
        for date in [CivilDate(2026, 12, 25), CivilDate(2026, 3, 1), CivilDate(2028, 2, 29)] {
            let now = date.noon(in: zone)
            var state = WidgetState.preview(on: date)
            let next = date.month.adding(1).first
            let mark = AgendaEvent(title: nil, start: next.noon(in: zone), end: next.interval(in: zone).end,
                                   allDay: false, color: 0)
            let snapshot = AgendaSnapshot(events: [], now: now, zone: zone, hideTitles: true, month: next.month,
                                          markedEvents: [mark])
            let dots = AgendaPresentation(status: .ready, snapshot: snapshot, at: now, zone: zone, eventLimit: 0)
            for sunday in [false, true] {
                state.sundayFirst = sunday
                let page = CalendarPage(state: state, today: date, at: now, events: dots, prepareNeighbors: true)
                XCTAssertEqual(page.neighbors.count, 2)
                XCTAssertNil(page.neighbor(by: 0))
                XCTAssertNil(page.neighbor(by: 2))
                for step in [-1, 1] {
                    var changed = state
                    changed.navigate(from: page.month, by: step, on: date, today: date, at: now)
                    let committed = CalendarPage(state: changed, today: date, at: now, events: dots)
                    guard let proposed = page.neighbor(by: step) else { return XCTFail("Missing adjacent month") }
                    XCTAssertTrue(proposed.neighbors.isEmpty)
                    XCTAssertEqual(proposed.month, committed.month)
                    XCTAssertNotEqual(page.month.serial.isMultiple(of: 2), proposed.month.serial.isMultiple(of: 2))
                    XCTAssertEqual(proposed.weekdays, committed.weekdays)
                    XCTAssertEqual(proposed.rows, committed.rows)
                    XCTAssertEqual(proposed.cells.map(\.day), committed.cells.map(\.day))
                    XCTAssertEqual(proposed.cells.map(\.hasEvent), committed.cells.map(\.hasEvent))
                    XCTAssertEqual(proposed.cells.compactMap(\.sticker).map(\.mark),
                                   committed.cells.compactMap(\.sticker).map(\.mark))
                    XCTAssertEqual(proposed.headline, committed.headline)
                    XCTAssertEqual(proposed.footerLabel, committed.footerLabel)
                }
                XCTAssertNil(state.selection)
            }
        }
    }

    func testNeighborBoundsAndHitTargetsStayIndependent() {
        for month in [Month.earliest, Month.latest] {
            var state = WidgetState()
            state.show(month, on: today)
            let page = CalendarPage(state: state, today: today, prepareNeighbors: true)
            XCTAssertEqual(page.neighbors.count, 1)
            XCTAssertNil(page.neighbor(by: month == .earliest ? -1 : 1))
            XCTAssertEqual(page.neighbors.first?.month, month.adding(month == .earliest ? 1 : -1))
        }
        for width in [278.0, 344, 366, 410] {
            let frame = CalendarLayout(width: width, height: width, rows: 6)
            XCTAssertGreaterThan(frame.arrowX(-1) - frame.controlSize / 2, frame.edge + frame.titleWidth)
            XCTAssertGreaterThan(frame.arrowX(1) - frame.arrowX(-1), frame.controlSize)
            XCTAssertLessThan(frame.arrowX(1) + frame.controlSize / 2, width)
        }
    }

    func testWeekStartChangesOrderAndRowCount() {
        var state = WidgetState()
        let date = CivilDate(2026, 3, 1)
        let monday = CalendarPage(state: state, today: date)
        XCTAssertEqual(monday.weekdays.first, "Mon")
        XCTAssertEqual(monday.rows, 6)
        state.sundayFirst = true
        let sunday = CalendarPage(state: state, today: date)
        XCTAssertEqual(sunday.weekdays.first, "Sun")
        XCTAssertEqual(sunday.rows, 5)
        XCTAssertEqual(sunday.cells.first?.day, date)
    }
}
