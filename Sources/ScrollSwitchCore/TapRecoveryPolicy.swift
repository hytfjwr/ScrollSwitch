import Foundation

/// Stops re-enabling an event tap that keeps getting disabled in a short time.
public struct TapRecoveryPolicy: Sendable {
    public let maxReenables: Int
    public let window: TimeInterval
    private var timestamps: [TimeInterval] = []

    public init(maxReenables: Int = 5, window: TimeInterval = 30) {
        self.maxReenables = maxReenables
        self.window = window
    }

    public mutating func shouldReenable(at now: TimeInterval) -> Bool {
        timestamps.removeAll { now - $0 >= window }
        guard timestamps.count < maxReenables else { return false }
        timestamps.append(now)
        return true
    }

    public mutating func reset() {
        timestamps.removeAll()
    }
}
