import AppKit
import CoreGraphics

public enum ScrollEventProcessor {
    /// Returns true if the event was inverted.
    @discardableResult
    public static func process(_ event: CGEvent, settings: ScrollSettings) -> Bool {
        guard event.type == .scrollWheel else { return false }
        // Checked before building an NSEvent, which is the expensive part.
        guard settings.isEnabled else { return false }

        let isContinuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
        let stateID = event.getIntegerValueField(.eventSourceStateID)
        let device = ScrollClassifier.classify(isContinuous: isContinuous, sourceStateID: stateID)
        guard device != .unknown else { return false }

        guard let systemNatural = NSEvent(cgEvent: event)?.isDirectionInvertedFromDevice else {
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
