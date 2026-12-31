import Foundation
import GameCore

// Taiwan's ground height on a real-world map (ARCHITECTURE decision 124):
// the Ministry of the Interior's 20 m terrain model where it reaches (the
// main island and the islets on its sheet; decision 943) and elsewhere the
// Copernicus DEM (GLO-30; GLO-90 where only that is released), on the
// water file's grid (1.875″, some 58 × 53 m), the 3 × 3 median heights the
// steep slopes are found from, in whole metres; rivers and lakes at their
// surface and the open sea at 0 (decision 132; before it all water was 0,
// a pit in every mountain river). Bundled as
// `Resources/RealWorld/taiwan_heights.dat` by
// `tools/real-world-population/build_slope_grid.py`, whose docstring gives
// the format: each row on its own, as varint differences with runs of
// zeros, so a block's corners read only the rows they need of the
// 9,296 × 8,064 grid (150 MB as plain heights).
//
// Only the presentation reads it: a block's corners go to GameCore through
// `GameWorld.setGround(_:)`, and the world saves them, so a save does not
// depend on the file. The heights between the grid's cells are the
// bilinear blend of the four whose middles surround the point, in
// floating point; GameCore gets the corners rounded to whole metres.

/// The ground's height over a grid of Taiwan (decision 124).
public struct HeightGrid: Sendable {
    let north: Double
    let west: Double
    let cellDegrees: Double
    let rows: Int
    let columns: Int
    let version: Int
    /// Where each row's bytes start in the body, and (last) where the last
    /// ends.
    let offsets: [Int]
    /// Decision 1690: the file's own bytes, kept as read (a mapped file
    /// stays mapped, its pages clean and given back under memory
    /// pressure) rather than copied into an array twice.
    let storage: Data
    /// Where the body starts in ``storage``, counted from its first byte
    /// (not from `storage.startIndex`, which a slice moves).
    let bodyStart: Int
    /// The blocks' corners ``ground(of:frame:)`` has worked out, shared by
    /// every copy of this grid.
    let groundMemo = GroundMemo()
    /// Decision 876 (later, PERF-3D-BLOCK-FIXED): the rows ``Reader`` has
    /// unpacked, shared by every copy of this grid and every reader: a
    /// 3D block reading the ground of a bridge's far end unpacked two rows
    /// for each corner of it.
    let rowMemo = RowMemo()
    /// Decision 1176: the surveyed levels of the streets on this ground,
    /// where its pack has them (Hong Kong's).
    public var streetLevels: StreetLevelGrid?
    /// Decision 1463: the footbridges and the man-made slopes on this
    /// ground, where its pack has them (Hong Kong's).
    public var footbridges: HKFootbridges?
    public var slopes: HKSlopes?

    /// Decision 876 (later): rows unpacked (``row(_:)``), at most
    /// ``limit``; past it the memo starts again.
    final class RowMemo: @unchecked Sendable {
        static let limit = 512
        private let lock = NSLock()
        private var rows: [Int: [Int16]?] = [:]

        func row(_ row: Int, unpack: () -> [Int16]?) -> [Int16]? {
            if let known = lock.withLock({ rows[row] }) { return known }
            let found = unpack()
            lock.withLock {
                if rows.count >= Self.limit { rows.removeAll(keepingCapacity: true) }
                rows[row] = found
            }
            return found
        }

        /// The rows it holds now.
        var heldRows: Set<Int> { lock.withLock { Set(rows.keys) } }
    }

    /// Reads the app's heights file. Throws for a file out of shape: the
    /// wrong magic or version, a grid of no cells, or offsets out of order
    /// or past its end. A row is checked as it is read.
    public init(data: Data) throws {
        try self.init(data: data, magic: "TWHG")
    }

    /// Reads a grid of whole numbers in the heights file's form under
    /// `magic` (decision 147: ``CoverageGrid``'s `TWCV`) and any version in
    /// `versions`.
    init(data: Data, magic: String, versions: ClosedRange<Int> = 1...1) throws {
        try self.init(data: data, accepted: versions.map { (magic: magic, version: $0) })
    }

    /// Reads a grid of whole numbers in the heights file's form under any
    /// `(magic, version)` pair in `accepted`.
    init(data: Data, accepted: [(magic: String, version: Int)]) throws {
        func corrupt(_ why: String) -> DecodingError {
            DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: why))
        }
        // Decision 1690: read in place. A `Data` slice's indices start at
        // its `startIndex`; `withUnsafeBytes` counts from its first byte.
        let count = data.count
        func integer(at offset: Int, size: Int) -> UInt64 {
            data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> UInt64 in
                var value: UInt64 = 0
                for byte in 0..<size {
                    value |= UInt64(raw[offset + byte]) << (8 * byte)
                }
                return value
            }
        }
        let header = 4 + 2 + 2 + 8 * 3 + 4 * 2
        guard count >= header else {
            throw corrupt("The heights file is shorter than its header.")
        }
        let fileVersion = Int(integer(at: 4, size: 2))
        guard accepted.contains(where: { data.prefix(4).elementsEqual($0.magic.utf8) && fileVersion == $0.version }) else {
            let expected = accepted.map { "\($0.magic) v\($0.version)" }.joined(separator: " or ")
            throw corrupt("The file starts with \(expected).")
        }
        version = fileVersion
        north = Double(bitPattern: integer(at: 8, size: 8))
        west = Double(bitPattern: integer(at: 16, size: 8))
        cellDegrees = Double(bitPattern: integer(at: 24, size: 8))
        rows = Int(integer(at: 32, size: 4))
        columns = Int(integer(at: 36, size: 4))
        guard north.isFinite, west.isFinite, cellDegrees > 0, (1...1 << 20).contains(rows), (1...1 << 20).contains(columns),
              count >= header + 4 * (rows + 1)
        else {
            throw corrupt("The heights grid needs a corner, a positive cell size, its rows and columns and their offsets.")
        }
        let start = header + 4 * (rows + 1)
        let rowCount = rows
        offsets = data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> [Int] in
            (0...rowCount).map { row in
                let at = header + 4 * row
                return Int(UInt32(raw[at]) | UInt32(raw[at + 1]) << 8 | UInt32(raw[at + 2]) << 16 | UInt32(raw[at + 3]) << 24)
            }
        }
        guard offsets.first == 0, zip(offsets, offsets.dropFirst()).allSatisfy({ $0 <= $1 }), offsets.last == count - start else {
            throw corrupt("The heights file's rows are in order and fill it.")
        }
        storage = data
        bodyStart = start
    }

    /// Row `row`'s heights from the west, in metres, or `nil` for a row
    /// that does not decode to ``columns`` heights.
    func row(_ row: Int) -> [Int16]? {
        storage.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> [Int16]? in
            Self.decode(raw, from: bodyStart + offsets[row], to: bodyStart + offsets[row + 1], columns: columns)
        }
    }

    /// The heights packed in `raw[from..<end]` (one row's varints), or
    /// `nil` when they do not come to `columns`.
    static func decode(_ raw: UnsafeRawBufferPointer, from start: Int, to end: Int, columns: Int) -> [Int16]? {
        var index = start
        var heights: [Int16] = []
        heights.reserveCapacity(columns)
        func varint() -> Int? {
            var value = 0, shift = 0
            while index < end, shift < 35 {
                let byte = raw[index]
                index += 1
                value |= Int(byte & 0x7F) << shift
                if byte < 0x80 { return value }
                shift += 7
            }
            return nil
        }
        var height = 0
        while index < end {
            guard let value = varint() else { return nil }
            if value == 0 {
                guard let count = varint(), count > 0, heights.count + count <= columns else { return nil }
                heights.append(contentsOf: repeatElement(Int16(truncatingIfNeeded: height), count: count))
            } else {
                height += (value >> 1) ^ -(value & 1)
                guard heights.count < columns, Int(Int16.min)...Int(Int16.max) ~= height else { return nil }
                heights.append(Int16(height))
            }
        }
        return heights.count == columns ? heights : nil
    }

    /// Decision 2363: the highest height in each square of `side` × `side`
    /// cells, for the squares `rows` down from the grid's north edge and
    /// `columns` across from its west edge, row by row. A square past the
    /// grid's end counts only the cells it has, and is 0 with none; a row
    /// that does not decode counts as 0, as ``Reader`` reads it.
    ///
    /// Each row goes from the file's bytes straight into its squares and
    /// is kept nowhere: 90 km of the grid is some 1,560 rows, three times
    /// what ``RowMemo`` holds, and would push out the rows the blocks near
    /// the camera are read from.
    public func blockMaxima(rows wantedRows: Range<Int>, columns wantedColumns: Range<Int>, side: Int = 4) -> [Int16] {
        precondition(side > 0, "A square has at least one cell a side")
        let across = wantedColumns.count
        var maxima = [Int16](repeating: .min, count: wantedRows.count * across)
        guard !maxima.isEmpty else { return [] }
        var line = [Int16](repeating: .min, count: across)
        storage.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            for (down, blockRow) in wantedRows.enumerated() {
                for row in max(blockRow * side, 0)..<max(min((blockRow + 1) * side, rows), max(blockRow * side, 0)) {
                    for index in 0..<across { line[index] = .min }
                    let isWhole = Self.forEachRun(raw, from: bodyStart + offsets[row], to: bodyStart + offsets[row + 1], columns: columns) { run, height in
                        let first = max(run.lowerBound / side, wantedColumns.lowerBound)
                        let last = min((run.upperBound - 1) / side, wantedColumns.upperBound - 1)
                        guard first <= last else { return }
                        for block in first...last where line[block - wantedColumns.lowerBound] < height {
                            line[block - wantedColumns.lowerBound] = height
                        }
                    }
                    for index in 0..<across {
                        let height = isWhole ? line[index] : 0
                        if maxima[down * across + index] < height { maxima[down * across + index] = height }
                    }
                }
            }
        }
        for index in maxima.indices where maxima[index] == .min { maxima[index] = 0 }
        return maxima
    }

    /// Decision 2363: ``decode(_:from:to:columns:)`` without the array:
    /// each run of columns at one height, from the west, to `body`. False
    /// for a row that does not come to `columns` heights (`body` may have
    /// had its start by then).
    @inline(__always)
    static func forEachRun(_ raw: UnsafeRawBufferPointer, from start: Int, to end: Int, columns: Int, _ body: (Range<Int>, Int16) -> Void) -> Bool {
        var index = start, column = 0, height = 0
        func varint() -> Int? {
            var value = 0, shift = 0
            while index < end, shift < 35 {
                let byte = raw[index]
                index += 1
                value |= Int(byte & 0x7F) << shift
                if byte < 0x80 { return value }
                shift += 7
            }
            return nil
        }
        while index < end {
            guard let value = varint() else { return false }
            var count = 1
            if value == 0 {
                guard let run = varint(), run > 0 else { return false }
                count = run
            } else {
                height += (value >> 1) ^ -(value & 1)
            }
            guard column + count <= columns, Int(Int16.min)...Int(Int16.max) ~= height else { return false }
            body(column..<(column + count), Int16(height))
            column += count
        }
        return column == columns
    }

    /// Reads rows as asked, each once.
    struct Reader {
        let grid: HeightGrid
        private var rows: [Int: [Int16]] = [:]

        init(_ grid: HeightGrid) {
            self.grid = grid
        }

        /// The height at grid cell `row`, `column`, in metres: 0 outside the
        /// grid (the sea round it) or in a row that does not decode.
        mutating func height(row: Int, column: Int) -> Double {
            guard (0..<grid.rows).contains(row), (0..<grid.columns).contains(column) else { return 0 }
            if rows[row] == nil {
                rows[row] = grid.rowMemo.row(row) { grid.row(row) } ?? []
            }
            guard let heights = rows[row], !heights.isEmpty else { return 0 }
            return Double(heights[column])
        }

        /// Forgets the rows read north of `row`: a caller going south
        /// keeps only the rows it may still need.
        mutating func forgetRows(above row: Int) {
            rows = rows.filter { $0.key >= row }
        }

        /// The grid row whose middle lies at or north of `latitude`: the
        /// first row ``height(latitude:longitude:)`` reads there.
        func row(at latitude: Double) -> Int {
            Int(((grid.north - latitude) / grid.cellDegrees - 0.5).rounded(.down))
        }

        /// The height at `latitude`, `longitude`, in metres: the bilinear
        /// blend of the four cells whose middles surround it.
        mutating func height(latitude: Double, longitude: Double) -> Double {
            let y = (grid.north - latitude) / grid.cellDegrees - 0.5, x = (longitude - grid.west) / grid.cellDegrees - 0.5
            let row = Int(y.rounded(.down)), column = Int(x.rounded(.down))
            let fy = y - Double(row), fx = x - Double(column)
            return height(row: row, column: column) * (1 - fx) * (1 - fy) + height(row: row, column: column + 1) * fx * (1 - fy)
                + height(row: row + 1, column: column) * (1 - fx) * fy + height(row: row + 1, column: column + 1) * fx * fy
        }
    }

    /// The height at `latitude`, `longitude`, in metres (see
    /// ``Reader/height(latitude:longitude:)``).
    public func height(latitude: Double, longitude: Double) -> Double {
        var reader = Reader(self)
        return reader.height(latitude: latitude, longitude: longitude)
    }

    /// The ground at `point` of a world laid over the Earth by `frame`, in
    /// metres.
    public func height(at point: PlanPoint, frame: RealWorldFrame) -> Double {
        let place = frame.coordinate(worldX: Double(point.x), worldY: Double(point.y))
        return height(latitude: place.latitude, longitude: place.longitude)
    }

    /// The corners of `blocks` of a world laid over the Earth by `frame`
    /// (decision 124), each the height there rounded to whole metres, by
    /// row and then column of the blocks; the same corner of two blocks
    /// gets the same height.
    ///
    /// A block's corners are worked out once for each frame and kept
    /// (TRACELAG, decision 521): reading one decodes some twenty of the
    /// grid's rows, and the build tool's preview reads the same blocks
    /// into a copy of the world at every step of a drag.
    public func ground(of blocks: [LandBlock], frame: RealWorldFrame) -> [GroundBlock] {
        groundMemo.ground(of: blocks.sorted(), frame: frame) { workOutGround(of: $0, frame: frame) }
    }

    /// ``ground(of:frame:)`` worked out from the rows, kept nowhere.
    func workOutGround(of blocks: [LandBlock], frame: RealWorldFrame) -> [GroundBlock] {
        var reader = Reader(self)
        let side = GroundBlock.side, length = Double(Land.cellLength)
        return blocks.sorted().compactMap { block in
            // Web Mercator puts a point's latitude by its y alone and its
            // longitude by its x alone.
            let latitudes = (0..<side).map { i in
                frame.coordinate(worldX: 0, worldY: Double(block.row * Land.blockCells + i) * length).latitude
            }
            let longitudes = (0..<side).map { j in
                frame.coordinate(worldX: Double(block.column * Land.blockCells + j) * length, worldY: 0).longitude
            }
            let heights = latitudes.flatMap { latitude in
                longitudes.map { longitude in Int16(clamping: Int(reader.height(latitude: latitude, longitude: longitude).rounded())) }
            }
            return GroundBlock(block: block, heights: heights)
        }
    }
}

extension HeightGrid {
    /// The blocks' corners worked out for one frame (TRACELAG, decision
    /// 521). Locked, since the grid is read off the main actor too; the
    /// corners are worked out outside the lock, and the same block worked
    /// out twice at once comes out the same.
    final class GroundMemo: @unchecked Sendable {
        /// At most this many blocks (some 600 bytes each) are kept; past
        /// it the memo starts again.
        static let limit = 4_096

        private let lock = NSLock()
        private var frame: RealWorldFrame?
        private var blocks: [LandBlock: GroundBlock] = [:]
        private var workedOut = 0

        /// `wanted`'s corners, in its order: those kept, and the rest from
        /// `workOut`, which are kept from now on.
        func ground(of wanted: [LandBlock], frame: RealWorldFrame, workOut: ([LandBlock]) -> [GroundBlock]) -> [GroundBlock] {
            var kept: [LandBlock: GroundBlock] = [:]
            lock.withLock {
                if self.frame != frame {
                    self.frame = frame
                    blocks = [:]
                }
                for block in wanted {
                    kept[block] = blocks[block]
                }
            }
            let missing = wanted.filter { kept[$0] == nil }
            if !missing.isEmpty {
                let fresh = workOut(missing)
                for block in fresh {
                    kept[block.block] = block
                }
                lock.withLock {
                    workedOut += fresh.count
                    guard self.frame == frame else { return }
                    if blocks.count + fresh.count > Self.limit { blocks = [:] }
                    for block in fresh {
                        blocks[block.block] = block
                    }
                }
            }
            return wanted.compactMap { kept[$0] }
        }

        /// How many blocks have been worked out from the rows.
        var blocksWorkedOut: Int {
            lock.withLock { workedOut }
        }
    }
}
