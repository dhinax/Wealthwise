import Foundation

struct ParsedEntry: Equatable {
    var amount: Decimal?
    var kind: EntryKind
    var category: String
    var title: String
    var date: Date
}

/// Rule-based interpreter for phrases like "Spent 450 on dinner". The result is always shown for confirmation.
enum QuickEntryParser {
    private static let expenseVerbs: Set<String> = ["spent", "spend", "paid", "pay", "bought", "buy", "purchased", "purchase"]
    private static let fillerWords: Set<String> = ["spent", "spend", "paid", "pay", "bought", "buy", "purchased", "purchase", "i", "my", "me", "rupees", "rupee", "rs", "inr", "usd", "aud", "dollars", "dollar", "on", "for", "today", "yesterday", "of", "a", "an", "the", "received", "earned", "record", "add", "expense", "income", "credited"]

    static func parse(_ text: String, now: Date = Date(), calendar: Calendar = .current) -> ParsedEntry? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let (amount, matchRange) = extractAmount(trimmed) else { return nil }
        let lower = trimmed.lowercased()
        let words = CategoryKeywords.words(in: trimmed)

        let hasExpenseVerb = !words.isDisjoint(with: expenseVerbs)
        let strongIncome: Set<String> = ["received", "earned", "credited"]
        let hasIncomeSignal = !words.isDisjoint(with: CategoryKeywords.incomeSignalWords)
        let kind: EntryKind = (hasIncomeSignal && (!hasExpenseVerb || !words.isDisjoint(with: strongIncome))) ? .income : .expense

        let category = CategoryKeywords.match(trimmed, kind: kind)
            ?? (kind == .income ? CategoryCatalog.otherIncome : CategoryCatalog.miscellaneous)

        var date = now
        if lower.contains("yesterday") { date = calendar.date(byAdding: .day, value: -1, to: now) ?? now }

        // Title: text after "on"/"for" when present, otherwise the text without the amount and filler words.
        var remainder = trimmed
        remainder.removeSubrange(matchRange)
        var tokens = remainder.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        if let idx = tokens.firstIndex(where: { ["on", "for"].contains($0.lowercased()) }), idx + 1 < tokens.count {
            tokens = Array(tokens[(idx + 1)...])
        }
        let titleWords = tokens.filter { !fillerWords.contains($0.lowercased()) }
        var title = titleWords.joined(separator: " ")
        if title.isEmpty { title = category }
        title = title.prefix(1).uppercased() + title.dropFirst()
        return ParsedEntry(amount: amount, kind: kind, category: category, title: title, date: date)
    }

    /// Finds the most plausible amount: one next to a currency marker, otherwise the largest number.
    private static func extractAmount(_ text: String) -> (Decimal, Range<String.Index>)? {
        let pattern = "(₹|rs\\.?\\s*|inr\\s*|\\$|usd\\s*|aud\\s*|€|£)?\\s*(\\d[\\d,]*(?:\\.\\d+)?)\\s*(k\\b|lakhs?\\b|lacs?\\b|rupees?\\b|dollars?\\b)?"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = text as NSString
        var best: (value: Decimal, range: Range<String.Index>, marked: Bool)?
        for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            guard let numRange = Range(m.range(at: 2), in: text), let full = Range(m.range, in: text) else { continue }
            guard var value = Money.parse(String(text[numRange])), value > 0 else { continue }
            let suffix = m.range(at: 3).location != NSNotFound ? ns.substring(with: m.range(at: 3)).lowercased() : ""
            if suffix == "k" { value *= 1000 }
            if suffix.hasPrefix("lakh") || suffix.hasPrefix("lac") { value *= 100_000 }
            let marked = m.range(at: 1).location != NSNotFound || suffix.hasPrefix("rupee") || suffix.hasPrefix("dollar")
            if let b = best {
                if (marked && !b.marked) || (marked == b.marked && value > b.value) { best = (value, full, marked) }
            } else {
                best = (value, full, marked)
            }
        }
        guard let b = best else { return nil }
        return (b.value, b.range)
    }
}
