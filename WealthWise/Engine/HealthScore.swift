import Foundation

enum HealthBand {
    case healthy, needsAttention, actionRequired

    var emoji: String {
        switch self {
        case .healthy: return "🟢"
        case .needsAttention: return "🟡"
        case .actionRequired: return "🔴"
        }
    }

    var label: String {
        switch self {
        case .healthy: return "Healthy"
        case .needsAttention: return "Needs Attention"
        case .actionRequired: return "Action Required"
        }
    }
}

struct ScoreComponent: Identifiable {
    let name: String
    let weight: Int
    /// 0...1, or nil when there is not enough information.
    let score: Double?
    let detail: String
    var id: String { name }
    var points: Double? { score.map { $0 * Double(weight) } }
}

struct HealthScoreResult {
    let total: Int?
    let components: [ScoreComponent]
    let message: String
    var band: HealthBand? {
        guard let t = total else { return nil }
        return t >= 70 ? .healthy : (t >= 40 ? .needsAttention : .actionRequired)
    }
}

/// Transparent, weighted score. Components without data are shown as "Not enough information"
/// and the remaining weights are re-normalised, so nothing is invented.
enum HealthScore {
    static func compute(engine: FinanceEngine, month: Date, goals: [GoalInfo], budgets: [BudgetInfo], currency: String) -> HealthScoreResult {
        let s = engine.summary(for: month)
        var comps: [ScoreComponent] = []
        let na = "Not enough information"

        // Savings rate (25): 20% savings rate earns full marks.
        if s.income > 0, let rate = s.savingsRate {
            comps.append(ScoreComponent(name: "Savings rate", weight: 25, score: clamp(rate.doubleValue / 20),
                                        detail: "\(rate)% saved. 20% or more earns full marks."))
        } else {
            comps.append(ScoreComponent(name: "Savings rate", weight: 25, score: nil, detail: na + " (record income)"))
        }

        // Expense-to-income (20): at or below 60% earns full marks, 100% or more earns zero.
        if let ratio = s.expenseRatio, s.spending > 0 {
            let pct = Money.round(ratio * 100, scale: 1)
            comps.append(ScoreComponent(name: "Expense-to-income ratio", weight: 20, score: clamp((1 - ratio.doubleValue) / 0.4),
                                        detail: "Spending is \(pct)% of income. 60% or less earns full marks."))
        } else {
            comps.append(ScoreComponent(name: "Expense-to-income ratio", weight: 20, score: nil, detail: na + " (record income and expenses)"))
        }

        // Emergency fund coverage (20): 6 months of typical spending earns full marks.
        if let goal = goals.first(where: { $0.isEmergencyFund }), let typical = engine.typicalMonthlySpending(asOf: month) {
            let months = (goal.current / typical).doubleValue
            comps.append(ScoreComponent(name: "Emergency fund coverage", weight: 20, score: clamp(months / 6),
                                        detail: String(format: "%.1f months of typical spending covered. 6 months earns full marks.", months)))
        } else {
            comps.append(ScoreComponent(name: "Emergency fund coverage", weight: 20, score: nil,
                                        detail: na + " (create an Emergency Fund goal and record spending)"))
        }

        // Debt burden (15): EMIs at or below 20% of income earn full marks, 50% or more earn zero.
        if s.income > 0 {
            let emi = engine.categoryTotal(CategoryCatalog.loanEMI, in: month)
            let ratio = (emi / s.income).doubleValue
            let detail = emi == 0
                ? "No Loan EMI recorded this month."
                : String(format: "Loan EMIs are %.1f%% of income. 20%% or less earns full marks.", ratio * 100)
            comps.append(ScoreComponent(name: "Debt repayment burden", weight: 15, score: clamp((0.5 - ratio) / 0.3), detail: detail))
        } else {
            comps.append(ScoreComponent(name: "Debt repayment burden", weight: 15, score: nil, detail: na + " (record income)"))
        }

        // Budget adherence (10): share of budgets within their limit.
        if !budgets.isEmpty {
            let within = budgets.filter { engine.categoryTotal($0.category, in: month) <= $0.limit }.count
            comps.append(ScoreComponent(name: "Budget adherence", weight: 10, score: Double(within) / Double(budgets.count),
                                        detail: "\(within) of \(budgets.count) budgets within limit."))
        } else {
            comps.append(ScoreComponent(name: "Budget adherence", weight: 10, score: nil, detail: na + " (set budgets)"))
        }

        // Goal progress (10): average progress across goals.
        if !goals.isEmpty {
            let avg = goals.map(\.progress).reduce(0, +) / Double(goals.count)
            comps.append(ScoreComponent(name: "Financial goal progress", weight: 10, score: avg,
                                        detail: String(format: "Average goal progress %.0f%%.", avg * 100)))
        } else {
            comps.append(ScoreComponent(name: "Financial goal progress", weight: 10, score: nil, detail: na + " (create goals)"))
        }

        // Need the two core components to produce any score.
        let hasCore = comps[0].score != nil && comps[1].score != nil
        guard hasCore else {
            return HealthScoreResult(total: nil, components: comps,
                                     message: "Not enough information. Record income and expenses for this month to see your score.")
        }
        let available = comps.filter { $0.score != nil }
        let weightSum = available.reduce(0) { $0 + $1.weight }
        let weighted = available.reduce(0.0) { $0 + ($1.points ?? 0) }
        let total = Int((weighted / Double(weightSum) * 100).rounded())
        let missing = comps.count - available.count
        let note = missing > 0 ? "Based on \(available.count) of \(comps.count) components; the rest need more information." : "Based on all six components."
        return HealthScoreResult(total: total, components: comps, message: note)
    }

    private static func clamp(_ v: Double) -> Double { min(max(v, 0), 1) }
}
