import Testing
import Foundation
@testable import ScrollSwitchCore

@MainActor
final class FakeTap: ScrollEventTapping {
    var isInstalled = false
    var isEnabled = true
    var settings: ScrollSettings = .defaults
    var onDisabled: (@MainActor () -> Void)?
    var installResult = true
    var installCount = 0
    var reenableCount = 0
    var uninstallCount = 0

    func install() -> Bool {
        installCount += 1
        if installResult { isInstalled = true }
        return installResult
    }
    func reenable() { reenableCount += 1 }
    func uninstall() {
        uninstallCount += 1
        isInstalled = false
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

    @Test func installFailureWaits() {
        tap.installResult = false
        let engine = makeEngine()
        engine.apply(.defaults)
        #expect(engine.state == .waitingForPermission)
        #expect(engine.isPolling)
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
