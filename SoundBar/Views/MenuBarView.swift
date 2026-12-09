import SwiftUI

/// The popover that opens from the menu-bar icon.
///
///   ┌ header: name · status · refresh ──────┐
///   │ battery rings  L  R  case             │
///   │ [ Sound | EQ | Controls | Settings ]  │
///   │ tab content (scrolls)                 │
///   └ footer: developer · login · quit ─────┘
struct MenuBarView: View {
    let controller: EarbudsController

    enum Tab: String, CaseIterable {
        case sound = "Sound", eq = "EQ", controls = "Controls", settings = "Settings"
    }

    @State private var tab: Tab = Tab.allCases.first {
        $0.rawValue.caseInsensitiveCompare(Demo.initialTab ?? "") == .orderedSame
    } ?? .sound
    @State private var showDeveloper = false

    var body: some View {
        VStack(spacing: 12) {
            header
            batteries
            if let warning = controller.warning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if showDeveloper {
                DeveloperView(controller: controller)
            } else {
                Picker("Section", selection: $tab) {
                    ForEach(Tab.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                ScrollView {
                    Group {
                        if let state = controller.state, controller.status == .connected {
                            switch tab {
                            case .sound: SoundView(controller: controller, state: state)
                            case .eq: EQView(controller: controller, state: state)
                            case .controls: ControlsView(controller: controller, state: state)
                            case .settings: SettingsView(controller: controller, state: state)
                            }
                        } else {
                            NotConnectedView().padding(.top, 40)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .frame(height: 380)
                .scrollIndicators(.never)
            }

            footer
        }
        .padding(14)
        .frame(width: 360)
        // Fresh battery numbers whenever the menu opens.
        .onAppear { if controller.status == .connected { controller.refresh() } }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "earbuds")
                .font(.title2)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 1) {
                Text(controller.deviceName ?? "Soundcore earbuds")
                    .font(.headline)
                    .lineLimit(1)
                statusLine
            }
            Spacer()
            Button {
                if controller.status == .connected { controller.refresh() } else { controller.connect() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .help(controller.status == .connected ? "Refresh" : "Connect")
            .disabled(controller.status == .connecting || controller.status == .noPairedDevice)
        }
    }

    @ViewBuilder private var statusLine: some View {
        switch controller.status {
        case .connected:
            Label("Connected", systemImage: "circle.fill")
                .foregroundStyle(.green)
        case .connecting:
            HStack(spacing: 4) { ProgressView().controlSize(.mini); Text("Connecting…") }
                .foregroundStyle(.secondary)
        case .earbudsAway:
            Text("Not connected to this Mac").foregroundStyle(.secondary)
        case .noPairedDevice:
            Text("Pair your earbuds in System Settings").foregroundStyle(.secondary)
        case .failed(let message):
            Text(message).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var batteries: some View {
        let s = controller.status == .connected ? controller.state : nil
        return HStack {
            Spacer()
            BatteryRing(symbol: "earbud.left", label: "Left", battery: s?.leftBattery)
            Spacer()
            BatteryRing(symbol: "earbud.right", label: "Right", battery: s?.rightBattery)
            Spacer()
            caseRing(s)
            Spacer()
        }
        .labelStyle(.titleAndIcon)
        .font(.caption)
    }

    /// Live value when a bud is in the case; otherwise the last reading, dimmed.
    @ViewBuilder
    private func caseRing(_ s: DeviceState?) -> some View {
        if s?.caseBattery == nil, s != nil, let last = controller.lastCaseBattery {
            BatteryRing(symbol: "earbuds.case", label: "Case",
                        battery: Battery(level: last.level), isStale: true)
                .help("Last reading, \(last.date.formatted(.relative(presentation: .named))). "
                      + "The case only reports its battery while a bud is inside it.")
        } else {
            BatteryRing(symbol: "earbuds.case", label: "Case", battery: s?.caseBattery)
                .help(s != nil && s?.caseBattery == nil
                      ? "Put a bud in the case to read its battery." : "")
        }
    }

    private var footer: some View {
        HStack {
            Toggle(isOn: $showDeveloper) {
                Image(systemName: "hammer")
            }
            .toggleStyle(.button)
            .buttonStyle(.borderless)
            .help("Developer log")

            Spacer()

            LaunchAtLoginToggle()

            Spacer()

            Button("Quit SoundBar") { NSApplication.shared.terminate(nil) }
                .buttonStyle(.borderless)
                .keyboardShortcut("q")
        }
        .font(.callout)
        .foregroundStyle(.secondary)
    }
}

#Preview {
    MenuBarView(controller: EarbudsController(autoStart: false))
}
