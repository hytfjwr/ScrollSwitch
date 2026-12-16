import AppKit
import Observation
import ScrollSwitchCore
import ServiceManagement
import os

@MainActor
@Observable
final class AppModel {
    private(set) var settings: ScrollSettings
    let engine: ScrollEngine
    private(set) var loginItemStatus: SMAppService.Status
    private(set) var loginItemError: String?

    @ObservationIgnored private let store: SettingsStore
    @ObservationIgnored private let permissionGuide = PermissionGuide()
    @ObservationIgnored private var wakeObserver: NSObjectProtocol?
    @ObservationIgnored private var terminateObserver: NSObjectProtocol?
    @ObservationIgnored private let logger = Logger(
        subsystem: "io.github.hytfjwr.ScrollSwitch",
        category: "app"
    )

    init() {
        let store = SettingsStore()
        let engine = ScrollEngine()
        let settings = store.load()
        self.store = store
        self.engine = engine
        self.settings = settings
        self.loginItemStatus = SMAppService.mainApp.status

        engine.apply(settings)
        // Ask once at launch; afterwards the user asks through the menu button.
        if engine.state == .waitingForPermission {
            engine.requestPermission()
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refresh()
            }
        }

        terminateObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.engine.shutdown()
            }
        }
    }

    func setEnabled(_ value: Bool) {
        update { $0.isEnabled = value }
    }

    func setTrackpadNaturalScroll(_ value: Bool) {
        update { $0.trackpadNaturalScroll = value }
    }

    func setMouseNaturalScroll(_ value: Bool) {
        update { $0.mouseNaturalScroll = value }
    }

    /// macOS shows the permission prompt only once per app, so later requests return
    /// without any UI. Open the settings and a panel that explains how to add the app.
    func requestPermission() {
        engine.requestPermission()
        guard engine.state == .waitingForPermission else { return }
        PermissionGuide.openSettings()
        permissionGuide.show(engine: engine)
    }

    func restart() {
        engine.restart()
    }

    /// Call when the menu opens and on wake from sleep.
    func refresh() {
        engine.refresh()
        loginItemStatus = SMAppService.mainApp.status
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginItemError = nil
        } catch {
            logger.error("login item change failed: \(error.localizedDescription, privacy: .public)")
            loginItemError = error.localizedDescription
        }
        loginItemStatus = SMAppService.mainApp.status
    }

    private func update(_ change: (inout ScrollSettings) -> Void) {
        var next = settings
        change(&next)
        settings = next
        store.save(next)
        engine.apply(next)
    }
}
