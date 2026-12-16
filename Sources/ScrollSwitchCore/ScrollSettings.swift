import Foundation

public struct ScrollSettings: Equatable, Sendable {
    public var isEnabled: Bool
    public var trackpadNaturalScroll: Bool
    public var mouseNaturalScroll: Bool

    public init(isEnabled: Bool, trackpadNaturalScroll: Bool, mouseNaturalScroll: Bool) {
        self.isEnabled = isEnabled
        self.trackpadNaturalScroll = trackpadNaturalScroll
        self.mouseNaturalScroll = mouseNaturalScroll
    }

    public static let defaults = ScrollSettings(
        isEnabled: true,
        trackpadNaturalScroll: true,
        mouseNaturalScroll: false
    )
}
