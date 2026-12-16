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
    private(set) var installCount = 0
    private(set) var reenableCount = 0
    private(set) var uninstallCount = 0

    func install() -> Bool {
        installCount += 1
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

@MainActor
@Suite struct ScrollEngineTests {
    let tap = FakeTap()
    let permission = FakePermission(granted: true)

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

        engine.handleTapDisabled()
        #expect(tap.reenableCount == 1)
        #expect(engine.state == .running)

        for _ in 0..<4 { engine.handleTapDisabled() }
        #expect(tap.reenableCount == 5)
        #expect(engine.state == .running)

        engine.handleTapDisabled()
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

        engine.handleTapDisabled()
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

        engine.handleTapDisabled()
        #expect(engine.state == .failed)
        #expect(tap.installCount == 2)
        #expect(!tap.isInstalled)
        #expect(!engine.isPolling)
    }

    @Test func onDisabledCallbackReachesEngine() {
        let engine = makeEngine()
        engine.apply(.defaults)
        tap.onDisabled?()
        #expect(tap.reenableCount == 1)
    }

    @Test func permissionRevokedOnTapDisabledWaits() {
        let engine = makeEngine()
        engine.apply(.defaults)
        permission.granted = false
        engine.handleTapDisabled()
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
        for _ in 0..<6 { engine.handleTapDisabled() }
        #expect(engine.state == .failed)

        engine.restart()
        #expect(engine.state == .running)
        #expect(tap.isInstalled)
    }

    @Test func restartResetsReenableBudget() {
        let engine = makeEngine()
        engine.apply(.defaults)
        for _ in 0..<6 { engine.handleTapDisabled() }
        #expect(engine.state == .failed)
        #expect(tap.reenableCount == 5)

        engine.restart()
        #expect(engine.state == .running)
        engine.handleTapDisabled()
        #expect(engine.state == .running)
        #expect(tap.reenableCount == 6)
    }

    @Test func pollingStartDoesNotResetReenableBudget() {
        let engine = makeEngine()
        engine.apply(.defaults)
        for _ in 0..<5 { engine.handleTapDisabled() }
        #expect(tap.reenableCount == 5)

        permission.granted = false
        engine.handleTapDisabled()
        #expect(engine.state == .waitingForPermission)
        #expect(tap.reenableCount == 5)

        permission.granted = true
        engine.refresh()
        #expect(engine.state == .running)

        engine.handleTapDisabled()
        #expect(engine.state == .failed)
        #expect(tap.reenableCount == 5)
    }

    @Test func reenablingAppResetsReenableBudget() {
        let engine = makeEngine()
        engine.apply(.defaults)
        for _ in 0..<5 { engine.handleTapDisabled() }
        var off = ScrollSettings.defaults
        off.isEnabled = false
        engine.apply(off)
        engine.apply(.defaults)
        #expect(engine.state == .running)
        engine.handleTapDisabled()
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
}
