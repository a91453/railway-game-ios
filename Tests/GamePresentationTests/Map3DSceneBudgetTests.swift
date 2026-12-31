import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 711 (MAP3D-CAP): the still scene's triangles and buffers have
/// a limit, and the track is not drawn point by point.
final class Map3DSceneBudgetTests: XCTestCase {
    private typealias Key = Map3DStreaming.Key
    private typealias Builder = Map3DScene.Builder
    private let metre = Double(WorldCoordinate.unitsPerMetre)

    private func coordinate(_ x: Double, _ y: Double, _ z: Double = 0) -> WorldCoordinate {
        WorldCoordinate(x: Int64((x * metre).rounded()), y: Int64((y * metre).rounded()), z: Int64((z * metre).rounded()))
    }

    // MARK: - The track's points

    /// A straight line with a point every 0.65 m (a bought real line's
    /// geometry) is drawn a piece every 16 m, as a line with no points
    /// between is.
    func testAStraightDenseLineIsDrawnAPieceAStep() {
        let line = stride(from: 0.0, through: 1_600, by: 0.65).map { coordinate($0, 0) } + [coordinate(1_600, 0)]
        let thinned = Builder.thinned(line)
        XCTAssertEqual(thinned.first, line.first)
        XCTAssertEqual(thinned.last, line.last)
        XCTAssertLessThanOrEqual(thinned.count, 110, "from \(line.count) points")
        XCTAssertGreaterThanOrEqual(thinned.count, 101)
        for (a, b) in zip(thinned, thinned.dropFirst()) {
            XCTAssertLessThanOrEqual(Double(b.x - a.x) / metre, Builder.trackStep + 0.001)
        }
    }

    /// Round a curve of 300 m, the drawn pieces stay within the tolerance
    /// of every point left out, and are far fewer than the points.
    func testACurveKeepsWithinTheTolerance() {
        let radius = 300.0
        let line = stride(from: 0.0, through: Double.pi / 2, by: 0.65 / radius).map { coordinate(radius * sin($0), radius * (1 - cos($0)), $0 * 10) }
        let thinned = Builder.thinned(line)
        XCTAssertLessThan(thinned.count * 5, line.count, "\(thinned.count) of \(line.count)")
        XCTAssertGreaterThan(thinned.count, 30, "a curve is not cut to a few chords")
        var piece = 0
        for point in line {
            while piece + 2 < thinned.count, thinned[piece + 1] != point, !isBetween(point, thinned[piece], thinned[piece + 1], in: line) { piece += 1 }
            let a = thinned[piece], b = thinned[piece + 1]
            let chord = (Double(b.x - a.x), Double(b.y - a.y), Double(b.z - a.z)), to = (Double(point.x - a.x), Double(point.y - a.y), Double(point.z - a.z))
            let length = (chord.0 * chord.0 + chord.1 * chord.1 + chord.2 * chord.2).squareRoot()
            let along = (to.0 * chord.0 + to.1 * chord.1 + to.2 * chord.2) / length
            let off = max(0, to.0 * to.0 + to.1 * to.1 + to.2 * to.2 - along * along).squareRoot()
            // A unit of rounding more than the tolerance.
            XCTAssertLessThanOrEqual(off / metre, Builder.trackTolerance + 0.02)
        }
    }

    private func isBetween(_ point: WorldCoordinate, _ a: WorldCoordinate, _ b: WorldCoordinate, in line: [WorldCoordinate]) -> Bool {
        guard let at = line.firstIndex(of: point), let from = line.firstIndex(of: a), let to = line.firstIndex(of: b) else { return false }
        return from <= at && at <= to
    }

    /// A line as the game's own track gives it (a point a step, and its
    /// corners) is drawn as before.
    func testALineWithNoPointsCloserThanAStepIsUnchanged() {
        let straight = [0.0, 16, 32, 48, 53].map { coordinate($0, 0) }
        XCTAssertEqual(Builder.thinned(straight), straight)
        let withACorner = [coordinate(0, 0), coordinate(16, 0), coordinate(21, 0), coordinate(37, 0), coordinate(37, 16)]
        XCTAssertEqual(Builder.thinned(withACorner), withACorner)
        XCTAssertEqual(Builder.thinned([coordinate(0, 0), coordinate(1, 0)]), [coordinate(0, 0), coordinate(1, 0)])
        // A kink is kept however close its points.
        let kink = [coordinate(0, 0), coordinate(1, 0), coordinate(1, 1), coordinate(2, 1)]
        XCTAssertEqual(Builder.thinned(kink), kink)
    }

    // MARK: - A frame's triangles

    private func cost(_ whole: Int, _ simplified: Int, _ ground: Int) -> Map3DSceneBudget.Cost {
        Map3DSceneBudget.Cost(whole: whole, simplified: simplified, ground: ground)
    }

    func testChunksWithinTheBudgetAreDrawnWhole() {
        let costs = Array(repeating: cost(100, 40, 10), count: 10)
        XCTAssertEqual(Map3DSceneBudget.shares(of: costs, within: 1_000), Array(repeating: .whole, count: 10))
        XCTAssertEqual(Map3DSceneBudget.shares(of: [], within: 1_000), [])
    }

    /// Past the budget the farther chunks are simplified, then their
    /// ground alone, then nothing; what is drawn never passes twice the
    /// budget.
    func testTheFartherChunksGiveWayFirst() {
        let costs = Array(repeating: cost(100, 40, 10), count: 200)
        let shares = Map3DSceneBudget.shares(of: costs, within: 1_000)
        XCTAssertEqual(shares.prefix(10), ArraySlice(repeating: .whole, count: 10))
        XCTAssertEqual(shares, shares.sorted(), "nearest first: no chunk fares better than one nearer")
        XCTAssertTrue(shares.contains(.ground))
        XCTAssertEqual(shares.last, .nothing)
        var drawn = 0, city = 0
        for (share, cost) in zip(shares, costs) {
            switch share {
            case .whole: drawn += cost.whole; city += cost.whole
            case .simplified: drawn += cost.simplified; city += cost.simplified
            case .ground: drawn += cost.ground
            case .nothing: break
            }
        }
        XCTAssertLessThanOrEqual(city, 1_000)
        XCTAssertLessThanOrEqual(drawn, 1_000 * Map3DSceneBudget.ceiling)
    }

    /// A chunk too heavy in full is drawn simplified, and a lighter one
    /// farther out still in full.
    func testAHeavyChunkIsSimplifiedOnItsOwn() {
        let shares = Map3DSceneBudget.shares(of: [cost(600, 100, 10), cost(900, 100, 10), cost(200, 100, 10)], within: 1_000)
        XCTAssertEqual(shares, [.whole, .simplified, .whole])
    }

    /// REVIEW-L20 P2-3: a view a little over the budget (Taipei from the
    /// farthest is 990,000 of the lowest 1,000,000 with nothing built,
    /// decision 709) keeps the city it drew last frame. Before, whichever
    /// chunk was farthest that frame lost its city, so the outer chunks
    /// went between city and ground as the camera panned.
    func testAChunkKeepsItsCityWhileTheViewIsALittleOver() {
        // Eleven far chunks of 100: 1,100 against 1,000.
        let costs = Array(repeating: cost(100, 100, 10), count: 11)
        // Coming into view over the budget, the farthest is ground alone.
        let first = Map3DSceneBudget.shares(of: costs, within: 1_000, were: Array(repeating: nil, count: 11))
        XCTAssertEqual(first, Array(repeating: .whole, count: 10) + [.ground])
        XCTAssertEqual(first, Map3DSceneBudget.shares(of: costs, within: 1_000), "with no last frame, as before")
        // The camera pans: the chunk that was farthest is now nearest, and
        // another is farthest. It keeps its city, and the first stays
        // ground until there is room: neither changes.
        let panned = Map3DSceneBudget.shares(of: costs, within: 1_000, were: [.ground] + Array(repeating: .whole, count: 10))
        XCTAssertEqual(panned, [.whole] + Array(repeating: .whole, count: 10), "the nearest fits; none drawn last frame gives way")
        // And back: all eleven were drawn with their city, and stay.
        XCTAssertEqual(Map3DSceneBudget.shares(of: costs, within: 1_000, were: panned.map { $0 }), Array(repeating: .whole, count: 11))
        // Only so far over: an eighth.
        XCTAssertEqual(Map3DSceneBudget.kept(1_000), 1_125)
        let many = Array(repeating: cost(100, 100, 10), count: 13)
        let held = Map3DSceneBudget.shares(of: many, within: 1_000, were: Array(repeating: .whole, count: 13))
        XCTAssertEqual(held, Array(repeating: .whole, count: 11) + [.ground, .ground])
        // A chunk simplified last frame is not drawn in full on the margin,
        // and one that was ground alone gets its city back only within the
        // budget itself.
        let near = [cost(900, 100, 10), cost(200, 150, 10), cost(120, 20, 10)]
        XCTAssertEqual(Map3DSceneBudget.shares(of: near, within: 1_000, were: [.whole, .simplified, .ground]), [.whole, .simplified, .ground])
        XCTAssertEqual(Map3DSceneBudget.shares(of: near, within: 1_000, were: [.whole, .whole, .whole]), [.whole, .whole, .simplified])
        // Nor does the ground come and go at twice the budget.
        let grounds = Array(repeating: cost(5_000, 5_000, 500), count: 5)
        XCTAssertEqual(Map3DSceneBudget.shares(of: grounds, within: 1_000, were: Array(repeating: nil, count: 5)), [.ground, .ground, .ground, .ground, .nothing])
        XCTAssertEqual(Map3DSceneBudget.shares(of: grounds, within: 1_000, were: [.ground, .ground, .ground, .nothing, .ground]),
                       [.ground, .ground, .ground, .ground, .nothing])
        XCTAssertEqual(Map3DSceneBudget.shares(of: Array(grounds.prefix(4)) + [cost(5_000, 5_000, 250)], within: 1_000, were: Array(repeating: .ground, count: 5)),
                       Array(repeating: .ground, count: 5))
    }

    /// The budget follows the load ladder's tier down, and the buffers'
    /// the device's memory.
    func testTheBudgetsStepDownWithTheTier() {
        XCTAssertGreaterThan(Map3DSceneBudget.triangles(tier: .higher), Map3DSceneBudget.triangles(tier: .standard))
        XCTAssertGreaterThan(Map3DSceneBudget.triangles(tier: .standard), Map3DSceneBudget.triangles(tier: .lower))
        XCTAssertEqual(Map3DSceneBudget.triangles(tier: nil), Map3DSceneBudget.triangles(tier: .lower))
        XCTAssertGreaterThan(Map3DSceneBudget.bytes(memory: .ample), Map3DSceneBudget.bytes(memory: .roomy))
        XCTAssertGreaterThan(Map3DSceneBudget.bytes(memory: .roomy), Map3DSceneBudget.bytes(memory: .tight))
    }

    // MARK: - Letting go

    private func window() -> Map3DStreaming.Window {
        let half = 50_000 * metre, reach = Map3DScene.reach * metre
        let grid = Map3DStreaming(originX: half, originY: half, map: WorldRegion(minX: 0, minY: 0, maxX: 2 * half, maxY: 2 * half))
        return Map3DStreaming.Window(grid: grid, region: WorldRegion(minX: half - reach, minY: half - reach, maxX: half + reach, maxY: half + reach))
    }

    /// Memory short: the chunks farther than the camera sees are let go,
    /// the scene's own too, and the plan does not build them again while
    /// the target stays.
    func testSheddingLetsGoOfTheSceneFarFromTheTarget() {
        var window = window()
        let before = window.built.count
        XCTAssertGreaterThan(before, 400)
        let target = Map3DPoint(0, 0, 0)
        let drop = window.shed(farFrom: target, radius: 1_200)
        XCTAssertFalse(drop.isEmpty)
        XCTAssertEqual(window.built.count, before - drop.count)
        XCTAssertTrue(drop.allSatisfy { Map3DStreaming.distance(of: $0, to: target) > Map3DStreaming.around }, "what the plan keeps stays")
        XCTAssertTrue(window.built.allSatisfy { Map3DStreaming.distance(of: $0, to: target) <= Map3DStreaming.around })
        XCTAssertTrue(window.scene.isDisjoint(with: drop))
        XCTAssertGreaterThanOrEqual(Map3DStreaming.distance(of: drop[0], to: target), Map3DStreaming.distance(of: drop[drop.count - 1], to: target),
                                    "the farthest first")
        let step = window.step(target: target, at: 0)
        XCTAssertTrue(step.build.isEmpty && step.drop.isEmpty, "nothing built again, nothing more let go")
        // From its farthest the camera sees the whole scene: nothing goes.
        var far = self.window()
        XCTAssertTrue(far.shed(farFrom: target, radius: Map3DCamera.farthest).isEmpty)
    }

    /// The chunks let go come back when the target moves to them.
    func testChunksLetGoAreBuiltAgainWhenTheTargetComes() {
        var window = window()
        _ = window.shed(farFrom: Map3DPoint(0, 0, 0), radius: 0)
        let there = Map3DPoint(5_000, 0, 0)
        let step = window.step(target: there, at: 0)
        XCTAssertFalse(step.build.isEmpty)
        XCTAssertTrue(step.build.allSatisfy { Map3DStreaming.distance(of: $0, to: there) <= Map3DStreaming.around })
    }

    /// And when the camera draws back to see that far: built again, the
    /// nearest first, and the scene's again, so the plan does not let them
    /// go as chunks built ahead.
    func testChunksLetGoAreBuiltAgainWhenTheCameraSeesThem() {
        var window = window()
        let target = Map3DPoint(0, 0, 0)
        let drop = Set(window.shed(farFrom: target, radius: 0))
        XCTAssertEqual(window.gone, drop)
        XCTAssertTrue(window.step(target: target, at: 0, sight: 1_200).build.isEmpty)
        var seconds = 1.0, built = Set<Key>()
        while true {
            let step = window.step(target: target, at: seconds, sight: 5_000)
            XCTAssertTrue(step.drop.isEmpty, "none of them let go again")
            guard !step.build.isEmpty else { break }
            XCTAssertTrue(step.build.allSatisfy(drop.contains))
            XCTAssertTrue(window.finished(step.build, generation: window.generation))
            built.formUnion(step.build)
            seconds += 1
        }
        XCTAssertEqual(built, drop.filter { Map3DStreaming.distance(of: $0, to: target) <= 5_000 })
        XCTAssertTrue(window.scene.isSuperset(of: built))
        XCTAssertTrue(window.gone.isDisjoint(with: built))
    }

    /// A window made for a scene built again in part forgets the chunks
    /// the view no longer holds.
    func testAWindowForgetsWhatWasLetGo() {
        var first = window()
        let drop = first.shed(farFrom: Map3DPoint(0, 0, 0), radius: 0)
        var second = window()
        second.letGo(drop)
        XCTAssertEqual(second.built, first.built)
        XCTAssertEqual(second.scene, first.scene)
    }
}

// MARK: - Decision 1244: a level a chunk

extension Map3DSceneBudgetTests {
    /// The cab's camera on a level line heading north, on a 13-inch iPad.
    private func cabCamera(viewport: (width: Float, height: Float) = (1_376, 1_032)) -> Map3DCamera {
        let rail = Map3DPoint(0, 0.3, 0)
        let pose = Map3DFollow.Pose(forward: Map3DPoint(0, 0, -1), nose: rail, rail: rail, length: 160, speed: 25)
        return Map3DFollow(train: TrainID(rawValue: 1), view: .cab)
            .camera(following: pose, from: Map3DCamera(target: rail, viewport: viewport), elapsed: 0, turnsAtOnce: true)
    }

    /// The chunk whose near edge is `ahead` metres north of the origin
    /// and `aside` metres east, flat ground with a town 30 m tall.
    private func chunk(ahead: Float, aside: Float = 0) -> (minimum: Map3DPoint, maximum: Map3DPoint) {
        let side = Map3DScene.chunkSize
        return (Map3DPoint(aside, 0, -ahead - side), Map3DPoint(aside + side, 30, -ahead))
    }

    /// From the cab the camera's own distance is the nearest it goes, so
    /// the one level a frame had was 0 however far a chunk was: every
    /// house and back street out to the far plane. Each chunk now counts
    /// as seen from as far as an overhead camera would show it as small:
    /// those the train is among are drawn whole, those ahead thinner the
    /// farther they are, and the farthest in view have lost at least the
    /// things under 16 m (decision 709's classes).
    func testChunksAheadOfTheCabAreDrawnAsFromFarOut() {
        let camera = cabCamera()
        XCTAssertEqual(camera.distance, Map3DCamera.nearest)
        XCTAssertEqual(Map3DFarDetail.level(distance: camera.distance), 0, "the frame's one level, before")
        func level(ahead: Float, aside: Float = 0) -> Int {
            let box = chunk(ahead: ahead, aside: aside)
            return Map3DFarDetail.level(distance: Map3DFarDetail.distance(minimum: box.minimum, maximum: box.maximum, from: camera))
        }
        // Round the train, and as far as chunks are drawn in full and a
        // way past: everything.
        for ahead in stride(from: Float(-1_024), through: 512, by: 512) {
            for aside in stride(from: Float(-1_024), through: 512, by: 512) {
                XCTAssertEqual(level(ahead: ahead, aside: aside), 0, "\(ahead) m ahead, \(aside) m aside")
            }
        }
        // Ahead, never finer the farther.
        var last = 0, levels: [Int] = []
        for ahead in stride(from: Float(0), through: camera.depthRange.far, by: 256) {
            let now = level(ahead: ahead)
            XCTAssertGreaterThanOrEqual(now, last, "\(ahead) m ahead")
            last = now
            levels.append(now)
        }
        XCTAssertGreaterThan(level(ahead: 2_048), 0, "2 km ahead through the cab's wide lens is small already")
        XCTAssertGreaterThanOrEqual(last, Map3DFarDetail.rank(size: 16), "at the far plane: \(levels)")
        XCTAssertLessThan(last, Map3DFarDetail.always, "the far plane still draws its large buildings: \(levels)")
        // The lens counts: the same chunk through the narrower lens of
        // the view from behind shows larger, so it keeps more.
        let behind = Map3DFollow(train: TrainID(rawValue: 1), view: .back)
            .camera(following: Map3DFollow.Pose(forward: Map3DPoint(0, 0, -1), nose: .zero, rail: .zero, length: 160),
                    from: Map3DCamera(target: .zero, viewport: (1_376, 1_032)), elapsed: 0, turnsAtOnce: true)
        let box = chunk(ahead: 3_072)
        XCTAssertLessThan(Map3DFarDetail.distance(minimum: box.minimum, maximum: box.maximum, from: behind),
                          Map3DFarDetail.distance(minimum: box.minimum, maximum: box.maximum, from: camera))
    }

    /// A camera looking down at the map draws every chunk at the level
    /// its distance gave the whole frame before (decision 709): the
    /// ground is as deep as the camera is far, a mountain nearer, and
    /// nothing counts as nearer than the camera's distance. So the far
    /// views decision 709 measured draw what they drew.
    func testACameraLookingDownDrawsEveryChunkAsBefore() {
        for distance in [Float(300), 1_200, 2_400, 5_000, 12_000] {
            for viewport in [(width: Float(874), height: Float(402)), (width: Float(402), height: Float(874)), (width: Float(1_376), height: Float(1_032))] {
                var camera = Map3DCamera(target: Map3DPoint(100, 0, -300), distance: distance, heading: 0.7, viewport: viewport)
                camera.distance = distance
                guard camera.tilt < 0.01 || distance >= Map3DCamera.flatFrom else { continue }
                let reach = distance * 1.5
                for x in stride(from: -reach, through: reach, by: reach / 4) {
                    for z in stride(from: -reach, through: reach, by: reach / 4) {
                        let minimum = Map3DPoint(camera.target.x + x, 0, camera.target.z + z)
                        // Flat ground, and a mountain 1,500 m tall.
                        for top in [Float(30), 1_500] {
                            let maximum = Map3DPoint(minimum.x + Map3DScene.chunkSize, top, minimum.z + Map3DScene.chunkSize)
                            XCTAssertEqual(Map3DFarDetail.distance(minimum: minimum, maximum: maximum, from: camera), camera.distance,
                                           "\(distance) m, \(x), \(z), top \(top)")
                        }
                    }
                }
            }
        }
    }

    /// A chunk's level holds at a step as the frame's did: a camera
    /// resting where it changes does not flicker between two, and a train
    /// running toward a chunk brings its things in once, a class at a
    /// time, never taking one away again.
    func testAChunksLevelHoldsAtAStepAsTheTrainNears() {
        var camera = cabCamera()
        let box = chunk(ahead: 0)
        var was = Map3DFarDetail.always, changes = 0
        // The train runs 4 km north to the chunk, a metre a step.
        for step in 0...4_000 {
            let rail = Map3DPoint(0, 0.3, 4_000 - Float(step))
            let pose = Map3DFollow.Pose(forward: Map3DPoint(0, 0, -1), nose: rail, rail: rail, length: 160, speed: 25)
            camera = Map3DFollow(train: TrainID(rawValue: 1), view: .cab).camera(following: pose, from: camera, elapsed: 1 / 60, turnsAtOnce: true)
            let now = Map3DFarDetail.level(distance: Map3DFarDetail.distance(minimum: box.minimum, maximum: box.maximum, from: camera), was: was)
            XCTAssertLessThanOrEqual(now, was, "nearing, nothing is taken away: step \(step)")
            XCTAssertGreaterThanOrEqual(was - now, 0)
            if now != was { changes += 1 }
            was = now
        }
        XCTAssertEqual(was, 0, "reached, the chunk draws everything")
        XCTAssertLessThanOrEqual(changes, Map3DFarDetail.always, "a class at a time, each once")
        // Resting at a step, a wobble of a hundredth either way changes nothing.
        let resting = Map3DFarDetail.from + 16 / Map3DFarDetail.slope
        let held = Map3DFarDetail.level(distance: resting * 0.99, was: Map3DFarDetail.level(distance: resting * 0.99))
        for wobble in [Float(0.99), 1.01, 0.995, 1.012, 0.99] {
            XCTAssertEqual(Map3DFarDetail.level(distance: resting * wobble, was: held), held)
        }
    }

    /// The still scene's part of a frame is what its shares draw.
    func testTheScenesTrianglesAreWhatItsSharesDraw() {
        let costs = [Map3DSceneBudget.Cost(whole: 500, simplified: 200, ground: 50), Map3DSceneBudget.Cost(whole: 400, simplified: 150, ground: 40),
                     Map3DSceneBudget.Cost(whole: 300, simplified: 300, ground: 30), Map3DSceneBudget.Cost(whole: 200, simplified: 200, ground: 20)]
        XCTAssertEqual(Map3DSceneBudget.triangles(of: costs, shares: [.whole, .simplified, .ground, .nothing]), 500 + 150 + 30)
        let shares = Map3DSceneBudget.shares(of: costs, within: 700)
        XCTAssertEqual(shares, [.whole, .simplified, .ground, .ground])
        XCTAssertEqual(Map3DSceneBudget.triangles(of: costs, shares: shares), 500 + 150 + 30 + 20)
        XCTAssertLessThanOrEqual(Map3DSceneBudget.triangles(of: costs, shares: shares), 700 * Map3DSceneBudget.ceiling)
    }
}

// MARK: - Decision 1244: what a followed train's frame draws

/// Decision 1244: what the Metal view draws of the still scene in one
/// frame of a follow view, counted as it shares it out (`draw` and
/// `drawSunMap` in `Map3DMetalView`): the chunks the streaming holds,
/// those in view, their shares of decision 711's budget, the main pass by
/// kind and the sun's map when it is drawn again. Not counted: the
/// trains, the streets' people and vehicles (decision 417's own budget),
/// the sky, the rain.
struct Map3DFollowFrameCount {
    var loaded = 0, inView = 0, drawn = 0, inFull = 0
    var shares: [Map3DSceneBudget.Share: Int] = [:]
    var parts: [String: Int] = [:]
    var main = 0, mainDraws = 0
    var sun = 0, sunDraws = 0, sunChunks = 0
    var levels: [Int: Int] = [:]

    /// `eachItsOwn`: decision 1244's level a chunk; without, one level a
    /// frame from the camera's distance, as before.
    init(chunks all: [Map3DScene.Chunk], camera: Map3DCamera, forward: Map3DPoint, tier: Map3DDeviceTier?, pack: Map3DModelPack,
         lod: Map3DPropLOD.Table, sun sunWay: Map3DPoint, fineSun: Bool, eachItsOwn: Bool) {
        typealias Key = Map3DStreaming.Key
        // What the streaming holds: round the target and along the way ahead.
        let end = camera.target + forward * Map3DStreaming.ahead
        let chunks = all.filter { chunk in
            let key = Key(column: chunk.column, row: chunk.row)
            return Map3DStreaming.distance(of: key, to: camera.target) <= Map3DStreaming.around
                || Map3DStreaming.distance(of: key, toWayFrom: camera.target, to: end) <= Map3DStreaming.aheadWidth
        }
        loaded = chunks.count
        let matrix = camera.viewProjection
        let frameLevel = Map3DFarDetail.level(distance: camera.distance)
        struct Seen {
            let chunk: Map3DScene.Chunk
            var detailed: Bool, closeUp: Bool
            let level: Int
            var share = Map3DSceneBudget.Share.whole
            let inView: Bool
        }
        func propTriangles(_ chunk: Map3DScene.Chunk, shadow: Bool) -> (triangles: Int, models: Set<Int>) {
            let distance = Map3DStreaming.distance(of: Key(column: chunk.column, row: chunk.row), to: camera.eye)
            let castingNone = shadow && !fineSun ? Map3DSunShadow.propsCastingNone(in: pack) : []
            var triangles = 0, models: Set<Int> = []
            for prop in chunk.props where prop.model < pack.models.count && !castingNone.contains(prop.model) {
                guard let drawn = lod.drawn(model: prop.model, chunkDistance: distance), drawn < pack.models.count else { continue }
                triangles += pack.models[drawn].triangleCount
                models.insert(drawn)
            }
            return (triangles, models)
        }
        var seen: [Seen] = chunks.map { chunk in
            let detailed = !chunk.coarse && camera.wantsDetail(minimum: chunk.minimum, maximum: chunk.maximum)
            // Decision 1437: or its kit layouts, drawn with it.
            let closeUp = (!chunk.close.isEmpty || !chunk.cityKits.isEmpty)
                && camera.drawsClose(minimum: chunk.minimum, maximum: chunk.maximum, detailed: detailed, coarse: chunk.coarse)
            let level = eachItsOwn
                ? Map3DFarDetail.level(distance: Map3DFarDetail.distance(minimum: chunk.minimum, maximum: chunk.maximum, from: camera))
                : frameLevel
            return Seen(chunk: chunk, detailed: detailed, closeUp: closeUp, level: level,
                        inView: Map3DCamera.sees(minimum: chunk.minimum, maximum: chunk.maximum, through: matrix))
        }
        // Decision 711's shares, the nearest to the target first.
        let inViewAt = seen.indices.filter { seen[$0].inView }.map { place in
            (place: place, distance: Map3DStreaming.distance(of: Key(column: seen[place].chunk.column, row: seen[place].chunk.row), to: camera.target))
        }.sorted { $0.distance < $1.distance }
        inView = inViewAt.count
        let costs: [Map3DSceneBudget.Cost] = inViewAt.map { entry in
            let one = seen[entry.place], chunk = one.chunk, afar = Map3DFarDetail.drawn(chunk.farLevels[one.level], distance: camera.distance)
            let ground = afar.baseTriangles
            // Decision 1989: and the landmarks drawn as instances.
            let simplified = ground + afar.far / 3 + afar.boxTriangles + afar.shadows / 3 + Map3DLandmarkPrototypes.triangles(of: chunk.landmarks, full: false)
            guard one.detailed else { return Map3DSceneBudget.Cost(whole: simplified, simplified: simplified, ground: ground) }
            var whole = chunk.mesh.indices.count / 3 + chunk.standIn.indices.count / 3 + chunk.shadows.indices.count / 3 + 2 * chunk.signs.count
                + Map3DLandmarkPrototypes.triangles(of: chunk.landmarks, full: true)
            for prop in chunk.props where prop.model < pack.models.count { whole += pack.models[prop.model].triangleCount }
            return Map3DSceneBudget.Cost(whole: whole, simplified: simplified, ground: ground)
        }
        let shared = Map3DSceneBudget.shares(of: costs, within: Map3DSceneBudget.triangles(tier: tier))
        for (entry, share) in zip(inViewAt, shared) {
            shares[share, default: 0] += 1
            guard share != .whole else { continue }
            seen[entry.place].share = share
            seen[entry.place].detailed = false
            seen[entry.place].closeUp = false
        }
        // The main pass.
        var propModels: Set<Int> = [], signs = 0, boxes = 0, kitPrototypes: Set<Int> = []
        for one in seen where one.inView && one.share != .nothing {
            let chunk = one.chunk, afar = Map3DFarDetail.drawn(chunk.farLevels[one.level], distance: camera.distance)
            drawn += 1
            func add(_ part: String, _ triangles: Int, draws: Int = 1) {
                guard triangles > 0 else { return }
                parts[part, default: 0] += triangles
                main += triangles
                mainDraws += draws
            }
            if one.detailed {
                inFull += 1
                add("in full: ground, track, roads", chunk.baseIndexCount / 3)
                add("in full: city", (chunk.mesh.indices.count - chunk.baseIndexCount) / 3, draws: 0)
                // Decision 1989: a draw a prototype a chunk.
                add("in full: landmarks' instances", Map3DLandmarkPrototypes.triangles(of: chunk.landmarks, full: true),
                    draws: Set(chunk.landmarks.map(\.prototype)).count)
                if one.closeUp {
                    add("in full: closest detail", chunk.close.indices.count / 3)
                    // Decision 1437: a draw a prototype, counted below.
                    add("in full: kit layouts", Map3DCityKitPrototypes.triangles(of: chunk.cityKits), draws: 0)
                    kitPrototypes.formUnion(chunk.cityKits.map(\.prototype))
                    add("in full: street fronts", chunk.facade.indices.count / 3)
                } else {
                    add("in full: stand-ins", chunk.standIn.indices.count / 3)
                }
                add("in full: ground shadows", chunk.shadows.indices.count / 3)
                let props = propTriangles(chunk, shadow: false)
                add("in full: street furniture and trees", props.triangles, draws: 0)
                propModels.formUnion(props.models)
                add("in full: signs", 2 * chunk.signs.count, draws: 0)
                signs += chunk.signs.count
            } else {
                levels[one.level, default: 0] += 1
                add(one.share == .ground ? "ground alone: ground, track, roads" : "afar: ground, track, roads", afar.baseTriangles, draws: afar.farGround > 0 ? 2 : 1)
                guard one.share < .ground else { continue }
                add("afar: simplified city", afar.far / 3)
                add("afar: landmarks' instances", Map3DLandmarkPrototypes.triangles(of: chunk.landmarks, full: false),
                    draws: Set(chunk.landmarks.map(\.prototype)).count)
                add("afar: simplified city's boxes", afar.boxTriangles, draws: 0)
                boxes += afar.boxes
                add("afar: ground shadows", afar.shadows / 3)
            }
        }
        // Decision 1212: a draw call a model of street furniture, one for
        // the signs, one for the boxes.
        mainDraws += propModels.count + (signs > 0 ? 1 : 0) + (boxes > 0 ? 1 : 0) + kitPrototypes.count
        // The sun's map, the frame it is drawn again.
        guard let region = Map3DSunShadow.region(camera: camera, sun: sunWay, size: 2_048) else { return }
        let sunMatrix = region.matrix
        var sunModels: Set<Int> = [], sunBoxes = 0, sunKits: Set<Int> = []
        for one in seen where one.share != .nothing && Map3DCamera.sees(minimum: one.chunk.minimum, maximum: one.chunk.maximum, through: sunMatrix) {
            let chunk = one.chunk, afar = Map3DFarDetail.drawn(chunk.farLevels[one.level], distance: camera.distance)
            let sunAfar = chunk.farLevels[Map3DSunShadow.farLevel(one.level, fine: fineSun)]
            sunChunks += 1
            func add(_ triangles: Int, draws: Int = 1) {
                guard triangles > 0 else { return }
                sun += triangles
                sunDraws += draws
            }
            add(one.detailed ? chunk.mesh.indices.count / 3 : afar.baseTriangles, draws: !one.detailed && afar.farGround > 0 ? 2 : 1)
            if one.detailed || one.share < .ground {
                add(Map3DLandmarkPrototypes.triangles(of: chunk.landmarks, full: one.detailed), draws: Set(chunk.landmarks.map(\.prototype)).count)
            }
            if one.detailed {
                add(chunk.standIn.indices.count / 3)
                let props = propTriangles(chunk, shadow: true)
                add(props.triangles, draws: 0)
                sunModels.formUnion(props.models)
                // Decision 1437: the kit layouts close up cast their models'.
                if one.closeUp {
                    add(Map3DCityKitPrototypes.triangles(of: chunk.cityKits), draws: 0)
                    sunKits.formUnion(chunk.cityKits.map(\.prototype))
                }
            } else if one.share < .ground {
                add(sunAfar.far / 3)
                add(sunAfar.boxTriangles, draws: 0)
                sunBoxes += sunAfar.boxes
            }
        }
        sunDraws += sunModels.count + (sunBoxes > 0 ? 1 : 0) + sunKits.count
    }
}

extension Map3DSceneBudgetTests {
    /// Decision 1244's numbers, run only with `MAP3D_FOLLOW_REPORT` set:
    /// the Kyushu map with every real line bought, a train followed from
    /// the cab, from behind and from above behind, on a phone held on its
    /// side and on a 13-inch iPad, on the lowest tier (the rung the
    /// report from the iPad named) and the highest (an M4's own): what a
    /// frame drew before, a level a frame, and draws now, a level a chunk.
    ///
    ///     MAP3D_FOLLOW_REPORT=1 swift test --skip-build --filter Map3DSceneBudgetTests/testWhatAFollowedFrameDrawsOnKyushu
    @MainActor
    func testWhatAFollowedFrameDrawsOnKyushu() throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["MAP3D_FOLLOW_REPORT"] != nil else { throw XCTSkip("set MAP3D_FOLLOW_REPORT=1") }
        let session = try FukuokaRailwaysTests.fukuoka(start: 2, balance: RelayKamomeTests.everyLine)
        var bought = 0, more = true
        while more {
            more = false
            for real in session.buyableRealLines where session.acquireRealLine(session.realLineOffer(for: real)) {
                bought += 1
                more = true
            }
        }
        let world = session.world
        print("FOLLOW-FRAME world: \(bought) lines bought, \(world.stations.count) stations, \(world.lines.count) lines, \(world.trains.count) trains")
        let resources = Map3DRealTrainsTests.resources, base = resources.appendingPathComponent("BaseMap")
        let overseas = OverseasMap.allCases.filter { OverseasMaps.open.contains($0) }
        let cities = overseas.compactMap { city in HongKongRailwaysTests.pack(city).map { (city, $0) } }
        let grounds = cities.compactMap { try? OverseasGround(city: $0.0, pack: $0.1) }
        let ground = grounds.first { $0.holds(world) }
        let tiles = try BaseMapTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan.pmtiles"), options: .alwaysMapped),
                                     cities: grounds.flatMap(\.baseMaps))
        let city = CityTileArea.areas(in: base.appendingPathComponent("city"))
        let footprints = try FootprintTiles(data: Data(contentsOf: base.appendingPathComponent("taiwan_buildings.pmtiles"), options: .alwaysMapped),
                                            cities: cities.map(\.1).flatMap(\.buildingsFiles).compactMap { try? Data(contentsOf: $0, options: .alwaysMapped) })
        let heights = try XCTUnwrap(session.heights ?? ground?.heights)
        let snapshot = world.railwaySnapshot(), skyline = CitySkyline(world: world)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let pack = Map3DModelPack.standard
        let lod = Map3DPropLOD.Table(pack: pack)
        let sun = Map3DLighting(minute: 15 * 60).sunDirection
        let places: [(String, (Double, Double), (Double, Double))] = [
            ("Hakata, toward Takeshita", (33.5897, 130.4207), (33.5664, 130.4380)),
            ("Kokura, toward Nishi-Kokura", (33.8869, 130.8827), (33.8826, 130.8730)),
            ("Kumamoto, toward the east", (32.7900, 130.6890), (32.7950, 130.7400)),
            ("between Tateno and Aso", (32.8930, 131.0400), (32.9520, 131.1210)),
        ]
        let only = environment["MAP3D_FOLLOW_PLACE"]
        let detail = environment["MAP3D_FOLLOW_PARTS"] != nil
        for (name, from, toward) in places where only == nil || name.contains(only!) {
            let at = frame.worldPosition(latitude: from.0, longitude: from.1)
            let ahead = frame.worldPosition(latitude: toward.0, longitude: toward.1)
            let scene = Map3DScene(world: world, snapshot: snapshot, skyline: skyline, focus: (x: at.x, y: at.y), baseMap: tiles, cityTiles: city,
                                   footprints: footprints, heights: heights, landCover: ground?.landCover, railways: session.railways)
            var rail = scene.point(worldX: at.x, worldY: at.y, height: 0)
            rail.y = scene.drawnGround.height(x: rail.x, z: rail.z, world: world) + 0.3
            let toward3D = scene.point(worldX: ahead.x, worldY: ahead.y, height: 0)
            let forward = try XCTUnwrap(Map3DPoint(toward3D.x - rail.x, 0, toward3D.z - rail.z).normalized)
            let pose = Map3DFollow.Pose(forward: forward, nose: rail, rail: rail, length: 160, speed: 25)
            print("FOLLOW-FRAME \(name): \(scene.chunks.count) chunks built round it")
            for viewport in [(width: Float(1_376), height: Float(1_032)), (width: Float(874), height: Float(402))] {
                // The views as they open, and from above behind pinched
                // out as far as it goes.
                for (view, scale) in [(Map3DFollow.View.cab, Float(1)), (.back, 1), (.aboveBack, 1), (.aboveBack, Map3DFollow.scales.upperBound)] {
                    var follow = Map3DFollow(train: TrainID(rawValue: 1), view: view)
                    follow.scale = scale
                    let camera = follow.camera(following: pose, from: Map3DCamera(target: rail, viewport: viewport), elapsed: 0, turnsAtOnce: true)
                    for tier in [Map3DDeviceTier.lower, .higher] {
                        let fine = tier == .higher
                        let before = Map3DFollowFrameCount(chunks: scene.chunks, camera: camera, forward: forward, tier: tier, pack: pack, lod: lod,
                                                           sun: sun, fineSun: fine, eachItsOwn: false)
                        let after = Map3DFollowFrameCount(chunks: scene.chunks, camera: camera, forward: forward, tier: tier, pack: pack, lod: lod,
                                                          sun: sun, fineSun: fine, eachItsOwn: true)
                        func line(_ label: String, _ count: Map3DFollowFrameCount) -> String {
                            "  \(label): \(count.drawn) chunks drawn of \(count.inView) in view, \(count.loaded) held (\(count.inFull) in full; "
                                + count.shares.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
                                + "); main \(count.main) triangles, \(count.mainDraws) draws; sun's map \(count.sun) triangles, \(count.sunDraws) draws, "
                                + "\(count.sunChunks) chunks; both \(count.main + count.sun) triangles, \(count.mainDraws + count.sunDraws) draws"
                        }
                        print("FOLLOW-FRAME \(name), \(Int(viewport.width))×\(Int(viewport.height)), \(view)\(scale == 1 ? "" : " pinched out"), \(tier), camera \(Int(camera.distance)) m, "
                              + "far plane \(Int(camera.depthRange.far)) m")
                        print(line("before", before))
                        print(line("after ", after))
                        guard detail else { continue }
                        for (label, count) in [("before", before), ("after ", after)] {
                            for (part, triangles) in count.parts.sorted(by: { $0.value > $1.value }) { print("      \(label) \(part): \(triangles)") }
                            print("      \(label) levels afar: " + count.levels.sorted { $0.key < $1.key }.map { "\($0.key)×\($0.value)" }.joined(separator: " "))
                        }
                    }
                }
            }
        }
    }
}
