import Foundation

/// Value-type snapshot of a transaction. The engine never touches SwiftData, so it is fully unit-testable.
struct Entry: Identifiable, Hashable {
    var id: UUID = UUID()
    var amount: Decimal
    var date: Date
    var kind: EntryKind
    var category: String
    var title: String = ""
    var isRecurring: Bool = false

    var isInvestment: Bool { kind == .expense && category == CategoryCatalog.investments }
    /// Spending = expenses excluding the Investments category (money moved to investments is saved, not consumed).
    var isSpending: Bool { kind == .expense && !isInvestment }
}

struct CategoryTotal: Identifiable, Hashable {
    var category: String
    var total: Decimal
    var count: Int
    var id: String { category }
}

struct MonthSummary: Identifiable {
    var month: Date
    var income: Decimal
    var spending: Decimal
    var invested: Decimal
    var entryCount: Int

    var id: Date { month }
    /// Income minus spending (includes money put into investments).
    var savings: Decimal { income - spending }
    /// Cash left after spending and investing.
    var remaining: Decimal { income - spending - invested }
    var hasData: Bool { entryCount > 0 }
    var savingsRate: Decimal? { income > 0 ? Money.round(savings / income * 100, scale: 1) : nil }
    var expenseRatio: Decimal? { income > 0 ? spending / income : nil }
}

struct RecurringGroup: Identifiable, Hashable {
    var title: String
    var category: String
    var monthlyAmount: Decimal
    var occurrences: Int
    var monthsSeen: Int
    var id: String { category + "|" + title }
}

struct UnusualFinding {
    var typical: Decimal
    var samples: Int
}

struct WeekendPattern {
    var weekendAvg: Decimal
    var weekdayAvg: Decimal
    var ratio: Double
}

struct FinanceEngine {
    let entries: [Entry]
    let calendar: Calendar
    let now: Date
    private let byMonth: [Date: [Entry]]

    init(entries: [Entry], calendar: Calendar = .current, now: Date = Date()) {
        self.entries = entries
        self.calendar = calendar
        self.now = now
        var grouped: [Date: [Entry]] = [:]
        for e in entries {
            let start = calendar.dateInterval(of: .month, for: e.date)?.start ?? e.date
            grouped[start, default: []].append(e)
        }
        self.byMonth = grouped
    }

    // MARK: - Dates

    func monthStart(_ date: Date) -> Date {
        calendar.dateInterval(of: .month, for: date)?.start ?? date
    }

    func shift(_ month: Date, by months: Int) -> Date {
        monthStart(calendar.date(byAdding: .month, value: months, to: monthStart(month)) ?? month)
    }

    func monthRange(_ date: Date) -> Range<Date> {
        let s = monthStart(date)
        return s..<shift(s, by: 1)
    }

    func dayRange(containing date: Date) -> Range<Date> {
        let s = calendar.startOfDay(for: date)
        return s..<(calendar.date(byAdding: .day, value: 1, to: s) ?? s.addingTimeInterval(86_400))
    }

    func monthEntries(_ date: Date) -> [Entry] {
        byMonth[monthStart(date)] ?? []
    }

    // MARK: - Monthly aggregates

    func summary(for date: Date) -> MonthSummary {
        let list = monthEntries(date)
        var income: Decimal = 0
        var spending: Decimal = 0
        var invested: Decimal = 0
        for e in list {
            if e.kind == .income { income += e.amount }
            else if e.isInvestment { invested += e.amount }
            else { spending += e.amount }
        }
        return MonthSummary(month: monthStart(date), income: income, spending: spending, invested: invested, entryCount: list.count)
    }

    /// Oldest first.
    func series(months: Int, endingAt date: Date) -> [MonthSummary] {
        guard months > 0 else { return [] }
        return (0..<months).reversed().map { summary(for: shift(date, by: -$0)) }
    }

    func categoryTotals(for date: Date, kind: EntryKind = .expense, includeInvestments: Bool = false) -> [CategoryTotal] {
        var totals: [String: (Decimal, Int)] = [:]
        for e in monthEntries(date) where e.kind == kind {
            if kind == .expense && e.isInvestment && !includeInvestments { continue }
            let cur = totals[e.category] ?? (0, 0)
            totals[e.category] = (cur.0 + e.amount, cur.1 + 1)
        }
        return totals.map { CategoryTotal(category: $0.key, total: $0.value.0, count: $0.value.1) }
            .sorted { $0.total != $1.total ? $0.total > $1.total : $0.category < $1.category }
    }

    func categoryTotal(_ category: String, in date: Date) -> Decimal {
        Money.sum(monthEntries(date).filter { $0.kind == .expense && $0.category == category }.map(\.amount))
    }

    /// Previous months (most recent first) that contain at least one record, looking back at most 12 calendar months.
    func priorMonthsWithData(before date: Date, limit: Int) -> [Date] {
        var result: [Date] = []
        var i = 1
        while i <= 12 && result.count < limit {
            let m = shift(date, by: -i)
            if !(byMonth[m] ?? []).isEmpty { result.append(m) }
            i += 1
        }
        return result
    }

    /// Average category spending over up to `lookback` previous months that have records.
    func averageCategorySpend(_ category: String, before date: Date, lookback: Int = 3) -> (average: Decimal, months: Int)? {
        let months = priorMonthsWithData(before: date, limit: lookback)
        guard !months.isEmpty else { return nil }
        let total = Money.sum(months.map { categoryTotal(category, in: $0) })
        return (Money.round(total / Decimal(months.count)), months.count)
    }

    /// Typical monthly spending: average of up to three previous months with records, else the current month.
    func typicalMonthlySpending(asOf date: Date) -> Decimal? {
        let prior = priorMonthsWithData(before: date, limit: 3)
        if !prior.isEmpty {
            let avg = Money.sum(prior.map { summary(for: $0).spending }) / Decimal(prior.count)
            return avg > 0 ? Money.round(avg) : nil
        }
        let cur = summary(for: date).spending
        return cur > 0 ? cur : nil
    }

    /// Income minus spending for every record up to the end of `date`'s month.
    func cumulativeSavings(through date: Date) -> Decimal {
        let end = shift(date, by: 1)
        var total: Decimal = 0
        for e in entries where e.date < end {
            if e.kind == .income { total += e.amount } else if e.isSpending { total -= e.amount }
        }
        return total
    }

    // MARK: - Range queries (Siri, search)

    func spending(in range: Range<Date>) -> Decimal {
        Money.sum(entries.filter { $0.isSpending && range.contains($0.date) }.map(\.amount))
    }

    func income(in range: Range<Date>) -> Decimal {
        Money.sum(entries.filter { $0.kind == .income && range.contains($0.date) }.map(\.amount))
    }

    // MARK: - Patterns

    func recurringExpenses() -> [RecurringGroup] {
        var groups: [String: [Entry]] = [:]
        for e in entries where e.isSpending {
            let key = e.category + "|" + e.title.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            groups[key, default: []].append(e)
        }
        var result: [RecurringGroup] = []
        for (_, list) in groups {
            guard let first = list.first else { continue }
            let months = Set(list.map { monthStart($0.date) })
            var qualifies = list.contains { $0.isRecurring }
            if !qualifies && months.count >= 3 {
                let amounts = list.map { $0.amount.doubleValue }.sorted()
                let median = amounts[amounts.count / 2]
                qualifies = median > 0 && amounts.allSatisfy { abs($0 - median) / median <= 0.10 }
            }
            guard qualifies else { continue }
            let total = Money.sum(list.map(\.amount))
            result.append(RecurringGroup(title: first.title.isEmpty ? first.category : first.title,
                                         category: first.category,
                                         monthlyAmount: Money.round(total / Decimal(months.count)),
                                         occurrences: list.count,
                                         monthsSeen: months.count))
        }
        return result.sorted { $0.monthlyAmount > $1.monthlyAmount }
    }

    /// A spending entry is "unusual" when it is above mean + 2 standard deviations (and 1.5x the mean)
    /// of at least five earlier entries in the same category.
    func unusual(_ entry: Entry) -> UnusualFinding? {
        guard entry.isSpending else { return nil }
        let prior = entries.filter { $0.isSpending && $0.category == entry.category && $0.date < entry.date && $0.id != entry.id }
        guard prior.count >= 5 else { return nil }
        let values = prior.map { $0.amount.doubleValue }
        let mean = values.reduce(0, +) / Double(values.count)
        let variance = values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(values.count)
        let sd = variance.squareRoot()
        let v = entry.amount.doubleValue
        guard v > mean + 2 * sd, v > mean * 1.5 else { return nil }
        return UnusualFinding(typical: Money.round(Decimal(mean)), samples: prior.count)
    }

    /// Needs at least four weeks of history and ten distinct spending days; compares average discretionary spend per day.
    func weekendPattern(windowDays: Int = 56) -> WeekendPattern? {
        let todayStart = calendar.startOfDay(for: now)
        guard let end = calendar.date(byAdding: .day, value: 1, to: todayStart),
              let windowStart = calendar.date(byAdding: .day, value: -windowDays, to: end) else { return nil }
        let disc = entries.filter { $0.isSpending && CategoryCatalog.isDiscretionary($0.category) }
        guard let earliest = disc.map(\.date).min(),
              let minSpan = calendar.date(byAdding: .day, value: -28, to: end),
              earliest <= minSpan else { return nil }
        let inWindow = disc.filter { $0.date >= windowStart && $0.date < end }
        let spendDays = Set(inWindow.map { calendar.startOfDay(for: $0.date) })
        guard spendDays.count >= 10 else { return nil }

        var day = max(calendar.startOfDay(for: earliest), windowStart)
        var weekendDays = 0, weekdayDays = 0
        while day < end {
            if calendar.isDateInWeekend(day) { weekendDays += 1 } else { weekdayDays += 1 }
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }
        guard weekendDays > 0, weekdayDays > 0 else { return nil }
        let weekendTotal = Money.sum(inWindow.filter { calendar.isDateInWeekend($0.date) }.map(\.amount))
        let weekdayTotal = Money.sum(inWindow.filter { !calendar.isDateInWeekend($0.date) }.map(\.amount))
        let weekendAvg = weekendTotal / Decimal(weekendDays)
        let weekdayAvg = weekdayTotal / Decimal(weekdayDays)
        guard weekdayAvg > 0, weekendAvg > 0 else { return nil }
        let ratio = (weekendAvg / weekdayAvg).doubleValue
        guard ratio >= 1.3 else { return nil }
        return WeekendPattern(weekendAvg: Money.round(weekendAvg), weekdayAvg: Money.round(weekdayAvg), ratio: ratio)
    }

    /// Coefficient of variation of monthly income over the last six months (needs 3+ months with income). Lower = steadier.
    func incomeVariability(endingAt date: Date) -> Double? {
        let values = series(months: 6, endingAt: date).map { $0.income.doubleValue }.filter { $0 > 0 }
        guard values.count >= 3 else { return nil }
        let mean = values.reduce(0, +) / Double(values.count)
        guard mean > 0 else { return nil }
        let variance = values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(values.count)
        return variance.squareRoot() / mean
    }

    /// Number of distinct days in the last `days` days (including today) that have at least one record.
    func recordedDays(last days: Int) -> Int {
        let todayStart = calendar.startOfDay(for: now)
        guard let from = calendar.date(byAdding: .day, value: -(days - 1), to: todayStart) else { return 0 }
        return Set(entries.filter { $0.date >= from }.map { calendar.startOfDay(for: $0.date) }
            .filter { $0 <= todayStart }).count
    }
}
