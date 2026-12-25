import Foundation

/// A separate, replaceable cache. It never contains subscription data.
struct RateCache: Sendable {
    let store: CalendarStore
    private var file: URL { store.folder.appendingPathComponent("ecb-daily.json") }
    private struct Cached: Codable {
        var lastCheck: Date?
        var rates: ReferenceRates?
    }

    private func current() -> Cached {
        guard let data = try? Data(contentsOf: file),
              let contents = try? JSONDecoder().decode(Cached.self, from: data) else { return Cached() }
        return contents
    }

    private func persist(_ value: Cached) throws {
        let data = try JSONEncoder().encode(value)
        try data.write(to: file, options: .atomic)
    }

    func read(at now: Date = Date()) -> ReferenceRates? {
        try? store.locked(exclusive: false) {
            guard let rates = current().rates, rates.valid(at: now) else { return nil }
            return rates
        }
    }

    /// Stamp the attempt under the app-group lock. The network request
    /// never holds a lock and cannot block an edit or an interactive check.
    func refresh(force: Bool = false, now: Date = Date(),
                 download: () async throws -> ReferenceRates = ReferenceRates.download) async throws -> ReferenceRates? {
        let shouldFetch: Bool = try store.locked(exclusive: true) {
            var value = current()
            if !force {
                if let check = value.lastCheck, check <= now, now.timeIntervalSince(check) < 1800 { return false }
                if let rates = value.rates, !rates.stale(at: now),
                   now.timeIntervalSince(rates.fetchedAt) < 6 * 3600 { return false }
            }
            value.lastCheck = now
            try persist(value)
            return true
        }
        guard shouldFetch else { return read(at: now) }
        let rates = try await download()
        guard rates.valid(at: now) else { throw RateError.invalid }
        return try store.locked(exclusive: true) {
            var value = current()
            if let previous = value.rates, previous.valid(at: now) {
                if previous.date > rates.date { throw RateError.outdated }
                if previous.date == rates.date && previous.fetchedAt > rates.fetchedAt { return previous }
            }
            value.rates = rates
            try persist(value)
            return rates
        }
    }
}
