import Foundation
import SwiftData
import CryptoKit
import CommonCrypto
import Security

struct TxDTO: Codable, Equatable {
    var id: UUID
    var amount: String
    var date: Date
    var kind: String
    var category: String
    var title: String
    var paymentMethod: String
    var isRecurring: Bool
    var notes: String
}

struct GoalDTO: Codable, Equatable {
    var id: UUID
    var name: String
    var target: String
    var current: String
    var targetDate: Date?
    var monthly: String
    var isEmergencyFund: Bool
}

struct BudgetDTO: Codable, Equatable {
    var category: String
    var limit: String
}

struct CategoryDTO: Codable, Equatable {
    var name: String
    var kind: String
}

struct BackupPayload: Codable, Equatable {
    var version: Int = 1
    var createdAt: Date
    var transactions: [TxDTO]
    var goals: [GoalDTO]
    var budgets: [BudgetDTO]
    var customCategories: [CategoryDTO]
}

enum BackupError: LocalizedError {
    case wrongPassphraseOrCorrupted
    case notABackup
    case unsupportedVersion
    case weakPassphrase

    var errorDescription: String? {
        switch self {
        case .wrongPassphraseOrCorrupted: return "The passphrase is wrong or the file is damaged."
        case .notABackup: return "This file is not a WealthWise backup."
        case .unsupportedVersion: return "This backup was made by a newer version of the app."
        case .weakPassphrase: return "Use a passphrase of at least 8 characters."
        }
    }
}

/// Encrypted local backup. Format: "WWB1" + 16-byte salt + AES-256-GCM sealed box.
/// Key = PBKDF2-HMAC-SHA256(passphrase, salt, 200,000 iterations). Amounts are stored as strings to stay exact.
enum BackupService {
    private static let magic = Data("WWB1".utf8)
    private static let iterations: UInt32 = 200_000

    static func makePayload(context: ModelContext, now: Date = Date()) throws -> BackupPayload {
        let tx = try context.fetch(FetchDescriptor<TransactionRecord>(sortBy: [SortDescriptor(\.date)]))
        let goals = try context.fetch(FetchDescriptor<Goal>())
        let budgets = try context.fetch(FetchDescriptor<Budget>())
        let cats = try context.fetch(FetchDescriptor<CustomCategory>())
        return BackupPayload(
            createdAt: now,
            transactions: tx.map { TxDTO(id: $0.id, amount: "\($0.amount)", date: $0.date, kind: $0.kindRaw, category: $0.category, title: $0.title, paymentMethod: $0.paymentMethod, isRecurring: $0.isRecurring, notes: $0.notes) },
            goals: goals.map { GoalDTO(id: $0.id, name: $0.name, target: "\($0.targetAmount)", current: "\($0.currentAmount)", targetDate: $0.targetDate, monthly: "\($0.monthlyContribution)", isEmergencyFund: $0.isEmergencyFund) },
            budgets: budgets.map { BudgetDTO(category: $0.category, limit: "\($0.monthlyLimit)") },
            customCategories: cats.map { CategoryDTO(name: $0.name, kind: $0.kindRaw) })
    }

    static func encrypt(_ payload: BackupPayload, passphrase: String) throws -> Data {
        guard passphrase.count >= 8 else { throw BackupError.weakPassphrase }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        let json = try encoder.encode(payload)
        var salt = Data(count: 16)
        let status = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        guard status == errSecSuccess else { throw BackupError.wrongPassphraseOrCorrupted }
        let key = try deriveKey(passphrase: passphrase, salt: salt)
        let sealed = try AES.GCM.seal(json, using: key)
        guard let combined = sealed.combined else { throw BackupError.wrongPassphraseOrCorrupted }
        return magic + salt + combined
    }

    static func decrypt(_ data: Data, passphrase: String) throws -> BackupPayload {
        guard data.count > magic.count + 16 + 28, data.prefix(magic.count) == magic else { throw BackupError.notABackup }
        let salt = data.subdata(in: magic.count..<(magic.count + 16))
        let body = data.suffix(from: magic.count + 16)
        let key = try deriveKey(passphrase: passphrase, salt: salt)
        let json: Data
        do {
            json = try AES.GCM.open(AES.GCM.SealedBox(combined: body), using: key)
        } catch {
            throw BackupError.wrongPassphraseOrCorrupted
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        let payload: BackupPayload
        do { payload = try decoder.decode(BackupPayload.self, from: json) } catch { throw BackupError.wrongPassphraseOrCorrupted }
        guard payload.version <= 1 else { throw BackupError.unsupportedVersion }
        return payload
    }

    /// Imports a payload. `replace` wipes existing data first; otherwise records with an existing id are skipped. Returns records added.
    @discardableResult
    static func restore(_ payload: BackupPayload, into context: ModelContext, replace: Bool) throws -> Int {
        if replace { try DataManager.deleteAllRecords(context: context) }
        let existingTx = Set(try context.fetch(FetchDescriptor<TransactionRecord>()).map(\.id))
        let existingGoals = Set(try context.fetch(FetchDescriptor<Goal>()).map(\.id))
        let existingBudgets = Set(try context.fetch(FetchDescriptor<Budget>()).map(\.category))
        let existingCats = Set(try context.fetch(FetchDescriptor<CustomCategory>()).map(\.name))
        var added = 0
        for t in payload.transactions where !existingTx.contains(t.id) {
            guard let amount = Decimal(string: t.amount, locale: Locale(identifier: "en_US_POSIX")) else { continue }
            context.insert(TransactionRecord(id: t.id, amount: amount, date: t.date, kind: EntryKind(rawValue: t.kind) ?? .expense,
                                             category: t.category, title: t.title, paymentMethod: t.paymentMethod,
                                             isRecurring: t.isRecurring, notes: t.notes))
            added += 1
        }
        for g in payload.goals where !existingGoals.contains(g.id) {
            let posix = Locale(identifier: "en_US_POSIX")
            guard let target = Decimal(string: g.target, locale: posix), let current = Decimal(string: g.current, locale: posix),
                  let monthly = Decimal(string: g.monthly, locale: posix) else { continue }
            context.insert(Goal(id: g.id, name: g.name, targetAmount: target, currentAmount: current, targetDate: g.targetDate,
                                monthlyContribution: monthly, isEmergencyFund: g.isEmergencyFund))
            added += 1
        }
        for b in payload.budgets where !existingBudgets.contains(b.category) {
            guard let limit = Decimal(string: b.limit, locale: Locale(identifier: "en_US_POSIX")) else { continue }
            context.insert(Budget(category: b.category, monthlyLimit: limit))
            added += 1
        }
        for c in payload.customCategories where !existingCats.contains(c.name) {
            context.insert(CustomCategory(name: c.name, kind: EntryKind(rawValue: c.kind) ?? .expense))
            added += 1
        }
        try context.save()
        return added
    }

    private static func deriveKey(passphrase: String, salt: Data) throws -> SymmetricKey {
        let password = Array(passphrase.utf8).map { Int8(bitPattern: $0) }
        var derived = [UInt8](repeating: 0, count: 32)
        let saltBytes = [UInt8](salt)
        let status = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), password, password.count,
                                          saltBytes, saltBytes.count,
                                          CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), iterations,
                                          &derived, derived.count)
        guard status == kCCSuccess else { throw BackupError.wrongPassphraseOrCorrupted }
        return SymmetricKey(data: derived)
    }
}
