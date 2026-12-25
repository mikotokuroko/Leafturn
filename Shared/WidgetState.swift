import Foundation

enum Leafturn {
    static let kind = "local.leafturn.desktop.calendar"
    static let agendaURL = URL(string: "leafturn-widget://agenda")!
    static let ratesURL = URL(string: "leafturn-widget://rates")!
    static let calendarURL = URL(string: "leafturn-widget://calendar")!
    static let settingsURL = URL(string: "leafturn-widget://settings")!

    static func dayURL(_ day: CivilDate) -> URL {
        URL(string: "leafturn-widget://day/\(day)")!
    }

    static func newURL(_ mark: Mark) -> URL {
        URL(string: "leafturn-widget://add/\(mark.rawValue)")!
    }

    // Links can display an uncommitted draft or a date. They never change a ledger.
    static func requestedService(_ url: URL) -> Mark? {
        guard let mark = Mark(rawValue: url.lastPathComponent),
              Mark.services.contains(mark), newURL(mark) == url else { return nil }
        return mark
    }

    static func requestedDay(_ url: URL) -> CivilDate? {
        guard url.scheme == "leafturn-widget", url.host == "day",
              url.user == nil, url.port == nil, url.query == nil, url.fragment == nil,
              let day = CivilDate(iso: url.lastPathComponent), day.month.isSelectable,
              url.path == "/" + day.description else { return nil }
        return day
    }
}

enum WidgetProblem: LocalizedError {
    case unavailable, invalidState, busy, stale, currency, example
    var errorDescription: String? {
        switch self {
        case .unavailable: return "Leafturn can’t access shared storage. Build both targets with the same Apple development team and App Group."
        case .invalidState: return "Leafturn couldn’t read the saved calendar. The file has been left untouched."
        case .busy: return "Another Leafturn operation is still saving. Try again in a moment."
        case .stale: return "This item has changed. Reopen it to see the latest version."
        case .currency: return "The price currency changed. Reopen this subscription and check the amount."
        case .example: return "Examples require an empty calendar."
        }
    }
}

/// This is the entire file format. A month selection belongs to one local
/// day so a calendar left on another page comes home on the next day.
struct WidgetState: Equatable, Codable, Sendable {
    private(set) var format = 1
    var ledger = Ledger()
    var sundayFirst = false
    private(set) var selection: Selection?
    // Optional so older files remain valid. WidgetKit may execute the button
    // and the provider in separate processes, including a return to today.
    private(set) var lastBrowseAt: Date?

    func recentlyBrowsed(at now: Date) -> Bool {
        guard let lastBrowseAt else { return false }
        return (0..<15).contains(now.timeIntervalSince(lastBrowseAt))
    }

    struct Selection: Equatable, Codable, Sendable {
        let chosenOn: CivilDate
        let month: Month
    }

    func validate() throws {
        guard format == 1, selection?.month.isSelectable != false,
              selection?.chosenOn.month.isSelectable != false else { throw WidgetProblem.invalidState }
        try ledger.validate()
    }

    func month(on today: CivilDate) -> Month {
        if let selection, selection.chosenOn == today { return selection.month }
        return today.month
    }

    mutating func show(_ month: Month, on today: CivilDate) {
        guard month.isSelectable else { return }
        lastBrowseAt = nil
        selection = month == today.month ? nil : Selection(chosenOn: today, month: month)
    }

    /// A button carries the page it came from. Replaying a stale button,
    /// including a delayed click after midnight, never skips a month.
    mutating func navigate(from page: Month, by step: Int, on original: CivilDate, today: CivilDate,
                           at instant: Date = Date()) {
        guard (-1...1).contains(step), today == original, page == month(on: today) else { return }
        let target = step == 0 ? today.month : page.adding(step)
        guard target.isSelectable, target != page else { return }
        show(target, on: today)
        lastBrowseAt = instant
    }

    /// A conditional write makes a replayed intent safe and protects against
    /// the setup window editing an amount between display and click.
    mutating func setPaid(_ paid: Bool, id: UUID, on day: CivilDate, amount: Int, currency: Currency) throws {
        guard let plan = ledger.subscriptions.first(where: { $0.id == id }),
              let bill = plan.renewals(in: day.month).first(where: { $0.date == day }),
              bill.amount == amount, bill.currency == currency else { throw WidgetProblem.stale }
        if bill.paid != paid { try ledger.togglePayment(bill) }
    }

    mutating func save(_ plan: Subscription, replacing original: Subscription?, currency: Currency) throws {
        guard plan.currency == currency else { throw WidgetProblem.currency }
        var edited = plan
        if let original {
            guard original.id == plan.id, let current = ledger.subscriptions.first(where: { $0.id == plan.id }) else {
                throw WidgetProblem.stale
            }
            var expected = original
            expected.payments = current.payments
            guard current == expected else { throw WidgetProblem.stale }
            // Do not lose a payment recorded while the editor was open.
            edited.payments = current.payments
        } else {
            guard !ledger.subscriptions.contains(where: { $0.id == plan.id }) else { throw WidgetProblem.stale }
            edited.payments = []
        }
        edited.isExample = false
        ledger.upsert(edited)
    }

    mutating func delete(_ original: Subscription) throws {
        guard let index = ledger.subscriptions.firstIndex(of: original) else { throw WidgetProblem.stale }
        ledger.subscriptions.remove(at: index)
    }

    mutating func changeCurrency(to currency: Currency) throws {
        ledger.currency = currency
    }

    mutating func tryExamples(on day: CivilDate) throws {
        guard ledger.subscriptions.isEmpty else { throw WidgetProblem.example }
        guard ledger.currency == .usd else { throw WidgetProblem.currency }
        ledger = .example(on: day)
        selection = nil
    }

    static func preview(on day: CivilDate) -> WidgetState {
        var state = WidgetState()
        state.ledger = .example(on: day)
        return state
    }
}

/// No polling or timers. A timetable of local day boundaries keeps the
/// highlight current even when WidgetKit defers the next provider request.
enum RefreshPlan {
    static func dates(start: Date, zone: TimeZone = .current) -> [Date] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        var dates = [start]
        for _ in 0..<7 {
            guard let last = dates.last, let end = calendar.dateInterval(of: .day, for: last)?.end,
                  end > last else { break }
            dates.append(end)
        }
        return dates
    }
}
