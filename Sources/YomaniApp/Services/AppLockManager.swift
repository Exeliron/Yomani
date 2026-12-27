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
    private var screenLockObserver: NSObjectProtocol?
    private var resignObserver: NSObjectProtocol?
    private var activeObserver: NSObjectProtocol?
    private var activityMonitor: Any?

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
        // Respect AutoLockTimeout.never — only lock on sleep / screen lock when an auto-lock timeout is configured.
        if settings.autoLockTimeout != .never {
            sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.willSleepNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.lockImmediately()
                }
            }
            screenLockObserver = DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name("com.apple.screenIsLocked"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.lockImmediately()
                }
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
            lastActivityDate = Date()
            activityMonitor = NSEvent.addLocalMonitorForEvents(
                matching: [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel]
            ) { [weak self] event in
                self?.lastActivityDate = Date()
                return event
            }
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
        if let monitor = activityMonitor {
            NSEvent.removeMonitor(monitor)
            activityMonitor = nil
        }
        if let s = sleepObserver { NSWorkspace.shared.notificationCenter.removeObserver(s) }
        if let sl = screenLockObserver { DistributedNotificationCenter.default().removeObserver(sl) }
        if let r = resignObserver { NotificationCenter.default.removeObserver(r) }
        if let a = activeObserver { NotificationCenter.default.removeObserver(a) }
        sleepObserver = nil
        screenLockObserver = nil
        resignObserver = nil
        activeObserver = nil
    }
}
