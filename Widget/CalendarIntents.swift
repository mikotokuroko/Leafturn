import AppIntents
import Foundation
import WidgetKit

// Shared target membership lets the system run the same transaction in
// either process. These are widget controls, not standalone shortcuts.
struct BrowseCalendarIntent: AppIntent {
    static var title: LocalizedStringResource = "Change Leafturn month"
    static var openAppWhenRun: Bool = false
    static var isDiscoverable: Bool = false

    @Parameter(title: "Page") var page: String
    @Parameter(title: "Local day") var stamp: String
    @Parameter(title: "Step") var step: Int

    init() {}

    init(_ model: CalendarPage, by delta: Int) {
        page = model.month.first.description
        stamp = model.today.description
        step = delta
    }

    func perform() async throws -> some IntentResult {
        guard let start = CivilDate(iso: page), start.day == 1, start.month.isSelectable,
              let origin = CivilDate(iso: stamp) else { throw WidgetProblem.stale }
        try CalendarStore.shared().change { state in
            let now = Date()
            state.navigate(from: start.month, by: step, on: origin, today: CivilDate(local: now), at: now)
        }
        // WidgetKit requests a new timeline upon successful completion.
        return .result()
    }
}
