import Testing
import CoreGraphics
@testable import ScrollSwitchCore

@Suite struct ScrollEventInverterTests {
    private static let cases: [(CGScrollEventUnit, Int32, Int32)] = {
        let units: [CGScrollEventUnit] = [.line, .pixel]
        let values: [(Int32, Int32)] = [(5, 0), (0, 7), (3, 4), (-6, 2), (2, -9), (-4, -5)]
        return units.flatMap { u in values.map { (u, $0.0, $0.1) } }
    }()

    @Test(arguments: cases)
    func invertsAllSixFields(units: CGScrollEventUnit, w1: Int32, w2: Int32) {
        let event = TestEvents.scroll(units: units, wheel1: w1, wheel2: w2)
        let before = ScrollDeltas(event)
        ScrollEventInverter.invert(event)
        #expect(ScrollDeltas(event).isNegation(of: before))
    }

    @Test(arguments: [CGScrollEventUnit.line, .pixel])
    func zeroStaysZero(units: CGScrollEventUnit) {
        let event = TestEvents.scroll(units: units, wheel1: 0, wheel2: 0)
        ScrollEventInverter.invert(event)
        let after = ScrollDeltas(event)
        #expect(after.line1 == 0 && after.line2 == 0 && after.point1 == 0 && after.point2 == 0)
        #expect(after.fixed1 == 0 && after.fixed2 == 0)
    }

    @Test(arguments: cases)
    func invertingTwiceRestores(units: CGScrollEventUnit, w1: Int32, w2: Int32) {
        let event = TestEvents.scroll(units: units, wheel1: w1, wheel2: w2)
        let before = ScrollDeltas(event)
        ScrollEventInverter.invert(event)
        ScrollEventInverter.invert(event)
        #expect(ScrollDeltas(event).isClose(to: before))
    }

    @Test(arguments: [CGScrollEventUnit.line, .pixel])
    func invertsWhenIntegerDeltaIsZeroButPointAndFixedAreNot(units: CGScrollEventUnit) {
        let event = TestEvents.scroll(units: units, wheel1: 0, wheel2: 0)
        // Writing the integer fields makes CoreGraphics recompute the others, so set the
        // fractional ones last, as the inverter does.
        event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: 0)
        event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: 0)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: 0.25)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: -0.5)
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: 3)
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: -2)
        let before = ScrollDeltas(event)
        #expect(before.line1 == 0 && before.line2 == 0)
        #expect(before.fixed1 != 0 && before.fixed2 != 0)
        #expect(before.point1 != 0 && before.point2 != 0)

        ScrollEventInverter.invert(event)
        #expect(ScrollDeltas(event).isNegation(of: before))
    }

    @Test(arguments: [CGScrollEventUnit.line, .pixel])
    func leavesOtherFieldsAlone(units: CGScrollEventUnit) {
        let event = TestEvents.scroll(units: units, wheel1: 3, wheel2: -4)
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: 2)
        event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 3)
        event.location = CGPoint(x: 123, y: 456)
        event.flags = [.maskShift, .maskCommand]
        event.timestamp = 987_654_321

        let fields: [CGEventField] = [
            .scrollWheelEventScrollPhase, .scrollWheelEventMomentumPhase,
            .scrollWheelEventIsContinuous, .scrollWheelEventScrollCount,
        ]
        let before = fields.map { event.getIntegerValueField($0) }
        let location = event.location
        let flags = event.flags
        let timestamp = event.timestamp
        #expect(before[0] == 2 && before[1] == 3)

        ScrollEventInverter.invert(event)

        #expect(fields.map { event.getIntegerValueField($0) } == before)
        #expect(event.location == location)
        #expect(event.flags == flags)
        #expect(event.timestamp == timestamp)
    }
}

@Suite struct ScrollEventTapTests {
    @Test func subscribesToScrollWheelOnly() {
        #expect(ScrollEventTap.eventMask == 1 << CGEventType.scrollWheel.rawValue)
    }
}

@Suite struct ScrollEventInverterLimitTests {
    @Test func normalValuesReturnTrue() {
        let event = TestEvents.scroll(units: .line, wheel1: 3, wheel2: -2)
        #expect(ScrollEventInverter.invert(event))
    }

    private static let extremes: [(CGEventField, Int64)] = [
        (.scrollWheelEventDeltaAxis1, -32768),
        (.scrollWheelEventDeltaAxis2, -32768),
        (.scrollWheelEventPointDeltaAxis1, Int64(Int32.min)),
        (.scrollWheelEventPointDeltaAxis2, Int64(Int32.min)),
    ]

    @Test(arguments: extremes)
    func unrepresentableValueLeavesEventUnchanged(field: CGEventField, value: Int64) {
        let event = TestEvents.scroll(units: .pixel, wheel1: 4, wheel2: -5)
        event.setIntegerValueField(field, value: value)
        let before = ScrollDeltas(event)

        #expect(!ScrollEventInverter.invert(event))
        #expect(ScrollDeltas(event) == before)
    }

    @Test(arguments: [CGEventField.scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis2])
    func fixedPointMinimumLeavesEventUnchanged(field: CGEventField) {
        let event = TestEvents.scroll(units: .pixel, wheel1: 4, wheel2: -5)
        event.setDoubleValueField(field, value: -32768)
        let before = ScrollDeltas(event)

        #expect(!ScrollEventInverter.invert(event))
        #expect(ScrollDeltas(event) == before)
    }

    @Test(arguments: [CGEventField.scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis2])
    func fixedPointSmallestStepIsInverted(field: CGEventField) {
        let event = TestEvents.scroll(units: .pixel, wheel1: 4, wheel2: -5)
        event.setDoubleValueField(field, value: 1.0 / 65536)

        #expect(ScrollEventInverter.invert(event))
        #expect(event.getDoubleValueField(field) == -1.0 / 65536)
    }
}

@Suite struct ScrollEventProcessorTests {
    // Synthetic events report isDirectionInvertedFromDevice == false, so systemNatural is false.
    private func settings(enabled: Bool = true, trackpad: Bool = true, mouse: Bool = false) -> ScrollSettings {
        ScrollSettings(isEnabled: enabled, trackpadNaturalScroll: trackpad, mouseNaturalScroll: mouse)
    }

    @Test func disabledLeavesEventAlone() {
        let event = TestEvents.scroll(units: .pixel, wheel1: 5, wheel2: 3)
        let before = ScrollDeltas(event)
        #expect(!ScrollEventProcessor.process(event, settings: settings(enabled: false)))
        #expect(ScrollDeltas(event) == before)
    }

    @Test func nonHIDSourceIsLeftAlone() {
        let event = TestEvents.scroll(units: .pixel, wheel1: 5, wheel2: 3, hidSource: false)
        #expect(event.getIntegerValueField(.eventSourceStateID) != 1)
        let before = ScrollDeltas(event)
        #expect(!ScrollEventProcessor.process(event, settings: settings()))
        #expect(ScrollDeltas(event) == before)
    }

    @Test func hidSourceReadsBackAsOne() {
        let event = TestEvents.scroll(units: .pixel, wheel1: 1)
        #expect(event.getIntegerValueField(.eventSourceStateID) == 1)
    }

    @Test func nonScrollEventIsIgnored() {
        let event = CGEvent(
            mouseEventSource: CGEventSource(stateID: .hidSystemState),
            mouseType: .mouseMoved,
            mouseCursorPosition: .zero,
            mouseButton: .left
        )!
        #expect(!ScrollEventProcessor.process(event, settings: settings()))
    }

    @Test func systemNaturalMouseWantingNaturalIsLeftAlone() {
        let event = TestEvents.scroll(units: .line, wheel1: 5, wheel2: -3)
        let before = ScrollDeltas(event)
        #expect(!ScrollEventProcessor.process(event, settings: settings(mouse: true), systemNaturalScroll: { _ in true }))
        #expect(ScrollDeltas(event) == before)
    }

    @Test func systemNaturalMouseWantingNonNaturalIsInverted() {
        let event = TestEvents.scroll(units: .line, wheel1: 5, wheel2: -3)
        let before = ScrollDeltas(event)
        #expect(ScrollEventProcessor.process(event, settings: settings(mouse: false), systemNaturalScroll: { _ in true }))
        #expect(ScrollDeltas(event).isNegation(of: before))
    }

    @Test func systemNaturalTrackpadWantingNaturalIsLeftAlone() {
        let event = TestEvents.scroll(units: .pixel, wheel1: 5, wheel2: -3)
        let before = ScrollDeltas(event)
        #expect(!ScrollEventProcessor.process(event, settings: settings(trackpad: true), systemNaturalScroll: { _ in true }))
        #expect(ScrollDeltas(event) == before)
    }

    @Test func unreadableSystemSettingLeavesEventAlone() {
        let event = TestEvents.scroll(units: .pixel, wheel1: 5, wheel2: -3)
        let before = ScrollDeltas(event)
        #expect(!ScrollEventProcessor.process(event, settings: settings(trackpad: true), systemNaturalScroll: { _ in nil }))
        #expect(ScrollDeltas(event) == before)
    }

    @Test func systemSettingIsNotReadWhenNoDecisionIsNeeded() {
        var calls = 0
        let read: (CGEvent) -> Bool? = { _ in
            calls += 1
            return false
        }
        let scroll = TestEvents.scroll(units: .pixel, wheel1: 5)
        let nonHID = TestEvents.scroll(units: .pixel, wheel1: 5, hidSource: false)
        let move = CGEvent(
            mouseEventSource: CGEventSource(stateID: .hidSystemState),
            mouseType: .mouseMoved,
            mouseCursorPosition: .zero,
            mouseButton: .left
        )!

        _ = ScrollEventProcessor.process(scroll, settings: settings(enabled: false), systemNaturalScroll: read)
        _ = ScrollEventProcessor.process(nonHID, settings: settings(), systemNaturalScroll: read)
        _ = ScrollEventProcessor.process(move, settings: settings(), systemNaturalScroll: read)
        #expect(calls == 0)

        _ = ScrollEventProcessor.process(scroll, settings: settings(), systemNaturalScroll: read)
        #expect(calls == 1)
    }

    @Test func trackpadWantingNaturalIsInverted() {
        let event = TestEvents.scroll(units: .pixel, wheel1: 5, wheel2: -3)
        let before = ScrollDeltas(event)
        #expect(ScrollEventProcessor.process(event, settings: settings(trackpad: true)))
        #expect(ScrollDeltas(event).isNegation(of: before))
    }

    @Test func mouseWantingNonNaturalIsLeftAlone() {
        let event = TestEvents.scroll(units: .line, wheel1: 5, wheel2: -3)
        let before = ScrollDeltas(event)
        #expect(!ScrollEventProcessor.process(event, settings: settings(mouse: false)))
        #expect(ScrollDeltas(event) == before)
    }

    @Test func mouseWantingNaturalIsInverted() {
        let event = TestEvents.scroll(units: .line, wheel1: 5, wheel2: -3)
        let before = ScrollDeltas(event)
        #expect(ScrollEventProcessor.process(event, settings: settings(mouse: true)))
        #expect(ScrollDeltas(event).isNegation(of: before))
    }
}

@Suite struct ScrollPerformanceTests {
    @Test func processLatency() {
        let event = TestEvents.scroll(units: .pixel, wheel1: 5, wheel2: 3)
        let settings = ScrollSettings(isEnabled: true, trackpadNaturalScroll: true, mouseNaturalScroll: false)
        let clock = ContinuousClock()
        let iterations = 100_000
        var samples = [Int64]()
        samples.reserveCapacity(iterations)

        for _ in 0..<iterations {
            let d = clock.measure { ScrollEventProcessor.process(event, settings: settings) }
            samples.append(d.components.seconds * 1_000_000_000 + d.components.attoseconds / 1_000_000_000)
        }
        samples.sort()
        let p50 = samples[iterations / 2]
        let p99 = samples[iterations * 99 / 100]
        let max = samples[iterations - 1]
        print("process latency ns: p50=\(p50) p99=\(p99) max=\(max)")
        #expect(p99 < 1_000_000)
    }
}
