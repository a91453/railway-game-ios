import Foundation

/// Reads a save file's small top-level header (and optionally the map metadata
/// for ``SaveLibrary/latestAutosave(known:)``) in a single streaming pass over
/// raw UTF-8 JSON bytes without loading the full file or allocating a full
/// `JSONDecoder` parse tree.
///
/// Decision 1456: Apple's `Foundation.JSONDecoder` builds an in-memory map of
/// every token in a JSON document before decoding a single field, so calling
/// `JSONDecoder.decode(Header.self, ...)` on a large city save while saving
/// manually could fail a huge contiguous buffer allocation inside Swift's
/// runtime (`swift_abortAllocationFailure`). Skipping heavyweight keys such as
/// `world`, `stations`, and `trains` keeps header inspection O(1) in memory.
enum SaveHeaderScanner {
    struct ScanResult {
        let headerJSON: Data
        let autosaveMapJSON: Data?
        let worldByteRange: Range<Int64>?
        let duplicateBoundsAndMap: Bool
        let legacyMapFailure: Bool
    }

    enum ScanError: Error {
        case invalidJSON
        case ioError
    }

    static func scan(url: URL, includeAutosaveMap: Bool) throws -> ScanResult {
        let handle: FileHandle
        do {
            handle = try FileHandle(forReadingFrom: url)
        } catch {
            throw ScanError.ioError
        }
        defer { try? handle.close() }
        var cursor = ByteCursor(chunkSize: 65_536) {
            try handle.read(upToCount: 65_536)
        }
        return try scan(&cursor, includeAutosaveMap: includeAutosaveMap)
    }

    static func scan(data: Data, includeAutosaveMap: Bool) -> ScanResult? {
        var offset = 0
        let total = data.count
        var cursor = ByteCursor(chunkSize: 65_536) {
            guard offset < total else { return nil }
            let end = min(total, offset + 65_536)
            let start = data.index(data.startIndex, offsetBy: offset)
            let stop = data.index(data.startIndex, offsetBy: end)
            offset = end
            return data[start..<stop]
        }
        return try? scan(&cursor, includeAutosaveMap: includeAutosaveMap)
    }

    /// Decision 1595: scans the bytes `readChunk` hands out, a chunk a call,
    /// `nil` or an empty chunk ending the stream (for tests of a reader).
    static func scan(readChunk: @escaping () throws -> Data?, includeAutosaveMap: Bool) throws -> ScanResult {
        var cursor = ByteCursor(chunkSize: 65_536, readChunk: readChunk)
        return try scan(&cursor, includeAutosaveMap: includeAutosaveMap)
    }

    static func equalStreams(_ lhs: URL, range lhsRange: Range<Int64>? = nil, _ rhs: URL, range rhsRange: Range<Int64>? = nil) -> Bool {
        guard let left = try? FileHandle(forReadingFrom: lhs) else { return false }
        defer { try? left.close() }
        guard let right = try? FileHandle(forReadingFrom: rhs) else { return false }
        defer { try? right.close() }
        let lhsStart = lhsRange?.lowerBound ?? 0
        let rhsStart = rhsRange?.lowerBound ?? 0
        let lhsEnd = lhsRange?.upperBound ?? Int64.max
        let rhsEnd = rhsRange?.upperBound ?? Int64.max
        if let lhsRange, let rhsRange, lhsRange.count != rhsRange.count { return false }
        if lhsStart > 0 {
            do { try left.seek(toOffset: UInt64(lhsStart)) } catch { return false }
        }
        if rhsStart > 0 {
            do { try right.seek(toOffset: UInt64(rhsStart)) } catch { return false }
        }
        var lhsRemaining = lhsEnd == Int64.max ? Int64.max : (lhsEnd - lhsStart)
        var rhsRemaining = rhsEnd == Int64.max ? Int64.max : (rhsEnd - rhsStart)
        let chunkSize = 65_536
        while lhsRemaining > 0 && rhsRemaining > 0 {
            let askL = Int(min(Int64(chunkSize), lhsRemaining))
            let askR = Int(min(Int64(chunkSize), rhsRemaining))
            let chunkL: Data
            let chunkR: Data
            do {
                chunkL = (try left.read(upToCount: askL)) ?? Data()
                chunkR = (try right.read(upToCount: askR)) ?? Data()
            } catch {
                return false
            }
            if chunkL != chunkR { return false }
            if chunkL.isEmpty {
                return (lhsRange == nil && rhsRange == nil) || (lhsRemaining == 0 && rhsRemaining == 0)
            }
            if lhsRemaining != Int64.max { lhsRemaining -= Int64(chunkL.count) }
            if rhsRemaining != Int64.max { rhsRemaining -= Int64(chunkR.count) }
            if lhsRange == nil && chunkL.count < askL {
                do {
                    let tailL = (try left.read(upToCount: 1)) ?? Data()
                    let tailR = (try right.read(upToCount: 1)) ?? Data()
                    return tailL.isEmpty && tailR.isEmpty
                } catch {
                    return false
                }
            }
        }
        return lhsRemaining == rhsRemaining
    }

    // MARK: - Core structural scanner

    private static let maxScalarBytes = 16_384
    private static let maxSummaryBytes = 65_536
    private static let maxDepth = 2048

    private struct CapturedFields {
        var app: Data?
        var savedAt: Data?
        var summary: Data?
        var row: Data?
        var saveVersion: Data?
        var worldRange: Range<Int64>?

        // AutosaveHeader / SavedMap fields inside game.world
        var sawWorldObject = false
        var sawNonObjectWorld = false
        var clock: Data?
        var economy: Data?
        var nextStationID: Data?
        var nextTrainID: Data?
        var bounds: Data?
        var geoAnchor: Data?
        var geoAnchorBounds: Data?
        var stationsArray: Bool?
        var trainsArray: Bool?

        // LegacyGrid ("map" before save version 6)
        var sawMap = false
        var mapValid = false
        var mapWidth: Data?
        var mapHeight: Data?
        var hasTiles = false
        var tilesCount = 0
        var hasOccupied = false
        var occupiedCount = 0
    }

    private static func scan(_ cursor: inout ByteCursor, includeAutosaveMap: Bool) throws -> ScanResult {
        var fields = CapturedFields()
        try cursor.skipWhitespace()
        guard try cursor.peek() == 0x7B else { throw ScanError.invalidJSON } // '{'
        try scanRootObject(&cursor, fields: &fields, includeAutosaveMap: includeAutosaveMap)
        try cursor.skipWhitespace()
        guard try cursor.peek() == nil else { throw ScanError.invalidJSON }

        let headerJSON = assembleHeaderJSON(from: fields)
        let worldRange = fields.worldRange
        if !includeAutosaveMap {
            return ScanResult(
                headerJSON: headerJSON,
                autosaveMapJSON: nil,
                worldByteRange: worldRange,
                duplicateBoundsAndMap: false,
                legacyMapFailure: false
            )
        }
        let duplicateBoundsAndMap = fields.bounds != nil && fields.sawMap
        var legacyFailure = false
        var syntheticBounds: Data?
        if fields.bounds == nil, fields.sawMap {
            if let resolved = validatedLegacyBounds(from: fields) {
                syntheticBounds = resolved
            } else {
                legacyFailure = true
            }
        }
        let mapJSON = assembleAutosaveMapJSON(from: fields, legacyBounds: syntheticBounds)
        return ScanResult(
            headerJSON: headerJSON,
            autosaveMapJSON: mapJSON,
            worldByteRange: worldRange,
            duplicateBoundsAndMap: duplicateBoundsAndMap,
            legacyMapFailure: legacyFailure
        )
    }

    private static func validatedLegacyBounds(from fields: CapturedFields) -> Data? {
        guard fields.mapValid,
              let widthData = fields.mapWidth,
              let heightData = fields.mapHeight,
              let width = try? JSONDecoder().decode(Int.self, from: widthData),
              let height = try? JSONDecoder().decode(Int.self, from: heightData),
              (1...1024).contains(width),
              (1...1024).contains(height),
              fields.hasTiles != fields.hasOccupied else { return nil }
        let expected = fields.hasTiles ? width * height : 0
        let actual = fields.hasTiles ? fields.tilesCount : fields.occupiedCount
        guard actual == expected else { return nil }
        return Data(#"{"width":\#(Int64(width) * 1024),"height":\#(Int64(height) * 1024)}"#.utf8)
    }

    private static func scanRootObject(_ cursor: inout ByteCursor, fields: inout CapturedFields, includeAutosaveMap: Bool) throws {
        try scanObject(&cursor) { cursor, key in
            switch key {
            case "app":
                fields.app = try scanCapturedValue(&cursor, limit: maxScalarBytes)
            case "savedAt":
                fields.savedAt = try scanCapturedValue(&cursor, limit: maxScalarBytes)
            case "summary":
                fields.summary = try scanCapturedValue(&cursor, limit: maxSummaryBytes)
            case "row":
                fields.row = try scanCapturedValue(&cursor, limit: maxScalarBytes)
            case "game":
                try cursor.skipWhitespace()
                if try cursor.peek() == 0x7B {
                    try scanGameObject(&cursor, fields: &fields, includeAutosaveMap: includeAutosaveMap)
                } else {
                    try skipValue(&cursor)
                }
            default:
                try skipValue(&cursor)
            }
        }
    }

    private static func scanGameObject(_ cursor: inout ByteCursor, fields: inout CapturedFields, includeAutosaveMap: Bool) throws {
        try scanObject(&cursor) { cursor, key in
            switch key {
            case "saveVersion":
                fields.saveVersion = try scanCapturedValue(&cursor, limit: maxScalarBytes)
            case "world":
                try cursor.skipWhitespace()
                let start = cursor.offset
                if includeAutosaveMap {
                    if try cursor.peek() == 0x7B {
                        fields.sawWorldObject = true
                        fields.sawNonObjectWorld = false
                        try scanWorldObject(&cursor, fields: &fields)
                    } else {
                        fields.sawNonObjectWorld = true
                        try skipValue(&cursor)
                    }
                } else {
                    try skipValue(&cursor)
                }
                let end = cursor.offset
                fields.worldRange = start..<end
            default:
                try skipValue(&cursor)
            }
        }
    }

    private static func scanWorldObject(_ cursor: inout ByteCursor, fields: inout CapturedFields) throws {
        try scanObject(&cursor) { cursor, key in
            switch key {
            case "clock":
                fields.clock = try scanCapturedValue(&cursor, limit: maxScalarBytes)
            case "economy":
                fields.economy = try scanCapturedValue(&cursor, limit: maxSummaryBytes)
            case "nextStationID":
                fields.nextStationID = try scanCapturedValue(&cursor, limit: maxScalarBytes)
            case "nextTrainID":
                fields.nextTrainID = try scanCapturedValue(&cursor, limit: maxScalarBytes)
            case "bounds":
                fields.bounds = try scanCapturedValue(&cursor, limit: maxScalarBytes)
            case "geoAnchor":
                fields.geoAnchor = try scanCapturedValue(&cursor, limit: maxScalarBytes)
            case "geoAnchorBounds":
                fields.geoAnchorBounds = try scanCapturedValue(&cursor, limit: maxScalarBytes)
            case "stations":
                fields.stationsArray = try skipValueCheckingIsArray(&cursor)
            case "trains":
                fields.trainsArray = try skipValueCheckingIsArray(&cursor)
            case "map":
                fields.sawMap = true
                try cursor.skipWhitespace()
                if try cursor.peek() == 0x7B {
                    fields.mapValid = true
                    try scanLegacyMapObject(&cursor, fields: &fields)
                } else {
                    fields.mapValid = false
                    try skipValue(&cursor)
                }
            default:
                try skipValue(&cursor)
            }
        }
    }

    private static func scanLegacyMapObject(_ cursor: inout ByteCursor, fields: inout CapturedFields) throws {
        try scanObject(&cursor) { cursor, key in
            switch key {
            case "width":
                fields.mapWidth = try scanCapturedValue(&cursor, limit: maxScalarBytes)
            case "height":
                fields.mapHeight = try scanCapturedValue(&cursor, limit: maxScalarBytes)
            case "tiles":
                fields.hasTiles = true
                if let count = try countTopLevelArrayElements(&cursor) {
                    fields.tilesCount = count
                } else {
                    fields.mapValid = false
                }
            case "occupied":
                fields.hasOccupied = true
                if let count = try countTopLevelArrayElements(&cursor) {
                    fields.occupiedCount = count
                } else {
                    fields.mapValid = false
                }
            default:
                try skipValue(&cursor)
            }
        }
    }

    // MARK: - Small JSON reassembly for Codable validation

    private static func assembleHeaderJSON(from fields: CapturedFields) -> Data {
        var out: [UInt8] = [0x7B] // '{'
        var first = true
        func appendEntry(_ key: String, raw: Data?) {
            guard let raw else { return }
            if !first { out.append(0x2C) } // ','
            first = false
            out.append(0x22)
            out.append(contentsOf: key.utf8)
            out.append(contentsOf: [0x22, 0x3A]) // "\":"
            out.append(contentsOf: raw)
        }
        appendEntry("app", raw: fields.app)
        appendEntry("savedAt", raw: fields.savedAt)
        appendEntry("summary", raw: fields.summary)
        if let saveVersion = fields.saveVersion {
            var game = Data([0x7B])
            game.append(contentsOf: #""saveVersion":"#.utf8)
            game.append(saveVersion)
            game.append(0x7D)
            appendEntry("game", raw: game)
        }
        appendEntry("row", raw: fields.row)
        out.append(0x7D) // '}'
        return Data(out)
    }

    private static func assembleAutosaveMapJSON(from fields: CapturedFields, legacyBounds: Data?) -> Data? {
        guard fields.sawWorldObject, !fields.sawNonObjectWorld else { return nil }
        var out: [UInt8] = [0x7B]
        var first = true
        func appendEntry(_ key: String, raw: Data?) {
            guard let raw else { return }
            if !first { out.append(0x2C) }
            first = false
            out.append(0x22)
            out.append(contentsOf: key.utf8)
            out.append(contentsOf: [0x22, 0x3A])
            out.append(contentsOf: raw)
        }
        appendEntry("clock", raw: fields.clock)
        appendEntry("economy", raw: fields.economy)
        appendEntry("nextStationID", raw: fields.nextStationID)
        appendEntry("nextTrainID", raw: fields.nextTrainID)
        appendEntry("bounds", raw: fields.bounds ?? legacyBounds)
        appendEntry("geoAnchor", raw: fields.geoAnchor)
        appendEntry("geoAnchorBounds", raw: fields.geoAnchorBounds)
        if let stationsArray = fields.stationsArray {
            appendEntry("stations", raw: stationsArray ? Data("[]".utf8) : Data("null".utf8))
        }
        if let trainsArray = fields.trainsArray {
            appendEntry("trains", raw: trainsArray ? Data("[]".utf8) : Data("null".utf8))
        }
        out.append(0x7D)
        return Data(out)
    }

    // MARK: - Low-level JSON object & value scanners

    private static func scanObject(_ cursor: inout ByteCursor, onMember: (inout ByteCursor, String) throws -> Void) throws {
        try cursor.skipWhitespace()
        guard try cursor.advance() == 0x7B else { throw ScanError.invalidJSON } // '{'
        try cursor.skipWhitespace()
        if try cursor.peek() == 0x7D {
            _ = try cursor.advance()
            return
        }
        while true {
            try cursor.skipWhitespace()
            guard let key = try scanKeyString(&cursor) else { throw ScanError.invalidJSON }
            try cursor.skipWhitespace()
            guard try cursor.advance() == 0x3A else { throw ScanError.invalidJSON } // ':'
            try onMember(&cursor, key)
            try cursor.skipWhitespace()
            guard let sep = try cursor.advance() else { throw ScanError.invalidJSON }
            if sep == 0x7D { return } // '}'
            guard sep == 0x2C else { throw ScanError.invalidJSON } // ','
        }
    }

    private static func scanKeyString(_ cursor: inout ByteCursor) throws -> String? {
        try cursor.skipWhitespace()
        guard try cursor.peek() == 0x22 else { return nil }
        cursor.beginCapture(limit: 4096)
        var sawEscape = false
        try scanJSONString(&cursor, sawEscape: &sawEscape)
        guard let raw = cursor.endCapture() else {
            // Very long keys are never valid CodingKeys we need to capture.
            return ""
        }
        if !sawEscape {
            // Strip surrounding quotes and view UTF-8 directly.
            guard raw.count >= 2 else { throw ScanError.invalidJSON }
            return String(decoding: raw.dropFirst().dropLast(), as: UTF8.self)
        }
        return try? JSONDecoder().decode(String.self, from: raw)
    }

    private static func scanCapturedValue(_ cursor: inout ByteCursor, limit: Int) throws -> Data? {
        try cursor.skipWhitespace()
        cursor.beginCapture(limit: limit)
        try skipValue(&cursor)
        return cursor.endCapture()
    }

    private static func skipValueCheckingIsArray(_ cursor: inout ByteCursor) throws -> Bool {
        try cursor.skipWhitespace()
        let isArray = try cursor.peek() == 0x5B
        try skipValue(&cursor)
        return isArray
    }

    private static func countTopLevelArrayElements(_ cursor: inout ByteCursor) throws -> Int? {
        try cursor.skipWhitespace()
        guard try cursor.peek() == 0x5B else {
            try skipValue(&cursor)
            return nil
        }
        return try scanCompositeValue(&cursor, countRootArrayElements: true)
    }

    private static func skipValue(_ cursor: inout ByteCursor) throws {
        try cursor.skipWhitespace()
        guard let next = try cursor.peek() else { throw ScanError.invalidJSON }
        if next == 0x7B || next == 0x5B {
            _ = try scanCompositeValue(&cursor, countRootArrayElements: false)
        } else {
            try scanScalar(&cursor, firstByte: next)
        }
    }

    private enum Frame {
        case objectKeyOrEnd
        case objectKey
        case objectColon
        case objectCommaOrEnd
        case arrayValueOrEnd
        case arrayValue
        case arrayCommaOrEnd
    }

    @discardableResult
    private static func scanCompositeValue(_ cursor: inout ByteCursor, countRootArrayElements: Bool) throws -> Int {
        guard let opener = try cursor.advance() else { throw ScanError.invalidJSON }
        var stack: [Frame] = [opener == 0x7B ? .objectKeyOrEnd : .arrayValueOrEnd]
        var rootElementCount = 0

        func pushOrScanValue(afterOpening: UInt8) throws {
            if afterOpening == 0x7B || afterOpening == 0x5B {
                guard stack.count < maxDepth else { throw ScanError.invalidJSON }
                _ = try cursor.advance()
                stack.append(afterOpening == 0x7B ? .objectKeyOrEnd : .arrayValueOrEnd)
            } else {
                try scanScalar(&cursor, firstByte: afterOpening)
            }
        }

        while !stack.isEmpty {
            try cursor.skipWhitespace()
            guard let byte = try cursor.peek() else { throw ScanError.invalidJSON }
            let top = stack.count - 1
            switch stack[top] {
            case .objectKeyOrEnd:
                if byte == 0x7D {
                    _ = try cursor.advance()
                    stack.removeLast()
                } else if byte == 0x22 {
                    try scanJSONString(&cursor)
                    stack[top] = .objectColon
                } else {
                    throw ScanError.invalidJSON
                }
            case .objectKey:
                guard byte == 0x22 else { throw ScanError.invalidJSON }
                try scanJSONString(&cursor)
                stack[top] = .objectColon
            case .objectColon:
                guard byte == 0x3A else { throw ScanError.invalidJSON }
                _ = try cursor.advance()
                try cursor.skipWhitespace()
                guard let valByte = try cursor.peek() else { throw ScanError.invalidJSON }
                stack[top] = .objectCommaOrEnd
                try pushOrScanValue(afterOpening: valByte)
            case .objectCommaOrEnd:
                if byte == 0x2C {
                    _ = try cursor.advance()
                    stack[top] = .objectKey
                } else if byte == 0x7D {
                    _ = try cursor.advance()
                    stack.removeLast()
                } else {
                    throw ScanError.invalidJSON
                }
            case .arrayValueOrEnd:
                if byte == 0x5D {
                    _ = try cursor.advance()
                    stack.removeLast()
                } else {
                    if countRootArrayElements && stack.count == 1 { rootElementCount += 1 }
                    stack[top] = .arrayCommaOrEnd
                    try pushOrScanValue(afterOpening: byte)
                }
            case .arrayValue:
                if countRootArrayElements && stack.count == 1 { rootElementCount += 1 }
                stack[top] = .arrayCommaOrEnd
                try pushOrScanValue(afterOpening: byte)
            case .arrayCommaOrEnd:
                if byte == 0x2C {
                    _ = try cursor.advance()
                    stack[top] = .arrayValue
                } else if byte == 0x5D {
                    _ = try cursor.advance()
                    stack.removeLast()
                } else {
                    throw ScanError.invalidJSON
                }
            }
        }
        return rootElementCount
    }

    private static func scanScalar(_ cursor: inout ByteCursor, firstByte: UInt8) throws {
        switch firstByte {
        case 0x22: // '"'
            try scanJSONString(&cursor)
        case 0x74: // 't' -> true
            try consumeExact(&cursor, bytes: [0x74, 0x72, 0x75, 0x65])
        case 0x66: // 'f' -> false
            try consumeExact(&cursor, bytes: [0x66, 0x61, 0x6C, 0x73, 0x65])
        case 0x6E: // 'n' -> null
            try consumeExact(&cursor, bytes: [0x6E, 0x75, 0x6C, 0x6C])
        case 0x2D, 0x30...0x39:
            try scanJSONNumber(&cursor)
        default:
            throw ScanError.invalidJSON
        }
    }

    private static func consumeExact(_ cursor: inout ByteCursor, bytes: [UInt8]) throws {
        for expected in bytes {
            guard try cursor.advance() == expected else { throw ScanError.invalidJSON }
        }
    }

    private static func scanJSONNumber(_ cursor: inout ByteCursor) throws {
        if try cursor.peek() == 0x2D { _ = try cursor.advance() }
        guard let firstDigit = try cursor.advance() else { throw ScanError.invalidJSON }
        if firstDigit == 0x30 {
            // Leading zero cannot be followed directly by another digit.
            if let next = try cursor.peek(), (0x30...0x39).contains(next) {
                throw ScanError.invalidJSON
            }
        } else if (0x31...0x39).contains(firstDigit) {
            while let next = try cursor.peek(), (0x30...0x39).contains(next) {
                _ = try cursor.advance()
            }
        } else {
            throw ScanError.invalidJSON
        }
        if try cursor.peek() == 0x2E { // '.'
            _ = try cursor.advance()
            guard let fracFirst = try cursor.advance(), (0x30...0x39).contains(fracFirst) else {
                throw ScanError.invalidJSON
            }
            while let next = try cursor.peek(), (0x30...0x39).contains(next) {
                _ = try cursor.advance()
            }
        }
        if let exp = try cursor.peek(), exp == 0x65 || exp == 0x45 { // 'e' or 'E'
            _ = try cursor.advance()
            if let sign = try cursor.peek(), sign == 0x2B || sign == 0x2D {
                _ = try cursor.advance()
            }
            guard let expFirst = try cursor.advance(), (0x30...0x39).contains(expFirst) else {
                throw ScanError.invalidJSON
            }
            while let next = try cursor.peek(), (0x30...0x39).contains(next) {
                _ = try cursor.advance()
            }
        }
    }

    private static func scanJSONString(_ cursor: inout ByteCursor) throws {
        var unused = false
        try scanJSONString(&cursor, sawEscape: &unused)
    }

    private static func scanJSONString(_ cursor: inout ByteCursor, sawEscape: inout Bool) throws {
        guard try cursor.advance() == 0x22 else { throw ScanError.invalidJSON } // '"'
        while true {
            if !cursor.isCapturing, try cursor.skipPlainStringASCIIBytesIfPossible() {
                continue
            }
            guard let b = try cursor.advance() else { throw ScanError.invalidJSON }
            if b == 0x22 { return } // '"'
            if b < 0x20 { throw ScanError.invalidJSON }
            if b == 0x5C { // '\'
                sawEscape = true
                guard let esc = try cursor.advance() else { throw ScanError.invalidJSON }
                switch esc {
                case 0x22, 0x5C, 0x2F, 0x62, 0x66, 0x6E, 0x72, 0x74:
                    break
                case 0x75: // 'u'
                    for _ in 0..<4 {
                        guard let h = try cursor.advance(), isHexDigit(h) else { throw ScanError.invalidJSON }
                    }
                default:
                    throw ScanError.invalidJSON
                }
            } else if b >= 0x80 {
                try validateUTF8Sequence(&cursor, lead: b)
            }
        }
    }

    private static func validateUTF8Sequence(_ cursor: inout ByteCursor, lead: UInt8) throws {
        if lead <= 0xC1 { throw ScanError.invalidJSON }
        if lead <= 0xDF {
            guard let b1 = try cursor.advance(), (0x80...0xBF).contains(b1) else { throw ScanError.invalidJSON }
        } else if lead <= 0xEF {
            guard let b1 = try cursor.advance(), (0x80...0xBF).contains(b1) else { throw ScanError.invalidJSON }
            if lead == 0xE0 && b1 < 0xA0 { throw ScanError.invalidJSON }
            if lead == 0xED && b1 > 0x9F { throw ScanError.invalidJSON }
            guard let b2 = try cursor.advance(), (0x80...0xBF).contains(b2) else { throw ScanError.invalidJSON }
        } else if lead <= 0xF4 {
            guard let b1 = try cursor.advance(), (0x80...0xBF).contains(b1) else { throw ScanError.invalidJSON }
            if lead == 0xF0 && b1 < 0x90 { throw ScanError.invalidJSON }
            if lead == 0xF4 && b1 > 0x8F { throw ScanError.invalidJSON }
            guard let b2 = try cursor.advance(), (0x80...0xBF).contains(b2),
                  let b3 = try cursor.advance(), (0x80...0xBF).contains(b3) else { throw ScanError.invalidJSON }
        } else {
            throw ScanError.invalidJSON
        }
    }

    private static func isHexDigit(_ byte: UInt8) -> Bool {
        (0x30...0x39).contains(byte) || (0x41...0x46).contains(byte) || (0x61...0x66).contains(byte)
    }

    // MARK: - Buffered byte cursor

    private struct ByteCursor {
        private var buffer: [UInt8] = []
        private var index: Int = 0
        private var consumedFromPriorChunks: Int64 = 0
        private var reachedEOF = false
        private let readChunk: () throws -> Data?

        private var captureBuffer: [UInt8]?
        private var captureLimit: Int = 0
        private var captureOverflowed = false

        var isCapturing: Bool { captureBuffer != nil }
        var offset: Int64 { consumedFromPriorChunks + Int64(index) }

        init(chunkSize _: Int, readChunk: @escaping () throws -> Data?) {
            self.readChunk = readChunk
        }

        mutating func beginCapture(limit: Int) {
            captureBuffer = []
            captureBuffer?.reserveCapacity(min(limit, 512))
            captureLimit = limit
            captureOverflowed = false
        }

        mutating func endCapture() -> Data? {
            defer {
                captureBuffer = nil
                captureLimit = 0
                captureOverflowed = false
            }
            guard !captureOverflowed, let bytes = captureBuffer else { return nil }
            return Data(bytes)
        }

        mutating func peek() throws -> UInt8? {
            if index < buffer.count { return buffer[index] }
            guard try refill() else { return nil }
            return buffer[index]
        }

        mutating func advance() throws -> UInt8? {
            guard let byte = try peek() else { return nil }
            index += 1
            if captureBuffer != nil && !captureOverflowed {
                if (captureBuffer?.count ?? 0) < captureLimit {
                    captureBuffer?.append(byte)
                } else {
                    captureOverflowed = true
                    captureBuffer = []
                }
            }
            return byte
        }

        mutating func skipWhitespace() throws {
            while let b = try peek(), b == 0x20 || b == 0x09 || b == 0x0A || b == 0x0D {
                _ = try advance()
            }
        }

        /// Fast inner skip for unescaped printable ASCII inside ignored JSON
        /// strings (e.g. skipped `world` payload). Returns `true` when it
        /// consumed bytes across the chunk and caller should continue.
        mutating func skipPlainStringASCIIBytesIfPossible() throws -> Bool {
            if index >= buffer.count {
                guard try refill() else { return false }
            }
            let start = index
            var i = start
            let end = buffer.count
            while i < end {
                let b = buffer[i]
                if b < 0x20 || b >= 0x80 || b == 0x22 || b == 0x5C {
                    break
                }
                i += 1
            }
            guard i > start else { return false }
            index = i
            return i == end
        }

        private mutating func refill() throws -> Bool {
            guard !reachedEOF else { return false }
            consumedFromPriorChunks += Int64(buffer.count)
            index = 0
            buffer.removeAll(keepingCapacity: true)
            let next: Data?
            do {
                next = try readChunk()
            } catch {
                throw ScanError.ioError
            }
            // Decision 1595: an empty chunk is the end of the file too, as
            // `nil` is; a reader that keeps answering with no bytes must not
            // keep the scan going round for ever.
            guard let next, !next.isEmpty else {
                reachedEOF = true
                return false
            }
            buffer.append(contentsOf: next)
            return true
        }
    }
}
