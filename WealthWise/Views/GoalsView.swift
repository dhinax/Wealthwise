import SwiftUI
import SwiftData
import Charts

struct GoalsView: View {
    private enum Pane: String, CaseIterable, Identifiable {
        case goals = "Goals", simulator = "Simulator", budgets = "Budgets"
        var id: String { rawValue }
    }

    @State private var pane: Pane = .goals

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Section", selection: $pane) {
                    ForEach(Pane.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding()
                switch pane {
                case .goals: GoalsList()
                case .simulator: SimulatorView()
                case .budgets: BudgetsView()
                }
            }
            .navigationTitle("Goals & Planning")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - Goals

private struct GoalsList: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.modelContext) private var context
    @Query(sort: \Goal.createdAt) private var goals: [Goal]
    @State private var editing: Goal?
    @State private var showNew = false
    @State private var contributing: Goal?
    @State private var contributionText = ""

    var body: some View {
        List {
            if goals.isEmpty {
                ContentUnavailableView("No goals yet", systemImage: "target",
                                       description: Text("Create an emergency fund, a vacation fund or any target."))
            }
            ForEach(goals) { g in
                let info = g.info
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(g.name).font(.headline)
                        if g.isEmergencyFund { Text("Emergency").font(.caption2.bold()).padding(4).background(.orange.opacity(0.2), in: Capsule()) }
                        Spacer()
                        Text("\(Int(info.progress * 100))%").font(.headline.monospacedDigit())
                    }
                    ProgressBar(value: info.progress, tint: info.isComplete ? .green : .accentColor)
                    Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 2) {
                        GridRow { Text("Target").foregroundStyle(.secondary); Text(settings.format(g.targetAmount)) }
                        GridRow { Text("Saved").foregroundStyle(.secondary); Text(settings.format(g.currentAmount)) }
                        GridRow { Text("Remaining").foregroundStyle(.secondary); Text(settings.format(info.remaining)) }
                        GridRow { Text("Monthly").foregroundStyle(.secondary); Text(settings.format(g.monthlyContribution)) }
                    }
                    .font(.footnote.monospacedDigit())
                    Text(estimate(info)).font(.footnote).foregroundStyle(.secondary)
                    HStack {
                        Button("Add contribution") { contributing = g; contributionText = "" }.buttonStyle(.bordered)
                        Button("Edit") { editing = g }.buttonStyle(.bordered)
                    }
                    .font(.footnote)
                }
                .padding(.vertical, 4)
            }
            .onDelete { offsets in
                for i in offsets { context.delete(goals[i]) }
                try? context.save()
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showNew = true } label: { Image(systemName: "plus.circle.fill") }.accessibilityLabel("New goal")
            }
        }
        .sheet(isPresented: $showNew) { GoalEditor(goal: nil) }
        .sheet(item: $editing) { GoalEditor(goal: $0) }
        .alert("Add contribution", isPresented: Binding(get: { contributing != nil }, set: { if !$0 { contributing = nil } })) {
            TextField("Amount", text: $contributionText).keyboardType(.decimalPad)
            Button("Add") {
                if let g = contributing, let v = Money.parse(contributionText), v > 0 {
                    g.currentAmount += Money.round(v)
                    try? context.save()
                }
                contributing = nil
            }
            Button("Cancel", role: .cancel) { contributing = nil }
        } message: { Text("Money you have actually set aside for this goal.") }
    }

    private func estimate(_ g: GoalInfo) -> String {
        if g.isComplete { return "Goal reached." }
        var parts: [String] = []
        if let m = g.monthsToComplete() {
            parts.append("At your current contribution: about \(m) month(s) to complete (no investment return assumed).")
        } else {
            parts.append("Set a monthly contribution to estimate completion.")
        }
        if let need = g.requiredMonthly(now: Date()) {
            parts.append("To finish by the target date you need \(settings.format(need)) per month.")
        }
        return parts.joined(separator: " ")
    }
}

private struct GoalEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var settings: AppSettings

    let goal: Goal?
    @State private var name = ""
    @State private var target = ""
    @State private var current = ""
    @State private var monthly = ""
    @State private var hasDate = false
    @State private var date = Calendar.current.date(byAdding: .year, value: 1, to: Date()) ?? Date()
    @State private var emergency = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                TextField("Goal name (e.g. Emergency Fund)", text: $name)
                TextField("Target amount (\(settings.currencyCode))", text: $target).keyboardType(.decimalPad)
                TextField("Current savings", text: $current).keyboardType(.decimalPad)
                TextField("Monthly contribution", text: $monthly).keyboardType(.decimalPad)
                Toggle("Target date", isOn: $hasDate)
                if hasDate { DatePicker("Date", selection: $date, in: Date()..., displayedComponents: .date) }
                Toggle("This is my emergency fund", isOn: $emergency)
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle(goal == nil ? "New Goal" : "Edit Goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
            .onAppear(perform: load)
        }
    }

    private func load() {
        guard let g = goal else { return }
        name = g.name; target = "\(g.targetAmount)"; current = "\(g.currentAmount)"; monthly = "\(g.monthlyContribution)"
        emergency = g.isEmergencyFund
        if let d = g.targetDate { hasDate = true; date = d }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let t = Money.parse(target), t > 0 else { error = "Enter a name and a target greater than zero."; return }
        let c = Money.parse(current) ?? 0
        let m = Money.parse(monthly) ?? 0
        if let g = goal {
            g.name = trimmed; g.targetAmount = Money.round(t); g.currentAmount = Money.round(c); g.monthlyContribution = Money.round(m)
            g.targetDate = hasDate ? date : nil; g.isEmergencyFund = emergency
        } else {
            context.insert(Goal(name: trimmed, targetAmount: Money.round(t), currentAmount: Money.round(c),
                                targetDate: hasDate ? date : nil, monthlyContribution: Money.round(m), isEmergencyFund: emergency))
        }
        try? context.save()
        dismiss()
    }
}

// MARK: - Simulator

private struct SimulatorView: View {
    private enum Mode: String, CaseIterable, Identifiable {
        case growth = "Grow", target = "Reach a target", expenses = "Expenses rise", emergency = "Emergency fund", subscriptions = "Cut subscriptions"
        var id: String { rawValue }
    }

    @EnvironmentObject private var settings: AppSettings
    @Query(sort: \TransactionRecord.date) private var records: [TransactionRecord]
    @Query private var goals: [Goal]

    @State private var mode: Mode = .growth
    @State private var monthly = "10000"
    @State private var initial = "0"
    @State private var years = 10.0
    @State private var annualReturn = 8.0
    @State private var target = "1000000"
    @State private var expensePercent = 15.0

    private var engine: FinanceEngine { FinanceEngine(entries: records.map(\.entry)) }

    var body: some View {
        Form {
            Picker("Question", selection: $mode) {
                ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
            }
            switch mode {
            case .growth: growth
            case .target: reachTarget
            case .expenses: expenses
            case .emergency: emergency
            case .subscriptions: subscriptions
            }
            Section {
                Text("Projections are hypothetical and returns are not guaranteed. Investments can lose value. These figures are not a recommendation of any product.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var returnSlider: some View {
        VStack(alignment: .leading) {
            Text("Illustrative annual return: \(String(format: "%.1f", annualReturn))%")
            Slider(value: $annualReturn, in: 0...15, step: 0.5)
            Text("You can set this to any assumption. Higher illustrative returns usually come with higher risk.").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var yearsSlider: some View {
        VStack(alignment: .leading) {
            Text("Duration: \(Int(years)) years")
            Slider(value: $years, in: 1...40, step: 1)
        }
    }

    @ViewBuilder private var growth: some View {
        Section("What if I save every month?") {
            TextField("Monthly amount", text: $monthly).keyboardType(.decimalPad)
            TextField("Starting amount", text: $initial).keyboardType(.decimalPad)
            yearsSlider
            returnSlider
        }
        if let p = Simulator.project(initial: Money.parse(initial) ?? 0, monthly: Money.parse(monthly) ?? 0,
                                     annualReturnPercent: Decimal(annualReturn), years: Int(years)) {
            Section("Result (hypothetical)") {
                LabeledContent("Total contributions", value: settings.format(p.totalContributions))
                LabeledContent("Estimated future value", value: settings.format(p.futureValue))
                LabeledContent("Estimated growth", value: settings.format(p.growth))
                Chart(p.yearly) { pt in
                    AreaMark(x: .value("Year", pt.year), y: .value("Balance", pt.balance.doubleValue))
                        .foregroundStyle(.green.opacity(0.3))
                    LineMark(x: .value("Year", pt.year), y: .value("Contributions", pt.contributions.doubleValue))
                        .foregroundStyle(.gray)
                }
                .frame(height: 160)
                Text("Assumptions: monthly compounding at \(String(format: "%.1f", annualReturn))% a year, deposits at month end, no fees, taxes or inflation. Real returns vary and may be negative.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var reachTarget: some View {
        Section("How much should I save to reach…") {
            TextField("Target amount", text: $target).keyboardType(.decimalPad)
            TextField("Starting amount", text: $initial).keyboardType(.decimalPad)
            yearsSlider
            returnSlider
        }
        if let need = Simulator.requiredMonthly(target: Money.parse(target) ?? 0, initial: Money.parse(initial) ?? 0,
                                                annualReturnPercent: Decimal(annualReturn), years: Int(years)) {
            Section("Result (hypothetical)") {
                LabeledContent("Monthly saving needed", value: settings.format(need))
                Text("Assumes \(String(format: "%.1f", annualReturn))% a year, compounded monthly. With 0% it is simply the target divided by the number of months.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var expenses: some View {
        let s = engine.summary(for: Date())
        Section("What if my expenses increase?") {
            VStack(alignment: .leading) {
                Text("Increase: \(Int(expensePercent))%")
                Slider(value: $expensePercent, in: 0...50, step: 1)
            }
        }
        if s.income > 0 && s.spending > 0 {
            let r = Simulator.expenseIncrease(income: s.income, spending: s.spending, percent: Decimal(expensePercent))
            Section("This month's records") {
                LabeledContent("Current spending", value: settings.format(s.spending))
                LabeledContent("Spending after increase", value: settings.format(r.newSpending))
                LabeledContent("Monthly savings change", value: settings.format(r.savingsChange))
                LabeledContent("New savings rate", value: r.newSavingsRate.map { "\($0)%" } ?? "n/a")
                if r.newSavings < 0 { Text("Spending would exceed income.").foregroundStyle(.red).font(.footnote) }
            }
        } else {
            Section { Text("Not enough information: record income and expenses for this month.").foregroundStyle(.secondary) }
        }
    }

    @ViewBuilder private var emergency: some View {
        let s = engine.summary(for: Date())
        if let g = goals.first(where: { $0.isEmergencyFund }) {
            let info = g.info
            Section("Emergency fund: \(g.name)") {
                LabeledContent("Remaining", value: settings.format(info.remaining))
                if let m = info.monthsToComplete() {
                    LabeledContent("At current contribution", value: "\(m) month(s)")
                } else {
                    Text("Set a monthly contribution on the goal to estimate this.").font(.footnote).foregroundStyle(.secondary)
                }
                if s.savings > 0, let m = Simulator.monthsToReach(target: info.target, current: info.current, monthly: s.savings, annualReturnPercent: 0) {
                    LabeledContent("If you put this month's savings in", value: "\(m) month(s)")
                }
            }
        } else {
            Section { Text("Create a goal marked as your emergency fund in the Goals section first.").foregroundStyle(.secondary) }
        }
    }

    @ViewBuilder private var subscriptions: some View {
        let recurring = engine.recurringExpenses().filter { $0.category == ExpenseCategory.subscriptions.rawValue || $0.category == ExpenseCategory.entertainment.rawValue }
        if recurring.isEmpty {
            Section { Text("No recurring subscriptions detected yet. Record them as recurring Subscriptions or Entertainment expenses.").foregroundStyle(.secondary) }
        } else {
            let monthlyTotal = Money.sum(recurring.map(\.monthlyAmount))
            Section("Your recurring subscriptions") {
                ForEach(recurring) { r in LabeledContent(r.title, value: "\(settings.format(r.monthlyAmount)) / mo") }
                LabeledContent("Total per month", value: settings.format(monthlyTotal))
                LabeledContent("Total per year", value: settings.format(monthlyTotal * 12))
                Text("Cancelling one saves its own monthly cost. Nothing is assumed cancelled.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Budgets

private struct BudgetsView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.modelContext) private var context
    @Query private var budgets: [Budget]
    @Query(sort: \TransactionRecord.date) private var records: [TransactionRecord]
    @Query private var customCategories: [CustomCategory]
    @State private var editing: Budget?
    @State private var showAdd = false
    @State private var limitText = ""
    @State private var newCategory = ExpenseCategory.food.rawValue

    private var engine: FinanceEngine { FinanceEngine(entries: records.map(\.entry)) }

    var body: some View {
        let engine = self.engine
        let suggestions = BudgetSuggester.suggestions(engine: engine, asOf: Date())
        List {
            Section("Monthly budgets") {
                if budgets.isEmpty { Text("No budgets yet.").foregroundStyle(.secondary) }
                ForEach(budgets.sorted { $0.category < $1.category }) { b in
                    let spent = engine.categoryTotal(b.category, in: Date())
                    let ratio = b.monthlyLimit > 0 ? (spent / b.monthlyLimit).doubleValue : 0
                    Button { editing = b; limitText = "\(b.monthlyLimit)" } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(b.category).foregroundStyle(.primary)
                                Spacer()
                                Text("\(settings.format(spent)) / \(settings.format(b.monthlyLimit))").font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            ProgressBar(value: ratio, tint: ratio >= 1 ? .red : (ratio >= 0.85 ? .orange : .green))
                        }
                    }
                }
                .onDelete { offsets in
                    let sorted = budgets.sorted { $0.category < $1.category }
                    for i in offsets { context.delete(sorted[i]) }
                    try? context.save()
                }
                Button("Add budget") { limitText = ""; showAdd = true }
            }
            Section("Suggested from your history") {
                if suggestions.isEmpty {
                    Text("Suggestions appear once at least one earlier month has records.").font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(suggestions.filter { s in !budgets.contains { $0.category == s.category } }.prefix(8)) { s in
                    HStack {
                        Text(s.category)
                        Spacer()
                        Text(settings.format(s.limit)).monospacedDigit()
                        Button("Use") {
                            context.insert(Budget(category: s.category, monthlyLimit: s.limit))
                            try? context.save()
                        }.buttonStyle(.bordered)
                    }
                }
                Text("Based on the average of up to three earlier months; optional categories are set 10% lower. You can edit any limit.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .alert("Edit budget", isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            TextField("Monthly limit", text: $limitText).keyboardType(.decimalPad)
            Button("Save") {
                if let b = editing, let v = Money.parse(limitText), v > 0 { b.monthlyLimit = Money.round(v); try? context.save() }
                editing = nil
            }
            Button("Cancel", role: .cancel) { editing = nil }
        } message: { Text(editing?.category ?? "") }
        .sheet(isPresented: $showAdd) {
            NavigationStack {
                Form {
                    Picker("Category", selection: $newCategory) {
                        ForEach(CategoryCatalog.expenseNames + customCategories.filter { $0.kind == .expense }.map(\.name), id: \.self) { Text($0).tag($0) }
                    }
                    TextField("Monthly limit (\(settings.currencyCode))", text: $limitText).keyboardType(.decimalPad)
                }
                .navigationTitle("New Budget")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showAdd = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            if let v = Money.parse(limitText), v > 0 {
                                if let existing = budgets.first(where: { $0.category == newCategory }) { existing.monthlyLimit = Money.round(v) }
                                else { context.insert(Budget(category: newCategory, monthlyLimit: Money.round(v))) }
                                try? context.save()
                                showAdd = false
                            }
                        }
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }
}
