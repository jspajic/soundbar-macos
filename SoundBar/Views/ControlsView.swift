import SwiftUI

/// Touch controls: what each gesture does on each earbud, plus sensitivity and
/// the lock.
struct ControlsView: View {
    let controller: EarbudsController
    let state: DeviceState

    var body: some View {
        VStack(spacing: 12) {
            Card(title: "Gestures") {
                Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 8) {
                    GridRow {
                        Text("")
                        Label("Left", systemImage: "earbud.left")
                        Label("Right", systemImage: "earbud.right")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    ForEach(Gesture.allCases, id: \.self) { gesture in
                        GridRow {
                            Text(gesture.title).font(.callout)
                            actionPicker(ButtonKey(side: .left, gesture: gesture))
                            actionPicker(ButtonKey(side: .right, gesture: gesture))
                        }
                    }
                }
                Text("Swipes are fixed to volume up / down.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Card(title: "Touch") {
                if let sensitivity = state.touchSensitivity {
                    HStack {
                        Text("Sensitivity")
                        Spacer()
                        Picker("Sensitivity", selection: Binding(get: { sensitivity },
                                                                 set: { controller.setTouchSensitivity($0) })) {
                            ForEach(TouchSensitivity.allCases, id: \.self) { Text($0.title) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize()
                    }
                }
                SettingToggle(title: Switch.touchLock.title,
                              isOn: state.switches[.touchLock]) { controller.setSwitch(.touchLock, $0) }
            }
        }
    }

    @ViewBuilder
    private func actionPicker(_ key: ButtonKey) -> some View {
        if let action = state.buttons[key] {
            Picker(key.gesture.title, selection: Binding(get: { action },
                                                         set: { controller.setButton(key, $0) })) {
                ForEach(key.gesture.availableActions, id: \.self) { Text($0.title) }
            }
            .labelsHidden()
            .controlSize(.small)
        } else {
            Text("—").foregroundStyle(.tertiary)
        }
    }
}
