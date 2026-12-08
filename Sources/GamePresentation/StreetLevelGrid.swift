import Foundation
import GameCore

// Decision 1176 (`HKRL` v1) and Decision 1218 (`STRL` v2): the surveyed
// levels of a city's or country's streets (`MapPacks/<city>/road_levels.dat`
// or `taiwan_road_levels.dat`): for each cell along a surveyed street, the
// height its road's bed aims at, in metres over the sea, and how much of it
// holds there (a quarter to the whole; it fades towards a road with no
// surveyed level). The grid is laid on the Earth, not on a game's 64 m
// grid, which lies wherever that game started; a road's bed reads it where
// the road is (``Map3DRoadBed``).
//
// In the form of the heights file (``HeightGrid``):
// - v1 under magic `HKRL` (version 1): a cell is 0, with no level, or
//   `1 + (decimetres + 2000) * 4 + (quarters - 1)` as a 16-bit pattern
//   (0.1 m steps from -200.0 m up to +1,438.2 m).
// - v2 under magic `STRL` (version 2): a cell is 0, with no level, or
//   `1 + step * 4 + (quarters - 1)` where `step = round((level + 100) * 4)`
//   as a 16-bit pattern (0.25 m steps from -100.00 m up to +3,995.50 m
//   within `1...65532`, max `step = 16382`).

/// Decision 1176 / 1218: the levels a map's surveyed streets aim at.
public final class StreetLevelGrid: Sendable {
    enum Format: Sendable {
        case v1
        case v2
    }

    let grid: HeightGrid
    let format: Format
    private let alignedParts: [StreetLevelGrid]
    private let unalignedParts: [StreetLevelGrid]

    /// Reads a street levels grid (`HKRL` v1 or `STRL` v2). Throws for a
    /// file out of shape, as ``HeightGrid/init(data:)`` does.
    public init(data: Data) throws {
        grid = try HeightGrid(data: data, accepted: [("HKRL", 1), ("STRL", 2)])
        format = grid.version == 2 ? .v2 : .v1
        alignedParts = []
        unalignedParts = []
    }

    private init(
        grid: HeightGrid,
        format: Format,
        alignedParts: [StreetLevelGrid],
        unalignedParts: [StreetLevelGrid]
    ) {
        self.grid = grid
        self.format = format
        self.alignedParts = alignedParts
        self.unalignedParts = unalignedParts
    }

    private var leafGrids: [StreetLevelGrid] {
        if alignedParts.isEmpty && unalignedParts.isEmpty {
            return [self]
        }
        return alignedParts + unalignedParts
    }

    /// Decision 1223: combines cropped prefecture/part grids into one
    /// continuous ``StreetLevelGrid`` so queries along borders interpolate
    /// cleanly across adjacent parts without exceeding single-file limits.
    public static func combined(_ grids: [StreetLevelGrid]) -> StreetLevelGrid? {
        guard let first = grids.first else { return nil }
        guard grids.count > 1 else { return first }
        let flattened = grids.flatMap(\.leafGrids)
        guard flattened.count > 1 else { return flattened[0] }
        let base = flattened[0]
        var aligned: [StreetLevelGrid] = [base]
        var unaligned: [StreetLevelGrid] = []
        for part in flattened.dropFirst() {
            if part.isAligned(with: base.grid) {
                aligned.append(part)
            } else {
                unaligned.append(part)
            }
        }
        return StreetLevelGrid(
            grid: base.grid,
            format: base.format,
            alignedParts: aligned,
            unalignedParts: unaligned
        )
    }

    /// Decision 1223: loads and combines one or more memory-mapped
    /// `road_levels.dat` URLs (`nil` when none can be read).
    public static func load(_ urls: [URL]) -> StreetLevelGrid? {
        combined(urls.compactMap { url in
            (try? Data(contentsOf: url, options: .alwaysMapped)).flatMap { try? StreetLevelGrid(data: $0) }
        })
    }

    /// What a v1 (`HKRL`) cell's number says: its level in metres and its
    /// weight, or `nil` for a cell with none.
    static func cell(_ value: Int16) -> (level: Float, weight: Float)? {
        cell(value, format: .v1)
    }

    /// What a cell's number says under `format`: its level in metres and
    /// its weight, or `nil` for a cell with none.
    static func cell(_ value: Int16, format: Format) -> (level: Float, weight: Float)? {
        let pattern = Int(UInt16(bitPattern: value))
        guard pattern > 0 else { return nil }
        let weight = Float((pattern - 1) % 4 + 1) / 4
        let step = (pattern - 1) / 4
        switch format {
        case .v1:
            return (Float(step - 2000) / 10, weight)
        case .v2:
            guard pattern <= 65_532 else { return nil }
            return (Float(step) * 0.25 - 100, weight)
        }
    }

    /// The level the street at (`latitude`, `longitude`) aims at and how
    /// much of it holds (0 to 1): the blend of the four cells whose
    /// middles surround the point, a cell with no level adding none of
    /// its own (so the weight falls off at a street's edge). `nil` where
    /// none of the four has one.
    func target(latitude: Double, longitude: Double) -> (level: Float, weight: Float)? {
        if alignedParts.isEmpty && unalignedParts.isEmpty {
            return singleTarget(latitude: latitude, longitude: longitude)
        }
        var level: Float = 0, share: Float = 0, weight: Float = 0
        var coveredMask = 0
        for part in alignedParts {
            let y = (part.grid.north - latitude) / part.grid.cellDegrees - 0.5
            let x = (longitude - part.grid.west) / part.grid.cellDegrees - 0.5
            let row = Int(y.rounded(.down)), column = Int(x.rounded(.down))
            guard row >= -1, row < part.grid.rows, column >= -1, column < part.grid.columns else { continue }
            let fy = Float(y - Double(row)), fx = Float(x - Double(column))
            for (dr, r, wy) in [(0, row, 1 - fy), (1, row + 1, fy)] where r >= 0 && r < part.grid.rows {
                guard let values = part.grid.rowMemo.row(r, unpack: { part.grid.row(r) }) else { continue }
                for (dc, c, wx) in [(0, column, 1 - fx), (1, column + 1, fx)] where c >= 0 && c < part.grid.columns {
                    let bit = 1 << (dr * 2 + dc)
                    guard coveredMask & bit == 0,
                          let found = Self.cell(values[c], format: part.format) else { continue }
                    coveredMask |= bit
                    level += found.level * wy * wx
                    share += wy * wx
                    weight += found.weight * wy * wx
                }
            }
            if coveredMask == 0b1111 { break }
        }
        if share > 0.001 { return (level / share, weight) }
        var unalignedBest: (level: Float, weight: Float)?
        for part in unalignedParts {
            if let candidate = part.singleTarget(latitude: latitude, longitude: longitude),
               unalignedBest == nil || candidate.weight > unalignedBest!.weight {
                unalignedBest = candidate
            }
        }
        return unalignedBest
    }

    private func isAligned(with base: HeightGrid) -> Bool {
        guard grid.cellDegrees == base.cellDegrees else { return false }
        let dr = (base.north - grid.north) / grid.cellDegrees
        let dc = (grid.west - base.west) / base.cellDegrees
        return abs(dr - dr.rounded()) < 1e-4 && abs(dc - dc.rounded()) < 1e-4
    }

    private func singleTarget(latitude: Double, longitude: Double) -> (level: Float, weight: Float)? {
        let y = (grid.north - latitude) / grid.cellDegrees - 0.5, x = (longitude - grid.west) / grid.cellDegrees - 0.5
        let row = Int(y.rounded(.down)), column = Int(x.rounded(.down))
        guard row >= 0, row + 1 < grid.rows, column >= 0, column + 1 < grid.columns else { return nil }
        let fy = Float(y - Double(row)), fx = Float(x - Double(column))
        var level: Float = 0, share: Float = 0, weight: Float = 0
        for (r, wy) in [(row, 1 - fy), (row + 1, fy)] {
            guard let values = grid.rowMemo.row(r, unpack: { grid.row(r) }) else { continue }
            for (c, wx) in [(column, 1 - fx), (column + 1, fx)] {
                guard let found = Self.cell(values[c], format: format) else { continue }
                level += found.level * wy * wx
                share += wy * wx
                weight += found.weight * wy * wx
            }
        }
        return share > 0.001 ? (level / share, weight) : nil
    }
}

/// Decision 1176: the surveyed streets of a scene: their levels and where
/// the scene lies on the Earth.
struct Map3DStreetLevels: Sendable {
    let grid: StreetLevelGrid
    let frame: RealWorldFrame
    let originX: Double
    let originY: Double

    /// The most a surveyed level lifts a bed over the ground, metres: a
    /// level further over it is a deck's the survey took for a street's.
    static let most: Float = 6

    /// `bed`, the bed of a road on the ground at scene point (`x`, `z`),
    /// lifted towards its street's surveyed level; never lowered (a road
    /// is not cut into the ground, decision 865).
    func lifted(_ bed: Float, x: Double, z: Double) -> Float {
        guard let found = surveyed(x: x, z: z), found.level > bed else { return bed }
        return bed + found.weight * min(found.level - bed, Self.most)
    }

    /// Decision 1182: surveyed street height and blend weight at scene point (`x`, `z`),
    /// `nil` outside the grid's surveyed coverage.
    func surveyed(x: Double, z: Double) -> (level: Float, weight: Float)? {
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let place = frame.coordinate(worldX: originX + x * metre, worldY: originY + z * metre)
        return grid.target(latitude: place.latitude, longitude: place.longitude)
    }
}
