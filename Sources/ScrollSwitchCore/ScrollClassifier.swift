import CoreGraphics

public enum InputDevice: Sendable {
    case trackpad
    case mouse
    case unknown
}

public enum ScrollClassifier {
    /// All device classification lives here so it can be adjusted in one place.
    public static func classify(isContinuous: Bool, sourceStateID: Int64) -> InputDevice {
        // Events posted by other apps do not come from the HID system state; leave them alone.
        guard sourceStateID == Int64(CGEventSourceStateID.hidSystemState.rawValue) else {
            return .unknown
        }
        return isContinuous ? .trackpad : .mouse
    }
}
