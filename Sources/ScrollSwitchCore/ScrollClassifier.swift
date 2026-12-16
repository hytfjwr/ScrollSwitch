import CoreGraphics

public enum InputDevice: Sendable {
    case trackpad
    case mouse
    case unknown
}

public enum ScrollClassifier {
    /// All device classification lives here so it can be adjusted in one place.
    public static func classify(isContinuous: Bool, sourceStateID: Int64) -> InputDevice {
        // The HID system state ID is not proof of hardware origin: per CGEventSource.h, drivers
        // and other user-space code can also create events with that state. Only events with
        // some other state ID are left unchanged here.
        guard sourceStateID == Int64(CGEventSourceStateID.hidSystemState.rawValue) else {
            return .unknown
        }
        return isContinuous ? .trackpad : .mouse
    }
}
