import CoreGraphics

enum TestEvents {
    /// Both a nil source and `.hidSystemState` produce a readable stateID; the latter reads back as 1.
    static func scroll(
        units: CGScrollEventUnit,
        wheel1: Int32,
        wheel2: Int32 = 0,
        hidSource: Bool = true
    ) -> CGEvent {
        let source = hidSource ? CGEventSource(stateID: .hidSystemState) : nil
        return CGEvent(
            scrollWheelEvent2Source: source,
            units: units,
            wheelCount: 2,
            wheel1: wheel1,
            wheel2: wheel2,
            wheel3: 0
        )!
    }
}

struct ScrollDeltas: Equatable {
    var line1: Int64
    var line2: Int64
    var fixed1: Double
    var fixed2: Double
    var point1: Int64
    var point2: Int64

    init(_ e: CGEvent) {
        line1 = e.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        line2 = e.getIntegerValueField(.scrollWheelEventDeltaAxis2)
        fixed1 = e.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
        fixed2 = e.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2)
        point1 = e.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
        point2 = e.getIntegerValueField(.scrollWheelEventPointDeltaAxis2)
    }

    func isNegation(of other: ScrollDeltas, tolerance: Double = 1e-4) -> Bool {
        line1 == -other.line1 && line2 == -other.line2
            && point1 == -other.point1 && point2 == -other.point2
            && abs(fixed1 + other.fixed1) <= tolerance
            && abs(fixed2 + other.fixed2) <= tolerance
    }

    func isClose(to other: ScrollDeltas, tolerance: Double = 1e-4) -> Bool {
        line1 == other.line1 && line2 == other.line2
            && point1 == other.point1 && point2 == other.point2
            && abs(fixed1 - other.fixed1) <= tolerance
            && abs(fixed2 - other.fixed2) <= tolerance
    }
}
