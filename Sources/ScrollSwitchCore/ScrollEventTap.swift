import CoreGraphics
import Foundation

/// Isolates tap operations from the engine so tests can substitute a fake.
@MainActor
public protocol ScrollEventTapping: AnyObject {
    var isInstalled: Bool { get }
    /// True when installed and the system reports the tap as enabled.
    var isEnabled: Bool { get }
    var settings: ScrollSettings { get set }
    var onDisabled: (@MainActor () -> Void)? { get set }

    func install() -> Bool
    func reenable()
    func uninstall()
}

/// The owner must call `uninstall()` before releasing the tap. `deinit` cannot touch
/// main-actor state, so it does not clean up.
@MainActor
public final class ScrollEventTap: ScrollEventTapping {
    public var settings: ScrollSettings = .defaults
    public var onDisabled: (@MainActor () -> Void)?

    private var port: CFMachPort?
    private var source: CFRunLoopSource?

    public init() {}

    public var isInstalled: Bool { port != nil }

    public var isEnabled: Bool {
        guard let port else { return false }
        return CGEvent.tapIsEnabled(tap: port)
    }

    public func install() -> Bool {
        if port != nil { return true }

        let mask: CGEventMask = 1 << CGEventType.scrollWheel.rawValue
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: scrollTapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        // Only the main run loop is used, so the callback always runs on the main thread.
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        self.port = port
        self.source = source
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
        self.source = nil
        self.port = nil
    }

    fileprivate func handle(type: CGEventType, event: CGEvent) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            onDisabled?()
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
        let tap = Unmanaged<ScrollEventTap>.fromOpaque(userInfo).takeUnretainedValue()
        // The event never leaves the main thread, which is where this callback runs.
        nonisolated(unsafe) let event = event
        MainActor.assumeIsolated {
            tap.handle(type: type, event: event)
        }
    }
    return Unmanaged.passUnretained(event)
}
