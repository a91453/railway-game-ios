import Foundation
import GameCore
@testable import GamePresentation
import XCTest

final class Map3DTrainDoorsTests: XCTestCase {
    typealias Doors = Map3DTrainDoors
    private let station = StationID(rawValue: 1)
    private let budget = Map3DMicroAnim.budget(quality: .high, lowPower: false, heat: .nominal, tier: .standard)

    func testDwellAndFrameInterpolation() {
        func amount(_ now: Int64, closing: Bool = false, elapsed: Double = 0, speed: GameSpeed = .x10,
                    moving: Bool = false, distance: Float = 220, reduce: Bool = false, paused: Bool = false) -> Float {
            let times = ServiceTimes(arrival: .init(seconds: 100), exchangeEnd: now >= 108 ? .init(seconds: 115) : nil,
                                     closing: closing ? .init(seconds: 130) : nil)
            var clock = GameClock(now: .init(seconds: now), speed: speed)
            if paused { clock.pause() }
            let stop = Doors.Stop(station: station, times: times, clock: clock)
            let mode = Map3DMicroAnim.budget(quality: .high, lowPower: false, heat: .nominal, tier: .standard, reduceMotion: reduce)
            return stop.openAmount(elapsed: elapsed, moving: moving, distance: distance, budget: mode)
        }
        XCTAssertEqual(amount(100), 0)
        XCTAssertEqual(amount(102), 0.15625)
        XCTAssertEqual(amount(104), 0.5)
        XCTAssertEqual(amount(104, elapsed: 0.05), amount(104, elapsed: 0.5, speed: .x1))
        XCTAssertGreaterThan(amount(104, elapsed: 0.05), 0.5)
        XCTAssertEqual(amount(104, elapsed: 1, paused: true), 0.5)
        XCTAssertEqual(amount(108), 1)
        XCTAssertEqual(amount(129), 1)
        XCTAssertEqual(amount(130, closing: true), 1)
        XCTAssertEqual(amount(134, closing: true, elapsed: 0.05), 0.5)
        XCTAssertEqual(amount(139, closing: true), 0)
        XCTAssertEqual(amount(180, closing: true), 0)
        XCTAssertEqual(amount(120, moving: true), 0)
        XCTAssertEqual(amount(120, distance: 221), 0)
        XCTAssertEqual(amount(120, reduce: true), 0)
        XCTAssertEqual(amount(120, speed: .x60), 1)
        for speed in [GameSpeed.normal, .double, .fast] { XCTAssertEqual(amount(120, speed: speed), 0) }
    }

    func testSidesUseThePlacedCarAndRejectOtherTracksAndFloors() {
        func guide(_ offset: Float, y: Float = 0, z: Float = 0) -> Map3DScene.PlatformGuide {
            .init(station: station, edge: .edge(1), line: [.init(-120, y, z), .init(120, y, z)], offset: offset)
        }
        let model = Map3DModelPack.Model(name: "", vertices: [], minimum: .zero, maximum: .zero)
        let west = Map3DPoint(-10, 0, 0), east = -west
        for reversed in [false, true] {
            for turned in [false, true] {
                let flip = reversed != turned
                let car = Map3DTrains.instance(of: model, index: 0, from: flip ? east : west, to: flip ? west : east, stripe: 0)
                func sides(_ guides: [Map3DScene.PlatformGuide]) -> Doors.Sides {
                    Doors.sides(at: .zero, transform: car.transform, guides: guides)
                }
                XCTAssertEqual(sides([guide(-2)]), flip ? .right : .left)
                XCTAssertEqual(sides([guide(2)]), flip ? .left : .right)
                XCTAssertEqual(sides([guide(-2), guide(2)]), [.left, .right])
                XCTAssertEqual(sides([guide(2, y: 5), guide(-2, z: 5)]), [])
                XCTAssertEqual(sides([]), [])
            }
        }
    }

    func testPlatformAndServiceThroughFrame() throws {
        var world = try makeWorld(width: 100_000, height: 32_768, balance: 100_000_000, speed: .x10)
        let a = try world.buildTrackNode(at: .init(x: 6_400, y: 16_384))
        let b = try world.buildTrackNode(at: .init(x: 90_000, y: 16_384))
        let edge = try world.buildTrackEdge(from: a, to: b, gauge: .shinkansen)
        let west = try world.buildStation(named: "West", at: .init(x: 24_000, y: 16_896)).id
        let east = try world.buildStation(named: "East", at: .init(x: 74_000, y: 16_896)).id
        try world.addTrackPlatform(west, on: edge, from: 6_400, to: 32_000)
        try world.addTrackPlatform(east, on: edge, from: 52_000, to: 77_600)
        let train = try world.purchaseTrain(named: "HSR", as: .highSpeed).id
        try world.setTrainCars(train, to: 2)
        try world.placeTrain(train, at: .onEdge(.init(edge: edge, direction: .forward), offset: 32_000))
        try world.setTrainContinuation(train, along: [], stoppingAt: 32_000)
        try world.setTrainMovementRate(train, to: 1_024)
        try world.setTrainTimetable(train, to: [
            .init(station: west, arrival: .zero, departure: .init(minutes: 2)),
            .init(station: east, arrival: .init(minutes: 6), departure: .init(minutes: 8)),
        ])
        XCTAssertNil(TrainMotion(world: world, time: 0).runs.first?.doorStop)
        try world.startTrainService(train)
        try world.advance(ticks: 12)
        let scene = Map3DScene(world: world)
        let eye = scene.point(worldX: 38_400, worldY: 16_384, height: 640)
        let motion = TrainMotion(world: world, time: 1.2)
        let pack = Map3DModelPack.standard.withoutVertices()
        let heights = Map3DTrains.Heights(world: world)
        func frame(_ motion: TrainMotion, _ mode: Map3DMicroAnim.Budget) -> Map3DTrains.Frame {
            Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: pack, eye: eye, second: 1.2, microAnim: mode)
        }
        let normal = frame(motion, budget), pushed = frame(motion.pushing([train]), budget)
        XCTAssertTrue(normal.hasOpenDoors)
        XCTAssertEqual(normal.instances.filter { $0.doorOpening == 1 }.map(\.doorSides), [.left, .left])
        XCTAssertEqual(pushed.instances.filter { $0.doorOpening == 1 }.map(\.doorSides), [.right, .right])
        XCTAssertEqual(normal.ends.count, 2)
        XCTAssertEqual(normal.ends, frame(motion, .off).ends)
        XCTAssertFalse(frame(motion, .off).hasOpenDoors)
        let critical = Map3DMicroAnim.budget(quality: .high, lowPower: false, heat: .critical, tier: .higher)
        XCTAssertFalse(frame(motion, critical).hasOpenDoors)
        let distant = Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: pack,
                                       eye: eye + Map3DPoint(0, 300, 0), second: 1.2, microAnim: budget)
        XCTAssertFalse(distant.hasOpenDoors)
        XCTAssertFalse(distant.instances.isEmpty)
        try world.advance(ticks: 110)
        let travelling = TrainMotion(world: world, previous: motion, time: 12.2)
        XCTAssertNil(travelling.runs.first?.doorStop)
        let track = try XCTUnwrap(ManualDriveTrack(train: XCTUnwrap(world.train(id: train)), in: world, remaining: 10_000))
        XCTAssertNil(motion.driving(on: track, metres: 5).runs.first?.doorStop)

        try world.setStationSignal(east, to: true)
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: .init(bounds: world.bounds), world: world)
        builder.addPlatforms(world.railwaySnapshot(), suppressed: [west: .all])
        XCTAssertTrue(builder.state.platforms.laidPlatforms.isEmpty)
        XCTAssertEqual(builder.state.platforms.guides.map(\.station), [west])
    }

    private func area(_ vertices: [Map3DVertex]) -> Double {
        var area = 0.0
        for i in stride(from: 0, to: vertices.count, by: 3) {
            let a = vertices[i].position
            area += Double((vertices[i + 1].position - a).cross(vertices[i + 2].position - a).length) / 2
        }
        return area
    }

    func testAllNearCarsPartitionOnlyPassengerDoorsAndKeepBounds() throws {
        let pack = Map3DModelPack.standard
        let keys = ["n700s", "n700st", "kyushuN700", "series700", "highSpeed", "kyushu800", "kyushu787",
                    "kyushu815", "kyushu883", "kyushu885", "kyushuKiha185", "kyushuKiha200", "kyushuKiha220", "keikyuNew1000"]
        let expected = pack.models.filter { keys.contains(String($0.name.split(separator: "-").dropFirst().first ?? "")) && $0.name.hasPrefix("set-") }
        XCTAssertEqual(Set(expected.map(\.name)), Set(Doors.definitions.keys))
        XCTAssertEqual(Set(pack.doorRigs.keys.map { pack.models[$0].name }), Set(Doors.definitions.keys))
        var singles = 0, doubles = 0, crew = 0
        for (index, rig) in pack.doorRigs {
            let model = pack.models[index], name = model.name, v = rig.mesh.vertices
            let doors = try XCTUnwrap(Doors.definitions[name])
            let body = Array(v[rig.body]) + rig.leaves.flatMap { v[$0.vertices] }
            XCTAssertEqual(area(body), area(model.vertices), accuracy: 0.0001, name)
            let panes = pack.lights[index]?.windows.map { pack.models[$0].vertices } ?? []
            let windows = Array(v[rig.windows]) + rig.leaves.flatMap { v[$0.windows] }
            XCTAssertEqual(area(windows), area(panes), accuracy: 0.0001, name)
            XCTAssertEqual(rig.backings.count, 2, name)
            for (side, range) in rig.backings {
                XCTAssertGreaterThanOrEqual(range.count, 6)
                XCTAssertTrue(v[range].allSatisfy { $0.color == Map3DPalette.dark && $0.position.length.isFinite })
                XCTAssertEqual(v[range.lowerBound].ny, side == .left ? 1 : -1, accuracy: 0.001)
            }
            var position = 0
            for door in doors {
                for sign: Float in [1, -1] where door.side == 0 || door.side == sign {
                    let range = door.triangles(side: sign)
                    let source = range.isEmpty ? (0..<model.triangleCount).filter { i in
                        model.vertices[3 * i].y * sign > 0 && model.vertices[3 * i..<3 * i + 3].allSatisfy { door.contains($0.position) }
                    } : Array(range)
                    XCTAssertFalse(source.isEmpty, name)
                    let original = source.flatMap { model.vertices[3 * $0..<3 * $0 + 3] }
                    if door.crew {
                        crew += 1
                        XCTAssertTrue(Set(original).isSubset(of: Set(v[rig.body])), name)
                        continue
                    }
                    let width = door.x.upperBound - door.x.lowerBound
                    let double = name != "set-kyushu800-car" && width >= 1.15
                    let mid = (door.x.upperBound + door.x.lowerBound) / 2
                    let travels: [Float] = double ? [0.42 * width, -0.42 * width] : [(mid >= 0 ? -1 : 1) * min(0.85 * width, 0.72)]
                    if double { doubles += 1 } else { singles += 1 }
                    var moved: [Map3DVertex] = []
                    for travel in travels {
                        let leaf = try XCTUnwrap(rig.leaves.dropFirst(position).first, name)
                        XCTAssertEqual(leaf.side, sign > 0 ? .left : .right, name)
                        XCTAssertEqual(leaf.travel, travel, accuracy: 0.0001, name)
                        XCTAssertFalse(leaf.vertices.isEmpty, name)
                        XCTAssertTrue(v[leaf.vertices].allSatisfy {
                            $0.y * sign > 0 && $0.x + travel >= model.minimum.x && $0.x + travel <= model.maximum.x
                        }, name)
                        if double {
                            // No triangle may bridge a double door’s seam.
                            for range in [leaf.vertices, leaf.windows] {
                                XCTAssertTrue(v[range].allSatisfy { travel > 0 ? $0.x >= mid : $0.x <= mid }, name)
                            }
                        }
                        moved += v[leaf.vertices]
                        position += 1
                    }
                    XCTAssertEqual(area(moved), area(original), accuracy: 0.0001, name)
                    XCTAssertTrue(Set(original).isSubset(of: Set(moved)), name)
                }
            }
            XCTAssertEqual(position, rig.leaves.count, name)
        }
        XCTAssertGreaterThan(min(singles, doubles, crew), 0)
    }

    func testKyushu800SlidesEachWholeWindowTowardTheCarCentre() throws {
        let pack = Map3DModelPack.standard
        let index = try XCTUnwrap(pack.index(of: "set-kyushu800-car"))
        let rig = try XCTUnwrap(pack.doorRigs[index])
        for side in [Doors.Sides.left, .right] {
            let leaves = rig.leaves.filter { $0.side == side }
            // The wide rear door is still a single panel with one window.
            XCTAssertEqual(leaves.count, 2)
            for leaf in leaves {
                let panel = rig.mesh.vertices[leaf.vertices]
                let mid = (try XCTUnwrap(panel.map(\.x).min()) + XCTUnwrap(panel.map(\.x).max())) / 2
                XCTAssertEqual(leaf.travel, mid < 0 ? 0.72 : -0.72, accuracy: 0.0001)
                let glass = rig.mesh.vertices[leaf.windows]
                XCTAssertTrue(glass.contains { $0.x < mid } && glass.contains { $0.x > mid })
            }
        }
    }

    func test700SeriesJambsFollowOnlyTheOpeningPerimeter() throws {
        let pack = Map3DModelPack.standard
        for (index, rig) in pack.doorRigs {
            let name = pack.models[index].name
            guard name.hasPrefix("set-highSpeed-") || name.hasPrefix("set-series700-") else { continue }
            let doors = try XCTUnwrap(Doors.definitions[name]).filter { !$0.crew }
            let vertices = rig.mesh.vertices
            for range in rig.backings.values {
                var perimeter: Float = 0
                // A fixed wall across the face of a recessed door draws a dark line.
                // Both ends of every jamb must be on the same outer edge.
                for i in stride(from: range.lowerBound, to: range.upperBound, by: 6) {
                    let a = vertices[i], b = vertices[i + 1]
                    if abs(a.ny) > 0.99 { continue } // Back plate
                    let outer = doors.contains { door in
                        (a.x == b.x && (a.x == door.x.lowerBound || a.x == door.x.upperBound)) ||
                        (a.z == b.z && (a.z == door.z.lowerBound || a.z == door.z.upperBound))
                    }
                    XCTAssertTrue(outer, name)
                    perimeter += abs(a.x - b.x) + abs(a.z - b.z)
                }
                let expected = doors.reduce(Float.zero) { sum, d in
                    sum + 2 * (d.x.upperBound - d.x.lowerBound + d.z.upperBound - d.z.lowerBound)
                }
                XCTAssertEqual(perimeter, expected, accuracy: 0.001, name)
            }
        }
    }

    func testPocketDoorsRecessBeforeSlidingOnEitherSide() throws {
        let pack = Map3DModelPack.standard.withoutVertices()
        let families = ["kyushu800", "highSpeed", "n700st", "n700s", "kyushuN700", "series700"]
        var covered: Set<String> = []
        for (index, rig) in pack.doorRigs {
            let name = pack.models[index].name
            guard let family = families.first(where: { name.hasPrefix("set-\($0)-") }) else {
                XCTAssertFalse(rig.slidesInside, name)
                continue
            }
            covered.insert(family)
            var car = Map3DInstance(model: index, transform: [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1], stripe: (0, 0, 0))
            car.doorLight = 0xffeeeeee
            for side in [Doors.Sides.left, .right, [.left, .right]] {
                car.doorSides = side
                for amount: Float in [0, 0.0125, 0.025, 0.5, 1] {
                    car.doorOpening = amount
                    var draws: [Range<Int>: Map3DPackedInstance] = [:]
                    rig.draw(car) { draws[$0] = $1 }
                    for leaf in rig.leaves {
                        let panel = try XCTUnwrap(draws[leaf.vertices], name)
                        let opening = side.contains(leaf.side)
                        let depth: Float = !opening || amount == 0 ? 0 : (amount < 0.025 ? 0.02 : 0.04)
                        let slide = opening && amount > 0.025 ? leaf.travel * amount : 0
                        XCTAssertEqual(panel.c3x, slide, accuracy: 0.0001, name)
                        XCTAssertEqual(panel.c3y, leaf.side == .left ? -depth : depth, accuracy: 0.0001, name)
                        if !leaf.windows.isEmpty {
                            let pane = try XCTUnwrap(draws[leaf.windows], name)
                            XCTAssertEqual(pane.c3x, panel.c3x, name)
                            XCTAssertEqual(pane.c3y, panel.c3y, name)
                        }
                    }
                }
            }
        }
        XCTAssertEqual(covered, Set(families))
    }

    func testNightPanesTravelWithTheirLeafAfterUpload() throws {
        var pack = Map3DModelPack.standard
        let index = try XCTUnwrap(pack.index(of: "set-kyushu815-head"))
        let count = try XCTUnwrap(pack.doorRigs[index]).mesh.vertexCount
        let slim = pack.withoutVertices()
        XCTAssertEqual(slim.doorRigs[index]?.mesh.vertices.count, 0)
        XCTAssertEqual(slim.doorRigs[index]?.mesh.vertexCount, count)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let mapped = try XCTUnwrap(pack.mapDoorVertices(in: directory))
        XCTAssertEqual(mapped.file.count, pack.doorRigs.count)
        XCTAssertTrue(pack.doorRigs.values.allSatisfy { $0.mesh.vertices.isEmpty })
        let slot = try XCTUnwrap(mapped.slots[index])
        XCTAssertEqual(mapped.file.vertices(of: slot).count, count)
        let rig = try XCTUnwrap(pack.doorRigs[index])
        XCTAssertTrue(rig.mesh.vertices.isEmpty)
        var unavailable = Map3DModelPack.standard
        XCTAssertNil(unavailable.mapDoorVertices(in: URL(fileURLWithPath: #filePath)))
        XCTAssertTrue(unavailable.doorRigs.isEmpty)
        XCTAssertEqual(unavailable.models[index].vertexCount, pack.models[index].vertexCount)
        var car = Map3DTrains.instance(of: pack.models[index], index: index, from: .init(-10, 0, 0), to: .init(10, 0, 0), stripe: 0)
        let closed = car.packed
        car.doorSides = .left
        car.doorOpening = 0.5
        XCTAssertEqual(car.packed, closed)
        XCTAssertEqual(MemoryLayout<Map3DPackedInstance>.stride, 56)
        var frame = Map3DTrains.Frame()
        frame.instances = [car]
        Map3DTrainLights.add(to: &frame, pack: pack, lights: 1)
        XCTAssertEqual(frame.instances.count, 1)
        var draws: [Range<Int>: Map3DPackedInstance] = [:]
        rig.draw(frame.instances[0]) { draws[$0] = $1 }
        XCTAssertNotNil(draws[try XCTUnwrap(rig.backings[.left])])
        XCTAssertNil(draws[try XCTUnwrap(rig.backings[.right])])
        XCTAssertTrue(rig.leaves.contains { $0.side == .left && !$0.windows.isEmpty })
        for leaf in rig.leaves {
            let panel = try XCTUnwrap(draws[leaf.vertices])
            if leaf.side == .left {
                XCTAssertEqual(panel.c3x, closed.c3x + closed.c0x * leaf.travel * 0.5, accuracy: 0.0001)
                XCTAssertEqual(panel.c3z, -0.018, accuracy: 0.0001)
            } else {
                XCTAssertEqual(panel, closed)
            }
            if !leaf.windows.isEmpty {
                let light = try XCTUnwrap(draws[leaf.windows])
                XCTAssertNotEqual(light.stripeRGBA, panel.stripeRGBA)
                XCTAssertEqual(light.c3x, panel.c3x)
                XCTAssertEqual(light.c3z, panel.c3z)
            }
        }
    }
}
