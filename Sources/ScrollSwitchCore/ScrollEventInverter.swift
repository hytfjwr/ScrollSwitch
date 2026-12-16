import CoreGraphics

public enum ScrollEventInverter {
    public static func invert(_ event: CGEvent) {
        let line1 = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        let line2 = event.getIntegerValueField(.scrollWheelEventDeltaAxis2)
        let fixed1 = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
        let fixed2 = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2)
        let point1 = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
        let point2 = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2)

        // Measured: writing the integer DeltaAxis fields makes CoreGraphics recompute the
        // PointDelta and FixedPtDelta fields, so those must be written afterwards.
        // Writing in the reverse order corrupted the values.
        event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: 0 &- line1)
        event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: 0 &- line2)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: -fixed1)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: -fixed2)
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: 0 &- point1)
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: 0 &- point2)
    }
}
