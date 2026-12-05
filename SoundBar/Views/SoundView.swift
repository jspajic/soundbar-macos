import SwiftUI

/// Noise control: the four ambient modes as big tiles, plus the
/// noise-cancelling details when that mode is on.
struct SoundView: View {
    let controller: EarbudsController
    let state: DeviceState

    var body: some View {
        VStack(spacing: 12) {
            if let mode = state.soundMode {
                Card(title: "Noise control") {
                    HStack(spacing: 8) {
                        ForEach(AmbientMode.displayOrder, id: \.self) { ambient in
                            ModeTile(mode: ambient, isSelected: mode.ambient == ambient) {
                                controller.setAmbientMode(ambient)
                            }
                        }
                    }
                }

                if mode.ambient == .noiseCancelling {
                    noiseCancellingCard(mode)
                }
            } else {
                Card { Text("The earbuds didn't report their noise mode.").foregroundStyle(.secondary) }
            }

            Card {
                SettingToggle(title: Switch.windNoise.title,
                              subtitle: Switch.windNoise.subtitle,
                              isOn: state.switches[.windNoise]) { controller.setSwitch(.windNoise, $0) }
            }
        }
    }

    private func noiseCancellingCard(_ mode: SoundMode) -> some View {
        Card(title: "Noise cancelling") {
            Picker("Mode", selection: Binding(get: { mode.noiseCancelling },
                                              set: { controller.setNoiseCancellingMode($0) })) {
                ForEach(NoiseCancellingMode.allCases, id: \.self) { Text($0.title) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch mode.noiseCancelling {
            case .manual:
                StrengthSlider(level: mode.manualLevel) { controller.setManualLevel($0) }
            case .transportation:
                Picker("Transport", selection: Binding(get: { mode.transport },
                                                       set: { controller.setTransport($0) })) {
                    ForEach(TransportType.allCases, id: \.self) { t in
                        Label(t.title, systemImage: t.symbol)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
    }
}

/// One selectable ambient-mode tile.
private struct ModeTile: View {
    let mode: AmbientMode
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: mode.symbol)
                    .font(.system(size: 18, weight: .medium))
                    .frame(height: 22)
                Text(mode.shortTitle)
                    .font(.caption)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .foregroundStyle(isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .background(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.background.opacity(0.6)),
                        in: .rect(cornerRadius: 10))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(mode.title)
        .accessibilityLabel(mode.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .animation(.snappy(duration: 0.2), value: isSelected)
    }
}

/// Manual noise-cancelling strength 1–5. Sends only when you let go of the
/// slider, so dragging doesn't spam the earbuds.
private struct StrengthSlider: View {
    let level: UInt8
    let set: (UInt8) -> Void
    @State private var draft: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Strength")
                Spacer()
                Text("\(Int(draft ?? Double(level))) / 5").monospacedDigit().foregroundStyle(.secondary)
            }
            .font(.callout)
            Slider(value: Binding(get: { draft ?? Double(level) }, set: { draft = $0 }),
                   in: 1...5, step: 1) { editing in
                if !editing, let d = draft {
                    set(UInt8(d))
                    draft = nil
                }
            }
            .controlSize(.small)
        }
    }
}
