import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// FOLLOW-FPS-GATE (decisions 1048, 1049): a light check, on every pull
/// request that touches the 3D map, that what made following a tram past
/// Kumamoto-Ekimae slow in 154 has not come back. What only an iPhone can
/// answer (frames a second, SwiftUI's layout) is the release checklist's
/// (`docs/handoff/FOLLOW-FPS-154.md`); this asks what Linux can, in a few
/// seconds: finding a model by its name, and the trains' frame of a
/// station crowded with trains, each car drawn with its model.
final class Map3DFollowCostGateTests: XCTestCase {
    private let clock = ContinuousClock()
    private func ms(_ d: Duration) -> Double { Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15 }

    /// Decision 1048: a model found by its name is a look in a table, not a
    /// walk through the pack's 1,383 names. Timed against that walk in the
    /// same run, so a slower runner moves both: the table at least four
    /// times as fast (it was some 18 times on 2026-11-28).
    func testAModelIsFoundByItsNameInATable() {
        let pack = Map3DModelPack.standard
        let names = pack.models.map(\.name)
        var asked: [String] = []
        var seed: UInt64 = 1_048
        for _ in 0..<3_000 {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            asked.append(names[Int(seed >> 33) % names.count])
        }
        _ = pack.index(of: asked[0])
        var found = 0, walked = 0
        let table = ms(clock.measure { for name in asked where pack.index(of: name) != nil { found += 1 } })
        let walk = ms(clock.measure { for name in asked where pack.models.firstIndex(where: { $0.name == name }) != nil { walked += 1 } })
        print(String(format: "FOLLOW-FPS-GATE: %d names asked of %d models, table %.2f ms, walk %.2f ms (%.0f times)",
                     asked.count, names.count, table, walk, walk / max(table, 0.001)))
        XCTAssertEqual(found, asked.count)
        XCTAssertEqual(walked, asked.count)
        XCTAssertLessThan(table * 4, walk, "a name is looked up in the table, not searched for")
    }

    /// The trains' frame with 48 trains of six cars (Kumamoto-Ekimae had
    /// 31 trams and the lines round it) standing round the eye, every car
    /// within reach of its model, weighed against the same frame as boxes
    /// only in the same run, so a slower runner moves both: at most
    /// ``ratio`` times it, and the median of 15 frames within ``budget``
    /// ms. On 2026-11-28 (Linux debug, as the CI builds): 6.7 ms with the
    /// models, 9.9 ms as boxes (0.7 times); with a model search per car
    /// as in 154 (decision 1048), 54 ms (5.5 times).
    static let ratio = 2.5
    static let budget = 60.0

    func testTheFrameOfACrowdedStationIsWithinItsBudget() throws {
        var world = try makeWorld(width: 128_000, height: 65_536, balance: 1_000_000_000)
        let types: [TrainType] = [.emu3000, .emu100, .e500ChuKuang, .haiFeng, .e200ChuKuang, .shanLan]
        let tracks = 8, perTrack = 6
        for track in 0..<tracks {
            let y = Int64(32_768 + track * 2_048)
            let a = try world.buildTrackNode(at: WorldCoordinate(x: 4_096, y: y))
            let b = try world.buildTrackNode(at: WorldCoordinate(x: 118_784, y: y))
            let edge = try world.buildTrackEdge(from: a, to: b)
            for index in 0..<perTrack {
                let train = try world.purchaseTrain(named: "T\(track)-\(index)").id
                try world.setTrainType(train, to: types[(track + index) % types.count])
                try world.setTrainCars(train, to: 6)
                try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: edge, direction: .forward), offset: Int64(24_000 + index * 15_000)))
            }
        }
        let scene = Map3DScene(world: world), motion = TrainMotion(world: world, time: 0), heights = Map3DTrains.Heights(world: world)
        let middle = scene.point(worldX: 61_440, worldY: Double(32_768 + tracks * 1_024), height: 0)
        let eye = middle + Map3DPoint(0, 60, 60)
        let pack = Map3DModelPack.standard
        _ = Map3DTrains.frame(motion, progress: 0, heights: heights, in: scene, models: pack, eye: eye)
        var frame = Map3DTrains.Frame()
        var times: [Double] = []
        for index in 0..<15 {
            times.append(ms(clock.measure {
                frame = Map3DTrains.frame(motion, progress: Double(index) / 15, heights: heights, in: scene, models: pack, eye: eye)
            }))
        }
        let median = times.sorted()[times.count / 2]
        // The same frame as boxes only, no model asked for: what this
        // runner takes for the rest of the work, to weigh the models by.
        var boxTimes: [Double] = []
        for index in 0..<15 {
            boxTimes.append(ms(clock.measure {
                _ = Map3DTrains.frame(motion, progress: Double(index) / 15, heights: heights, in: scene, models: nil, eye: eye)
            }))
        }
        let boxes = boxTimes.sorted()[boxTimes.count / 2]
        print(String(format: "FOLLOW-FPS-GATE: %d trains, %d instances, %d heads, frame median %.2f ms, longest %.2f ms (budget %.0f), as boxes %.2f ms (%.1f times)",
                     world.trains.count, frame.instances.count, frame.heads.count, median, times.max() ?? 0, Self.budget, boxes, median / max(boxes, 0.001)))
        XCTAssertEqual(frame.heads.count, tracks * perTrack)
        XCTAssertGreaterThanOrEqual(frame.instances.count, tracks * perTrack * 6, "every car drawn with its model")
        XCTAssertLessThan(median, boxes * Self.ratio, "the models cost no more than \(Self.ratio) times the boxes")
        XCTAssertLessThan(median, Self.budget, "the trains' frame of a crowded station (ms)")
    }

    /// Decision 1864: the trains' frame of the whole island bought (219
    /// trains over some 400 km, a tenth of them within 10 km of the city the
    /// camera is in) while following one: with the trains the camera cannot
    /// show left out, under a third of the time of laying them all, timed in
    /// turn in the same run, so a slower runner moves both.
    func testTheTrainsOutOfSightCostLittle() throws {
        let city: Int64 = 60_000
        var places: [(x: Int64, y: Int64)] = []
        for index in 0..<22 as Range<Int64> { places.append((x: 2_000 + index % 2 * 400, y: city - 10_000 + index * 900)) }
        for index in 0..<197 as Range<Int64> { places.append((x: 1_000, y: 1_000 + index * 2_020)) }
        let world = try Map3DTrainSightTests.world(sideMetres: 400_000, trainsAt: places)
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let scene = Map3DScene(world: world, focus: (x: 2_000 * metre, y: Double(city) * metre))
        let motion = TrainMotion(world: world, time: 0), heights = Map3DTrains.Heights(world: world), pack = Map3DModelPack.standard
        var camera = Map3DCamera(distance: 200)
        camera.pitch = 1.2
        let sight = try XCTUnwrap(Map3DTrains.Sight(eye: camera.eye, target: camera.target))
        var all = Map3DTrains.Frame(), sighted = Map3DTrains.Frame()
        var allTimes: [Double] = [], sightedTimes: [Double] = []
        for index in 0..<16 {
            let progress = Double(index) / 16
            let whole = ms(clock.measure {
                all = Map3DTrains.frame(motion, progress: progress, heights: heights, in: scene, models: pack, eye: camera.eye)
            })
            let near = ms(clock.measure {
                sighted = Map3DTrains.frame(motion, progress: progress, heights: heights, in: scene, models: pack, eye: camera.eye, sight: sight)
            })
            // The first of each warms up.
            if index > 0 { allTimes.append(whole); sightedTimes.append(near) }
        }
        let allMedian = allTimes.sorted()[allTimes.count / 2], sightedMedian = sightedTimes.sorted()[sightedTimes.count / 2]
        func kilobytes(_ frame: Map3DTrains.Frame) -> Double {
            Double([frame.boxes, frame.shadows].reduce(0) {
                $0 + $1.vertices.capacity * MemoryLayout<Map3DVertex>.stride + $1.indices.capacity * MemoryLayout<UInt32>.stride
            }) / 1_024
        }
        print(String(format: "SIGHT-1864: %d of %d trains laid, %d of %d models, meshes %.0f of %.0f KB, median %.2f of %.2f ms (%.0f %%)",
                     sighted.heads.count, all.heads.count, sighted.instances.count, all.instances.count, kilobytes(sighted), kilobytes(all),
                     sightedMedian, allMedian, sightedMedian / max(allMedian, 0.001) * 100))
        XCTAssertEqual(all.heads.count, 219)
        XCTAssertGreaterThan(sighted.heads.count, 0)
        XCTAssertLessThan(sightedMedian * 3, allMedian, "the trains out of sight are not laid")
    }
}
