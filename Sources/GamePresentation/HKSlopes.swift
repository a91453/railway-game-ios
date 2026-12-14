import Foundation

// Decision 1463 (Phase B5 brought into the game): Hong Kong's man-made
// slopes and retaining walls (`MapPacks/hongkong/slopes.dat`, `HKSL`
// version 1, written by `tools/hk-map/build_hk_slopes.py`, decision 1459,
// whose docstring gives the format) from the Geotechnical Engineering
// Office's catalogue of slopes, simplified for the game: each slope's face
// is a simplified outline with its class, height and angle and the kind
// of surface the game gives it, and each retaining wall a line, never a
// record of the catalogue. Little-endian; positions on the HK1980 Grid in
// decimetres, each ring's first corner whole and the rest as steps from
// the one before.
//
// Read whole once (some 2.8 MB), into arrays, each face and wall filed
// in every 250 m square of the grid its box reaches: a 3D block asks for
// those that may reach it (``HKSlopes/faceNumbers(in:frame:)``) and draws
// of them only what lies in it (``Map3DHongKongWalkways``).

/// Decision 1463: Hong Kong's man-made slopes (`slopes.dat`).
public final class HKSlopes: Sendable {
    /// The catalogue's class of a slope.
    public enum Kind: UInt8, Sendable, CaseIterable {
        /// C: a cut slope.
        case cut = 1
        /// CR: a cut slope with a retaining wall.
        case cutWithWall = 2
        /// F: a fill slope.
        case fill = 3
        /// FR: a fill slope with a retaining wall.
        case fillWithWall = 4
        /// R: a retaining wall.
        case wall = 5
    }

    /// The surface the game gives a face (the tool's rule; the catalogue
    /// has none).
    public enum Surface: UInt8, Sendable, CaseIterable {
        /// Grassed: gentle slopes and fills.
        case green = 1
        /// Hard: shotcrete or chunam on a steep cut.
        case hard = 2
        /// A wall's face.
        case wall = 3
    }

    public struct Face: Sendable {
        public let kind: Kind
        public let surface: Surface
        /// Degrees, `nil` unknown.
        public let angle: UInt8?
        /// Metres.
        public let height: Float
        /// The wall's height, metres; `nil` for none.
        public let wallHeight: Float?
        /// Its rings (each an outer ring): ranges of ``corners``.
        public let rings: Range<Int>
        /// Its box, decimetres on the grid.
        public let box: (minE: Int32, minN: Int32, maxE: Int32, maxN: Int32)
    }

    /// A corner, decimetres on the grid.
    public struct Corner: Equatable, Sendable {
        public let easting: Int32
        public let northing: Int32
    }

    /// A retaining wall's line (the long axis of its face's smallest
    /// enclosing rectangle).
    public struct Wall: Sendable {
        public let from: Corner
        public let to: Corner
        /// Metres.
        public let height: Float
        public let angle: UInt8?

        /// Metres.
        public var length: Double {
            let de = Double(to.easting) - Double(from.easting), dn = Double(to.northing) - Double(from.northing)
            return (de * de + dn * dn).squareRoot() / 10
        }
    }

    public let faces: [Face]
    /// Each ring's corners: a range of ``corners``.
    public let ringCorners: [Range<Int>]
    public let corners: [Corner]
    public let walls: [Wall]
    /// The box of every corner, decimetres on the grid.
    public let box: (minE: Int32, minN: Int32, maxE: Int32, maxN: Int32)

    /// The side of the squares the faces and walls are filed in, metres.
    static let cell = 250.0
    /// The most squares a side one face or wall is filed in; one reaching
    /// further is filed in the squares round its middle alone.
    static let mostCells: Int64 = 64
    private let faceCells: [Int64: [Int32]]
    private let wallCells: [Int64: [Int32]]

    static let magic = "HKSL"
    static let version = 1
    static let headerSize = 40

    /// Reads `slopes.dat`. Throws for a file out of shape: the wrong magic
    /// or version, cut short, bytes left over, a count that does not
    /// match, a class or surface the format has not, or a ring of fewer
    /// than three corners.
    public init(data: Data) throws {
        var read = LittleEndianReader(bytes: [UInt8](data))
        guard read.bytes.count >= Self.headerSize else { throw read.damaged("shorter than its header") }
        guard read.bytes.prefix(4).elementsEqual(Self.magic.utf8) else { throw read.damaged("not \(Self.magic)") }
        read.at = 4
        guard try read.u16() == Self.version else { throw read.damaged("not version \(Self.version)") }
        _ = try read.u16()
        box = (try read.i32(), try read.i32(), try read.i32(), try read.i32())
        let faceCount = Int(try read.u32()), wallCount = Int(try read.u32()), cornerCount = Int(try read.u32())
        _ = try read.u32()
        // The header takes 40 bytes, each face 14 at least (8 metadata,
        // 2 ring length, 4 extra for its first corner), a wall 16, a corner 4.
        guard Self.headerSize + faceCount * 14 + wallCount * 16 + cornerCount * 4 <= read.bytes.count else {
            throw read.damaged("counts past its end")
        }
        var faces: [Face] = [], ringCorners: [Range<Int>] = [], corners: [Corner] = []
        faces.reserveCapacity(faceCount)
        corners.reserveCapacity(cornerCount)
        for number in 0..<faceCount {
            guard let kind = Kind(rawValue: try read.u8()) else { throw read.damaged("face \(number): no such class") }
            guard let surface = Surface(rawValue: try read.u8()) else { throw read.damaged("face \(number): no such surface") }
            let angle = try read.u8(), ringCount = Int(try read.u8())
            let height = Float(try read.u16()) / 10, wall = Float(try read.u16()) / 10
            guard ringCount > 0 else { throw read.damaged("face \(number): no rings") }
            let firstRing = ringCorners.count
            var minE = Int32.max, minN = Int32.max, maxE = Int32.min, maxN = Int32.min
            for _ in 0..<ringCount {
                let count = Int(try read.u16())
                guard count >= 3 else { throw read.damaged("face \(number): a ring of \(count) corners") }
                let first = corners.count
                var easting = try read.i32(), northing = try read.i32()
                for index in 0..<count {
                    if index > 0 {
                        easting &+= Int32(try read.i16())
                        northing &+= Int32(try read.i16())
                    }
                    corners.append(Corner(easting: easting, northing: northing))
                    minE = min(minE, easting)
                    maxE = max(maxE, easting)
                    minN = min(minN, northing)
                    maxN = max(maxN, northing)
                }
                ringCorners.append(first..<corners.count)
            }
            faces.append(Face(kind: kind, surface: surface, angle: angle == 0 ? nil : angle, height: height, wallHeight: wall == 0 ? nil : wall,
                              rings: firstRing..<ringCorners.count, box: (minE, minN, maxE, maxN)))
        }
        guard corners.count == cornerCount else { throw read.damaged("\(corners.count) corners, the header says \(cornerCount)") }
        var walls: [Wall] = []
        walls.reserveCapacity(wallCount)
        for _ in 0..<wallCount {
            let easting = try read.i32(), northing = try read.i32()
            let de = try read.i16(), dn = try read.i16()
            let height = Float(try read.u16()) / 10
            let angle = try read.u8()
            _ = try read.u8()
            walls.append(Wall(from: Corner(easting: easting, northing: northing),
                              to: Corner(easting: easting &+ Int32(de), northing: northing &+ Int32(dn)),
                              height: height, angle: angle == 0 ? nil : angle))
        }
        guard read.at == read.bytes.count else { throw read.damaged("\(read.bytes.count - read.at) bytes left over") }
        self.faces = faces
        self.ringCorners = ringCorners
        self.corners = corners
        self.walls = walls
        var faceCells: [Int64: [Int32]] = [:]
        for (number, face) in faces.enumerated() {
            for key in Self.cells(minE: face.box.minE, minN: face.box.minN, maxE: face.box.maxE, maxN: face.box.maxN) {
                faceCells[key, default: []].append(Int32(number))
            }
        }
        var wallCells: [Int64: [Int32]] = [:]
        for (number, wall) in walls.enumerated() {
            for key in Self.cells(minE: min(wall.from.easting, wall.to.easting), minN: min(wall.from.northing, wall.to.northing),
                                  maxE: max(wall.from.easting, wall.to.easting), maxN: max(wall.from.northing, wall.to.northing)) {
                wallCells[key, default: []].append(Int32(number))
            }
        }
        self.faceCells = faceCells
        self.wallCells = wallCells
    }

    /// The squares a box of decimetres reaches (``mostCells`` a side at most).
    static func cells(minE: Int32, minN: Int32, maxE: Int32, maxN: Int32) -> [Int64] {
        let side = cell * 10
        var firstColumn = Int64((Double(minE) / side).rounded(.down)), lastColumn = Int64((Double(maxE) / side).rounded(.down))
        var firstRow = Int64((Double(minN) / side).rounded(.down)), lastRow = Int64((Double(maxN) / side).rounded(.down))
        if lastColumn - firstColumn >= mostCells || lastRow - firstRow >= mostCells {
            let column = (firstColumn + lastColumn) / 2, row = (firstRow + lastRow) / 2
            firstColumn = column - mostCells / 2
            lastColumn = column + mostCells / 2 - 1
            firstRow = row - mostCells / 2
            lastRow = row + mostCells / 2 - 1
        }
        var keys: [Int64] = []
        for column in firstColumn...lastColumn {
            for row in firstRow...lastRow {
                keys.append(column << 32 | Int64(UInt32(truncatingIfNeeded: row)))
            }
        }
        return keys
    }

    /// The faces that may reach world `region` of a world laid over the
    /// Earth by `frame`, in the file's order, each once.
    func faceNumbers(in region: WorldRegion, frame: RealWorldFrame) -> [Int] {
        Array(Set(HKFootbridges.candidates(in: faceCells, region: region, frame: frame))).sorted()
    }

    /// The walls that may reach world `region`, in the file's order, each
    /// once.
    func wallNumbers(in region: WorldRegion, frame: RealWorldFrame) -> [Int] {
        Array(Set(HKFootbridges.candidates(in: wallCells, region: region, frame: frame))).sorted()
    }
}
