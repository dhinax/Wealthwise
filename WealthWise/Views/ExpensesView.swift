import SwiftUI
import SwiftData

struct ExpensesView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.modelContext) private var context
    @Query(sort: \TransactionRecord.date, order: .reverse) private var records: [TransactionRecord]
    @Query private var customCategories: [CustomCategory]

    @State private var search = ""
    @State private var kindFilter: EntryKind? = nil
    @State private var categoryFilter: String? = nil
    @State private var useDateFilter = false
    @State private var fromDate = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? Date()
    @State private var toDate = Date()
    @State private var showFilters = false

    @State private var editorRecord: TransactionRecord?
    @State private var showNew = false
    @State private var showQuick = false
    @State private var showReceipt = false

    private var smartQuery: SmartQuery? {
        SmartSearch.parse(search, customCategories: customCategories.map(\.name))
    }

    private var filtered: [TransactionRecord] {
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let smart = smartQuery
        return records.filter { r in
            if let k = kindFilter, r.kind != k { return false }
            if let c = categoryFilter, r.category != c { return false }
            if useDateFilter {
                let start = Calendar.current.startOfDay(for: fromDate)
                let end = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: toDate)) ?? toDate
                if r.date < start || r.date >= end { return false }
            }
            if q.isEmpty { return true }
            if let smart {
                if r.kind != smart.kind { return false }
                if let c = smart.category, r.category != c { return false }
                if let range = smart.range, !range.contains(r.date) { return false }
                return true
            }
            return r.title.lowercased().contains(q) || r.category.lowercased().contains(q) || r.notes.lowercased().contains(q)
        }
    }

    private struct DayGroup: Identifiable {
        let day: Date
        let items: [TransactionRecord]
        var id: Date { day }
    }

    private var grouped: [DayGroup] {
        let cal = Calendar.current
        let dict = Dictionary(grouping: filtered) { cal.startOfDay(for: $0.date) }
        return dict.keys.sorted(by: >).map { DayGroup(day: $0, items: dict[$0] ?? []) }
    }

    var body: some View {
        NavigationStack {
            List {
                if let q = smartQuery, !search.isEmpty {
                    Section {
                        Label(SmartSearch.answer(q, entries: records.map(\.entry), currency: settings.currencyCode), systemImage: "sparkles")
                            .font(.subheadline)
                    } header: { Text("Answer") }
                }
                if records.isEmpty {
                    ContentUnavailableView("No transactions yet", systemImage: "tray",
                                           description: Text("Tap + to add income or an expense, or use Quick Entry."))
                } else if filtered.isEmpty {
                    ContentUnavailableView.search
                }
                ForEach(grouped) { group in
                    Section(group.day.formatted(date: .complete, time: .omitted)) {
                        ForEach(group.items) { r in
                            Button { editorRecord = r } label: { row(r) }
                                .buttonStyle(.plain)
                        }
                        .onDelete { offsets in delete(offsets.map { group.items[$0] }) }
                    }
                }
            }
            .searchable(text: $search, prompt: "Search, or ask: \"food last month\"")
            .navigationTitle("Expenses")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showFilters = true } label: {
                        Image(systemName: (kindFilter != nil || categoryFilter != nil || useDateFilter) ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                    }
                    .accessibilityLabel("Filters")
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button { showNew = true } label: { Label("Add manually", systemImage: "square.and.pencil") }
                        Button { showQuick = true } label: { Label("Quick entry / voice", systemImage: "mic") }
                        Button { showReceipt = true } label: { Label("Scan receipt", systemImage: "doc.viewfinder") }
                    } label: { Image(systemName: "plus.circle.fill") }
                    .accessibilityLabel("Add")
                    .accessibilityIdentifier("addMenu")
                }
            }
            .sheet(isPresented: $showNew) { TransactionEditor() }
            .sheet(item: $editorRecord) { TransactionEditor(record: $0) }
            .sheet(isPresented: $showQuick) { QuickEntryView() }
            .sheet(isPresented: $showReceipt) { ReceiptScanView() }
            .sheet(isPresented: $showFilters) { filterSheet }
        }
    }

    private func row(_ r: TransactionRecord) -> some View {
        HStack(spacing: 12) {
            Image(systemName: CategoryCatalog.symbol(for: r.category))
                .frame(width: 34, height: 34)
                .background((r.kind == .income ? Color.green : Color.accentColor).opacity(0.15), in: Circle())
                .foregroundStyle(r.kind == .income ? .green : .accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(r.title.isEmpty ? r.category : r.title).font(.body).foregroundStyle(.primary)
                HStack(spacing: 4) {
                    Text(r.category)
                    if r.isRecurring { Image(systemName: "repeat") }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text((r.kind == .income ? "+" : "-") + settings.format(r.amount, digits: 2))
                .font(.body.monospacedDigit())
                .foregroundStyle(r.kind == .income ? .green : .primary)
        }
        .accessibilityElement(children: .combine)
    }

    private func delete(_ items: [TransactionRecord]) {
        for i in items { context.delete(i) }
        try? context.save()
    }

    private var filterSheet: some View {
        NavigationStack {
            Form {
                Picker("Type", selection: $kindFilter) {
                    Text("All").tag(EntryKind?.none)
                    ForEach(EntryKind.allCases) { Text($0.title).tag(EntryKind?.some($0)) }
                }
                Picker("Category", selection: $categoryFilter) {
                    Text("All categories").tag(String?.none)
                    ForEach(CategoryCatalog.expenseNames + CategoryCatalog.incomeNames + customCategories.map(\.name), id: \.self) {
                        Text($0).tag(String?.some($0))
                    }
                }
                Toggle("Filter by date", isOn: $useDateFilter)
                if useDateFilter {
                    DatePicker("From", selection: $fromDate, displayedComponents: .date)
                    DatePicker("To", selection: $toDate, displayedComponents: .date)
                }
                Button("Clear filters", role: .destructive) {
                    kindFilter = nil; categoryFilter = nil; useDateFilter = false
                }
            }
            .navigationTitle("Filters")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showFilters = false } } }
        }
        .presentationDetents([.medium, .large])
    }
}

struct QuickEntryView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var settings: AppSettings
    @StateObject private var speech = SpeechService()

    @State private var text = ""
    @State private var parsed: ParsedEntry?
    @State private var message: String?
    @State private var editDraft: ParsedEntry?

    var body: some View {
        NavigationStack {
            Form {
                Section("Type or speak") {
                    TextField("e.g. Spent 450 on dinner", text: $text, axis: .vertical)
                        .accessibilityIdentifier("quickEntryField")
                    HStack {
                        Button {
                            Task { await speech.toggle() }
                        } label: {
                            Label(speech.isRecording ? "Stop" : "Dictate", systemImage: speech.isRecording ? "stop.circle.fill" : "mic.fill")
                        }
                        Spacer()
                        Button("Interpret") { interpret() }.buttonStyle(.borderedProminent)
                    }
                    if let err = speech.errorMessage { Text(err).font(.footnote).foregroundStyle(.red) }
                }
                if let p = parsed {
                    Section("Please confirm") {
                        LabeledContent("Type", value: p.kind.title)
                        LabeledContent("Amount", value: settings.format(p.amount ?? 0, digits: 2))
                        LabeledContent("Category", value: p.category)
                        LabeledContent("Description", value: p.title)
                        LabeledContent("Date", value: p.date.formatted(date: .abbreviated, time: .omitted))
                        Button("Confirm and save") { save(p) }.accessibilityIdentifier("confirmQuick")
                        Button("Edit details first") { editDraft = p }
                    }
                } else if let message {
                    Section { Text(message).foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("Quick Entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { speech.stop(); dismiss() } } }
            .onChange(of: speech.transcript) { _, new in if !new.isEmpty { text = new } }
            .onChange(of: speech.isRecording) { _, rec in if !rec && !text.isEmpty { interpret() } }
            .sheet(item: Binding(get: { editDraft.map { DraftBox(entry: $0) } }, set: { if $0 == nil { editDraft = nil } }),
                   onDismiss: { dismiss() }) { box in
                TransactionEditor(draft: box.entry, draftBanner: "Interpreted from: \"\(text)\". Please check every field.")
            }
        }
    }

    private struct DraftBox: Identifiable, Equatable {
        let entry: ParsedEntry
        var id: String { entry.title + "\(String(describing: entry.amount))" }
    }

    private func interpret() {
        if let p = QuickEntryParser.parse(text) { parsed = p; message = nil }
        else { parsed = nil; message = "I could not find an amount. Try \"Spent 450 on dinner\"." }
    }

    private func save(_ p: ParsedEntry) {
        guard let amount = p.amount, amount > 0 else { return }
        context.insert(TransactionRecord(amount: Money.round(amount), date: p.date, kind: p.kind, category: p.category, title: p.title))
        try? context.save()
        dismiss()
    }
}
