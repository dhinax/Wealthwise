import Foundation

enum EntryKind: String, Codable, CaseIterable, Identifiable {
    case expense, income
    var id: String { rawValue }
    var title: String { self == .expense ? "Expense" : "Income" }
}

enum ExpenseCategory: String, CaseIterable, Identifiable {
    case groceries = "Groceries"
    case food = "Food and Restaurants"
    case transportation = "Transportation"
    case fuel = "Fuel"
    case shopping = "Shopping"
    case healthcare = "Healthcare"
    case education = "Education"
    case housing = "Rent / Housing"
    case utilities = "Utilities"
    case entertainment = "Entertainment"
    case travel = "Travel"
    case insurance = "Insurance"
    case investments = "Investments"
    case loanEMI = "Loan EMI"
    case family = "Family Expenses"
    case subscriptions = "Subscriptions"
    case miscellaneous = "Miscellaneous"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .groceries: return "cart"
        case .food: return "fork.knife"
        case .transportation: return "bus"
        case .fuel: return "fuelpump"
        case .shopping: return "bag"
        case .healthcare: return "cross.case"
        case .education: return "book"
        case .housing: return "house"
        case .utilities: return "bolt"
        case .entertainment: return "film"
        case .travel: return "airplane"
        case .insurance: return "shield"
        case .investments: return "chart.line.uptrend.xyaxis"
        case .loanEMI: return "creditcard"
        case .family: return "person.2"
        case .subscriptions: return "repeat"
        case .miscellaneous: return "ellipsis.circle"
        }
    }

    /// Categories that are usually optional ("wants"). Used for savings-opportunity estimates.
    var isDiscretionary: Bool {
        switch self {
        case .food, .shopping, .entertainment, .travel, .subscriptions, .miscellaneous: return true
        default: return false
        }
    }
}

enum IncomeSource: String, CaseIterable, Identifiable {
    case salary = "Monthly salary"
    case bonus = "Bonus"
    case freelance = "Freelance income"
    case rental = "Rental income"
    case interest = "Interest"
    case dividends = "Dividends"
    case other = "Other income"

    var id: String { rawValue }
    var isRecurringByDefault: Bool { self == .salary || self == .rental }
}

enum PaymentMethod: String, CaseIterable, Identifiable {
    case cash = "Cash"
    case upi = "UPI"
    case debitCard = "Debit card"
    case creditCard = "Credit card"
    case bankTransfer = "Bank transfer"
    case other = "Other"
    var id: String { rawValue }
}

enum CategoryCatalog {
    static let investments = ExpenseCategory.investments.rawValue
    static let loanEMI = ExpenseCategory.loanEMI.rawValue
    static let miscellaneous = ExpenseCategory.miscellaneous.rawValue
    static let otherIncome = IncomeSource.other.rawValue

    static var expenseNames: [String] { ExpenseCategory.allCases.map(\.rawValue) }
    static var incomeNames: [String] { IncomeSource.allCases.map(\.rawValue) }

    static func isDiscretionary(_ name: String) -> Bool {
        ExpenseCategory(rawValue: name)?.isDiscretionary ?? false
    }

    static func symbol(for name: String) -> String {
        if let c = ExpenseCategory(rawValue: name) { return c.symbol }
        if IncomeSource(rawValue: name) != nil { return "arrow.down.circle" }
        return "tag"
    }
}

/// Keyword-based category inference used by quick entry, smart search and receipt scanning.
enum CategoryKeywords {
    private static let expenseKeywords: [(String, [String])] = [
        (ExpenseCategory.groceries.rawValue, ["grocery", "groceries", "vegetable", "fruit", "milk", "supermarket", "bigbasket", "dmart", "blinkit", "zepto"]),
        (ExpenseCategory.food.rawValue, ["dinner", "lunch", "breakfast", "restaurant", "cafe", "coffee", "pizza", "burger", "swiggy", "zomato", "snack", "food", "biryani", "tea", "meal", "dining", "takeaway"]),
        (ExpenseCategory.fuel.rawValue, ["petrol", "diesel", "fuel", "cng"]),
        (ExpenseCategory.transportation.rawValue, ["uber", "ola", "taxi", "cab", "bus", "metro", "train", "auto", "rickshaw", "parking", "toll", "transport", "transportation"]),
        (ExpenseCategory.healthcare.rawValue, ["doctor", "medicine", "pharmacy", "hospital", "clinic", "dental", "medical", "health", "healthcare"]),
        (ExpenseCategory.education.rawValue, ["school", "tuition", "course", "books", "book", "fees", "college", "education"]),
        (ExpenseCategory.housing.rawValue, ["rent", "maintenance", "housing", "mortgage"]),
        (ExpenseCategory.utilities.rawValue, ["electricity", "water", "internet", "wifi", "broadband", "recharge", "utility", "utilities", "bill"]),
        (ExpenseCategory.subscriptions.rawValue, ["netflix", "spotify", "prime", "subscription", "hotstar", "icloud", "youtube"]),
        (ExpenseCategory.entertainment.rawValue, ["movie", "cinema", "concert", "game", "gaming", "entertainment"]),
        (ExpenseCategory.travel.rawValue, ["flight", "hotel", "trip", "vacation", "holiday", "airbnb", "travel"]),
        (ExpenseCategory.insurance.rawValue, ["insurance", "premium"]),
        (ExpenseCategory.investments.rawValue, ["sip", "mutualfund", "stocks", "invest", "investment", "investments"]),
        (ExpenseCategory.loanEMI.rawValue, ["emi", "loan"]),
        (ExpenseCategory.family.rawValue, ["family", "parents", "kids", "gift", "gifts"]),
        (ExpenseCategory.shopping.rawValue, ["shopping", "clothes", "shirt", "shoes", "amazon", "flipkart", "mall", "shop"])
    ]

    private static let incomeKeywords: [(String, [String])] = [
        (IncomeSource.salary.rawValue, ["salary", "paycheck", "wage", "wages", "payroll"]),
        (IncomeSource.bonus.rawValue, ["bonus", "incentive"]),
        (IncomeSource.freelance.rawValue, ["freelance", "client", "consulting", "gig"]),
        (IncomeSource.rental.rawValue, ["rental", "tenant"]),
        (IncomeSource.interest.rawValue, ["interest"]),
        (IncomeSource.dividends.rawValue, ["dividend", "dividends"])
    ]

    static let incomeSignalWords: Set<String> = ["salary", "paycheck", "wage", "wages", "payroll", "bonus", "incentive", "freelance", "dividend", "dividends", "interest", "received", "earned", "income", "credited", "rental", "tenant", "payout"]

    static func words(in text: String) -> Set<String> {
        var result = Set<String>()
        let parts = text.lowercased().components(separatedBy: CharacterSet.letters.inverted).filter { !$0.isEmpty }
        for p in parts {
            result.insert(p)
            if p.hasSuffix("s"), p.count > 3 { result.insert(String(p.dropLast())) }
        }
        let joined = parts.joined()
        if joined.contains("mutualfund") { result.insert("mutualfund") }
        return result
    }

    /// Returns a category only when a keyword matched; nil otherwise.
    static func match(_ text: String, kind: EntryKind) -> String? {
        let w = words(in: text)
        let table = kind == .expense ? expenseKeywords : incomeKeywords
        for (category, keys) in table where keys.contains(where: { w.contains($0) }) {
            return category
        }
        return nil
    }
}
