import Foundation
import SwiftUI

/// User preferences. Stored in UserDefaults (no financial data lives here).
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private let defaults: UserDefaults

    @Published var currencyCode: String { didSet { defaults.set(currencyCode, forKey: "currencyCode") } }
    @Published var countryCode: String { didSet { defaults.set(countryCode, forKey: "countryCode") } }
    @Published var lockEnabled: Bool { didSet { defaults.set(lockEnabled, forKey: "lockEnabled") } }
    /// 0 = lock as soon as the app leaves the foreground.
    @Published var autoLockSeconds: Int { didSet { defaults.set(autoLockSeconds, forKey: "autoLockSeconds") } }
    @Published var notifyDaily: Bool { didSet { defaults.set(notifyDaily, forKey: "notifyDaily") } }
    @Published var notifyWeekly: Bool { didSet { defaults.set(notifyWeekly, forKey: "notifyWeekly") } }
    @Published var notifyMonthly: Bool { didSet { defaults.set(notifyMonthly, forKey: "notifyMonthly") } }
    @Published var notifyGoals: Bool { didSet { defaults.set(notifyGoals, forKey: "notifyGoals") } }
    @Published var notifyBudget: Bool { didSet { defaults.set(notifyBudget, forKey: "notifyBudget") } }
    @Published var savingsTargetPercent: Int { didSet { defaults.set(savingsTargetPercent, forKey: "savingsTargetPercent") } }
    @Published var customFeedURL: String { didSet { defaults.set(customFeedURL, forKey: "customFeedURL") } }
    @Published var reviewedMonths: [String] { didSet { defaults.set(reviewedMonths, forKey: "reviewedMonths") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        currencyCode = defaults.string(forKey: "currencyCode") ?? "INR"
        countryCode = defaults.string(forKey: "countryCode") ?? "IN"
        lockEnabled = ProcessInfo.processInfo.arguments.contains("-UITesting") ? false : (defaults.object(forKey: "lockEnabled") as? Bool ?? true)
        autoLockSeconds = defaults.object(forKey: "autoLockSeconds") as? Int ?? 0
        notifyDaily = defaults.bool(forKey: "notifyDaily")
        notifyWeekly = defaults.bool(forKey: "notifyWeekly")
        notifyMonthly = defaults.bool(forKey: "notifyMonthly")
        notifyGoals = defaults.bool(forKey: "notifyGoals")
        notifyBudget = defaults.bool(forKey: "notifyBudget")
        savingsTargetPercent = defaults.object(forKey: "savingsTargetPercent") as? Int ?? 20
        customFeedURL = defaults.string(forKey: "customFeedURL") ?? ""
        reviewedMonths = defaults.stringArray(forKey: "reviewedMonths") ?? []
    }

    func format(_ value: Decimal, digits: Int? = 0) -> String {
        Money.format(value, currency: currencyCode, fractionDigits: digits)
    }

    func markReviewed(month: Date, calendar: Calendar = .current) {
        let key = AppSettings.monthKey(month, calendar: calendar)
        if !reviewedMonths.contains(key) { reviewedMonths.append(key) }
    }

    static func monthKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month], from: date)
        return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
    }

    static let countries: [(code: String, name: String)] = [
        ("IN", "India"), ("US", "United States"), ("AU", "Australia"), ("GB", "United Kingdom"), ("OTHER", "Other")
    ]
}

enum AppTab: Hashable {
    case home, expenses, insights, advisor, goals, settings
}

/// Lets App Intents (e.g. "open my dashboard") steer the UI.
final class AppRouter: ObservableObject {
    static let shared = AppRouter()
    @Published var selectedTab: AppTab = .home
}
