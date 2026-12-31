import Foundation

extension Decimal {
    var doubleValue: Double { NSDecimalNumber(decimal: self).doubleValue }
}

/// All money maths uses `Decimal`. Floating point is only used for display-only statistics.
enum Money {
    static let supportedCurrencies: [String] = ["INR", "USD", "AUD", "EUR", "GBP"]

    static func localeIdentifier(for currency: String) -> String {
        switch currency {
        case "INR": return "en_IN"
        case "USD": return "en_US"
        case "AUD": return "en_AU"
        case "EUR": return "en_IE"
        case "GBP": return "en_GB"
        default: return "en_US"
        }
    }

    /// Rounds half away from zero ("plain") to `scale` decimal places.
    static func round(_ value: Decimal, scale: Int = 2) -> Decimal {
        var input = value
        var output = Decimal()
        NSDecimalRound(&output, &input, scale, .plain)
        return output
    }

    static func roundUp(_ value: Decimal, scale: Int = 2) -> Decimal {
        var input = value
        var output = Decimal()
        NSDecimalRound(&output, &input, scale, .up)
        return output
    }

    /// Parses user-typed amounts such as "1,250.50", "₹450" or "12,5".
    static func parse(_ text: String) -> Decimal? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let commaCount = s.filter { $0 == "," }.count
        if !s.contains("."), commaCount == 1, let idx = s.lastIndex(of: ",") {
            let tail = s[s.index(after: idx)...].filter { $0.isASCII && $0.isNumber }
            if tail.count >= 1 && tail.count <= 2 { s = s.replacingOccurrences(of: ",", with: ".") }
        }
        let cleaned = s.filter { ($0.isASCII && $0.isNumber) || $0 == "." }
        guard !cleaned.isEmpty, cleaned.filter({ $0 == "." }).count <= 1 else { return nil }
        return Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX"))
    }

    static func format(_ value: Decimal, currency: String, fractionDigits: Int? = nil) -> String {
        let f = NumberFormatter()
        f.numberStyle = .currency
        f.locale = Locale(identifier: localeIdentifier(for: currency))
        f.currencyCode = currency
        f.roundingMode = .halfUp
        if let d = fractionDigits {
            f.minimumFractionDigits = d
            f.maximumFractionDigits = d
        }
        return f.string(from: NSDecimalNumber(decimal: value)) ?? "\(value)"
    }

    /// Percentage change from `old` to `new`, rounded to one decimal. Nil if `old` is zero.
    static func percentChange(from old: Decimal, to new: Decimal) -> Decimal? {
        guard old != 0 else { return nil }
        return round((new - old) / old * 100, scale: 1)
    }

    static func percentText(_ value: Decimal, digits: Int = 1) -> String {
        "\(round(value, scale: digits))%"
    }

    static func sum(_ values: [Decimal]) -> Decimal {
        values.reduce(Decimal(0), +)
    }

    /// Rounds a suggested limit to a tidy figure.
    static func tidy(_ value: Decimal) -> Decimal {
        let unit: Decimal = value >= 1000 ? 100 : 10
        guard value > 0 else { return 0 }
        let units = round(value / unit, scale: 0)
        return max(units, 1) * unit
    }
}
