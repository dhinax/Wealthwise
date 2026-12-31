import Foundation
import LocalAuthentication

protocol Authenticating {
    /// False when the device has neither biometrics nor a passcode.
    var canAuthenticate: Bool { get }
    func authenticate(reason: String) async -> Bool
}

struct LocalAuthenticator: Authenticating {
    var canAuthenticate: Bool {
        var error: NSError?
        return LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
    }

    /// Face ID / Touch ID with device passcode fallback, so you can never be locked out of your own data.
    func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            Log.security.info("Authentication was not completed.")
            return false
        }
    }
}

@MainActor
final class SecurityService: ObservableObject {
    @Published private(set) var isLocked: Bool
    /// True while the app is inactive (app switcher, notification shade) so financial values are hidden.
    @Published private(set) var showPrivacyShield = false
    @Published private(set) var lastAuthFailed = false

    private let settings: AppSettings
    private let authenticator: Authenticating
    private var backgroundedAt: Date?

    init(settings: AppSettings = .shared, authenticator: Authenticating = LocalAuthenticator()) {
        self.settings = settings
        self.authenticator = authenticator
        self.isLocked = settings.lockEnabled && authenticator.canAuthenticate
    }

    var deviceCanAuthenticate: Bool { authenticator.canAuthenticate }

    func unlock() async {
        guard isLocked else { return }
        guard authenticator.canAuthenticate else { isLocked = false; return }
        let ok = await authenticator.authenticate(reason: "Unlock your financial data")
        lastAuthFailed = !ok
        if ok { isLocked = false }
    }

    /// Turning the lock on requires one successful authentication so you know it works.
    func enableLock() async -> Bool {
        guard authenticator.canAuthenticate else { return false }
        let ok = await authenticator.authenticate(reason: "Turn on app lock")
        if ok { settings.lockEnabled = true }
        return ok
    }

    func disableLock() async -> Bool {
        let ok = await authenticator.authenticate(reason: "Turn off app lock")
        if ok { settings.lockEnabled = false; isLocked = false }
        return ok
    }

    func appBecameInactive() { showPrivacyShield = true }

    func appEnteredBackground(now: Date = Date()) {
        showPrivacyShield = true
        backgroundedAt = now
        if settings.lockEnabled && settings.autoLockSeconds == 0 { isLocked = true }
    }

    func appBecameActive(now: Date = Date()) {
        showPrivacyShield = false
        if settings.lockEnabled, let t = backgroundedAt, now.timeIntervalSince(t) >= Double(settings.autoLockSeconds) {
            isLocked = true
        }
        backgroundedAt = nil
    }
}
