import Foundation

struct ReviewSection: Identifiable {
    let heading: String
    let lines: [String]
    var id: String { heading }
}

struct CategoryChange: Identifiable {
    let category: String
    let current: Decimal
    let previousAverage: Decimal
    let percent: Decimal
    var id: String { category }
}

struct PlanLine: Identifiable {
    let category: String
    let suggestedLimit: Decimal
    var id: String { category }
}

struct MonthlyReview {
    let month: Date
    let income: Decimal
    let previousIncome: Decimal?
    let incomeChange: Decimal?
    let spending: Decimal
    let savings: Decimal
    let savingsRate: Decimal?
    let categories: [CategoryTotal]
    let improvements: [CategoryChange]
    let concerns: [CategoryChange]
    let actions: [String]
    let nextMonthPlan: [PlanLine]
    let nextMonthSavingsTarget: Decimal?
    let hasData: Bool

    /// Sections used for the PDF export and the on-screen text.
    func sections(currency: String, monthTitle: String, targetPercent: Int) -> [ReviewSection] {
        func f(_ v: Decimal) -> String { Money.format(v, currency: currency, fractionDigits: 0) }
        var out: [(heading: String, lines: [String])] = []
        var inc = ["Total income: \(f(income))"]
        if let p = previousIncome, let c = incomeChange { inc.append("Previous month: \(f(p)) (\(c >= 0 ? "+" : "")\(c)%)") }
        out.append(("Income summary", inc))
        out.append(("Expense summary", ["Total spending: \(f(spending))"] + categories.map { "\($0.category): \(f($0.total))" }))
        out.append(("Savings performance", ["Savings: \(f(savings))", "Savings rate: \(savingsRate.map { "\($0)%" } ?? "not available")"]))
        out.append(("Financial improvements", improvements.isEmpty ? ["No category decreased noticeably versus your recent average."] :
            improvements.map { "\($0.category): \($0.percent)% (\(f($0.current)) vs average \(f($0.previousAverage)))" }))
        out.append(("Areas of concern", concerns.isEmpty ? ["No category increased noticeably versus your recent average."] :
            concerns.map { "\($0.category): +\($0.percent)% (\(f($0.current)) vs average \(f($0.previousAverage)))" }))
        out.append(("Recommended actions", actions.enumerated().map { "\($0.offset + 1). \($0.element)" }))
        var plan = nextMonthPlan.map { "\($0.category) limit: \(f($0.suggestedLimit))" }
        if let t = nextMonthSavingsTarget { plan.append("Savings target (\(targetPercent)% of income): \(f(t))") }
        if plan.isEmpty { plan = ["Not enough history to suggest limits yet."] }
        out.append(("Next month's plan", plan))
        return out.map { ReviewSection(heading: $0.heading, lines: $0.lines) }
    }
}

enum BudgetSuggester {
    /// Suggests limits from the average of up to three previous months. Optional categories get a 10% stretch target.
    static func suggestions(engine: FinanceEngine, asOf month: Date) -> [BudgetInfo] {
        let prior = engine.priorMonthsWithData(before: month, limit: 3)
        guard !prior.isEmpty else { return [] }
        var cats = Set<String>()
        for m in prior { for c in engine.categoryTotals(for: m) { cats.insert(c.category) } }
        var out: [BudgetInfo] = []
        for cat in cats {
            let avg = Money.sum(prior.map { engine.categoryTotal(cat, in: $0) }) / Decimal(prior.count)
            guard avg > 0 else { continue }
            let target = CategoryCatalog.isDiscretionary(cat) ? avg * Decimal(string: "0.9")! : avg
            out.append(BudgetInfo(category: cat, limit: Money.tidy(target)))
        }
        return out.sorted { $0.limit > $1.limit }
    }
}

enum ReviewBuilder {
    static func build(engine: FinanceEngine, insights: InsightEngine, month: Date, targetPercent: Int) -> MonthlyReview {
        let s = engine.summary(for: month)
        let prevMonth = engine.shift(month, by: -1)
        let prev = engine.summary(for: prevMonth)
        let prior = engine.priorMonthsWithData(before: month, limit: 3)
        let cats = engine.categoryTotals(for: month)

        var improvements: [CategoryChange] = []
        var concerns: [CategoryChange] = []
        if prior.count >= 1 {
            var names = Set(cats.map(\.category))
            for m in prior { for c in engine.categoryTotals(for: m) { names.insert(c.category) } }
            for name in names {
                let avg = Money.sum(prior.map { engine.categoryTotal(name, in: $0) }) / Decimal(prior.count)
                guard avg > 0 else { continue }
                let cur = engine.categoryTotal(name, in: month)
                guard let pct = Money.percentChange(from: avg, to: cur) else { continue }
                let change = CategoryChange(category: name, current: cur, previousAverage: Money.round(avg, scale: 0), percent: pct)
                if pct <= -10 { improvements.append(change) } else if pct >= 10 { concerns.append(change) }
            }
        }
        improvements.sort { $0.percent < $1.percent }
        concerns.sort { $0.percent > $1.percent }

        var actions: [String] = insights.all().filter { $0.id != "more-data" && $0.tone != .positive }.map(\.action)
        actions = Array(NSOrderedSet(array: actions)) as? [String] ?? actions
        let fallbacks = [
            "Record every expense on the day it happens so next month's review is complete.",
            "Set a monthly budget for your three largest categories in the Goals tab.",
            "Choose a savings target and move that amount to savings at the start of the month."
        ]
        var i = 0
        while actions.count < 3 && i < fallbacks.count { actions.append(fallbacks[i]); i += 1 }
        actions = Array(actions.prefix(5))

        let plan = BudgetSuggester.suggestions(engine: engine, asOf: engine.shift(month, by: 1)).prefix(5).map {
            PlanLine(category: $0.category, suggestedLimit: $0.limit)
        }
        let typicalIncome: Decimal? = s.income > 0 ? s.income : (prev.income > 0 ? prev.income : nil)
        let target = typicalIncome.map { Money.round($0 * Decimal(targetPercent) / 100, scale: 0) }

        return MonthlyReview(month: month, income: s.income,
                             previousIncome: prev.income > 0 ? prev.income : nil,
                             incomeChange: prev.income > 0 && s.income > 0 ? Money.percentChange(from: prev.income, to: s.income) : nil,
                             spending: s.spending, savings: s.savings, savingsRate: s.savingsRate,
                             categories: cats, improvements: improvements, concerns: concerns,
                             actions: actions, nextMonthPlan: Array(plan), nextMonthSavingsTarget: target,
                             hasData: s.hasData)
    }
}

struct FreedomAnswer: Identifiable {
    let question: String
    let answer: String
    let supported: Bool
    var id: String { question }
}

/// "My Financial Freedom Plan": five questions answered only from recorded data.
enum FreedomPlan {
    static func build(engine: FinanceEngine, insights: InsightEngine, month: Date, currency: String) -> [FreedomAnswer] {
        func f(_ v: Decimal) -> String { Money.format(v, currency: currency, fractionDigits: 0) }
        let s = engine.summary(for: month)
        let cats = engine.categoryTotals(for: month)
        let all = insights.all().filter { $0.id != "more-data" }
        var out: [FreedomAnswer] = []

        // 1. Where is my money going?
        if s.spending > 0 {
            let top = cats.prefix(3).map { "\($0.category) \(f($0.total)) (\(Money.round($0.total / s.spending * 100, scale: 0))%)" }
            out.append(FreedomAnswer(question: "Where is my money going?", answer: "Of \(f(s.spending)) spent this month, the largest shares are: " + top.joined(separator: ", ") + ".", supported: true))
        } else {
            out.append(FreedomAnswer(question: "Where is my money going?", answer: "Not enough information. No spending is recorded this month.", supported: false))
        }

        // 2. Where am I wasting money?
        let candidates = all.filter { $0.id.hasPrefix("increase") || $0.id.hasPrefix("unusual") || $0.id == "subscriptions" || $0.id.hasPrefix("budget") }
        if candidates.isEmpty {
            out.append(FreedomAnswer(question: "Where am I wasting money?", answer: "I cannot point to waste from your records. Nothing stands out as rising, unusual or over budget. Only you can judge what is worthwhile.", supported: s.hasData))
        } else {
            out.append(FreedomAnswer(question: "Where am I wasting money?", answer: "Candidates worth reviewing (not judgements): " + candidates.prefix(3).map(\.title).joined(separator: "; ") + ".", supported: true))
        }

        // 3. How much more could I save?
        let savings = all.compactMap(\.annualSaving).filter { $0 > 0 }
        if let best = all.filter({ ($0.annualSaving ?? 0) > 0 }).max(by: { ($0.annualSaving ?? 0) < ($1.annualSaving ?? 0) }), !savings.isEmpty {
            out.append(FreedomAnswer(question: "How much more could I save?", answer: "The largest supported opportunity is \"\(best.title)\", worth about \(f(best.annualSaving ?? 0)) a year. These estimates overlap, so do not add them together. Assumptions: " + best.assumptions.joined(separator: "; ") + ".", supported: true))
        } else {
            out.append(FreedomAnswer(question: "How much more could I save?", answer: "Not enough information to estimate savings yet.", supported: false))
        }

        // 4. What should I change next month?
        let actions = all.filter { $0.tone != .positive }.prefix(3).map(\.action)
        out.append(FreedomAnswer(question: "What should I change next month?",
                                 answer: actions.isEmpty ? "Keep recording. No change is supported by your data yet." : actions.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n"),
                                 supported: !actions.isEmpty))

        // 5. Am I better off than six months ago?
        let recent = engine.series(months: 3, endingAt: month)
        let older = engine.series(months: 3, endingAt: engine.shift(month, by: -6))
        let recentRates = recent.compactMap(\.savingsRate)
        let olderRates = older.compactMap(\.savingsRate)
        if recentRates.count == 3, olderRates.count == 3 {
            let r = recentRates.reduce(0, +) / 3
            let o = olderRates.reduce(0, +) / 3
            let delta = Money.round(r - o, scale: 1)
            out.append(FreedomAnswer(question: "Am I financially better off than six months ago?",
                                     answer: "Your average savings rate over the last three months is \(Money.round(r, scale: 1))%, compared with \(Money.round(o, scale: 1))% for the three months ending six months ago (\(delta >= 0 ? "+" : "")\(delta) points).",
                                     supported: true))
        } else {
            out.append(FreedomAnswer(question: "Am I financially better off than six months ago?",
                                     answer: "Not enough information. This needs income and spending records for both the last three months and the three months ending six months ago.",
                                     supported: false))
        }
        return out
    }
}

struct HabitStatus: Identifiable {
    let name: String
    let detail: String
    /// 0...1 or nil if it cannot be measured yet.
    let progress: Double?
    var id: String { name }
}

enum HabitTracker {
    static func statuses(engine: FinanceEngine, budgets: [BudgetInfo], month: Date, targetPercent: Int, reviewedMonths: [String]) -> [HabitStatus] {
        var out: [HabitStatus] = []
        let days = engine.recordedDays(last: 7)
        out.append(HabitStatus(name: "Recording expenses daily", detail: "\(days) of the last 7 days have a record.", progress: Double(days) / 7))

        if budgets.isEmpty {
            out.append(HabitStatus(name: "Staying within budget", detail: "Set budgets to track this habit.", progress: nil))
        } else {
            let ok = budgets.filter { engine.categoryTotal($0.category, in: month) <= $0.limit }.count
            out.append(HabitStatus(name: "Staying within budget", detail: "\(ok) of \(budgets.count) budgets within limit this month.", progress: Double(ok) / Double(budgets.count)))
        }

        let months = engine.series(months: 3, endingAt: month).filter { $0.income > 0 }
        if months.isEmpty {
            out.append(HabitStatus(name: "Meeting savings targets", detail: "Record income to track this habit.", progress: nil))
        } else {
            let met = months.filter { ($0.savingsRate ?? 0) >= Decimal(targetPercent) }.count
            out.append(HabitStatus(name: "Meeting savings targets", detail: "\(met) of the last \(months.count) months reached your \(targetPercent)% target.", progress: Double(met) / Double(months.count)))
        }

        let recentKeys = (0..<3).map { AppSettings.monthKey(engine.shift(month, by: -$0), calendar: engine.calendar) }
        let reviewed = recentKeys.filter { reviewedMonths.contains($0) }.count
        out.append(HabitStatus(name: "Reviewing monthly finances", detail: "\(reviewed) of the last 3 months reviewed.", progress: Double(reviewed) / 3))
        return out
    }
}
