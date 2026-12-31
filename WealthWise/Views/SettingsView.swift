import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var security: SecurityService
    @Environment(\.modelContext) private var context
    @Query private var transactions: [TransactionRecord]
    @Query private var goals: [Goal]
    @Query private var budgets: [Budget]

    @State private var notice: String?
    @State private var showBackupPassphrase = false
    @State private var showRestorePassphrase = false
    @State private var passphrase = ""
    @State private var backupURL: URL?
    @State private var csvURL: URL?
    @State private var showImporter = false
    @State private var importData: Data?
    @State private var replaceOnImport = false
    @State private var showDeleteConfirm = false
    @State private var deleteConfirmText = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Region") {
                    Picker("Currency", selection: $settings.currencyCode) {
                        ForEach(Money.supportedCurrencies, id: \.self) { Text($0).tag($0) }
                    }
                    Picker("Country (for public knowledge sources)", selection: $settings.countryCode) {
                        ForEach(AppSettings.countries, id: \.code) { Text($0.name).tag($0.code) }
                    }
                    Text("Changing currency only changes how amounts are shown. Existing amounts are not converted, because no verified exchange rate is used.")
                        .font(.caption).foregroundStyle(.secondary)
                    TextField("Optional extra https feed address", text: $settings.customFeedURL)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                }

                Section("Security") {
                    Toggle("Require Face ID / Touch ID", isOn: Binding(
                        get: { settings.lockEnabled },
                        set: { on in Task { notice = await toggleLock(on) } }))
                    if settings.lockEnabled {
                        Picker("Auto-lock", selection: $settings.autoLockSeconds) {
                            Text("Immediately").tag(0)
                            Text("After 1 minute").tag(60)
                            Text("After 5 minutes").tag(300)
                        }
                    }
                    if !security.deviceCanAuthenticate {
                        Text("This iPhone has no passcode or biometrics set up, so the app lock cannot be enforced.").font(.caption).foregroundStyle(.orange)
                    }
                    Text("Data stays on this iPhone, protected by iOS Data Protection. The app hides its contents in the app switcher.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Section("Notifications") {
                    Toggle("Daily expense reminder", isOn: notificationBinding(\.notifyDaily))
                    Toggle("Weekly summary", isOn: notificationBinding(\.notifyWeekly))
                    Toggle("Monthly summary ready", isOn: notificationBinding(\.notifyMonthly))
                    Toggle("Goal progress", isOn: notificationBinding(\.notifyGoals))
                    Toggle("Budget alerts", isOn: notificationBinding(\.notifyBudget))
                    Text("Notifications never include amounts or balances.").font(.caption).foregroundStyle(.secondary)
                }

                Section("Savings target") {
                    Stepper("Target savings rate: \(settings.savingsTargetPercent)%", value: $settings.savingsTargetPercent, in: 5...80, step: 5)
                }

                Section("Your data") {
                    Button("Export transactions (CSV)") { exportCSV() }
                    if let csvURL { ShareLink(item: csvURL) { Label("Share CSV", systemImage: "square.and.arrow.up") } }
                    Button("Create encrypted backup") { passphrase = ""; showBackupPassphrase = true }
                    if let backupURL { ShareLink(item: backupURL) { Label("Share backup file", systemImage: "square.and.arrow.up") } }
                    Button("Restore from encrypted backup") { showImporter = true }
                    Button("Delete all data", role: .destructive) { deleteConfirmText = ""; showDeleteConfirm = true }
                    Text("\(transactions.count) transactions, \(goals.count) goals, \(budgets.count) budgets stored locally.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                Section("About") {
                    Text("WealthWise AI gives educational guidance based on your own records. It is not a licensed financial adviser, never moves money, never connects to banks, and never sends your financial data anywhere. Siri integration uses Apple's App Intents; Siri's own knowledge is not accessed.")
                        .font(.caption).foregroundStyle(.secondary)
                }

                if let notice { Section { Text(notice).font(.footnote) } }
            }
            .navigationTitle("Settings")
            .alert("Backup passphrase", isPresented: $showBackupPassphrase) {
                SecureField("At least 8 characters", text: $passphrase)
                Button("Create") { createBackup() }
                Button("Cancel", role: .cancel) { }
            } message: { Text("You need this passphrase to restore. It cannot be recovered.") }
            .alert("Backup passphrase", isPresented: $showRestorePassphrase) {
                SecureField("Passphrase", text: $passphrase)
                Button("Merge into existing data") { restore(replace: false) }
                Button("Replace existing data", role: .destructive) { restore(replace: true) }
                Button("Cancel", role: .cancel) { importData = nil }
            }
            .alert("Delete all data?", isPresented: $showDeleteConfirm) {
                TextField("Type DELETE to confirm", text: $deleteConfirmText)
                Button("Delete everything", role: .destructive) { deleteAll() }
                Button("Cancel", role: .cancel) { }
            } message: { Text("This permanently removes every transaction, goal, budget and cached article from this iPhone.") }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.data]) { result in
                if case .success(let url) = result {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    importData = try? Data(contentsOf: url)
                    passphrase = ""
                    showRestorePassphrase = importData != nil
                    if importData == nil { notice = "Could not read that file." }
                }
            }
        }
    }

    private func notificationBinding(_ key: ReferenceWritableKeyPath<AppSettings, Bool>) -> Binding<Bool> {
        Binding(get: { settings[keyPath: key] }, set: { on in
            settings[keyPath: key] = on
            Task {
                if on {
                    let granted = await NotificationService.shared.requestPermission()
                    if !granted {
                        settings[keyPath: key] = false
                        notice = "Notifications are turned off for this app. Enable them in iOS Settings > Notifications."
                        return
                    }
                }
                await NotificationService.shared.applySettings(settings)
            }
        })
    }

    private func toggleLock(_ on: Bool) async -> String? {
        if on { return await security.enableLock() ? nil : "Could not turn on the lock. Set a device passcode first." }
        return await security.disableLock() ? nil : "Authentication is required to turn the lock off."
    }

    private func exportCSV() {
        do {
            let rows = try BackupService.makePayload(context: context).transactions
            csvURL = try ExportService.writeTemp(Data(ExportService.csv(rows).utf8), fileName: "WealthWise-transactions.csv")
            notice = "CSV created. The file is not encrypted; share it carefully."
        } catch { notice = "Could not create the CSV file." }
    }

    private func createBackup() {
        do {
            let payload = try BackupService.makePayload(context: context)
            let data = try BackupService.encrypt(payload, passphrase: passphrase)
            backupURL = try ExportService.writeTemp(data, fileName: "WealthWise-backup.wwbackup")
            notice = "Encrypted backup created."
        } catch let e as BackupError { notice = e.errorDescription
        } catch { notice = "Could not create the backup." }
        passphrase = ""
    }

    private func restore(replace: Bool) {
        guard let data = importData else { return }
        do {
            let payload = try BackupService.decrypt(data, passphrase: passphrase)
            let added = try BackupService.restore(payload, into: context, replace: replace)
            notice = "Restored. \(added) item(s) added."
        } catch let e as BackupError { notice = e.errorDescription
        } catch { notice = "Could not restore the backup." }
        passphrase = ""
        importData = nil
    }

    private func deleteAll() {
        guard deleteConfirmText == "DELETE" else { notice = "Nothing was deleted. Type DELETE exactly to confirm."; return }
        do {
            try DataManager.deleteEverything(context: context, settings: settings)
            csvURL = nil; backupURL = nil
            notice = "All data deleted."
        } catch { notice = "Could not delete the data." }
    }
}
