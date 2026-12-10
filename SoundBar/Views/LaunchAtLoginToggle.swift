import ServiceManagement
import SwiftUI

/// "Open at login" checkbox. Uses `SMAppService.mainApp` (macOS 13+): the app
/// registers itself as a login item, which then shows up in System Settings →
/// General → Login Items. No LaunchAgent plist needed.
///
/// Works best when the app lives in /Applications (see scripts/install.sh) —
/// the login item points at wherever the app was when it was registered.
struct LaunchAtLoginToggle: View {
    /// Read from the system each time the popover appears, because the user can
    /// also change it in System Settings.
    @State private var status = SMAppService.mainApp.status
    @State private var error: String?

    var body: some View {
        Toggle("Open at login", isOn: Binding(get: { status == .enabled }, set: setEnabled))
            .toggleStyle(.checkbox)
            .help(error ?? helpText)
            .onAppear { status = SMAppService.mainApp.status }
    }

    private var helpText: String {
        status == .requiresApproval
            ? "Allow SoundBar in System Settings → General → Login Items."
            : "Start SoundBar automatically when you log in."
    }

    private func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            error = nil
        } catch {
            self.error = "Couldn't change the login item: \(error.localizedDescription)"
        }
        status = SMAppService.mainApp.status
        if status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
    }
}
