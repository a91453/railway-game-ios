import Foundation
import GameCore

// Decision 1418 (PREP-B G07-A): the third, farthest level of the 3D map's
// trees. Near the camera a chunk draws its trees as models (decision 244),
// from 380 m their closed `-far` models (decision 1204); past 1.6 km a chunk
// is drawn simplified (decision 238) and drew no trees at all, so a wooded
// hill or a street of trees turned bare the moment it crossed that line.
// Now each 64 m cell of a chunk's trees is drawn there as one low box of
// their crowns: in the simplified city's box batch (decision 455's
// instances, decision 1212's one draw), as tall as the cell's `-far` trees,
// in the colour the season (decision 1285) gives its commonest kind. The
// boxes are kept after the city's own in the chunk's box buffer and out of
// the counts the sun's shadow map draws, so they cast no shadow and add no
// shadow-pass work; they do not sway; Battery Saver leaves them out.

/// Decision 1418: the simplified chunks' tree canopy, one box a 64 m cell.
public enum Map3DFarCanopy {
    /// The switch. Off, nothing is built or drawn and every chunk is as
    /// before decision 1418.
    public static let enabled = true

    /// The side of the cells the trees are gathered on, metres: the
    /// ground's own grid (``Land/cellLength``).
    public static let cell: Float = 64
    /// The metres across one tree's crown counts for: a clump of `n`
    /// trees is `crownAcross × √n` across.
    public static let crownAcross: Float = 7
    /// The most a clump is across, metres: a cell's, less a little, so two
    /// neighbouring woods' clumps do not merge into one slab.
    public static let mostAcross: Float = 58
    /// How far a clump's top may differ from the mean top of the `-far`
    /// trees it stands for, as a share of their height: within it, the
    /// switch at 1.6 km does not jump.
    public static let heightTolerance: Float = 0.1
    /// The lowest and highest a clump stands above its foot, metres.
    public static let lowest: Float = 2
    public static let highest: Float = 40
    /// How far below the lowest tree's foot a clump starts, metres, so on
    /// a slope it does not float.
    public static let sink: Float = 0.5
    /// How much darker a clump's sides are than its top.
    public static let sideShade: Float = 0.82

    // MARK: The trees

    /// A tree model as a clump reads it.
    struct Tree: Sendable {
        let kind: Map3DFoliage.Kind
        /// The height of its `-far` model (its own when it has none), metres.
        let farHeight: Float
        /// Its crown's colour (0–1), or `nil` where the crown takes the
        /// instance's colour.
        let crown: SIMD3<Float>?
    }

    /// Every tree model of ``Map3DModelCatalog/standard`` by its index:
    /// the street tree, the conifers and the studio trees, near and far;
    /// not the bushes and shrubs.
    static let trees: [Int: Tree] = {
        let catalog = Map3DModelCatalog.standard
        let heights = Map3DTrackClearance.vegetationModelHeights
        var trees: [Int: Tree] = [:]
        func add(_ name: String, kind: Map3DFoliage.Kind, farName: String, crown: SIMD3<Float>?) {
            guard let index = catalog.index(of: name) else { return }
            let far = catalog.index(of: farName).flatMap { heights[$0] } ?? heights[index]
            guard let height = far else { return }
            trees[index] = Tree(kind: kind, farHeight: height, crown: crown)
        }
        add(Map3DProp.tree.modelName, kind: .broadleaf, farName: Map3DProp.tree.modelName, crown: nil)
        for conifer in Map3DSceneryProp.conifers {
            add(conifer.modelName, kind: .conifer, farName: conifer.modelName, crown: nil)
        }
        for unit in Map3DNatureTrees.treeUnits {
            guard let index = catalog.index(of: unit.modelName), let model = Map3DFoliage.models[index] else { continue }
            let crown = crownColour(Map3DNatureTrees.model(unit), from: model.crownFrom)
            add(unit.modelName, kind: model.kind, farName: (unit.far ?? unit).modelName, crown: crown)
        }
        return trees
    }()

    /// The mean colour of `model`'s opaque vertices from `share` of its
    /// height up (its crown); `nil` when none are.
    static func crownColour(_ model: Map3DModelPack.Model, from share: Float) -> SIMD3<Float>? {
        let bottom = model.minimum.z, top = model.maximum.z
        let from = bottom + (top - bottom) * min(max(share, 0), 1)
        var sum = SIMD3<Float>(0, 0, 0), count: Float = 0
        for vertex in model.vertices where vertex.z >= from && vertex.color >> 24 != 0 {
            sum += colour(vertex.color)
            count += 1
        }
        return count > 0 ? sum / count : nil
    }

    /// A ``Map3DColor`` as three channels, 0–1.
    static func colour(_ packed: UInt32) -> SIMD3<Float> {
        SIMD3(Float(packed & 0xFF), Float((packed >> 8) & 0xFF), Float((packed >> 16) & 0xFF)) / 255
    }

    /// Three channels, 0–1, as an opaque ``Map3DColor``.
    static func packed(_ colour: SIMD3<Float>) -> UInt32 {
        func channel(_ value: Float) -> UInt32 { UInt32((min(max(value, 0), 1) * 255).rounded()) }
        return channel(colour.x) | channel(colour.y) << 8 | channel(colour.z) << 16 | 0xFF << 24
    }

    // MARK: The clumps

    /// The season the clumps of a scene of `world` are coloured for: the
    /// start of the game week, as the scene is built again each week
    /// (``Map3DSceneKey``), so the chunks streamed in through a week agree.
    public static func season(of world: GameWorld) -> Map3DSeason {
        let week = 7 * GameTime.secondsPerDay
        return Map3DSeason(gameSecond: world.clock.now.seconds / week * week)
    }

    /// The colour a crown of `kind` shows in `season` on a map of
    /// `region` (under snow when `snow`), from its own colour `colour`, as
    /// decision 1285's shader turns it.
    static func seasonal(_ colour: SIMD3<Float>, kind: Map3DFoliage.Kind, season: Map3DSeason, region: Map3DStreetRegion, snow: Bool) -> SIMD3<Float> {
        let row = season.tintRow(kind, strength: Map3DSeason.strength(region: region, snow: snow, kind: kind))
        return Map3DSeason.turned(colour, by: row)
    }

    /// One clump for each 64 m cell of the scene that `props`'s trees
    /// stand in, the cells in order (north to south, west to east).
    public static func clumps(of props: [Map3DInstance], season: Map3DSeason, region: Map3DStreetRegion, snow: Bool) -> [Map3DBoxInstance] {
        struct Cell: Hashable, Comparable {
            let column: Int, row: Int
            static func < (a: Cell, b: Cell) -> Bool { (a.row, a.column) < (b.row, b.column) }
        }
        struct Stand {
            var count = 0
            var x: Float = 0, z: Float = 0, top: Float = 0, height: Float = 0
            var foot = Float.infinity
            /// By kind: how many, and their crowns' colours added.
            var kinds: [Map3DFoliage.Kind: (count: Int, colour: SIMD3<Float>)] = [:]
        }
        var stands: [Cell: Stand] = [:]
        for prop in props {
            guard let tree = trees[prop.model], prop.transform.count == 16 else { continue }
            let t = prop.transform
            let scale = (t[8] * t[8] + t[9] * t[9] + t[10] * t[10]).squareRoot()
            let x = t[12], y = t[13], z = t[14], height = tree.farHeight * scale
            guard height.isFinite, height > 0 else { continue }
            let key = Cell(column: Int((x / cell).rounded(.down)), row: Int((z / cell).rounded(.down)))
            var stand = stands[key, default: Stand()]
            stand.count += 1
            stand.x += x
            stand.z += z
            stand.top += y + height
            stand.height += height
            stand.foot = min(stand.foot, y)
            let crown = tree.crown ?? SIMD3(prop.stripe.0, prop.stripe.1, prop.stripe.2)
            let was = stand.kinds[tree.kind] ?? (0, SIMD3(0, 0, 0))
            stand.kinds[tree.kind] = (was.count + 1, was.colour + crown)
            stands[key] = stand
        }
        var boxes: [Map3DBoxInstance] = []
        boxes.reserveCapacity(stands.count)
        for key in stands.keys.sorted() {
            guard let stand = stands[key] else { continue }
            let n = Float(stand.count)
            // The commonest kind, the first of `allCases` on a tie.
            var main: (kind: Map3DFoliage.Kind, count: Int, colour: SIMD3<Float>)?
            for kind in Map3DFoliage.Kind.allCases {
                guard let entry = stand.kinds[kind], entry.count > (main?.count ?? 0) else { continue }
                main = (kind, entry.count, entry.colour / Float(entry.count))
            }
            guard let main else { continue }
            let colour = seasonal(main.colour, kind: main.kind, season: season, region: region, snow: snow)
            let top = stand.top / n
            let base = max(stand.foot - sink, top - highest)
            let height = max(top - base, lowest)
            let across = min(mostAcross, crownAcross * n.squareRoot())
            let top32 = packed(colour)
            guard let box = Map3DBoxInstance(base: Map3DPoint(stand.x / n, base, stand.z / n), along: Map3DPoint(1, 0, 0),
                                             length: across, width: across, height: height,
                                             top: top32, side: Map3DColor.shaded(top32, sideShade),
                                             topPaint: nil, frontPaint: nil, flankPaint: nil, capped: true)
            else { continue }
            boxes.append(box)
        }
        return boxes
    }

    /// `boxes` the largest first, and how many of them each far level
    /// draws (decision 709): from afar a small clump goes as a house of
    /// its size does.
    static func ordered(_ boxes: [Map3DBoxInstance]) -> (boxes: [Map3DBoxInstance], steps: Map3DFarDetail.Steps) {
        guard !boxes.isEmpty else { return ([], Map3DFarDetail.Steps()) }
        var byRank = [[Map3DBoxInstance]](repeating: [], count: Map3DFarDetail.ranks)
        for box in boxes { byRank[Map3DFarDetail.rank(size: max(box.length, box.width))].append(box) }
        var ordered: [Map3DBoxInstance] = []
        ordered.reserveCapacity(boxes.count)
        var steps = Map3DFarDetail.Steps()
        steps.counts = [Int](repeating: 0, count: Map3DFarDetail.ranks)
        for rank in (0..<Map3DFarDetail.ranks).reversed() {
            ordered += byRank[rank]
            steps.counts[rank] = ordered.count
        }
        return (ordered, steps)
    }

    /// A chunk's clumps from its trees `props`, in far-level order, or none
    /// when `enabled` is off.
    static func build(_ props: [Map3DInstance], enabled: Bool, season: Map3DSeason, region: Map3DStreetRegion,
                      snow: Bool) -> (boxes: [Map3DBoxInstance], steps: Map3DFarDetail.Steps) {
        guard enabled, !props.isEmpty else { return ([], Map3DFarDetail.Steps()) }
        return ordered(clumps(of: props, season: season, region: region, snow: snow))
    }

    // MARK: Drawing

    /// Whether a frame draws the clumps: not on Battery Saver.
    public static func draws(quality: Map3DQuality, enabled: Bool = Self.enabled) -> Bool {
        enabled && quality.drawn != .saving
    }

    /// The main pass's batch entry for a chunk's clumps at the level
    /// `counts` is of: the clumps after the city's boxes in the same buffer
    /// (`source`); none for a chunk drawn in full (`detailed`: its trees
    /// are drawn as models), one cut to its ground by the budget (`share`),
    /// or when the frame does not draw them. The sun's shadow map reads
    /// ``Map3DFarDetail/Counts/boxes`` alone, so they are never in its batch.
    public static func entry(source: Int, counts: Map3DFarDetail.Counts, detailed: Bool, share: Map3DSceneBudget.Share,
                             seen: Bool = false, reveal: Float = 1, quality: Map3DQuality) -> Map3DFarBoxBatch.Entry? {
        guard !detailed, share < .ground, draws(quality: quality), counts.canopy > 0 else { return nil }
        return Map3DFarBoxBatch.Entry(source: source, first: counts.canopyFirst, count: counts.canopy, triangles: counts.canopyTriangles,
                                      seen: seen, reveal: reveal)
    }

    /// The clumps' triangles a simplified chunk adds to its cost
    /// (``Map3DSceneBudget/Cost/simplified``) at the level `counts` is
    /// of: none when the frame does not draw them.
    public static func triangles(_ counts: Map3DFarDetail.Counts, quality: Map3DQuality) -> Int {
        draws(quality: quality) ? counts.canopyTriangles : 0
    }
}

extension Map3DScene.Chunk {
    /// Decision 1418: ``farBoxes`` then ``farCanopy``, the one buffer of
    /// boxes the Metal view keeps for the chunk.
    public var farBoxInstances: [Map3DBoxInstance] { farCanopy.isEmpty ? farBoxes : farBoxes + farCanopy }

    /// Decision 1418: how many of ``farCanopy`` level `level` draws.
    public func farCanopyCount(at level: Int) -> Int { farCanopySteps.count(at: level, of: farCanopy.count) }
}

extension Map3DScene.Builder {
    /// Decision 976 & 1418: whether each chunk's trees are kept as its far
    /// canopy (``Map3DFarCanopy``).
    struct FarCanopyState {
        var enabled = Map3DFarCanopy.enabled
    }
}
