import AppKit
import SwiftUI

@main
struct ScrollSwitchApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            MenuContent(model: model)
        } label: {
            Image(nsImage: Self.menuBarIcon())
        }
    }

    /// A template image so macOS tints it for light and dark menu bars. Falls back to an
    /// SF Symbol when the bundle resource is missing (for example under `swift run`).
    private static func menuBarIcon() -> NSImage {
        let image = Bundle.main.image(forResource: "MenuBarIcon")
            ?? NSImage(systemSymbolName: "arrow.up.arrow.down", accessibilityDescription: nil)
            ?? NSImage()
        image.isTemplate = true
        image.accessibilityDescription = "ScrollSwitch"
        return image
    }
}
