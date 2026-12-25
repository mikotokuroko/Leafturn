import AppKit
import Foundation
import WidgetKit

/// Local, explicit command-line imports only. No URL or App Intent can
/// trigger an import. Input is read from standard input and never logged.
enum LocalCommands {
    @MainActor static func handle() -> Bool {
        let arguments = CommandLine.arguments.dropFirst()
        guard let action = arguments.first,
              ["--check-import", "--apply-import", "--verify-import", "--inspect-widget", "--refresh-widget"].contains(action)
        else { return false }
        guard arguments.count == 1 else { exit(64) }
        if action == "--refresh-widget" || action == "--inspect-widget" {
            if action == "--refresh-widget" {
                WidgetCenter.shared.reloadTimelines(ofKind: Leafturn.kind)
            }
            WidgetCenter.shared.getCurrentConfigurations { result in
                switch result {
                case .success(let values):
                    let kinds = values.filter { $0.kind == Leafturn.kind }
                    var portrait = 0
                    #if compiler(>=6.4)
                    if #available(macOS 27.0, *) {
                        portrait = kinds.filter { $0.family == .systemExtraLargePortrait }.count
                    }
                    #endif
                    print("Leafturn configurations", kinds.count,
                          "large", kinds.filter { $0.family == .systemLarge }.count,
                          "medium", kinds.filter { $0.family == .systemMedium }.count, "portrait", portrait)
                    exit(0)
                case .failure:
                    print("WidgetKit configuration check unavailable")
                    exit(2)
                }
            }
            RunLoop.main.run(until: Date().addingTimeInterval(12))
            exit(2)
        }

        do {
            let bytes = FileHandle.standardInput.readDataToEndOfFile()
            guard bytes.count <= 256 * 1024 else { exit(64) }
            let batch = try JSONDecoder().decode(SubscriptionBatch.self, from: bytes)
            let store = try CalendarStore.shared()
            guard FileManager.default.fileExists(atPath: store.file.path) else {
                print("No existing ledger at the signed app group. Nothing written.")
                exit(3)
            }
            let today = CivilDate(local: Date())
            let before = try store.read()
            var proposed = before
            let count = try batch.apply(to: &proposed, on: today)
            let data = try JSONEncoder().encode(proposed)
            var decoded = try JSONDecoder().decode(WidgetState.self, from: data)
            let repeated = try batch.apply(to: &decoded, on: today)
            guard decoded == proposed, repeated == 0 else { throw SubscriptionBatch.BatchError.invariant }
            if action == "--check-import" {
                print("Existing ledger validated. Entries to insert", count,
                      "repeat insertions", repeated, "preferences and payments preserved")
                return true
            }
            if action == "--apply-import" {
                let saved = try store.change { value in
                    guard before == value else { throw LedgerError.changedFile }
                    value = proposed
                }
                guard saved == proposed, try store.read() == proposed else { throw LedgerError.changedFile }
                print("New local entries", count)
                WidgetCenter.shared.reloadTimelines(ofKind: Leafturn.kind)
            } else {
                guard before == proposed, count == 0 else { throw SubscriptionBatch.BatchError.conflict }
            }
            // Verify each requested date in the exact page used by WidgetKit.
            // Only explicit input fields, never unrelated records, are printed.
            let fresh = try CalendarStore.shared().read()
            guard fresh == proposed else { throw LedgerError.changedFile }
            for record in batch.records {
                var state = fresh
                state.show(record.next.month, on: today)
                let page = CalendarPage(state: state, today: today)
                let day = page.cells.first { $0.day == record.next && $0.active }
                guard day?.sticker != nil,
                      try record.proposed(in: fresh.ledger.subscriptions, on: today) == nil else {
                    throw SubscriptionBatch.BatchError.invariant
                }
                print("Verified", record.mark.rawValue, record.currency.rawValue, record.amount,
                      record.cycle.rawValue, record.next.description, "weekday", record.next.weekday)
            }
            print("Display currency", fresh.ledger.currency.rawValue)
        } catch SubscriptionBatch.BatchError.conflict {
            print("A requested service already exists with different details. No conflicting entry was changed.")
            exit(4)
        } catch {
            print("Validation failed. Verify the input, app group and existing file format.")
            exit(5)
        }
        return true
    }
}
