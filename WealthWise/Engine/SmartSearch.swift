import Foundation

struct SmartQuery: Equatable {
    enum Intent { case list, total, topCategory }
    var intent: Intent
    var category: String?
    var kind: EntryKind
    var range: Range<Date>?
    var rangeLabel: String?
}

/// Understands searches such as "Show my food expenses from last month".
enum SmartSearch {
    static func parse(_ text: String, customCategories: [String] = [], now: Date = Date(), calendar: Calendar = .current) -> SmartQuery? {
        let lower = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !lower.isEmpty else { return nil }
        let engine = FinanceEngine(entries: [], calendar: calendar, now: now)

        var kind: EntryKind = .expense
        let words = CategoryKeywords.words(in: lower)
        if !words.isDisjoint(with: ["income", "salary", "earn", "earned", "earning", "earnings"]) { kind = .income }

        var category: String? = CategoryKeywords.match(lower, kind: kind)
        if category == nil, let custom = customCategories.first(where: { lower.contains($0.lowercased()) }) { category = custom }
        for name in (kind == .expense ? CategoryCatalog.expenseNames : CategoryCatalog.incomeNames) where lower.contains(name.lowercased()) {
            category = name
        }

        var range: Range<Date>?
        var label: String?
        let monthNow = engine.monthStart(now)
        if lower.contains("today") { range = engine.dayRange(containing: now); label = "today" }
        else if lower.contains("yesterday"), let y = calendar.date(byAdding: .day, value: -1, to: now) { range = engine.dayRange(containing: y); label = "yesterday" }
        else if lower.contains("last month") { range = engine.monthRange(engine.shift(monthNow, by: -1)); label = "last month" }
        else if lower.contains("this month") { range = engine.monthRange(monthNow); label = "this month" }
        else if lower.contains("last year"), let y = calendar.dateInterval(of: .year, for: calendar.date(byAdding: .year, value: -1, to: now) ?? now) { range = y.start..<y.end; label = "last year" }
        else if lower.contains("this year"), let y = calendar.dateInterval(of: .year, for: now) { range = y.start..<y.end; label = "this year" }
        else if lower.contains("last week"), let w = calendar.dateInterval(of: .weekOfYear, for: calendar.date(byAdding: .weekOfYear, value: -1, to: now) ?? now) { range = w.start..<w.end; label = "last week" }
        else if lower.contains("this week"), let w = calendar.dateInterval(of: .weekOfYear, for: now) { range = w.start..<w.end; label = "this week" }

        let asksTop = (lower.contains("highest") || lower.contains("most") || lower.contains("top") || lower.contains("biggest")) && lower.contains("categor")
        let asksTotal = lower.contains("how much") || lower.contains("total")

        if asksTop { return SmartQuery(intent: .topCategory, category: nil, kind: kind, range: range ?? engine.monthRange(monthNow), rangeLabel: label ?? "this month") }
        if category == nil && range == nil { return nil }
        return SmartQuery(intent: asksTotal ? .total : .list, category: category, kind: kind, range: range, rangeLabel: label)
    }

    static func matches(_ query: SmartQuery, in entries: [Entry]) -> [Entry] {
        entries.filter { e in
            guard e.kind == query.kind else { return false }
            if let c = query.category, e.category != c { return false }
            if let r = query.range, !r.contains(e.date) { return false }
            return true
        }
    }

    static func answer(_ query: SmartQuery, entries: [Entry], currency: String) -> String {
        let matched = matches(query, in: entries)
        let when = query.rangeLabel.map { " " + $0 } ?? ""
        switch query.intent {
        case .topCategory:
            var totals: [String: Decimal] = [:]
            for e in matched where !e.isInvestment { totals[e.category, default: 0] += e.amount }
            guard let top = totals.max(by: { $0.value < $1.value }) else { return "There are no \(query.kind.rawValue) records for\(when)." }
            return "Your highest \(query.kind == .expense ? "spending" : "income") category\(when) is \(top.key): \(Money.format(top.value, currency: currency, fractionDigits: 0))."
        case .total, .list:
            guard !matched.isEmpty else { return "No matching \(query.kind.rawValue) records found." }
            let total = Money.sum(matched.map(\.amount))
            let name = query.category.map { " on \($0)" } ?? ""
            return "\(matched.count) record(s)\(name)\(when): \(Money.format(total, currency: currency, fractionDigits: 0)) in total."
        }
    }
}
