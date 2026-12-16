import AppKit
import ScrollSwitchCore
import ServiceManagement
import SwiftUI

struct MenuContent: View {
    let model: AppModel

    var body: some View {
        Group {
            Toggle("Enable ScrollSwitch", isOn: Binding(
                get: { model.settings.isEnabled },
                set: { model.setEnabled($0) }
            ))
            // Attached to one item only: modifiers on a Group apply to every child.
            .onAppear { model.refresh() }

            Divider()

            Toggle("Natural Scrolling for Trackpad", isOn: Binding(
                get: { model.settings.trackpadNaturalScroll },
                set: { model.setTrackpadNaturalScroll($0) }
            ))
            Toggle("Natural Scrolling for Mouse", isOn: Binding(
                get: { model.settings.mouseNaturalScroll },
                set: { model.setMouseNaturalScroll($0) }
            ))

            Divider()

            Text(statusText)
            if model.engine.state == .waitingForPermission {
                Button("Grant Permission…") { model.requestPermission() }
                Text("Allow ScrollSwitch in System Settings › Privacy & Security")
            }
            if model.engine.state == .failed {
                Button("Restart") { model.restart() }
            }

            Divider()

            Toggle("Launch at Login", isOn: Binding(
                get: { launchAtLoginIsOn },
                set: { model.setLaunchAtLogin($0) }
            ))
            if let message = model.loginItemError {
                Text(message)
            }
            if model.loginItemStatus == .requiresApproval {
                Button("Approve in Login Items Settings…") {
                    SMAppService.openSystemSettingsLoginItems()
                }
            }

            Divider()

            Button("About ScrollSwitch") {
                NSApp.activate()
                NSApp.orderFrontStandardAboutPanel(nil)
            }
            Button("Quit ScrollSwitch") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
    }

    private var statusText: String {
        switch model.engine.state {
        case .running: "Status: Active"
        case .disabled: "Status: Off"
        case .waitingForPermission: "Status: Permission required"
        case .failed:
            switch model.engine.failureReason {
            case .repeatedInterruptions: "Status: Stopped after repeated interruptions"
            case .tapUnavailable, nil: "Status: Could not start"
            }
        }
    }

    private var launchAtLoginIsOn: Bool {
        model.loginItemStatus == .enabled || model.loginItemStatus == .requiresApproval
    }
}
