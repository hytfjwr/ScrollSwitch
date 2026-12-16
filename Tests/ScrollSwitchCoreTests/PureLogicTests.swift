import Testing
import Foundation
@testable import ScrollSwitchCore

@Suite struct ScrollClassifierTests {
    @Test(arguments: [
        (true, Int64(1), InputDevice.trackpad),
        (false, Int64(1), InputDevice.mouse),
        (true, Int64(0), InputDevice.unknown),
        (false, Int64(-1), InputDevice.unknown),
    ])
    func classify(isContinuous: Bool, stateID: Int64, expected: InputDevice) {
        #expect(ScrollClassifier.classify(isContinuous: isContinuous, sourceStateID: stateID) == expected)
    }
}

@Suite struct ScrollPolicyTests {
    @Test(arguments: [InputDevice.trackpad, .mouse], [true, false])
    func invertsWhenDesiredDiffersFromSystem(device: InputDevice, systemNatural: Bool) {
        for desired in [true, false] {
            var settings = ScrollSettings(isEnabled: true, trackpadNaturalScroll: !desired, mouseNaturalScroll: !desired)
            if device == .trackpad { settings.trackpadNaturalScroll = desired } else { settings.mouseNaturalScroll = desired }
            let result = ScrollPolicy.shouldInvert(device: device, systemNaturalScroll: systemNatural, settings: settings)
            #expect(result == (desired != systemNatural))
        }
    }

    @Test(arguments: [InputDevice.trackpad, .mouse, .unknown], [true, false])
    func disabledNeverInverts(device: InputDevice, systemNatural: Bool) {
        let settings = ScrollSettings(isEnabled: false, trackpadNaturalScroll: !systemNatural, mouseNaturalScroll: !systemNatural)
        #expect(!ScrollPolicy.shouldInvert(device: device, systemNaturalScroll: systemNatural, settings: settings))
    }

    @Test(arguments: [true, false], [true, false])
    func unknownNeverInverts(systemNatural: Bool, trackpad: Bool) {
        for mouse in [true, false] {
            let settings = ScrollSettings(isEnabled: true, trackpadNaturalScroll: trackpad, mouseNaturalScroll: mouse)
            #expect(!ScrollPolicy.shouldInvert(device: .unknown, systemNaturalScroll: systemNatural, settings: settings))
        }
    }
}

@Suite struct SettingsStoreTests {
    private func withSuite(_ body: (UserDefaults) -> Void) {
        let name = "ScrollSwitchTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        body(defaults)
    }

    @Test func emptyLoadsDefaults() {
        withSuite { defaults in
            #expect(SettingsStore(defaults: defaults).load() == .defaults)
        }
    }

    @Test func saveThenLoadRoundTrips() {
        withSuite { defaults in
            let store = SettingsStore(defaults: defaults)
            let settings = ScrollSettings(isEnabled: false, trackpadNaturalScroll: false, mouseNaturalScroll: true)
            store.save(settings)
            #expect(store.load() == settings)
        }
    }

    @Test func partialKeysFallBackToDefaults() {
        withSuite { defaults in
            defaults.set(false, forKey: "trackpadNaturalScroll")
            let loaded = SettingsStore(defaults: defaults).load()
            #expect(loaded.trackpadNaturalScroll == false)
            #expect(loaded.isEnabled == ScrollSettings.defaults.isEnabled)
            #expect(loaded.mouseNaturalScroll == ScrollSettings.defaults.mouseNaturalScroll)
        }
    }
}

@Suite struct TapRecoveryPolicyTests {
    @Test func allowsFiveThenRefuses() {
        var policy = TapRecoveryPolicy()
        for _ in 0..<5 {
            let allowed = policy.shouldReenable(at: 100)
            #expect(allowed)
        }
        let sixth = policy.shouldReenable(at: 100)
        #expect(!sixth)
    }

    @Test func expiredRecordsAreIgnored() {
        var policy = TapRecoveryPolicy()
        for _ in 0..<5 { _ = policy.shouldReenable(at: 0) }
        let inside = policy.shouldReenable(at: 29)
        let outside = policy.shouldReenable(at: 30)
        #expect(!inside)
        #expect(outside)
    }

    @Test func resetAllowsAgain() {
        var policy = TapRecoveryPolicy()
        for _ in 0..<5 { _ = policy.shouldReenable(at: 0) }
        let refused = policy.shouldReenable(at: 0)
        policy.reset()
        let allowed = policy.shouldReenable(at: 0)
        #expect(!refused)
        #expect(allowed)
    }
}
