import Foundation

/// When to show the on-screen alert for a changed setting.
enum ChangeAlertPreference: String, CaseIterable {
    case off
    /// Changes made on the earbuds (tap / press) or from another device.
    case external
    /// Also changes made in SoundBar's own popover.
    case all

    static let defaultsKey = "changeAlerts"

    static var current: ChangeAlertPreference {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(Self.init(rawValue:)) ?? .external
    }

    var title: String {
        switch self {
        case .off: "Off"
        case .external: "From earbuds"
        case .all: "All changes"
        }
    }
}

/// One alert: "Noise control → Transparency", "Multipoint → On", …
struct ChangeAlert: Equatable {
    var symbol: String
    var label: String
    var value: String
    /// Optional small line under the value, e.g. battery levels.
    var detail: String?
    /// Optional strength meter, e.g. noise-cancelling level 3 of 5.
    var level: (current: Int, max: Int)?

    static func == (a: Self, b: Self) -> Bool {
        a.symbol == b.symbol && a.label == b.label && a.value == b.value && a.detail == b.detail
            && a.level?.current == b.level?.current && a.level?.max == b.level?.max
    }

    /// What's worth announcing between two states, most important first.
    /// Fields either side doesn't know about are ignored.
    static func changes(from old: DeviceState, to new: DeviceState) -> [ChangeAlert] {
        var alerts: [ChangeAlert] = []

        if let o = old.soundMode, let n = new.soundMode, soundModeDiffers(o, n) {
            alerts.append(soundMode(n))
        }
        for s in Switch.allCases {
            if let o = old.switches[s], let n = new.switches[s], o != n {
                alerts.append(ChangeAlert(symbol: s.alertSymbol, label: s.title, value: n ? "On" : "Off"))
            }
        }
        if let o = old.eqPreset, let n = new.eqPreset, o != n {
            alerts.append(ChangeAlert(symbol: "slider.vertical.3", label: "Equalizer", value: n.title))
        }
        return alerts
    }

    /// Only the parts that matter for the current mode: the earbuds report a
    /// manual level even in Normal / Adaptive, and it drifts there.
    private static func soundModeDiffers(_ o: SoundMode, _ n: SoundMode) -> Bool {
        if o.ambient != n.ambient { return true }
        guard n.ambient == .noiseCancelling else { return false }
        if o.noiseCancelling != n.noiseCancelling { return true }
        return n.noiseCancelling == .manual
            ? o.manualLevel != n.manualLevel
            : o.transport != n.transport
    }

    static func soundMode(_ m: SoundMode) -> ChangeAlert {
        var alert = ChangeAlert(symbol: m.ambient.symbol, label: "Noise control", value: m.ambient.title)
        if m.ambient == .noiseCancelling {
            switch m.noiseCancelling {
            case .manual:
                alert.level = (Int(m.manualLevel), Int(SoundMode.levelRange.upperBound))
            case .transportation:
                alert.symbol = m.transport.symbol
                alert.value = "Noise Cancelling · \(m.transport.title)"
            }
        }
        return alert
    }

    static func connected(_ name: String?, state: DeviceState?) -> ChangeAlert {
        let parts = [("L", state?.leftBattery), ("R", state?.rightBattery), ("Case", state?.caseBattery)]
            .compactMap { label, battery in battery.map { "\(label) \($0.level)%" } }
        return ChangeAlert(symbol: "earbuds", label: name ?? "Earbuds", value: "Connected",
                           detail: parts.isEmpty ? nil : parts.joined(separator: " · "))
    }

    static func disconnected(_ name: String?) -> ChangeAlert {
        ChangeAlert(symbol: "earbuds", label: name ?? "Earbuds", value: "Disconnected")
    }

    /// Shown when the user picks an alert option, so they see what it looks like.
    static let sample = soundMode(SoundMode(ambient: .noiseCancelling, noiseCancelling: .manual,
                                            manualLevel: 3, transport: .airplane))
}

private extension Switch {
    var alertSymbol: String {
        switch self {
        case .touchTone, .wearingTone, .lowBatteryPrompt: "bell"
        case .touchLock: "lock"
        case .ldac: "hifispeaker"
        case .multipoint: "laptopcomputer.and.iphone"
        case .wearDetection: "ear"
        case .windNoise: "wind"
        case .easyChat: "bubble.left.and.bubble.right"
        case .soundField: "airpodspro"
        }
    }
}
