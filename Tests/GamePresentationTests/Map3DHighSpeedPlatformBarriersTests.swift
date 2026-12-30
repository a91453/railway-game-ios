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

    private static let stations = HighSpeedStationHeights.stations

    /// Nothing bought: the real tracks, whose spaces are each station's own.
    /// Yunlin's west one, 3.7 to 4.1 m, has no room for a wall.
    func testBeforeAnythingIsBought() throws {
        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        for station in Self.stations {
            let world = try Self.world(at: station)
            let runs = try check(station, "nothing", world: world, heights: heights, railways: railways)
            XCTAssertEqual(runs.count, station.name == "雲林" ? 1 : 2, station.name)
        }
    }

    func testWithTheLineBought() throws {
        let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
        _ = try SharedStationLayoutTests.buy([RealBranchLine.taiwanHighSpeedRail], on: session)
        for station in Self.stations {
            let runs = try check(station, "the line", world: session.world, heights: session.heights, railways: session.railways)
            // Chiayi's model has a wall of its own, 100 m long, either side.
            XCTAssertEqual(runs.count, station.name == "嘉義" ? 0 : 2, station.name)
        }
    }

    /// A station bought by itself is two tracks between its platforms.
    func testAStationBoughtByItselfHasNone() throws {
        for station in Self.stations where ["台中", "彰化"].contains(station.name) {
            let session = try TimetableCheckupAllBoughtTests.wholeTaiwan(rules: .realistic)
            session.selectTool(.network)
            session.setNetworkMode(.platform)
            let real = try BundledRealData.station(station.name, in: "thsr_sched")
            let pin = try XCTUnwrap(session.nearestRealStation(to: try BundledRealData.point(real.coordinate, in: session.world)))
            XCTAssertTrue(session.buyRealStation(session.realStationOffer(for: pin, system: "thsr_sched")), session.message?.text ?? "")
            let builder = try Self.built(station, world: session.world, heights: session.heights, railways: session.railways)
            XCTAssertFalse(builder.state.elevated.viaducts.isEmpty, station.name)
            XCTAssertTrue(builder.highSpeedPlatformBarriers(along: builder.state.elevated.viaducts).isEmpty, station.name)
        }
    }

    /// Two blocks of the map that share a station plan the same walls.
    func testEveryBlockLaysTheSame() throws {
        let railways = try BundledRealData.railways(), heights = try Map3DPlacementAuditLandmarksTests.taiwanHeights.get()
        let station = try XCTUnwrap(Self.stations.first { $0.name == "台中" }), world = try Self.world(at: station)
        let plans = try [(-200.0, 150.0), (250, -200)].map { off in
            let builder = try Self.built(station, world: world, heights: heights, railways: railways, off: off)
            return builder.highSpeedPlatformBarriers(along: builder.state.elevated.viaducts)
        }
        XCTAssertEqual(plans[0].count, 2)
        XCTAssertEqual(plans[0].map(\.line.count), plans[1].map(\.line.count))
        for (a, b) in zip(plans[0].flatMap(\.line), plans[1].flatMap(\.line)) { XCTAssertLessThan((a - b).length, 0.02) }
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

    /// The walls of `station`: long enough, between their tracks and clear of
    /// all of them, of the platforms, the roof and the masts; as many
    /// triangles as planned; and, laid again over themselves, none.
    private func check(_ station: Station, _ name: String, world: GameWorld, heights: HeightGrid?, railways: RealRailways?) throws -> [Barrier.Run] {
        let name = "\(station.name), \(name)"
        var builder = try Self.built(station, world: world, heights: heights, railways: railways)
        let laid = builder.state.elevated.viaducts, runs = builder.highSpeedPlatformBarriers(along: laid)
        builder.addViaducts()
        XCTAssertTrue(builder.highSpeedPlatformBarriers(along: laid).isEmpty, "\(name): walls beside walls")
        builder.addOverheadLine()
        var alone = builder, drawn = Map3DMesh()
        alone.nearMeshes = [:]
        alone.layHighSpeedPlatformBarriers(runs)
        for mesh in alone.nearMeshes.values { drawn.append(mesh) }
        let own = Set(drawn.vertices.map { Self.place($0.position) })
        XCTAssertLessThan(drawn.triangleCount, 2_000, name)

        let segments = laid.pieces.flatMap { piece in zip(piece.line, piece.line.dropFirst()).map { ($0, $1) } }
        for run in runs {
            XCTAssertEqual(run.style, station.platformBarrier, name)
            let length = Float(run.line.count - 1) * Barrier.bay
            var least = Float.infinity, sides: Set<Int> = []
            for (point, out) in zip(run.line, run.out) {
                for edge in [-Barrier.halfWidth, Barrier.halfWidth] {
                    let at = point + out * edge
                    let near = segments.filter { abs($0.0.y - point.y) < 3 }.map { Builder.distance(Map3DPoint(at.x, 0, at.z), Map3DPoint($0.0.x, 0, $0.0.z), Map3DPoint($0.1.x, 0, $0.1.z)) }.min()
                    least = min(least, try XCTUnwrap(near))
                }
                // A track at its level within 6 m of either side of it.
                for (index, sign) in [Float(-1), 1].enumerated() where segments.contains(where: { a, b in
                    let from = (a - point).dot(out) * sign, to = (b - point).dot(out) * sign
                    let along = Map3DPoint(out.z, 0, -out.x), s = (a - point).dot(along), e = (b - point).dot(along)
                    return s * e <= 0 && from > 0 && to > 0 && min(from, to) < 7
                }) { sides.insert(index) }
            }
            print("DECISION-2444 \(name), \(run.style): \(length) m of wall, \(least) m from the nearest track, \(drawn.triangleCount) triangles in all")
            XCTAssertGreaterThanOrEqual(least, 1.9 - 0.01, name)
            XCTAssertGreaterThanOrEqual(length, 100, name)
            XCTAssertLessThanOrEqual(length, 296, name)
            XCTAssertEqual(sides, [0, 1], "\(name): a track either side")
        }

        // Nothing else in the space it takes.
        var hits = 0, found: Set<String> = [], drawnAgain = 0
        let points = runs.flatMap(\.line), deck = (low: points.map(\.y).min() ?? .infinity, high: points.map(\.y).max() ?? -.infinity)
        // Along the first of them, as its ends show it: how far across the walls are.
        let way = runs.first.flatMap { ($0.line[$0.line.count - 1] - $0.line[0]).normalized } ?? Map3DPoint(1, 0, 0), side = Map3DPoint(-way.z, 0, way.x)
        let across = points.map { $0.dot(side) }, left = (across.min() ?? 0) - 1, right = (across.max() ?? 0) + 1
        for (kind, meshes) in [("base", builder.meshes), ("near", builder.nearMeshes), ("close", builder.closeMeshes)] {
            for mesh in meshes.values {
                for index in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
                    let p = (0..<3).map { mesh.vertices[Int(mesh.indices[index + $0])].position }
                    guard p.contains(where: { $0.y > deck.low - 1 }), p.contains(where: { $0.y < deck.high + 4 }),
                          p.contains(where: { $0.dot(side) > left }), p.contains(where: { $0.dot(side) < right }) else { continue }
                    if p.allSatisfy({ own.contains(Self.place($0)) }) { drawnAgain += 1; continue }
                    for run in runs where Self.meets(p, run) { hits += 1; found.insert("\(kind) \(p.map { [$0.x, $0.y, $0.z] })") }
                }
            }
        }
        XCTAssertEqual(hits, 0, "\(name): in a wall's place: \(Array(found.prefix(3)))")
        XCTAssertEqual(drawnAgain, drawn.triangleCount, "\(name): drawn")
        return runs
    }

    /// Whether a face reaches into the box round a bay of `run`: from 5 cm
    /// over the deck to its top, as wide as its end posts.
    private static func meets(_ face: [Map3DPoint], _ run: Barrier.Run) -> Bool {
        for index in 0..<run.line.count - 1 {
            let a = run.line[index], b = run.line[index + 1]
            guard let along = Map3DPoint(b.x - a.x, 0, b.z - a.z).normalized else { continue }
            let out = run.out[index], length = (b - a).length, first = a.dot(along)
            guard max(face[0].dot(along), face[1].dot(along), face[2].dot(along)) >= first,
                  min(face[0].dot(along), face[1].dot(along), face[2].dot(along)) <= first + length else { continue }
            var part = face.map { [($0 - a).dot(along), ($0 - a).dot(out), $0.y - a.y] }
            for (axis, low, high) in [(0, Float(0), length), (1, -Barrier.halfWidth, Barrier.halfWidth), (2, 0.05, Barrier.top)] {
                for (limit, sign) in [(low, Float(1)), (high, -1)] {
                    part = part.indices.flatMap { i -> [[Float]] in
                        let p = part[i], q = part[(i + 1) % part.count], from = (p[axis] - limit) * sign, to = (q[axis] - limit) * sign
                        return (from >= 0 ? [p] : []) + ((from >= 0) != (to >= 0) ? [zip(p, q).map { $0 + ($1 - $0) * (from / (from - to)) }] : [])
                    }
                }
            }
            if part.count >= 3 { return true }
        }
        return false
    }

    private static func place(_ p: Map3DPoint) -> SIMD3<Int32> { SIMD3(Int32((p.x * 100).rounded()), Int32((p.y * 100).rounded()), Int32((p.z * 100).rounded())) }

    private static func world(at station: Station) throws -> GameWorld {
        var world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: station.latitude, longitudeDegrees: station.longitude)), land: [])
        try world.mapGround()
        return world
    }

    /// The scene round `station` as far as its viaducts, laid but not drawn,
    /// in the game's order (`Map3DSceneAssembly`); its region's middle `off`
    /// metres east and south.
    private static func built(_ station: Station, world: GameWorld, heights: HeightGrid?, railways: RealRailways?, off: (Double, Double) = (0, 0)) throws -> Builder {
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), snapshot = world.railwaySnapshot(), metre = Double(WorldCoordinate.unitsPerMetre)
        let at = frame.worldPosition(latitude: station.latitude, longitude: station.longitude), reach = 600 * metre
        let x = at.x + off.0 * metre, y = at.y + off.1 * metre
        var builder = Builder(originX: at.x.rounded(), originY: at.y.rounded(),
                              region: WorldRegion(minX: x - reach, minY: y - reach, maxX: x + reach, maxY: y + reach), world: world, heights: heights)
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

    // MARK: Tracks along x by a station's place

    private static let rails: Float = 12 + Map3DScene.railLift

    /// An empty map with Changhua's place in its middle, and that place.
    private static func empty() throws -> (Builder, Map3DPoint) {
        let station = try XCTUnwrap(stations.first { $0.name == "彰化" }), world = try world(at: station)
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), at = frame.worldPosition(latitude: station.latitude, longitude: station.longitude)
        let reach = 5_000 * Double(WorldCoordinate.unitsPerMetre)
        return (Builder(originX: at.x, originY: at.y, region: WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach), world: world), .zero)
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
