import SwiftUI

@main
struct ScrollSwitchApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        MenuBarExtra("ScrollSwitch", systemImage: "arrow.up.arrow.down") {
            MenuContent(model: model)
        }
    }
}
