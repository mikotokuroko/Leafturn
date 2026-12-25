import Foundation

public enum Mark: String, Codable, CaseIterable, Identifiable, Sendable {
    case chatGPT, claude, netflix, iCloud, appleMusic, spotify, youTube, googleOne, stressWatch
    case notes, sunlight, sound, design, cloud, cinema
    case studio, code, books, health, home, mail, travel, games, mobile, other
    public var id: String { rawValue }
    static let services: [Mark] = [
        .chatGPT, .claude, .netflix, .iCloud, .appleMusic, .spotify, .youTube, .googleOne, .stressWatch, .cloud
    ]

    var artworkFile: String? {
        switch self {
        case .iCloud: return "iCloud.png"
        case .chatGPT, .claude, .netflix, .appleMusic, .spotify, .youTube, .googleOne, .stressWatch:
            return rawValue + ".jpg"
        default: return nil
        }
    }

    var title: String {
        switch self {
        case .chatGPT: return "ChatGPT"
        case .claude: return "Claude"
        case .netflix: return "Netflix"
        case .iCloud: return "iCloud+"
        case .appleMusic: return "Apple Music"
        case .cloud: return "Cloud storage"
        case .spotify: return "Spotify"
        case .youTube: return "YouTube Premium"
        case .googleOne: return "Google One"
        case .stressWatch: return "StressWatch"
        default: return rawValue.capitalized
        }
    }

    static func matching(_ name: String) -> Mark? {
        let words = name.lowercased().split(whereSeparator: \.isWhitespace)
        let key = words.joined()
        switch key {
        case "chatgpt", "chatgptplus", "chatgptpro", "openai": return .chatGPT
        case "claude", "claudepro", "claudemax", "anthropic": return .claude
        case "icloud", "icloud+", "icloudplus": return .iCloud
        case "cloud", "cloudstorage", "cloudsubscription": return .cloud
        case "applemusic", "applemusicfamily", "applemusicstudent": return .appleMusic
        case "stresswatch", "stresswatchmembership": return .stressWatch
        case "icloud+200gb": return .iCloud
        case "netflix", "netflixpremium", "netflixstandard": return .netflix
        case "spotify", "spotifypremium": return .spotify
        case "youtube", "youtubepremium": return .youTube
        case "googleone", "googledrive": return .googleOne
        default: return nil
        }
    }

    public var symbol: String {
        switch self {
        case .chatGPT: return "bubble.left.and.text.bubble.right.fill"
        case .claude: return "sun.max.fill"
        case .netflix: return "play.rectangle.fill"
        case .iCloud: return "icloud.fill"
        case .appleMusic: return "music.note"
        case .spotify: return "waveform"
        case .youTube: return "play.fill"
        case .googleOne: return "externaldrive.fill"
        case .stressWatch: return "waveform.path.ecg"
        case .notes: return "doc.text.fill"
        case .sunlight: return "sunrise.fill"
        case .sound: return "headphones"
        case .design: return "square.stack.3d.up.fill"
        case .cloud: return "cloud.fill"
        case .cinema: return "film.fill"
        case .studio: return "camera.aperture"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .books: return "book.fill"
        case .health: return "heart.fill"
        case .home: return "house.fill"
        case .mail: return "envelope.fill"
        case .travel: return "airplane"
        case .games: return "gamecontroller.fill"
        case .mobile: return "iphone"
        case .other: return "sparkles"
        }
    }

    public var colors: (background: UInt32, foreground: UInt32) {
        switch self {
        case .chatGPT: return (0x171A1A, 0xFFFFFF)
        case .claude: return (0xCD6444, 0xFFF9F2)
        case .netflix: return (0x121214, 0xFF2836)
        case .iCloud: return (0x1387F1, 0xFFFFFF)
        case .appleMusic: return (0xF42C54, 0xFFFFFF)
        case .spotify: return (0x121712, 0x33E675)
        case .youTube: return (0xE62022, 0xFFFFFF)
        case .googleOne: return (0xEDF3FF, 0x336AD8)
        case .stressWatch: return (0x2467C6, 0xFFFFFF)
        case .notes: return (0xFAFAF7, 0x232127)
        case .sunlight: return (0xFFF6D9, 0xED8C00)
        case .sound: return (0x151718, 0x5AE588)
        case .design: return (0xFB5969, 0xFFFFFF)
        case .cloud: return (0x2862F4, 0xFFFFFF)
        case .cinema: return (0x1F1923, 0xFF4350)
        case .studio: return (0x7046E0, 0xFFFFFF)
        case .code: return (0x1C283B, 0xABC8FF)
        case .books: return (0xED873E, 0xFFFFFF)
        case .health: return (0xF23C7D, 0xFFFFFF)
        case .home: return (0xF3B44A, 0x30200B)
        case .mail: return (0x0378C8, 0xFFFFFF)
        case .travel: return (0x046865, 0xBAFBED)
        case .games: return (0x6229B2, 0xFFD770)
        case .mobile: return (0x354757, 0xF6FBFF)
        case .other: return (0xDBE3F7, 0x273B65)
        }
    }
}

/// Manual confirmations are snapshots. Pausing a subscription or changing its
/// price or cadence must not change an amount that has already been paid.
public struct Payment: Codable, Equatable, Sendable {
    public let date: CivilDate
    public let amount: Int
    public let currency: Currency
    public init(date: CivilDate, amount: Int, currency: Currency) {
        self.currency = currency
        self.date = date
        self.amount = amount
    }
}

public struct Subscription: Identifiable, Equatable, Codable, Sendable {
    public var id: UUID
    public var name: String
    public var amount: Int
    public var currency: Currency
    public var first: CivilDate
    public var cycle: Cycle
    public var mark: Mark
    public var paused: Bool
    public var isExample: Bool
    public var payments: [Payment]

    public init(id: UUID = UUID(), name: String, amount: Int, currency: Currency, first: CivilDate,
                cycle: Cycle = .monthly, mark: Mark = .other, paused: Bool = false,
                isExample: Bool = false, payments: [Payment] = []) {
        self.id = id
        self.name = name
        self.currency = currency
        self.amount = amount
        self.first = first
        self.cycle = cycle
        self.mark = mark
        self.paused = paused
        self.isExample = isExample
        self.payments = payments
    }

    public func nextUnpaid(onOrAfter day: CivilDate) -> CivilDate? {
        guard !paused else { return nil }
        let paid = Set(payments.map(\.date))
        var cursor = day
        for _ in 0...paid.count {
            guard let next = cycle.next(from: first, onOrAfter: cursor),
                  next.month.isSelectable else { return nil }
            if !paid.contains(next) { return next }
            cursor = next.adding(days: 1)
        }
        return nil
    }

    public func renewals(in month: Month) -> [Renewal] {
        var bills = payments.filter { $0.date.month == month }.map {
            Renewal(subscription: self, date: $0.date, amount: $0.amount, currency: $0.currency, paid: true)
        }
        if !paused {
            for day in cycle.renewals(from: first, in: month) where !bills.contains(where: { $0.date == day }) {
                bills.append(Renewal(subscription: self, date: day, amount: amount, currency: currency, paid: false))
            }
        }
        return bills.sorted { $0.date < $1.date }
    }
}

public struct Renewal: Identifiable, Equatable, Sendable {
    public var id: String { subscription.id.uuidString + "/" + date.description }
    public let subscription: Subscription
    public let date: CivilDate
    public let amount: Int
    public let currency: Currency
    public let paid: Bool
}

public enum Order: String, CaseIterable, Identifiable, Codable, Sendable {
    case date = "By date", amount = "By amount", name = "By name"
    public var id: String { rawValue }
    public func sorted(_ items: [Renewal]) -> [Renewal] {
        items.sorted { a, b in
            if self == .amount {
                if a.currency != b.currency { return a.currency.rawValue < b.currency.rawValue }
                if a.amount != b.amount { return a.amount > b.amount }
            }
            let names = a.subscription.name.localizedStandardCompare(b.subscription.name)
            if self == .name && names != .orderedSame { return names == .orderedAscending }
            if a.date != b.date { return a.date < b.date }
            if names != .orderedSame { return names == .orderedAscending }
            return a.id < b.id
        }
    }
}

public struct MonthSummary: Sendable {
    public let month: Month
    public let today: CivilDate
    public let items: [Renewal]
    public let days: [CivilDate: [Renewal]]
    public let total: DisplayTotal
    public let settled: DisplayTotal
    public let outstanding: DisplayTotal
    public var open: [Renewal] { items.filter { !$0.paid } }
    public var completed: [Renewal] { items.filter(\.paid) }
    public var headline: DisplayTotal { month < today.month ? total : outstanding }
    public var caption: String {
        if month == today.month { return "Remaining this month" }
        return (month < today.month ? "Scheduled in " : "Due in ") + month.name
    }
    public var section: String {
        open.contains(where: { $0.date < today }) ? "Unpaid" : "Upcoming"
    }
    public init(ledger: Ledger, month: Month, today: CivilDate, rates: ReferenceRates? = nil, at instant: Date = Date()) {
        self.month = month
        self.today = today
        let bills = Order.date.sorted(ledger.subscriptions.flatMap { $0.renewals(in: month) })
        self.items = bills
        self.days = Dictionary(grouping: bills, by: \.date)
        // Value unpaid bills independently. A missing historical currency
        // cannot suppress an otherwise complete outstanding balance.
        let calculator = PriceConverter(display: ledger.currency, rates: rates, now: instant)
        self.total = calculator.total(bills)
        self.settled = calculator.total(bills.filter(\.paid))
        self.outstanding = calculator.total(bills.filter { !$0.paid })
    }
}

public enum LedgerError: LocalizedError {
    case version, duplicateID, invalidPlan, invalidPayment, missingRenewal, capacity, changedFile
    public var errorDescription: String? {
        switch self {
        case .version: return "This ledger uses a newer file format. Open it with a compatible version of Leafturn."
        case .duplicateID: return "The ledger contains duplicate subscription identifiers."
        case .invalidPlan: return "Check the subscription name, amount and renewal date."
        case .invalidPayment: return "A payment has an invalid amount or date, or its date appears twice."
        case .missingRenewal: return "That renewal is no longer on the calendar."
        case .capacity: return "This ledger has reached its limit of 10,000 subscriptions."
        case .changedFile: return "The ledger changed on disk. Reopen Leafturn to load the latest version before editing."
        }
    }
}

public struct Ledger: Equatable, Codable, Sendable {
    public private(set) var version = 2
    public var currency: Currency
    public var subscriptions: [Subscription]

    public init(currency: Currency = .usd, subscriptions: [Subscription] = []) {
        self.currency = currency
        self.subscriptions = subscriptions
    }

    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        let version = try fields.decode(Int.self, forKey: .version)
        let currency = try fields.decode(Currency.self, forKey: .currency)
        self.currency = currency
        switch version {
        case 1:
            // The one currency in v1 is authoritative for every saved price
            // and historical payment. Never infer it from the locale.
            let legacy = try fields.decode([SingleCurrencyPlan].self, forKey: .subscriptions)
            subscriptions = try legacy.map { try $0.upgraded(from: currency) }
        case 2:
            subscriptions = try fields.decode([Subscription].self, forKey: .subscriptions)
        default:
            throw LedgerError.version
        }
        try validate()
    }

    public var foreignCurrencies: [Currency] {
        var codes = Set(subscriptions.map(\.currency))
        for plan in subscriptions { codes.formUnion(plan.payments.map(\.currency)) }
        codes.remove(currency)
        return codes.sorted { $0.rawValue < $1.rawValue }
    }

    public func validate() throws {
        guard version == 2 else { throw LedgerError.version }
        guard subscriptions.count <= 10_000 else { throw LedgerError.capacity }
        var seen = Set<UUID>()
        for plan in subscriptions {
            guard seen.insert(plan.id).inserted else { throw LedgerError.duplicateID }
            guard !plan.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  plan.name.count <= 64, !plan.name.contains(where: \.isNewline),
                  (1...Currency.maximumMinor).contains(plan.amount), plan.first.month.isSelectable else {
                throw LedgerError.invalidPlan
            }
            var dates = Set<CivilDate>()
            for payment in plan.payments {
                guard dates.insert(payment.date).inserted, payment.date.month.isSelectable,
                      (1...Currency.maximumMinor).contains(payment.amount) else { throw LedgerError.invalidPayment }
            }
        }
    }

    public mutating func upsert(_ plan: Subscription) {
        if let i = subscriptions.firstIndex(where: { $0.id == plan.id }) { subscriptions[i] = plan }
        else { subscriptions.append(plan) }
    }

    public mutating func togglePayment(_ renewal: Renewal) throws {
        guard let i = subscriptions.firstIndex(where: { $0.id == renewal.subscription.id }),
              let current = subscriptions[i].renewals(in: renewal.date.month).first(where: { $0.date == renewal.date }),
              current.paid == renewal.paid, current.amount == renewal.amount,
              current.currency == renewal.currency else { throw LedgerError.missingRenewal }
        if renewal.paid {
            subscriptions[i].payments.removeAll { $0.date == renewal.date }
        } else {
            subscriptions[i].payments.append(Payment(date: renewal.date, amount: current.amount, currency: current.currency))
        }
    }

    public var hasExamples: Bool { subscriptions.contains(where: \.isExample) }
    public mutating func removeExamples() { subscriptions.removeAll(where: \.isExample) }

    /// Isolated sample dates and prices for the gallery and arithmetic tests.
    /// These do not suggest a price, date or subscription for the user.
    public static func example(on today: CivilDate) -> Ledger {
        let seed: [(String, Mark, Int, Int)] = [
            (Mark.chatGPT.title, .chatGPT, 2, 1200), (Mark.claude.title, .claude, 6, 299),
            (Mark.appleMusic.title, .appleMusic, 18, 1299), (Mark.spotify.title, .spotify, 21, 1600),
            (Mark.iCloud.title, .iCloud, 24, 1199), (Mark.netflix.title, .netflix, 28, 1799)
        ]
        let start = max(Month.earliest, today.month.adding(-2))
        let plans = seed.map { name, mark, day, amount in
            var plan = Subscription(name: name, amount: amount, currency: .usd, first: CivilDate(start, day), mark: mark, isExample: true)
            for offset in 0...2 {
                let due = CivilDate(start.adding(offset), day)
                if due < today { plan.payments.append(Payment(date: due, amount: amount, currency: .usd)) }
            }
            return plan
        }
        return Ledger(subscriptions: plans)
    }
}

private struct SingleCurrencyPlan: Decodable {
    struct Receipt: Decodable {
        let date: CivilDate
        let amount: Int
        let currency: Currency?
    }

    let id: UUID
    let name: String
    let amount: Int
    let first: CivilDate
    let cycle: Cycle
    let mark: Mark
    let paused: Bool
    let isExample: Bool
    let payments: [Receipt]
    let currency: Currency?

    func upgraded(from code: Currency) throws -> Subscription {
        guard currency == nil || currency == code,
              payments.allSatisfy({ $0.currency == nil || $0.currency == code }) else {
            throw LedgerError.invalidPlan
        }
        return Subscription(id: id, name: name, amount: amount, currency: code, first: first,
                            cycle: cycle, mark: mark, paused: paused, isExample: isExample,
                            payments: payments.map { Payment(date: $0.date, amount: $0.amount, currency: code) })
    }
}
