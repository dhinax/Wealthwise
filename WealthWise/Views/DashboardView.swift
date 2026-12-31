import SwiftUI
import SwiftData
import Charts

struct DashboardView: View {
    @EnvironmentObject private var settings: AppSettings
    @Query(sort: \TransactionRecord.date, order: .reverse) private var records: [TransactionRecord]
    @Query private var goals: [Goal]
    @Query private var budgets: [Budget]

    @State private var month = Date()
    @State private var showAdd = false

    private var engine: FinanceEngine { FinanceEngine(entries: records.map(\.entry)) }
    private var isCurrentMonth: Bool { engine.monthStart(month) >= engine.monthStart(Date()) }

    private struct TrendPoint: Identifiable {
        let id = UUID()
        let month: Date
        let type: String
        let value: Double
    }

    var body: some View {
        let engine = self.engine
        let summary = engine.summary(for: month)
        let score = HealthScore.compute(engine: engine, month: month, goals: goals.map(\.info), budgets: budgets.map(\.info), currency: settings.currencyCode)
        let insights = InsightEngine(engine: engine, goals: goals.map(\.info), budgets: budgets.map(\.info), currency: settings.currencyCode, month: month).all()

        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    monthSwitcher
                    overview(summary, engine: engine)
                    healthCard(score)
                    trendCard(engine)
                    goalsCard
                    if let first = insights.first, first.id != "more-data" {
                        CardContainer("Top insight") { InsightCard(insight: first, currency: settings.currencyCode) }
                    }
                    DisclaimerFooter()
                }
                .padding()
            }
            .navigationTitle("My Financial Health")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { showAdd = true } label: { Image(systemName: "plus.circle.fill") }
                        .accessibilityLabel("Add transaction")
                        .accessibilityIdentifier("dashboardAdd")
                }
            }
            .sheet(isPresented: $showAdd) { TransactionEditor() }
        }
    }

    private var monthSwitcher: some View {
        HStack {
            Button { month = engine.shift(month, by: -1) } label: { Image(systemName: "chevron.left") }
                .accessibilityLabel("Previous month")
            Spacer()
            Text(month.monthTitle).font(.headline)
            Spacer()
            Button { month = engine.shift(month, by: 1) } label: { Image(systemName: "chevron.right") }
                .disabled(isCurrentMonth)
                .accessibilityLabel("Next month")
        }
    }

    private func overview(_ s: MonthSummary, engine: FinanceEngine) -> some View {
        let columns = [GridItem(.flexible()), GridItem(.flexible())]
        return LazyVGrid(columns: columns, spacing: 12) {
            StatCard(title: "Monthly income", value: settings.format(s.income), symbol: "arrow.down.circle.fill", tint: .green)
            StatCard(title: "Monthly expenses", value: settings.format(s.spending), symbol: "arrow.up.circle.fill", tint: .red)
            StatCard(title: "Remaining balance", value: settings.format(s.remaining), symbol: "wallet.pass.fill", tint: .blue,
                     footnote: s.invested > 0 ? "After \(settings.format(s.invested)) invested" : nil)
            StatCard(title: "Monthly savings", value: settings.format(s.savings), symbol: "banknote.fill", tint: .teal)
            StatCard(title: "Savings rate", value: s.savingsRate.map { "\($0)%" } ?? "No income yet", symbol: "percent", tint: .purple)
            StatCard(title: "Total savings", value: settings.format(engine.cumulativeSavings(through: month)), symbol: "building.columns.fill", tint: .indigo,
                     footnote: "All months to date")
        }
    }

    private func healthCard(_ score: HealthScoreResult) -> some View {
        CardContainer("Financial health score") {
            HStack(spacing: 16) {
                ZStack {
                    Circle().stroke(.quaternary, lineWidth: 10)
                    Circle()
                        .trim(from: 0, to: CGFloat(score.total ?? 0) / 100)
                        .stroke(Color.band(score.band), style: StrokeStyle(lineWidth: 10, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.easeOut(duration: 0.6), value: score.total)
                    Text(score.total.map(String.init) ?? "–").font(.title.bold().monospacedDigit())
                }
                .frame(width: 88, height: 88)
                VStack(alignment: .leading, spacing: 4) {
                    if let band = score.band {
                        Text("\(band.emoji) \(band.label)").font(.headline)
                    } else {
                        Text("Not enough information").font(.headline)
                    }
                    Text(score.message).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            DisclosureGroup("How this score is calculated") {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(score.components) { c in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(c.name).font(.subheadline.bold())
                                Spacer()
                                Text(c.points.map { String(format: "%.0f / %d", $0, c.weight) } ?? "– / \(c.weight)")
                                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            ProgressBar(value: c.score ?? 0, tint: c.score == nil ? .gray : .accentColor)
                            Text(c.detail).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.top, 6)
            }
            .font(.subheadline)
        }
    }

    private func trendCard(_ engine: FinanceEngine) -> some View {
        let series = engine.series(months: 6, endingAt: month)
        let points = series.flatMap { m in
            [TrendPoint(month: m.month, type: "Income", value: m.income.doubleValue),
             TrendPoint(month: m.month, type: "Spending", value: m.spending.doubleValue)]
        }
        return CardContainer("Monthly spending trend") {
            if series.contains(where: { $0.hasData }) {
                Chart(points) { p in
                    BarMark(x: .value("Month", p.month, unit: .month), y: .value("Amount", p.value))
                        .foregroundStyle(by: .value("Type", p.type))
                        .position(by: .value("Type", p.type))
                }
                .chartForegroundStyleScale(["Income": Color.green, "Spending": Color.red])
                .frame(height: 180)
                .accessibilityLabel("Bar chart of income and spending for the last six months")
            } else {
                Text("Record transactions to see your trend.").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var goalsCard: some View {
        CardContainer("Goal progress") {
            if goals.isEmpty {
                Text("No goals yet. Create one in the Goals tab.").font(.footnote).foregroundStyle(.secondary)
            } else {
                ForEach(goals.prefix(3)) { g in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(g.name).font(.subheadline.bold())
                            Spacer()
                            Text("\(Int(g.info.progress * 100))%").font(.subheadline.monospacedDigit())
                        }
                        ProgressBar(value: g.info.progress)
                    }
                }
            }
        }
    }
}
