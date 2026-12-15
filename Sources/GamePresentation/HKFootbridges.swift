import Foundation

// Decision 1463 (Phase B4 brought into the game): Hong Kong's footbridges,
// elevated walkways and the stairs, ramps, escalators and lifts that land
// them (`MapPacks/hongkong/footbridges.dat`, `HKFB` version 1, written by
// `tools/hk-map/build_hk_footbridges.py`, decision 1459, whose docstring
// gives the format) from the Lands Department's 3D Pedestrian Network.
// Little-endian; positions on the HK1980 Grid in centimetres, levels in
// centimetres over the Principal Datum (the map's heights are the same
// Lands Department terrain model's, so on the same datum).
//
// Read whole once (some 420 kB), into arrays, with each line of a bridge
// and each landing put in a 250 m square of the grid by its middle (a
// line's) or its foot (a landing's), so a 3D block asks only for what
// lies in it (``HKFootbridges/lineNumbers(in:frame:)``). A line is drawn by the
// block its middle lies in, so a block built apart draws what the whole
// scene draws there (decision 359).

/// Decision 1463: Hong Kong's footbridges (`footbridges.dat`).
public final class HKFootbridges: Sendable {
    /// How a bridge is roofed: the file's category.
    public enum Category: UInt8, Sendable, CaseIterable {
        /// Open to the sky, parapets each side.
        case open = 0
        /// Most of its length under a roof (`WeatherProof` 1).
        case covered = 1
        /// Most of its length indoors (`Location` 2): an enclosed link.
        case enclosed = 2
    }

    /// What lands a bridge on the street: the network's `FeatureType`.
    public enum LandingKind: UInt8, Sendable, CaseIterable {
        case escalator = 8
        case lift = 10
        case ramp = 11
        case staircase = 12
    }

    public struct Bridge: Sendable {
        public let category: Category
        /// 0 none, else 1 + the tool's `CORRIDORS` index.
        public let corridor: UInt8
        /// Metres.
        public let width: Float
        /// The deck's median height over the network's own street-level
        /// points round it, metres; `nil` where it had none near.
        public let rise: Float?
        /// Metres, as surveyed (before simplification).
        public let length: Float
        public let nameEN: String
        public let nameTC: String
        /// Its lines: indices into ``lineVertices``.
        public let lines: Range<Int>
    }

    /// A point of a line: HK1980 easting and northing, and the level over
    /// the Principal Datum, all in centimetres.
    public struct Vertex: Equatable, Sendable {
        public let easting: Int32
        public let northing: Int32
        public let level: Int32
    }

    public struct Landing: Sendable {
        public let bridge: Int
        public let kind: LandingKind
        /// Tenths of a degree clockwise from grid north, foot to top.
        public let heading: Int16
        /// Centimetres on the grid and over the Principal Datum.
        public let easting: Int32
        public let northing: Int32
        public let top: Int32
        public let foot: Int32
    }

    public let bridges: [Bridge]
    /// Each line's vertices: a range of ``vertices``.
    public let lineVertices: [Range<Int>]
    /// Each line's bridge.
    public let lineBridges: [Int]
    public let vertices: [Vertex]
    public let landings: [Landing]
    /// The box of every line's vertex, centimetres on the grid.
    public let box: (minE: Int32, minN: Int32, maxE: Int32, maxN: Int32)

    /// The side of the squares the lines and landings are filed in, metres.
    static let cell = 250.0
    private let lineCells: [Int64: [Int32]]
    private let landingCells: [Int64: [Int32]]

    static let magic = "HKFB"
    static let version = 1
    static let headerSize = 40
    /// A bridge whose deck's height over the ground is unknown.
    static let unknownRise: Int16 = -32768

    /// Reads `footbridges.dat`. Throws for a file out of shape: the wrong
    /// magic or version, cut short, bytes left over, a count that does not
    /// match, a category or landing kind the format has not, or a landing
    /// of a bridge it has not.
    public init(data: Data) throws {
        var read = LittleEndianReader(bytes: [UInt8](data))
        guard read.bytes.count >= Self.headerSize else { throw read.damaged("shorter than its header") }
        guard read.bytes.prefix(4).elementsEqual(Self.magic.utf8) else { throw read.damaged("not \(Self.magic)") }
        read.at = 4
        guard try read.u16() == Self.version else { throw read.damaged("not version \(Self.version)") }
        _ = try read.u16()
        box = (try read.i32(), try read.i32(), try read.i32(), try read.i32())
        let bridgeCount = Int(try read.u32()), landingCount = Int(try read.u32()), vertexCount = Int(try read.u32())
        _ = try read.u32()
        // Each bridge takes 14 bytes at least, a landing 24, a vertex 12.
        guard bridgeCount * 14 + landingCount * 24 + vertexCount * 12 <= read.bytes.count else { throw read.damaged("counts past its end") }
        var bridges: [Bridge] = [], lineVertices: [Range<Int>] = [], lineBridges: [Int] = [], vertices: [Vertex] = []
        bridges.reserveCapacity(bridgeCount)
        vertices.reserveCapacity(vertexCount)
        for number in 0..<bridgeCount {
            guard let category = Category(rawValue: try read.u8()) else { throw read.damaged("bridge \(number): no such category") }
            let corridor = try read.u8()
            let lineCount = Int(try read.u16())
            let width = Float(try read.u16()) / 10
            let rise = try read.i16()
            let length = Float(try read.u32()) / 10
            let nameEN = try read.shortText(), nameTC = try read.shortText()
            guard lineCount > 0 else { throw read.damaged("bridge \(number): no lines") }
            let firstLine = lineVertices.count
            for _ in 0..<lineCount {
                let count = Int(try read.u16())
                guard count >= 2 else { throw read.damaged("bridge \(number): a line of \(count) points") }
                let first = vertices.count
                for _ in 0..<count {
                    vertices.append(Vertex(easting: try read.i32(), northing: try read.i32(), level: try read.i32()))
                }
                lineVertices.append(first..<vertices.count)
                lineBridges.append(number)
            }
            bridges.append(Bridge(category: category, corridor: corridor, width: width, rise: rise == Self.unknownRise ? nil : Float(rise) / 10,
                                  length: length, nameEN: nameEN, nameTC: nameTC, lines: firstLine..<lineVertices.count))
        }
        guard vertices.count == vertexCount else { throw read.damaged("\(vertices.count) vertices, the header says \(vertexCount)") }
        var landings: [Landing] = []
        landings.reserveCapacity(landingCount)
        for number in 0..<landingCount {
            let bridge = Int(try read.u32())
            guard let kind = LandingKind(rawValue: try read.u8()) else { throw read.damaged("landing \(number): no such kind") }
            _ = try read.u8()
            let heading = try read.i16()
            let landing = Landing(bridge: bridge, kind: kind, heading: heading, easting: try read.i32(), northing: try read.i32(),
                                  top: try read.i32(), foot: try read.i32())
            guard bridge < bridgeCount, (0..<3600).contains(heading) else { throw read.damaged("landing \(number) out of range") }
            landings.append(landing)
        }
        guard read.at == read.bytes.count else { throw read.damaged("\(read.bytes.count - read.at) bytes left over") }
        self.bridges = bridges
        self.lineVertices = lineVertices
        self.lineBridges = lineBridges
        self.vertices = vertices
        self.landings = landings
        var lineCells: [Int64: [Int32]] = [:]
        for (line, range) in lineVertices.enumerated() {
            let middle = Self.middle(of: vertices[range])
            lineCells[Self.cellKey(easting: middle.easting, northing: middle.northing), default: []].append(Int32(line))
        }
        var landingCells: [Int64: [Int32]] = [:]
        for (number, landing) in landings.enumerated() {
            landingCells[Self.cellKey(easting: Double(landing.easting) / 100, northing: Double(landing.northing) / 100), default: []].append(Int32(number))
        }
        self.lineCells = lineCells
        self.landingCells = landingCells
    }

    /// The middle of a line's box on the grid, metres (the tool's middle).
    static func middle(of points: ArraySlice<Vertex>) -> (easting: Double, northing: Double) {
        var minE = Int32.max, minN = Int32.max, maxE = Int32.min, maxN = Int32.min
        for p in points {
            minE = min(minE, p.easting)
            maxE = max(maxE, p.easting)
            minN = min(minN, p.northing)
            maxN = max(maxN, p.northing)
        }
        return ((Double(minE) + Double(maxE)) / 200, (Double(minN) + Double(maxN)) / 200)
    }

    static func cellKey(easting: Double, northing: Double) -> Int64 {
        Int64((easting / cell).rounded(.down)) << 32 | Int64(UInt32(truncatingIfNeeded: Int64((northing / cell).rounded(.down))))
    }

    /// The numbers, in the file's order, of what is filed in the squares
    /// reaching the world `region` of a world laid over the Earth by
    /// `frame` (and a little round it): those whose own place may lie in
    /// it. The caller keeps those whose place does.
    static func candidates(in cells: [Int64: [Int32]], region: WorldRegion, frame: RealWorldFrame) -> [Int] {
        let northWest = frame.coordinate(worldX: region.minX, worldY: region.minY)
        let southEast = frame.coordinate(worldX: region.maxX, worldY: region.maxY)
        let box = HK1980Grid.box(south: min(northWest.latitude, southEast.latitude), west: min(northWest.longitude, southEast.longitude),
                                 north: max(northWest.latitude, southEast.latitude), east: max(northWest.longitude, southEast.longitude),
                                 margin: 50)
        let firstColumn = Int64((box.minE / cell).rounded(.down)), lastColumn = Int64((box.maxE / cell).rounded(.down))
        let firstRow = Int64((box.minN / cell).rounded(.down)), lastRow = Int64((box.maxN / cell).rounded(.down))
        guard lastColumn - firstColumn < 4_000, lastRow - firstRow < 4_000 else { return [] }
        var found: [Int] = []
        for column in firstColumn...lastColumn {
            for row in firstRow...lastRow {
                if let list = cells[column << 32 | Int64(UInt32(truncatingIfNeeded: row))] { found.append(contentsOf: list.map { Int($0) }) }
            }
        }
        return found.sorted()
    }

    /// Whether world point (`x`, `y`) lies in `region`, its east and south
    /// edges left out, so a point on the line between two blocks is one
    /// block's alone.
    static func holds(_ region: WorldRegion, x: Double, y: Double) -> Bool {
        x >= region.minX && x < region.maxX && y >= region.minY && y < region.maxY
    }

    /// Where grid point (`easting`, `northing`), metres, lies in a world
    /// laid over the Earth by `frame`, in world units.
    static func world(easting: Double, northing: Double, frame: RealWorldFrame) -> (x: Double, y: Double) {
        let place = HK1980Grid.coordinate(easting: easting, northing: northing)
        return frame.worldPosition(latitude: place.latitude, longitude: place.longitude)
    }

    /// The lines whose middle lies in world `region`, in the file's order.
    func lineNumbers(in region: WorldRegion, frame: RealWorldFrame) -> [Int] {
        Self.candidates(in: lineCells, region: region, frame: frame).filter { line in
            let middle = Self.middle(of: vertices[lineVertices[line]])
            let at = Self.world(easting: middle.easting, northing: middle.northing, frame: frame)
            return Self.holds(region, x: at.x, y: at.y)
        }
    }

    /// The landings whose foot lies in world `region`, in the file's order.
    func landingNumbers(in region: WorldRegion, frame: RealWorldFrame) -> [Int] {
        Self.candidates(in: landingCells, region: region, frame: frame).filter { number in
            let landing = self.landings[number]
            let at = Self.world(easting: Double(landing.easting) / 100, northing: Double(landing.northing) / 100, frame: frame)
            return Self.holds(region, x: at.x, y: at.y)
        }
    }
}

/// Decision 1463: reads the little-endian numbers of `footbridges.dat`
/// and `slopes.dat`, throwing for one past the end.
struct LittleEndianReader {
    let bytes: [UInt8]
    var at = 0

    func damaged(_ why: String) -> DecodingError {
        DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Damaged at byte \(at): \(why)."))
    }

    private mutating func take(_ size: Int) throws -> UInt64 {
        guard size <= bytes.count - at else { throw damaged("cut short") }
        var value: UInt64 = 0
        for index in 0..<size { value |= UInt64(bytes[at + index]) << (8 * UInt64(index)) }
        at += size
        return value
    }

    mutating func u8() throws -> UInt8 { UInt8(try take(1)) }
    mutating func u16() throws -> UInt16 { UInt16(try take(2)) }
    mutating func i16() throws -> Int16 { Int16(bitPattern: UInt16(try take(2))) }
    mutating func u32() throws -> UInt32 { UInt32(try take(4)) }
    mutating func i32() throws -> Int32 { Int32(bitPattern: UInt32(try take(4))) }

    /// A `u8` length and that many bytes of UTF-8.
    mutating func shortText() throws -> String {
        let size = Int(try u8())
        guard size <= bytes.count - at else { throw damaged("a name cut short") }
        let text = String(decoding: bytes[at..<(at + size)], as: UTF8.self)
        at += size
        return text
    }
}
