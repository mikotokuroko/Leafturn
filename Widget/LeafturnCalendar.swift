import Foundation
import SwiftUI
import WidgetKit

enum CalendarSurface: Sendable {
    case month, agenda, portrait

    init(_ family: WidgetFamily) {
        #if compiler(>=6.4)
        if #available(macOS 27.0, *), family == .systemExtraLargePortrait {
            self = .portrait
            return
        }
        #endif
        self = family == .systemMedium ? .agenda : .month
    }

    static var families: [WidgetFamily] {
        var values: [WidgetFamily] = [.systemMedium, .systemLarge]
        #if compiler(>=6.4)
        if #available(macOS 27.0, *) { values.append(.systemExtraLargePortrait) }
        #endif
        return values
    }

    var eventLimit: Int {
        switch self {
        case .month: return 0
        case .agenda: return 4
        case .portrait: return 6
        }
    }
}

struct CalendarEntry: TimelineEntry {
    enum Content {
        case month(CalendarPage)
        case agenda(AgendaPresentation)
        case portrait(CalendarPage)
        case unavailable
    }

    let date: Date
    let content: Content

    static func sample(for family: WidgetFamily, at date: Date = Date()) -> CalendarEntry {
        // Widget gallery previews must never read the ledger or real events.
        make(for: CalendarSurface(family), at: date, state: WidgetState(), rates: nil, events: .off)
    }

    static func make(for surface: CalendarSurface, at date: Date, zone: TimeZone = .current,
                     state: WidgetState, rates: ReferenceRates?, events: AgendaPresentation,
                     prepareNeighbors: Bool = true) -> CalendarEntry {
        guard surface != .agenda else {
            return CalendarEntry(date: date, content: .agenda(events))
        }
        let page = CalendarPage(state: state, today: CivilDate(local: date, timeZone: zone),
                                rates: rates, at: date, events: events, prepareNeighbors: prepareNeighbors)
        return CalendarEntry(date: date, content: surface == .month ? .month(page) : .portrait(page))
    }
}

struct CalendarProvider: TimelineProvider {
    func placeholder(in context: Context) -> CalendarEntry { .sample(for: context.family) }

    func getSnapshot(in context: Context, completion: @escaping (CalendarEntry) -> Void) {
        guard !context.isPreview else { completion(.sample(for: context.family)); return }
        let now = Date()
        do {
            let store = try CalendarStore.shared()
            let surface = CalendarSurface(context.family)
            let state = surface == .agenda ? WidgetState() : try store.read()
            let source = AgendaCache(store: store)
            let prefs = try source.preferences()
            let access = AppleCalendar.access
            let status: AgendaStatus = !prefs.enabled ? .off : (access == .denied ? .permission : .cached)
            let snapshot = status == .cached ? source.load(at: now, zone: .current) : nil
            let agenda = AgendaPresentation(status: status, snapshot: snapshot, at: now, eventLimit: surface.eventLimit)
            let rates = surface == .agenda ? nil : RateCache(store: store).read()
            completion(.make(for: surface, at: now, state: state, rates: rates, events: agenda))
        } catch {
            completion(CalendarEntry(date: now, content: .unavailable))
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<CalendarEntry>) -> Void) {
        let surface = CalendarSurface(context.family)
        Task {
            do {
                let zone = TimeZone.current
                let inputs = try await WidgetInputs.load(store: CalendarStore.shared(), zone: zone,
                                                         showsMonth: surface != .agenda, showsRows: surface != .month)
                let entries = inputs.plan.dates.map { date -> CalendarEntry in
                    let view = AgendaPresentation(status: inputs.status, snapshot: inputs.snapshot, at: date,
                                                  zone: zone, eventLimit: surface.eventLimit)
                    return .make(for: surface, at: date, zone: zone, state: inputs.state,
                                 rates: inputs.quotes, events: view,
                                 prepareNeighbors: inputs.plan.prepareNeighbors(at: date))
                }
                completion(Timeline(entries: entries, policy: .after(inputs.plan.nextRefresh)))
            } catch {
                let now = Date()
                completion(Timeline(entries: [CalendarEntry(date: now, content: .unavailable)],
                                    policy: .after(now.addingTimeInterval(900))))
            }
        }
    }
}

struct WidgetSurface: View {
    let entry: CalendarEntry
    @Environment(\.colorScheme) private var scheme
    @Environment(\.widgetRenderingMode) private var mode

    private var destination: URL {
        if case .agenda(let events) = entry.content { return events.destination }
        return Leafturn.settingsURL
    }

    var body: some View {
        Group {
            switch entry.content {
            case .month(let page):
                CalendarFace(page: page, fullColor: mode == .fullColor, dark: scheme == .dark)
            case .agenda(let events):
                UpcomingAgenda(events: events, instant: entry.date, fullColor: mode == .fullColor)
            case .portrait(let page):
                PortraitCalendar(page: page, fullColor: mode == .fullColor, dark: scheme == .dark)
            case .unavailable:
                VStack(spacing: 10) {
                    Image(systemName: "calendar.badge.exclamationmark").font(.largeTitle)
                    Text("Calendar unavailable").font(.headline)
                    Text("Open Leafturn to check shared storage.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .padding(22)
            }
        }
        .containerBackground(for: .widget) {
            Color(white: scheme == .dark ? 0.115 : 0.997)
        }
        .widgetURL(destination)
    }
}

@main
struct LeafturnCalendar: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Leafturn.kind, provider: CalendarProvider()) { entry in
            WidgetSurface(entry: entry)
        }
        .configurationDisplayName("Leafturn")
        .description("Choose Large for the month or Medium for upcoming events. Place both on your desktop.")
        .supportedFamilies(CalendarSurface.families)
        .contentMarginsDisabled()
    }
}
