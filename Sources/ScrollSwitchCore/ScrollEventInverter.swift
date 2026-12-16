import CoreGraphics

public enum ScrollEventInverter {
    /// Returns false, with the event restored to its original values, when CoreGraphics
    /// could not store the negated values. It keeps some fields narrower than Int64, so
    /// extreme values stay unchanged and the fields would otherwise disagree in direction.
    @discardableResult
    public static func invert(_ event: CGEvent) -> Bool {
        let line1 = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        let line2 = event.getIntegerValueField(.scrollWheelEventDeltaAxis2)
        let fixed1 = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
        let fixed2 = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2)
        let point1 = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
        let point2 = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2)

        write(event, line1: 0 &- line1, line2: 0 &- line2, fixed1: -fixed1, fixed2: -fixed2,
              point1: 0 &- point1, point2: 0 &- point2)

        let stored = event.getIntegerValueField(.scrollWheelEventDeltaAxis1) == 0 &- line1
            && event.getIntegerValueField(.scrollWheelEventDeltaAxis2) == 0 &- line2
            && event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == 0 &- point1
            && event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2) == 0 &- point2
            // 16.16 fixed-point values are exact in a Double, so compare exactly.
            && event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1) == -fixed1
            && event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2) == -fixed2
        if stored { return true }

        write(event, line1: line1, line2: line2, fixed1: fixed1, fixed2: fixed2,
              point1: point1, point2: point2)
        return false
    }

    private static func write(
        _ event: CGEvent,
        line1: Int64, line2: Int64,
        fixed1: Double, fixed2: Double,
        point1: Int64, point2: Int64
    ) {
        // Measured: writing the integer DeltaAxis fields makes CoreGraphics recompute the
        // PointDelta and FixedPtDelta fields, so those must be written afterwards.
        // Writing in the reverse order corrupted the values.
        event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: line1)
        event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: line2)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: fixed1)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: fixed2)
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: point1)
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: point2)
    }
}
