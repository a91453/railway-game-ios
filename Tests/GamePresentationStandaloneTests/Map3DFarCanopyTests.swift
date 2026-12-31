import XCTest
import GameCore
@testable import GamePresentation

/// Decision 1418: the simplified chunks' tree canopy (``Map3DFarCanopy``).
final class Map3DFarCanopyTests: XCTestCase {
    private let catalog = Map3DModelCatalog.standard
    private let green = Map3DColor.rgb(0x58A240)

    private func index(_ name: String) throws -> Int { try XCTUnwrap(catalog.index(of: name), name) }

    private func tree(_ model: Int, x: Float, z: Float, y: Float = 0, scale: Float = 1, tint: UInt32? = nil) -> Map3DInstance {
        .prop(model, at: Map3DPoint(x, y, z), forward: Map3DPoint(1, 0, 0), scale: scale, tint: tint ?? green)
    }

    /// A builder holding `props` in chunk (0, 0), and its one chunk.
    private func chunk(_ props: [Map3DInstance], canopy: Bool = true) throws -> Map3DScene.Chunk {
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(minX: 0, minY: 0, maxX: 64_000, maxY: 64_000),
                                         world: .newGame())
        builder.state.farCanopy.enabled = canopy
        // A simplified city box beside the trees, as a real chunk has.
        builder.instancingBoxes = true
        builder.target = .far
        builder.mesh(at: Map3DPoint(300, 0, 300)) { mesh in
            mesh.addBox(base: Map3DPoint(300, 0, 300), length: 20, width: 12, height: 9, top: Map3DColor.rgb(0x999999), side: Map3DColor.rgb(0xBBBBBB))
        }
        builder.target = .base
        builder.props[Map3DScene.ChunkKey(column: 0, row: 0)] = props
        let chunks = builder.takeChunks()
        XCTAssertEqual(chunks.count, 1)
        return try XCTUnwrap(chunks.first)
    }

    private func wood(_ model: Int) -> [Map3DInstance] {
        // Sixteen trees in the 64 m cell (0, 0) and four in (1, 0).
        var trees: [Map3DInstance] = []
        for i in 0..<16 {
            let x: Float = 6 + Float(i % 4) * 14, z: Float = 6 + Float(i / 4) * 14, scale: Float = 0.9 + Float(i % 3) * 0.1
            trees.append(tree(model, x: x, z: z, scale: scale))
        }
        for i in 0..<4 {
            let x: Float = 70 + Float(i) * 12
            trees.append(tree(model, x: x, z: 20))
        }
        return trees
    }

    // MARK: Built only for the simplified chunk, one clump a 64 m cell

    func testSimplifiedChunkHasClumpsOnTheGrid() throws {
        let broadleaf = try index(Map3DProp.tree.modelName)
        let chunk = try chunk(wood(broadleaf))
        XCTAssertEqual(chunk.farCanopy.count, 2, "one clump for each 64 m cell with trees")
        XCTAssertFalse(chunk.farBoxes.isEmpty)
        let afar = chunk.farLevels[0]
        XCTAssertEqual(afar.canopy, 2)
        XCTAssertEqual(afar.canopyFirst, chunk.farBoxes.count, "the clumps follow the city's boxes")
        XCTAssertEqual(afar.canopyTriangles, 20)
        XCTAssertEqual(chunk.farBoxInstances, chunk.farBoxes + chunk.farCanopy)
        // The larger clump first, and none wider than a cell.
        XCTAssertGreaterThan(chunk.farCanopy[0].length, chunk.farCanopy[1].length)
        XCTAssertEqual(chunk.farCanopy[0].length, Map3DFarCanopy.crownAcross * 4, accuracy: 1e-4)
        XCTAssertTrue(chunk.farCanopy.allSatisfy { $0.length <= Map3DFarCanopy.mostAcross })
        // The chunk's box holds them.
        for box in chunk.farCanopy {
            XCTAssertLessThanOrEqual(chunk.minimum.y, box.y)
            XCTAssertGreaterThanOrEqual(chunk.maximum.y, box.y + box.height)
        }
    }

    func testShrubsAndOtherPropsMakeNoClump() throws {
        let bush = try index(Map3DSceneryProp.bushes.modelName)
        let lamp = try index(Map3DProp.lamp.modelName)
        let chunk = try chunk([tree(bush, x: 10, z: 10), tree(lamp, x: 20, z: 10)])
        XCTAssertTrue(chunk.farCanopy.isEmpty)
    }

    func testDetailedChunkDrawsNoClumps() throws {
        let chunk = try chunk(wood(try index(Map3DProp.tree.modelName)))
        let afar = chunk.farLevels[0]
        XCTAssertNotNil(Map3DFarCanopy.entry(source: 0, counts: afar, detailed: false, share: .whole, quality: .high))
        XCTAssertNotNil(Map3DFarCanopy.entry(source: 0, counts: afar, detailed: false, share: .simplified, quality: .automatic))
        XCTAssertNil(Map3DFarCanopy.entry(source: 0, counts: afar, detailed: true, share: .whole, quality: .high),
                     "drawn in full, a chunk shows its trees as models")
        XCTAssertNil(Map3DFarCanopy.entry(source: 0, counts: afar, detailed: false, share: .ground, quality: .high))
        let entry = try XCTUnwrap(Map3DFarCanopy.entry(source: 3, counts: afar, detailed: false, share: .whole, seen: true, reveal: 0.5,
                                                       quality: .high))
        XCTAssertEqual(entry, Map3DFarBoxBatch.Entry(source: 3, first: chunk.farBoxes.count, count: 2, triangles: 20, seen: true, reveal: 0.5))
    }

    // MARK: The switch and Battery Saver

    func testSwitchedOffEveryChunkIsAsBefore() throws {
        let props = wood(try index(Map3DProp.tree.modelName))
        let off = try chunk(props, canopy: false), on = try chunk(props)
        XCTAssertTrue(off.farCanopy.isEmpty)
        XCTAssertTrue(off.farCanopySteps.isEmpty)
        XCTAssertEqual(off.farBoxInstances, off.farBoxes)
        // What the chunk was before decision 1418: the same counts, none of the clumps'.
        for (level, counts) in off.farLevels.enumerated() {
            let boxes: Int = off.farBoxCount(at: level)
            var boxTriangles = 0
            for box in off.farBoxes.prefix(boxes) { boxTriangles += box.triangleCount }
            let before = Map3DFarDetail.Counts(base: off.baseIndexCount(at: level), far: off.farIndexCount(at: level), boxes: boxes,
                                               boxTriangles: boxTriangles, shadows: off.shadowIndexCount(at: level))
            XCTAssertEqual(counts, before)
            XCTAssertNil(Map3DFarCanopy.entry(source: 0, counts: counts, detailed: false, share: .whole, quality: .high))
        }
        // And the city itself is untouched by the clumps.
        XCTAssertEqual(on.farBoxes, off.farBoxes)
        XCTAssertEqual(on.farBoxSteps, off.farBoxSteps)
        XCTAssertEqual(on.far.indices, off.far.indices)
        XCTAssertEqual(on.mesh.indices, off.mesh.indices)
        for (a, b) in zip(on.farLevels, off.farLevels) {
            XCTAssertEqual(a.boxes, b.boxes)
            XCTAssertEqual(a.boxTriangles, b.boxTriangles)
        }
        XCTAssertFalse(Map3DFarCanopy.draws(quality: .high, enabled: false))
        XCTAssertTrue(Map3DFarCanopy.build(props, enabled: false, season: Map3DSeason(yearDay: 200), region: .taiwan, snow: false).boxes.isEmpty)
    }

    func testBatterySaverDrawsNone() throws {
        let afar = try chunk(wood(try index(Map3DProp.tree.modelName))).farLevels[0]
        XCTAssertFalse(Map3DFarCanopy.draws(quality: .saving))
        XCTAssertFalse(Map3DFarCanopy.draws(quality: .off))
        XCTAssertTrue(Map3DFarCanopy.draws(quality: .automatic))
        XCTAssertTrue(Map3DFarCanopy.draws(quality: .high))
        XCTAssertNil(Map3DFarCanopy.entry(source: 0, counts: afar, detailed: false, share: .whole, quality: .saving))
        XCTAssertEqual(Map3DFarCanopy.triangles(afar, quality: .saving), 0)
        XCTAssertEqual(Map3DFarCanopy.triangles(afar, quality: .high), afar.canopyTriangles)
    }

    // MARK: No shadow, no sway

    func testClumpsAreNeverInTheSunsBatch() throws {
        let chunk = try chunk(wood(try index(Map3DProp.tree.modelName)))
        let slice = Map3DFarBoxBatch.ChunkSlice(source: 0, detailed: false, share: .whole, farLevels: chunk.farLevels, hasBoxes: true)
        for level in [0, Map3DSunShadow.farLevel(0), Map3DSunShadow.farLevel(0, fine: true)] {
            let sun = Map3DFarBoxBatch.shadowGroup(from: [slice], sunLevel: level)
            XCTAssertEqual(sun.instanceCount, chunk.farBoxCount(at: level), "the sun draws the city's boxes alone")
            XCTAssertTrue(sun.pieces.allSatisfy { $0.first == 0 && $0.first + $0.count <= chunk.farBoxes.count })
        }
        // The main pass draws both, in one solid batch.
        let city = try XCTUnwrap(slice.entry(at: 0))
        let canopy = try XCTUnwrap(Map3DFarCanopy.entry(source: 0, counts: chunk.farLevels[0], detailed: false, share: .whole, quality: .high))
        let plan = Map3DFarBoxBatch.mainPlan([city, canopy])
        XCTAssertEqual(plan.solid.instanceCount, chunk.farBoxes.count + chunk.farCanopy.count)
        XCTAssertEqual(plan.solid.pieces.last, Map3DFarBoxBatch.Piece(source: 0, first: chunk.farBoxes.count, count: chunk.farCanopy.count))
        // The clumps are boxes, not vegetation models the wind moves.
        XCTAssertTrue(chunk.farCanopy.allSatisfy { $0.topLayer == Int16(Map3DVertex.plain) && $0.capped == 1 })
    }

    // MARK: Height against the `-far` trees

    func testClumpTopMeetsTheFarTreesWithinTolerance() throws {
        let unit = Map3DNatureTrees.Unit.broadleaf
        let near = try index(unit.modelName), far = try index(try XCTUnwrap(unit.far).modelName)
        let farHeight = try XCTUnwrap(Map3DTrackClearance.vegetationModelHeights[far])
        // On a slope: feet from 2 to 5 m.
        var props: [Map3DInstance] = []
        for i in 0..<9 {
            let column = Float(i % 3), row = Float(i / 3)
            let x: Float = 8 + column * 18, z: Float = 8 + row * 18, y: Float = 2 + column * 1.5
            let scale: Float = 0.85 + 0.3 * Float(i) / 8
            props.append(tree(near, x: x, z: z, y: y, scale: scale))
        }
        var topSum: Float = 0, heightSum: Float = 0
        for prop in props {
            let height: Float = farHeight * prop.transform[9]
            topSum += prop.transform[13] + height
            heightSum += height
        }
        let meanTop: Float = topSum / Float(props.count)
        let meanHeight: Float = heightSum / Float(props.count)
        let box = try XCTUnwrap(Map3DFarCanopy.clumps(of: props, season: Map3DSeason(yearDay: 200), region: .taiwan, snow: false).first)
        XCTAssertLessThanOrEqual(abs(box.y + box.height - meanTop), Map3DFarCanopy.heightTolerance * meanHeight)
        XCTAssertLessThanOrEqual(box.y, 2 - Map3DFarCanopy.sink + 1e-4, "it starts under the lowest foot")
        XCTAssertGreaterThanOrEqual(box.height, Map3DFarCanopy.lowest)
        XCTAssertLessThanOrEqual(box.height, Map3DFarCanopy.highest)
        // Each `-far` model stands within the tolerance of its near model,
        // so the clump meets the near trees too.
        for unit in Map3DNatureTrees.nearTreeUnits {
            guard let farUnit = unit.far, let n = catalog.index(of: unit.modelName), let f = catalog.index(of: farUnit.modelName),
                  let nh = Map3DTrackClearance.vegetationModelHeights[n], let fh = Map3DTrackClearance.vegetationModelHeights[f] else { continue }
            XCTAssertLessThanOrEqual(abs(fh - nh), Map3DFarCanopy.heightTolerance * nh, unit.modelName)
        }
    }

    func testHeightIsClamped() throws {
        let broadleaf = try index(Map3DProp.tree.modelName)
        // A cliff: one foot 80 m below the other.
        let props = [tree(broadleaf, x: 10, z: 10, y: 0), tree(broadleaf, x: 40, z: 40, y: 80)]
        let box = try XCTUnwrap(Map3DFarCanopy.clumps(of: props, season: Map3DSeason(yearDay: 200), region: .taiwan, snow: false).first)
        XCTAssertEqual(box.height, Map3DFarCanopy.highest, accuracy: 1e-3)
    }

    // MARK: Colour: the season, decision 1285's rules

    func testColourIsTheCommonestKindsInSeason() throws {
        let broadleaf = try index(Map3DProp.tree.modelName)
        let conifer = try index(try XCTUnwrap(Map3DSceneryProp.conifers.first).modelName)
        var props: [Map3DInstance] = [tree(broadleaf, x: 10, z: 10)]
        for i in 0..<3 {
            let x: Float = 20 + Float(i) * 8
            props.append(tree(conifer, x: x, z: 30, tint: Map3DColor.rgb(0x3E6B3A)))
        }
        let summer = Map3DSeason(yearDay: 200)
        let box = try XCTUnwrap(Map3DFarCanopy.clumps(of: props, season: summer, region: .japan, snow: false).first)
        let expected = Map3DFarCanopy.packed(Map3DSeason.turned(Map3DFarCanopy.colour(Map3DColor.rgb(0x3E6B3A)),
                                                                 by: summer.tintRow(.conifer, strength: 1)))
        XCTAssertEqual(box.topColor, expected, "the conifers are the most")
        XCTAssertEqual(box.frontColor, Map3DColor.shaded(Map3DColor.shaded(expected, Map3DFarCanopy.sideShade), Map3DBoxInstance.shades[0]))
    }

    func testBroadleafTurnsInAutumnInJapanAndKeepsItsGreenInSummer() throws {
        let broadleaf = try index(Map3DProp.tree.modelName)
        let props = [tree(broadleaf, x: 10, z: 10)]
        func top(_ day: Double, _ region: Map3DStreetRegion, snow: Bool = false) throws -> UInt32 {
            try XCTUnwrap(Map3DFarCanopy.clumps(of: props, season: Map3DSeason(yearDay: day), region: region, snow: snow).first).topColor
        }
        let own = Map3DFarCanopy.packed(Map3DFarCanopy.colour(green))
        XCTAssertEqual(try top(200, .japan), own, "summer: the model's own green")
        let autumn = try top(330, .japan)
        XCTAssertNotEqual(autumn, own)
        let rgb = Map3DFarCanopy.colour(autumn)
        XCTAssertGreaterThan(rgb.x, Map3DFarCanopy.colour(green).x, "toward orange")
        // Taiwan shows it by half.
        let taiwan = Map3DFarCanopy.colour(try top(330, .taiwan))
        XCTAssertGreaterThan(taiwan.x, Map3DFarCanopy.colour(green).x)
        XCTAssertLessThan(taiwan.x, rgb.x)
    }

    func testUnderSnowTheSeasonHasNoHold() throws {
        let broadleaf = try index(Map3DProp.tree.modelName)
        let sakura = try index(Map3DNatureTrees.Unit.sakura.modelName)
        let snowed = Map3DSnowTrees.cover([tree(broadleaf, x: 10, z: 10)])
        let own = Map3DFarCanopy.packed(SIMD3(snowed[0].stripe.0, snowed[0].stripe.1, snowed[0].stripe.2))
        for day in [20.0, 90, 200, 330] {
            let box = try XCTUnwrap(Map3DFarCanopy.clumps(of: snowed, season: Map3DSeason(yearDay: day), region: .finland, snow: true).first)
            XCTAssertEqual(box.topColor, own, "strength 0 under snow, day \(day)")
            let blossom = try XCTUnwrap(Map3DFarCanopy.clumps(of: [tree(sakura, x: 10, z: 10)], season: Map3DSeason(yearDay: day), region: .japan,
                                                              snow: true).first)
            let crown = try XCTUnwrap(Map3DFarCanopy.trees[sakura]?.crown)
            XCTAssertEqual(blossom.topColor, Map3DFarCanopy.packed(crown), "even the cherry keeps its own colour under snow")
        }
    }

    func testSeasonIsTheGameWeeks() {
        let world = GameWorld.newGame()
        let week = 7 * GameTime.secondsPerDay
        XCTAssertEqual(Map3DFarCanopy.season(of: world), Map3DSeason(gameSecond: world.clock.now.seconds / week * week),
                       "the chunks streamed in through a week agree")
    }

    // MARK: Budget and far levels

    func testClumpsCountInTheSimplifiedCostAndLeaveAsHousesDo() throws {
        let broadleaf = try index(Map3DProp.tree.modelName)
        let chunk = try chunk(wood(broadleaf))
        let city = chunk.farBoxes.reduce(0) { $0 + $1.triangleCount }
        let frame = chunk.farFrame(at: 0)
        let base: Int = chunk.baseIndexCount / 3, farTriangles: Int = chunk.far.indices.count / 3, shadows: Int = chunk.shadows.indices.count / 3
        XCTAssertEqual(frame.triangles, base + farTriangles + city + 20 + shadows)
        // The budget's simplified cost as the Metal view adds it.
        let afar = chunk.farLevels[0]
        let canopyTriangles: Int = Map3DFarCanopy.triangles(afar, quality: .high)
        let simplified: Int = afar.base / 3 + afar.far / 3 + afar.boxTriangles + canopyTriangles + afar.shadows / 3
        XCTAssertEqual(simplified, frame.triangles)
        let costs = [Map3DSceneBudget.Cost(whole: simplified, simplified: simplified, ground: afar.base / 3)]
        XCTAssertEqual(Map3DSceneBudget.triangles(of: costs, shares: Map3DSceneBudget.shares(of: costs, within: simplified)), simplified)
        XCTAssertEqual(Map3DSceneBudget.shares(of: costs, within: simplified - 1), [.ground], "the clumps count against the budget")
        // A small clump (four trees, 14 m) goes from afar before the 28 m one.
        let small = Map3DFarDetail.rank(size: Map3DFarCanopy.crownAcross * 2)
        let large = Map3DFarDetail.rank(size: Map3DFarCanopy.crownAcross * 4)
        XCTAssertLessThan(small, large)
        XCTAssertEqual(chunk.farCanopyCount(at: 0), 2)
        XCTAssertEqual(chunk.farCanopyCount(at: small + 1), 1)
        XCTAssertEqual(chunk.farLevels[small + 1].canopyTriangles, 10)
        XCTAssertEqual(chunk.farCanopyCount(at: large + 1), 0)
    }
}
