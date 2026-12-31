import Foundation
import SwiftData

enum CommandError: LocalizedError {
    case invalidAmount
    var errorDescription: String? { "The amount must be greater than zero." }
}

/// The logic behind Siri / Shortcuts actions. Kept separate from the AppIntents types so it can be unit tested.
struct FinanceCommands {
    let context: ModelContext
    let currency: String
    var now: Date = Date()
    var calendar: Calendar = .current

    static func live() -> FinanceCommands {
        FinanceCommands(context: ModelContext(Persistence.shared), currency: AppSettings.shared.currencyCode)
    }

    private func fmt(_ v: Decimal) -> String { Money.format(v, currency: currency, fractionDigits: 0) }

    private func engine() throws -> FinanceEngine {
        let all = try context.fetch(FetchDescriptor<TransactionRecord>())
        return FinanceEngine(entries: all.map(\.entry), calendar: calendar, now: now)
    }

    /// Converts a Double from Siri into an exact two-decimal Decimal.
    static func decimal(from value: Double) -> Decimal? {
        guard value.isFinite, value > 0, value < 1_000_000_000 else { return nil }
        return Money.round(Decimal(string: String(format: "%.2f", value), locale: Locale(identifier: "en_US_POSIX")) ?? 0)
    }

    @discardableResult
    func addExpense(amount: Decimal, category: String, note: String?) throws -> String {
        guard amount > 0 else { throw CommandError.invalidAmount }
        context.insert(TransactionRecord(amount: amount, date: now, kind: .expense, category: category, title: note ?? category))
        try context.save()
        return "Added \(fmt(amount)) for \(category)."
    }

    @discardableResult
    func recordIncome(amount: Decimal, source: String) throws -> String {
        guard amount > 0 else { throw CommandError.invalidAmount }
        context.insert(TransactionRecord(amount: amount, date: now, kind: .income, category: source, title: source,
                                         isRecurring: IncomeSource(rawValue: source)?.isRecurringByDefault ?? false))
        try context.save()
        return "Recorded \(fmt(amount)) of income from \(source)."
    }

    func spentToday() throws -> String {
        let e = try engine()
        let total = e.spending(in: e.dayRange(containing: now))
        return total == 0 ? "You have not recorded any spending today." : "You spent \(fmt(total)) today."
    }

    func monthlyExpenses() throws -> String {
        let s = try engine().summary(for: now)
        return s.spending == 0 ? "You have not recorded any expenses this month." : "Your expenses this month are \(fmt(s.spending))."
    }

    func savedThisMonth() throws -> String {
        let s = try engine().summary(for: now)
        guard s.income > 0 else { return "I need your income for this month to calculate savings. Record your income first." }
        let rate = s.savingsRate.map { " (\($0)% of income)" } ?? ""
        return "You have saved \(fmt(s.savings)) this month\(rate)."
    }
}
