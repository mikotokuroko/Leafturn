import SwiftUI

@MainActor
struct SettingsPane: View {
    @ObservedObject var model: SetupModel
    @State private var choosing = false
    private var preferences: AgendaPreferences { model.preferences }
    private var ledger: Ledger { model.state.ledger }

    var body: some View {
        ScrollViewReader { reader in
        Form {
            Section("Display") {
                Picker("Show totals in", selection: Binding(
                    get: { ledger.currency },
                    set: { currency in model.save { try $0.changeCurrency(to: currency) } }
                )) {
                    ForEach(Currency.allCases) { currency in Text(currency.rawValue).tag(currency) }
                }
                Picker("Week starts on", selection: Binding(
                    get: { model.state.sundayFirst },
                    set: { value in model.save { $0.sundayFirst = value } }
                )) {
                    Text("Monday").tag(false)
                    Text("Sunday").tag(true)
                }
            }
            Section("Apple Calendar") {
                if preferences.enabled && model.permission == .allowed {
                    Toggle("Show events on the widget", isOn: Binding(
                        get: { preferences.enabled },
                        set: { value in model.configure { $0.enabled = value } }
                    ))
                    Toggle("Hide event titles", isOn: Binding(
                        get: { preferences.hideTitles },
                        set: { value in model.configure { $0.hideTitles = value } }
                    ))
                    Button { choosing = true } label: {
                        HStack {
                            Text("Calendars")
                            Spacer()
                            Text(preferences.selected.map { "\($0.count) selected" } ?? "All")
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("See upcoming events alongside renewals", systemImage: "calendar")
                            .fontWeight(.medium)
                        Text("macOS calls its read permission Full Access. Leafturn only reads events. It keeps a short local preview and never sends calendar details to the rate service.")
                            .font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        if model.permission == .denied {
                            Text("To connect, allow Leafturn under System Settings → Privacy & Security → Calendars.")
                                .font(.callout).fixedSize(horizontal: false, vertical: true)
                            if preferences.enabled {
                                Button("Disconnect Calendar") { model.configure { $0.enabled = false } }
                            }
                        } else {
                            Button(model.requesting ? "Connecting…" : "Connect Apple Calendar") {
                                Task { await model.connect() }
                            }
                            .disabled(model.requesting)
                        }
                    }.padding(.vertical, 3)
                }
                if let error = model.calendarError {
                    Text(error).font(.callout).foregroundStyle(.secondary)
                }
            }
            if !ledger.foreignCurrencies.isEmpty {
                Section("Exchange rates") { quotes }.id("rates")
            }
        }
        .formStyle(.grouped)
        .onAppear {
            if model.showRates {
                DispatchQueue.main.async { reader.scrollTo("rates", anchor: .top) }
            }
        }
        .onChange(of: model.showRates) { _, requested in
            if requested { reader.scrollTo("rates", anchor: .top) }
        }
        }
        .sheet(isPresented: $choosing) {
            CalendarPicker(model: model, selection: preferences.selected)
        }
    }

    @ViewBuilder private var quotes: some View {
        HStack {
            Link("European Central Bank", destination: ReferenceRates.source)
                .help("Open the public daily reference rates")
            Spacer()
            if model.fetchingRates {
                ProgressView().controlSize(.small)
            }
            Button("Refresh") { model.refreshRates(force: true) }
                .disabled(model.fetchingRates)
        }
        if let rates = model.rates {
            VStack(alignment: .leading, spacing: 4) {
                Text("Reference date \(rates.date.description)")
                Text("Checked \(rates.fetchedAt.formatted(date: .abbreviated, time: .shortened)) · \(TimeZone.current.identifier)")
                    .font(.caption).foregroundStyle(.secondary)
                if rates.stale(at: model.clock) {
                    Text("Rates are over four days old. Converted totals are hidden until a fresh quote arrives.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        ForEach(ledger.foreignCurrencies) { original in
            if let label = model.rates?.quoteLabel(from: original, to: ledger.currency) {
                Text(label).monospacedDigit().textSelection(.enabled)
            } else {
                Text("\(original.rawValue) to \(ledger.currency.rawValue) rate unavailable")
                    .foregroundStyle(.secondary)
            }
        }
        if let problem = model.rateIssue {
            Text(problem).font(.callout).foregroundStyle(.secondary)
        }
        Text("Estimates use the latest daily euro cross-rates, including for earlier months. Leafturn rounds only the combined total. If a quote is missing, the total stays hidden. Your bank may apply different rates or fees.")
            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

@MainActor
private struct CalendarPicker: View {
    @ObservedObject var model: SetupModel
    @State var selection: Set<String>?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Calendars").font(.title2.bold())
            Toggle("All calendars, including new ones", isOn: Binding(
                get: { selection == nil },
                set: { all in selection = all ? nil : Set(model.calendars.map(\.id)) }
            ))
            List(model.calendars) { item in
                Toggle(isOn: Binding(
                    get: { selection?.contains(item.id) ?? true },
                    set: { include in
                        var values = selection ?? Set(model.calendars.map(\.id))
                        if include { values.insert(item.id) } else { values.remove(item.id) }
                        selection = values
                    }
                )) {
                    HStack {
                        Circle().fill(Color(rgb: item.color)).frame(width: 9, height: 9)
                        Text(item.title).lineLimit(1).privacySensitive()
                    }
                }
            }
            .listStyle(.inset)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Done") {
                    model.configure { $0.selected = selection }
                    dismiss()
                }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 400, height: 410)
    }
}
