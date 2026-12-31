import SwiftUI
import SwiftData

struct TransactionEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var settings: AppSettings
    @Query private var customCategories: [CustomCategory]
    @Query private var allRecords: [TransactionRecord]

    let record: TransactionRecord?
    let draftBanner: String?

    @State private var kind: EntryKind
    @State private var amountText: String
    @State private var date: Date
    @State private var category: String
    @State private var title: String
    @State private var payment: String
    @State private var recurring: Bool
    @State private var notes: String
    @State private var errorText: String?
    @State private var newCategoryName = ""
    @State private var showNewCategory = false
    @State private var unusualMessage: String?

    init(record: TransactionRecord? = nil, draft: ParsedEntry? = nil, draftBanner: String? = nil) {
        self.record = record
        self.draftBanner = draftBanner
        if let r = record {
            _kind = State(initialValue: r.kind)
            _amountText = State(initialValue: "\(r.amount)")
            _date = State(initialValue: r.date)
            _category = State(initialValue: r.category)
            _title = State(initialValue: r.title)
            _payment = State(initialValue: r.paymentMethod)
            _recurring = State(initialValue: r.isRecurring)
            _notes = State(initialValue: r.notes)
        } else if let d = draft {
            _kind = State(initialValue: d.kind)
            _amountText = State(initialValue: d.amount.map { "\($0)" } ?? "")
            _date = State(initialValue: d.date)
            _category = State(initialValue: d.category)
            _title = State(initialValue: d.title)
            _payment = State(initialValue: PaymentMethod.other.rawValue)
            _recurring = State(initialValue: false)
            _notes = State(initialValue: "")
        } else {
            _kind = State(initialValue: .expense)
            _amountText = State(initialValue: "")
            _date = State(initialValue: Date())
            _category = State(initialValue: ExpenseCategory.groceries.rawValue)
            _title = State(initialValue: "")
            _payment = State(initialValue: PaymentMethod.upi.rawValue)
            _recurring = State(initialValue: false)
            _notes = State(initialValue: "")
        }
    }

    private var categories: [String] {
        let builtIn = kind == .expense ? CategoryCatalog.expenseNames : CategoryCatalog.incomeNames
        let custom = customCategories.filter { $0.kind == kind }.map(\.name).sorted()
        return builtIn + custom
    }

    var body: some View {
        NavigationStack {
            Form {
                if let draftBanner {
                    Section { Label(draftBanner, systemImage: "checkmark.shield").font(.footnote) }
                }
                Section {
                    Picker("Type", selection: $kind) {
                        ForEach(EntryKind.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: kind) { _, new in
                        if !categories.contains(category) {
                            category = new == .expense ? ExpenseCategory.groceries.rawValue : IncomeSource.salary.rawValue
                        }
                    }
                    TextField("Amount (\(settings.currencyCode))", text: $amountText)
                        .keyboardType(.decimalPad)
                        .font(.title2.monospacedDigit())
                        .accessibilityIdentifier("amountField")
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                }
                Section("Details") {
                    Picker("Category", selection: $category) {
                        ForEach(categories, id: \.self) { Label($0, systemImage: CategoryCatalog.symbol(for: $0)).tag($0) }
                    }
                    Button("Add custom category…") { showNewCategory = true }
                    TextField("Description", text: $title)
                    if kind == .expense {
                        Picker("Payment method", selection: $payment) {
                            ForEach(PaymentMethod.allCases) { Text($0.rawValue).tag($0.rawValue) }
                        }
                    }
                    Toggle(kind == .expense ? "Recurring expense" : "Recurring income", isOn: $recurring)
                    TextField("Notes (optional)", text: $notes, axis: .vertical)
                }
                if let errorText {
                    Section { Text(errorText).foregroundStyle(.red) }
                }
            }
            .navigationTitle(record == nil ? "New Transaction" : "Edit Transaction")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).accessibilityIdentifier("saveTransaction") }
            }
            .alert("New category", isPresented: $showNewCategory) {
                TextField("Name", text: $newCategoryName)
                Button("Add") { addCategory() }
                Button("Cancel", role: .cancel) { newCategoryName = "" }
            }
            .alert("Unusual amount", isPresented: Binding(get: { unusualMessage != nil }, set: { if !$0 { unusualMessage = nil; dismiss() } })) {
                Button("OK") { }
            } message: { Text(unusualMessage ?? "") }
        }
    }

    private func addCategory() {
        let name = newCategoryName.trimmingCharacters(in: .whitespacesAndNewlines)
        newCategoryName = ""
        guard !name.isEmpty, !categories.contains(name) else { return }
        context.insert(CustomCategory(name: name, kind: kind))
        try? context.save()
        category = name
    }

    private func save() {
        guard let parsed = Money.parse(amountText), parsed > 0 else {
            errorText = "Enter an amount greater than zero."
            return
        }
        let amount = Money.round(parsed)
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let target: TransactionRecord
        if let record {
            record.kind = kind; record.amount = amount; record.date = date; record.category = category
            record.title = cleanTitle; record.paymentMethod = payment; record.isRecurring = recurring; record.notes = notes
            target = record
        } else {
            target = TransactionRecord(amount: amount, date: date, kind: kind, category: category, title: cleanTitle,
                                       paymentMethod: payment, isRecurring: recurring, notes: notes)
            context.insert(target)
        }
        do { try context.save() } catch {
            errorText = "Could not save. Please try again."
            return
        }
        let engine = FinanceEngine(entries: allRecords.map(\.entry))
        if kind == .expense, let finding = engine.unusual(target.entry) {
            unusualMessage = "This is significantly higher than your typical \(category) spending of about \(settings.format(finding.typical)). It has been saved; check it is correct."
        } else {
            dismiss()
        }
    }
}
