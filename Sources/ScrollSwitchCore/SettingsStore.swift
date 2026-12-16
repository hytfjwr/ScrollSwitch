import Foundation

public struct SettingsStore {
    private enum Key {
        static let isEnabled = "isEnabled"
        static let trackpadNaturalScroll = "trackpadNaturalScroll"
        static let mouseNaturalScroll = "mouseNaturalScroll"
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> ScrollSettings {
        let fallback = ScrollSettings.defaults
        // bool(forKey:) returns false for a missing key, which would hide the real default.
        return ScrollSettings(
            isEnabled: defaults.object(forKey: Key.isEnabled) as? Bool ?? fallback.isEnabled,
            trackpadNaturalScroll: defaults.object(forKey: Key.trackpadNaturalScroll) as? Bool
                ?? fallback.trackpadNaturalScroll,
            mouseNaturalScroll: defaults.object(forKey: Key.mouseNaturalScroll) as? Bool
                ?? fallback.mouseNaturalScroll
        )
    }

    public func save(_ settings: ScrollSettings) {
        defaults.set(settings.isEnabled, forKey: Key.isEnabled)
        defaults.set(settings.trackpadNaturalScroll, forKey: Key.trackpadNaturalScroll)
        defaults.set(settings.mouseNaturalScroll, forKey: Key.mouseNaturalScroll)
    }
}
