import Foundation

/// Human-readable meaning of a state-packet field, for the developer log.
///
/// Meanings were confirmed on real Liberty 5 Pro hardware in OpenSCQ30 PR #414
/// (change one setting → diff the state, same as our own method). Fields still
/// marked "(?)" have not been confirmed by anyone; unknown tags return nil.
///
/// The app itself uses the typed `DeviceState` parser; this is only for reading
/// raw dumps.
nonisolated enum StateFieldNames {

    static func describe(tag: UInt8, value v: [UInt8]) -> String? {
        switch tag {
        case 1:  return "host device? (?)"
        case 2:  return "both buds connected? (?)"
        case 3:  return battery("left battery", v)
        case 4:  return battery("right battery", v)
        case 8:
            if let b = Battery(tagValue: v), b.isCasePlaceholder { return "case battery: not reported (buds out of case)" }
            return battery("case battery", v)
        case 5:  return "left firmware"
        case 6:  return "right firmware"
        case 7:  return "serial number (model code + Bluetooth address)"
        case 9:  return "case firmware"
        case 11: return EQPreset(tagValue: v).map { "EQ preset: \($0)" }
        case 12: return "custom EQ (8 × Float32 dB)"
        case 13...20:
            let side = tag % 2 == 1 ? "left" : "right"
            let gesture = ["single tap", "double tap", "triple tap", "long press"][Int(tag - 13) / 2]
            let action = v.first.flatMap(ButtonAction.init(rawValue:)).map { "\($0)" } ?? "?"
            return "\(gesture), \(side): \(action)"
        case 21, 22: return "swipe (fixed: volume up)"
        case 23, 24: return "swipe (fixed: volume down)"
        case 25:
            guard v.count >= 2 else { return nil }
            return AutoPowerOff(enabled: v[0] != 0, index: v[1]).map { "auto power-off: \($0)" }
        case 27: return "feature flags (byte 0 bit 0x04 = LDAC, byte 1 bit 0x40 = Easy Chat)"
        case 36:
            guard let mode = v.first.flatMap(AmbientMode.init(rawValue:)) else { return nil }
            let nc = v.count > 1 ? NoiseCancellingMode(rawValue: v[1]).map { "\($0)" } ?? "?" : "?"
            return "sound mode: \(mode), noise-cancelling mode: \(nc)"
        case 37: return v.first.map { "manual noise-cancelling level: \($0)/5" }
        case 38: return v.first.flatMap(TransportType.init(rawValue:)).map { "transport: \($0)" }
        case 58: return v.first.flatMap(TouchSensitivity.init(rawValue:)).map { "touch sensitivity: \($0)" }
        default: return nil
        }
    }

    private static func battery(_ name: String, _ v: [UInt8]) -> String? {
        Battery(tagValue: v).map { "\(name) \($0.level)%\($0.isCharging ? " ⚡︎" : "")" }
    }
}
