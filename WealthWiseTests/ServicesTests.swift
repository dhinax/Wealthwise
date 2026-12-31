import XCTest
import SwiftData
import UserNotifications
@testable import WealthWise

@MainActor
final class PersistenceAndBackupTests: XCTestCase {
    var container: ModelContainer!

    override func setUp() {
        super.setUp()
        container = Persistence.makeInMemory()
    }

    private func seed(_ context: ModelContext) throws {
        context.insert(TransactionRecord(amount: Decimal(string: "450.75")!, date: TestSupport.date(2026, 3, 2), kind: .expense,
                                         category: "Groceries", title: "Weekly, \"big\" shop", paymentMethod: "UPI", isRecurring: false, notes: "line1\nline2"))
        context.insert(TransactionRecord(amount: 150_000, date: TestSupport.date(2026, 3, 1), kind: .income,
                                         category: "Monthly salary", title: "Salary", isRecurring: true))
        context.insert(Goal(name: "Emergency Fund", targetAmount: 500_000, currentAmount: 200_000, targetDate: nil, monthlyContribution: 25_000, isEmergencyFund: true))
        context.insert(Budget(category: "Shopping", monthlyLimit: 5000))
        context.insert(CustomCategory(name: "Pets", kind: .expense))
        try context.save()
    }

    func testRecordsPersistAcrossContexts() throws {
        try seed(ModelContext(container))
        let fresh = ModelContext(container)
        let all = try fresh.fetch(FetchDescriptor<TransactionRecord>())
        XCTAssertEqual(all.count, 2)
        XCTAssertEqual(all.first { $0.title == "Salary" }?.amount, 150_000)
        XCTAssertEqual(all.first { $0.category == "Groceries" }?.amount, Decimal(string: "450.75"))
    }

    func testEncryptedBackupRoundTripPreservesExactData() throws {
        try seed(ModelContext(container))
        let payload = try BackupService.makePayload(context: ModelContext(container))
        let file = try BackupService.encrypt(payload, passphrase: "correct horse")
        XCTAssertFalse(String(decoding: file, as: UTF8.self).contains("Groceries"), "backup must not be readable plaintext")

        let restored = try BackupService.decrypt(file, passphrase: "correct horse")
        XCTAssertEqual(restored.transactions.count, 2)
        XCTAssertEqual(restored.transactions.map(\.amount).sorted(), payload.transactions.map(\.amount).sorted())

        let other = Persistence.makeInMemory()
        let ctx = ModelContext(other)
        let added = try BackupService.restore(restored, into: ctx, replace: false)
        XCTAssertEqual(added, 5)
        let rows = try ctx.fetch(FetchDescriptor<TransactionRecord>())
        XCTAssertEqual(rows.first { $0.category == "Groceries" }?.amount, Decimal(string: "450.75"))
        XCTAssertEqual(rows.first { $0.category == "Groceries" }?.notes, "line1\nline2")
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<Goal>()).first?.isEmergencyFund, true)
        // Merging the same backup again adds nothing.
        XCTAssertEqual(try BackupService.restore(restored, into: ctx, replace: false), 0)
    }

    func testBackupRejectsWrongPassphraseWeakPassphraseAndGarbage() throws {
        let payload = try BackupService.makePayload(context: ModelContext(container))
        let file = try BackupService.encrypt(payload, passphrase: "passphrase1")
        XCTAssertThrowsError(try BackupService.decrypt(file, passphrase: "wrong-passphrase"))
        XCTAssertThrowsError(try BackupService.encrypt(payload, passphrase: "short"))
        XCTAssertThrowsError(try BackupService.decrypt(Data("not a backup at all, definitely".utf8), passphrase: "passphrase1"))
        var tampered = file
        tampered[tampered.count - 1] ^= 0xFF
        XCTAssertThrowsError(try BackupService.decrypt(tampered, passphrase: "passphrase1"))
    }

    func testRestoreReplaceRemovesExistingData() throws {
        let ctx = ModelContext(container)
        try seed(ctx)
        let empty = BackupPayload(createdAt: Date(), transactions: [], goals: [], budgets: [], customCategories: [])
        try BackupService.restore(empty, into: ctx, replace: true)
        XCTAssertEqual(try ctx.fetch(FetchDescriptor<TransactionRecord>()).count, 0)
    }

    func testCompleteDataDeletion() throws {
        let ctx = ModelContext(container)
        try seed(ctx)
        ctx.insert(KnowledgeItem(link: "https://example.org", title: "t", summary: "", sourceName: "s", publishedDate: nil, fetchedDate: Date()))
        try ctx.save()
        let settings = TestSupport.testSettings()
        settings.reviewedMonths = ["2026-03"]
        try DataManager.deleteEverything(context: ctx, settings: settings, notifications: NotificationService(center: MockNotificationCenter(), defaults: UserDefaults(suiteName: UUID().uuidString)!))
        let fresh = ModelContext(container)
        XCTAssertEqual(try fresh.fetch(FetchDescriptor<TransactionRecord>()).count, 0)
        XCTAssertEqual(try fresh.fetch(FetchDescriptor<Goal>()).count, 0)
        XCTAssertEqual(try fresh.fetch(FetchDescriptor<Budget>()).count, 0)
        XCTAssertEqual(try fresh.fetch(FetchDescriptor<CustomCategory>()).count, 0)
        XCTAssertEqual(try fresh.fetch(FetchDescriptor<KnowledgeItem>()).count, 0)
        XCTAssertTrue(settings.reviewedMonths.isEmpty)
    }

    func testCSVExportEscapesAndNeutralisesFormulas() {
        let rows = [TxDTO(id: UUID(), amount: "10.5", date: TestSupport.date(2026, 3, 2), kind: "expense", category: "Groceries",
                          title: "=HYPERLINK(\"x\")", paymentMethod: "UPI", isRecurring: true, notes: "a,b\nc")]
        let csv = ExportService.csv(rows)
        let lines = csv.split(separator: "\n")
        XCTAssertEqual(lines[0], "Date,Type,Category,Description,Amount,PaymentMethod,Recurring,Notes")
        XCTAssertTrue(csv.contains("2026-03-02,expense,Groceries"))
        XCTAssertTrue(csv.contains("\"'=HYPERLINK(\"\"x\"\")\""))
        XCTAssertTrue(csv.contains("\"a,b c\""))
        XCTAssertTrue(csv.contains(",10.5,"))
    }

    func testPDFIsGenerated() {
        let data = ExportService.pdf(title: "Review", sections: [ReviewSection(heading: "Income", lines: ["Total: 1"])])
        XCTAssertTrue(data.starts(with: Data("%PDF".utf8)))
    }
}

@MainActor
final class SiriCommandTests: XCTestCase {
    func testAddExpenseThenQueries() throws {
        let container = Persistence.makeInMemory()
        let now = TestSupport.date(2026, 3, 15)
        let cmd = FinanceCommands(context: ModelContext(container), currency: "INR", now: now, calendar: TestSupport.calendar)

        XCTAssertEqual(try cmd.spentToday(), "You have not recorded any spending today.")
        _ = try cmd.addExpense(amount: 500, category: "Groceries", note: nil)
        _ = try cmd.addExpense(amount: 250, category: "Fuel", note: "Petrol")
        XCTAssertTrue(try cmd.spentToday().contains("750"))
        XCTAssertTrue(try cmd.monthlyExpenses().contains("750"))
        XCTAssertTrue(try cmd.savedThisMonth().contains("need your income"))
        _ = try cmd.recordIncome(amount: 150_000, source: "Monthly salary")
        let saved = try cmd.savedThisMonth()
        XCTAssertTrue(saved.contains("1,49,250"), saved)

        let rows = try ModelContext(container).fetch(FetchDescriptor<TransactionRecord>())
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows.first { $0.category == "Monthly salary" }?.isRecurring, true)
    }

    func testInvalidAmountsAreRejected() {
        let cmd = FinanceCommands(context: ModelContext(Persistence.makeInMemory()), currency: "INR")
        XCTAssertThrowsError(try cmd.addExpense(amount: 0, category: "Groceries", note: nil))
        XCTAssertThrowsError(try cmd.recordIncome(amount: -5, source: "Bonus"))
        XCTAssertNil(FinanceCommands.decimal(from: 0))
        XCTAssertNil(FinanceCommands.decimal(from: .nan))
        XCTAssertEqual(FinanceCommands.decimal(from: 499.999999), Decimal(string: "500.00"))
        XCTAssertEqual(FinanceCommands.decimal(from: 12.5), Decimal(string: "12.5"))
    }

    func testIntentCategoryMapping() {
        XCTAssertEqual(IntentExpenseCategory.food.categoryName, "Food and Restaurants")
        XCTAssertEqual(IntentIncomeSource.salary.sourceName, "Monthly salary")
    }
}

final class MockAuthenticator: Authenticating {
    var canAuthenticate = true
    var result = true
    var calls = 0
    func authenticate(reason: String) async -> Bool { calls += 1; return result }
}

@MainActor
final class SecurityTests: XCTestCase {
    private func makeSettings(lock: Bool = true) -> AppSettings {
        let s = TestSupport.testSettings()
        s.lockEnabled = lock
        s.autoLockSeconds = 0
        return s
    }

    func testStartsLockedAndUnlocksWithBiometrics() async {
        let auth = MockAuthenticator()
        let sec = SecurityService(settings: makeSettings(), authenticator: auth)
        XCTAssertTrue(sec.isLocked)
        await sec.unlock()
        XCTAssertFalse(sec.isLocked)
        XCTAssertEqual(auth.calls, 1)
    }

    func testFailedAuthenticationStaysLocked() async {
        let auth = MockAuthenticator()
        auth.result = false
        let sec = SecurityService(settings: makeSettings(), authenticator: auth)
        await sec.unlock()
        XCTAssertTrue(sec.isLocked)
        XCTAssertTrue(sec.lastAuthFailed)
    }

    func testLocksImmediatelyWhenBackgrounded() async {
        let sec = SecurityService(settings: makeSettings(), authenticator: MockAuthenticator())
        await sec.unlock()
        sec.appEnteredBackground()
        XCTAssertTrue(sec.isLocked)
        XCTAssertTrue(sec.showPrivacyShield)
    }

    func testAutoLockDelayIsRespected() async {
        let settings = makeSettings()
        settings.autoLockSeconds = 60
        let sec = SecurityService(settings: settings, authenticator: MockAuthenticator())
        await sec.unlock()
        let t0 = Date()
        sec.appEnteredBackground(now: t0)
        XCTAssertFalse(sec.isLocked)
        sec.appBecameActive(now: t0.addingTimeInterval(30))
        XCTAssertFalse(sec.isLocked)
        sec.appEnteredBackground(now: t0)
        sec.appBecameActive(now: t0.addingTimeInterval(61))
        XCTAssertTrue(sec.isLocked)
    }

    func testNoLockWhenDisabledOrDeviceHasNoPasscode() {
        XCTAssertFalse(SecurityService(settings: makeSettings(lock: false), authenticator: MockAuthenticator()).isLocked)
        let none = MockAuthenticator()
        none.canAuthenticate = false
        XCTAssertFalse(SecurityService(settings: makeSettings(), authenticator: none).isLocked)
    }

    func testEnableAndDisableLockRequireAuthentication() async {
        let settings = makeSettings(lock: false)
        let auth = MockAuthenticator()
        let sec = SecurityService(settings: settings, authenticator: auth)
        let enabled = await sec.enableLock()
        XCTAssertTrue(enabled)
        XCTAssertTrue(settings.lockEnabled)
        auth.result = false
        let disabled = await sec.disableLock()
        XCTAssertFalse(disabled)
        XCTAssertTrue(settings.lockEnabled)
    }
}

final class MockNotificationCenter: NotificationCenterProtocol {
    var authorized = false
    var grantOnRequest = true
    var added: [UNNotificationRequest] = []
    var removed: [String] = []
    var removedAll = false

    func requestAuthorization() async throws -> Bool { if grantOnRequest { authorized = true }; return grantOnRequest }
    func isAuthorized() async -> Bool { authorized }
    func add(_ request: UNNotificationRequest) async throws { added.append(request) }
    func removePending(identifiers: [String]) { removed += identifiers }
    func removeAllPending() { removedAll = true }
}

final class NotificationTests: XCTestCase {
    private func service(_ center: MockNotificationCenter) -> NotificationService {
        NotificationService(center: center, defaults: UserDefaults(suiteName: "n-\(UUID().uuidString)")!)
    }

    func testPermissionDeniedSchedulesNothing() async {
        let center = MockNotificationCenter()
        center.grantOnRequest = false
        let svc = service(center)
        let granted = await svc.requestPermission()
        XCTAssertFalse(granted)
        let settings = TestSupport.testSettings()
        settings.notifyDaily = true
        await svc.applySettings(settings)
        XCTAssertTrue(center.added.isEmpty)
    }

    func testEachCategoryCanBeEnabledIndependently() async {
        let center = MockNotificationCenter()
        center.authorized = true
        let settings = TestSupport.testSettings()
        settings.notifyDaily = true
        await service(center).applySettings(settings)
        XCTAssertEqual(center.added.map(\.identifier), [NotificationService.ID.daily])
        settings.notifyMonthly = true
        center.added = []
        await service(center).applySettings(settings)
        XCTAssertEqual(Set(center.added.map(\.identifier)), [NotificationService.ID.daily, NotificationService.ID.monthly])
    }

    func testAllOffCancelsEverything() async {
        let center = MockNotificationCenter()
        center.authorized = true
        await service(center).applySettings(TestSupport.testSettings())
        XCTAssertTrue(center.removedAll)
        XCTAssertTrue(center.added.isEmpty)
    }

    func testBudgetAlertSentOncePerThresholdAndHasNoAmounts() async {
        let center = MockNotificationCenter()
        center.authorized = true
        let settings = TestSupport.testSettings()
        settings.notifyBudget = true
        let now = TestSupport.date(2026, 3, 15)
        let engine = TestSupport.engine([TestSupport.entry(950, 2026, 3, 2, .expense, "Shopping")], now: now)
        let svc = service(center)
        await svc.refreshDynamic(engine: engine, budgets: [BudgetInfo(category: "Shopping", limit: 1000)], goals: [], settings: settings)
        await svc.refreshDynamic(engine: engine, budgets: [BudgetInfo(category: "Shopping", limit: 1000)], goals: [], settings: settings)
        XCTAssertEqual(center.added.count, 1)
        let body = center.added[0].content.body
        XCTAssertEqual(body, "You have reached 90% of your shopping budget.")
        XCTAssertFalse(body.contains("950"))
    }

    func testGoalMilestoneMessage() async {
        let center = MockNotificationCenter()
        center.authorized = true
        let settings = TestSupport.testSettings()
        settings.notifyGoals = true
        let goal = GoalInfo(id: UUID(), name: "Emergency", target: 100, current: 72, targetDate: nil, monthly: 0, isEmergencyFund: true)
        await service(center).refreshDynamic(engine: TestSupport.engine([]), budgets: [], goals: [goal], settings: settings)
        XCTAssertEqual(center.added.first?.content.body, "You are 50% toward your emergency fund goal.")
    }

    func testWeeklyMessageUsesPercentagesOnly() {
        let now = TestSupport.date(2026, 3, 15)
        let e = TestSupport.engine([
            TestSupport.entry(1000, 2026, 3, 8, .expense, "Food and Restaurants"),
            TestSupport.entry(880, 2026, 3, 13, .expense, "Food and Restaurants")
        ], now: now)
        XCTAssertEqual(NotificationService.weeklyMessage(engine: e), "You spent 12% less on restaurants this week.")
        XCTAssertEqual(NotificationService.weeklyMessage(engine: TestSupport.engine([], now: now)), "Your weekly spending summary is ready.")
    }
}

final class SettingsTests: XCTestCase {
    func testSettingsPersistAndDefaults() {
        let defaults = UserDefaults(suiteName: "s-\(UUID().uuidString)")!
        let a = AppSettings(defaults: defaults)
        XCTAssertEqual(a.currencyCode, "INR")
        XCTAssertTrue(a.lockEnabled)
        XCTAssertFalse(a.notifyDaily)
        a.currencyCode = "AUD"
        a.notifyBudget = true
        let b = AppSettings(defaults: defaults)
        XCTAssertEqual(b.currencyCode, "AUD")
        XCTAssertTrue(b.notifyBudget)
    }

    func testReviewedMonthKeys() {
        let s = TestSupport.testSettings()
        s.markReviewed(month: TestSupport.date(2026, 3, 9), calendar: TestSupport.calendar)
        s.markReviewed(month: TestSupport.date(2026, 3, 20), calendar: TestSupport.calendar)
        XCTAssertEqual(s.reviewedMonths, ["2026-03"])
    }
}
