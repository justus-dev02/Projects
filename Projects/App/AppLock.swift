import Foundation
import LocalAuthentication
import Observation
import ProjectsCore
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// Asks the system to confirm that the device owner is present (Face ID, Touch ID or the passcode).
protocol DeviceAuthenticating {
    /// `false` when the device has no passcode or password.
    var isAvailable: Bool { get }
    func authenticate(reason: String) async -> Bool
}

struct SystemAuthenticator: DeviceAuthenticating {
    var isAvailable: Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: nil)
    }

    func authenticate(reason: String) async -> Bool {
        (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }
}

/// The optional app lock (Settings › Privacy).
///
/// It locks at launch, when the app goes to the background (iOS) and when the display sleeps or
/// the user is switched (macOS). On iOS it also covers the app while it is inactive, so the app
/// switcher shows no tasks. The lock protects the app's windows; widgets, notifications, Siri and
/// Spotlight keep working, which the settings say.
@Observable
final class AppLock {
    static let storageKey = "appLockEnabled"

    private(set) var isEnabled: Bool
    private(set) var isLocked: Bool
    /// Whether the content is hidden only because the app is inactive.
    private(set) var isObscured = false
    private(set) var isAuthenticating = false

    /// Whether the lock screen covers the app.
    var coversContent: Bool { isLocked || isObscured }

    /// Called synchronously on every change of ``coversContent``: iOS takes the picture for the
    /// app switcher right after the notification, before SwiftUI would update.
    @ObservationIgnored var onCoverChange: ((Bool) -> Void)?

    /// The system prompt appears by itself once per lock; afterwards only through the button.
    @ObservationIgnored private var hasPrompted = false
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private let authenticator: any DeviceAuthenticating
    @ObservationIgnored private let defaults: UserDefaults

    init(authenticator: any DeviceAuthenticating = SystemAuthenticator(), defaults: UserDefaults = .standard) {
        self.authenticator = authenticator
        self.defaults = defaults
        let enabled = defaults.bool(forKey: Self.storageKey)
        isEnabled = enabled
        isLocked = enabled
    }

    // MARK: Events

    func willResignActive() {
        // The Face ID prompt makes the app inactive too.
        guard isEnabled, !isAuthenticating else { return }
        change { isObscured = true }
    }

    func lock() {
        guard isEnabled else { return }
        hasPrompted = false
        change { isLocked = true }
    }

    func didBecomeActive() async {
        change { isObscured = false }
        guard isLocked, !hasPrompted else { return }
        await unlock()
    }

    // MARK: Actions

    func unlock() async {
        guard isLocked, !isAuthenticating else { return }
        hasPrompted = true
        // Without a passcode nobody could unlock the app again. Removing it required the passcode.
        guard authenticator.isAvailable else {
            change { isLocked = false }
            return
        }
        if await authenticate(reason: String(localized: "Unlock Projects", comment: "Reason in the Face ID or Touch ID prompt")) {
            change { isLocked = false }
        }
    }

    /// Turning the lock on or off needs the device owner's confirmation.
    /// - Throws: `ProjectsError.deviceAuthenticationUnavailable` without a passcode.
    func setEnabled(_ enabled: Bool) async throws {
        guard enabled != isEnabled, !isAuthenticating else { return }
        guard authenticator.isAvailable else { throw ProjectsError.deviceAuthenticationUnavailable }
        guard await authenticate(reason: String(localized: "Change the app lock", comment: "Reason in the Face ID or Touch ID prompt")) else { return }
        isEnabled = enabled
        defaults.set(enabled, forKey: Self.storageKey)
    }

    private func authenticate(reason: String) async -> Bool {
        isAuthenticating = true
        defer { isAuthenticating = false }
        return await authenticator.authenticate(reason: reason)
    }

    private func change(_ update: () -> Void) {
        let before = coversContent
        update()
        if coversContent != before { onCoverChange?(coversContent) }
    }

    // MARK: System notifications

    /// Connects the lock to the system. Called once by the running app, not by tests.
    func startObserving() {
        #if os(iOS)
        observe(UIApplication.willResignActiveNotification) { $0.willResignActive() }
        observe(UIApplication.didEnterBackgroundNotification) { $0.lock() }
        observe(UIApplication.didBecomeActiveNotification) { lock in Task { await lock.didBecomeActive() } }
        #else
        let workspace = NSWorkspace.shared.notificationCenter
        observe(NSWorkspace.screensDidSleepNotification, in: workspace) { $0.lock() }
        observe(NSWorkspace.willSleepNotification, in: workspace) { $0.lock() }
        observe(NSWorkspace.sessionDidResignActiveNotification, in: workspace) { $0.lock() }
        observe(NSApplication.didBecomeActiveNotification) { lock in Task { await lock.didBecomeActive() } }
        #endif
    }

    private func observe(_ name: Notification.Name, in center: NotificationCenter = .default, action: @escaping @MainActor (AppLock) -> Void) {
        observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                action(self)
            }
        })
    }
}
