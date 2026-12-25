import AppKit
import SwiftUI

@MainActor
struct SetupView: View {
    @Environment(\.dismissWindow) private var dismissWindow
    @ObservedObject var model: SetupModel
    @State private var resetSamples = false

    private var plans: [Subscription] {
        model.state.ledger.subscriptions.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let problem = model.problem {
                ContentUnavailableView {
                    Label("Shared storage unavailable", systemImage: "externaldrive.badge.exclamationmark")
                } description: {
                    Text(problem)
                } actions: {
                    Button("Try Again") { model.refresh() }
                }
            } else {
                Picker("View", selection: Binding(
                    get: { model.section },
                    set: { value in
                        if model.day != nil {
                            model.day = nil
                            model.refreshEvents()
                        }
                        model.showRates = false
                        model.section = value
                    }
                )) {
                    ForEach(SetupSection.allCases, id: \.self) { section in
                        Text(section.rawValue).tag(section)
                    }
                }
                .pickerStyle(.segmented).labelsHidden()
                switch model.section {
                case .subscriptions:
                    header
                    if plans.isEmpty { empty } else { subscriptions }
                case .agenda:
                    UpcomingList(model: model)
                case .settings:
                    SettingsPane(model: model)
                }
            }
            Divider()
            HStack(spacing: 12) {
                Text("Saved on this Mac").foregroundStyle(.secondary).font(.caption)
                Spacer()
                if model.state.ledger.hasExamples && model.section == .subscriptions && model.problem == nil {
                    Button("Remove Examples…") { resetSamples = true }.buttonStyle(.link)
                }
                Button("Done") { dismissWindow(id: "setup") }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 22).padding(.vertical, 18)
        .frame(width: 504, height: 526)
        .sheet(item: $model.editor) { session in
            PlanEditor(model: model, session: session)
        }
        .confirmationDialog("Remove the example subscriptions?", isPresented: $resetSamples, titleVisibility: .visible) {
            Button("Remove Examples", role: .destructive) {
                model.save { $0.ledger.removeExamples() }
            }
        } message: {
            Text("Subscriptions you added or edited will stay.")
        }
        .alert("Couldn’t save", isPresented: Binding(
            get: { model.message != nil && model.editor == nil },
            set: { if !$0 { model.message = nil } }
        )) {
            Button("OK") { model.message = nil }
        } message: { Text(model.message ?? "") }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                if plans.isEmpty {
                    Text("Subscriptions").font(.title2.bold())
                    Text("Enter prices in the currency you pay.").font(.callout).foregroundStyle(.secondary)
                } else {
                    let page = model.page
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(page.headline)
                            .font(.system(size: 23, weight: .semibold, design: .rounded))
                            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
                        Text(page.currency.rawValue).font(.callout).foregroundStyle(.secondary)
                        if !model.state.ledger.foreignCurrencies.isEmpty {
                            Button { model.showRates = true; model.section = .settings } label: {
                                Image(systemName: "info.circle")
                            }
                            .buttonStyle(.plain)
                            .help("View exchange rates, source and date")
                            .accessibilityLabel("View exchange rates")
                        }
                    }
                    Text(page.balance.status == .estimate ? "Estimated · \(page.caption)" : page.caption)
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button { model.edit() } label: {
                Label("Add", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent).keyboardShortcut("n", modifiers: .command)
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Choose a service").font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(Mark.services.filter { $0.artworkFile != nil }) { service in
                    Button {
                        model.edit(preset: service)
                    } label: {
                        HStack(spacing: 7) {
                            ServiceIcon(mark: service, size: 27)
                            Text(service.title)
                                .font(.system(size: 12, weight: .medium)).lineLimit(2).minimumScaleFactor(0.93)
                            Spacer(minLength: 0)
                        }
                        .frame(height: 47).padding(.horizontal, 9)
                        .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 11))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Add \(service.title)")
                }
            }
            Text("Enter your price and renewal date. For another service, click Add.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var subscriptions: some View {
        List(plans) { plan in
            Button { model.edit(plan) } label: {
                HStack(spacing: 11) {
                    ServiceIcon(mark: plan.mark, size: 30)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(plan.name).fontWeight(.medium).lineLimit(1)
                        Text(detail(plan)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(plan.currency.original(plan.amount))
                            .fontWeight(.medium).monospacedDigit().lineLimit(1)
                        if plan.currency != model.state.ledger.currency {
                            let converted = PriceConverter(display: model.state.ledger.currency,
                                rates: model.rates, now: model.clock).total([plan.currency: Decimal(plan.amount)])
                            Text(converted.formatted)
                                .font(.caption).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .layoutPriority(1)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                }
                .padding(.vertical, 5).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityHint("Edit subscription")
        }
        .listStyle(.inset)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func detail(_ plan: Subscription) -> String {
        var parts = [plan.cycle.label]
        if plan.paused { parts.append("Paused") }
        else if let due = plan.nextUnpaid(onOrAfter: CivilDate(local: Date())) {
            parts.append(due.compact + " " + String(due.month.year))
        }
        if plan.isExample { parts.append("Example") }
        return parts.joined(separator: "  ·  ")
    }

}
