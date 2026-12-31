import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2162: Ounaskosken silta, Rovaniemi's bridge with the railway on
/// top of its truss and the road inside: the studio's model as it was passed
/// and where it was surveyed; the line to Kemijärvi laid level on its upper
/// deck from end to end, nothing of the truss in its trains' way and nothing
/// of the game's own bridge or the map's drawn with it; a line bought before
/// it, at the height every other bridge has, left as it was; and no other
/// bridge of any map moved. (`Map3DLandmarkRegistryTests` holds its hashes,
/// size and budgets.)
@MainActor
final class Map3DOunaskoskenSiltaTests: XCTestCase {
    nonisolated private static let landmark = Map3DOunaskoskenSilta.registration
    nonisolated private static let deck = Map3DOunaskoskenSilta.railDeck
    /// The top of the rails and of the ballast under them over the sea.
    nonisolated private static let rails: Float = 89.40, ballast: Float = 89.25

    /// Every triangle kept, and near and far where the studio measured them
    /// from the middle of the river bridge, heights over the river; its
    /// ballast 14.85 m up right along the track's own line.
    func testItStandsAsSurveyed() throws {
        XCTAssertEqual(Map3DLandmarkRegistry.registration(Self.landmark.id)?.map, "rovaniemi")
        let line = try Self.line()
        for (full, triangles) in [(true, 6_794), (false, 2_988)] {
            let model = Self.landmark.model(full: full)
            XCTAssertEqual(model.indices.count / 3, triangles)
            func check(_ values: [Float], _ low: Float, _ high: Float, line: UInt = #line) throws {
                XCTAssertEqual(try XCTUnwrap(values.min()), low, accuracy: 0.02, line: line)
                XCTAssertEqual(try XCTUnwrap(values.max()), high, accuracy: 0.02, line: line)
            }
            try check(model.vertices.map(\.x), -199.54, 198.95)
            try check(model.vertices.map(\.y), -42.50, 43.03)
            try check(model.vertices.map { $0.z - Self.landmark.sink }, -4, 16)
            let faces = Self.Faces(model)
            for step in 1..<200 {
                let p = line.from + (line.to - line.from) * (Float(step) / 200)
                let top = try XCTUnwrap(faces.heights(p.x, p.y).max(), "no deck at \(p)")
                XCTAssertEqual(top - Self.landmark.sink, 14.85, accuracy: 0.05, "\(p)")
            }
        }
    }

    /// The line to Kemijärvi, once bought, runs on the deck from end to end:
    /// level, on one track as the real one, its rails 15 cm over the ballast
    /// and within 30 cm of the middle, nothing of the model in the space a
    /// train takes; whichever of the map's two lines is bought first.
    func testTheTrainsRunOnItsUpperDeck() throws {
        for lines in [["vr:KJA"], ["vr:KJA", "vr:MUL"], ["vr:MUL", "vr:KJA"]] { try checkTheDeck(Self.bought(lines), "\(lines)") }
    }

    private func checkTheDeck(_ game: Game, _ name: String) throws {
        let builder = game.builder
        let faces = [true, false].map { Self.Faces(Self.landmark.model(full: $0)) }
        let line = try Self.line(), length = (line.to - line.from).norm, way = (line.to - line.from) * (1 / length)
        var laid: Float = 0, high: [Float] = [], aside: Float = 0, over: [Float] = [], beyond: [(along: Float, height: Float)] = []
        for edge in game.snapshot.edges {
            let points = edge.geometry.points.map { builder.point($0) }
            for (a, b) in zip(points, points.dropFirst()) {
                let steps = max(1, Int((b - a).length.rounded(.up))), piece = (b - a).length / Float(steps)
                for step in 0..<steps {
                    let p = a + (b - a) * (Float(step) / Float(steps))
                    let at = SIMD2(p.x, -p.z), along = Self.dot(at - line.from, way), across = Self.dot(at - line.from, SIMD2(-way.y, way.x))
                    let rail = p.y + Map3DScene.railLift
                    guard abs(across) < 40, along > -400, along < length + 400 else { continue }
                    beyond.append((along, rail))
                    guard along > 0.5, along < length - 0.5 else { continue }
                    laid += piece
                    high.append(rail)
                    aside = max(aside, abs(across))
                    for model in faces {
                        let foot = Self.landmark.baseHeight - Self.landmark.sink
                        over.append(rail - foot - (try XCTUnwrap(model.heights(at.x, at.y).max())))
                        // The space a train takes: 1.7 m either side, from
                        // the rails up.
                        for side in [Float(-1.7), 1.7] {
                            let edge = at + SIMD2(-way.y, way.x) * side
                            XCTAssertLessThan(foot + (model.heights(edge.x, edge.y).max() ?? 0), rail + 0.05, "in the train's way \(along) m along")
                        }
                    }
                }
            }
        }
        beyond.sort { $0.along < $1.along }
        print("DECISION-2162 \(name): \(laid) m of track on the deck, rails \(high.min() ?? 0) to \(high.max() ?? 0) m, \(aside) m aside, \(over.min() ?? 0) to \(over.max() ?? 0) m over the ballast")
        print("DECISION-2162   along it " + stride(from: Float(-400), through: length + 400, by: 50).compactMap { place in
            beyond.min { abs($0.along - place) < abs($1.along - place) }.map { "\(Int(place)): \($0.height)" }
        }.joined(separator: ", "))
        // One track, as the real line has: a second would run in the air.
        XCTAssertEqual(laid, length, accuracy: 5, name)
        for height in high { XCTAssertEqual(height, Self.rails, accuracy: 0.05) }
        XCTAssertLessThan(aside, 0.3)
        XCTAssertGreaterThan(try XCTUnwrap(over.min()), 0.08)
        XCTAssertLessThan(try XCTUnwrap(over.max()), 0.25)
    }

    /// With that line the bridge stands, near and far, on the river, and the
    /// map's own road bridge there is left out; the game lays its rails on
    /// it and none of its own deck, piers or truss.
    func testItStandsWithTheTrackOnIt() throws {
        let game = try Self.bought()
        var builder = game.builder
        let decks = builder.railDecks(game.snapshot, frame: game.frame)
        XCTAssertEqual(decks.map(\.landmark), [Self.landmark.id])
        XCTAssertEqual(try XCTUnwrap(decks.first).rails, Self.rails, accuracy: 0.001)
        let before = builder
        _ = builder.addTrack(game.snapshot)
        let line = try Self.line()
        // What the track draws over the river between the ends.
        let drawn = Self.vertices(builder, near: line, margin: 1)
        XCTAssertFalse(drawn.isEmpty)
        for vertex in drawn { XCTAssertEqual(vertex.y, Self.rails, accuracy: 0.35, "not a rail: \(vertex)") }
        XCTAssertTrue(builder.state.track.trackLines.contains { builder.isOnRailDeck($0.points) && $0.kind == .bridge }, "no masts for a deck")

        var placed = before
        XCTAssertTrue(placed.addHongKongLandmarks(frame: game.frame, snapshot: game.snapshot).contains(Self.landmark.id))
        let heights = Self.vertices(placed, near: line, margin: 1).map(\.y)
        XCTAssertEqual(try XCTUnwrap(heights.min()), 70.40, accuracy: 0.02)
        XCTAssertEqual(try XCTUnwrap(heights.max()), 90.40, accuracy: 0.05)

        let map = try Self.map(game), left = map.leavingOut(builder.landmarkDecks(frame: game.frame))
        let gone = map.roads.count - left.roads.count
        print("DECISION-2162 roads left out \(gone); bridges \(map.bridges.count - left.bridges.count)")
        XCTAssertTrue(Self.roads(map, along: line).count > 0, "the map's own bridge")
        XCTAssertEqual(Self.roads(left, along: line).count, 0, "the map's own bridge drawn through it")
        XCTAssertEqual(left.roads.filter { $0.bridgeLevel == 0 }.count, map.roads.filter { $0.bridgeLevel == 0 }.count, "the roads on the ground stay")
    }

    /// A line bought before this decision runs at the height every bridge
    /// has: the landmark stays away, and the track and the map's bridge are
    /// drawn as they were.
    func testALineBoughtBeforeItIsLeftAsItWas() throws {
        let game = try Self.bought(before: true)
        var builder = game.builder
        XCTAssertEqual(builder.railDecks(game.snapshot, frame: game.frame), [])
        XCTAssertFalse(builder.addHongKongLandmarks(frame: game.frame, snapshot: game.snapshot).contains(Self.landmark.id))
        let map = try Self.map(game), left = map.leavingOut(builder.landmarkDecks(frame: game.frame)), line = try Self.line()
        XCTAssertGreaterThan(Self.roads(map, along: line).count, 0, "the map's own bridge")
        XCTAssertEqual(Self.roads(left, along: line).map(\.points), Self.roads(map, along: line).map(\.points))
        // Decision 2237: the Candle Bridge reaches in from beside the
        // region, and only the map's road under it is left out.
        let candle = try XCTUnwrap(Map3DLandmarkRegistry.registration("rovaniemi-candle-bridge"))
        let place = game.frame.worldPosition(latitude: candle.latitude, longitude: candle.longitude)
        let centre = builder.point(x: place.x, y: place.y, height: 0), half = Double(hypot(candle.size.x, candle.size.y)) / 2
        let gone = map.roads.filter { road in !left.roads.contains { $0.points == road.points && $0.bridgeLevel == road.bridgeLevel } }
        XCTAssertFalse(builder.contains(x: place.x, y: place.y))
        XCTAssertEqual(map.roads.count - left.roads.count, gone.count)
        for road in gone {
            XCTAssertGreaterThan(road.bridgeLevel, 0)
            for p in road.points { XCTAssertLessThan(hypot(p.x - Double(centre.x), p.z - Double(centre.z)), half + 20, "\(p)") }
        }
    }

    /// The height is this bridge's: no other structure of any map has one but
    /// Sky Gate Bridge R's, and the track of the line's other bridges and of the map's other
    /// line is where it was.
    func testNoOtherBridgeMoves() throws {
        var count = 0
        for file in [BundledRealData.directory.appendingPathComponent("rail_structures.json")]
            + ["fukuoka", "hongkong", "kansai", "rovaniemi"].map({ Self.packs.appendingPathComponent($0).appendingPathComponent("rail_structures.json") }) {
            let structures = try RealRailStructures(data: Data(contentsOf: file)).structures
            count += structures.count
            let held = structures.filter { $0.rail != nil }
            // Decision 2236: and Sky Gate Bridge R's, JR's two and, since
            // decision 2305, Nankai's on the same tracks (`Map3DSkyGateBridgeTests`).
            let isKansai = file.path.contains("MapPacks/kansai")
            XCTAssertEqual(held.count, isKansai ? 3 : file.path.contains("rovaniemi") ? 1 : 0, file.path)
            XCTAssertEqual(Set(held.map(\.system)), isKansai ? Map3DSkyGateBridge.systems : held.isEmpty ? [] : ["vr"], file.path)
            for one in held {
                XCTAssertEqual(try XCTUnwrap(one.rail), isKansai ? Map3DSkyGateBridge.trackLevel : Double(Self.rails - Map3DScene.railLift), accuracy: 0.001)
            }
        }
        XCTAssertGreaterThan(count, 3_000)
        let now = try Self.bought(), then = try Self.bought(before: true)
        let line = try Self.line(), middle = (line.from + line.to) * 0.5
        /// Each metre of the track over 3 km away, by where it is.
        func far(_ game: Game) -> [SIMD2<Int32>: Float] {
            var found: [SIMD2<Int32>: Float] = [:]
            for edge in game.snapshot.edges {
                for p in edge.geometry.points.map({ game.builder.point($0) }) where (SIMD2(p.x, -p.z) - middle).norm > 3_000 {
                    found[SIMD2(Int32(p.x / 8), Int32(p.z / 8))] = p.y
                }
            }
            return found
        }
        let a = far(now), b = far(then)
        let shared = a.compactMap { key, value in b[key].map { abs($0 - value) } }
        print("DECISION-2162 far from it \(shared.count) of \(a.count) places, up to \(shared.max() ?? 0) m apart")
        XCTAssertGreaterThan(shared.count, a.count * 9 / 10)
        XCTAssertLessThan(try XCTUnwrap(shared.max()), 0.5)
    }

    // MARK: -

    struct Game {
        let world: GameWorld
        let snapshot: RailwaySnapshot
        let frame: RealWorldFrame
        let ground: OverseasGround
        let builder: Map3DScene.Builder
    }

    nonisolated private static let packs = BundledRealData.directory.deletingLastPathComponent().appendingPathComponent("MapPacks")
    private static var games: [String: Game] = [:]

    /// A game with `lines` bought in that order, and the scene round the
    /// bridge; `before`, as they were laid before the bridge had its height.
    private static func bought(_ lines: [String] = ["vr:KJA"], before: Bool = false) throws -> Game {
        let key = "\(lines) \(before)"
        if let held = games[key] { return held }
        let session = try RovaniemiRailwaysTests.rovaniemi()
        if before { session.railways = try railwaysWithoutWays() }
        for id in lines {
            let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == id })
            XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? "")
        }
        let ground = try RovaniemiRailwaysTests.ground(), world = session.world, snapshot = world.railwaySnapshot()
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre), half = 500.0
        let at = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let region = WorldRegion(minX: at.x - half * metre, minY: at.y - half * metre, maxX: at.x + half * metre, maxY: at.y + half * metre)
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: ground.heights)
        builder.state.water.grid = ground.water
        builder.levelGround(under: snapshot)
        builder.target = .near
        let game = Game(world: world, snapshot: snapshot, frame: frame, ground: ground, builder: builder)
        games[key] = game
        return game
    }

    /// The railways read from a pack whose bridges name no way, as every
    /// bridge was laid before.
    private static func railwaysWithoutWays() throws -> RealRailways {
        let from = packs.appendingPathComponent("rovaniemi"), files = FileManager.default
        let to = files.temporaryDirectory.appendingPathComponent("rovaniemi-\(UUID().uuidString)")
        try files.createDirectory(at: to, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: to) }
        for name in try files.contentsOfDirectory(atPath: from.path) {
            if name == "rail_structures.json" {
                let text = try String(contentsOf: from.appendingPathComponent(name), encoding: .utf8)
                XCTAssertTrue(text.contains("\"way\":"))
                try text.replacingOccurrences(of: "\"way\":", with: "\"was\":").write(to: to.appendingPathComponent(name), atomically: true, encoding: .utf8)
            } else {
                try files.createSymbolicLink(at: to.appendingPathComponent(name), withDestinationURL: from.appendingPathComponent(name))
            }
        }
        let pack = MapPack(root: to)
        return try XCTUnwrap(RealRailways.load(overseas: [.rovaniemi], pack: { _ in pack }) { try BundledRealData.file($0, $1) }.railways)
    }

    /// The track's way over it, east and north of where it is registered.
    private static func line() throws -> (from: SIMD2<Float>, to: SIMD2<Float>) {
        let ground = try XCTUnwrap(Map3DPlacementAuditLandmarksTests.overseas["rovaniemi"]).get()
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(ground))), metre = Double(WorldCoordinate.unitsPerMetre)
        let origin = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        let ends = [deck.from, deck.to].map { end -> SIMD2<Float> in
            let at = frame.worldPosition(latitude: end.latitude, longitude: end.longitude)
            return SIMD2(Float((at.x - origin.x) / metre), Float(-(at.y - origin.y) / metre))
        }
        return (ends[0], ends[1])
    }

    private static func map(_ game: Game) throws -> Map3DBaseMap {
        try Map3DBaseMap(tiles: BaseMapTiles(data: XCTUnwrap(game.ground.baseMap)), frame: game.frame, region: game.builder.region,
                         originX: game.builder.originX, originY: game.builder.originY)
    }

    /// The map's road bridges whose middle is on the landmark.
    private static func roads(_ map: Map3DBaseMap, along line: (from: SIMD2<Float>, to: SIMD2<Float>)) -> [Map3DBaseMap.Road] {
        let length = (line.to - line.from).norm, way = (line.to - line.from) * (1 / length)
        return map.roads.filter { road in
            guard road.bridgeLevel > 0 else { return false }
            let middle = road.points[road.points.count / 2], at = SIMD2(Float(middle.x), Float(-middle.z)) - line.from
            return dot(at, way) > 20 && dot(at, way) < length - 20 && abs(dot(at, SIMD2(-way.y, way.x))) < 10
        }
    }

    /// The drawn vertices by the landmark's middle line, `margin` metres in
    /// from its ends.
    private static func vertices(_ builder: Map3DScene.Builder, near line: (from: SIMD2<Float>, to: SIMD2<Float>), margin: Float) -> [Map3DVertex] {
        let length = (line.to - line.from).norm, way = (line.to - line.from) * (1 / length)
        return builder.nearMeshes.values.flatMap(\.vertices).filter { vertex in
            let at = SIMD2(vertex.x, -vertex.z) - line.from
            return dot(at, way) > margin && dot(at, way) < length - margin && abs(dot(at, SIMD2(-way.y, way.x))) < 15
        }
    }

    nonisolated private static func dot(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { a.x * b.x + a.y * b.y }

    /// The model's faces from above, by the 4 m squares they reach.
    private struct Faces {
        private var cells: [SIMD2<Int32>: [[SIMD3<Float>]]] = [:]

        init(_ model: LandmarkMesh) {
            for at in stride(from: 0, to: model.indices.count - 2, by: 3) {
                let t = (0..<3).map { model.vertices[Int(model.indices[at + $0])] }.map { SIMD3($0.x, $0.y, $0.z) }
                for column in Self.cell(t.map(\.x).min()!)...Self.cell(t.map(\.x).max()!) {
                    for row in Self.cell(t.map(\.y).min()!)...Self.cell(t.map(\.y).max()!) { cells[SIMD2(column, row), default: []].append(t) }
                }
            }
        }

        private static func cell(_ x: Float) -> Int32 { Int32((x / 4).rounded(.down)) }

        func heights(_ x: Float, _ y: Float) -> [Float] {
            (cells[SIMD2(Self.cell(x), Self.cell(y))] ?? []).compactMap { t in
                let (a, b, c) = (t[0], t[1], t[2])
                let area = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
                guard abs(area) > 1e-4 else { return nil }
                let v = ((x - a.x) * (c.y - a.y) - (y - a.y) * (c.x - a.x)) / area, w = ((b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x)) / area
                guard v >= -1e-4, w >= -1e-4, v + w <= 1.0002 else { return nil }
                return a.z + (b.z - a.z) * v + (c.z - a.z) * w
            }
        }
    }
}

private extension SIMD2<Float> {
    var norm: Float { (x * x + y * y).squareRoot() }
}
