import Foundation

struct WidgetUpdates {
    let dates: [Date]
    let nextRefresh: Date

    /// The active entry and scheduled changes before the next refresh can
    /// actually be tapped. Retain all fallback entries for privacy, rate
    /// expiry and midnight, without tripling their archived view trees.
    func prepareNeighbors(at date: Date) -> Bool {
        date == dates.first || date < nextRefresh
    }

    init(start: Date, zone: TimeZone, agenda: AgendaSnapshot?, calendarEnabled: Bool,
         usesRates: Bool, rates: ReferenceRates?, showsRows: Bool = true,
         browsing: Bool = false, needsRefresh: Bool = false) {
        let midnights = RefreshPlan.dates(start: start, zone: zone)
        var next = midnights.dropFirst().first ?? start.addingTimeInterval(3600)
        // A button only needs the new page, cache expirations, and the next
        // local midnight. Normal timelines retain a week of fallback dates.
        var scheduled = Set(midnights.prefix(browsing ? 2 : midnights.count))
        if browsing {
            next = min(next, start.addingTimeInterval(needsRefresh ? 60 : 1800))
            if let agenda {
                next = min(next, max(start.addingTimeInterval(60), agenda.checkedAt.addingTimeInterval(1800)))
            }
        }
        if calendarEnabled {
            next = min(next, start.addingTimeInterval(30 * 60))
            if let agenda {
                let expiry = agenda.checkedAt.addingTimeInterval(6 * 3600)
                if expiry > start { scheduled.insert(expiry) }
                for event in agenda.events where showsRows {
                    for change in [event.start, event.effectiveEnd] where change > start && change < expiry {
                        scheduled.insert(change)
                    }
                }
            }
        }
        if usesRates {
            next = min(next, start.addingTimeInterval(rates == nil || rates?.stale(at: start) == true ? 3600 : 6 * 3600))
            if let rates, !rates.stale(at: start) {
                let expiry = rates.date.adding(days: 5).interval(in: ReferenceRates.marketZone).start
                if expiry > start { scheduled.insert(expiry) }
            }
        }
        dates = scheduled.sorted()
        nextRefresh = next
    }
}

#if os(macOS)
/// Assemble the timeline outside SwiftUI. Interactive turns use the shared
/// snapshot and local quotes. Only scheduled refreshes may contact the ECB.
/// The injected reads also let tests exercise the real provider without TCC.
struct WidgetInputs {
    let state: WidgetState
    let status: AgendaStatus
    let snapshot: AgendaSnapshot?
    let quotes: ReferenceRates?
    let plan: WidgetUpdates

    private static func calendarSnapshot(_ prefs: AgendaPreferences, _ now: Date, _ zone: TimeZone,
                                         _ month: Month, _ markersOnly: Bool) async throws -> AgendaSnapshot {
        let result = try await AppleCalendar.shared.read(preferences: prefs, now: now, zone: zone,
                                                          month: month, markersOnly: markersOnly)
        return result.snapshot
    }

    static func load(
        store: CalendarStore, zone: TimeZone, showsMonth: Bool, showsRows: Bool,
        clock: () -> Date = Date.init,
        access: () -> AppleCalendar.Access = { AppleCalendar.access },
        readCalendar: (AgendaPreferences, Date, TimeZone, Month, Bool) async throws -> AgendaSnapshot = calendarSnapshot,
        refreshRates: (RateCache, Date) async throws -> Void = { cache, now in
            _ = try await cache.refresh(now: now)
        }
    ) async throws -> WidgetInputs {
        let initial = showsMonth ? try store.read() : ((try? store.read()) ?? WidgetState())
        let cache = AgendaCache(store: store)
        let prefs = try cache.preferences()
        let start = clock()
        let today = CivilDate(local: start, timeZone: zone)
        let month = initial.month(on: today)
        let browsing = initial.recentlyBrowsed(at: start)
        var status: AgendaStatus = .off
        var snapshot: AgendaSnapshot?
        var needsRefresh = false
        var didSuspend = false

        if prefs.enabled {
            switch access() {
            case .allowed where browsing:
                snapshot = cache.load(at: start, zone: zone)
                let checked = snapshot?.checkedAt ?? .distantPast
                status = start.timeIntervalSince(checked) < 1800 ? .ready : .cached
                needsRefresh = status == .cached
                if showsMonth, month >= today.month, snapshot?.covers(month) != true {
                    // For a distant month (or a pre-upgrade cache), ask just
                    // for dates on these pages. Never replace the shared agenda
                    // with a partial result or extend its expiration.
                    didSuspend = true
                    if let extra = try? await readCalendar(prefs, start, zone, month, true) {
                        if let saved = snapshot {
                            snapshot = saved.includingMarkers(extra.busy)
                        } else if !showsRows {
                            snapshot = extra
                        }
                    }
                    needsRefresh = true
                }
            case .allowed:
                didSuspend = true
                if let fresh = try? await readCalendar(prefs, start, zone, month, false) {
                    if access() == .allowed {
                        try cache.save(fresh, expected: prefs)
                        snapshot = fresh
                        status = .ready
                    }
                } else {
                    status = .cached
                    snapshot = cache.load(at: start, zone: zone)
                }
            case .undecided:
                // The extension never asks for new access. A Mac can grant
                // the containing app permission independently of its widget.
                status = .cached
                snapshot = cache.load(at: start, zone: zone)
            case .denied:
                status = .permission
                try? cache.purge()
            }
        }

        let rates = RateCache(store: store)
        if !browsing && showsMonth && !initial.ledger.foreignCurrencies.isEmpty {
            didSuspend = true
            try? await refreshRates(rates, start)
        }
        let now = clock()
        let state = didSuspend && showsMonth ? try store.read() : initial
        let options = try cache.preferences()
        if options != prefs || (options.enabled && access() == .denied) {
            snapshot = nil
            status = options.enabled ? .permission : .off
            if options == prefs { try? cache.purge() }
        }
        let usesRates = showsMonth && !state.ledger.foreignCurrencies.isEmpty
        let quotes = usesRates ? rates.read(at: now) : nil
        if browsing && usesRates && (quotes?.stale(at: now) != false ||
            now.timeIntervalSince(quotes?.fetchedAt ?? .distantPast) >= 6 * 3600) {
            needsRefresh = true
        }
        let plan = WidgetUpdates(start: now, zone: zone, agenda: snapshot, calendarEnabled: options.enabled,
                                 usesRates: usesRates, rates: quotes, showsRows: showsRows,
                                 browsing: browsing, needsRefresh: needsRefresh)
        return WidgetInputs(state: state, status: status, snapshot: snapshot, quotes: quotes, plan: plan)
    }
}
#endif
