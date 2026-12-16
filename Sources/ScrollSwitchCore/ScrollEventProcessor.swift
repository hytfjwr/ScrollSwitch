import AppKit
import CoreGraphics

public enum ScrollEventProcessor {
    /// Returns true if the event was inverted.
    @discardableResult
    public static func process(_ event: CGEvent, settings: ScrollSettings) -> Bool {
        process(event, settings: settings) { NSEvent(cgEvent: $0)?.isDirectionInvertedFromDevice }
    }

    /// `systemNaturalScroll` returns nil when the system setting cannot be read; the event is then left unchanged.
    /// It is called only after the event is known to be a scroll event that needs a decision.
    static func process(
        _ event: CGEvent,
        settings: ScrollSettings,
        systemNaturalScroll: (CGEvent) -> Bool?
    ) -> Bool {
        guard event.type == .scrollWheel else { return false }
        // Checked before building an NSEvent, which is the expensive part.
        guard settings.isEnabled else { return false }

        let isContinuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
        let stateID = event.getIntegerValueField(.eventSourceStateID)
        let device = ScrollClassifier.classify(isContinuous: isContinuous, sourceStateID: stateID)
        guard device != .unknown else { return false }

        guard let systemNatural = systemNaturalScroll(event) else {
            return false
        }
        guard ScrollPolicy.shouldInvert(
            device: device,
            systemNaturalScroll: systemNatural,
            settings: settings
        ) else { return false }

        ScrollEventInverter.invert(event)
        return true
    }
}
