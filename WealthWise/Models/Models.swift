import Foundation
import SwiftData

@Model
final class TransactionRecord {
    @Attribute(.unique) var id: UUID
    var amount: Decimal
    var date: Date
    var kindRaw: String
    var category: String
    var title: String
    var paymentMethod: String
    var isRecurring: Bool
    var notes: String

    init(id: UUID = UUID(), amount: Decimal, date: Date = Date(), kind: EntryKind, category: String,
         title: String = "", paymentMethod: String = PaymentMethod.other.rawValue,
         isRecurring: Bool = false, notes: String = "") {
        self.id = id
        self.amount = amount
        self.date = date
        self.kindRaw = kind.rawValue
        self.category = category
        self.title = title
        self.paymentMethod = paymentMethod
        self.isRecurring = isRecurring
        self.notes = notes
    }

    var kind: EntryKind {
        get { EntryKind(rawValue: kindRaw) ?? .expense }
        set { kindRaw = newValue.rawValue }
    }

    var entry: Entry {
        Entry(id: id, amount: amount, date: date, kind: kind, category: category, title: title, isRecurring: isRecurring)
    }
}

@Model
final class Goal {
    @Attribute(.unique) var id: UUID
    var name: String
    var targetAmount: Decimal
    var currentAmount: Decimal
    var targetDate: Date?
    var monthlyContribution: Decimal
    var isEmergencyFund: Bool
    var createdAt: Date

    init(id: UUID = UUID(), name: String, targetAmount: Decimal, currentAmount: Decimal = 0,
         targetDate: Date? = nil, monthlyContribution: Decimal = 0, isEmergencyFund: Bool = false) {
        self.id = id
        self.name = name
        self.targetAmount = targetAmount
        self.currentAmount = currentAmount
        self.targetDate = targetDate
        self.monthlyContribution = monthlyContribution
        self.isEmergencyFund = isEmergencyFund
        self.createdAt = Date()
    }

    var info: GoalInfo {
        GoalInfo(id: id, name: name, target: targetAmount, current: currentAmount, targetDate: targetDate,
                 monthly: monthlyContribution, isEmergencyFund: isEmergencyFund)
    }
}

@Model
final class Budget {
    @Attribute(.unique) var category: String
    var monthlyLimit: Decimal

    init(category: String, monthlyLimit: Decimal) {
        self.category = category
        self.monthlyLimit = monthlyLimit
    }

    var info: BudgetInfo { BudgetInfo(category: category, limit: monthlyLimit) }
}

@Model
final class CustomCategory {
    @Attribute(.unique) var name: String
    var kindRaw: String

    init(name: String, kind: EntryKind) {
        self.name = name
        self.kindRaw = kind.rawValue
    }

    var kind: EntryKind { EntryKind(rawValue: kindRaw) ?? .expense }
}

/// Locally cached public financial-education item (from an RSS/Atom feed).
@Model
final class KnowledgeItem {
    @Attribute(.unique) var link: String
    var title: String
    var summary: String
    var sourceName: String
    var publishedDate: Date?
    var fetchedDate: Date

    init(link: String, title: String, summary: String, sourceName: String, publishedDate: Date?, fetchedDate: Date) {
        self.link = link
        self.title = title
        self.summary = summary
        self.sourceName = sourceName
        self.publishedDate = publishedDate
        self.fetchedDate = fetchedDate
    }
}
