import Foundation

/// Local import from an explicitly supplied document. No saved entry is replaced.
/// Checking a batch and inserting it use the same validation and deduplication rules.
struct SubscriptionBatch: Decodable, Sendable {
    struct Record: Decodable, Sendable {
        let name: String
        let amount: String
        let currency: Currency
        let cycle: Cycle
        let next: CivilDate
        let mark: Mark

        private var canonical: String { Self.key(name) }
        private static func key(_ text: String) -> String {
            text.lowercased().filter { $0.isLetter || $0.isNumber }
        }

        func proposed(in saved: [Subscription], on today: CivilDate) throws -> Subscription? {
            guard !canonical.isEmpty, !name.contains(where: \.isNewline), name.count <= 64,
                  next >= today, next.month.isSelectable, let price = currency.parse(amount) else {
                throw BatchError.invalid
            }
            let candidates = saved.filter {
                guard !$0.isExample else { return false }
                return Self.key($0.name) == canonical ||
                    (mark.artworkFile != nil && ($0.mark == mark || Mark.matching($0.name) == mark))
            }
            guard candidates.count <= 1 else { throw BatchError.conflict }
            if let existing = candidates.first {
                guard existing.currency == currency, existing.amount == price, existing.cycle == cycle,
                      existing.nextUnpaid(onOrAfter: today) == next else { throw BatchError.conflict }
                return nil
            }
            return Subscription(name: name, amount: price, currency: currency,
                                first: next, cycle: cycle, mark: mark)
        }
    }

    enum BatchError: Error { case invalid, conflict, invariant }
    let displayCurrency: Currency
    let records: [Record]

    @discardableResult
    func apply(to state: inout WidgetState, on today: CivilDate) throws -> Int {
        guard (1...500).contains(records.count) else { throw BatchError.invalid }
        try state.validate()
        var updated = state
        let before = state.ledger.subscriptions
        for record in records {
            if let plan = try record.proposed(in: updated.ledger.subscriptions, on: today) {
                try updated.save(plan, replacing: nil, currency: plan.currency)
            }
        }
        try updated.changeCurrency(to: displayCurrency)
        try updated.validate()
        guard updated.ledger.subscriptions.starts(with: before),
              state.selection == updated.selection, state.sundayFirst == updated.sundayFirst else {
            throw BatchError.invariant
        }
        state = updated
        return updated.ledger.subscriptions.count - before.count
    }
}
