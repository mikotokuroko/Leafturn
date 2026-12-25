import SwiftUI

@MainActor
struct PlanEditor: View {
    @ObservedObject var model: SetupModel
    let session: EditorSession
    let initial: Subscription
    @State private var draft: Subscription
    @State private var amount: String
    @State private var pickedIcon = false
    @State private var dateChosen = false
    @State private var choosingDate = false
    @State private var confirmDelete = false
    @FocusState private var focus: Field?
    private enum Field { case name, amount }

    init(model: SetupModel, session: EditorSession) {
        self.model = model
        self.session = session
        let initial = session.original ?? Subscription(name: session.preset?.title ?? "", amount: 0,
            currency: session.currency, first: CivilDate(local: Date()), mark: session.preset ?? .other)
        self.initial = initial
        _draft = State(initialValue: initial)
        _amount = State(initialValue: initial.amount == 0 ? "" : initial.currency.editable(initial.amount))
    }

    private var exists: Bool { session.original != nil }
    private var currency: Currency { draft.currency }
    private var trimmed: String { draft.name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var valid: Bool {
        !trimmed.isEmpty && trimmed.count <= 64 && !trimmed.contains(where: \.isNewline) &&
            currency.parse(amount) != nil && draft.first.month.isSelectable && (exists || dateChosen)
    }
    private var changed: Bool {
        draft != initial || currency.parse(amount) != initial.amount
    }
    private var renewalDate: Binding<Date> {
        Binding(get: { draft.first.noon() }, set: { draft.first = CivilDate(local: $0) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                ServiceIcon(mark: draft.mark, size: 46)
                VStack(alignment: .leading, spacing: 3) {
                    Text(exists ? "Edit subscription" : "New subscription")
                        .font(.system(size: 21, weight: .semibold))
                    Text(exists && draft.isExample ? "Saving an edit keeps this as your own subscription." : "Saved locally on this Mac")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Name").fontWeight(.medium)
                    Spacer()
                    if !exists {
                        Menu("Choose service") {
                            ForEach(Mark.services) { service in
                                Button {
                                    draft.name = service.title
                                    draft.mark = service
                                    pickedIcon = false
                                    focus = .amount
                                } label: {
                                    Label {
                                        Text(service.title)
                                    } icon: {
                                        ServiceIcon(mark: service, size: 17)
                                    }
                                }
                            }
                        }.fixedSize().controlSize(.small)
                    }
                }
                TextField("Service name", text: $draft.name)
                    .focused($focus, equals: .name)
                    .onSubmit { focus = .amount }
                    .accessibilityLabel("Subscription name")
                    .onChange(of: draft.name) { _, name in
                        if !exists && !pickedIcon {
                            draft.mark = Mark.matching(name) ?? session.preset ?? .other
                        }
                    }
                if trimmed.count > 64 {
                    Text("Use 64 characters or fewer.").foregroundStyle(.red).font(.caption)
                }
            }
            HStack(alignment: .top, spacing: 15) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Original price").fontWeight(.medium)
                    HStack(spacing: 6) {
                        TextField(currency.decimals == 0 ? "0" : "0.00", text: $amount)
                            .monospacedDigit()
                            .focused($focus, equals: .amount)
                            .accessibilityLabel("Price in \(currency.rawValue)")
                        Picker("Price currency", selection: $draft.currency) {
                            ForEach(Currency.allCases) { code in
                                Text(code.rawValue).tag(code)
                            }
                        }
                        .labelsHidden().fixedSize()
                    }
                    if let price = currency.parse(amount), currency != model.state.ledger.currency {
                        let valuation = PriceConverter(display: model.state.ledger.currency, rates: model.rates,
                                                       now: model.clock).total([currency: Decimal(price)])
                        Text(valuation.available ? "Estimate \(valuation.formatted)" : "Original price is saved as entered.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if !amount.isEmpty && currency.parse(amount) == nil {
                        Text(currency.decimals == 0 ? "Enter a positive whole number." : "Enter a positive amount with up to two decimal places.")
                            .font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Repeats").fontWeight(.medium)
                    Picker("Repeats", selection: $draft.cycle) {
                        ForEach(Cycle.allCases) { cycle in Text(cycle.label).tag(cycle) }
                    }.labelsHidden().frame(width: 136)
                }
            }
            HStack {
                Text("First renewal").fontWeight(.medium)
                Spacer()
                if exists || dateChosen {
                    DatePicker("First renewal", selection: renewalDate,
                               in: Month.earliest.first.noon()...Month.latest.last.noon(),
                               displayedComponents: .date)
                        .labelsHidden().datePickerStyle(.compact)
                } else {
                    Button("Choose date…") { choosingDate = true }
                        .popover(isPresented: $choosingDate, arrowEdge: .trailing) {
                            VStack(spacing: 10) {
                                DatePicker("First renewal", selection: renewalDate,
                                           in: Month.earliest.first.noon()...Month.latest.last.noon(),
                                           displayedComponents: .date)
                                    .labelsHidden().datePickerStyle(.graphical)
                                Button("Use \(draft.first.shortLabel)") {
                                    dateChosen = true
                                    choosingDate = false
                                }.buttonStyle(.borderedProminent)
                            }
                            .controlSize(.regular).padding(14).frame(width: 286)
                        }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Calendar icon").fontWeight(.medium)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 9), spacing: 6) {
                    ForEach(Mark.allCases) { symbol in
                        Button { draft.mark = symbol; pickedIcon = true } label: {
                            ServiceIcon(mark: symbol, size: 32)
                                .padding(4)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .strokeBorder(draft.mark == symbol ? Color.accentColor : .clear, lineWidth: 2)
                                }
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(symbol.title)
                        .accessibilityAddTraits(symbol == draft.mark ? .isSelected : [])
                        .help(symbol.title)
                    }
                }
            }
            if exists {
                Toggle("Pause subscription", isOn: $draft.paused)
                    .toggleStyle(.switch).controlSize(.small)
                    .help("Paused plans hide unpaid dates. Paid records are kept.")
            }
            Divider()
            HStack(spacing: 10) {
                if exists {
                    Button(role: .destructive) { confirmDelete = true } label: { Text("Delete…") }
                        .buttonStyle(.borderless)
                        .foregroundStyle(.red)
                }
                Spacer()
                Button("Cancel") { model.editor = nil }.keyboardShortcut(.cancelAction)
                Button(exists ? "Save" : "Add Subscription") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!valid || !changed)
            }
            .controlSize(.regular)
        }
        .controlSize(.large)
        .textFieldStyle(.roundedBorder)
        .padding(25)
        .frame(width: 480)
        .onAppear { if !exists { focus = session.preset == nil ? .name : .amount } }
        .confirmationDialog("Delete \(initial.name)?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Subscription", role: .destructive) {
                if model.save({ try $0.delete(initial) }) { model.editor = nil }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently deletes the subscription and its payment history from this Mac.")
        }
        .alert("Couldn’t save", isPresented: Binding(
            get: { model.message != nil }, set: { if !$0 { model.message = nil } }
        )) {
            Button("OK") { model.message = nil }
        } message: { Text(model.message ?? "") }
    }

    private func save() {
        guard valid, let price = currency.parse(amount) else { return }
        var plan = draft
        plan.name = trimmed
        plan.amount = price
        plan.isExample = false
        if model.save({ state in
            try state.save(plan, replacing: session.original, currency: plan.currency)
            if !exists || plan.first != initial.first {
                let today = CivilDate(local: Date())
                state.show(max(today.month, plan.first.month), on: today)
            }
        }) { model.editor = nil }
    }
}
