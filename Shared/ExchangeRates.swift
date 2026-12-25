import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The ECB publishes units of each currency per euro. Its document has a
/// reference day but no precise intraday trade time. Keep fetch time separate.
public struct ReferenceRates: Codable, Equatable, Sendable {
    public let date: CivilDate
    public let fetchedAt: Date
    let unitsPerEuro: [String: Decimal]
    static let source = URL(string: "https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml")!
    static let marketZone = TimeZone(identifier: "Europe/Berlin")!

    func valid(at now: Date) -> Bool {
        date.month.isSelectable && date <= CivilDate(local: now, timeZone: Self.marketZone)
            && fetchedAt <= now.addingTimeInterval(300)
            && unitsPerEuro["EUR"] == 1 && unitsPerEuro["USD"] != nil
            && unitsPerEuro.values.allSatisfy { !$0.isNaN && $0 >= Decimal(1) / 1_000_000 && $0 <= 1_000_000 }
    }

    /// Allow weekends and market holidays. Never reset the age of an old
    /// reference rate just because it was downloaded again today.
    func stale(at now: Date) -> Bool {
        !valid(at: now) || date.days(to: CivilDate(local: now, timeZone: Self.marketZone)) > 4
    }

    func quote(from source: Currency, to target: Currency) -> Decimal? {
        if source == target { return 1 }
        guard let from = unitsPerEuro[source.rawValue], from > 0,
              let to = unitsPerEuro[target.rawValue], to > 0 else { return nil }
        return to / from
    }

    func quoteLabel(from source: Currency, to target: Currency) -> String? {
        guard let value = quote(from: source, to: target) else { return nil }
        let rate = value.formatted(.number.locale(Locale(identifier: "en_US_POSIX"))
            .precision(.significantDigits(4...9)).grouping(.never))
        return "1 \(source.rawValue) ≈ \(rate) \(target.rawValue)"
    }

    static func parse(_ data: Data, now: Date) throws -> ReferenceRates {
        guard data.count < 96 * 1024, let xml = String(data: data, encoding: .utf8),
              !xml.contains("<!DOCTYPE"), !xml.contains("<!ENTITY") else { throw RateError.invalid }
        let parser = XMLParser(data: data)
        let reader = QuoteReader()
        parser.delegate = reader
        parser.shouldResolveExternalEntities = false
        parser.shouldProcessNamespaces = true
        guard parser.parse(), reader.isECB, reader.hasEnvelope, let date = reader.date,
              reader.quotes.count > 1 else { throw RateError.invalid }
        let result = ReferenceRates(date: date, fetchedAt: now, unitsPerEuro: reader.quotes)
        guard result.valid(at: now) else { throw RateError.invalid }
        return result
    }

    static func download() async throws -> ReferenceRates {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 6
        config.timeoutIntervalForResource = 9
        let session = URLSession(configuration: config, delegate: NoRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        // This request is constant. No choice of currency or calendar goes over the wire.
        let (data, response) = try await session.data(from: source)
        guard let http = response as? HTTPURLResponse,
              http.statusCode == 200, response.url == source else { throw RateError.invalid }
        return try parse(data, now: Date())
    }
}

enum RateError: Error { case invalid, outdated }

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

private final class QuoteReader: NSObject, XMLParserDelegate {
    var date: CivilDate?
    var quotes: [String: Decimal] = ["EUR": 1]
    var isECB = false
    var hasEnvelope = false
    private var name = ""
    private var readingName = false
    private var stack: [String] = []
    private let currencyNamespace = "http://www.ecb.int/vocabulary/2002-08-01/eurofxref"

    func parser(_ parser: XMLParser, didStartElement element: String,
                namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        stack.append(element)
        if stack == ["Envelope"] {
            hasEnvelope = namespaceURI == "http://www.gesmes.org/xml/2002-08-01"
        }
        if stack == ["Envelope", "Sender", "name"] {
            readingName = true
            name = ""
        }
        guard element == "Cube" else { return }
        guard namespaceURI == currencyNamespace else { parser.abortParsing(); return }
        switch stack.count {
        case 2:
            guard attributes.isEmpty else { parser.abortParsing(); return }
        case 3:
            guard stack[1] == "Cube", date == nil, let raw = attributes["time"],
                  let value = CivilDate(iso: raw), value.description == raw else {
                parser.abortParsing(); return
            }
            date = value
        case 4:
            guard stack[1] == "Cube", stack[2] == "Cube", date != nil,
                  let code = attributes["currency"], code.utf8.count == 3,
                  code.utf8.allSatisfy({ (65...90).contains($0) }), quotes[code] == nil,
                  let raw = attributes["rate"], raw.utf8.count <= 20,
                  raw.split(separator: ".", omittingEmptySubsequences: false).count <= 2,
                  raw.first != ".", raw.last != ".",
                  raw.utf8.allSatisfy({ $0 == 46 || (48...57).contains($0) }),
                  let amount = Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX")),
                  amount >= Decimal(1) / 1_000_000, amount <= 1_000_000 else {
                parser.abortParsing(); return
            }
            quotes[code] = amount
        default:
            parser.abortParsing()
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if readingName { name += string }
    }

    func parser(_ parser: XMLParser, didEndElement element: String,
                namespaceURI: String?, qualifiedName: String?) {
        if element == "name" && readingName {
            isECB = name.trimmingCharacters(in: .whitespacesAndNewlines) == "European Central Bank"
            readingName = false
        }
        if !stack.isEmpty { stack.removeLast() }
    }
}

public struct DisplayTotal: Equatable, Sendable {
    public enum Status: Equatable, Sendable { case exact, estimate, missing, stale }
    public let status: Status
    public let currency: Currency
    public let minor: Decimal?

    public var formatted: String {
        guard let minor else { return status == .stale ? "Rates out of date" : "Rate unavailable" }
        let text = currency.format(minor: minor)
        return status == .estimate ? "≈ " + text : text
    }
    var available: Bool { minor != nil }
}

struct PriceConverter: Sendable {
    let display: Currency
    let rates: ReferenceRates?
    let now: Date

    func total(_ bills: [Renewal]) -> DisplayTotal {
        var prices: [Currency: Decimal] = [:]
        for bill in bills { prices[bill.currency, default: 0] += Decimal(bill.amount) }
        return total(prices)
    }

    func total(_ prices: [Currency: Decimal]) -> DisplayTotal {
        var combined = prices[display] ?? 0
        let foreign = prices.keys.filter { $0 != display && prices[$0] != 0 }
            .sorted { $0.rawValue < $1.rawValue }
        if foreign.isEmpty { return DisplayTotal(status: .exact, currency: display, minor: combined) }
        guard let rates, rates.valid(at: now) else {
            return DisplayTotal(status: .missing, currency: display, minor: nil)
        }
        guard !rates.stale(at: now) else {
            return DisplayTotal(status: .stale, currency: display, minor: nil)
        }
        for currency in foreign {
            guard let amount = prices[currency], let source = rates.unitsPerEuro[currency.rawValue],
                  let target = rates.unitsPerEuro[display.rawValue] else {
                return DisplayTotal(status: .missing, currency: display, minor: nil)
            }
            // Sum original minor units before converting. Multiply before
            // division so half-cent boundaries survive repeating cross rates.
            combined += amount * target * Decimal(display.scale) / (source * Decimal(currency.scale))
        }
        var rounded = Decimal()
        NSDecimalRound(&rounded, &combined, 0, .plain)
        return DisplayTotal(status: .estimate, currency: display, minor: rounded)
    }
}
