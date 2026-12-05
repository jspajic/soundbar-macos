import SwiftUI

/// A rounded "card" grouping related controls — the building block of every tab.
struct Card<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
            }
            content
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
    }
}

/// Battery ring with an SF Symbol in the middle and the percentage below.
struct BatteryRing: View {
    let symbol: String
    let label: String
    let battery: Battery?
    /// Last known value rather than a live one: drawn dimmed.
    var isStale = false

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Circle().stroke(.quaternary, lineWidth: 4)
                if let battery {
                    Circle()
                        .trim(from: 0, to: CGFloat(battery.level) / 100)
                        .stroke(battery.color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.easeOut, value: battery.level)
                }
                Image(systemName: symbol)
                    .font(.system(size: 15))
                    .foregroundStyle(battery == nil ? .tertiary : .primary)
            }
            .frame(width: 44, height: 44)
            .opacity(isStale ? 0.45 : 1)

            HStack(spacing: 2) {
                if battery?.isCharging == true {
                    Image(systemName: "bolt.fill").foregroundStyle(.yellow)
                }
                Text(battery.map { "\($0.level)%" } ?? "—")
                    .monospacedDigit()
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(isStale ? .secondary : .primary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) battery \(battery.map { "\($0.level) percent" } ?? "unknown")")
    }
}

/// A toggle row with an optional explanation underneath.
struct SettingToggle: View {
    let title: String
    var subtitle: String?
    let isOn: Bool?
    let set: (Bool) -> Void

    var body: some View {
        Toggle(isOn: Binding(get: { isOn ?? false }, set: set)) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(.secondary)
                }
                if isOn == nil, subtitle == nil {
                    Text("Current setting not reported").font(.caption).foregroundStyle(.tertiary)
                }
            }
        }
        .toggleStyle(.switch)
        .controlSize(.small)
    }
}

/// Placeholder shown in a tab while there's no state yet.
struct NotConnectedView: View {
    var body: some View {
        ContentUnavailableView(
            "Not connected",
            systemImage: "earbuds",
            description: Text("Settings appear once the earbuds are connected."))
    }
}
