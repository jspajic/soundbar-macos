import Foundation

/// Every message SoundBar sends, in one place.
///
/// Each one was captured from the official app or confirmed on real
/// Liberty 5 Pro hardware in OpenSCQ30 PR #414; the unit tests check our bytes
/// against those captures.
///
/// ⚠️ Deliberately missing: `02 01` (old-style EQ read). On firmware 06.54 it
/// makes the earbuds hang with stuttering audio until they're reset. Tags
/// 11/12 of the state packet are the safe way to read the EQ.
nonisolated enum Commands {

    // MARK: Command ids

    static let requestState = Command(0x01, 0x01)
    static let setAutoPowerOff = Command(0x01, 0x86)
    static let setCustomEQ = Command(0x03, 0x8A)
    static let setTouchSensitivity = Command(0x04, 0x85)
    static let setButton = Command(0x04, 0x8C)
    static let setSoundMode = Command(0x06, 0x81)
    /// Sent by the earbuds on their own when the sound mode changes (tap /
    /// press on a bud, or another device). Body starts [ambient, ncMode, …];
    /// we only use it as a cue to re-read the state.
    static let soundModeChanged = Command(0x06, 0x01)
    static let readTones = Command(0x41, 0x07)
    static let readSwitches = Command(0x41, 0x08)
    static let writeTones = Command(0x41, 0x87)
    static let writeSwitches = Command(0x41, 0x88)

    // MARK: Reads

    /// "Send me your full state." The reply uses the same command.
    static func stateRequest() -> SoundcorePacket {
        SoundcorePacket(command: requestState)
    }

    /// Reads one on/off setting. Reply: same command, body `[id, 0|1]`.
    static func read(_ s: Switch) -> SoundcorePacket {
        SoundcorePacket(command: s.family == .tones ? readTones : readSwitches, body: [s.id])
    }

    // MARK: Writes

    /// `06 81` + 7 bytes:
    ///
    ///     [ambient, ncMode, 0, manualLevel, 17, byte5, 0]
    ///
    /// byte 5 is the transport type (airplane 0 / car 1) in EVERY mode — the
    /// earbuds store it whatever the ambient mode is. Verified on hardware:
    /// sending Transparency with byte5 = 1 switched the stored transport from
    /// airplane to car. (PR #414's captures, which look like "1 for everything
    /// but Normal", were evidently taken with car selected.)
    static func soundMode(_ m: SoundMode) -> SoundcorePacket {
        let level = m.manualLevel.clamped(to: SoundMode.levelRange)
        return SoundcorePacket(command: setSoundMode,
                               body: [m.ambient.rawValue, m.noiseCancelling.rawValue, 0, level, 17, m.transport.rawValue, 0])
    }

    /// `04 8c [side, b1, action, b3]` — one gesture per message.
    static func button(_ key: ButtonKey, _ action: ButtonAction) -> SoundcorePacket {
        let id = key.gesture.wireID
        return SoundcorePacket(command: setButton,
                               body: [key.side.rawValue, id.b1, action.rawValue, id.b3])
    }

    /// Fixed EQ grid: 8 bands, Q 0.7, gains −6…+6 dB.
    static let eqFrequencies: [Float] = [100, 200, 400, 800, 1600, 3200, 6400, 12800]
    static let eqQ: Float = 0.70
    static let eqGainRange: ClosedRange<Float> = -6...6

    /// `03 8a`, the shape the official app sends (123-byte message):
    ///
    ///     fe fe | 00 ×6 | 08 | 8 × [01][gain f32][freq f32][Q f32]
    ///
    /// The earbuds answer with an empty `03 8a` ACK; no ACK = not applied.
    static func customEQ(_ gains: [Float]) -> SoundcorePacket {
        precondition(gains.count == eqFrequencies.count, "need 8 gains")
        var body: [UInt8] = [0xFE, 0xFE, 0, 0, 0, 0, 0, 0, UInt8(eqFrequencies.count)]
        for (gain, frequency) in zip(gains, eqFrequencies) {
            body.append(0x01) // band type the app uses for custom bands
            body += gain.clamped(to: eqGainRange).littleEndianBytes
            body += frequency.littleEndianBytes
            body += eqQ.littleEndianBytes
        }
        return SoundcorePacket(command: setCustomEQ, body: body)
    }

    /// `41 87 [id, 0|1]` or `41 88 [id, 0|1]`. The earbuds echo the same body.
    /// Touch lock is inverted on the wire, but our `Switch.touchLock` already
    /// means "locked", which is exactly what the wire's 1 means.
    static func write(_ s: Switch, _ on: Bool) -> SoundcorePacket {
        SoundcorePacket(command: s.family == .tones ? writeTones : writeSwitches,
                        body: [s.id, on ? 1 : 0])
    }

    /// `01 86 [enabled, index]`. ⚠️ The earbuds ACK even values they ignore,
    /// so the controller re-reads the state to confirm.
    static func autoPowerOff(_ value: AutoPowerOff) -> SoundcorePacket {
        let w = value.wire
        return SoundcorePacket(command: setAutoPowerOff, body: [w.enabled, w.index])
    }

    /// `04 85 [0|1|2]`.
    static func touchSensitivity(_ value: TouchSensitivity) -> SoundcorePacket {
        SoundcorePacket(command: setTouchSensitivity, body: [value.rawValue])
    }
}

nonisolated extension Float {
    /// The 4 bytes of this Float32, lowest byte first.
    var littleEndianBytes: [UInt8] {
        let bits = bitPattern
        return [UInt8(bits & 0xFF), UInt8(bits >> 8 & 0xFF), UInt8(bits >> 16 & 0xFF), UInt8(bits >> 24)]
    }
}
