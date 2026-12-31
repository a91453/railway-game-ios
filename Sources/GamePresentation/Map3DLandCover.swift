import Foundation
import GameCore

// Decision 811: the countryside of a real-world map in Taiwan no longer a
// blank plain. ESA WorldCover's land cover (``LandCoverGrid``) tints the
// 64 m squares of ground where the city has no lot (forest, fields,
// grassland, bare ground and wetland, ``Map3DPalette/GroundKind``), under
// OpenStreetMap's own land cover, which still lies on top where it is
// mapped; and trees stand in its forests, broadleaf low down and more
// conifers higher up, as they do in the base map's woods.

extension Map3DScene.Builder {
    /// Decision 976: the land cover, kept while the scene is built
    /// (``LayerStates/land``).
    struct LandCoverState {
        /// Decision 811: the land cover of each 64 m cell round the region
        /// (``readLandCover(_:frame:)``), and the cells the city's lots
        /// stand on (``addGround(water:lots:clearOf:)``), which no forest
        /// tree of it takes.
        var landCover: [ChunkKey: LandCoverGrid.Cover] = [:]
        var lotCells = Set<ChunkKey>()
    }

    /// Decision 811: the land cover of each 64 m cell round the region (one
    /// cell more each way, for the corners the region's edge shares), read
    /// from `grid` at each cell's middle.
    mutating func readLandCover(_ grid: LandCoverGrid, frame: RealWorldFrame) {
        let cell = Double(Land.cellLength)
        let firstColumn = Int((region.minX / cell).rounded(.down)) - 1, lastColumn = Int((region.maxX / cell).rounded(.up))
        let firstRow = Int((region.minY / cell).rounded(.down)) - 1, lastRow = Int((region.maxY / cell).rounded(.up))
        guard firstColumn <= lastColumn, firstRow <= lastRow else { return }
        var reader = LandCoverGrid.Reader(grid)
        for row in firstRow...lastRow {
            for column in firstColumn...lastColumn {
                let place = frame.coordinate(worldX: (Double(column) + 0.5) * cell, worldY: (Double(row) + 0.5) * cell)
                if let found = reader.cover(latitude: place.latitude, longitude: place.longitude) {
                    state.land.landCover[Map3DScene.ChunkKey(column: column, row: row)] = found
                }
            }
        }
    }

    /// Decision 811: how many of a wood's spots have a tree, at full
    /// cover: the base map's woods' (decision 458's most conifers).
    static let woodShare: Float = 0.85

    /// Decision 811: the broadleaf trees' greens: the street trees' a
    /// little deeper, as the foothills' evergreen broadleaf woods are, and
    /// warmer than the conifers' (``Map3DSceneryProp/coniferGreens``).
    public static let broadleafGreens: [UInt32] = [0x4F9A45, 0x5AA34A, 0x468F40, 0x63AA50].map { Map3DLook.colour(Map3DColor.rgb($0)) }

    /// Decision 458 and 811: a wood's tree on the spot `seed` hashes, at
    /// (`x`, `z`) on ground `height`: a conifer for
    /// ``Map3DBiomeTrees/coniferShare(latitude:elevation:)`` of the trees, a
    /// broadleaf tree (the street tree's model, larger) for the rest of
    /// ``woodShare``; `nil` for a spot left open. Decision 2429: by the
    /// spot's latitude too, fewer and lower toward the timberline.
    mutating func woodTree(seed: (Int32, Int32), x: Float, z: Float, height: Float, conifers: [Int], broadleaf: Int?) -> Map3DInstance? {
        func r(_ salt: Int32) -> Float { map3DRandom(seed.0, seed.1, salt: salt) }
        let draw = r(82), angle = r(84) * 2 * Float.pi
        let foot = Map3DPoint(x, height, z), forward = Map3DPoint(cosf(angle), 0, sinf(angle))
        let size = r(85), sized = Map3DNatureTrees.sizesTrees(look)
        let latitude = sceneLatitude(atZ: z), stunted = Map3DBiomeTrees.timberlineScale(latitude: latitude, elevation: height)
        guard draw < Self.woodShare * Map3DBiomeTrees.timberlineDensity(latitude: latitude, elevation: height) else { return nil }
        if draw < Self.woodShare * Map3DBiomeTrees.coniferShare(latitude: latitude, elevation: height) {
            // Most of them tall, the young ones fewest; spruce and cypress
            // mixed in on non-snow maps (decision 1204).
            let pick = r(83)
            if let unit = Map3DNatureTrees.forestConiferSpecies(snow: look.snow, random: pick),
               let model = Self.natureTreeModels[unit] {
                let grounded = Map3DPoint(x, naturePlantFootY(x: x, z: z, radius: 0.45, maxTuck: 0.25), z)
                return .prop(model, at: grounded, forward: forward, scale: stunted * Map3DNatureTrees.treeScale(size, sized: sized, else: 0.90 + 0.35 * size), tint: Map3DNatureTrees.neutralTint)
            }
            let coniferPick = look.snow ? pick : pick / 0.65
            let model = conifers[coniferPick < 0.45 ? 0 : coniferPick < 0.8 ? 1 : 2]
            return .prop(model, at: foot, forward: forward, scale: stunted * Map3DNatureTrees.treeScale(size, sized: sized, else: 0.8 + 0.45 * size), tint: Self.pick(Map3DSceneryProp.coniferGreens, r(86)))
        }
        guard let broadleaf else { return nil }
        if let species = Map3DBiomeTrees.forestBroadleafSpecies(region: look.streets, latitude: latitude, elevation: height, snow: look.snow, random: r(87)),
           let model = Self.natureTreeModels[species] {
            let grounded = Map3DPoint(x, naturePlantFootY(x: x, z: z, radius: 0.45, maxTuck: 0.25), z)
            return .prop(model, at: grounded, forward: forward, scale: stunted * Map3DNatureTrees.treeScale(size, sized: sized, else: 0.95 + 0.35 * size), tint: Map3DNatureTrees.neutralTint)
        }
        // A crown some 6 to 10 m up, wider than a street tree's.
        return .prop(broadleaf, at: foot, forward: forward, scale: stunted * Map3DNatureTrees.treeScale(size, sized: sized, times: 1.25, else: 1.25 + 0.55 * size),
                     tint: Self.pick(Self.broadleafGreens, r(86)))
    }

    /// Decision 811: trees in the land cover's forests that the base map
    /// has no wood on, two by two on each 64 m cell as ``addConifers(clearOf:)``
    /// plants them in the base map's woods; none on a cell of
    /// `cleared` (the track, stations, landmarks, real buildings, the
    /// city's lots, the base map's water and parks), on a chunk built
    /// without its city in full, on water, or within 4 m of a road. Laid
    /// after the buildings, so none stands in one.
    mutating func addWildTrees(clearOf cleared: Set<Map3DScene.ChunkKey>) {
        guard !state.land.landCover.isEmpty else { return }
        let conifers = Map3DSceneryProp.conifers.compactMap { Self.sceneryModels[$0] }
        guard conifers.count == Map3DSceneryProp.conifers.count, let broadleaf = Self.propModels[.tree] else { return }
        let side = Float(Double(Land.cellLength) / Self.metre), quarter = side / 2
        let cells = Set(state.land.landCover.compactMap { key, cover in cover == .forest ? key : nil }).subtracting(cleared).subtracting(state.baseMap.woodCells.keys).subtracting(state.land.lotCells).filter { key in
            let west = Float(gridLine(key.column, origin: originX)), north = Float(gridLine(key.row, origin: originY))
            let middle = Map3DPoint(west + quarter, 0, north + quarter)
            return regionHolds(middle) && !isCoarse(self.key(of: middle))
        }
        guard !cells.isEmpty else { return }
        let pieces = roadPieces(near: cells)
        for key in cells.sorted() {
            let west = Float(gridLine(key.column, origin: originX)), north = Float(gridLine(key.row, origin: originY))
            for i in 0..<2 {
                for j in 0..<2 {
                    let seed = (Int32(truncatingIfNeeded: key.column &* 2 &+ i), Int32(truncatingIfNeeded: key.row &* 2 &+ j))
                    func r(_ salt: Int32) -> Float { map3DRandom(seed.0, seed.1, salt: salt) }
                    let x = west + quarter * (Float(i) + 0.1 + 0.8 * r(80)), z = north + quarter * (Float(j) + 0.1 + 0.8 * r(81))
                    let spot = Map3DPoint(x, 0, z)
                    guard !isOverWater(spot), !Self.isNearRoad(x: x, z: z, pieces[key] ?? [], margin: 4) else { continue }
                    let height = drawnGround(x: x, z: z)
                    guard let tree = woodTree(seed: seed, x: x, z: z, height: height, conifers: conifers,
                                              broadleaf: broadleaf) else { continue }
                    props[self.key(of: Map3DPoint(x, height, z)), default: []].append(tree)
                }
            }
        }
    }

    /// Whether scene point `p` lies in the region the scene is built for.
    func regionHolds(_ p: Map3DPoint) -> Bool {
        let x = originX + Double(p.x) * Self.metre, y = originY + Double(p.z) * Self.metre
        return x >= region.minX && x < region.maxX && y >= region.minY && y < region.maxY
    }
}
