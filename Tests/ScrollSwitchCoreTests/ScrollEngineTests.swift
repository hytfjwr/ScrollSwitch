import Testing
import Foundation
@testable import ScrollSwitchCore

@MainActor
final class FakeTap: ScrollEventTapping {
    private(set) var isInstalled = false
    var isEnabled = false
    var settings: ScrollSettings = .defaults
    var onDisabled: (@MainActor () -> Void)?

    /// Result of the next `install()` calls.
    var installResult = true
    /// Whether `reenable()` brings an installed tap back to enabled.
    var reenableSucceeds = true
    /// Times `install()` found an existing disabled port and rebuilt it, like the real tap.
    private(set) var rebuildCount = 0
    private(set) var installCount = 0
    private(set) var reenableCount = 0
    private(set) var uninstallCount = 0

    func install() -> Bool {
        installCount += 1
        if isInstalled {
            if isEnabled { return true }
            rebuildCount += 1
            isInstalled = false
        }
        guard installResult else { return false }
        isInstalled = true
        isEnabled = true
        return true
    }

    func reenable() {
        reenableCount += 1
        if isInstalled && reenableSucceeds { isEnabled = true }
    }

    func uninstall() {
        uninstallCount += 1
        isInstalled = false
        isEnabled = false
    }
}

@MainActor
final class FakePermission: PermissionChecking {
    var granted: Bool
    var requestCount = 0
    init(granted: Bool) { self.granted = granted }
    func isGranted() -> Bool { granted }
    func request() { requestCount += 1 }
}

/// Returns the given answers in order, then repeats the last one.
@MainActor
final class SequencedPermission: PermissionChecking {
    private var answers: [Bool]
    init(_ answers: [Bool]) { self.answers = answers }
    func isGranted() -> Bool { answers.count > 1 ? answers.removeFirst() : answers[0] }
    func request() {}
}

@MainActor
@Suite struct ScrollEngineTests {
    let tap = FakeTap()
    let permission = FakePermission(granted: true)

    /// Like the real tap: the port is already disabled when the notification arrives.
    private func interrupt(_ engine: ScrollEngine) {
        tap.isEnabled = false
        engine.handleTapDisabled()
    }

    private func makeEngine() -> ScrollEngine {
        // Long poll interval: tests drive transitions through refresh() instead of the timer.
        ScrollEngine(tap: tap, permission: permission, pollInterval: 3600, now: { 100 })
    }

    @Test func grantedAndInstalledRuns() {
        let engine = makeEngine()
        engine.apply(.defaults)
        #expect(engine.state == .running)
        #expect(!engine.isPolling)
    }

    @Test func missingPermissionWaitsThenRunsAfterGrant() {
        permission.granted = false
        let engine = makeEngine()
        engine.apply(.defaults)
        #expect(engine.state == .waitingForPermission)
        #expect(engine.isPolling)

        permission.granted = true
        engine.refresh()
        #expect(engine.state == .running)
        #expect(!engine.isPolling)
    }

    @Test func installFailureWithPermissionFails() {
        tap.installResult = false
        let engine = makeEngine()
        engine.apply(.defaults)
        #expect(engine.state == .failed)
        #expect(!engine.isPolling)
        #expect(!tap.isInstalled)
    }

    @Test func disablingUninstallsAndStopsPolling() {
        let engine = makeEngine()
        engine.apply(.defaults)
        var off = ScrollSettings.defaults
        off.isEnabled = false
        engine.apply(off)
        #expect(engine.state == .disabled)
        #expect(!tap.isInstalled)
        #expect(!engine.isPolling)
    }

    @Test func disablingWhileWaitingStopsPolling() {
        permission.granted = false
        let engine = makeEngine()
        engine.apply(.defaults)
        #expect(engine.isPolling)
        var off = ScrollSettings.defaults
        off.isEnabled = false
        engine.apply(off)
        #expect(engine.state == .disabled)
        #expect(!engine.isPolling)
    }

    @Test func tapDisabledReenablesThenFails() {
        let engine = makeEngine()
        engine.apply(.defaults)

        interrupt(engine)
        #expect(tap.reenableCount == 1)
        #expect(engine.state == .running)

        for _ in 0..<4 { interrupt(engine) }
        #expect(tap.reenableCount == 5)
        #expect(engine.state == .running)

        interrupt(engine)
        #expect(engine.state == .failed)
        #expect(!tap.isInstalled)
        #expect(!engine.isPolling)
        #expect(tap.reenableCount == 5)
    }

    @Test func reenableThatDoesNotStickReinstallsOnce() {
        let engine = makeEngine()
        engine.apply(.defaults)
        tap.reenableSucceeds = false
        tap.isEnabled = false

        interrupt(engine)
        #expect(engine.state == .running)
        #expect(tap.reenableCount == 1)
        #expect(tap.uninstallCount == 1)
        #expect(tap.installCount == 2)
        #expect(tap.isInstalled && tap.isEnabled)
    }

    @Test func failedReinstallFails() {
        let engine = makeEngine()
        engine.apply(.defaults)
        tap.reenableSucceeds = false
        tap.isEnabled = false
        tap.installResult = false

        interrupt(engine)
        #expect(engine.state == .failed)
        #expect(tap.installCount == 2)
        #expect(!tap.isInstalled)
        #expect(!engine.isPolling)
    }

    @Test func onDisabledCallbackReachesEngine() {
        let engine = makeEngine()
        engine.apply(.defaults)
        tap.isEnabled = false
        tap.onDisabled?()
        #expect(tap.reenableCount == 1)
    }

    @Test func permissionRevokedOnTapDisabledWaits() {
        let engine = makeEngine()
        engine.apply(.defaults)
        permission.granted = false
        interrupt(engine)
        #expect(engine.state == .waitingForPermission)
        #expect(!tap.isInstalled)
        #expect(engine.isPolling)
    }

    @Test func permissionRevokedOnRefreshWaits() {
        let engine = makeEngine()
        engine.apply(.defaults)
        permission.granted = false
        engine.refresh()
        #expect(engine.state == .waitingForPermission)
        #expect(!tap.isInstalled)
        #expect(engine.isPolling)
    }

    @Test func refreshWithDisabledTapReenables() {
        let engine = makeEngine()
        engine.apply(.defaults)
        tap.isEnabled = false
        engine.refresh()
        #expect(tap.reenableCount == 1)
        #expect(engine.state == .running)
    }

    @Test func restartRecoversFromFailed() {
        let engine = makeEngine()
        engine.apply(.defaults)
        for _ in 0..<6 { interrupt(engine) }
        #expect(engine.state == .failed)

        engine.restart()
        #expect(engine.state == .running)
        #expect(tap.isInstalled)
    }

    @Test func restartResetsReenableBudget() {
        let engine = makeEngine()
        engine.apply(.defaults)
        for _ in 0..<6 { interrupt(engine) }
        #expect(engine.state == .failed)
        #expect(tap.reenableCount == 5)

        engine.restart()
        #expect(engine.state == .running)
        interrupt(engine)
        #expect(engine.state == .running)
        #expect(tap.reenableCount == 6)
    }

    @Test func pollingStartDoesNotResetReenableBudget() {
        let engine = makeEngine()
        engine.apply(.defaults)
        for _ in 0..<5 { interrupt(engine) }
        #expect(tap.reenableCount == 5)

        permission.granted = false
        interrupt(engine)
        #expect(engine.state == .waitingForPermission)
        #expect(tap.reenableCount == 5)

        permission.granted = true
        engine.refresh()
        #expect(engine.state == .running)

        interrupt(engine)
        #expect(engine.state == .failed)
        #expect(tap.reenableCount == 5)
    }

    @Test func reenablingAppResetsReenableBudget() {
        let engine = makeEngine()
        engine.apply(.defaults)
        for _ in 0..<5 { interrupt(engine) }
        var off = ScrollSettings.defaults
        off.isEnabled = false
        engine.apply(off)
        engine.apply(.defaults)
        #expect(engine.state == .running)
        interrupt(engine)
        #expect(engine.state == .running)
    }

    @Test(arguments: [true, false])
    func requestPermissionWhileDisabledDoesNothing(granted: Bool) {
        permission.granted = granted
        let engine = makeEngine()
        var off = ScrollSettings.defaults
        off.isEnabled = false
        engine.apply(off)

        engine.requestPermission()
        #expect(permission.requestCount == 0)
        #expect(engine.state == .disabled)
        #expect(!engine.isPolling)
        #expect(tap.installCount == 0)
    }

    @Test func requestPermissionAsksThenStarts() {
        permission.granted = false
        let engine = makeEngine()
        engine.apply(.defaults)
        permission.granted = true
        engine.requestPermission()
        #expect(permission.requestCount == 1)
        #expect(engine.state == .running)
    }

    @Test func applyForwardsSettingsToTap() {
        let engine = makeEngine()
        let changed = ScrollSettings(isEnabled: true, trackpadNaturalScroll: false, mouseNaturalScroll: true)
        engine.apply(changed)
        #expect(tap.settings == changed)
        let again = ScrollSettings(isEnabled: true, trackpadNaturalScroll: true, mouseNaturalScroll: true)
        engine.apply(again)
        #expect(tap.settings == again)
        #expect(engine.state == .running)
    }

    @Test func tapDisabledNotificationIsIgnoredOutsideRunning() {
        // disabled
        let engine = makeEngine()
        var off = ScrollSettings.defaults
        off.isEnabled = false
        engine.apply(off)
        expectIgnoresNotification(engine, state: .disabled)

        // waitingForPermission
        let waitingTap = FakeTap()
        permission.granted = false
        let waiting = ScrollEngine(tap: waitingTap, permission: permission, pollInterval: 3600, now: { 100 })
        waiting.apply(.defaults)
        expectIgnoresNotification(waiting, tap: waitingTap, state: .waitingForPermission)

        // failed
        let failedTap = FakeTap()
        failedTap.installResult = false
        permission.granted = true
        let failed = ScrollEngine(tap: failedTap, permission: permission, pollInterval: 3600, now: { 100 })
        failed.apply(.defaults)
        expectIgnoresNotification(failed, tap: failedTap, state: .failed)
    }

    private func expectIgnoresNotification(_ engine: ScrollEngine, tap target: FakeTap? = nil, state: ScrollEngine.State) {
        let tap = target ?? self.tap
        let counts = (tap.installCount, tap.reenableCount, tap.uninstallCount)
        tap.onDisabled?()
        engine.handleTapDisabled()
        #expect(engine.state == state)
        #expect(tap.installCount == counts.0)
        #expect(tap.reenableCount == counts.1)
        #expect(tap.uninstallCount == counts.2)
    }

    @Test func requestPermissionWhileRunningDoesNothingEvenIfTapIsDead() {
        let engine = makeEngine()
        engine.apply(.defaults)
        tap.isEnabled = false
        let installs = tap.installCount

        engine.requestPermission()
        #expect(engine.state == .running)
        #expect(permission.requestCount == 0)
        #expect(tap.installCount == installs)
        #expect(tap.rebuildCount == 0)

        engine.refresh()
        #expect(tap.reenableCount == 1)
        #expect(engine.state == .running)
    }

    @Test func refreshChecksPermissionOnceAndSkipsBudgetWhenRevoked() {
        let sequenced = SequencedPermission([true, false, true])
        let engine = ScrollEngine(tap: tap, permission: sequenced, pollInterval: 3600, now: { 100 })
        engine.apply(.defaults)
        #expect(engine.state == .running)

        engine.refresh()
        #expect(engine.state == .waitingForPermission)
        #expect(tap.reenableCount == 0)
        #expect(engine.isPolling)

        engine.refresh()
        #expect(engine.state == .running)

        // The full budget is still available.
        for _ in 0..<5 { interrupt(engine) }
        #expect(engine.state == .running)
        #expect(tap.reenableCount == 5)
        interrupt(engine)
        #expect(engine.state == .failed)
    }

    @Test func enteringWaitingUninstallsTap() {
        let engine = makeEngine()
        engine.apply(.defaults)
        let before = tap.uninstallCount
        permission.granted = false
        engine.refresh()
        #expect(engine.state == .waitingForPermission)
        #expect(tap.uninstallCount == before + 1)
        #expect(!tap.isInstalled)

        // Also when waiting is entered from the start.
        let freshTap = FakeTap()
        let fresh = ScrollEngine(tap: freshTap, permission: permission, pollInterval: 3600, now: { 100 })
        fresh.apply(.defaults)
        #expect(fresh.state == .waitingForPermission)
        #expect(freshTap.uninstallCount >= 1)
        #expect(!freshTap.isInstalled)
    }

    @Test func shutdownStopsEverythingAndIsIdempotent() {
        let engine = makeEngine()
        engine.apply(.defaults)
        engine.shutdown()
        #expect(engine.state == .disabled)
        #expect(!tap.isInstalled)
        #expect(!engine.isPolling)

        engine.shutdown()
        #expect(engine.state == .disabled)
        #expect(!tap.isInstalled)
        #expect(!engine.isPolling)
    }

    @Test func shutdownWhileWaitingStopsPolling() {
        permission.granted = false
        let engine = makeEngine()
        engine.apply(.defaults)
        #expect(engine.isPolling)
        engine.shutdown()
        #expect(engine.state == .disabled)
        #expect(!engine.isPolling)
    }

    @Test func failureReasonTracksCause() {
        tap.installResult = false
        let engine = makeEngine()
        #expect(engine.failureReason == nil)
        engine.apply(.defaults)
        #expect(engine.state == .failed)
        #expect(engine.failureReason == .tapUnavailable)

        tap.installResult = true
        engine.restart()
        #expect(engine.state == .running)
        #expect(engine.failureReason == nil)

        for _ in 0..<6 { interrupt(engine) }
        #expect(engine.state == .failed)
        #expect(engine.failureReason == .repeatedInterruptions)

        engine.restart()
        #expect(engine.state == .running)
        #expect(engine.failureReason == nil)
    }

    @Test func failedReinstallReportsTapUnavailable() {
        let engine = makeEngine()
        engine.apply(.defaults)
        tap.reenableSucceeds = false
        tap.isEnabled = false
        tap.installResult = false
        interrupt(engine)
        #expect(engine.failureReason == .tapUnavailable)
    }

    @Test func notificationAfterRefreshRecoveredDoesNotSpendBudgetTwice() {
        let engine = makeEngine()
        engine.apply(.defaults)
        tap.isEnabled = false
        engine.refresh()              // menu or wake notices first and re-enables
        #expect(tap.reenableCount == 1)
        engine.handleTapDisabled()    // the deferred notification arrives afterwards
        #expect(tap.reenableCount == 1)
        #expect(engine.state == .running)
    }
}
