import Foundation
import Observation
import os

@MainActor
@Observable
public final class ScrollEngine {
    public enum State: Equatable, Sendable {
        case disabled
        case waitingForPermission
        case running
        case failed
    }

    public enum FailureReason: Equatable, Sendable {
        /// The tap could not be created or enabled even though permission is granted.
        case tapUnavailable
        /// The system kept disabling the tap until the re-enable budget ran out.
        case repeatedInterruptions
    }

    public private(set) var state: State = .disabled
    /// Non-nil only while `state == .failed`.
    public private(set) var failureReason: FailureReason?
    public private(set) var isPolling: Bool = false

    @ObservationIgnored private let tap: any ScrollEventTapping
    @ObservationIgnored private let permission: any PermissionChecking
    @ObservationIgnored private let pollInterval: TimeInterval
    @ObservationIgnored private let now: () -> TimeInterval
    @ObservationIgnored private var recovery = TapRecoveryPolicy()
    @ObservationIgnored private var settings: ScrollSettings = .defaults
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private let logger = Logger(
        subsystem: "io.github.hytfjwr.ScrollSwitch",
        category: "engine"
    )

    public init(
        tap: any ScrollEventTapping = ScrollEventTap(),
        permission: any PermissionChecking = PostEventPermission(),
        pollInterval: TimeInterval = 3,
        now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.tap = tap
        self.permission = permission
        self.pollInterval = pollInterval
        self.now = now
        tap.onDisabled = { [weak self] in self?.handleTapDisabled() }
    }

    public func apply(_ settings: ScrollSettings) {
        self.settings = settings
        tap.settings = settings
        if !settings.isEnabled {
            tap.uninstall()
            stopPolling()
            transition(to: .disabled)
        } else if state == .disabled {
            recovery.reset()
            startIfPossible()
        }
    }

    public func requestPermission() {
        guard settings.isEnabled, state == .waitingForPermission else { return }
        permission.request()
        startIfPossible()
    }

    public func restart() {
        guard settings.isEnabled else { return }
        recovery.reset()
        tap.uninstall()
        startIfPossible()
    }

    /// Stops the tap and polling. Safe to call more than once.
    public func shutdown() {
        tap.uninstall()
        stopPolling()
        transition(to: .disabled)
    }

    /// Call on wake from sleep and when the menu opens.
    public func refresh() {
        switch state {
        case .running:
            if !permission.isGranted() {
                waitForPermission()
            } else if !tap.isEnabled {
                recover()
            }
        case .waitingForPermission:
            startIfPossible()
        case .disabled, .failed:
            break
        }
    }

    func handleTapDisabled() {
        guard settings.isEnabled, state == .running else { return }
        if !permission.isGranted() {
            waitForPermission()
        } else if !tap.isEnabled {
            // The notification is deferred, so a refresh may already have re-enabled the
            // tap; recovering again would spend the budget twice for one interruption.
            recover()
        }
    }

    /// Permission must already be confirmed by the caller.
    private func recover() {
        guard recovery.shouldReenable(at: now()) else {
            fail(.repeatedInterruptions)
            return
        }
        tap.reenable()
        // The mach port can be dead after a re-enable (for example after wake), so rebuild
        // the tap once instead of leaving a running state with no working tap.
        if !tap.isEnabled {
            tap.uninstall()
            if !tap.install() {
                fail(.tapUnavailable)
            }
        }
    }

    private func startIfPossible() {
        guard settings.isEnabled else { return }
        guard permission.isGranted() else {
            waitForPermission()
            return
        }
        // With permission granted, an install failure will not fix itself, so do not poll.
        if tap.install() {
            stopPolling()
            transition(to: .running)
        } else {
            fail(.tapUnavailable)
        }
    }

    private func fail(_ reason: FailureReason) {
        tap.uninstall()
        stopPolling()
        transition(to: .failed)
        failureReason = reason
    }

    private func waitForPermission() {
        tap.uninstall()
        transition(to: .waitingForPermission)
        startPolling()
    }

    private func startPolling() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: pollInterval, repeats: true) { [weak self] timer in
            // The timer is not Sendable, so it is invalidated outside assumeIsolated.
            guard let engine = self else {
                timer.invalidate()
                return
            }
            MainActor.assumeIsolated {
                engine.startIfPossible()
            }
        }
        timer.tolerance = pollInterval / 2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        isPolling = true
    }

    private func stopPolling() {
        timer?.invalidate()
        timer = nil
        isPolling = false
    }

    private func transition(to newState: State) {
        guard newState != state else { return }
        if newState != .failed { failureReason = nil }
        logger.info("state \(String(describing: self.state), privacy: .public) -> \(String(describing: newState), privacy: .public)")
        state = newState
    }
}
