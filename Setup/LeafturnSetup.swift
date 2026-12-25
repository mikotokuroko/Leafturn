import AppKit
import Combine
import EventKit
import SwiftUI
import WidgetKit

@main
struct LeafturnMain {
    @MainActor static func main() {
        if LocalCommands.handle() { return }
        LeafturnSetup.main()
    }
}

/// Closing setup leaves WidgetKit in charge of the desktop.
@MainActor
struct LeafturnSetup: App {
    @NSApplicationDelegateAdaptor(SetupDelegate.self) private var delegate
    @StateObject private var model = SetupModel()

    var body: some Scene {
        Window("Leafturn", id: "setup") {
            SetupView(model: model)
                .onAppear {
                    model.refresh()
                    NSApp.activate()
                }
                .onOpenURL { url in
                    model.open(url)
                    NSApp.activate()
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    model.refresh()
                }
                .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)
                    .debounce(for: .milliseconds(420), scheduler: RunLoop.main)) { _ in
                        model.refreshEvents()
                }
                .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange)) { _ in
                    model.refresh()
                }
                .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                    model.refresh()
                }
                .onReceive(Timer.publish(every: 60, tolerance: 5, on: .main, in: .common).autoconnect()) { now in
                    model.advance(to: now)
                }
        }
        .windowResizability(.contentSize)
    }
}

@MainActor
final class SetupDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct EditorSession: Identifiable {
    let id = UUID()
    let original: Subscription?
    let currency: Currency
    var preset: Mark? = nil
}

enum SetupSection: String, CaseIterable {
    case subscriptions = "Subscriptions"
    case agenda = "Upcoming"
    case settings = "Settings"
}

@MainActor
final class SetupModel: ObservableObject {
    @Published private(set) var state = WidgetState()
    @Published private(set) var problem: String?
    @Published var editor: EditorSession?
    @Published var day: CivilDate?
    @Published var message: String?
    @Published var section: SetupSection = .subscriptions
    @Published var preferences = AgendaPreferences()
    @Published var calendars: [CalendarChoice] = []
    @Published var events: [AgendaEvent] = []
    @Published var permission = AppleCalendar.access
    @Published var calendarError: String?
    @Published var loadingEvents = false
    @Published var requesting = false
    @Published var horizon = 45
    @Published var rates: ReferenceRates?
    @Published var fetchingRates = false
    @Published var showRates = false
    @Published var rateIssue: String?
    @Published var clock = Date()
    private var eventRequest: Task<Void, Never>?
    private let isolated: CalendarStore?

    init(isolated: CalendarStore? = nil) { self.isolated = isolated }
    var today: CivilDate { CivilDate(local: clock) }
    var page: CalendarPage { CalendarPage(state: state, today: today, rates: rates, at: clock) }
    var activeMonth: Month { state.month(on: today) }

    private func storage() throws -> CalendarStore { try isolated ?? CalendarStore.shared() }
    private func reloadWidget() {
        if isolated == nil { WidgetCenter.shared.reloadTimelines(ofKind: Leafturn.kind) }
    }

    func refresh() {
        do {
            let store = try storage()
            clock = Date()
            state = try store.read()
            problem = nil
            rates = RateCache(store: store).read(at: clock)
            if isolated == nil {
                preferences = try AgendaCache(store: store).preferences()
                refreshEvents()
                refreshRates()
            }
        } catch {
            problem = error.localizedDescription
        }
    }

    func open(_ url: URL) {
        refresh()
        guard editor == nil, problem == nil else { return }
        day = nil
        if let preset = Leafturn.requestedService(url) {
            edit(preset: preset)
        } else if url == Leafturn.settingsURL {
            section = .subscriptions
        } else if url == Leafturn.agendaURL {
            section = .agenda
        } else if url == Leafturn.ratesURL || url == Leafturn.calendarURL {
            showRates = url == Leafturn.ratesURL
            section = .settings
        } else if let requested = Leafturn.requestedDay(url) {
            day = requested
            section = .agenda
            refreshEvents()
        }
    }

    func edit(_ plan: Subscription? = nil, preset: Mark? = nil) {
        editor = EditorSession(original: plan, currency: plan?.currency ?? state.ledger.currency, preset: preset)
    }

    @discardableResult
    func save(_ mutation: (inout WidgetState) throws -> Void) -> Bool {
        do {
            state = try storage().change(mutation)
            problem = nil
            clock = Date()
            reloadWidget()
            refreshRates()
            return true
        } catch {
            refresh()
            message = error.localizedDescription
            return false
        }
    }

    func changePayment(_ item: Renewal) {
        save {
            try $0.setPaid(!item.paid, id: item.subscription.id, on: item.date,
                           amount: item.amount, currency: item.currency)
        }
    }

    /// Active only while setup is open. The desktop uses system timelines.
    func advance(to now: Date) {
        guard isolated == nil else { return }
        if CivilDate(local: now) != today || permission != AppleCalendar.access {
            refresh()
            return
        }
        clock = now
        if let rates, now.timeIntervalSince(rates.fetchedAt) >= 6 * 3600 || rates.stale(at: now) {
            refreshRates()
        }
    }

    func refreshRates(force: Bool = false) {
        guard isolated == nil, !fetchingRates, !state.ledger.foreignCurrencies.isEmpty,
              let store = try? storage() else { return }
        let cache = RateCache(store: store)
        fetchingRates = true
        Task {
            defer { fetchingRates = false }
            do {
                let value = try await cache.refresh(force: force)
                rateIssue = nil
                if value != rates {
                    rates = value
                    clock = Date()
                    reloadWidget()
                }
            } catch {
                rates = cache.read()
                rateIssue = rates == nil ? "Couldn’t reach the ECB. Totals requiring a rate are hidden."
                    : "Couldn’t refresh. The last available rate is shown below."
            }
        }
    }

    /// This is the sole permission request, triggered only by Connect Calendar.
    func connect() async {
        guard !requesting, isolated == nil else { return }
        requesting = true
        defer { requesting = false }
        do {
            if AppleCalendar.access == .undecided {
                let source = EKEventStore()
                _ = try await source.requestFullAccessToEvents()
            }
            permission = AppleCalendar.access
            guard permission == .allowed else {
                calendarError = "Calendar access is off. You can allow Leafturn in System Settings under Privacy & Security → Calendars."
                return
            }
            await AppleCalendar.shared.reset()
            configure { $0.enabled = true }
        } catch {
            calendarError = "Couldn’t request Calendar access. You can try again in Settings."
        }
    }

    func configure(_ update: (inout AgendaPreferences) -> Void) {
        var next = preferences
        update(&next)
        do {
            try AgendaCache(store: storage()).configure(next)
            preferences = next
            events = []
            if !next.enabled { calendars = [] }
            reloadWidget()
            refreshEvents()
        } catch {
            calendarError = "Couldn’t save Calendar preferences."
        }
    }

    func refreshEvents() {
        guard isolated == nil, let store = try? storage() else { return }
        eventRequest?.cancel()
        clock = Date()
        permission = AppleCalendar.access
        let prefs = preferences
        let cache = AgendaCache(store: store)
        calendarError = nil
        loadingEvents = false
        guard prefs.enabled && permission == .allowed else {
            let hadContent = !events.isEmpty
            events = []
            calendars = []
            if prefs.enabled {
                try? cache.purge()
                if hadContent { reloadWidget() }
            }
            return
        }
        let now = clock
        let zone = TimeZone.current
        let month = activeMonth
        let span = horizon
        let focus = day
        loadingEvents = true
        eventRequest = Task {
            defer { if !Task.isCancelled { loadingEvents = false } }
            do {
                let result = try await AppleCalendar.shared.read(preferences: prefs, now: now, zone: zone,
                    month: month, horizon: span, includeChoices: true, focus: focus)
                guard !Task.isCancelled, self.preferences == prefs, AppleCalendar.access == .allowed else { return }
                let previous = cache.load(at: now, zone: zone)
                try cache.save(result.snapshot, expected: prefs)
                events = result.events
                calendars = result.choices
                if previous?.events != result.snapshot.events || previous?.busy != result.snapshot.busy {
                    reloadWidget()
                }
            } catch {
                guard !Task.isCancelled else { return }
                events = []
                calendarError = "Calendar couldn’t refresh. Reopen Leafturn to try again."
            }
        }
    }
}
