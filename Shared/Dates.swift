import Foundation

/// A date on a bill is a civil day, never a UTC midnight. Do date math in one
/// fixed Gregorian calendar and translate only at the system date picker.
public struct Month: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public let year: Int
    public let month: Int

    public init(_ year: Int, _ month: Int) {
        precondition((1...9999).contains(year) && (1...12).contains(month))
        self.year = year
        self.month = month
    }

    public static let earliest = Month(1900, 1)
    public static let latest = Month(2200, 12)
    public var isSelectable: Bool { self >= Self.earliest && self <= Self.latest }
    public var description: String { String(format: "%04d-%02d", year, month) }
    public var name: String { CivilDate.calendar.monthSymbols[month - 1] }
    public var serial: Int { (year - 1) * 12 + month - 1 }
    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.serial < rhs.serial }

    public var count: Int {
        switch month {
        case 4, 6, 9, 11: return 30
        case 2: return (year.isMultiple(of: 4) && (!year.isMultiple(of: 100) || year.isMultiple(of: 400))) ? 29 : 28
        default: return 31
        }
    }

    public var first: CivilDate { CivilDate(self, 1) }
    public var last: CivilDate { CivilDate(self, count) }
    public func adding(_ delta: Int) -> Month {
        let next = max(0, min(9999 * 12 - 1, serial + delta))
        return Month(next / 12 + 1, next % 12 + 1)
    }

    /// A 4-week February still uses five rows so the rings stay anchored.
    public func grid(sundayFirst: Bool = false) -> [CivilDate] {
        let offset = (first.weekday + (sundayFirst ? 6 : 5)) % 7
        let length = max(35, ((offset + count + 6) / 7) * 7)
        return (0..<length).map { i in
            let d = 1 + i - offset
            if d < 1 { let m = adding(-1); return CivilDate(m, m.count + d) }
            if d > count { return CivilDate(adding(1), d - count) }
            return CivilDate(self, d)
        }
    }

    public init(from decoder: Decoder) throws {
        let box = try decoder.singleValueContainer()
        let raw = try box.decode(String.self)
        let parts = raw.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2, let y = Int(parts[0]), let m = Int(parts[1]),
              (1...9999).contains(y), (1...12).contains(m) else {
            throw DecodingError.dataCorruptedError(in: box, debugDescription: "Invalid calendar month.")
        }
        self.init(y, m)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

public struct CivilDate: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    public let month: Month
    public let day: Int
    public init(_ month: Month, _ day: Int) {
        precondition((1...month.count).contains(day))
        self.month = month
        self.day = day
    }
    public init(_ year: Int, _ month: Int, _ day: Int) {
        self.init(Month(year, month), day)
    }

    static let calendar: Calendar = {
        var cal = Calendar(identifier: .gregorian)
        cal.locale = Locale(identifier: "en_US_POSIX")
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }()

    public init(local date: Date = Date(), timeZone: TimeZone = .current) {
        var cal = Self.calendar
        cal.timeZone = timeZone
        let c = cal.dateComponents([.year, .month, .day], from: date)
        self.init(c.year!, c.month!, c.day!)
    }

    public init?(iso: String) {
        let parts = iso.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              (1...9999).contains(y), (1...12).contains(m), (1...Month(y, m).count).contains(d) else { return nil }
        self.init(y, m, d)
    }

    public func noon(in timeZone: TimeZone = .current) -> Date {
        var cal = Self.calendar
        cal.timeZone = timeZone
        return cal.date(from: DateComponents(year: month.year, month: month.month, day: day, hour: 12))!
    }

    private var utcNoon: Date { noon(in: Self.calendar.timeZone) }
    public var weekday: Int { Self.calendar.component(.weekday, from: utcNoon) }
    public var shortLabel: String {
        "\(Self.calendar.weekdaySymbols[weekday - 1]), \(Self.calendar.shortMonthSymbols[month.month - 1]) \(day)"
    }
    public var longLabel: String { "\(Self.calendar.weekdaySymbols[weekday - 1]), \(month.name) \(day), \(month.year)" }
    public var description: String { month.description + String(format: "-%02d", day) }

    public func adding(days: Int) -> CivilDate {
        let cal = Self.calendar
        return CivilDate(local: cal.date(byAdding: .day, value: days, to: utcNoon)!, timeZone: cal.timeZone)
    }

    public func days(to other: CivilDate) -> Int {
        Self.calendar.dateComponents([.day], from: utcNoon, to: other.utcNoon).day!
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.month == rhs.month ? lhs.day < rhs.day : lhs.month < rhs.month
    }

    public init(from decoder: Decoder) throws {
        let box = try decoder.singleValueContainer()
        let raw = try box.decode(String.self)
        guard let value = CivilDate(iso: raw) else {
            throw DecodingError.dataCorruptedError(in: box, debugDescription: "Invalid renewal date.")
        }
        self = value
    }

    public func encode(to encoder: Encoder) throws {
        var box = encoder.singleValueContainer()
        try box.encode(description)
    }
}

public enum Cycle: String, CaseIterable, Codable, Identifiable, Sendable {
    case weekly, monthly, quarterly, yearly
    public var id: String { rawValue }
    public var label: String { rawValue.capitalized }

    private var period: Int { self == .yearly ? 12 : (self == .quarterly ? 3 : 1) }

    /// Anchor each calculation to the original day so January 31 → February 28
    /// returns to March 31. Weekly schedules use civil days across DST changes.
    public func renewals(from first: CivilDate, in month: Month) -> [CivilDate] {
        guard month >= first.month else { return [] }
        if self == .weekly {
            let span = first.days(to: month.first)
            let start = span < 0 ? first.day : 1 + ((7 - (span % 7)) % 7)
            return stride(from: start, through: month.count, by: 7).map { CivilDate(month, $0) }
        }
        guard (month.serial - first.month.serial).isMultiple(of: period) else { return [] }
        return [CivilDate(month, min(first.day, month.count))]
    }

    public func next(from first: CivilDate, onOrAfter date: CivilDate) -> CivilDate? {
        if first >= date { return first }
        if let due = renewals(from: first, in: date.month).first(where: { $0 >= date }) { return due }
        if self == .weekly { return renewals(from: first, in: date.month.adding(1)).first }
        let remainder = (date.month.serial - first.month.serial) % period
        return renewals(from: first, in: date.month.adding(period - remainder)).first
    }
}
