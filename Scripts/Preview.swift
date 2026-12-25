import AppKit
import Foundation
import SwiftUI
import WidgetKit

/// Local interface checks only. Preview never opens the shared store,
/// contacts EventKit or uses exchange rates. All dates and prices are fixtures.
@main struct WidgetPreview {
    @MainActor static func main() throws {
        guard CommandLine.arguments.count == 2 else { throw CocoaError(.fileNoSuchFile) }
        let target = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)

        @MainActor func fixture(_ day: CivilDate, dense: Bool = false, hidden: Bool = false,
                                status: AgendaStatus = .ready, empty: Bool = false, limit: Int = 6) throws -> CalendarPage {
            var state = WidgetState()
            state.ledger.currency = .aud
            let services: [(Mark, Int, Int)] = dense
                ? [(.chatGPT, 1, 1200), (.claude, 16, 344), (.netflix, 17, 599), (.iCloud, 18, 99),
                   (.appleMusic, 21, 300), (.spotify, 21, 899), (.youTube, 30, 1111), (.googleOne, 31, 210)]
                : [(.chatGPT, 11, 2500), (.appleMusic, 14, 649), (.iCloud, 19, 449)]
            for (mark, d, amount) in services {
                let plan = Subscription(name: mark.title, amount: amount, currency: .aud,
                                        first: CivilDate(day.month, d), mark: mark)
                state.ledger.subscriptions.append(plan)
                if dense && [1, 18, 21].contains(d) {
                    try state.setPaid(true, id: plan.id, on: plan.first, amount: amount, currency: .aud)
                }
            }
            let now = day.noon().addingTimeInterval(-3 * 3600)
            func timed(_ title: String, _ offset: Int, _ minutes: Double, _ color: UInt32) -> AgendaEvent {
                let start = day.adding(days: offset).noon().addingTimeInterval(minutes * 60)
                return AgendaEvent(title: title, start: start, end: start.addingTimeInterval(3600),
                                   allDay: false, color: color)
            }
            let next = day.adding(days: 1).interval(in: .current)
            let items: [AgendaEvent] = empty ? [] : [
                timed(dense ? "Annual studio and accessibility planning appointment" : "Design review", 0, -90, 0x2686EA),
                AgendaEvent(title: "Studio day", start: next.start, end: next.end, allDay: true, color: 0x8F66DD),
                timed("Lunch with Jess", 3, 30, 0xEE8249),
                timed("Piano lesson", 5, 375, 0x2AABA0),
                timed("Project check-in", 6, 195, 0x2686EA),
                timed("Dentist", 11, 165, 0x8F66DD)
            ]
            let snapshot = AgendaSnapshot(events: Array(items.prefix(limit)), now: now, zone: .current, hideTitles: hidden, month: day.month)
            let agenda = AgendaPresentation(status: status, snapshot: snapshot, at: now, eventLimit: 6)
            return CalendarPage(state: state, today: day, at: now, events: agenda, prepareNeighbors: true)
        }

        @MainActor func render(_ name: String, _ page: CalendarPage, dark: Bool, muted: Bool = false,
                               width: CGFloat = 344, mediumHeight: CGFloat = 160,
                               portrait: Bool = false, only: String? = nil, turn: Int? = nil) throws {
            let shape = RoundedRectangle(cornerRadius: 30 * width / 344, style: .continuous)
            let paper = Color(white: dark ? (muted ? 0.07 : 0.115) : 0.997)
            let stroke = Color.white.opacity(dark ? 0.12 : 0.5)
            @MainActor func card<V: View>(_ view: V, height: CGFloat) -> some View {
                view.frame(width: width, height: height)
                    .saturation(muted ? 0 : 1).opacity(muted ? 0.78 : 1)
                    .background(paper).clipShape(shape)
                    .overlay(shape.strokeBorder(stroke, lineWidth: 0.6))
                    .compositingGroup().shadow(color: .black.opacity(0.2), radius: 9, y: 5)
            }
            let view = VStack(spacing: 16 * width / 344) {
                if portrait {
                    card(PortraitCalendar(page: page, fullColor: !muted, dark: dark), height: width * 704 / 344)
                } else {
                    if only != "medium" {
                        card(CalendarFace(page: page, fullColor: !muted, dark: dark, previewStep: turn), height: width)
                    }
                    if only != "large" {
                        card(UpcomingAgenda(events: page.events, instant: page.instant, fullColor: !muted),
                             height: mediumHeight)
                    }
                }
            }
            .padding(24)
            .background(LinearGradient(colors: dark
                                       ? [Color(rgb: 0x070B13), Color(rgb: 0x1B2836), Color(rgb: 0x3E5661)]
                                       : [Color(rgb: 0xE1E6EA), Color(rgb: 0xB6CFD8), Color(rgb: 0x86A2BC)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing))
            .environment(\.colorScheme, dark ? .dark : .light)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            guard let image = renderer.cgImage,
                  let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
            else { throw CocoaError(.fileWriteUnknown) }
            try data.write(to: target.appendingPathComponent(name + ".png"), options: .atomic)
            print(name, image.width, image.height)
        }

        let january = CivilDate(2027, 1, 8)
        let normal = try fixture(january)
        let dense = try fixture(CivilDate(2026, 3, 17), dense: true)
        precondition(normal.rows == 5 && dense.rows == 6)
        // Match the spacing of the supplied January example with bundled art.
        let referenceDay = CivilDate(2026, 12, 25)
        var reference = WidgetState()
        reference.ledger.currency = .aud
        reference.show(january.month, on: referenceDay)
        for (day, service) in [(2, Mark.chatGPT), (6, .googleOne), (18, .spotify),
                               (21, .claude), (24, .iCloud), (28, .netflix)] {
            reference.ledger.subscriptions.append(
                Subscription(name: service.title, amount: 499, currency: .aud,
                             first: CivilDate(january.month, day), mark: service))
        }
        let referencePage = CalendarPage(state: reference, today: referenceDay, at: referenceDay.noon())
        try render("Reference", referencePage, dark: false, only: "large")
        try render("Next", normal, dark: false, only: "large", turn: 1)
        try render("NextActual", normal.neighbor(by: 1)!, dark: false, only: "large")
        try render("Previous", dense, dark: true, muted: true, only: "large", turn: -1)
        try render("PreviousActual", dense.neighbor(by: -1)!, dark: true, muted: true, only: "large")
        try render("Pair", normal, dark: false)
        try render("Night", normal, dark: true)
        try render("Large", normal, dark: true, only: "large")
        try render("Medium", normal, dark: true, only: "medium")
        try render("Three", try fixture(january, limit: 3), dark: false, only: "medium")
        try render("Two", try fixture(CivilDate(2026, 12, 25), limit: 2), dark: true, only: "medium")
        try render("Leap", try fixture(CivilDate(2028, 2, 29), limit: 1), dark: false, only: "medium")
        try render("Tint", normal, dark: true, muted: true)
        try render("Six", dense, dark: true)
        try render("TintSix", dense, dark: true, muted: true, only: "large")
        try render("Compact", dense, dark: false, width: 278, mediumHeight: 130)
        try render("Portrait", normal, dark: true, portrait: true)
        try render("Private", try fixture(january, hidden: true, status: .cached), dark: false)
        try render("Empty", try fixture(january, empty: true), dark: true)
        try render("Denied", try fixture(january, status: .permission), dark: false)
        try render("Blank", CalendarPage(state: WidgetState(), today: january, at: january.noon()), dark: false)
    }
}
