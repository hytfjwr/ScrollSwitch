import CoreGraphics
import Foundation

/// Isolates tap operations from the engine so tests can substitute a fake.
@MainActor
public protocol ScrollEventTapping: AnyObject {
    /// True when installed and the system reports the tap as enabled.
    var isEnabled: Bool { get }
    var settings: ScrollSettings { get set }
    var onDisabled: (@MainActor () -> Void)? { get set }

    func install() -> Bool
    func reenable()
    func uninstall()
}

/// What the C callback receives as `userInfo`. It refers to the tap weakly so that a tap
/// released without `uninstall()` is never dereferenced as freed memory.
@MainActor
private final class TapContext {
    weak var tap: ScrollEventTap?

    init(tap: ScrollEventTap) {
        self.tap = tap
    }
}

/// Call `uninstall()` when done with the tap. If the tap is released without it, the
/// callback sees the weak reference become nil and passes events through unchanged, but
/// the mach port and its context stay alive because `deinit` cannot touch main-actor state.
@MainActor
public final class ScrollEventTap: ScrollEventTapping {
    public var settings: ScrollSettings = .defaults
    public var onDisabled: (@MainActor () -> Void)?

    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    /// Holds one retain on the context for as long as the port can call back.
    private var context: Unmanaged<TapContext>?
    private var disabledNotificationPending = false
    /// Bumped on uninstall so a notification scheduled for an older port is dropped.
    private var generation = 0

    /// Scroll-wheel events only; nothing else is subscribed.
    public nonisolated static let eventMask: CGEventMask = 1 << CGEventType.scrollWheel.rawValue

    public init() {}

    public var isEnabled: Bool {
        guard let port else { return false }
        return CGEvent.tapIsEnabled(tap: port)
    }

    public func install() -> Bool {
        if port != nil {
            if isEnabled { return true }
            uninstall()
        }

        let context = Unmanaged.passRetained(TapContext(tap: self))
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: Self.eventMask,
            callback: scrollTapCallback,
            userInfo: context.toOpaque()
        ) else {
            context.release()
            return false
        }

        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
            CFMachPortInvalidate(port)
            context.release()
            return false
        }
        // Only the main run loop is used, so the callback always runs on the main thread.
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)

        guard CGEvent.tapIsEnabled(tap: port) else {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            CFMachPortInvalidate(port)
            context.release()
            return false
        }

        self.port = port
        self.source = source
        self.context = context
        return true
    }

    public func reenable() {
        guard let port else { return }
        CGEvent.tapEnable(tap: port, enable: true)
    }

    public func uninstall() {
        guard let port else { return }
        CGEvent.tapEnable(tap: port, enable: false)
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        CFMachPortInvalidate(port)
        // Released only after the port is invalidated, so no callback can still use it.
        context?.release()
        self.context = nil
        disabledNotificationPending = false
        generation &+= 1
        self.source = nil
        self.port = nil
    }

    /// Deferred so the engine never invalidates or rebuilds this port from inside its own callback.
    private func scheduleDisabledNotification() {
        guard !disabledNotificationPending else { return }
        disabledNotificationPending = true
        let scheduledGeneration = generation
        RunLoop.main.perform(inModes: [.common]) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.generation == scheduledGeneration, self.port != nil else { return }
                self.disabledNotificationPending = false
                self.onDisabled?()
            }
        }
    }

    fileprivate func handle(type: CGEventType, event: CGEvent) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            scheduleDisabledNotification()
        case .scrollWheel:
            ScrollEventProcessor.process(event, settings: settings)
        default:
            break
        }
    }
}

private func scrollTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    if let userInfo {
        let context = Unmanaged<TapContext>.fromOpaque(userInfo).takeUnretainedValue()
        // The event never leaves the main thread, which is where this callback runs.
        nonisolated(unsafe) let event = event
        MainActor.assumeIsolated {
            context.tap?.handle(type: type, event: event)
        }
    }
    return Unmanaged.passUnretained(event)
}
