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

    public private(set) var state: State = .disabled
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
            startIfPossible()
        }
    }

    public func requestPermission() {
        permission.request()
        startIfPossible()
    }

    public func restart() {
        guard settings.isEnabled else { return }
        recovery.reset()
        tap.uninstall()
        startIfPossible()
    }

    /// Call on wake from sleep and when the menu opens.
    public func refresh() {
        switch state {
        case .running:
            if !permission.isGranted() {
                tap.uninstall()
                waitForPermission()
            } else if !tap.isEnabled {
                handleTapDisabled()
            }
        case .waitingForPermission:
            startIfPossible()
        case .disabled, .failed:
            break
        }
    }

    func handleTapDisabled() {
        if !permission.isGranted() {
            tap.uninstall()
            waitForPermission()
        } else if recovery.shouldReenable(at: now()) {
            tap.reenable()
        } else {
            tap.uninstall()
            stopPolling()
            transition(to: .failed)
        }
    }

    private func startIfPossible() {
        if permission.isGranted() && tap.install() {
            stopPolling()
            recovery.reset()
            transition(to: .running)
        } else {
            waitForPermission()
        }
    }

    private func waitForPermission() {
        transition(to: .waitingForPermission)
        startPolling()
    }

    private func startPolling() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: pollInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.startIfPossible()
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
        logger.info("state \(String(describing: self.state), privacy: .public) -> \(String(describing: newState), privacy: .public)")
        state = newState
    }
}
