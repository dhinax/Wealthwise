import Foundation

struct BudgetInfo: Identifiable, Hashable {
    var category: String
    var limit: Decimal
    var id: String { category }
}

struct GoalInfo: Identifiable, Hashable {
    var id: UUID
    var name: String
    var target: Decimal
    var current: Decimal
    var targetDate: Date?
    var monthly: Decimal
    var isEmergencyFund: Bool

    var remaining: Decimal { max(target - current, 0) }
    var isComplete: Bool { target > 0 && current >= target }
    var progress: Double {
        guard target > 0 else { return 0 }
        return min(max((current / target).doubleValue, 0), 1)
    }

    /// Months until the goal is reached with the planned monthly contribution (no investment return assumed).
    func monthsToComplete(extraMonthly: Decimal = 0) -> Int? {
        Simulator.monthsToReach(target: target, current: current, monthly: monthly + extraMonthly, annualReturnPercent: 0)
    }

    /// Monthly amount needed to reach the target by `targetDate`. Nil when no (future) date is set.
    func requiredMonthly(now: Date, calendar: Calendar = .current) -> Decimal? {
        guard let date = targetDate, date > now else { return nil }
        let months = max(calendar.dateComponents([.month], from: now, to: date).month ?? 1, 1)
        return Money.roundUp(remaining / Decimal(months))
    }
}

/// Deterministic, Decimal-based projection maths. Returns are hypothetical, never guaranteed.
enum Simulator {
    struct YearPoint: Identifiable {
        let year: Int
        let contributions: Decimal
        let balance: Decimal
        var id: Int { year }
    }

    struct Projection {
        let totalContributions: Decimal
        let futureValue: Decimal
        let growth: Decimal
        let yearly: [YearPoint]
    }

    static func monthlyRate(_ annualPercent: Decimal) -> Decimal { annualPercent / 100 / 12 }

    private static func power(_ base: Decimal, _ n: Int) -> Decimal {
        var result: Decimal = 1
        if n > 0 { for _ in 0..<n { result *= base } }
        return result
    }

    /// Monthly compounding; contributions are added at the end of each month.
    static func project(initial: Decimal, monthly: Decimal, annualReturnPercent: Decimal, years: Int) -> Projection? {
        guard years > 0, years <= 60, initial >= 0, monthly >= 0, annualReturnPercent > -50, annualReturnPercent <= 50 else { return nil }
        let r = monthlyRate(annualReturnPercent)
        var balance = initial
        var contributed = initial
        var points: [YearPoint] = []
        for m in 1...(years * 12) {
            balance = balance * (1 + r) + monthly
            contributed += monthly
            if m % 12 == 0 {
                points.append(YearPoint(year: m / 12, contributions: Money.round(contributed), balance: Money.round(balance)))
            }
        }
        let fv = Money.round(balance)
        let contrib = Money.round(contributed)
        return Projection(totalContributions: contrib, futureValue: fv, growth: fv - contrib, yearly: points)
    }

    /// Monthly saving needed to reach `target` within `years`. Nil for invalid input.
    static func requiredMonthly(target: Decimal, initial: Decimal, annualReturnPercent: Decimal, years: Int) -> Decimal? {
        guard years > 0, years <= 60, target > 0, initial >= 0, annualReturnPercent > -50, annualReturnPercent <= 50 else { return nil }
        let n = years * 12
        let r = monthlyRate(annualReturnPercent)
        if initial >= target { return 0 }
        if r == 0 { return Money.roundUp((target - initial) / Decimal(n)) }
        let growth = power(1 + r, n)
        let needed = (target - initial * growth) * r / (growth - 1)
        return Money.roundUp(max(needed, 0))
    }

    /// Months needed to reach `target`; nil if it never will (within 100 years).
    static func monthsToReach(target: Decimal, current: Decimal, monthly: Decimal, annualReturnPercent: Decimal) -> Int? {
        if target <= 0 { return nil }
        if current >= target { return 0 }
        let r = monthlyRate(annualReturnPercent)
        if monthly <= 0 && r <= 0 { return nil }
        var balance = current
        for m in 1...1200 {
            balance = balance * (1 + r) + monthly
            if balance >= target { return m }
        }
        return nil
    }

    struct ExpenseScenario {
        let newSpending: Decimal
        let newSavings: Decimal
        let savingsChange: Decimal
        let newSavingsRate: Decimal?
    }

    static func expenseIncrease(income: Decimal, spending: Decimal, percent: Decimal) -> ExpenseScenario {
        let newSpending = Money.round(spending * (1 + percent / 100))
        let newSavings = income - newSpending
        return ExpenseScenario(newSpending: newSpending,
                               newSavings: newSavings,
                               savingsChange: newSavings - (income - spending),
                               newSavingsRate: income > 0 ? Money.round(newSavings / income * 100, scale: 1) : nil)
    }
}
