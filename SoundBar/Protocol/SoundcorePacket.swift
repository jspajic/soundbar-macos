import Foundation

// Everything in Protocol/ is pure Swift — no Bluetooth, no UI. It's compiled
// into the app AND into the `SoundcoreProtocol` test package (Package.swift at
// the repo root), so `swift test` can check it against captured bytes without
// the earbuds.
//
// `nonisolated` on the types: the app target defaults everything to the main
// actor; these are plain values that are safe anywhere, so we opt them out.

/// One Soundcore protocol message.
///
/// Wire format (all messages, both directions):
///
///     header(5) | command(2) | length(2, little-endian) | body(n) | checksum(1)
///
/// - header:   08 EE 00 00 00  = we → earbuds
///             09 FF 00 00 01  = earbuds → we (5th byte can vary, see PacketReader)
/// - length:   size of the WHOLE message, header through checksum
/// - checksum: sum of every byte before it, keeping only the low 8 bits
nonisolated struct SoundcorePacket: Equatable, Sendable {
    enum Direction: Sendable {
        case outbound  // Mac → earbuds
        case inbound   // earbuds → Mac

        var header: [UInt8] {
            switch self {
            case .outbound: [0x08, 0xEE, 0x00, 0x00, 0x00]
            case .inbound:  [0x09, 0xFF, 0x00, 0x00, 0x01]
            }
        }
    }

    var direction: Direction
    var command: Command
    var body: [UInt8]

    init(direction: Direction = .outbound, command: Command, body: [UInt8] = []) {
        self.direction = direction
        self.command = command
        self.body = body
    }

    /// Bytes before the body: header(5) + command(2) + length(2).
    static let prefixSize = 9

    /// Turns this message into the exact bytes we put on the wire.
    func encoded() -> [UInt8] {
        let totalLength = Self.prefixSize + body.count + 1 // +1 = checksum
        var bytes = direction.header
        bytes += command.bytes
        bytes += [UInt8(totalLength & 0xFF), UInt8(totalLength >> 8)] // little-endian
        bytes += body
        bytes.append(Self.checksum(bytes))
        return bytes
    }

    /// Sum of all bytes, wrapping around at 256. `&+` is Swift's
    /// "add and allow overflow" operator — a normal `+` would crash on overflow.
    static func checksum(_ bytes: some Sequence<UInt8>) -> UInt8 {
        bytes.reduce(0, &+)
    }
}

/// The 2-byte command id, e.g. `01 01`. A struct (not a raw array) so it can be
/// compared, used as a dictionary key, and printed nicely.
nonisolated struct Command: Hashable, Sendable, CustomStringConvertible {
    let bytes: [UInt8]
    init(_ a: UInt8, _ b: UInt8) { bytes = [a, b] }
    var description: String { bytes.hex }
}

/// Reassembles messages from the raw byte stream.
///
/// Bluetooth doesn't promise that one `write` on their side arrives as one chunk
/// on ours: a big message can come in several pieces, and two small messages
/// can arrive glued together. So we keep a buffer and cut complete messages
/// out of it using the length field.
nonisolated struct PacketReader: Sendable {
    enum Output: Equatable, Sendable {
        case packet(SoundcorePacket)
        case badChecksum([UInt8])
        case skippedGarbage([UInt8])
    }

    private var buffer: [UInt8] = []

    init() {}

    mutating func reset() { buffer.removeAll() }

    mutating func append(_ bytes: [UInt8]) -> [Output] {
        buffer += bytes
        var outputs: [Output] = []

        while true {
            // 1. Find the start of an inbound message. We match only the first
            //    4 header bytes: the Liberty 5 Pro answers some writes
            //    (e.g. `41 87`) with 0x03 as the 5th byte (PR #414).
            guard let start = Self.findHeader(in: buffer) else {
                // No header anywhere. Keep the last 3 bytes in case a header is
                // split across chunks; drop the rest as garbage.
                if buffer.count > 3 {
                    outputs.append(.skippedGarbage(Array(buffer.dropLast(3))))
                    buffer = Array(buffer.suffix(3))
                }
                break
            }
            if start > 0 {
                outputs.append(.skippedGarbage(Array(buffer[..<start])))
                buffer.removeFirst(start)
            }

            // 2. Need at least header + command + length to know the size.
            guard buffer.count >= SoundcorePacket.prefixSize else { break }
            let length = Int(buffer[7]) | Int(buffer[8]) << 8

            // Sanity check: a length smaller than an empty message is corrupt.
            guard length >= SoundcorePacket.prefixSize + 1 else {
                outputs.append(.skippedGarbage([buffer.removeFirst()]))
                continue
            }

            // 3. Wait until the whole message has arrived.
            guard buffer.count >= length else { break }

            let raw = Array(buffer[..<length])
            buffer.removeFirst(length)

            // 4. Verify the checksum before trusting anything inside.
            guard SoundcorePacket.checksum(raw.dropLast()) == raw.last else {
                outputs.append(.badChecksum(raw))
                continue
            }

            outputs.append(.packet(SoundcorePacket(
                direction: .inbound,
                command: Command(raw[5], raw[6]),
                body: Array(raw[SoundcorePacket.prefixSize..<(length - 1)])
            )))
        }
        return outputs
    }

    private static func findHeader(in bytes: [UInt8]) -> Int? {
        let header = SoundcorePacket.Direction.inbound.header.prefix(4)
        guard bytes.count >= header.count else { return nil }
        return (0...(bytes.count - header.count)).first { i in
            bytes[i..<(i + header.count)].elementsEqual(header)
        }
    }
}

/// The state body is a list of fields, each `[tag][length][value…]`
/// ("TLV" = tag-length-value).
nonisolated enum TLV {
    /// The fields as tag → value (best effort: stops at the first malformed
    /// field, so a truncated packet still yields everything before the damage).
    static func fields(of body: [UInt8]) -> [UInt8: [UInt8]] {
        var fields: [UInt8: [UInt8]] = [:]
        var i = 0
        while i + 2 <= body.count {
            let tag = body[i], valueStart = i + 2, valueEnd = valueStart + Int(body[i + 1])
            guard valueEnd <= body.count else { break }
            fields[tag] = Array(body[valueStart..<valueEnd])
            i = valueEnd
        }
        return fields
    }

    /// Debug: one line per field, with its meaning when we know it.
    static func dump(_ body: [UInt8]) -> [String] {
        let all = fields(of: body)
        return all.sorted { $0.key < $1.key }.map { tag, value in
            line(tag: tag, value: value, prefix: value.hex, in: all)
        }
    }

    /// Debug: one line per field that differs between two states.
    static func diff(from old: [UInt8: [UInt8]], to new: [UInt8: [UInt8]]) -> [String] {
        Set(old.keys).union(new.keys).sorted().compactMap { tag in
            let before = old[tag], after = new[tag]
            guard before != after else { return nil }
            let change = "\(before?.hex ?? "(missing)")  →  \(after?.hex ?? "(missing)")"
            return line(tag: tag, value: after ?? [], prefix: change, in: new)
        }
    }

    private static func line(tag: UInt8, value: [UInt8], prefix: String, in fields: [UInt8: [UInt8]]) -> String {
        var line = "  tag \(String(format: "%3d", tag))  \(prefix)"
        if let text = value.printableASCII { line += "   \"\(text)\"" }
        if let meaning = StateFieldNames.describe(tag: tag, value: value, in: fields) {
            line += "   ⇒ \(meaning)"
        }
        return line
    }
}

nonisolated extension Sequence<UInt8> {
    /// "08 EE 00 …"
    var hex: String { map { String(format: "%02X", $0) }.joined(separator: " ") }

    /// The bytes as text, if they're all printable ASCII (firmware versions,
    /// serial numbers…). A trailing 0 byte (C-string terminator) is allowed.
    var printableASCII: String? {
        var bytes = Array(self)
        if bytes.last == 0 { bytes.removeLast() }
        guard bytes.count >= 2, bytes.allSatisfy({ (0x20...0x7E).contains($0) }) else { return nil }
        return String(decoding: bytes, as: UTF8.self)
    }
}
