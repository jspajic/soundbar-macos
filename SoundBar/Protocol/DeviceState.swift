import Foundation

// The Liberty 5 Pro's settings as Swift types, plus the parser that fills them
// from the `01 01` state packet.
//
// Source of truth: OpenSCQ30 PR #414 (model "D1203" = Liberty 5 Pro), where two
// testers confirmed each tag on real hardware by changing one setting and
// diffing the state — the same method we started with. Our own capture
// (Fixtures/state-fw05.54-normal-mode.hex) matches that map.
//
// Every field is Optional: nil means "the earbuds didn't report it". Firmware
// versions differ (e.g. 05.40 has no tag 58), so the UI hides what's missing
// instead of showing a made-up default.

// MARK: - Sound mode (tags 36/37/38, written with 06 81)

nonisolated enum AmbientMode: UInt8, CaseIterable, Sendable {
    case noiseCancelling = 0
    case transparency = 1
    case normal = 2
    case adaptive = 3
}

nonisolated enum NoiseCancellingMode: UInt8, CaseIterable, Sendable {
    case manual = 0
    case transportation = 2
}

nonisolated enum TransportType: UInt8, CaseIterable, Sendable {
    case airplane = 0
    case car = 1
}

/// The four sound-mode settings travel together: the earbuds only accept one
/// combined 7-byte `06 81` payload, so changing any one means re-sending all.
nonisolated struct SoundMode: Equatable, Sendable {
    var ambient: AmbientMode
    var noiseCancelling: NoiseCancellingMode
    /// Manual noise-cancelling strength, 1...5.
    var manualLevel: UInt8
    var transport: TransportType

    static let levelRange: ClosedRange<UInt8> = 1...5
}

// MARK: - Buttons (tags 13–20, written with 04 8c)

nonisolated enum EarSide: UInt8, CaseIterable, Sendable {
    case left = 0
    case right = 1
}

nonisolated enum Gesture: CaseIterable, Sendable {
    case singleTap, doubleTap, tripleTap, longPress

    /// The two bytes that identify the gesture in a `04 8c` write
    /// (bytes 1 and 3 of the payload). Byte 3 is also the "fixed" second byte
    /// of the gesture's state tag.
    var wireID: (b1: UInt8, b3: UInt8) {
        switch self {
        case .singleTap: (2, 15)
        case .doubleTap: (0, 6)
        case .tripleTap: (5, 15)
        case .longPress: (1, 4)
        }
    }

    /// State tags come in left/right pairs: single 13/14, double 15/16, …
    func stateTag(_ side: EarSide) -> UInt8 {
        let base: UInt8 = switch self {
        case .singleTap: 13
        case .doubleTap: 15
        case .tripleTap: 17
        case .longPress: 19
        }
        return base + side.rawValue
    }

    /// The official app offers fewer actions for a single tap.
    var availableActions: [ButtonAction] {
        self == .singleTap ? ButtonAction.singleTapActions : ButtonAction.allCases
    }
}

nonisolated enum ButtonAction: UInt8, CaseIterable, Sendable {
    case volumeUp = 0
    case volumeDown = 1
    case previousTrack = 2
    case nextTrack = 3
    case noiseControl = 4          // cycles the ambient sound modes
    case voiceAssistant = 5        // Siri / system assistant
    case playPause = 6
    case aiTranslation = 10
    case ankerVoiceAssistant = 11
    case none = 15

    static let singleTapActions: [ButtonAction] =
        [.volumeUp, .volumeDown, .previousTrack, .nextTrack, .playPause, .none]
}

nonisolated struct ButtonKey: Hashable, Sendable {
    var side: EarSide
    var gesture: Gesture
}

// MARK: - Other settings

/// Tag 11. Read-only for now: selecting a preset needs the preset's band data,
/// which nobody has published yet. Custom EQ writes work.
nonisolated enum EQPreset: Equatable, Sendable {
    case balanced, clearVocals, powerfulBass, calmAndSoothing, signature, custom
    case unknown(UInt8)

    init?(tagValue v: [UInt8]) {
        guard v.count >= 2 else { return nil }
        if v[0] == 0xFE && v[1] == 0xFE { self = .custom; return }
        switch v[0] {
        case 0: self = .balanced
        case 1: self = .clearVocals
        case 2: self = .powerfulBass
        case 3: self = .calmAndSoothing
        case 4: self = .signature
        default: self = .unknown(v[0])
        }
    }
}

/// Tag 25 `[enabled, durationIndex]`, written with `01 86`.
nonisolated enum AutoPowerOff: CaseIterable, Sendable {
    case tenMinutes, twentyMinutes, thirtyMinutes, sixtyMinutes, never

    init?(enabled: Bool, index: UInt8) {
        guard enabled else { self = .never; return }
        switch index {
        case 0: self = .tenMinutes
        case 1: self = .twentyMinutes
        case 2: self = .thirtyMinutes
        case 3: self = .sixtyMinutes
        default: return nil
        }
    }

    var wire: (enabled: UInt8, index: UInt8) {
        switch self {
        case .tenMinutes: (1, 0)
        case .twentyMinutes: (1, 1)
        case .thirtyMinutes: (1, 2)
        case .sixtyMinutes: (1, 3)
        case .never: (0, 0)   // matches the app's capture `01 86 00 00`
        }
    }
}

/// Tag 58, written with `04 85`.
nonisolated enum TouchSensitivity: UInt8, CaseIterable, Sendable {
    case low = 0, medium = 1, high = 2
}

/// On/off settings that are NOT in the state packet. They're read one by one
/// with `41 07 <id>` / `41 08 <id>` and written with `41 87` / `41 88`.
nonisolated enum Switch: CaseIterable, Sendable {
    // 41 07 / 41 87 family ("tones")
    case touchTone, lowBatteryPrompt, wearingTone
    // 41 08 / 41 88 family
    case touchLock, ldac, multipoint, wearDetection, windNoise, easyChat, soundField

    enum Family: Sendable { case tones, switches }

    var family: Family {
        switch self {
        case .touchTone, .lowBatteryPrompt, .wearingTone: .tones
        default: .switches
        }
    }

    var id: UInt8 {
        switch self {
        case .touchTone: 0x00
        case .lowBatteryPrompt: 0x01
        case .wearingTone: 0x03
        case .touchLock: 0x00
        case .ldac: 0x02
        case .multipoint: 0x03
        case .wearDetection: 0x08
        case .windNoise: 0x0B
        case .easyChat: 0x0E
        case .soundField: 0x1D
        }
    }

    /// Whether the earbuds answer a read for it. Wind noise has a known write
    /// (`41 88 0b`) but no confirmed read, so we never ask for it — we only
    /// send reads that someone has seen answered on real hardware.
    var isReadable: Bool { self != .windNoise }

    static func from(family: Family, id: UInt8) -> Switch? {
        allCases.first { $0.family == family && $0.id == id }
    }
}

nonisolated struct Battery: Equatable, Sendable {
    /// 0...100
    var level: Int
    /// Status byte 0x80. (0x01 also appears briefly when a bud goes into the
    /// case — that is NOT charging.)
    var isCharging: Bool

    init?(tagValue v: [UInt8]) {
        guard v.count >= 2 else { return nil }
        level = Int(min(v[1], 100))
        isCharging = v[0] & 0x80 != 0
    }

    /// `00 01` = "not reporting" (see `DeviceState`): sent for the case when no
    /// bud is in it, and for a bud that isn't connected (one-bud listening).
    /// It's also what a real 1% looks like, so check tag 2 for buds.
    var isPlaceholder: Bool { level <= 1 && !isCharging }

    /// Parses a battery tag, mapping the `00 01` placeholder to nil.
    static func reported(_ v: [UInt8]) -> Battery? {
        Battery(tagValue: v).flatMap { $0.isPlaceholder ? nil : $0 }
    }

    /// Parses a bud's battery tag (3 or 4). `bothBudsConnected` is tag 2:
    /// while it's true, `00 01` is a real 1%; otherwise it's the placeholder
    /// for the bud that isn't connected. Missing tag 2 counts as "otherwise".
    static func bud(_ v: [UInt8], bothBudsConnected: Bool?) -> Battery? {
        bothBudsConnected == true ? Battery(tagValue: v) : reported(v)
    }

    /// Tag 2 of the state: 01 = both buds connected, 00 = only one.
    static func bothBudsConnected(in fields: [UInt8: [UInt8]]) -> Bool? {
        fields[2]?.first.map { $0 != 0 }
    }

    init(level: Int, isCharging: Bool = false) {
        self.level = level
        self.isCharging = isCharging
    }
}

// MARK: - The whole state

nonisolated struct DeviceState: Equatable, Sendable {
    var leftBattery: Battery?
    var rightBattery: Battery?
    var caseBattery: Battery?

    var leftFirmware: String?
    var rightFirmware: String?
    var caseFirmware: String?
    var serialNumber: String?

    var eqPreset: EQPreset?
    /// 8 bands, dB, for 100 Hz … 12.8 kHz.
    var customEQ: [Float]?

    var soundMode: SoundMode?
    var buttons: [ButtonKey: ButtonAction] = [:]
    var autoPowerOff: AutoPowerOff?
    var touchSensitivity: TouchSensitivity?

    /// From the `41 07` / `41 08` reads (and the echoes of our writes).
    /// Missing key = not reported.
    var switches: [Switch: Bool] = [:]

    /// Every field exactly as received, for the developer log.
    var rawFields: [UInt8: [UInt8]] = [:]

    init() {}

    /// Parses the body of a `01 01` state packet.
    init(stateBody body: [UInt8]) {
        let f = TLV.fields(of: body)
        rawFields = f

        // A battery the buds can't read comes as a placeholder `00 01` (seen
        // on fw 05.54): "unknown", not 1%.
        // - Case: sent while both buds are out (it reports via the pogo pins).
        // - Bud: sent for the one that isn't connected (one-bud listening).
        //   Tag 2 says whether both buds are connected (it flips 01 → 00
        //   exactly when a bud drops out), so while it's 01 a `00 01` is a
        //   real 1%. Without tag 2, fall back to treating it as unknown.
        let both = Battery.bothBudsConnected(in: f)
        leftBattery = f[3].flatMap { Battery.bud($0, bothBudsConnected: both) }
        rightBattery = f[4].flatMap { Battery.bud($0, bothBudsConnected: both) }
        caseBattery = f[8].flatMap(Battery.reported)

        leftFirmware = f[5]?.printableASCII
        rightFirmware = f[6]?.printableASCII
        caseFirmware = f[9]?.printableASCII
        serialNumber = f[7]?.printableASCII

        eqPreset = f[11].flatMap(EQPreset.init(tagValue:))
        customEQ = f[12].flatMap(Self.floats)

        if let mode = f[36], mode.count >= 2,
           let ambient = AmbientMode(rawValue: mode[0]) {
            soundMode = SoundMode(
                ambient: ambient,
                noiseCancelling: NoiseCancellingMode(rawValue: mode[1]) ?? .manual,
                manualLevel: f[37]?.first.map { $0.clamped(to: SoundMode.levelRange) } ?? 5,
                transport: f[38]?.first.flatMap(TransportType.init(rawValue:)) ?? .airplane
            )
        }

        for gesture in Gesture.allCases {
            for side in EarSide.allCases {
                if let code = f[gesture.stateTag(side)]?.first,
                   let action = ButtonAction(rawValue: code) {
                    buttons[ButtonKey(side: side, gesture: gesture)] = action
                }
            }
        }

        if let v = f[25], v.count >= 2 {
            autoPowerOff = AutoPowerOff(enabled: v[0] != 0, index: v[1])
        }
        touchSensitivity = f[58]?.first.flatMap(TouchSensitivity.init(rawValue:))

        // Tag 27 duplicates two of the switches: byte 0 bit 0x04 = LDAC,
        // byte 1 bit 0x40 = Easy Chat.
        if let flags = f[27], flags.count >= 2 {
            switches[.ldac] = flags[0] & 0x04 != 0
            switches[.easyChat] = flags[1] & 0x40 != 0
        }
    }

    /// Tag 12: 8 little-endian Float32 values.
    private static func floats(_ v: [UInt8]) -> [Float]? {
        guard v.count == 32 else { return nil }
        return stride(from: 0, to: 32, by: 4).map { i in
            // Build a UInt32 from 4 bytes, lowest byte first ("little-endian"),
            // then reinterpret those bits as a Float.
            let bits = UInt32(v[i]) | UInt32(v[i + 1]) << 8 | UInt32(v[i + 2]) << 16 | UInt32(v[i + 3]) << 24
            let value = Float(bitPattern: bits)
            return value.isFinite ? value : 0
        }
    }

    /// A fresh state packet doesn't contain the `41 07`/`41 08` switches, so
    /// keep the ones we already know when replacing the state.
    func keepingSwitches(from old: DeviceState?) -> DeviceState {
        guard let old else { return self }
        var merged = self
        merged.switches = old.switches.merging(switches) { _, fromPacket in fromPacket }
        return merged
    }
}

nonisolated extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
