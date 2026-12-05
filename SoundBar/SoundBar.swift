import SwiftUI

@main struct SoundBar: App {
    /// Owned by the App (not a view) so the Bluetooth connection survives the
    /// popover being closed — SwiftUI may throw the popover's views away.
    @State private var controller = EarbudsController()

    var body: some Scene {
        // An icon in the menu bar. `.window` style = clicking it opens a
        // popover panel with our SwiftUI view, instead of a plain menu.
        MenuBarExtra("SoundBar", systemImage: "earbuds") {
            MenuBarView(controller: controller)
        }
        .menuBarExtraStyle(.window)
    }
}
