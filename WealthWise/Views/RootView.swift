import SwiftUI
import SwiftData

struct RootView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var security: SecurityService
    @EnvironmentObject private var router: AppRouter
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var context

    @Query private var transactions: [TransactionRecord]
    @Query private var budgets: [Budget]
    @Query private var goals: [Goal]

    var body: some View {
        ZStack {
            TabView(selection: $router.selectedTab) {
                DashboardView()
                    .tabItem { Label("Home", systemImage: "house.fill") }
                    .tag(AppTab.home)
                ExpensesView()
                    .tabItem { Label("Expenses", systemImage: "list.bullet.rectangle") }
                    .tag(AppTab.expenses)
                InsightsView()
                    .tabItem { Label("Insights", systemImage: "chart.pie.fill") }
                    .tag(AppTab.insights)
                AdvisorView()
                    .tabItem { Label("Advisor", systemImage: "brain.head.profile") }
                    .tag(AppTab.advisor)
                GoalsView()
                    .tabItem { Label("Goals", systemImage: "target") }
                    .tag(AppTab.goals)
                SettingsView()
                    .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                    .tag(AppTab.settings)
            }
            .accessibilityIdentifier("mainTabs")

            if Persistence.usingFallbackStore {
                VStack {
                    Text("Your data store could not be opened. Changes will not be saved. Restart the app.")
                        .font(.footnote.bold()).padding(8).frame(maxWidth: .infinity)
                        .background(.red.opacity(0.9)).foregroundStyle(.white)
                    Spacer()
                }
            }

            if security.showPrivacyShield || security.isLocked {
                LockView()
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: security.isLocked)
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .inactive: security.appBecameInactive()
            case .background: security.appEnteredBackground()
            case .active:
                security.appBecameActive()
                Task { await refreshNotifications() }
            @unknown default: break
            }
        }
        .task {
            if security.isLocked { await security.unlock() }
        }
    }

    private func refreshNotifications() async {
        guard !security.isLocked else { return }
        let engine = FinanceEngine(entries: transactions.map(\.entry))
        await NotificationService.shared.applySettings(settings)
        await NotificationService.shared.refreshDynamic(engine: engine, budgets: budgets.map(\.info), goals: goals.map(\.info), settings: settings)
    }
}

/// Covers the whole app while locked or inactive so no financial values are visible.
struct LockView: View {
    @EnvironmentObject private var security: SecurityService

    var body: some View {
        ZStack {
            Rectangle().fill(.background).ignoresSafeArea()
            VStack(spacing: 20) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(.tint)
                Text("WealthWise AI").font(.title.bold())
                if security.isLocked {
                    Text("Locked to protect your financial data.").foregroundStyle(.secondary)
                    Button {
                        Task { await security.unlock() }
                    } label: {
                        Label("Unlock", systemImage: "faceid").frame(maxWidth: 220)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .accessibilityIdentifier("unlockButton")
                    if security.lastAuthFailed {
                        Text("Authentication did not complete. Try again.").font(.footnote).foregroundStyle(.red)
                    }
                }
            }
            .padding()
        }
    }
}
