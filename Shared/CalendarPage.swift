import Foundation

/// The widget only receives what is drawn. Payment histories and full
/// subscription records stay out of the archived timeline.
struct CalendarPage: Sendable {
    struct Sticker: Sendable {
        let id: UUID
        let name: String
        let mark: Mark
        let amount: Int
        let currency: Currency
        let paid: Bool
        let count: Int
        let allPaid: Bool
        // This order belongs to renewal dates, independent of the first weekday.
        let tilt: Double
    }

    struct Cell: Identifiable, Sendable {
        let day: CivilDate
        let active: Bool
        let today: Bool
        let sticker: Sticker?
        let hasEvent: Bool
        var id: CivilDate { day }
    }

    let month: Month
    let today: CivilDate
    let headline: String
    let caption: String
    var footerLabel: String {
        guard balance.available else { return currency.rawValue }
        let estimated = balance.status == .estimate
        if month < today.month { return estimated ? "Est. total" : "Total" }
        return estimated ? "Est. due" : "Due"
    }
    let currency: Currency
    let isEmpty: Bool
    let weekdays: [String]
    let cells: [Cell]
    let events: AgendaPresentation
    let instant: Date
    let balance: DisplayTotal
    /// Only widget entries need adjacent pages. The containing app never
    /// archives extra copies and alternate pages do not generate more pages.
    let neighbors: [CalendarPage]
    func neighbor(by step: Int) -> CalendarPage? {
        guard step == -1 || step == 1 else { return nil }
        let target = month.adding(step)
        return neighbors.first { $0.month == target }
    }
    var rows: Int { cells.count / 7 }

    init(state: WidgetState, today: CivilDate, rates: ReferenceRates? = nil,
         at instant: Date = Date(), events: AgendaPresentation = .off, prepareNeighbors: Bool = false) {
        let displayed = state.month(on: today)
        let summary = MonthSummary(ledger: state.ledger, month: displayed, today: today, rates: rates, at: instant)
        self.events = events
        self.instant = instant
        self.balance = summary.headline
        self.month = displayed
        self.today = today
        self.currency = state.ledger.currency
        self.isEmpty = state.ledger.subscriptions.isEmpty
        self.headline = summary.headline.formatted
        self.caption = isEmpty ? "No subscriptions" : summary.caption
        self.weekdays = state.sundayFirst
            ? ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
            : ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
        if prepareNeighbors {
            neighbors = [-1, 1].compactMap { step -> CalendarPage? in
                let target = displayed.adding(step)
                guard target.isSelectable else { return nil }
                var next = state
                next.show(target, on: today)
                return CalendarPage(state: next, today: today, rates: rates, at: instant, events: events)
            }
        } else {
            neighbors = []
        }
        var tilt = -7.0
        self.cells = displayed.grid(sundayFirst: state.sundayFirst).map { day in
            let bills = summary.days[day] ?? []
            let sticker = (bills.first { !$0.paid } ?? bills.first).map { item in
                defer { tilt.negate() }
                return Sticker(id: item.subscription.id, name: item.subscription.name, mark: item.subscription.mark,
                        amount: item.amount, currency: item.currency, paid: item.paid,
                        count: bills.count, allPaid: bills.allSatisfy(\.paid), tilt: tilt)
            }
            return Cell(day: day, active: day.month == displayed, today: day == today && day.month == displayed,
                        sticker: sticker, hasEvent: events.busy.contains(day))
        }
    }
}

/// All dates use one full-width grid, independent of the number of events
/// or renewals. The footer never takes room from an individual day.
struct CalendarLayout: Sendable {
    static let ringCount = 8
    let width: Double
    let height: Double
    let scale: Double
    let inset: Double
    let dayTop: Double
    let dayBottom: Double
    let cellWidth: Double
    let cellHeight: Double
    let divider: Double

    var edge: Double { 21 * scale }
    var contentWidth: Double { width - 2 * edge }
    var bindingTop: Double { 10 * scale }
    var bindingHeight: Double { 11.5 * scale }
    var socket: Double { 8 * scale }
    var titleCenter: Double { 44 * scale }
    var controlSize: Double { 32 * scale }
    var weekdayCenter: Double { 74 * scale }
    var arrowGap: Double { 2 * scale }
    var titleWidth: Double { contentWidth - 2 * (controlSize + arrowGap) }
    func arrowX(_ direction: Int) -> Double {
        width - edge - controlSize / 2 - (direction < 0 ? controlSize + arrowGap : 0)
    }
    var balanceCenter: Double { divider + 23 * scale }
    var gridFont: Double { min(16 * scale, cellHeight * 0.47) }
    // The icon replaces the date. Its lower-right corner carries an upright
    // day badge. Account for rotation and the tighter sixth week separately.
    var stickerSize: Double { min(28.5 * scale, cellWidth * 0.63, cellHeight * 0.70) }
    var stickerInset: Double { stickerSize * 0.065 }
    var badgeSize: Double { min(16 * scale, cellHeight * 0.425) }
    var badgeX: Double { stickerSize / 2 - stickerInset }
    var badgeY: Double { min(badgeX, (cellHeight - badgeSize) / 2 - 0.8 * scale) }
    var markerY: Double { min(cellHeight / 2 - 2.4 * scale, stickerSize / 2 + 2.7 * scale) }
    var highlight: Double { min(gridFont * 1.6, cellHeight - 5 * scale) }

    init(width: Double, height: Double, rows: Int, showsBalance: Bool = true) {
        self.width = width
        self.height = height
        let scale = min(width / 344, height / 344)
        self.scale = scale
        self.inset = 14 * scale
        self.divider = height - (showsBalance ? 47 : 9) * scale
        self.dayTop = 86 * scale
        self.dayBottom = divider - 8 * scale
        self.cellWidth = (width - 2 * inset) / 7
        self.cellHeight = (dayBottom - dayTop) / Double(max(1, rows))
    }

    func center(_ index: Int) -> (x: Double, y: Double) {
        (inset + (Double(index % 7) + 0.5) * cellWidth, dayTop + (Double(index / 7) + 0.5) * cellHeight)
    }

    func ring(_ index: Int) -> Double {
        let half = Self.ringCount / 2
        let slot = index < half ? index : Self.ringCount - 1 - index
        let x = width * 0.15 + Double(slot) * 16 * scale
        return index < half ? x : width - x
    }
}
