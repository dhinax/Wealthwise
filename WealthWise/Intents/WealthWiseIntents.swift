import AppIntents
import Foundation

enum IntentExpenseCategory: String, AppEnum {
    case groceries, food, transportation, fuel, shopping, healthcare, education, housing, utilities
    case entertainment, travel, insurance, loanEMI, family, subscriptions, miscellaneous

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Expense Category")
    static let caseDisplayRepresentations: [IntentExpenseCategory: DisplayRepresentation] = [
        .groceries: "Groceries", .food: "Food and Restaurants", .transportation: "Transportation", .fuel: "Fuel",
        .shopping: "Shopping", .healthcare: "Healthcare", .education: "Education", .housing: "Rent / Housing",
        .utilities: "Utilities", .entertainment: "Entertainment", .travel: "Travel", .insurance: "Insurance",
        .loanEMI: "Loan EMI", .family: "Family Expenses", .subscriptions: "Subscriptions", .miscellaneous: "Miscellaneous"
    ]

    var categoryName: String {
        switch self {
        case .groceries: return ExpenseCategory.groceries.rawValue
        case .food: return ExpenseCategory.food.rawValue
        case .transportation: return ExpenseCategory.transportation.rawValue
        case .fuel: return ExpenseCategory.fuel.rawValue
        case .shopping: return ExpenseCategory.shopping.rawValue
        case .healthcare: return ExpenseCategory.healthcare.rawValue
        case .education: return ExpenseCategory.education.rawValue
        case .housing: return ExpenseCategory.housing.rawValue
        case .utilities: return ExpenseCategory.utilities.rawValue
        case .entertainment: return ExpenseCategory.entertainment.rawValue
        case .travel: return ExpenseCategory.travel.rawValue
        case .insurance: return ExpenseCategory.insurance.rawValue
        case .loanEMI: return ExpenseCategory.loanEMI.rawValue
        case .family: return ExpenseCategory.family.rawValue
        case .subscriptions: return ExpenseCategory.subscriptions.rawValue
        case .miscellaneous: return ExpenseCategory.miscellaneous.rawValue
        }
    }
}

enum IntentIncomeSource: String, AppEnum {
    case salary, bonus, freelance, rental, interest, dividends, other

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Income Source")
    static let caseDisplayRepresentations: [IntentIncomeSource: DisplayRepresentation] = [
        .salary: "Monthly salary", .bonus: "Bonus", .freelance: "Freelance income", .rental: "Rental income",
        .interest: "Interest", .dividends: "Dividends", .other: "Other income"
    ]

    var sourceName: String {
        switch self {
        case .salary: return IncomeSource.salary.rawValue
        case .bonus: return IncomeSource.bonus.rawValue
        case .freelance: return IncomeSource.freelance.rawValue
        case .rental: return IncomeSource.rental.rawValue
        case .interest: return IncomeSource.interest.rawValue
        case .dividends: return IncomeSource.dividends.rawValue
        case .other: return IncomeSource.other.rawValue
        }
    }
}

// All intents require the device to be unlocked, so financial details are never read out on a locked phone.

struct AddExpenseIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Expense"
    static let description = IntentDescription("Record an expense in WealthWise AI.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @Parameter(title: "Amount", requestValueDialog: "How much did you spend?")
    var amount: Double

    @Parameter(title: "Category", requestValueDialog: "Which category?")
    var category: IntentExpenseCategory

    @Parameter(title: "Note")
    var note: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Add an expense of \(\.$amount) for \(\.$category)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let value = FinanceCommands.decimal(from: amount) else { throw CommandError.invalidAmount }
        let currency = AppSettings.shared.currencyCode
        let shown = Money.format(value, currency: currency, fractionDigits: 2)
        try await requestConfirmation(result: .result(dialog: "Add \(shown) for \(category.categoryName)?"))
        let message = try FinanceCommands.live().addExpense(amount: value, category: category.categoryName, note: note)
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

struct RecordIncomeIntent: AppIntent {
    static let title: LocalizedStringResource = "Record Income"
    static let description = IntentDescription("Record income such as your salary in WealthWise AI.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @Parameter(title: "Amount", requestValueDialog: "How much income?")
    var amount: Double

    @Parameter(title: "Source", default: .salary)
    var source: IntentIncomeSource

    static var parameterSummary: some ParameterSummary {
        Summary("Record \(\.$source) income of \(\.$amount)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let value = FinanceCommands.decimal(from: amount) else { throw CommandError.invalidAmount }
        let shown = Money.format(value, currency: AppSettings.shared.currencyCode, fractionDigits: 2)
        try await requestConfirmation(result: .result(dialog: "Record \(shown) from \(source.sourceName)?"))
        let message = try FinanceCommands.live().recordIncome(amount: value, source: source.sourceName)
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

struct SpentTodayIntent: AppIntent {
    static let title: LocalizedStringResource = "How Much Did I Spend Today"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral: try FinanceCommands.live().spentToday()))
    }
}

struct MonthlyExpensesIntent: AppIntent {
    static let title: LocalizedStringResource = "Show Monthly Expenses"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral: try FinanceCommands.live().monthlyExpenses()))
    }
}

struct SavedThisMonthIntent: AppIntent {
    static let title: LocalizedStringResource = "How Much Have I Saved This Month"
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: IntentDialog(stringLiteral: try FinanceCommands.live().savedThisMonth()))
    }
}

struct OpenDashboardIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Financial Dashboard"
    static let openAppWhenRun = true
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRouter.shared.selectedTab = .home
        return .result()
    }
}

struct WealthWiseShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddExpenseIntent(),
                    phrases: ["Add an expense in \(.applicationName)",
                              "Add a \(\.$category) expense in \(.applicationName)"],
                    shortTitle: "Add Expense", systemImageName: "minus.circle")
        AppShortcut(intent: RecordIncomeIntent(),
                    phrases: ["Record my income in \(.applicationName)",
                              "Record my salary in \(.applicationName)"],
                    shortTitle: "Record Income", systemImageName: "plus.circle")
        AppShortcut(intent: SpentTodayIntent(),
                    phrases: ["How much did I spend today in \(.applicationName)"],
                    shortTitle: "Spent Today", systemImageName: "calendar")
        AppShortcut(intent: MonthlyExpensesIntent(),
                    phrases: ["Show my monthly expenses in \(.applicationName)"],
                    shortTitle: "Monthly Expenses", systemImageName: "chart.bar")
        AppShortcut(intent: SavedThisMonthIntent(),
                    phrases: ["How much have I saved this month in \(.applicationName)"],
                    shortTitle: "Saved This Month", systemImageName: "banknote")
        AppShortcut(intent: OpenDashboardIntent(),
                    phrases: ["Open my financial dashboard in \(.applicationName)"],
                    shortTitle: "Open Dashboard", systemImageName: "house")
    }
}
