import Foundation
import UserNotifications

protocol NotificationCenterProtocol {
    func requestAuthorization() async throws -> Bool
    func isAuthorized() async -> Bool
    func add(_ request: UNNotificationRequest) async throws
    func removePending(identifiers: [String])
    func removeAllPending()
}

struct SystemNotificationCenter: NotificationCenterProtocol {
    private var center: UNUserNotificationCenter { UNUserNotificationCenter.current() }

    func requestAuthorization() async throws -> Bool {
        try await center.requestAuthorization(options: [.alert, .sound])
    }

    func isAuthorized() async -> Bool {
        let s = await center.notificationSettings().authorizationStatus
        return s == .authorized || s == .provisional
    }

    func add(_ request: UNNotificationRequest) async throws { try await center.add(request) }
    func removePending(identifiers: [String]) { center.removePendingNotificationRequests(withIdentifiers: identifiers) }
    func removeAllPending() { center.removeAllPendingNotificationRequests() }
}

/// Local notifications only. Messages never contain amounts or balances.
final class NotificationService {
    static let shared = NotificationService()

    private let center: NotificationCenterProtocol
    private let defaults: UserDefaults

    init(center: NotificationCenterProtocol = SystemNotificationCenter(), defaults: UserDefaults = .standard) {
        self.center = center
        self.defaults = defaults
    }

    enum ID {
        static let daily = "ww.daily"
        static let weekly = "ww.weekly"
        static let monthly = "ww.monthly"
    }

    func requestPermission() async -> Bool {
        do { return try await center.requestAuthorization() } catch { return false }
    }

    /// Applies the on/off switches. Repeating reminders are scheduled here; data-driven ones in `refreshDynamic`.
    func applySettings(_ settings: AppSettings) async {
        let anyOn = settings.notifyDaily || settings.notifyWeekly || settings.notifyMonthly || settings.notifyGoals || settings.notifyBudget
        guard anyOn else { center.removeAllPending(); return }
        guard await center.isAuthorized() else { return }

        center.removePending(identifiers: [ID.daily, ID.monthly])
        if settings.notifyDaily {
            await schedule(id: ID.daily, title: "WealthWise AI", body: "Remember to record today's expenses.",
                           trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: 20, minute: 0), repeats: true))
        }
        if settings.notifyMonthly {
            await schedule(id: ID.monthly, title: "WealthWise AI", body: "Your monthly financial summary is ready.",
                           trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(day: 1, hour: 9, minute: 0), repeats: true))
        }
        if !settings.notifyWeekly { center.removePending(identifiers: [ID.weekly]) }
    }

    /// Weekly summary, budget alerts and goal milestones, computed on this device from local data.
    func refreshDynamic(engine: FinanceEngine, budgets: [BudgetInfo], goals: [GoalInfo], settings: AppSettings) async {
        guard await center.isAuthorized() else { return }
        let monthKey = AppSettings.monthKey(engine.now, calendar: engine.calendar)

        if settings.notifyWeekly {
            center.removePending(identifiers: [ID.weekly])
            await schedule(id: ID.weekly, title: "WealthWise AI", body: NotificationService.weeklyMessage(engine: engine),
                           trigger: UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: 18, minute: 0, weekday: 1), repeats: false))
        }

        if settings.notifyBudget {
            for b in budgets where b.limit > 0 {
                let used = (engine.categoryTotal(b.category, in: engine.now) / b.limit * 100).doubleValue
                for threshold in [100, 90] where used >= Double(threshold) {
                    let key = "ww.budget.\(b.category).\(monthKey).\(threshold)"
                    if sendOnce(key: key) {
                        await schedule(id: key, title: "Budget alert",
                                       body: "You have reached \(threshold)% of your \(b.category.lowercased()) budget.",
                                       trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false))
                    }
                    break
                }
            }
        }

        if settings.notifyGoals {
            for g in goals where g.target > 0 {
                let pct = Int(g.progress * 100)
                guard let milestone = [100, 75, 50, 25].first(where: { pct >= $0 }) else { continue }
                let key = "ww.goal.\(g.id.uuidString).\(milestone)"
                if sendOnce(key: key) {
                    let label = g.isEmergencyFund ? "your emergency fund goal" : "one of your goals"
                    await schedule(id: key, title: "Goal progress",
                                   body: milestone == 100 ? "You reached \(label)!" : "You are \(milestone)% toward \(label).",
                                   trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false))
                }
            }
        }
    }

    /// Percentages only. Falls back to a generic message when there is not enough history.
    static func weeklyMessage(engine: FinanceEngine) -> String {
        let cal = engine.calendar
        let today = cal.startOfDay(for: engine.now)
        guard let tomorrow = cal.date(byAdding: .day, value: 1, to: today),
              let weekStart = cal.date(byAdding: .day, value: -7, to: tomorrow),
              let prevStart = cal.date(byAdding: .day, value: -14, to: tomorrow) else { return "Your weekly spending summary is ready." }
        let food = ExpenseCategory.food.rawValue
        let thisWeek = Money.sum(engine.entries.filter { $0.isSpending && $0.category == food && $0.date >= weekStart && $0.date < tomorrow }.map(\.amount))
        let lastWeek = Money.sum(engine.entries.filter { $0.isSpending && $0.category == food && $0.date >= prevStart && $0.date < weekStart }.map(\.amount))
        guard lastWeek > 0, let change = Money.percentChange(from: lastWeek, to: thisWeek), change != 0 else {
            return "Your weekly spending summary is ready."
        }
        let p = Money.round(abs(change), scale: 0)
        return change < 0 ? "You spent \(p)% less on restaurants this week." : "You spent \(p)% more on restaurants this week."
    }

    func cancelAll() {
        center.removeAllPending()
        defaults.removeObject(forKey: "sentAlerts")
    }

    // MARK: - Helpers

    private func sendOnce(key: String) -> Bool {
        var sent = Set(defaults.stringArray(forKey: "sentAlerts") ?? [])
        if sent.contains(key) { return false }
        sent.insert(key)
        defaults.set(Array(sent), forKey: "sentAlerts")
        return true
    }

    private func schedule(id: String, title: String, body: String, trigger: UNNotificationTrigger) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        do {
            try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        } catch {
            Log.notifications.error("Could not schedule a notification.")
        }
    }
}
