import Foundation

// Decision 1496 (TAIWAN-FTW-FIELD-PARCEL-TILES-SPEC): the field parcels of
// Fields of The World, second edition, as `tools/field-parcels/
// build_field_tiles.py` writes them, one z16 tile at a time (`fields/1`).
// Only the tile's bytes are read here; the archive is `PMTilesArchive`'s,
// as for the footprint tiles (`Map3DFootprints`). Nothing draws them yet.

/// A point of a parcel in its tile's units, ``Map3DFieldParcelsCodec/extent``
/// a side, east and south of the tile's north-west corner.
struct Map3DFieldParcelPoint: Sendable, Hashable {
    let x: Int
    let y: Int
}

/// Where a paddy is in Taiwan's year of two rice crops: transplanted under
/// water, growing green, ripe gold, or resting between crops.
public enum Map3DFieldSeason: Int, Sendable, Hashable, CaseIterable {
    /// 春耕: flooded and newly planted.
    case planting
    /// 夏綠: growing.
    case growing
    /// 秋金: ripe, before the harvest.
    case ripening
    /// 冬休: harvested or resting.
    case fallow
}

/// One field of a tile: its outline (counter-clockwise seen from above,
/// not closed) and the tool's three small attributes.
struct Map3DFieldParcel: Sendable, Hashable {
    /// 0–15, from the parcel's id, so neighbouring fields differ.
    let colorSeed: UInt8
    /// 0–3: FTW's score in quarters.
    let confidenceBand: UInt8
    /// 0–15; 0 a rice paddy or field.
    let cropHint: UInt8
    let points: [Map3DFieldParcelPoint]

    /// The season of each month (January first) on the western plain: the
    /// first crop planted in February and March and cut in June, the second
    /// planted in July and August and cut in October and November.
    static let calendar: [Map3DFieldSeason] = [
        .fallow, .planting, .planting, .growing, .growing, .ripening,
        .planting, .planting, .growing, .ripening, .ripening, .fallow,
    ]
    /// Shades a season has in the palette.
    static let shades = 4
    /// Entries of the palette: every season's shades.
    static let paletteSize = Map3DFieldSeason.allCases.count * Map3DFieldParcel.shades

    /// Months behind the calendar: seeds 8–15 are planted a month after
    /// their neighbours, so a plain is never one colour.
    var lagMonths: Int { Int(colorSeed >> 3) & 1 }

    /// The field's season in `month` (1–12; others wrap round the year).
    func season(month: Int) -> Map3DFieldSeason {
        let index = ((month - 1 - lagMonths) % 12 + 12) % 12
        return Self.calendar[index]
    }

    /// Its colour in `month`: the season's four shades, the seed's low bits
    /// picking one (0..<``paletteSize``).
    func seasonalPaletteIndex(month: Int) -> Int {
        season(month: month).rawValue * Self.shades + Int(colorSeed & 3)
    }
}

/// `fields/1`'s tiles (the tool's docstring): version, parcels, and each
/// parcel's header (`colorSeed << 8 | confidenceBand << 4 | cropHint`),
/// point count and zigzag steps from one cursor across the tile, every
/// number an unsigned LEB128 varint.
enum Map3DFieldParcelsCodec {
    enum Failure: Error, Equatable, Sendable {
        /// The tile is not `fields/1`.
        case unsupportedVersion(Int)
        /// The bytes end inside a number.
        case truncatedData
        /// A number runs past 63 bits.
        case malformedVarint
        /// More parcels than ``maximumParcels`` or than the bytes can hold.
        case excessiveParcelCount(Int)
        /// A header with bits past the seed or a band past 3.
        case invalidHeader(Int)
        /// Fewer than 3 or more than 64 points.
        case invalidPointCount(Int)
        /// A point beyond half a tile past an edge.
        case coordinateOutOfRange(x: Int, y: Int)
        /// Bytes left after the last parcel.
        case trailingData(Int)
    }

    static let format = "fields/1"
    static let version = 1
    static let zoom = 16
    static let extent = 4096
    static let coordinates = -(extent / 2)...(extent + extent / 2)
    static let pointCounts = 3...64
    static let maximumParcels = 4096
    /// The fewest bytes a parcel takes: header, count, 3 points of 2 bytes.
    static let minimumParcelBytes = 1 + 1 + 3 * 2
    /// The Web Mercator sphere's radius (metres).
    static let earthRadius = 6_378_137.0

    /// A tile's parcels from its bytes, unzipped (what `PMTilesArchive`
    /// gives). Throws rather than reads past the end or overflows.
    static func decodeTile(_ data: Data) throws(Failure) -> [Map3DFieldParcel] {
        let bytes = [UInt8](data)
        var at = 0
        func varint() throws(Failure) -> Int {
            var value = 0, shift = 0
            while true {
                guard at < bytes.count else { throw .truncatedData }
                guard shift < 63 else { throw .malformedVarint }
                let byte = bytes[at]
                at += 1
                value |= Int(byte & 0x7F) << shift
                if byte < 0x80 { return value }
                shift += 7
            }
        }
        func signed() throws(Failure) -> Int {
            let value = try varint()
            return (value >> 1) ^ -(value & 1)
        }
        let version = try varint()
        guard version == Self.version else { throw .unsupportedVersion(version) }
        let count = try varint()
        guard count <= maximumParcels, count <= (bytes.count - at) / minimumParcelBytes else {
            throw .excessiveParcelCount(count)
        }
        var cursor = (x: 0, y: 0)
        var parcels: [Map3DFieldParcel] = []
        parcels.reserveCapacity(count)
        for _ in 0..<count {
            let header = try varint()
            guard header <= 0xFFF, header >> 4 & 15 <= 3 else { throw .invalidHeader(header) }
            let pointCount = try varint()
            guard pointCounts.contains(pointCount) else { throw .invalidPointCount(pointCount) }
            var points: [Map3DFieldParcelPoint] = []
            points.reserveCapacity(pointCount)
            for _ in 0..<pointCount {
                // Both steps are under 2^62 and the cursor in range, so
                // neither sum overflows.
                cursor.x += try signed()
                cursor.y += try signed()
                guard coordinates.contains(cursor.x), coordinates.contains(cursor.y) else {
                    throw .coordinateOutOfRange(x: cursor.x, y: cursor.y)
                }
                points.append(Map3DFieldParcelPoint(x: cursor.x, y: cursor.y))
            }
            parcels.append(Map3DFieldParcel(colorSeed: UInt8(header >> 8), confidenceBand: UInt8(header >> 4 & 15),
                                            cropHint: UInt8(header & 15), points: points))
        }
        guard at == bytes.count else { throw .trailingData(bytes.count - at) }
        return parcels
    }

    /// `parcels` as a tile's bytes, the tool's `written`: the same parcels
    /// give the same bytes. Throws what ``decodeTile(_:)`` would.
    static func encodeTile(_ parcels: [Map3DFieldParcel]) throws(Failure) -> Data {
        guard parcels.count <= maximumParcels else { throw .excessiveParcelCount(parcels.count) }
        var out: [UInt8] = []
        func varint(_ value: Int) {
            var value = UInt64(value)
            while value > 0x7F {
                out.append(UInt8(value & 0x7F) | 0x80)
                value >>= 7
            }
            out.append(UInt8(value))
        }
        func zigzag(_ value: Int) -> Int { (value << 1) ^ (value >> 63) }
        varint(version)
        varint(parcels.count)
        var cursor = (x: 0, y: 0)
        for parcel in parcels {
            guard parcel.colorSeed <= 15, parcel.confidenceBand <= 3, parcel.cropHint <= 15 else {
                throw .invalidHeader(Int(parcel.colorSeed) << 8 | Int(parcel.confidenceBand) << 4 | Int(parcel.cropHint))
            }
            guard pointCounts.contains(parcel.points.count) else { throw .invalidPointCount(parcel.points.count) }
            varint(Int(parcel.colorSeed) << 8 | Int(parcel.confidenceBand) << 4 | Int(parcel.cropHint))
            varint(parcel.points.count)
            for point in parcel.points {
                guard coordinates.contains(point.x), coordinates.contains(point.y) else {
                    throw .coordinateOutOfRange(x: point.x, y: point.y)
                }
                varint(zigzag(point.x - cursor.x))
                varint(zigzag(point.y - cursor.y))
                cursor = (point.x, point.y)
            }
        }
        return Data(out)
    }

    /// `point` of tile (`tileX`, `tileY`) in Web Mercator metres (EPSG:3857):
    /// east of the meridian and north of the equator.
    static func worldMeters(tileX: Int, tileY: Int, point: Map3DFieldParcelPoint) -> (x: Double, y: Double) {
        let half = Double.pi * earthRadius
        let tile = 2 * half / Double(1 << zoom)
        let unit = tile / Double(extent)
        return (x: -half + Double(tileX) * tile + Double(point.x) * unit,
                y: half - Double(tileY) * tile - Double(point.y) * unit)
    }
}
