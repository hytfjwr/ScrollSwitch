import CoreGraphics

@MainActor
public protocol PermissionChecking {
    func isGranted() -> Bool
    func request()
}

/// Uses the PostEvent access class, which is the one that covers taps that modify events.
public struct PostEventPermission: PermissionChecking {
    public init() {}

    public func isGranted() -> Bool {
        CGPreflightPostEventAccess()
    }

    public func request() {
        _ = CGRequestPostEventAccess()
    }
}
