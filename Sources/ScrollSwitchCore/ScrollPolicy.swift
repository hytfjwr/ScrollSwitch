public enum ScrollPolicy {
    public static func shouldInvert(
        device: InputDevice,
        systemNaturalScroll: Bool,
        settings: ScrollSettings
    ) -> Bool {
        guard settings.isEnabled else { return false }
        let desired: Bool
        switch device {
        case .trackpad: desired = settings.trackpadNaturalScroll
        case .mouse: desired = settings.mouseNaturalScroll
        case .unknown: return false
        }
        return desired != systemNaturalScroll
    }
}
