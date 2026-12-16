import AppKit
import ScrollSwitchCore
import SwiftUI

/// A small floating panel shown under the System Settings window that walks the user through
/// adding the app. On macOS 27.3 the list does not accept apps dropped from Finder (our own
/// measurement), so the app has to be added with the + button.
@MainActor
final class PermissionGuide {
    private var panel: NSPanel?
    private var placementTimer: Timer?

    func show(engine: ScrollEngine) {
        if let panel {
            panel.orderFrontRegardless()
            followSettingsWindow()
            return
        }
        let view = PermissionGuideView(engine: engine) { [weak self] in self?.close() }
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 230),
            styleMask: [.titled, .closable, .nonactivatingPanel, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        panel.title = "Allow ScrollSwitch"
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: view)
        placeFallback(panel)
        panel.orderFrontRegardless()
        self.panel = panel
        followSettingsWindow()
    }

    func close() {
        placementTimer?.invalidate()
        placementTimer = nil
        panel?.close()
        panel = nil
    }

    static func openSettings() {
        // On macOS 27.3 this anchor opens System & App Protection Override, where the
        // permission is listed (our own measurement).
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// System Settings takes a moment to open and the user may move it, so keep the panel
    /// under its window while the panel is visible. Window bounds need no extra permission.
    private func followSettingsWindow() {
        placementTimer?.invalidate()
        // The timer is not Sendable, so it is invalidated outside assumeIsolated.
        placementTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] timer in
            guard let guide = self else {
                timer.invalidate()
                return
            }
            MainActor.assumeIsolated {
                guide.updatePlacement()
            }
        }
    }

    private func updatePlacement() {
        guard let panel, let frame = Self.settingsWindowFrame() else { return }
        place(panel, near: frame)
    }

    private func place(_ panel: NSPanel, near settings: NSRect) {
        let size = panel.frame.size
        let screen = NSScreen.screens.first { $0.frame.intersects(settings) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        var origin = NSPoint(x: settings.minX, y: settings.minY - size.height - 8)
        if origin.y < visible.minY {
            // No room below: put it beside the window, aligned with the bottom of the list.
            origin.y = max(visible.minY, settings.minY)
            origin.x = settings.maxX + 8
            if origin.x + size.width > visible.maxX {
                origin.x = settings.minX - size.width - 8
            }
        }
        origin.x = min(max(origin.x, visible.minX), visible.maxX - size.width)
        if panel.frame.origin != origin {
            panel.setFrameOrigin(origin)
        }
    }

    private func placeFallback(_ panel: NSPanel) {
        guard let visible = NSScreen.main?.visibleFrame else { return }
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: visible.maxX - size.width - 24, y: visible.minY + 24))
    }

    /// The frontmost normal window of System Settings, in AppKit screen coordinates.
    private static func settingsWindowFrame() -> NSRect? {
        guard let app = NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.apple.systempreferences"
        ).first else { return nil }
        let pid = Int(app.processIdentifier)
        guard let windows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
        ) as? [[String: Any]] else { return nil }
        for info in windows {
            guard (info[kCGWindowOwnerPID as String] as? Int) == pid,
                  (info[kCGWindowLayer as String] as? Int) == 0,
                  let dict = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dict),
                  bounds.width > 200, bounds.height > 200
            else { continue }
            // Window bounds have a top-left origin on the primary display.
            guard let primary = NSScreen.screens.first else { return nil }
            return NSRect(
                x: bounds.minX,
                y: primary.frame.maxY - bounds.maxY,
                width: bounds.width,
                height: bounds.height
            )
        }
        return nil
    }
}

private struct PermissionGuideView: View {
    let engine: ScrollEngine
    let dismiss: () -> Void

    private let steps = [
        "Click + below the list and choose ScrollSwitch in Applications.",
        "Choose Override System Protections. Choose Apps is not enough, because ScrollSwitch adjusts scrolling in every app.",
        "Confirm each item with OK, then click Allow System & App Protection Override.",
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 40, height: 40)
                Text("ScrollSwitch only changes scroll direction and never reads what you type.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(index + 1)")
                        .font(.callout.monospacedDigit().weight(.semibold))
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(.quaternary))
                    Text(step)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack {
                Spacer()
                Button("Open System Settings") { PermissionGuide.openSettings() }
            }
        }
        .padding(18)
        .frame(width: 340)
        .onChange(of: engine.state) { _, state in
            if state != .waitingForPermission { dismiss() }
        }
    }
}
