/// Decision 1195: pure-Swift, offline plain-text share code for player
/// melodies (`ATL1:<base64url>-<8HEX>`). Encodes and validates the melody's
/// name, notes (via ``PlayerMelody/isValid(_:)``), and a CRC-32 checksum with
/// zero Foundation or network dependencies.
public enum MelodyShareCode: Sendable {
    /// Current share-code prefix and binary payload version.
    public static let prefix = "ATL1:"
    private static let payloadVersion: UInt8 = 1
    private static let maximumNameBytes = 512

    /// Why decoding a share code failed.
    public enum DecodeError: Error, Hashable, Sendable {
        case invalidFormat
        case checksumMismatch
        case unsupportedVersion
        case invalidName
        case invalidMelody
    }

    /// A validated melody decoded from a share code.
    public struct Decoded: Hashable, Sendable {
        public let name: String
        public let notes: [MelodyNote]

        public init(name: String, notes: [MelodyNote]) {
            self.name = name
            self.notes = notes
        }
    }

    /// Encodes `melody` into a share code, or returns `nil` if invalid.
    public static func encode(_ melody: PlayerMelody) -> String? {
        encode(name: melody.name, notes: melody.notes)
    }

    /// Encodes `name` and `notes` into a plain-text `ATL1:...` share code,
    /// returning `nil` if the name is blank/too long or `notes` break
    /// ``PlayerMelody/isValid(_:)``.
    public static func encode(name: String, notes: [MelodyNote]) -> String? {
        let trimmed = trimWhitespace(name)
        guard !trimmed.isEmpty, PlayerMelody.isValid(notes) else { return nil }
        let nameBytes = Array(trimmed.utf8)
        guard nameBytes.count <= maximumNameBytes else { return nil }

        var payload: [UInt8] = []
        payload.reserveCapacity(4 + nameBytes.count + notes.count * 5)
        payload.append(payloadVersion)
        let nameLength = UInt16(nameBytes.count)
        payload.append(UInt8(nameLength >> 8))
        payload.append(UInt8(nameLength & 0xFF))
        payload.append(contentsOf: nameBytes)
        payload.append(UInt8(notes.count))
        for note in notes {
            guard let pitch = UInt8(exactly: note.pitch),
                  let start = UInt16(exactly: note.start),
                  let length = UInt16(exactly: note.length)
            else { return nil }
            payload.append(pitch)
            payload.append(UInt8(start >> 8))
            payload.append(UInt8(start & 0xFF))
            payload.append(UInt8(length >> 8))
            payload.append(UInt8(length & 0xFF))
        }

        let encodedPayload = base64URLEncode(payload)
        let checksum = crc32Hex(crc32(payload))
        return "\(prefix)\(encodedPayload)-\(checksum)"
    }

    /// Decodes a plain-text share code, tolerating surrounding or embedded
    /// whitespace/line breaks, and strictly validates checksum, UTF-8 name,
    /// and ``PlayerMelody/isValid(_:)``.
    public static func decode(_ raw: String) -> Result<Decoded, DecodeError> {
        let compact = String(raw.filter { !$0.isWhitespace })
        guard compact.hasPrefix(prefix) else { return .failure(.invalidFormat) }
        let body = compact.dropFirst(prefix.count)
        guard let separator = body.lastIndex(of: "-") else { return .failure(.invalidFormat) }

        let encodedPayload = String(body[..<separator])
        let checksumText = String(body[body.index(after: separator)...])
        guard checksumText.count == 8, let expectedCRC = UInt32(checksumText, radix: 16) else {
            return .failure(.invalidFormat)
        }
        guard let payload = base64URLDecode(encodedPayload), !payload.isEmpty else {
            return .failure(.invalidFormat)
        }
        guard crc32(payload) == expectedCRC else {
            return .failure(.checksumMismatch)
        }
        guard payload[0] == payloadVersion else {
            return .failure(.unsupportedVersion)
        }
        guard payload.count >= 4 else {
            return .failure(.invalidFormat)
        }

        let nameLength = (Int(payload[1]) << 8) | Int(payload[2])
        guard nameLength <= maximumNameBytes, 3 + nameLength + 1 <= payload.count else {
            return .failure(.invalidFormat)
        }
        let nameSlice = payload[3..<(3 + nameLength)]
        guard let decodedName = decodeStrictUTF8(nameSlice) else {
            return .failure(.invalidName)
        }
        let name = trimWhitespace(decodedName)
        guard name.contains(where: { !$0.isWhitespace }) else {
            return .failure(.invalidName)
        }

        let countIndex = 3 + nameLength
        let noteCount = Int(payload[countIndex])
        let notesStart = countIndex + 1
        guard payload.count == notesStart + noteCount * 5 else {
            return .failure(.invalidFormat)
        }

        var notes: [MelodyNote] = []
        notes.reserveCapacity(noteCount)
        var cursor = notesStart
        for _ in 0..<noteCount {
            let pitch = Int(payload[cursor])
            let start = (Int(payload[cursor + 1]) << 8) | Int(payload[cursor + 2])
            let length = (Int(payload[cursor + 3]) << 8) | Int(payload[cursor + 4])
            notes.append(MelodyNote(pitch: pitch, start: start, length: length))
            cursor += 5
        }
        guard PlayerMelody.isValid(notes) else {
            return .failure(.invalidMelody)
        }
        return .success(Decoded(name: name, notes: notes))
    }

    // MARK: - Pure Swift helpers

    private static func trimWhitespace(_ text: String) -> String {
        var view = text[...]
        while let first = view.first, first.isWhitespace { view = view.dropFirst() }
        while let last = view.last, last.isWhitespace { view = view.dropLast() }
        return String(view)
    }

    private static func decodeStrictUTF8<C: Collection>(_ bytes: C) -> String? where C.Element == UInt8 {
        var decoder = UTF8()
        var iterator = bytes.makeIterator()
        var scalars: [UnicodeScalar] = []
        while true {
            switch decoder.decode(&iterator) {
            case .scalarValue(let scalar):
                scalars.append(scalar)
            case .emptyInput:
                var result = ""
                result.unicodeScalars.append(contentsOf: scalars)
                return result
            case .error:
                return nil
            }
        }
    }

    private static let alphabet: [UInt8] = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_".utf8)

    static func base64URLEncode(_ bytes: [UInt8]) -> String {
        var out: [UInt8] = []
        out.reserveCapacity((bytes.count * 4 + 2) / 3)
        var index = 0
        while index < bytes.count {
            let b0 = bytes[index]
            let hasB1 = index + 1 < bytes.count
            let hasB2 = index + 2 < bytes.count
            let b1 = hasB1 ? bytes[index + 1] : 0
            let b2 = hasB2 ? bytes[index + 2] : 0

            out.append(alphabet[Int(b0 >> 2)])
            out.append(alphabet[Int(((b0 & 0x03) << 4) | (b1 >> 4))])
            if hasB1 {
                out.append(alphabet[Int(((b1 & 0x0F) << 2) | (b2 >> 6))])
            }
            if hasB2 {
                out.append(alphabet[Int(b2 & 0x3F)])
            }
            index += 3
        }
        return String(decoding: out, as: UTF8.self)
    }

    private static func base64URLDecode(_ text: String) -> [UInt8]? {
        guard !text.isEmpty, text.count % 4 != 1 else { return nil }
        func value(of byte: UInt8) -> UInt8? {
            switch byte {
            case 65...90: byte - 65 // A-Z
            case 97...122: byte - 71 // a-z
            case 48...57: byte + 4 // 0-9
            case 45: 62 // -
            case 95: 63 // _
            default: nil
            }
        }
        let raw = Array(text.utf8)
        var out: [UInt8] = []
        out.reserveCapacity((raw.count * 3) / 4)
        var index = 0
        while index < raw.count {
            let remaining = raw.count - index
            guard let c0 = value(of: raw[index]), let c1 = value(of: raw[index + 1]) else { return nil }
            if remaining == 2 {
                guard (c1 & 0x0F) == 0 else { return nil }
                out.append((c0 << 2) | (c1 >> 4))
                break
            }
            guard let c2 = value(of: raw[index + 2]) else { return nil }
            if remaining == 3 {
                guard (c2 & 0x03) == 0 else { return nil }
                out.append((c0 << 2) | (c1 >> 4))
                out.append(((c1 & 0x0F) << 4) | (c2 >> 2))
                break
            }
            guard let c3 = value(of: raw[index + 3]) else { return nil }
            out.append((c0 << 2) | (c1 >> 4))
            out.append(((c1 & 0x0F) << 4) | (c2 >> 2))
            out.append(((c2 & 0x03) << 6) | c3)
            index += 4
        }
        return out
    }

    static func crc32(_ payload: [UInt8]) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        // Domain-separate checksum under "ATL1" so arbitrary payloads cannot match.
        for byte in Array("ATL1".utf8) + payload {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                let mask = UInt32(bitPattern: -Int32(crc & 1))
                crc = (crc >> 1) ^ (0xEDB8_8320 & mask)
            }
        }
        return ~crc
    }

    static func crc32Hex(_ value: UInt32) -> String {
        let hex = String(value, radix: 16, uppercase: true)
        return hex.count < 8 ? String(repeating: "0", count: 8 - hex.count) + hex : hex
    }
}
