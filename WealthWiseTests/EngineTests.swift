import XCTest
@testable import WealthWise

final class FinanceEngineTests: XCTestCase {
    typealias T = TestSupport

    func testIncomeExpensesSavingsAndRate() {
        let e = T.engine([
            T.entry(150_000, 2026, 3, 1, .income, "Monthly salary"),
            T.entry(50_000, 2026, 3, 2, .expense, "Rent / Housing"),
            T.entry(35_000, 2026, 3, 5, .expense, "Groceries")
        ])
        let s = e.summary(for: T.date(2026, 3, 20))
        XCTAssertEqual(s.income, 150_000)
        XCTAssertEqual(s.spending, 85_000)
        XCTAssertEqual(s.savings, 65_000)
        XCTAssertEqual(s.savingsRate, Decimal(string: "43.3"))
    }

    func testSavingsRateIsNilWithoutIncome() {
        let e = T.engine([T.entry(100, 2026, 3, 1)])
        XCTAssertNil(e.summary(for: T.date(2026, 3, 1)).savingsRate)
    }

    func testInvestmentsAreSavedNotSpent() {
        let e = T.engine([
            T.entry(100_000, 2026, 3, 1, .income, "Monthly salary"),
            T.entry(20_000, 2026, 3, 3, .expense, "Investments"),
            T.entry(30_000, 2026, 3, 4, .expense, "Groceries")
        ])
        let s = e.summary(for: T.date(2026, 3, 1))
        XCTAssertEqual(s.spending, 30_000)
        XCTAssertEqual(s.invested, 20_000)
        XCTAssertEqual(s.savings, 70_000)
        XCTAssertEqual(s.remaining, 50_000)
    }

    func testMonthEndAndYearEndBoundaries() {
        let e = T.engine([
            T.entry(10, 2025, 12, 31, .expense, "Groceries"),
            Entry(amount: 20, date: T.date(2025, 12, 31, 23, 59), kind: .expense, category: "Groceries"),
            Entry(amount: 40, date: T.date(2026, 1, 1, 0, 0), kind: .expense, category: "Groceries")
        ], now: T.date(2026, 1, 15))
        XCTAssertEqual(e.summary(for: T.date(2025, 12, 1)).spending, 30)
        XCTAssertEqual(e.summary(for: T.date(2026, 1, 1)).spending, 40)
        let series = e.series(months: 2, endingAt: T.date(2026, 1, 10))
        XCTAssertEqual(series.map(\.spending), [30, 40])
        XCTAssertEqual(e.shift(T.date(2025, 12, 15), by: 1), T.date(2026, 1, 1, 0, 0))
    }

    func testLeapDayFebruary() {
        let e = T.engine([T.entry(5, 2028, 2, 29), T.entry(7, 2028, 3, 1)], now: T.date(2028, 3, 10))
        XCTAssertEqual(e.summary(for: T.date(2028, 2, 1)).spending, 5)
        XCTAssertEqual(e.summary(for: T.date(2028, 3, 1)).spending, 7)
    }

    func testDecimalPrecisionAndRounding() {
        var total: Decimal = 0
        for _ in 0..<10 { total += Decimal(string: "0.1")! }
        XCTAssertEqual(total, 1)
        XCTAssertEqual(Money.round(Decimal(string: "2.675")!), Decimal(string: "2.68"))
        XCTAssertEqual(Money.round(Decimal(string: "2.674")!), Decimal(string: "2.67"))
        XCTAssertEqual(Money.parse("1,250.50"), Decimal(string: "1250.5"))
        XCTAssertEqual(Money.parse("₹450"), 450)
        XCTAssertNil(Money.parse("abc"))
    }

    func testCurrencyFormattingUsesLakhGroupingForINR() {
        let text = Money.format(150_000, currency: "INR", fractionDigits: 0)
        XCTAssertTrue(text.contains("1,50,000"), text)
        XCTAssertTrue(text.contains("₹"), text)
        XCTAssertTrue(Money.format(1234.5, currency: "USD", fractionDigits: 2).contains("1,234.50"))
    }

    func testRecurringDetection() {
        let e = T.engine([
            T.entry(499, 2026, 1, 5, .expense, "Subscriptions", title: "Netflix"),
            T.entry(499, 2026, 2, 5, .expense, "Subscriptions", title: "Netflix"),
            T.entry(499, 2026, 3, 5, .expense, "Subscriptions", title: "Netflix"),
            T.entry(300, 2026, 3, 6, .expense, "Groceries", title: "Milk"),
            T.entry(800, 2026, 3, 7, .expense, "Entertainment", title: "Gym", recurring: true)
        ])
        let titles = e.recurringExpenses().map(\.title)
        XCTAssertTrue(titles.contains("Netflix"))
        XCTAssertTrue(titles.contains("Gym"))
        XCTAssertFalse(titles.contains("Milk"))
        XCTAssertEqual(e.recurringExpenses().first { $0.title == "Netflix" }?.monthlyAmount, 499)
    }

    func testUnusualTransactionNeedsEnoughHistory() {
        var entries = (1...6).map { T.entry(Decimal(100 + $0), 2026, 1, $0, .expense, "Fuel") }
        let big = T.entry(900, 2026, 3, 1, .expense, "Fuel")
        entries.append(big)
        let e = T.engine(entries)
        XCTAssertNotNil(e.unusual(big))
        XCTAssertNil(T.engine([big]).unusual(big))
    }

    func testIncomeVariability() {
        let steady = T.engine((1...3).map { T.entry(1000, 2026, $0, 1, .income, "Monthly salary") })
        XCTAssertEqual(steady.incomeVariability(endingAt: T.date(2026, 3, 1)) ?? 1, 0, accuracy: 0.0001)
        XCTAssertNil(T.engine([T.entry(1000, 2026, 3, 1, .income, "Monthly salary")]).incomeVariability(endingAt: T.date(2026, 3, 1)))
    }
}

final class InsightAndScoreTests: XCTestCase {
    typealias T = TestSupport

    func testCategoryIncreaseInsightHasEvidenceAndSaving() {
        var entries: [Entry] = [T.entry(40_000, 2026, 3, 1, .income, "Monthly salary")]
        for m in 12...12 { entries.append(T.entry(1000, 2025, m, 10, .expense, "Food and Restaurants")) }
        entries.append(T.entry(1000, 2026, 1, 10, .expense, "Food and Restaurants"))
        entries.append(T.entry(1000, 2026, 2, 10, .expense, "Food and Restaurants"))
        entries.append(T.entry(2000, 2026, 3, 10, .expense, "Food and Restaurants"))
        let e = T.engine(entries)
        let ie = InsightEngine(engine: e, goals: [], budgets: [], currency: "INR", month: T.date(2026, 3, 1))
        let insight = ie.all().first { $0.id == "increase-Food and Restaurants" }
        XCTAssertNotNil(insight)
        XCTAssertEqual(insight?.annualSaving, 12_000)
        XCTAssertFalse(insight?.evidence.isEmpty ?? true)
        XCTAssertFalse(insight?.assumptions.isEmpty ?? true)
    }

    func testNoComparisonInsightsWithTooLittleHistory() {
        let e = T.engine([T.entry(1000, 2026, 3, 1, .expense, "Food and Restaurants")])
        let ie = InsightEngine(engine: e, goals: [], budgets: [], currency: "INR", month: T.date(2026, 3, 1))
        XCTAssertFalse(ie.all().contains { $0.id.hasPrefix("increase") || $0.id == "savings-improving" })
    }

    func testEmptyDataGivesKeepRecordingInsightOnly() {
        let ie = InsightEngine(engine: T.engine([]), goals: [], budgets: [], currency: "INR", month: T.date(2026, 3, 1))
        XCTAssertEqual(ie.all().map(\.id), ["more-data"])
    }

    func testBudgetAlertAt85Percent() {
        let e = T.engine([T.entry(870, 2026, 3, 2, .expense, "Entertainment")])
        let ie = InsightEngine(engine: e, goals: [], budgets: [BudgetInfo(category: "Entertainment", limit: 1000)], currency: "INR", month: T.date(2026, 3, 1))
        XCTAssertTrue(ie.all().contains { $0.id == "budget-Entertainment" })
    }

    func testHealthScoreNotEnoughInformation() {
        let r = HealthScore.compute(engine: T.engine([]), month: T.date(2026, 3, 1), goals: [], budgets: [], currency: "INR")
        XCTAssertNil(r.total)
        XCTAssertNil(r.band)
    }

    func testHealthScoreUsesOnlyAvailableComponents() {
        let e = T.engine([T.entry(100_000, 2026, 3, 1, .income, "Monthly salary"), T.entry(60_000, 2026, 3, 2, .expense, "Groceries")])
        let r = HealthScore.compute(engine: e, month: T.date(2026, 3, 1), goals: [], budgets: [], currency: "INR")
        XCTAssertEqual(r.total, 100)
        XCTAssertEqual(r.band, .healthy)
        XCTAssertEqual(r.components.filter { $0.score == nil }.count, 3)
    }

    func testHealthScoreActionRequiredWhenOverspending() {
        let e = T.engine([T.entry(50_000, 2026, 3, 1, .income, "Monthly salary"), T.entry(60_000, 2026, 3, 2, .expense, "Groceries")])
        let r = HealthScore.compute(engine: e, month: T.date(2026, 3, 1), goals: [], budgets: [], currency: "INR")
        XCTAssertEqual(r.band, .actionRequired)
    }

    func testAdvisorRefusesBorrowingToInvestAndNamesNoProducts() {
        let ie = InsightEngine(engine: T.engine([]), goals: [], budgets: [], currency: "INR", month: T.date(2026, 3, 1))
        let advisor = AdvisorEngine(insightEngine: ie)
        XCTAssertTrue(advisor.reply(to: "Should I borrow money to invest?").text.contains("do not recommend borrowing"))
        XCTAssertTrue(advisor.reply(to: "Should I start investing?").text.contains("not personal investment advice"))
    }

    func testAdvisorWithNoDataDoesNotInventNumbers() {
        let ie = InsightEngine(engine: T.engine([]), goals: [], budgets: [], currency: "INR", month: T.date(2026, 3, 1))
        let reply = AdvisorEngine(insightEngine: ie).reply(to: "How can I improve my financial situation?")
        XCTAssertTrue(reply.text.contains("do not have any records"))
    }

    func testFreedomPlanSaysNotEnoughInformationForSixMonthComparison() {
        let e = T.engine([T.entry(100, 2026, 3, 1, .income, "Monthly salary")])
        let ie = InsightEngine(engine: e, goals: [], budgets: [], currency: "INR", month: T.date(2026, 3, 1))
        let answers = FreedomPlan.build(engine: e, insights: ie, month: T.date(2026, 3, 1), currency: "INR")
        XCTAssertEqual(answers.count, 5)
        XCTAssertFalse(answers[4].supported)
    }

    func testBudgetSuggestionsUseHistory() {
        let e = T.engine([
            T.entry(3000, 2026, 1, 3, .expense, "Groceries"), T.entry(5000, 2026, 2, 3, .expense, "Groceries"),
            T.entry(2000, 2026, 1, 4, .expense, "Shopping"), T.entry(2000, 2026, 2, 4, .expense, "Shopping")
        ])
        let s = BudgetSuggester.suggestions(engine: e, asOf: T.date(2026, 3, 1))
        XCTAssertEqual(s.first { $0.category == "Groceries" }?.limit, 4000)
        XCTAssertEqual(s.first { $0.category == "Shopping" }?.limit, 1800)
    }

    func testMonthlyReviewHasThreeToFiveActions() {
        let e = T.engine([T.entry(100, 2026, 3, 1, .income, "Monthly salary")])
        let ie = InsightEngine(engine: e, goals: [], budgets: [], currency: "INR", month: T.date(2026, 3, 1))
        let review = ReviewBuilder.build(engine: e, insights: ie, month: T.date(2026, 3, 1), targetPercent: 20)
        XCTAssertTrue((3...5).contains(review.actions.count))
        XCTAssertEqual(review.nextMonthSavingsTarget, 20)
    }
}

final class SimulatorTests: XCTestCase {
    func testFutureValueMonthlyCompounding() throws {
        let p = try XCTUnwrap(Simulator.project(initial: 0, monthly: 10_000, annualReturnPercent: 8, years: 10))
        XCTAssertEqual(p.totalContributions, 1_200_000)
        XCTAssertEqual(p.futureValue.doubleValue, 1_829_460, accuracy: 100)
        XCTAssertEqual(p.growth, p.futureValue - p.totalContributions)
        XCTAssertEqual(p.yearly.count, 10)
    }

    func testZeroReturnIsSimpleSum() throws {
        let p = try XCTUnwrap(Simulator.project(initial: 1000, monthly: 1000, annualReturnPercent: 0, years: 2))
        XCTAssertEqual(p.futureValue, 25_000)
        XCTAssertEqual(p.growth, 0)
    }

    func testInvalidInputsReturnNil() {
        XCTAssertNil(Simulator.project(initial: 0, monthly: -1, annualReturnPercent: 8, years: 5))
        XCTAssertNil(Simulator.project(initial: 0, monthly: 1, annualReturnPercent: 8, years: 0))
        XCTAssertNil(Simulator.requiredMonthly(target: 0, initial: 0, annualReturnPercent: 8, years: 5))
    }

    func testRequiredMonthly() {
        XCTAssertEqual(Simulator.requiredMonthly(target: 1_200_000, initial: 0, annualReturnPercent: 0, years: 10), 10_000)
        let need = Simulator.requiredMonthly(target: 1_000_000, initial: 0, annualReturnPercent: 8, years: 5)
        let check = Simulator.project(initial: 0, monthly: need ?? 0, annualReturnPercent: 8, years: 5)
        XCTAssertGreaterThanOrEqual(check?.futureValue ?? 0, 1_000_000)
    }

    func testEmergencyFundCompletionMatchesExample() {
        XCTAssertEqual(Simulator.monthsToReach(target: 500_000, current: 200_000, monthly: 25_000, annualReturnPercent: 0), 12)
        XCTAssertEqual(Simulator.monthsToReach(target: 500_000, current: 500_000, monthly: 0, annualReturnPercent: 0), 0)
        XCTAssertNil(Simulator.monthsToReach(target: 500_000, current: 0, monthly: 0, annualReturnPercent: 0))
    }

    func testExpenseIncrease() {
        let r = Simulator.expenseIncrease(income: 100_000, spending: 60_000, percent: 15)
        XCTAssertEqual(r.newSpending, 69_000)
        XCTAssertEqual(r.newSavings, 31_000)
        XCTAssertEqual(r.savingsChange, -9_000)
        XCTAssertEqual(r.newSavingsRate, Decimal(string: "31.0"))
    }

    func testGoalInfoProgressAndRequiredMonthly() {
        let now = TestSupport.date(2026, 1, 1)
        let g = GoalInfo(id: UUID(), name: "Emergency", target: 500_000, current: 200_000,
                         targetDate: TestSupport.date(2027, 1, 1), monthly: 25_000, isEmergencyFund: true)
        XCTAssertEqual(g.progress, 0.4, accuracy: 0.0001)
        XCTAssertEqual(g.remaining, 300_000)
        XCTAssertEqual(g.monthsToComplete(), 12)
        XCTAssertEqual(g.requiredMonthly(now: now, calendar: TestSupport.calendar), 25_000)
    }
}
