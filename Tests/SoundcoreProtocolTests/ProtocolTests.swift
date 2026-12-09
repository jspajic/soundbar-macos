import Foundation
import Testing
@testable import SoundcoreProtocol

// Expected bytes come from two places:
// - captures from the official app / real Liberty 5 Pros, quoted in
//   OpenSCQ30 PR #414 (`d1203` module docs and tests);
// - our own capture: Fixtures/state-fw05.54-normal-mode.hex.

/// "08 EE 00 …" → [0x08, 0xEE, 0x00, …]
func bytes(_ hex: String) -> [UInt8] {
    hex.split(whereSeparator: \.isWhitespace).map { UInt8($0, radix: 16)! }
}

/// Reads a .hex fixture (lines starting with # are comments).
func fixture(_ name: String) throws -> [UInt8] {
    let url = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Fixtures/\(name)")
    let text = try String(contentsOf: url, encoding: .utf8)
    return bytes(text.split(separator: "\n").filter { !$0.hasPrefix("#") }.joined(separator: " "))
}

@Suite("Framing")
struct FramingTests {
    @Test func stateRequest() {
        #expect(Commands.stateRequest().encoded() == bytes("08 EE 00 00 00 01 01 0A 00 02"))
    }

    @Test func readerHandlesSplitAndGluedMessages() {
        let ack = bytes("09 FF 00 00 01 03 8A 0A 00 A0")          // EQ ACK from PR #414
        var reader = PacketReader()
        // First message split in two chunks, second glued to the end.
        #expect(reader.append(Array(ack[..<4])).isEmpty)
        let out = reader.append(Array(ack[4...]) + ack)
        #expect(out == [.packet(SoundcorePacket(direction: .inbound, command: Commands.setCustomEQ)),
                        .packet(SoundcorePacket(direction: .inbound, command: Commands.setCustomEQ))])
    }

    @Test func readerAcceptsAnyFifthHeaderByte() {
        // `41 87` echo with 0x03 as 5th header byte, captured in PR #414.
        var reader = PacketReader()
        let out = reader.append([9, 255, 0, 0, 3, 65, 135, 12, 0, 0, 1, 224])
        #expect(out == [.packet(SoundcorePacket(direction: .inbound, command: Commands.writeTones, body: [0, 1]))])
    }

    @Test func readerRejectsBadChecksum() {
        var reader = PacketReader()
        let out = reader.append(bytes("09 FF 00 00 01 03 8A 0A 00 A1"))
        guard case .badChecksum = out.first else { Issue.record("expected badChecksum, got \(out)"); return }
    }
}

@Suite("Writes match captures")
struct CommandTests {
    @Test func soundModes() {
        func body(_ a: AmbientMode, _ nc: NoiseCancellingMode = .manual, level: UInt8, _ t: TransportType = .airplane) -> [UInt8] {
            Commands.soundMode(SoundMode(ambient: a, noiseCancelling: nc, manualLevel: level, transport: t)).body
        }
        // PR #414's captures (taken with "car" stored as the transport type):
        #expect(body(.noiseCancelling, level: 5, .car) == [0, 0, 0, 5, 17, 1, 0])
        #expect(body(.noiseCancelling, level: 1, .car) == [0, 0, 0, 1, 17, 1, 0])
        #expect(body(.transparency, level: 5, .car) == [1, 0, 0, 5, 17, 1, 0])
        #expect(body(.adaptive, level: 5, .car) == [3, 0, 0, 5, 17, 1, 0])
        #expect(body(.noiseCancelling, .transportation, level: 5, .car) == [0, 2, 0, 5, 17, 1, 0])
        // Byte 5 must carry the stored transport in every mode, or changing the
        // mode silently changes the transport (seen on hardware):
        #expect(body(.transparency, level: 3, .airplane) == [1, 0, 0, 3, 17, 0, 0])
        #expect(body(.normal, level: 1, .airplane) == [2, 0, 0, 1, 17, 0, 0])
        #expect(body(.noiseCancelling, .transportation, level: 5, .airplane) == [0, 2, 0, 5, 17, 0, 0])
    }

    @Test func button() {
        // Left single tap → play/pause, captured in PR #414.
        let packet = Commands.button(ButtonKey(side: .left, gesture: .singleTap), .playPause)
        #expect(packet.encoded() == bytes("08 EE 00 00 00 04 8C 0E 00 00 02 06 0F AB"))
    }

    @Test func toggles() {
        #expect(Commands.write(.touchTone, true).encoded() == bytes("08 EE 00 00 00 41 87 0C 00 00 01 CB"))
        #expect(Commands.write(.lowBatteryPrompt, true).encoded() == bytes("08 EE 00 00 00 41 87 0C 00 01 01 CC"))
        #expect(Commands.write(.wearingTone, true).encoded() == bytes("08 EE 00 00 00 41 87 0C 00 03 01 CE"))
        #expect(Commands.write(.ldac, true).encoded() == bytes("08 EE 00 00 00 41 88 0C 00 02 01 CE"))
        #expect(Commands.write(.easyChat, false).encoded() == bytes("08 EE 00 00 00 41 88 0C 00 0E 00 D9"))
        #expect(Commands.write(.soundField, false).encoded() == bytes("08 EE 00 00 00 41 88 0C 00 1D 00 E8"))
        #expect(Commands.write(.windNoise, true).encoded() == bytes("08 EE 00 00 00 41 88 0C 00 0B 01 D7"))
        #expect(Commands.write(.windNoise, false).encoded() == bytes("08 EE 00 00 00 41 88 0C 00 0B 00 D6"))
    }

    @Test func autoPowerOff() {
        #expect(Commands.autoPowerOff(.tenMinutes).encoded() == bytes("08 EE 00 00 00 01 86 0C 00 01 00 8A"))
        #expect(Commands.autoPowerOff(.sixtyMinutes).encoded() == bytes("08 EE 00 00 00 01 86 0C 00 01 03 8D"))
        #expect(Commands.autoPowerOff(.never).encoded() == bytes("08 EE 00 00 00 01 86 0C 00 00 00 89"))
    }

    @Test func customEQFlat() {
        let frame = Commands.customEQ(Array(repeating: 0, count: 8)).encoded()
        #expect(frame.count == 123)
        #expect(Array(frame[..<11]) == bytes("08 EE 00 00 00 03 8A 7B 00 FE FE"))
        #expect(Array(frame[18..<31]) == bytes("01 00 00 00 00 00 00 C8 42 33 33 33 3F"))
        #expect(frame.last == 0x2A) // checksum the app sent for a flat curve
    }

    @Test func floatEncoding() {
        #expect(Float(4.1).littleEndianBytes == [0x33, 0x33, 0x83, 0x40])
        #expect(Float(-6).littleEndianBytes == [0x00, 0x00, 0xC0, 0xC0])
    }

    @Test func neverSendsTheDangerousEQRead() {
        // `02 01` can hang the earbuds (PR #414). Make sure no command uses it.
        let all: [SoundcorePacket] = [Commands.stateRequest()] + Switch.allCases.map(Commands.read)
        #expect(!all.contains { $0.command == Command(0x02, 0x01) })
    }
}

@Suite("State parsing")
struct StateTests {
    @Test func ourCapture() throws {
        var reader = PacketReader()
        let out = reader.append(try fixture("state-fw05.54-normal-mode.hex"))
        guard case .packet(let packet) = out.first else { Issue.record("no packet: \(out)"); return }
        #expect(packet.command == Commands.requestState)

        let s = DeviceState(stateBody: packet.body)
        #expect(s.leftBattery == Battery(level: 95, isCharging: false))
        #expect(s.rightBattery == Battery(level: 97, isCharging: false))
        #expect(s.caseBattery == Battery(level: 95, isCharging: false))
        #expect(s.leftFirmware == "05.54")
        #expect(s.rightFirmware == "05.54")
        #expect(s.caseFirmware == "01.54")
        #expect(s.serialNumber?.hasPrefix("1203") == true)
        #expect(s.eqPreset == .powerfulBass)
        #expect(s.customEQ == Array(repeating: 0, count: 8))
        #expect(s.soundMode == SoundMode(ambient: .normal, noiseCancelling: .manual, manualLevel: 5, transport: .airplane))
        #expect(s.buttons[ButtonKey(side: .left, gesture: .singleTap)] == .playPause)
        #expect(s.buttons[ButtonKey(side: .right, gesture: .doubleTap)] == .nextTrack)
        #expect(s.buttons[ButtonKey(side: .left, gesture: .tripleTap)] == ButtonAction.none)
        #expect(s.buttons[ButtonKey(side: .right, gesture: .longPress)] == .noiseControl)
        #expect(s.buttons.count == 8)
        #expect(s.autoPowerOff == .tenMinutes)
        #expect(s.touchSensitivity == .high)
        #expect(s.switches[.ldac] == false)
        #expect(s.switches[.easyChat] == false)
    }

    @Test func chargingAndMissingTags() {
        // Left charging (0x80), right in case (0x01 = not charging), no tag 58.
        let s = DeviceState(stateBody: bytes("03 02 80 32 04 02 01 40"))
        #expect(s.leftBattery == Battery(level: 50, isCharging: true))
        #expect(s.rightBattery == Battery(level: 64, isCharging: false))
        #expect(s.touchSensitivity == nil)
        #expect(s.soundMode == nil)
    }

    @Test func customEQReadBack() {
        // Tag 12 with +3 −2 +1.5 0 −4 +2.5 −1 +5 (the PR's read-back test curve).
        let gains: [Float] = [3, -2, 1.5, 0, -4, 2.5, -1, 5]
        let s = DeviceState(stateBody: [12, 32] + gains.flatMap(\.littleEndianBytes))
        #expect(s.customEQ == gains)
    }

    @Test func switchesSurviveAStateRefresh() {
        var old = DeviceState()
        old.switches = [.multipoint: true, .ldac: true]
        let fresh = DeviceState(stateBody: bytes("1B 04 08 01 00 20")).keepingSwitches(from: old)
        #expect(fresh.switches[.multipoint] == true)  // kept
        #expect(fresh.switches[.ldac] == false)       // packet wins
    }

    /// With both buds out, tag 8 is `00 01` — "not reported", not 1%.
    @Test func casePlaceholderIsUnknown() {
        #expect(DeviceState(stateBody: bytes("08 02 00 01")).caseBattery == nil)
        #expect(DeviceState(stateBody: bytes("08 02 00 5F")).caseBattery == Battery(level: 95))
        #expect(DeviceState(stateBody: bytes("08 02 80 01")).caseBattery == Battery(level: 1, isCharging: true))
        // One-bud listening (tag 2 = 00): the absent bud sends the placeholder.
        // Bytes from a real log, fw 05.54.
        let oneBud = DeviceState(stateBody: bytes("02 01 00 03 02 00 64 04 02 00 01"))
        #expect(oneBud.leftBattery == Battery(level: 100))
        #expect(oneBud.rightBattery == nil)
        // Both connected (tag 2 = 01): `00 01` is a real 1%.
        let low = DeviceState(stateBody: bytes("02 01 01 03 02 00 64 04 02 00 01"))
        #expect(low.rightBattery == Battery(level: 1))
        // Developer log reads the same way.
        let oneBudFields = TLV.fields(of: bytes("02 01 00 04 02 00 01"))
        #expect(StateFieldNames.describe(tag: 4, value: [0x00, 0x01], in: oneBudFields)
                == "right battery: not reported (bud not connected)")
        #expect(StateFieldNames.describe(tag: 4, value: [0x00, 0x01], in: [2: [0x01]])
                == "right battery 1%")
        // No tag 2: assume placeholder.
        #expect(DeviceState(stateBody: bytes("04 02 00 01")).rightBattery == nil)
    }
}
