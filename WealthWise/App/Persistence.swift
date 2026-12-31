import Foundation
import SwiftData
import os

/// Never log amounts, descriptions or other financial values. Only static messages.
enum Log {
    static let persistence = Logger(subsystem: "com.selvin.wealthwise", category: "persistence")
    static let security = Logger(subsystem: "com.selvin.wealthwise", category: "security")
    static let knowledge = Logger(subsystem: "com.selvin.wealthwise", category: "knowledge")
    static let notifications = Logger(subsystem: "com.selvin.wealthwise", category: "notifications")
}

enum Persistence {
    static let schema = Schema([TransactionRecord.self, Goal.self, Budget.self, CustomCategory.self, KnowledgeItem.self])

    /// True when the on-disk store could not be opened and an in-memory store is used instead.
    static var usingFallbackStore = false

    static let shared: ModelContainer = {
        if ProcessInfo.processInfo.arguments.contains("-UITesting") { return makeInMemory() }
        applyFileProtection()
        do {
            return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema))
        } catch {
            Log.persistence.error("Could not open the persistent store. Falling back to in-memory store.")
            usingFallbackStore = true
            return makeInMemory()
        }
    }()

    static func makeInMemory() -> ModelContainer {
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        // An in-memory container only fails on programmer error (invalid schema).
        return try! ModelContainer(for: schema, configurations: config)
    }

    /// Files are encrypted by iOS Data Protection. `completeUnlessOpen` keeps the database readable/writable
    /// while the app has it open (e.g. a brief background write) but unreadable when the device is locked.
    private static func applyFileProtection() {
        let fm = FileManager.default
        guard let dir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try? fm.setAttributes([.protectionKey: FileProtectionType.completeUnlessOpen], ofItemAtPath: dir.path)
    }
}
