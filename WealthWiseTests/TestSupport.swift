import XCTest
@testable import WealthWise

enum TestSupport {
    static var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    static func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    static func entry(_ amount: Decimal, _ y: Int, _ m: Int, _ d: Int, _ kind: EntryKind = .expense,
                      _ category: String = "Groceries", title: String = "", recurring: Bool = false) -> Entry {
        Entry(amount: amount, date: date(y, m, d), kind: kind, category: category, title: title, isRecurring: recurring)
    }

    static func engine(_ entries: [Entry], now: Date = date(2026, 3, 15)) -> FinanceEngine {
        FinanceEngine(entries: entries, calendar: calendar, now: now)
    }

    static func testSettings() -> AppSettings {
        let defaults = UserDefaults(suiteName: "WealthWiseTests-\(UUID().uuidString)")!
        return AppSettings(defaults: defaults)
    }
}
