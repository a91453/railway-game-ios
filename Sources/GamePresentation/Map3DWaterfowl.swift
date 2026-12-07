import Foundation
import GameCore
import Map3DMeshData

/// Decision 1202 (NATURE-WATERFOWL-GLB): calm-water mallard duck (`prop-duck`,
/// 208 triangles), mute swan (`prop-swan`, 316 triangles) and juvenile swanling
/// (`prop-swanling`, 232 triangles), placed as small flocks and swan families
/// on lakes, park ponds and sheltered inner harbor docks when water is unfrozen.
///
/// Each mesh is closed, symmetric about `y = 0`, faces `+x` (beak), and rests
/// flat on `z = 0` so instances sit flush at `y = drawnGround + lift(.water)`
/// without floating or clipping into the water plane. Every face uses an
/// existing ``Map3DPalette`` slot with zero custom colours.
public enum Map3DWaterfowl {
    /// The three waterfowl prop models in ``Map3DModelPack/standard`` order.
    public enum Unit: String, CaseIterable, Sendable {
        /// Male mallard duck (0.90 × 0.46 × 0.49 m, 208 triangles).
        case duck = "prop-duck"
        /// Adult mute swan (1.57 × 0.68 × 1.13 m, 316 triangles).
        case swan = "prop-swan"
        /// Juvenile mute swanling (0.82 × 0.40 × 0.56 m, 232 triangles).
        case swanling = "prop-swanling"

        /// The model's name in ``Map3DModelPack``.
        public var modelName: String { rawValue }
    }

    /// Palette colours in `Map3DWaterfowlMesh.swift` material order:
    /// `cityRoofs3`, `crates4`, `heritageBrick`, `concrete`, `tinRoofs4`,
    /// `trunk`, `mtrCharcoal`, `taipeiTempleRidgeGold`, `mtrPearl`, `stone`,
    /// `taipeiTempleColumnDeep`, `cityRoofs2`, `cityConcreteWalls3`,
    /// `taipeiTempleOpeningWarm`.
    static let meshPalette: [UInt32] = [
        Map3DPalette.cityRoofs[3].color,
        Map3DPalette.crates[4],
        Map3DPalette.heritageBrick,
        Map3DPalette.concrete,
        Map3DPalette.tinRoofs[4],
        Map3DPalette.trunk,
        Map3DPalette.mtrCharcoal,
        Map3DPalette.taipeiTempleRidgeGold,
        Map3DPalette.mtrPearl,
        Map3DPalette.stone,
        Map3DPalette.taipeiTempleColumnDeep,
        Map3DPalette.cityRoofs[2].color,
        Map3DPalette.cityConcreteWalls[3],
        Map3DPalette.taipeiTempleOpeningWarm,
    ]

    /// Neutral instance tint (all waterfowl vertices are opaque `Map3DPalette`
    /// colours and do not blend with instance tint).
    static let neutralTint: UInt32 = Map3DPalette.crates[4]

    /// Maximum waterfowl instances emitted in a single 512 m scene chunk so
    /// large lakes stay serene and draw cost remains negligible.
    public static let maxInstancesPerChunk = 16

    /// Minimum open-water margin to the nearest shore or island edge (metres).
    public static let duckShoreMargin: Float = 2.0
    public static let swanShoreMargin: Float = 3.0

    /// Clearance from road carriageways, bridge decks and piers (metres).
    public static let roadClearance: Float = 6.0

    /// Clearance from ferry route corridors and piers (metres).
    public static let ferryClearance: Float = 25.0

    /// Maximum height delta across a 1.5 m sample radius on calm water (metres).
    static let flatWaterTolerance: Float = 0.08

    /// Share of a 64 m cell covered by lake water above which the cell is
    /// treated as part of a spacious lake suitable for swan families.
    static let largeLakeCoverageShare: Double = 0.55

    /// Minimum centre-to-centre separation between birds in the same group (metres).
    static let duckMinSeparation: Float = 1.35
    static let swanMinSeparation: Float = 1.65

    /// Decodes `unit`'s mesh in its ``Map3DPalette`` colours (`+x` beak,
    /// `+y` left, `+z` up, belly flat at `z = 0`).
    public static func model(_ unit: Unit) -> Map3DModelPack.Model {
        guard let text = encoded[unit.modelName],
              let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let decoded = Map3DRedCommuter.decodedMesh([UInt8](data), named: unit.modelName, palette: meshPalette)
        else { preconditionFailure("Map3DWaterfowl: missing encoded mesh for \(unit.modelName)") }
        return decoded
    }

    /// All three waterfowl models, added to ``Map3DModelPack/standard`` before
    /// the route buses.
    static var drawn: [Map3DModelPack.Model] { Unit.allCases.map(model) }

    /// Distance from `(x, z)` to the segment `(a, b)` in the horizontal plane.
    static func distanceToSegment(x: Float, z: Float, a: Map3DPoint, b: Map3DPoint) -> Float {
        let dx = b.x - a.x, dz = b.z - a.z
        let len2 = dx * dx + dz * dz
        let t = len2 > 0 ? min(max(((x - a.x) * dx + (z - a.z) * dz) / len2, 0), 1) : 0
        let ex = a.x + dx * t - x, ez = a.z + dz * t - z
        return (ex * ex + ez * ez).squareRoot()
    }

    /// Deterministic flag for whether spacious lake cell `(column, row)` draws
    /// a mute swan family (checked across 3×3 neighbours so families never crowd).
    static func wantsSwanFamily(column: Int, row: Int) -> Bool {
        let c = Int32(truncatingIfNeeded: column), r = Int32(truncatingIfNeeded: row)
        return map3DRandom(c, r, salt: 1201) < 0.16
    }

    /// Deterministic flag for whether a spacious lake cell draws a mallard flock.
    static func wantsSpaciousDuckFlock(column: Int, row: Int) -> Bool {
        let c = Int32(truncatingIfNeeded: column), r = Int32(truncatingIfNeeded: row)
        return map3DRandom(c, r, salt: 1205) < 0.24
    }
}

extension Map3DScene.Builder {
    static let waterfowlModels: [Map3DWaterfowl.Unit: Int] = Dictionary(uniqueKeysWithValues: Map3DWaterfowl.Unit.allCases.compactMap { unit in
        Map3DModelCatalog.standard.index(of: unit.modelName).map { (unit, $0) }
    })

    /// Places mallard duck flocks and mute swan families on unfrozen lakes,
    /// park ponds (`state.baseMap.lakeCells`) and sheltered harbor docks
    /// (`state.baseMap.dockCells`), keeping clear of shorelines, roads/bridges,
    /// ferry corridors and the cleared track/station/landmark footprint.
    mutating func addWaterfowl(clearOf cleared: Set<ChunkKey>) {
        // Frozen northern maps (e.g. Rovaniemi under snow, `look.snow == true`)
        // turn all water surfaces into ice (`Map3DSnowGround.ice`); never place
        // swimming waterfowl on frozen ice.
        guard !look.snow else { return }
        guard !state.baseMap.lakeCells.isEmpty || !state.baseMap.dockCells.isEmpty else { return }
        guard let duckModel = Self.waterfowlModels[.duck],
              let swanModel = Self.waterfowlModels[.swan],
              let swanlingModel = Self.waterfowlModels[.swanling] else { return }

        let lakeKeys = Set(state.baseMap.lakeCells.keys).subtracting(cleared)
        let dockKeys = Set(state.baseMap.dockCells.keys).subtracting(cleared).subtracting(lakeKeys)
        let allKeys = lakeKeys.union(dockKeys)
        guard !allKeys.isEmpty else { return }

        var roadSearchKeys = allKeys
        for key in allKeys {
            for dr in -1...1 {
                for dc in -1...1 {
                    roadSearchKeys.insert(ChunkKey(column: key.column + dc, row: key.row + dr))
                }
            }
        }
        let roads = roadPieces(near: roadSearchKeys)
        let ferrySegments = waterfowlFerrySegments()
        let side = Float(Double(Land.cellLength) / Self.metre)
        let cellArea = Double(side) * Double(side)
        let waterLift = Self.lift(of: .water)
        var chunkCounts: [ChunkKey: Int] = [:]

        for key in lakeKeys.sorted() {
            let spacious = isSpaciousLakeCell(key, cellArea: cellArea)
            if spacious && wantsIsolatedSwanFamily(at: key) {
                let placed = buildSwanFamily(
                    in: key,
                    side: side,
                    waterLift: waterLift,
                    swanModel: swanModel,
                    swanlingModel: swanlingModel,
                    roads: roads,
                    ferries: ferrySegments
                )
                appendWaterfowl(placed, chunkCounts: &chunkCounts)
                continue
            }

            let c = Int32(truncatingIfNeeded: key.column), r = Int32(truncatingIfNeeded: key.row)
            let drawDuck: Bool
            if spacious {
                drawDuck = Map3DWaterfowl.wantsSpaciousDuckFlock(column: key.column, row: key.row)
                    && !Map3DWaterfowl.wantsSpaciousDuckFlock(column: key.column - 1, row: key.row)
                    && !Map3DWaterfowl.wantsSpaciousDuckFlock(column: key.column, row: key.row - 1)
            } else {
                drawDuck = map3DRandom(c, r, salt: 1205) < 0.55
            }
            guard drawDuck else { continue }

            let placed = buildDuckFlock(
                in: key,
                cells: state.baseMap.lakeCells,
                side: side,
                waterLift: waterLift,
                duckModel: duckModel,
                maxCount: 4,
                roads: roads,
                ferries: ferrySegments
            )
            appendWaterfowl(placed, chunkCounts: &chunkCounts)
        }

        for key in dockKeys.sorted() {
            let c = Int32(truncatingIfNeeded: key.column), r = Int32(truncatingIfNeeded: key.row)
            guard map3DRandom(c, r, salt: 1205) < 0.22 else { continue }
            let placed = buildDuckFlock(
                in: key,
                cells: state.baseMap.dockCells,
                side: side,
                waterLift: waterLift,
                duckModel: duckModel,
                maxCount: 3,
                roads: roads,
                ferries: ferrySegments
            )
            appendWaterfowl(placed, chunkCounts: &chunkCounts)
        }
    }

    private mutating func appendWaterfowl(_ instances: [(chunk: ChunkKey, instance: Map3DInstance)],
                                          chunkCounts: inout [ChunkKey: Int]) {
        guard !instances.isEmpty else { return }
        var needed: [ChunkKey: Int] = [:]
        for item in instances { needed[item.chunk, default: 0] += 1 }
        for (chunk, add) in needed where chunkCounts[chunk, default: 0] + add > Map3DWaterfowl.maxInstancesPerChunk {
            return
        }
        for item in instances {
            props[item.chunk, default: []].append(item.instance)
            chunkCounts[item.chunk, default: 0] += 1
        }
    }

    private func isSpaciousLakeCell(_ key: ChunkKey, cellArea: Double) -> Bool {
        if (state.baseMap.lakeCoverage[key] ?? 0) >= cellArea * Map3DWaterfowl.largeLakeCoverageShare {
            return true
        }
        var neighbors = 0
        for dr in -1...1 {
            for dc in -1...1 where dr != 0 || dc != 0 {
                if state.baseMap.lakeCells[ChunkKey(column: key.column + dc, row: key.row + dr)] != nil {
                    neighbors += 1
                    if neighbors >= 2 { return true }
                }
            }
        }
        return false
    }

    private func wantsIsolatedSwanFamily(at key: ChunkKey) -> Bool {
        guard Map3DWaterfowl.wantsSwanFamily(column: key.column, row: key.row) else { return false }
        for dr in -1...1 {
            for dc in -1...1 where dr != 0 || dc != 0 {
                let nc = key.column + dc, nr = key.row + dr
                if (nr, nc) < (key.row, key.column),
                   state.baseMap.lakeCells[ChunkKey(column: nc, row: nr)] != nil,
                   Map3DWaterfowl.wantsSwanFamily(column: nc, row: nr) {
                    return false
                }
            }
        }
        return true
    }

    private func waterfowlFerrySegments() -> [(a: Map3DPoint, b: Map3DPoint)] {
        guard !world.ferryRoutes.isEmpty else { return [] }
        var segments: [(a: Map3DPoint, b: Map3DPoint)] = []
        for route in world.ferryRoutes where route.piers.count >= 2 {
            let pts = route.piers.map { pier in
                point(x: Double(pier.middle.x), y: Double(pier.middle.y), height: 0)
            }
            for (a, b) in zip(pts, pts.dropFirst()) {
                segments.append((a, b))
            }
        }
        return segments
    }

    /// Verifies that `(x, z)` and 8 evenly spaced points at `margin` metres
    /// around it all remain inside `cells`, keeping waterfowl clear of banks
    /// and islands across 64 m cell boundaries.
    private func isClearOfWaterEdge(x: Float, z: Float, margin: Float,
                                    in cells: [ChunkKey: [[[Map3DBaseMap.Point]]]]) -> Bool {
        guard isInside(Map3DPoint(x, 0, z), cells) else { return false }
        let diag = margin * 0.70710677
        let offsets: [(Float, Float)] = [
            (margin, 0), (-margin, 0), (0, margin), (0, -margin),
            (diag, diag), (diag, -diag), (-diag, diag), (-diag, -diag),
        ]
        for (dx, dz) in offsets {
            if !isInside(Map3DPoint(x + dx, 0, z + dz), cells) { return false }
        }
        return true
    }

    private mutating func isFlatWater(x: Float, z: Float, groundY: Float) -> Bool {
        let probe: Float = 1.5
        let tol = Map3DWaterfowl.flatWaterTolerance
        return abs(drawnGround(x: x + probe, z: z) - groundY) <= tol
            && abs(drawnGround(x: x - probe, z: z) - groundY) <= tol
            && abs(drawnGround(x: x, z: z + probe) - groundY) <= tol
            && abs(drawnGround(x: x, z: z - probe) - groundY) <= tol
    }

    private mutating func validWaterSpot(x: Float, z: Float, margin: Float, waterLift: Float,
                                cells: [ChunkKey: [[[Map3DBaseMap.Point]]]],
                                roads: [ChunkKey: [(a: Map3DPoint, b: Map3DPoint, half: Float)]],
                                ferries: [(a: Map3DPoint, b: Map3DPoint)]) -> Map3DPoint? {
        let cellKey = ChunkKey(column: gridCell(Double(x), origin: originX), row: gridCell(Double(z), origin: originY))
        guard isClearOfWaterEdge(x: x, z: z, margin: margin, in: cells),
              !Self.isNearRoad(x: x, z: z, roads[cellKey] ?? [], margin: Map3DWaterfowl.roadClearance),
              !ferries.contains(where: {
                  Map3DWaterfowl.distanceToSegment(x: x, z: z, a: $0.a, b: $0.b) < Map3DWaterfowl.ferryClearance
              })
        else { return nil }
        let groundY = drawnGround(x: x, z: z)
        guard isFlatWater(x: x, z: z, groundY: groundY) else { return nil }
        return Map3DPoint(x, groundY + waterLift, z)
    }

    /// Finds the centroid of the largest water ring clipped into `key`, giving
    /// small park ponds a reliable interior anchor on the first try.
    private func cellWaterCentroid(in key: ChunkKey, cells: [ChunkKey: [[[Map3DBaseMap.Point]]]]) -> (x: Float, z: Float)? {
        guard let areas = cells[key] else { return nil }
        var bestArea = 0.0
        var bestRing: [Map3DBaseMap.Point]?
        for rings in areas {
            guard let outer = rings.first, outer.count >= 3 else { continue }
            let area = abs(Self.area(outer))
            if area > bestArea {
                bestArea = area
                bestRing = outer
            }
        }
        guard let ring = bestRing, !ring.isEmpty else { return nil }
        var sx = 0.0, sz = 0.0
        for p in ring { sx += p.x; sz += p.z }
        let inv = 1.0 / Double(ring.count)
        return (Float(sx * inv), Float(sz * inv))
    }

    private mutating func buildSwanFamily(in key: ChunkKey, side: Float, waterLift: Float,
                                 swanModel: Int, swanlingModel: Int,
                                 roads: [ChunkKey: [(a: Map3DPoint, b: Map3DPoint, half: Float)]],
                                 ferries: [(a: Map3DPoint, b: Map3DPoint)]) -> [(chunk: ChunkKey, instance: Map3DInstance)] {
        let seed = (Int32(truncatingIfNeeded: key.column), Int32(truncatingIfNeeded: key.row))
        func r(_ salt: Int32) -> Float { map3DRandom(seed.0, seed.1, salt: salt) }
        let west = Float(gridLine(key.column, origin: originX))
        let north = Float(gridLine(key.row, origin: originY))

        // Try up to 3 anchor candidates inside the cell so partial-lake cells
        // still find calm open water for the family line.
        var anchor: (x: Float, z: Float)?
        for attempt in Int32(0)..<3 {
            let ax: Float, az: Float
            if attempt == 0, let center = cellWaterCentroid(in: key, cells: state.baseMap.lakeCells) {
                ax = center.x + (r(1210) - 0.5) * 8
                az = center.z + (r(1211) - 0.5) * 8
            } else {
                ax = west + side * (0.22 + 0.56 * r(1212 + attempt * 2))
                az = north + side * (0.22 + 0.56 * r(1213 + attempt * 2))
            }
            if validWaterSpot(x: ax, z: az, margin: Map3DWaterfowl.swanShoreMargin, waterLift: waterLift,
                              cells: state.baseMap.lakeCells, roads: roads, ferries: ferries) != nil {
                anchor = (ax, az)
                break
            }
        }
        guard let anchor else { return [] }

        let heading = r(1220) * 2 * Float.pi
        let fwdX = cosf(heading), fwdZ = sinf(heading)
        let rightX = -fwdZ, rightZ = fwdX
        let adultCount = r(1221) < 0.55 ? 2 : 1
        let swanlingCount = 1 + Int(r(1222) * 3) // 1–3 swanlings

        guard let leadFoot = validWaterSpot(x: anchor.x, z: anchor.z, margin: Map3DWaterfowl.swanShoreMargin,
                                            waterLift: waterLift, cells: state.baseMap.lakeCells,
                                            roads: roads, ferries: ferries)
        else { return [] }

        var spots: [Map3DPoint] = [leadFoot]
        var result: [(chunk: ChunkKey, instance: Map3DInstance)] = []
        let leadScale: Float = 0.96 + 0.10 * r(1223)
        result.append((
            self.key(of: leadFoot),
            .prop(swanModel, at: leadFoot, forward: Map3DPoint(fwdX, 0, fwdZ),
                  scale: leadScale, tint: Map3DWaterfowl.neutralTint)
        ))

        // Juvenile swanlings trailing in a gentle weaving line behind the lead adult.
        var placedSwanlings = 0
        for idx in 0..<swanlingCount {
            let s = Int32(1230 + idx * 5)
            let back: Float = 1.95 + Float(idx) * 1.55 + (r(s) - 0.5) * 0.25
            let weave: Float = (idx % 2 == 0 ? 1 : -1) * (0.25 + 0.45 * r(s + 1))
            let x = anchor.x - fwdX * back + rightX * weave
            let z = anchor.z - fwdZ * back + rightZ * weave
            guard let foot = validWaterSpot(x: x, z: z, margin: Map3DWaterfowl.swanShoreMargin,
                                            waterLift: waterLift, cells: state.baseMap.lakeCells,
                                            roads: roads, ferries: ferries),
                  spots.allSatisfy({ hypot($0.x - foot.x, $0.z - foot.z) >= Map3DWaterfowl.swanMinSeparation })
            else { continue }
            let yaw = heading + (r(s + 2) - 0.5) * 0.5
            let scale: Float = 0.92 + 0.14 * r(s + 3)
            spots.append(foot)
            placedSwanlings += 1
            result.append((
                self.key(of: foot),
                .prop(swanlingModel, at: foot, forward: Map3DPoint(cosf(yaw), 0, sinf(yaw)),
                      scale: scale, tint: Map3DWaterfowl.neutralTint)
            ))
        }

        // Require at least one swanling so every swan placement reads as a family.
        guard placedSwanlings > 0 else { return [] }

        // Optional second adult escorting at the rear of the family line.
        if adultCount == 2 {
            let back: Float = 2.1 + Float(swanlingCount) * 1.55 + 0.45
            let lateral: Float = (r(1250) < 0.5 ? -1 : 1) * (0.4 + 0.5 * r(1251))
            let x = anchor.x - fwdX * back + rightX * lateral
            let z = anchor.z - fwdZ * back + rightZ * lateral
            if let foot = validWaterSpot(x: x, z: z, margin: Map3DWaterfowl.swanShoreMargin,
                                         waterLift: waterLift, cells: state.baseMap.lakeCells,
                                         roads: roads, ferries: ferries),
               spots.allSatisfy({ hypot($0.x - foot.x, $0.z - foot.z) >= Map3DWaterfowl.swanMinSeparation }) {
                let yaw = heading + (r(1252) - 0.5) * 0.4
                let scale: Float = 0.96 + 0.10 * r(1253)
                result.append((
                    self.key(of: foot),
                    .prop(swanModel, at: foot, forward: Map3DPoint(cosf(yaw), 0, sinf(yaw)),
                          scale: scale, tint: Map3DWaterfowl.neutralTint)
                ))
            }
        }

        return result
    }

    private mutating func buildDuckFlock(in key: ChunkKey, cells: [ChunkKey: [[[Map3DBaseMap.Point]]]],
                                side: Float, waterLift: Float, duckModel: Int, maxCount: Int,
                                roads: [ChunkKey: [(a: Map3DPoint, b: Map3DPoint, half: Float)]],
                                ferries: [(a: Map3DPoint, b: Map3DPoint)]) -> [(chunk: ChunkKey, instance: Map3DInstance)] {
        let seed = (Int32(truncatingIfNeeded: key.column), Int32(truncatingIfNeeded: key.row))
        func r(_ salt: Int32) -> Float { map3DRandom(seed.0, seed.1, salt: salt) }
        let west = Float(gridLine(key.column, origin: originX))
        let north = Float(gridLine(key.row, origin: originY))

        var anchor: (x: Float, z: Float)?
        for attempt in Int32(0)..<4 {
            let ax: Float, az: Float
            if attempt == 0, let center = cellWaterCentroid(in: key, cells: cells) {
                ax = center.x + (r(1260) - 0.5) * 4
                az = center.z + (r(1261) - 0.5) * 4
            } else {
                ax = west + side * (0.18 + 0.64 * r(1262 + attempt * 2))
                az = north + side * (0.18 + 0.64 * r(1263 + attempt * 2))
            }
            if validWaterSpot(x: ax, z: az, margin: Map3DWaterfowl.duckShoreMargin, waterLift: waterLift,
                              cells: cells, roads: roads, ferries: ferries) != nil {
                anchor = (ax, az)
                break
            }
        }
        guard let anchor else { return [] }

        let baseHeading = r(1270) * 2 * Float.pi
        let count = min(maxCount, 2 + Int(r(1271) * Float(max(maxCount - 1, 1))))
        var spots: [Map3DPoint] = []
        var result: [(chunk: ChunkKey, instance: Map3DInstance)] = []

        for idx in 0..<count {
            let s = Int32(1280 + idx * 6)
            let x: Float, z: Float
            if idx == 0 {
                x = anchor.x
                z = anchor.z
            } else {
                let angle = baseHeading + Float.pi * (0.45 + 1.1 * r(s)) + Float(idx) * 1.4
                let radius: Float = 1.45 + 1.65 * r(s + 1)
                x = anchor.x + cosf(angle) * radius
                z = anchor.z + sinf(angle) * radius
            }
            guard let foot = validWaterSpot(x: x, z: z, margin: Map3DWaterfowl.duckShoreMargin,
                                            waterLift: waterLift, cells: cells,
                                            roads: roads, ferries: ferries),
                  spots.allSatisfy({ hypot($0.x - foot.x, $0.z - foot.z) >= Map3DWaterfowl.duckMinSeparation })
            else { continue }
            let yaw = baseHeading + (r(s + 2) - 0.5) * 0.9
            let scale: Float = 0.94 + 0.14 * r(s + 3)
            spots.append(foot)
            result.append((
                self.key(of: foot),
                .prop(duckModel, at: foot, forward: Map3DPoint(cosf(yaw), 0, sinf(yaw)),
                      scale: scale, tint: Map3DWaterfowl.neutralTint)
            ))
        }

        return result
    }
}

extension Map3DWaterfowl {
    static var encoded: [String: String] { Map3DMeshData.Map3DWaterfowlMesh.encoded }
}
