import Foundation
import LocalAuthentication
import AppKit
import Observation
import YomaniCore

/// Manages Touch ID / Apple Watch / Password App Lock, idle timers, sleep locking, and Mission Control privacy blur.
@MainActor
@Observable
public final class AppLockManager {
    public var isLocked: Bool = false
    public var isPrivacyBlurred: Bool = false
    public var lastAuthError: String?

    private var idleTimer: Timer?
    private var lastActivityDate: Date = Date()
    private var sleepObserver: NSObjectProtocol?
    private var resignObserver: NSObjectProtocol?
    private var activeObserver: NSObjectProtocol?

    public init() {}

    public func configure(settings: AppSettings) {
        tearDownObservers()
        if settings.appLockEnabled {
            startObservers(settings: settings)
        } else {
            isLocked = false
            isPrivacyBlurred = false
        }
    }

    public func lockImmediately() {
        isLocked = true
        lastAuthError = nil
    }

    public func registerUserActivity() {
        lastActivityDate = Date()
    }

    public func authenticate() async {
        let context = LAContext()
        context.localizedCancelTitle = "Cancel"
        var authError: NSError?

        let policy: LAPolicy = context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &authError)
            ? .deviceOwnerAuthentication
            : .deviceOwnerAuthenticationWithBiometrics

        do {
            let success = try await context.evaluatePolicy(
                policy,
                localizedReason: "Unlock your Yomani journal"
            )
            if success {
                self.isLocked = false
                self.isPrivacyBlurred = false
                self.lastAuthError = nil
                self.lastActivityDate = Date()
            }
        } catch {
            self.lastAuthError = error.localizedDescription
        }
    }

    private func startObservers(settings: AppSettings) {
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.lockImmediately()
            }
        }

        if settings.blurInAppSwitcher {
            resignObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.willResignActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.isPrivacyBlurred = true
                }
            }
            activeObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    if !self.isLocked {
                        self.isPrivacyBlurred = false
                    }
                }
            }
        }

        if settings.autoLockTimeout.rawValue > 1 {
            let timeout = TimeInterval(settings.autoLockTimeout.rawValue)
            idleTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self, !self.isLocked else { return }
                    if Date().timeIntervalSince(self.lastActivityDate) >= timeout {
                        self.lockImmediately()
                    }
                }
            }
        }
    }

    private func tearDownObservers() {
        idleTimer?.invalidate()
        idleTimer = nil
        if let s = sleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(s) }
        if let r = resignObserver { NotificationCenter.default.removeObserver(r) }
        if let a = activeObserver { NotificationCenter.default.removeObserver(a) }
        sleepObserver = nil
        resignObserver = nil
        activeObserver = nil
    }
}
