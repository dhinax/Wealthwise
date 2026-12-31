import SwiftUI
import SwiftData
import Charts

struct InsightsView: View {
    @EnvironmentObject private var settings: AppSettings
    @Query(sort: \TransactionRecord.date, order: .reverse) private var records: [TransactionRecord]
    @Query private var goals: [Goal]
    @Query private var budgets: [Budget]

    @State private var month = Date()

    private var engine: FinanceEngine { FinanceEngine(entries: records.map(\.entry)) }

    var body: some View {
        let engine = self.engine
        let insightEngine = InsightEngine(engine: engine, goals: goals.map(\.info), budgets: budgets.map(\.info), currency: settings.currencyCode, month: month)
        let insights = insightEngine.all()
        let cats = engine.categoryTotals(for: month)
        let series = engine.series(months: 6, endingAt: month)
        let habits = HabitTracker.statuses(engine: engine, budgets: budgets.map(\.info), month: month,
                                           targetPercent: settings.savingsTargetPercent, reviewedMonths: settings.reviewedMonths)
        let recurring = engine.recurringExpenses()

        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    HStack {
                        Button { month = engine.shift(month, by: -1) } label: { Image(systemName: "chevron.left") }
                        Spacer()
                        Text(month.monthTitle).font(.headline)
                        Spacer()
                        Button { month = engine.shift(month, by: 1) } label: { Image(systemName: "chevron.right") }
                            .disabled(engine.monthStart(month) >= engine.monthStart(Date()))
                    }

                    NavigationLink { MonthlyReviewView(month: month) } label: {
                        navRow("Monthly financial review", "doc.text.magnifyingglass")
                    }
                    NavigationLink { FreedomPlanView(month: month) } label: {
                        navRow("My Financial Freedom Plan", "flag.checkered")
                    }

                    CardContainer("Spending by category") {
                        if cats.isEmpty {
                            Text("No spending recorded this month.").font(.footnote).foregroundStyle(.secondary)
                        } else {
                            Chart(cats) { c in
                                SectorMark(angle: .value("Amount", c.total.doubleValue), innerRadius: .ratio(0.55), angularInset: 1)
                                    .foregroundStyle(by: .value("Category", c.category))
                            }
                            .frame(height: 220)
                            .accessibilityLabel("Donut chart of spending by category")
                            ForEach(cats.prefix(6)) { c in
                                HStack {
                                    Label(c.category, systemImage: CategoryCatalog.symbol(for: c.category)).font(.subheadline)
                                    Spacer()
                                    Text(settings.format(c.total)).font(.subheadline.monospacedDigit())
                                }
                            }
                        }
                    }

                    CardContainer("Savings rate trend") {
                        let rated = series.filter { $0.savingsRate != nil }
                        if rated.count >= 2 {
                            Chart(rated) { m in
                                LineMark(x: .value("Month", m.month, unit: .month), y: .value("Savings rate %", (m.savingsRate ?? 0).doubleValue))
                                PointMark(x: .value("Month", m.month, unit: .month), y: .value("Savings rate %", (m.savingsRate ?? 0).doubleValue))
                            }
                            .frame(height: 160)
                        } else {
                            Text("Needs income recorded in at least two months.").font(.footnote).foregroundStyle(.secondary)
                        }
                    }

                    CardContainer("Recurring expenses") {
                        if recurring.isEmpty {
                            Text("None detected yet. Mark expenses as recurring, or I will detect items that repeat at a similar amount for three months.")
                                .font(.footnote).foregroundStyle(.secondary)
                        } else {
                            ForEach(recurring.prefix(8)) { r in
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(r.title).font(.subheadline)
                                        Text(r.category).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text("\(settings.format(r.monthlyAmount)) / mo").font(.subheadline.monospacedDigit())
                                }
                            }
                        }
                    }

                    CardContainer("Financial habits") {
                        ForEach(habits) { h in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(h.name).font(.subheadline.bold())
                                if let p = h.progress { ProgressBar(value: p) }
                                Text(h.detail).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Personalised insights").font(.headline)
                        ForEach(insights) { InsightCard(insight: $0, currency: settings.currencyCode) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    DisclaimerFooter()
                }
                .padding()
            }
            .navigationTitle("Insights")
        }
    }

    private func navRow(_ title: String, _ symbol: String) -> some View {
        HStack {
            Image(systemName: symbol).foregroundStyle(.tint)
            Text(title).font(.headline).foregroundStyle(.primary)
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(.secondary)
        }
        .padding()
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct MonthlyReviewView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.modelContext) private var context
    @Query(sort: \TransactionRecord.date) private var records: [TransactionRecord]
    @Query private var goals: [Goal]
    @Query private var budgets: [Budget]

    let month: Date
    @State private var exportURL: URL?
    @State private var exportError: String?

    var body: some View {
        let engine = FinanceEngine(entries: records.map(\.entry))
        let ie = InsightEngine(engine: engine, goals: goals.map(\.info), budgets: budgets.map(\.info), currency: settings.currencyCode, month: month)
        let review = ReviewBuilder.build(engine: engine, insights: ie, month: month, targetPercent: settings.savingsTargetPercent)
        let sections = review.sections(currency: settings.currencyCode, monthTitle: month.monthTitle, targetPercent: settings.savingsTargetPercent)

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !review.hasData {
                    Text("Nothing is recorded for this month, so there is nothing to review yet.").foregroundStyle(.secondary)
                }
                ForEach(sections) { section in
                    CardContainer(section.heading) {
                        ForEach(Array(section.lines.enumerated()), id: \.offset) { _, line in
                            Text(line).font(.subheadline)
                        }
                    }
                }
                HStack {
                    Button { export(.pdf, sections: sections, engine: engine) } label: { Label("Create PDF", systemImage: "doc.richtext") }
                    Spacer()
                    Button { export(.csv, sections: sections, engine: engine) } label: { Label("Create CSV", systemImage: "tablecells") }
                }
                .buttonStyle(.bordered)
                if let exportURL { ShareLink(item: exportURL) { Label("Share \(exportURL.lastPathComponent)", systemImage: "square.and.arrow.up") } }
                if let exportError { Text(exportError).foregroundStyle(.red).font(.footnote) }
                DisclaimerFooter()
            }
            .padding()
        }
        .navigationTitle("\(month.formatted(.dateTime.month(.abbreviated).year())) Review")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { settings.markReviewed(month: month) }
    }

    private enum Format { case pdf, csv }

    private func export(_ format: Format, sections: [(heading: String, lines: [String])], engine: FinanceEngine) {
        exportError = nil
        let key = AppSettings.monthKey(month)
        do {
            switch format {
            case .pdf:
                let data = ExportService.pdf(title: "WealthWise Review: \(month.monthTitle)", sections: sections)
                exportURL = try ExportService.writeTemp(data, fileName: "WealthWise-Review-\(key).pdf")
            case .csv:
                let rows = try BackupService.makePayload(context: context).transactions.filter { engine.monthStart($0.date) == engine.monthStart(month) }
                exportURL = try ExportService.writeTemp(Data(ExportService.csv(rows).utf8), fileName: "WealthWise-\(key).csv")
            }
        } catch {
            exportError = "Could not create the file."
        }
    }
}

struct FreedomPlanView: View {
    @EnvironmentObject private var settings: AppSettings
    @Query(sort: \TransactionRecord.date) private var records: [TransactionRecord]
    @Query private var goals: [Goal]
    @Query private var budgets: [Budget]
    let month: Date

    var body: some View {
        let engine = FinanceEngine(entries: records.map(\.entry))
        let ie = InsightEngine(engine: engine, goals: goals.map(\.info), budgets: budgets.map(\.info), currency: settings.currencyCode, month: month)
        let answers = FreedomPlan.build(engine: engine, insights: ie, month: month, currency: settings.currencyCode)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Five questions, answered only from your own records for \(month.monthTitle).").font(.subheadline).foregroundStyle(.secondary)
                ForEach(answers) { a in
                    CardContainer(a.question) {
                        Text(a.answer).font(.subheadline).foregroundStyle(a.supported ? Color.primary : Color.secondary)
                    }
                }
                DisclaimerFooter()
            }
            .padding()
        }
        .navigationTitle("Financial Freedom Plan")
        .navigationBarTitleDisplayMode(.inline)
    }
}
