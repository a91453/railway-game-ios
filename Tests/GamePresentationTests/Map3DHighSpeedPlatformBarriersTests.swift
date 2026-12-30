import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2444: the walls between the through tracks and the platform
/// tracks of the High Speed Rail's stations on viaducts: at each of them,
/// the line bought or not, clear of every track and of all that stands
/// there; and nowhere the station's tracks, or what it has already, leave
/// them no place.
@MainActor
final class Map3DHighSpeedPlatformBarriersTests: XCTestCase {
    private typealias Barrier = Map3DHighSpeedPlatformBarrier
    private typealias Builder = Map3DScene.Builder
    private typealias Station = HighSpeedStationHeights.Station

    nonisolated private static let stations = HighSpeedStationHeights.stations

    // MARK: - Read-only shared worlds and fixtures (decision 2467)

    private static var sharedWholeTaiwan: GameSession?
    private static var sharedWorlds: [String: GameWorld] = [:]
    private static var sharedEmpty: (Builder, Map3DPoint)?

    override class func tearDown() {
        MainActor.assumeIsolated {
            sharedWholeTaiwan = nil
            sharedWorlds = [:]
            sharedEmpty = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    private static func wholeTaiwan() throws -> GameSession {
        if let sharedWholeTaiwan { return sharedWholeTaiwan }
        let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic).kept()
        sharedWholeTaiwan = session
        return session
    }

    /// Nothing bought: the real tracks, whose spaces are each station's own.
    /// Yunlin's east one, 3.7 to 4.1 m, has no room for a wall.
    func testBeforeAnythingIsBought() throws {
        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        let worlds = try Self.stations.map { try Self.world(at: $0) }
        // Start heaviest multi-building stations first to avoid tail stragglers.
        let order = [6, 0, 2, 5, 3, 4, 1].filter { $0 < Self.stations.count } + (7..<Self.stations.count)
        let scheduled = try Self.parallel(order.count) { slot -> (Int, StationReport) in
            let index = order[slot]
            return (index, try Self.inspect(Self.stations[index], "nothing", world: worlds[index], heights: heights, railways: railways))
        }
        var byIndex: [Int: StationReport] = [:]
        for (index, report) in scheduled { byIndex[index] = report }
        for (index, station) in Self.stations.enumerated() {
            let report = byIndex[index]!
            assertReport(report)
            XCTAssertEqual(report.runs.count, station.name == "雲林" ? 1 : 2, station.name)
        }
    }

    func testWithTheLineBought() throws {
        let session = try Self.wholeTaiwan().copy()
        _ = try SharedStationLayoutTests.buy([RealBranchLine.taiwanHighSpeedRail], on: session)
        _ = session.kept()
        let world = session.world, heights = session.heights, railways = session.railways
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
        let shared = Self.warmedShared(world: world, snapshot: snapshot, frame: frame, railways: railways)
        let order = [6, 0, 2, 5, 3, 4, 1].filter { $0 < Self.stations.count } + (7..<Self.stations.count)
        let scheduled = try Self.parallel(order.count) { slot -> (Int, StationReport) in
            let index = order[slot]
            return (index, try Self.inspect(Self.stations[index], "the line", world: world, heights: heights, railways: railways,
                                            snapshot: snapshot, frame: frame, shared: shared))
        }
        var byIndex: [Int: StationReport] = [:]
        for (index, report) in scheduled { byIndex[index] = report }
        for (index, station) in Self.stations.enumerated() {
            let report = byIndex[index]!
            assertReport(report)
            // Chiayi's model has a wall of its own, 100 m long, either side.
            XCTAssertEqual(report.runs.count, station.name == "嘉義" ? 0 : 2, station.name)
        }
    }

    /// A station bought by itself is two tracks between its platforms.
    func testAStationBoughtByItselfHasNone() throws {
        let picked = Self.stations.filter { ["台中", "彰化"].contains($0.name) }
        let inputs: [(Station, GameWorld, HeightGrid?, RealRailways?)] = try picked.map { station in
            let session = try Self.wholeTaiwan().copy()
            session.selectTool(.network)
            session.setNetworkMode(.platform)
            let real = try BundledRealData.station(station.name, in: "thsr_sched")
            let pin = try XCTUnwrap(session.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: session.world)))
            XCTAssertTrue(session.buyRealStation(session.realStationOffer(for: pin, system: "thsr_sched")), session.message?.text ?? "")
            _ = session.kept()
            return (station, session.world, session.heights, session.railways)
        }
        let results = try Self.parallel(inputs.count) { index -> (viaductsEmpty: Bool, barriersEmpty: Bool) in
            let (station, world, heights, railways) = inputs[index]
            let builder = try Self.built(station, world: world, heights: heights, railways: railways)
            return (builder.state.elevated.viaducts.isEmpty, builder.highSpeedPlatformBarriers(along: builder.state.elevated.viaducts).isEmpty)
        }
        for ((station, _, _, _), result) in zip(inputs, results) {
            XCTAssertFalse(result.viaductsEmpty, station.name)
            XCTAssertTrue(result.barriersEmpty, station.name)
        }
    }

    /// Two blocks of the map that share a station plan the same walls.
    func testEveryBlockLaysTheSame() throws {
        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        let station = try XCTUnwrap(Self.stations.first { $0.name == "台中" }), world = try Self.world(at: station)
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot()
        let shared = Self.warmedShared(world: world, snapshot: snapshot, frame: frame, railways: railways)
        let offsets: [(Double, Double)] = [(-200.0, 150.0), (250, -200)]
        let plans = try Self.parallel(offsets.count) { index -> [[Map3DPoint]] in
            let builder = try Self.built(station, world: world, heights: heights, railways: railways, off: offsets[index],
                                         snapshot: snapshot, frame: frame, shared: shared)
            return builder.highSpeedPlatformBarriers(along: builder.state.elevated.viaducts).map(\.line)
        }
        XCTAssertEqual(plans[0].count, 2)
        XCTAssertEqual(plans[0].map(\.count), plans[1].map(\.count))
        for (a, b) in zip(plans[0].joined(), plans[1].joined()) { XCTAssertLessThan((a - b).length, 0.02) }
    }

    // MARK: - By the tracks alone

    /// Four or six tracks of the High Speed Rail side by side on a viaduct
    /// have two walls, by the middle two; no other tracks have any.
    func testTheTracksTellWhereTheyAre() throws {
        XCTAssertEqual(try Self.offsets(tracks: [-8.5, -2.5, 2.5, 8.5]), [-5, 5])
        XCTAssertEqual(try Self.offsets(tracks: [-19.5, -8.5, -2.5, 2.5, 8.5, 19.5]), [-5, 5])
        // Midway where the space is narrow; none where it is under 4.04 m.
        XCTAssertEqual(try Self.offsets(tracks: [-6.6, -2.5, 2.5, 7]), [-4.55, 4.75])
        XCTAssertEqual(try Self.offsets(tracks: [-6.5, -2.5, 2.5, 7]), [4.75])
        // Past the masts that stand in a wide one, as Changhua's 8 m.
        XCTAssertEqual(try Self.offsets(tracks: [-8.5, -2.5, 2.5, 10.5]), [-5, 5.5])
        XCTAssertGreaterThanOrEqual(Barrier.pastMasts - Barrier.halfWidth, Builder.mastOffset + Builder.mastFooting / 2)
        XCTAssertEqual(try Self.offsets(tracks: [-2.5, 2.5]), [], "two tracks")
        XCTAssertEqual(try Self.offsets(tracks: [-8.5, -2.5, 2.5]), [], "three")
        XCTAssertEqual(try Self.offsets(tracks: [-8.5, -2.5, 2.5, 8.5], viaduct: .railway), [], "another railway's")
        XCTAssertEqual(try Self.offsets(tracks: [-8.5, -2.5, 2.5, 8.5], viaduct: .metro), [], "a metro's")
        XCTAssertEqual(try Self.offsets(tracks: [-8.5, -2.5, 2.5, 8.5], kind: .tunnel), [], "underground")
        XCTAssertEqual(try Self.offsets(tracks: [-8.5, -2.5, 2.5, 8.5], kind: .surface), [], "on the ground")
        XCTAssertEqual(try Self.offsets(tracks: [-8.5, -2.5, 2.5, 8.5], off: 3_000), [], "away from every station")
    }

    /// They end before the platform tracks turn in to the through ones.
    func testTheyEndClearOfTheTurnouts() throws {
        var (builder, place) = try Self.empty()
        for side in [Float(-1), 1] {
            builder.addTrackPiece(Self.line(side * 2.5), kind: .viaduct, viaduct: .highSpeed)
            builder.addTrackPiece(stride(from: Float(-400), through: 400, by: 10).map {
                let turned = min(max((abs($0) - 100) / 60, 0), 1)
                return Map3DPoint($0, Self.rails, side * (8.5 - 6 * turned * turned * (3 - 2 * turned))) + place
            }, kind: .viaduct, viaduct: .highSpeed)
        }
        let runs = builder.highSpeedPlatformBarriers(along: builder.state.elevated.viaducts)
        XCTAssertEqual(runs.count, 2)
        for run in runs {
            let along = run.line.map { $0.x - place.x }
            XCTAssertGreaterThan(try XCTUnwrap(along.max()), 80)
            XCTAssertLessThan(try XCTUnwrap(along.max()), 100)
            XCTAssertGreaterThan(try XCTUnwrap(along.min()), -100)
        }
    }

    /// What stands between two tracks already keeps its place: a wall of a
    /// station's own model that side, however long it is, a column its bay; a
    /// kerb, a roof or a platform takes none.
    func testWhatAStationHasAlreadyIsNotDrawnAgain() throws {
        func laid(_ add: (inout Map3DMesh, Map3DPoint) -> Void) throws -> [Barrier.Run] {
            var (builder, place) = try Self.empty()
            for z in [Float(-8.5), -2.5, 2.5, 8.5] { builder.addTrackPiece(Self.line(z), kind: .viaduct, viaduct: .highSpeed) }
            let deck = Map3DPoint(0, Self.rails - Builder.bedDrop, 0) + place
            builder.target = .near
            builder.mesh(at: place) { add(&$0, deck) }
            return builder.highSpeedPlatformBarriers(along: builder.state.elevated.viaducts)
        }
        func box(_ mesh: inout Map3DMesh, _ deck: Map3DPoint, _ at: Map3DPoint, _ length: Float, _ width: Float, _ height: Float) {
            mesh.addBox(base: deck + at, forward: Map3DPoint(1, 0, 0), length: length, width: width, height: height, top: Barrier.concrete, side: Barrier.concrete)
        }
        XCTAssertEqual(try laid { box(&$0, $1, Map3DPoint(0, 0, 5.5), 300, 0.2, 2) }.count, 1, "a wall")
        XCTAssertEqual(try laid { box(&$0, $1, Map3DPoint(0, 0, 4.7), 100, 0.2, 2.4) }.count, 1, "a shorter one, elsewhere between them")
        let columned = try laid { box(&$0, $1, Map3DPoint(1, 0, 5.5), 0.6, 0.6, 9) }.map(\.line.count)
        XCTAssertEqual(columned.count, 3, "a column")
        XCTAssertEqual(columned.reduce(0, +), 150)
        XCTAssertEqual(try laid { box(&$0, $1, Map3DPoint(0, -0.2, 5.5), 300, 2, 0.4) }.count, 2, "a low kerb")
        XCTAssertEqual(try laid { box(&$0, $1, Map3DPoint(0, 5, 0), 300, 30, 0.4) }.count, 2, "a roof")
        XCTAssertEqual(try laid { box(&$0, $1, Map3DPoint(0, 0, 12.5), 300, 5, 1.5) }.count, 2, "a platform")
        XCTAssertEqual(try laid { box(&$0, $1, Map3DPoint(0, 0, 8.5), 300, 5, 1.5) }.count, 2, "a platform of its model's, a little nearer")
    }

    /// Hsinchu's and Taichung's are concrete, the other stations' light
    /// panels, by the place and not by the model that stands there.
    func testEachStationsKind() {
        let concrete = Self.stations.filter { $0.platformBarrier == .concrete }.map(\.name)
        XCTAssertEqual(concrete, ["新竹", "台中"])
        XCTAssertEqual(Self.stations.filter { $0.platformBarrier == .panels }.map(\.name), ["苗栗", "彰化", "雲林", "嘉義", "台南"])
    }

    /// The concrete one is in three parts; the light one has a low kerb and
    /// no beam.
    func testTheirMeasures() {
        XCTAssertTrue((0.9...1.1).contains(Barrier.wallTop))
        XCTAssertTrue((1.1...1.4).contains(Barrier.beamFoot - Barrier.wallTop))
        XCTAssertTrue((0.6...0.9).contains(Barrier.top - Barrier.beamFoot))
        XCTAssertTrue((0.4...0.5).contains(Barrier.kerbTop))
        for style in Barrier.Style.allCases { XCTAssertTrue((2.8...3.2).contains(style.top), "\(style)") }
        func thickness(_ section: Barrier.Section) -> Float { section.map(\.out).max()! - section.map(\.out).min()! }
        for part in Barrier.Style.panels.parts.dropFirst() { XCTAssertLessThan(thickness(part.section), thickness(Barrier.beam)) }
    }

    /// Its foot in the deck; each face looks out, and an edge only one face
    /// has is in the deck, a post or another part.
    func testItsShape() throws {
        for style in Barrier.Style.allCases { try checkShape(style) }
    }

    private func checkShape(_ style: Barrier.Style) throws {
        let points = (0...10).map { Map3DPoint(Float($0) * Barrier.bay, 0, 0) }
        let run = Barrier.Run(station: "", style: style, line: points, out: points.map { _ in Map3DPoint(0, 0, 1) })
        var mesh = Map3DMesh()
        mesh.addHighSpeedPlatformBarrier(run, bays: 0...10)
        let up = mesh.vertices.map(\.y), across = mesh.vertices.map(\.z)
        XCTAssertEqual(up.min(), -Barrier.sink)
        XCTAssertEqual(try XCTUnwrap(up.max()), style.top + Barrier.endCap, accuracy: 0.001)
        XCTAssertLessThanOrEqual(try XCTUnwrap(across.map(abs).max()), Barrier.halfWidth + 0.001)
        XCTAssertEqual(Set(mesh.vertices.map(\.layer)), [Map3DVertex.plain], "\(style): colours alone")
        XCTAssertLessThan(mesh.triangleCount, 170, "\(style)")
        struct Edge: Hashable { let from: SIMD3<Int32>, to: SIMD3<Int32> }
        func rounded(_ p: Map3DPoint) -> SIMD3<Int32> { SIMD3(Int32((p.x * 1000).rounded()), Int32((p.y * 1000).rounded()), Int32((p.z * 1000).rounded())) }
        var edges: [Edge: Int] = [:]
        for index in stride(from: 0, to: mesh.indices.count, by: 3) {
            let corners = (0..<3).map { mesh.vertices[Int(mesh.indices[index + $0])] }, p = corners.map(\.position)
            let normal = Map3DPoint(corners[0].nx, corners[0].ny, corners[0].nz)
            XCTAssertGreaterThan((p[1] - p[0]).cross(p[2] - p[0]).dot(normal), 0, "wound the way it looks")
            for (a, b) in [(0, 1), (1, 2), (2, 0)] { edges[Edge(from: rounded(p[a]), to: rounded(p[b])), default: 0] += 1 }
        }
        let open = edges.keys.filter { edges[Edge(from: $0.to, to: $0.from)] == nil }
        for edge in open {
            let ends = [edge.from, edge.to]
            let inDeck = ends.allSatisfy { $0.y < 0 }, inEndPost = ends.allSatisfy { $0.x == 0 || $0.x == 40_000 }
            // Within one of the parts, as high and as far across.
            let inPart = ends.allSatisfy { end in
                style.parts.contains { part in
                    let up = part.section.map { $0.up * 1_000 }, out = part.section.map { $0.out * 1_000 }
                    return Float(end.y) > up.min()! && Float(end.y) < up.max()! && Float(end.z) > out.min()! && Float(end.z) < out.max()!
                }
            }
            XCTAssertTrue(inDeck || inEndPost || inPart, "\(style): open to be seen: \(edge)")
        }
        // Each part's faces look away from its own middle.
        for section in style.parts.map(\.section) {
            let area = section.indices.reduce(Float(0)) { sum, i in
                let a = section[i], b = section[(i + 1) % section.count]
                return sum + a.out * b.up - b.out * a.up
            }
            XCTAssertGreaterThan(area, 0, "round with its inside on the left")
        }
    }

    // MARK: -

    private struct RunMetrics: Sendable {
        let style: Barrier.Style
        let length: Float
        let least: Float
        let sides: Set<Int>
    }

    private struct StationReport: Sendable {
        let name: String
        let expectedStyle: Barrier.Style
        let wallsBesideWallsEmpty: Bool
        let drawnTriangles: Int
        let runs: [RunMetrics]
        let hits: Int
        let found: [String]
        let drawnAgain: Int
    }

    private struct BayFrame: Sendable {
        let a: Map3DPoint
        let along: Map3DPoint
        let out: Map3DPoint
        let length: Float
        let first: Float
    }

    private func assertReport(_ report: StationReport) {
        let name = report.name
        XCTAssertTrue(report.wallsBesideWallsEmpty, "\(name): walls beside walls")
        XCTAssertLessThan(report.drawnTriangles, 2_000, name)
        for run in report.runs {
            XCTAssertEqual(run.style, report.expectedStyle, name)
            print("DECISION-2444 \(name), \(run.style): \(run.length) m of wall, \(run.least) m from the nearest track, \(report.drawnTriangles) triangles in all")
            XCTAssertGreaterThanOrEqual(run.least, 1.9 - 0.01, name)
            XCTAssertGreaterThanOrEqual(run.length, 100, name)
            XCTAssertLessThanOrEqual(run.length, 296, name)
            XCTAssertEqual(run.sides, [0, 1], "\(name): a track either side")
        }
        XCTAssertEqual(report.hits, 0, "\(name): in a wall's place: \(report.found)")
        XCTAssertEqual(report.drawnAgain, report.drawnTriangles, "\(name): drawn")
    }

    /// The walls of `station`: long enough, between their tracks and clear of
    /// all of them, of the platforms, the roof and the masts; as many
    /// triangles as planned; and, laid again over themselves, none.
    nonisolated private static func inspect(
        _ station: Station, _ label: String, world: GameWorld, heights: HeightGrid?, railways: RealRailways?,
        snapshot: RailwaySnapshot? = nil, frame: RealWorldFrame? = nil, shared: Map3DSharedBuild? = nil
    ) throws -> StationReport {
        let name = "\(station.name), \(label)"
        var builder = try Self.built(station, world: world, heights: heights, railways: railways, snapshot: snapshot, frame: frame, shared: shared)
        let laid = builder.state.elevated.viaducts, runs = builder.highSpeedPlatformBarriers(along: laid)
        builder.addViaducts()
        let wallsBesideWallsEmpty = builder.highSpeedPlatformBarriers(along: laid).isEmpty
        builder.addOverheadLine()
        var alone = builder, drawn = Map3DMesh()
        alone.nearMeshes = [:]
        alone.layHighSpeedPlatformBarriers(runs)
        for mesh in alone.nearMeshes.values { drawn.append(mesh) }
        let own = Set(drawn.vertices.map { Self.place($0.position) })

        let segments = laid.pieces.flatMap { piece in zip(piece.line, piece.line.dropFirst()).map { ($0, $1) } }
        var metrics: [RunMetrics] = []
        metrics.reserveCapacity(runs.count)
        for run in runs {
            let length = Float(run.line.count - 1) * Barrier.bay
            var least = Float.infinity, sides: Set<Int> = []
            for (point, out) in zip(run.line, run.out) {
                let along = Map3DPoint(out.z, 0, -out.x)
                for edge in [-Barrier.halfWidth, Barrier.halfWidth] {
                    let at = Map3DPoint(point.x + out.x * edge, 0, point.z + out.z * edge)
                    var near = Float.infinity
                    for (a, b) in segments where abs(a.y - point.y) < 3 {
                        near = min(near, Builder.distance(at, Map3DPoint(a.x, 0, a.z), Map3DPoint(b.x, 0, b.z)))
                    }
                    least = min(least, try XCTUnwrap(near.isFinite ? near : nil))
                }
                // A track at its level within 6 m of either side of it.
                for (index, sign) in [Float(-1), 1].enumerated() where segments.contains(where: { a, b in
                    let from = (a - point).dot(out) * sign, to = (b - point).dot(out) * sign
                    let s = (a - point).dot(along), e = (b - point).dot(along)
                    return s * e <= 0 && from > 0 && to > 0 && min(from, to) < 7
                }) { sides.insert(index) }
            }
            metrics.append(RunMetrics(style: run.style, length: length, least: least, sides: sides))
        }

        // Nothing else in the space it takes.
        var hits = 0, found: Set<String> = [], drawnAgain = 0
        let points = runs.flatMap(\.line), deckLow = (points.map(\.y).min() ?? .infinity) - 1, deckHigh = (points.map(\.y).max() ?? -.infinity) + 4
        // Along the first of them, as its ends show it: how far across the walls are.
        let way = runs.first.flatMap { ($0.line[$0.line.count - 1] - $0.line[0]).normalized } ?? Map3DPoint(1, 0, 0)
        let side = Map3DPoint(-way.z, 0, way.x)
        let across = points.map { $0.dot(side) }, left = (across.min() ?? 0) - 1, right = (across.max() ?? 0) + 1
        let bayGroups: [[BayFrame]] = runs.map { run in
            (0..<(run.line.count - 1)).compactMap { index in
                let a = run.line[index], b = run.line[index + 1]
                guard let along = Map3DPoint(b.x - a.x, 0, b.z - a.z).normalized else { return nil }
                return BayFrame(a: a, along: along, out: run.out[index], length: (b - a).length, first: a.dot(along))
            }
        }
        for (kind, meshes) in [("base", builder.meshes), ("near", builder.nearMeshes), ("close", builder.closeMeshes)] {
            for mesh in meshes.values where mesh.indices.count >= 3 {
                let vertices = mesh.vertices, indices = mesh.indices
                for index in stride(from: 0, to: indices.count - 2, by: 3) {
                    let p0 = vertices[Int(indices[index])].position
                    let p1 = vertices[Int(indices[index + 1])].position
                    let p2 = vertices[Int(indices[index + 2])].position
                    guard max(p0.y, max(p1.y, p2.y)) > deckLow, min(p0.y, min(p1.y, p2.y)) < deckHigh else { continue }
                    let s0 = p0.dot(side), s1 = p1.dot(side), s2 = p2.dot(side)
                    guard max(s0, max(s1, s2)) > left, min(s0, min(s1, s2)) < right else { continue }
                    if own.contains(Self.place(p0)), own.contains(Self.place(p1)), own.contains(Self.place(p2)) {
                        drawnAgain += 1
                        continue
                    }
                    let face = [p0, p1, p2]
                    for bays in bayGroups where Self.meets(face, bays) {
                        hits += 1
                        if found.count < 3 { found.insert("\(kind) \(face.map { [$0.x, $0.y, $0.z] })") }
                    }
                }
            }
        }
        return StationReport(
            name: name, expectedStyle: station.platformBarrier, wallsBesideWallsEmpty: wallsBesideWallsEmpty,
            drawnTriangles: drawn.triangleCount, runs: metrics, hits: hits, found: Array(found.prefix(3)), drawnAgain: drawnAgain
        )
    }

    /// Whether a face reaches into the box round a bay of `run`: from 5 cm
    /// over the deck to its top, as wide as its end posts.
    nonisolated private static func meets(_ face: [Map3DPoint], _ bays: [BayFrame]) -> Bool {
        let p0 = face[0], p1 = face[1], p2 = face[2]
        let minY = min(p0.y, min(p1.y, p2.y)), maxY = max(p0.y, max(p1.y, p2.y))
        for bay in bays {
            guard maxY >= bay.a.y + 0.05, minY <= bay.a.y + Barrier.top else { continue }
            let a0 = p0.dot(bay.along), a1 = p1.dot(bay.along), a2 = p2.dot(bay.along)
            guard max(a0, max(a1, a2)) >= bay.first, min(a0, min(a1, a2)) <= bay.first + bay.length else { continue }
            let o0 = (p0 - bay.a).dot(bay.out), o1 = (p1 - bay.a).dot(bay.out), o2 = (p2 - bay.a).dot(bay.out)
            guard max(o0, max(o1, o2)) >= -Barrier.halfWidth, min(o0, min(o1, o2)) <= Barrier.halfWidth else { continue }
            var part: [[Float]] = [
                [(p0 - bay.a).dot(bay.along), o0, p0.y - bay.a.y],
                [(p1 - bay.a).dot(bay.along), o1, p1.y - bay.a.y],
                [(p2 - bay.a).dot(bay.along), o2, p2.y - bay.a.y],
            ]
            for (axis, low, high) in [(0, Float(0), bay.length), (1, -Barrier.halfWidth, Barrier.halfWidth), (2, 0.05, Barrier.top)] {
                for (limit, sign) in [(low, Float(1)), (high, -1)] {
                    var next: [[Float]] = []
                    next.reserveCapacity(part.count + 1)
                    for i in part.indices {
                        let p = part[i], q = part[(i + 1) % part.count]
                        let from = (p[axis] - limit) * sign, to = (q[axis] - limit) * sign
                        if from >= 0 { next.append(p) }
                        if (from >= 0) != (to >= 0) {
                            let t = from / (from - to)
                            next.append([p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t, p[2] + (q[2] - p[2]) * t])
                        }
                    }
                    part = next
                    if part.isEmpty { break }
                }
                if part.isEmpty { break }
            }
            if part.count >= 3 { return true }
        }
        return false
    }

    nonisolated private static func place(_ p: Map3DPoint) -> SIMD3<Int32> { SIMD3(Int32((p.x * 100).rounded()), Int32((p.y * 100).rounded()), Int32((p.z * 100).rounded())) }

    private static func world(at station: Station) throws -> GameWorld {
        if let cached = sharedWorlds[station.name] { return cached }
        var world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: station.latitude, longitudeDegrees: station.longitude)), land: [])
        try world.mapGround()
        sharedWorlds[station.name] = world
        return world
    }

    /// The scene round `station` as far as its viaducts, laid but not drawn,
    /// in the game's order (`Map3DSceneAssembly`); its region's middle `off`
    /// metres east and south.
    nonisolated private static func built(
        _ station: Station, world: GameWorld, heights: HeightGrid?, railways: RealRailways?, off: (Double, Double) = (0, 0),
        snapshot: RailwaySnapshot? = nil, frame: RealWorldFrame? = nil, shared: Map3DSharedBuild? = nil
    ) throws -> Builder {
        let frame = try frame ?? XCTUnwrap(RealWorldFrame(world: world)), snapshot = snapshot ?? world.railwaySnapshot()
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let at = frame.worldPosition(latitude: station.latitude, longitude: station.longitude), reach = 600 * metre
        let x = at.x + off.0 * metre, y = at.y + off.1 * metre
        var builder = Builder(originX: at.x.rounded(), originY: at.y.rounded(),
                              region: WorldRegion(minX: x - reach, minY: y - reach, maxX: x + reach, maxY: y + reach), world: world, heights: heights)
        if let shared { builder.shared = shared }
        builder.levelGround(under: snapshot)
        builder.fixLevelledSites(frame: frame, under: snapshot)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.addGround(water: true)
        _ = builder.addTrack(snapshot)
        builder.state.realTrains.realTrackLines = Map3DScene.realTrains(world: world, railways: railways, snapshot: snapshot, builder: &builder)?.shownLanes ?? []
        builder.addPlatforms(snapshot, frame: frame)
        _ = builder.addHongKongLandmarks(frame: frame, snapshot: snapshot)
        _ = builder.addStationExteriors(snapshot, frame: frame)
        _ = builder.addStations(snapshot, frame: frame, shops: false)
        return builder
    }

    nonisolated private static func warmedShared(
        world: GameWorld, snapshot: RailwaySnapshot, frame: RealWorldFrame, railways: RealRailways?
    ) -> Map3DSharedBuild {
        let shared = Map3DSharedBuild()
        _ = shared.samples(of: snapshot)
        _ = shared.highSpeedTrack(in: world)
        _ = shared.trackKinds(of: snapshot, world: world)
        _ = shared.guideways(of: snapshot, world: world)
        if let railways {
            let key = Map3DSharedBuild.RealKey(railways, frame: frame)
            _ = shared.lineBoxes(of: railways, frame: frame)
            if let tracks = railways.tracks { _ = shared.trackBoxes(of: tracks, key: key, frame: frame) }
        }
        return shared
    }

    private final class WorkerPool<T: Sendable>: @unchecked Sendable {
        let lock = NSLock()
        var next = 0
        var results: [Result<T, Error>?]
        init(_ count: Int) { results = Array(repeating: nil, count: count) }
        func take(_ count: Int) -> Int? { lock.withLock { guard next < count else { return nil }; defer { next += 1 }; return next } }
        func store(_ index: Int, _ result: Result<T, Error>) { lock.withLock { results[index] = result } }
    }

    /// Runs `count` independent tasks on at most 4 dedicated 16 MiB threads,
    /// preserving index order and bounded peak memory (decision 2467).
    nonisolated private static func parallel<T: Sendable>(_ count: Int, _ work: @escaping @Sendable (Int) throws -> T) throws -> [T] {
        guard count > 1 else { return try (0..<count).map(work) }
        let workers = min(count, max(1, min(ProcessInfo.processInfo.activeProcessorCount, 4)))
        let pool = WorkerPool<T>(count), group = DispatchGroup()
        for _ in 0..<workers {
            group.enter()
            let thread = Thread {
                while let index = pool.take(count) { pool.store(index, Result { try work(index) }) }
                group.leave()
            }
            thread.stackSize = 16 << 20
            thread.start()
        }
        group.wait()
        return try pool.results.map { try $0!.get() }
    }

    // MARK: Tracks along x by a station's place

    private static let rails: Float = 12 + Map3DScene.railLift

    /// An empty map with Changhua's place in its middle, and that place.
    private static func empty() throws -> (Builder, Map3DPoint) {
        if let sharedEmpty { return sharedEmpty }
        let station = try XCTUnwrap(stations.first { $0.name == "彰化" }), world = try world(at: station)
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), at = frame.worldPosition(latitude: station.latitude, longitude: station.longitude)
        let reach = 5_000 * Double(WorldCoordinate.unitsPerMetre)
        let made = (Builder(originX: at.x, originY: at.y, region: WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach), world: world), Map3DPoint.zero)
        sharedEmpty = made
        return made
    }

    private static func line(_ z: Float, off: Float = 0) -> [Map3DPoint] {
        stride(from: Float(-400), through: 400, by: 16).map { Map3DPoint($0 + off, rails, z) }
    }

    /// How far across the walls stand beside `tracks`, to the centimetre.
    private static func offsets(tracks: [Float], viaduct: Map3DViaduct = .highSpeed, kind: TrackSectionKind = .viaduct, off: Float = 0) throws -> [Float] {
        var (builder, _) = try empty()
        for z in tracks { builder.addTrackPiece(line(z, off: off), kind: kind, viaduct: viaduct) }
        return builder.highSpeedPlatformBarriers(along: builder.state.elevated.viaducts).map { run in (run.line[0].z * 100).rounded() / 100 }.sorted()
    }
}
