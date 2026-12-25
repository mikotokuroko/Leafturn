import SwiftUI

@MainActor
struct UpcomingList: View {
    @ObservedObject var model: SetupModel

    private struct EventRow: Identifiable {
        let id: String
        let event: AgendaEvent
    }

    private struct DayGroup: Identifiable {
        let id: CivilDate
        let events: [EventRow]
        let bills: [Renewal]
    }

    private var groups: [DayGroup] {
        let start = model.day ?? model.today
        let end = model.day ?? min(Month.latest.last, start.adding(days: model.horizon - 1))
        let plans = model.state.ledger.subscriptions
        var bills: [CivilDate: [Renewal]] = [:]
        for offset in 0...max(0, start.month.serial.distance(to: end.month.serial)) {
            let month = start.month.adding(offset)
            for plan in plans {
                for item in plan.renewals(in: month) where item.date >= start && item.date <= end {
                    bills[item.date, default: []].append(item)
                }
            }
        }
        var events: [CivilDate: [AgendaEvent]] = [:]
        if model.preferences.enabled && model.permission == .allowed {
            for event in model.events {
                if let day = model.day {
                    if event.occurs(on: day, zone: .current) { events[day, default: []].append(event) }
                } else {
                    let day = max(start, CivilDate(local: event.start))
                    guard day <= end && event.effectiveEnd > model.clock else { continue }
                    events[day, default: []].append(event)
                }
            }
        }
        return Set(bills.keys).union(events.keys).sorted().map { date in
            // macOS List reuses rows across sections. An index by itself
            // gives the first event on every day the same identity.
            let rows = (events[date] ?? []).enumerated().map { offset, event in
                EventRow(id: "\(date)-\(offset)-\(event.start.timeIntervalSinceReferenceDate)", event: event)
            }
            return DayGroup(id: date, events: rows, bills: Order.date.sorted(bills[date] ?? []))
        }
    }

    var body: some View {
        let sections = groups
        VStack(alignment: .leading, spacing: 10) {
            if let day = model.day {
                Button {
                    model.day = nil
                    model.refreshEvents()
                } label: {
                    Label("All upcoming", systemImage: "chevron.left")
                }.buttonStyle(.link)
                Text(day.longLabel).font(.title3.bold())
            } else {
                HStack {
                    Text("Next \(model.horizon) days").font(.title3.bold())
                    Spacer()
                    if model.loadingEvents { ProgressView().controlSize(.small) }
                    Button { model.refresh() } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("Refresh agenda")
                }
            }
            if !model.preferences.enabled || model.permission != .allowed || model.calendarError != nil {
                Button { model.section = .settings } label: {
                    Label(model.preferences.enabled ? "Check Calendar access" : "Connect Apple Calendar",
                          systemImage: "calendar")
                }.buttonStyle(.link)
            }
            if sections.isEmpty {
                ContentUnavailableView(model.day == nil ? "Nothing upcoming" : "Nothing scheduled",
                                       systemImage: "calendar")
            } else {
                List {
                    ForEach(sections) { group in
                        Section {
                            ForEach(group.events) { item in
                                eventRow(item.event, day: group.id)
                            }
                            ForEach(group.bills) { bill in
                                billRow(bill)
                            }
                        } header: {
                            if model.day == nil {
                                Text(group.id == model.today ? "Today" : group.id.longLabel)
                                    .fontWeight(.semibold)
                            }
                        }
                    }
                }.listStyle(.inset)
            }
            if model.day == nil, model.horizon < 730 {
                Button("Show another \(min(45, 730 - model.horizon)) days") {
                    model.horizon = min(model.horizon + 45, 730)
                    model.refreshEvents()
                }.buttonStyle(.link)
            }
            Text("Checkmarks are saved locally. Leafturn never pays a bill or edits Calendar.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func eventRow(_ event: AgendaEvent, day: CivilDate) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "calendar")
                .foregroundStyle(Color(rgb: event.color)).font(.system(size: 18))
                .frame(width: 27)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.label).lineLimit(2).privacySensitive()
                Text(event.allDay ? "All day" : event.start.formatted(date: .omitted, time: .shortened)
                    + " – " + event.end.formatted(date: event.end >= day.interval(in: .current).end ? .abbreviated : .omitted,
                                                   time: .shortened))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text("Event").font(.caption).foregroundStyle(.secondary)
        }.padding(.vertical, 3)
    }

    private func billRow(_ bill: Renewal) -> some View {
        HStack(spacing: 10) {
            ServiceIcon(mark: bill.subscription.mark, size: 27)
            VStack(alignment: .leading, spacing: 2) {
                Text(bill.subscription.name).lineLimit(1)
                Text(bill.paid ? "Paid" : "Renewal").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(bill.currency.original(bill.amount)).monospacedDigit().lineLimit(1)
            Button(bill.paid ? "Undo Paid" : "Mark Paid") { model.changePayment(bill) }
                .buttonStyle(.bordered)
        }.padding(.vertical, 4)
    }
}
