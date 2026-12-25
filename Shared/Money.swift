import Foundation

/// Original prices stay in integer minor units, independent of the display currency.
public enum Currency: String, CaseIterable, Codable, Identifiable, Sendable {
    case usd = "USD", eur = "EUR", gbp = "GBP", aud = "AUD", cad = "CAD", sgd = "SGD"
    case inr = "INR", vnd = "VND", jpy = "JPY", cny = "CNY", krw = "KRW", chf = "CHF"
    public var id: String { rawValue }
    public var decimals: Int { [.vnd, .jpy, .krw].contains(self) ? 0 : 2 }
    public var scale: Int { decimals == 2 ? 100 : 1 }
    public static let maximumMinor = 99_999_999_999

    public func display(_ minor: Int) -> String {
        format(minor: Decimal(minor))
    }
    public func original(_ minor: Int) -> String {
        "\(rawValue) \(editable(minor))"
    }
    public func format(minor: Decimal) -> String {
        let number = minor / Decimal(scale)
        return number.formatted(.currency(code: rawValue).locale(Locale(identifier: "en_US")).precision(.fractionLength(decimals)))
    }
    public func editable(_ minor: Int) -> String {
        if decimals == 0 { return String(minor) }
        return "\(minor / 100)." + String(format: "%02d", minor % 100)
    }

    /// A single decimal point or comma is allowed. Ambiguous grouping,
    /// scientific notation, partial non-numeric strings and rounding are rejected.
    public func parse(_ input: String) -> Int? {
        let s = input.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard !s.isEmpty, parts.count <= (decimals == 0 ? 1 : 2),
              parts.allSatisfy({ $0.utf8.allSatisfy { (48...57).contains($0) } }),
              let whole = Int(parts[0].isEmpty ? "0" : String(parts[0])),
              whole <= Self.maximumMinor / scale else { return nil }
        let fraction = parts.count == 2 ? String(parts[1]) : ""
        guard fraction.count <= decimals else { return nil }
        let minor = whole * scale + (Int(fraction.padding(toLength: decimals, withPad: "0", startingAt: 0)) ?? 0)
        return (1...Self.maximumMinor).contains(minor) ? minor : nil
    }
}
