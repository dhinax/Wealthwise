import Foundation

/// A personalised, explainable finding. Every field maps to the transparency requirements:
/// what was detected, supporting records, why it matters, what to do, potential saving and assumptions.
struct Insight: Identifiable {
    enum Tone: Int { case risk = 0, warning = 1, positive = 2, info = 3 }

    let id: String
    let tone: Tone
    let title: String
    let detected: String
    let evidence: [String]
    let why: String
    let action: String
    let annualSaving: Decimal?
    let assumptions: [String]
}

struct InsightEngine {
    let engine: FinanceEngine
    let goals: [GoalInfo]
    let budgets: [BudgetInfo]
    let currency: String
    let month: Date

    private func fmt(_ v: Decimal) -> String { Money.format(v, currency: currency, fractionDigits: 0) }
    private func pct(_ v: Decimal) -> String { "\(Money.round(abs(v), scale: 0))%" }

    func all() -> [Insight] {
        var list: [Insight] = []
        list += categoryIncreases()
        list += budgetAlerts()
        list += incomeVsSpendingTrend()
        list += savingsRateTrend()
        list += discretionaryOpportunity()
        list += largeShareCategories()
        list += subscriptionsInsight()
        list += weekendInsight()
        list += unusualTransactions()
        list += emergencyAndDebt()
        list += goalInsights()
        if list.isEmpty { list = [needMoreData()] }
        return list.sorted { $0.tone.rawValue < $1.tone.rawValue }
    }

    // MARK: - Rules

    private func needMoreData() -> Insight {
        let count = engine.entries.count
        return Insight(id: "more-data", tone: .info,
                       title: "Keep recording to unlock insights",
                       detected: count == 0 ? "No transactions are recorded yet." : "Only \(count) transaction(s) are recorded so far.",
                       evidence: [],
                       why: "Trends and comparisons need at least two months of records. I will not guess patterns from too little data.",
                       action: "Record your income and expenses for a few weeks. Comparisons start once earlier months have records.",
                       annualSaving: nil, assumptions: [])
    }

    private func categoryIncreases() -> [Insight] {
        let prior = engine.priorMonthsWithData(before: month, limit: 3)
        guard prior.count >= 2 else { return [] }
        let cur = engine.summary(for: month)
        var found: [(Insight, Decimal)] = []
        for ct in engine.categoryTotals(for: month) {
            let values = prior.map { engine.categoryTotal(ct.category, in: $0) }
            let avg = Money.sum(values) / Decimal(values.count)
            guard avg > 0, let change = Money.percentChange(from: avg, to: ct.total), change >= 15 else { continue }
            let diff = ct.total - avg
            if cur.income > 0, diff < cur.income * Decimal(string: "0.02")! { continue }
            let insight = Insight(
                id: "increase-\(ct.category)", tone: .warning,
                title: "\(ct.category) spending is up \(pct(change))",
                detected: "\(ct.category) spending is \(fmt(ct.total)) this month, \(pct(change)) above your average of \(fmt(Money.round(avg, scale: 0))) over the previous \(prior.count) months.",
                evidence: ["This month: \(fmt(ct.total)) across \(ct.count) transaction(s)"] +
                    zip(prior, values).map { "\(monthName($0)): \(fmt($1))" },
                why: "Spending that rises without a clear reason lowers the amount you can save or put towards goals.",
                action: "Review this month's \(ct.category) transactions. Bringing it back to your average would free about \(fmt(Money.round(diff, scale: 0))) a month.",
                annualSaving: Money.round(diff * 12, scale: 0),
                assumptions: ["Assumes \(ct.category) returns to its recent average and stays there for 12 months",
                              "Compared with \(prior.count) earlier month(s) that have records"])
            found.append((insight, diff))
        }
        return found.sorted { $0.1 > $1.1 }.prefix(2).map { $0.0 }
    }

    private func budgetAlerts() -> [Insight] {
        var out: [Insight] = []
        for b in budgets where b.limit > 0 {
            let spent = engine.categoryTotal(b.category, in: month)
            let used = (spent / b.limit * 100).doubleValue
            guard used >= 85 else { continue }
            let exceeded = used >= 100
            out.append(Insight(
                id: "budget-\(b.category)", tone: exceeded ? .risk : .warning,
                title: exceeded ? "\(b.category) budget exceeded" : "\(b.category) budget \(Int(used))% used",
                detected: "You have used \(Int(used))% of your \(b.category) budget (\(fmt(spent)) of \(fmt(b.limit))).",
                evidence: ["Budget limit: \(fmt(b.limit))", "Recorded this month: \(fmt(spent))"],
                why: "Staying inside budgets is the most direct way to protect your savings rate.",
                action: exceeded ? "Pause non-essential \(b.category) spending for the rest of the month, or adjust the budget if it was unrealistic."
                                 : "Remaining room is \(fmt(b.limit - spent)). Plan the rest of the month around it.",
                annualSaving: nil, assumptions: ["Budgets are the limits you set in the app"]))
        }
        return out
    }

    private func incomeVsSpendingTrend() -> [Insight] {
        let cur = engine.summary(for: month)
        let prev = engine.summary(for: engine.shift(month, by: -1))
        guard cur.income > 0, prev.income > 0, prev.spending > 0, cur.spending > 0,
              let incomeChange = Money.percentChange(from: prev.income, to: cur.income),
              let spendChange = Money.percentChange(from: prev.spending, to: cur.spending) else { return [] }
        var out: [Insight] = []
        let evidence = ["Income: \(fmt(prev.income)) → \(fmt(cur.income))", "Spending: \(fmt(prev.spending)) → \(fmt(cur.spending))"]
        if abs(incomeChange) >= 3 {
            out.append(Insight(id: "income-change", tone: incomeChange > 0 ? .positive : .info,
                               title: "Income \(incomeChange > 0 ? "increased" : "decreased") by \(pct(incomeChange))",
                               detected: "Your income \(incomeChange > 0 ? "increased" : "decreased") by \(pct(incomeChange)) compared with last month.",
                               evidence: evidence,
                               why: "Income changes alter how much you can safely spend and save.",
                               action: incomeChange > 0 ? "Consider directing part of the extra income to savings before it becomes habitual spending."
                                                       : "Check whether the drop is one-off (for example a missing bonus) and adjust budgets if it is lasting.",
                               annualSaving: nil, assumptions: ["Compares the selected month with the previous calendar month"]))
        }
        if spendChange - incomeChange >= 5 {
            out.append(Insight(id: "spend-faster", tone: .warning,
                               title: "Expenses grew faster than income",
                               detected: "Spending rose \(pct(spendChange)) while income changed by \(Money.round(incomeChange, scale: 0))% compared with last month.",
                               evidence: evidence,
                               why: "If spending keeps outpacing income, your savings rate shrinks.",
                               action: "Look at the categories with the largest increases and decide which are one-offs and which are new habits.",
                               annualSaving: nil, assumptions: ["Compares two consecutive months; one-off purchases can distort a single comparison"]))
        }
        return out
    }

    private func savingsRateTrend() -> [Insight] {
        let months = engine.series(months: 4, endingAt: month)
        let rates = months.compactMap { $0.savingsRate }
        guard rates.count == 4, rates[0] < rates[1], rates[1] < rates[2], rates[2] < rates[3] else { return [] }
        return [Insight(id: "savings-improving", tone: .positive,
                        title: "Savings rate improved three months in a row",
                        detected: "Your savings rate rose from \(rates[0])% to \(rates[3])% over the last four months.",
                        evidence: zip(months, rates).map { "\(monthName($0.month)): \($1)%" },
                        why: "A steadily rising savings rate is the strongest sign of improving financial health.",
                        action: "Keep the habits that worked and consider fixing the new level as your savings target.",
                        annualSaving: nil, assumptions: ["Uses months with recorded income"])]
    }

    private func discretionaryOpportunity() -> [Insight] {
        let cats = engine.categoryTotals(for: month).filter { CategoryCatalog.isDiscretionary($0.category) }
        let disc = Money.sum(cats.map(\.total))
        guard disc > 0 else { return [] }
        let monthly = Money.round(disc * Decimal(string: "0.10")!, scale: 0)
        return [Insight(id: "discretionary-10", tone: .info,
                        title: "Trimming optional spending by 10%",
                        detected: "Optional categories (food and restaurants, shopping, entertainment, travel, subscriptions, miscellaneous) total \(fmt(disc)) this month.",
                        evidence: cats.map { "\($0.category): \(fmt($0.total))" },
                        why: "Optional spending is the easiest part of a budget to adjust without touching essentials.",
                        action: "A 10% reduction is about \(fmt(monthly)) a month. Pick one or two categories to trim instead of cutting everywhere.",
                        annualSaving: monthly * 12,
                        assumptions: ["Assumes a 10% cut in this month's optional spending is repeated for 12 months",
                                      "Which categories count as optional is a general classification, not a judgement about your needs"])]
    }

    private func largeShareCategories() -> [Insight] {
        let cur = engine.summary(for: month)
        guard cur.income > 0 else { return [] }
        let emergency = goals.first { $0.isEmergencyFund && !$0.isComplete }
        var out: [Insight] = []
        for ct in engine.categoryTotals(for: month) where CategoryCatalog.isDiscretionary(ct.category) {
            let share = ct.total / cur.income * 100
            guard share >= 15 else { continue }
            let cut = Money.round(ct.total * Decimal(string: "0.20")!, scale: 0)
            var evidence = ["\(ct.category): \(fmt(ct.total)) of \(fmt(cur.income)) income"]
            var extra = ""
            if let g = emergency, g.monthly > 0,
               let now = g.monthsToComplete(), let sooner = g.monthsToComplete(extraMonthly: cut), sooner < now {
                extra = " Adding that to your \"\(g.name)\" goal could finish it about \(now - sooner) month(s) sooner."
                evidence.append("\"\(g.name)\": \(now) months at \(fmt(g.monthly)) per month")
            }
            out.append(Insight(id: "share-\(ct.category)", tone: .info,
                               title: "\(ct.category) takes \(Money.round(share, scale: 0))% of income",
                               detected: "\(ct.category) accounts for \(Money.round(share, scale: 0))% of this month's income.",
                               evidence: evidence,
                               why: "A single optional category above 15% of income leaves less for savings and goals.",
                               action: "Reducing it by 20% (\(fmt(cut)) a month) could free \(fmt(cut * 12)) a year.\(extra)",
                               annualSaving: cut * 12,
                               assumptions: ["Assumes a 20% reduction held for 12 months", "15% is a rule-of-thumb threshold, not a rule"]))
        }
        return Array(out.prefix(2))
    }

    private func subscriptionsInsight() -> [Insight] {
        let subs = engine.recurringExpenses().filter { $0.category == ExpenseCategory.subscriptions.rawValue || $0.category == ExpenseCategory.entertainment.rawValue }
        guard subs.count >= 2 else { return [] }
        let monthly = Money.sum(subs.map(\.monthlyAmount))
        return [Insight(id: "subscriptions", tone: .info,
                        title: "\(subs.count) recurring entertainment/subscription costs",
                        detected: "You have \(subs.count) recurring entertainment or subscription expenses costing about \(fmt(monthly)) monthly.",
                        evidence: subs.map { "\($0.title): \(fmt($0.monthlyAmount)) a month (seen in \($0.monthsSeen) month(s))" },
                        why: "Small recurring charges are easy to forget and add up over a year.",
                        action: "Check whether each is still used. Cancelling the least-used one saves its monthly cost.",
                        annualSaving: nil,
                        assumptions: ["Total yearly cost is \(fmt(monthly * 12)) if nothing changes; no saving is assumed until you cancel something"])]
    }

    private func weekendInsight() -> [Insight] {
        guard let p = engine.weekendPattern() else { return [] }
        return [Insight(id: "weekend", tone: .info,
                        title: "You spend more on weekends",
                        detected: "Your optional spending averages \(fmt(p.weekendAvg)) per weekend day versus \(fmt(p.weekdayAvg)) per weekday.",
                        evidence: ["Weekend day average: \(fmt(p.weekendAvg))", "Weekday average: \(fmt(p.weekdayAvg))", String(format: "Ratio: %.1fx", p.ratio)],
                        why: "Knowing when you spend most helps you plan, for example by setting a weekend allowance.",
                        action: "Try a fixed weekend spending allowance and track whether it holds.",
                        annualSaving: nil, assumptions: ["Based on the last eight weeks of optional-category spending"])]
    }

    private func unusualTransactions() -> [Insight] {
        let flagged = engine.monthEntries(month).filter { $0.isSpending }.compactMap { e -> (Entry, UnusualFinding)? in
            guard let f = engine.unusual(e) else { return nil }
            return (e, f)
        }
        return flagged.prefix(2).map { e, f in
            Insight(id: "unusual-\(e.id.uuidString)", tone: .warning,
                    title: "Unusually high \(e.category) transaction",
                    detected: "\"\(e.title.isEmpty ? e.category : e.title)\" (\(fmt(e.amount))) is much higher than your typical \(e.category) transaction of about \(fmt(f.typical)).",
                    evidence: ["Compared with \(f.samples) earlier \(e.category) transactions"],
                    why: "Large outliers can distort a month's budget, or may indicate a mistake or an unrecognised charge.",
                    action: "Confirm it is correct. If it is a one-off, no change is needed.",
                    annualSaving: nil, assumptions: ["Flagged when above the average plus two standard deviations (and 1.5x the average)"])
        }
    }

    private func emergencyAndDebt() -> [Insight] {
        var out: [Insight] = []
        let cur = engine.summary(for: month)
        let typical = engine.typicalMonthlySpending(asOf: month)
        if let typical {
            if let g = goals.first(where: { $0.isEmergencyFund }) {
                let months = (g.current / typical).doubleValue
                if months < 3 {
                    out.append(Insight(id: "emergency-low", tone: .risk,
                                       title: "Emergency fund covers \(String(format: "%.1f", months)) months",
                                       detected: "Your emergency fund of \(fmt(g.current)) covers about \(String(format: "%.1f", months)) months of typical spending (\(fmt(typical))).",
                                       evidence: ["Emergency goal: \(fmt(g.current)) of \(fmt(g.target))", "Typical monthly spending: \(fmt(typical))"],
                                       why: "Many planners suggest 3 to 6 months of essential expenses as a buffer against job loss or emergencies.",
                                       action: "Prioritise this goal before taking on new investment risk.",
                                       annualSaving: nil, assumptions: ["Uses all spending, not only essentials, so this is a cautious estimate", "3 to 6 months is a common guideline, not a rule"]))
                }
            } else {
                out.append(Insight(id: "emergency-missing", tone: .info,
                                   title: "No emergency fund goal yet",
                                   detected: "You record about \(fmt(typical)) of monthly spending but have no Emergency Fund goal.",
                                   evidence: ["Typical monthly spending: \(fmt(typical))"],
                                   why: "An emergency fund keeps unexpected costs from becoming debt.",
                                   action: "Create an Emergency Fund goal (three months of spending would be \(fmt(typical * 3))).",
                                   annualSaving: nil, assumptions: ["Three months is a common starting guideline"]))
            }
        }
        if cur.income > 0 {
            let emi = engine.categoryTotal(CategoryCatalog.loanEMI, in: month)
            let ratio = (emi / cur.income * 100).doubleValue
            if ratio >= 30 {
                out.append(Insight(id: "debt-burden", tone: ratio >= 40 ? .risk : .warning,
                                   title: "Loan EMIs take \(Int(ratio))% of income",
                                   detected: "Loan EMIs of \(fmt(emi)) are \(Int(ratio))% of this month's income.",
                                   evidence: ["Loan EMI: \(fmt(emi))", "Income: \(fmt(cur.income))"],
                                   why: "A high repayment burden leaves little room for savings and increases risk if income falls.",
                                   action: "Avoid new borrowing. Consider extra repayments on the highest-interest loan before investing.",
                                   annualSaving: nil, assumptions: ["30% to 40% of income are commonly cited caution levels, not rules"]))
            }
        }
        return out
    }

    private func goalInsights() -> [Insight] {
        let cur = engine.summary(for: month)
        var out: [Insight] = []
        let extra: Decimal = cur.income > 0 ? Money.tidy(cur.income * Decimal(string: "0.05")!) : 0
        for g in goals where !g.isComplete && g.monthly > 0 {
            if extra > 0, let now = g.monthsToComplete(), let sooner = g.monthsToComplete(extraMonthly: extra), sooner < now {
                out.append(Insight(id: "goal-faster-\(g.id)", tone: .positive,
                                   title: "\"\(g.name)\" could finish \(now - sooner) month(s) sooner",
                                   detected: "At \(fmt(g.monthly)) a month, \"\(g.name)\" completes in \(now) months. Saving \(fmt(extra)) more each month brings that to \(sooner).",
                                   evidence: ["Remaining: \(fmt(g.remaining))", "Current contribution: \(fmt(g.monthly))"],
                                   why: "Small increases early shorten the time to a goal noticeably.",
                                   action: "If it fits your budget, raise the monthly contribution by \(fmt(extra)).",
                                   annualSaving: nil, assumptions: ["Extra amount is 5% of this month's income", "No investment return is assumed for goal savings"]))
            }
            if let need = g.requiredMonthly(now: engine.now, calendar: engine.calendar), need > g.monthly {
                out.append(Insight(id: "goal-behind-\(g.id)", tone: .warning,
                                   title: "\"\(g.name)\" is behind schedule",
                                   detected: "To reach \(fmt(g.target)) by the target date you need about \(fmt(need)) a month, but you plan \(fmt(g.monthly)).",
                                   evidence: ["Remaining: \(fmt(g.remaining))"],
                                   why: "A contribution below the required amount means the target date will be missed.",
                                   action: "Raise the contribution to \(fmt(need)) or move the target date.",
                                   annualSaving: nil, assumptions: ["No investment return is assumed"]))
            }
        }
        return Array(out.prefix(3))
    }

    private func monthName(_ date: Date) -> String {
        let f = DateFormatter()
        f.calendar = engine.calendar
        f.dateFormat = "MMM yyyy"
        return f.string(from: date)
    }
}
