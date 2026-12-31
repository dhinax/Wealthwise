import XCTest

final class WealthWiseUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        // "-UITesting" disables the biometric lock and uses an in-memory store so real data is never touched.
        app.launchArguments = ["-UITesting"]
        app.launch()
        return app
    }

    func testAllSixTabsExist() {
        let app = launch()
        for name in ["Home", "Expenses", "Insights", "Advisor", "Goals", "Settings"] {
            XCTAssertTrue(app.tabBars.buttons[name].waitForExistence(timeout: 5), "Missing tab \(name)")
        }
    }

    func testAddExpenseAppearsInList() {
        let app = launch()
        app.tabBars.buttons["Expenses"].tap()
        app.buttons["addMenu"].tap()
        app.buttons["Add manually"].tap()
        let amount = app.textFields["amountField"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.tap()
        amount.typeText("450")
        app.buttons["saveTransaction"].tap()
        XCTAssertTrue(app.staticTexts["Groceries"].waitForExistence(timeout: 5))
    }

    func testQuickEntryRequiresConfirmation() {
        let app = launch()
        app.tabBars.buttons["Expenses"].tap()
        app.buttons["addMenu"].tap()
        app.buttons["Quick entry / voice"].tap()
        let field = app.textFields["quickEntryField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("Spent 450 on dinner")
        app.buttons["Interpret"].tap()
        XCTAssertTrue(app.buttons["confirmQuick"].waitForExistence(timeout: 5))
    }

    func testAdvisorAnswersWithoutData() {
        let app = launch()
        app.tabBars.buttons["Advisor"].tap()
        let field = app.textFields["advisorField"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("How can I improve my financial situation?\n")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS 'do not have any records'")).firstMatch.waitForExistence(timeout: 5))
    }
}
