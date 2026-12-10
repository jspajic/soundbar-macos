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

    /// `fields` is the whole state the value came from: some fields only make
    /// sense next to others (a bud's `00 01` battery depends on tag 2).
    static func describe(tag: UInt8, value v: [UInt8], in fields: [UInt8: [UInt8]] = [:]) -> String? {
        switch tag {
        case 1:  return "host device? (?)"
        case 2:  return v.first.map { $0 != 0 ? "both buds connected" : "one bud connected" }
        case 3:  return budBattery("left battery", v, fields)
        case 4:  return budBattery("right battery", v, fields)
        case 8:  return battery("case battery", v, missing: "buds out of case")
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

    private static func budBattery(_ name: String, _ v: [UInt8], _ fields: [UInt8: [UInt8]]) -> String? {
        guard Battery(tagValue: v) != nil else { return nil }
        if Battery.bud(v, bothBudsConnected: Battery.bothBudsConnected(in: fields)) == nil {
            return "\(name): not reported (bud not connected)"
        }
        return battery(name, v)
    }

    private static func battery(_ name: String, _ v: [UInt8], missing: String? = nil) -> String? {
        if let missing, let b = Battery(tagValue: v), b.isPlaceholder { return "\(name): not reported (\(missing))" }
        return Battery(tagValue: v).map { "\(name) \($0.level)%\($0.isCharging ? " ⚡︎" : "")" }
    }
}
