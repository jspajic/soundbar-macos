import SwiftUI

/// Equalizer: shows the active preset and an 8-band custom curve you can drag.
/// Nothing is sent until you press Apply (each EQ write is a 123-byte message,
/// so we don't send one per drag step).
struct EQView: View {
    let controller: EarbudsController
    let state: DeviceState

    /// Local edits not yet applied. nil = showing what the earbuds report.
    @State private var draft: [Float]?

    private var current: [Float] { state.customEQ ?? Array(repeating: 0, count: 8) }
    private var shown: [Float] { draft ?? current }

    var body: some View {
        VStack(spacing: 12) {
            Card(title: "Preset") {
                HStack {
                    Text(state.eqPreset?.title ?? "Unknown")
                        .font(.title3.weight(.semibold))
                    Spacer()
                }
                Text("Presets can be picked in the Soundcore app for now. Applying a custom curve below switches to “Custom”.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Card(title: "Custom curve") {
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(0..<8, id: \.self) { band in
                        EQBand(gain: shown[band],
                               frequency: Commands.eqFrequencies[band]) { newGain in
                            var d = shown
                            d[band] = newGain
                            draft = d
                        }
                    }
                }
                .frame(height: 170)

                HStack {
                    Button("Flat") { draft = Array(repeating: 0, count: 8) }
                    if draft != nil {
                        Button("Revert") { draft = nil }
                    }
                    Spacer()
                    Button("Apply") {
                        if let draft { controller.setCustomEQ(draft) }
                        draft = nil
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(draft == nil || draft == current)
                }
                .controlSize(.small)
            }
        }
    }
}

/// One vertical band: drag up/down to change the gain in 0.5 dB steps.
private struct EQBand: View {
    let gain: Float
    let frequency: Float
    let set: (Float) -> Void

    private let range = Commands.eqGainRange

    var body: some View {
        VStack(spacing: 4) {
            Text(String(format: "%+.1f", gain))
                .font(.system(size: 9, weight: .medium).monospacedDigit())
                .foregroundStyle(gain == 0 ? .secondary : .primary)

            GeometryReader { geo in
                let h = geo.size.height
                let mid = h / 2
                let y = mid - CGFloat(gain / range.upperBound) * mid
                ZStack(alignment: .top) {
                    Capsule().fill(.quaternary).frame(width: 6)
                    // Fill from the 0 dB line to the current gain.
                    Capsule()
                        .fill(.tint)
                        .frame(width: 6, height: abs(y - mid))
                        .offset(y: min(y, mid))
                    Circle()
                        .fill(.white)
                        .shadow(radius: 1)
                        .frame(width: 14, height: 14)
                        .offset(y: y - 7)
                }
                .frame(maxWidth: .infinity)
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    let fraction = Float((mid - drag.location.y) / mid)   // -1 … 1
                    let raw = (fraction * range.upperBound).clamped(to: range)
                    set((raw * 2).rounded() / 2)                          // 0.5 dB steps
                })
            }

            Text(frequency >= 1000 ? "\(Int(frequency / 1000))k" : "\(Int(frequency))")
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement()
        .accessibilityLabel("\(Int(frequency)) hertz")
        .accessibilityValue(String(format: "%+.1f decibels", gain))
        .accessibilityAdjustableAction { direction in
            let step: Float = direction == .increment ? 0.5 : -0.5
            set((gain + step).clamped(to: range))
        }
    }
}
