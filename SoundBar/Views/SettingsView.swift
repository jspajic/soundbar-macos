import SwiftUI

/// Everything else: audio extras, behaviour, prompt sounds, device info.
struct SettingsView: View {
    let controller: EarbudsController
    let state: DeviceState
    @AppStorage(ChangeAlertPreference.defaultsKey) private var alertPreference = ChangeAlertPreference.external

    var body: some View {
        VStack(spacing: 12) {
            Card(title: "Audio") {
                toggles([.soundField, .ldac, .easyChat])
            }

            Card(title: "Behaviour") {
                toggles([.wearDetection, .multipoint])
                if let autoOff = state.autoPowerOff {
                    HStack {
                        Text("Auto power-off")
                        Spacer()
                        Picker("Auto power-off", selection: Binding(get: { autoOff },
                                                                    set: { controller.setAutoPowerOff($0) })) {
                            ForEach(AutoPowerOff.allCases, id: \.self) { Text($0.title) }
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .fixedSize()
                    }
                }
            }

            Card(title: "Sounds") {
                toggles([.touchTone, .wearingTone, .lowBatteryPrompt])
            }

            Card(title: "Alerts") {
                HStack {
                    Text("Show changes on screen")
                    Spacer()
                    Picker("Show changes on screen", selection: $alertPreference) {
                        ForEach(ChangeAlertPreference.allCases, id: \.self) { Text($0.title) }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .fixedSize()
                    .onChange(of: alertPreference) { _, new in
                        if new != .off { ChangeHUD.shared.show(.sample) }  // preview
                    }
                }
                Text("A short alert when the earbuds connect or disconnect, and when noise control or a setting changes — e.g. when you switch modes by tapping an earbud.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Card(title: "About") {
                info("Firmware", firmware)
                info("Case firmware", state.caseFirmware ?? "—")
                info("Serial number", state.serialNumber ?? "—")
            }
        }
    }

    private func toggles(_ switches: [Switch]) -> some View {
        ForEach(switches, id: \.self) { s in
            SettingToggle(title: s.title, subtitle: s.subtitle, isOn: state.switches[s]) {
                controller.setSwitch(s, $0)
            }
        }
    }

    private var firmware: String {
        switch (state.leftFirmware, state.rightFirmware) {
        case let (l?, r?) where l == r: l
        case let (l?, r?): "L \(l) · R \(r)"
        case let (l?, nil): "L \(l)"
        case let (nil, r?): "R \(r)"
        default: "—"
        }
    }

    private func info(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit().textSelection(.enabled)
        }
        .font(.callout)
    }
}
