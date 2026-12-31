@testable import GameCore
@testable import GameCoreC
@testable import GamePresentation
import Map3DTrackLayout
import XCTest

/// Decision 2461: where Android's 3D scene opens its tunnels: at iOS's places,
/// each with a portal, and with nothing of the ground or of a wall in the way
/// of a train or of the camera behind it.
final class Scene3DTunnelMouthsTests: XCTestCase {
    private static let unit = Double(WorldCoordinate.unitsPerMetre)
    /// How many of the mesh's first vertices are the ground's squares' corners
    /// (`TerrainHeights3D.VERTEX_COUNT` in Kotlin).
    private static let groundVertices = 84 * 84 * 4

    /// A world 2,048 m by 1,024 m whose ground is `ground(x)` metres high.
    private func makeWorld(ground: ((Int) -> Int16)? = nil) throws -> GameWorld {
        var world = GameWorld(bounds: try WorldBounds(width: 131_072, height: 65_536), economy: GameEconomy(balance: 1_000_000_000_000))
        guard let ground else { return world }
        let side = GroundBlock.side, cells = side - 1
        try world.setGround(try (0..<2).map { column in
            let heights = (0..<side * side).map { ground((column * cells + $0 % side) * Int(Land.cellLength / WorldCoordinate.unitsPerMetre)) }
            return try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: column), heights: heights))
        })
        return world
    }

    private func node(_ world: inout GameWorld, _ x: Int64, _ z: Double, y: Double = 500) throws -> TrackNodeID {
        try world.buildTrackNode(at: WorldCoordinate(x: x * 64, y: Int64(y * 64), z: Int64(z * 64)))
    }

    /// Track that dives into ground 20 m high and comes up again.
    private func divingWorld() throws -> GameWorld {
        var world = try makeWorld { _ in 20 }
        let nodes = [try node(&world, 64, 20), try node(&world, 960, -10), try node(&world, 1_856, 20)]
        try world.buildTrackEdge(from: nodes[0], to: nodes[1], structure: .automatic)
        try world.buildTrackEdge(from: nodes[1], to: nodes[2], structure: .automatic)
        return world
    }

    /// `Map3DTunnelTests.staggeredWorld`'s: a double line whose second track's
    /// tunnel begins 40 m further in.
    private func staggeredWorld() throws -> GameWorld {
        var world = try makeWorld { _ in 20 }
        let outer = [try node(&world, 64, 20), try node(&world, 448, 12), try node(&world, 960, 12)]
        try world.buildTrackEdge(from: outer[0], to: outer[1], structure: .automatic)
        try world.buildTrackEdge(from: outer[1], to: outer[2], structure: .tunnel)
        let inner = [try node(&world, 64, 20, y: 504.5), try node(&world, 448, 12, y: 504.5), try node(&world, 488, 12, y: 504.5), try node(&world, 960, 12, y: 504.5)]
        try world.buildTrackEdge(from: inner[0], to: inner[1], structure: .automatic)
        try world.buildTrackEdge(from: inner[1], to: inner[2], structure: .automatic)
        try world.buildTrackEdge(from: inner[2], to: inner[3], structure: .tunnel)
        return world
    }

    /// Level track through a ridge, from ground a little under the rails on either side of it.
    private func ridgeWorld() throws -> GameWorld {
        var world = try makeWorld { x in x < 500 || x > 1_500 ? 4 : 44 }
        let nodes = [try node(&world, 100, 5), try node(&world, 440, 5), try node(&world, 1_600, 5), try node(&world, 1_900, 5)]
        try world.buildTrackEdge(from: nodes[0], to: nodes[1], structure: .surface)
        try world.buildTrackEdge(from: nodes[1], to: nodes[2], structure: .automatic)
        try world.buildTrackEdge(from: nodes[2], to: nodes[3], structure: .surface)
        return world
    }

    /// A tunnel laid at the ground's own height, which its bore stands out of.
    private func shallowWorld() throws -> GameWorld {
        var world = try makeWorld { _ in 10 }
        let nodes = [try node(&world, 100, 10), try node(&world, 400, 8), try node(&world, 900, 8), try node(&world, 1_200, 10)]
        try world.buildTrackEdge(from: nodes[0], to: nodes[1], structure: .surface)
        try world.buildTrackEdge(from: nodes[1], to: nodes[2], structure: .tunnel)
        try world.buildTrackEdge(from: nodes[2], to: nodes[3], structure: .surface)
        return world
    }

    private func worlds() throws -> [(name: String, world: GameWorld)] {
        [("dive", try divingWorld()), ("stagger", try staggeredWorld()), ("ridge", try ridgeWorld()), ("shallow", try shallowWorld())]
    }

    private func openings(_ box: WorldBox) -> [SIMD3<Float>] {
        let handle = Unmanaged.passRetained(box)
        defer { handle.release() }
        let count = worldTunnelOpenings(handle.toOpaque(), nil, 0)
        var numbers = [Float](repeating: .nan, count: Int(count))
        XCTAssertEqual(worldTunnelOpenings(handle.toOpaque(), &numbers, count), count)
        return stride(from: 0, to: numbers.count, by: 3).map { SIMD3(numbers[$0], numbers[$0 + 1], numbers[$0 + 2]) }
    }

    private func mesh(_ world: GameWorld) -> Scene3DMesh {
        let origin = Scene3DBuilder.sceneOrigin(of: world)
        return Scene3DBuilder.build(world: world, centerX: Float(1_000 - origin.x / Self.unit), centerZ: Float(500 - origin.y / Self.unit), radiusMetres: 2_000)
    }

    // MARK: Where they open

    func testTheOpeningsAreIOSsToTheLastBit() throws {
        for (name, world) in try worlds() {
            let box = WorldBox(world: world), found = openings(box)
            let builder = Map3DScene.Builder(originX: box.sceneOrigin.x, originY: box.sceneOrigin.y, region: WorldRegion(bounds: world.bounds), world: world)
            let own = builder.portalEnds(world.railwaySnapshot()).map(\.point)
            XCTAssertEqual(found, own.map { SIMD3($0.x, $0.y, $0.z) }, name)
            XCTAssertEqual(found.count, 2, name)
        }
    }

    /// iOS lays its own track as finely as the shared rule reads it.
    func testTheTrackIsReadAsFinelyAsIOSLaysIt() {
        XCTAssertEqual(Map3DScene.Builder.trackStep, Map3DTunnelLayout.trackStep)
    }

    /// Android's tunnels are those iOS draws: the inner track's out to the other's portal (decision 1100).
    func testTheInnerTrackOfAStaggeredLineOpensBesideTheOther() throws {
        let world = try staggeredWorld()
        let found = openings(WorldBox(world: world))
        XCTAssertEqual(found.count, 2)
        XCTAssertEqual(found[0].x, found[1].x, accuracy: 1.1)
        XCTAssertEqual(abs(found[0].z - found[1].z), 4.5, accuracy: 0.05)
        // The game's own begins 40 m further in.
        XCTAssertEqual(world.network.edges.flatMap(\.sectionSpans).filter { $0.kind == .tunnel }.count, 2)
        let handle = Unmanaged.passRetained(WorldBox(world: world))
        defer { handle.release() }
        let count = worldTunnels3D(handle.toOpaque(), 0, 0, 1_000_000, nil, 0)
        var numbers = [Float](repeating: 0, count: Int(count))
        XCTAssertEqual(worldTunnels3D(handle.toOpaque(), 0, 0, 1_000_000, &numbers, count), count)
        var ends: [SIMD3<Float>] = [], at = 0
        while at < numbers.count {
            let points = Int(numbers[at]), opens = Int(numbers[at + 1])
            for (bit, index) in [(1, 0), (2, points - 1)] where opens & bit != 0 {
                ends.append(SIMD3(numbers[at + 2 + index * 3], numbers[at + 3 + index * 3], numbers[at + 4 + index * 3]))
            }
            at += 2 + points * 3
        }
        XCTAssertEqual(ends, found, "the runs' open ends are the openings")
    }

    func testNoTunnelHasNoOpeningAndABufferTooSmallIsLeftAlone() throws {
        var world = try makeWorld()
        XCTAssertTrue(openings(WorldBox(world: world)).isEmpty)
        let nodes = [try node(&world, 100, 0), try node(&world, 400, 0), try node(&world, 700, 0)]
        try world.buildTrackEdge(from: nodes[0], to: nodes[1], structure: .elevated)
        XCTAssertTrue(openings(WorldBox(world: world)).isEmpty)
        XCTAssertEqual(worldTunnelOpenings(nil, nil, 0), 0)
        // One dug on from there opens where they meet; what the box kept of the world before goes with its change.
        let box = WorldBox(world: world), handle = Unmanaged.passRetained(box)
        defer { handle.release() }
        XCTAssertEqual(worldTunnelOpenings(handle.toOpaque(), nil, 0), 0)
        try box.world.buildTrackEdge(from: nodes[1], to: nodes[2], structure: .tunnel)
        box.invalidateGeometryAndTelemetryCaches()
        var numbers: [Float] = [-1, -1]
        XCTAssertEqual(worldTunnelOpenings(handle.toOpaque(), &numbers, 2), 3)
        XCTAssertEqual(numbers, [-1, -1])
    }

    // MARK: What is drawn there

    private struct Triangle {
        let a: SIMD3<Float>, b: SIMD3<Float>, c: SIMD3<Float>
        let isGround: Bool

        /// Whether the line from `p` to `q` goes through it, and where along.
        func meets(_ p: SIMD3<Float>, _ q: SIMD3<Float>) -> Float? {
            func cross(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> { SIMD3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x) }
            func dot(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float { (a * b).sum() }
            let way = q - p, e = b - a, f = c - a, h = cross(way, f), size = dot(e, h)
            guard abs(size) > 1e-6 else { return nil }
            let s = p - a, u = dot(s, h) / size, k = cross(s, e), v = dot(way, k) / size, t = dot(f, k) / size
            return u >= -1e-4 && v >= -1e-4 && u + v <= 1.0002 && t >= 0 && t <= 1 ? t : nil
        }
    }

    private func triangles(_ mesh: Scene3DMesh, near point: SIMD3<Float>, within reach: Float) -> [Triangle] {
        stride(from: 0, to: mesh.indices.count, by: 3).compactMap { first in
            let corners = (0..<3).map { mesh.vertices[Int(mesh.indices[first + $0])] }
            let xs = corners.map(\.x), zs = corners.map(\.z)
            guard xs.max()! >= point.x - reach, xs.min()! <= point.x + reach, zs.max()! >= point.z - reach, zs.min()! <= point.z + reach else { return nil }
            let p = corners.map { SIMD3($0.x, $0.y, $0.z) }
            return Triangle(a: p[0], b: p[1], c: p[2], isGround: Int(mesh.indices[first]) < Self.groundVertices)
        }
    }

    /// The rails every 4 m along the world's lines, and whether each is in a tunnel.
    private func rails(_ world: GameWorld) -> [(line: [SIMD3<Float>], isTunnel: Bool)] {
        let network = Scene3DTunnelNetwork(world: world), origin = Scene3DBuilder.sceneOrigin(of: world)
        return zip(network.edges, network.drawn).flatMap { alignment, stretches in
            stretches.map { stretch in
                let line = (Array(stride(from: stretch.start, to: stretch.end, by: 256)) + [stretch.end]).map { distance -> SIMD3<Float> in
                    let rail = Scene3DTunnelMouths.rail(alignment.geometry.location(at: distance).position, origin: origin)
                    return SIMD3(rail.x, rail.y, rail.z)
                }
                return (line, stretch.kind == .tunnel)
            }
        }
    }

    /// From 130 m out of each mouth, where the camera begins to be drawn in, to
    /// well inside it: no ground, wall or bank where the train and that camera go.
    func testNothingStandsInTheWayOfATrainAtAMouth() throws {
        for (name, world) in try worlds() {
            let mesh = mesh(world), lines = rails(world)
            for opening in openings(WorldBox(world: world)) {
                let near = triangles(mesh, near: opening, within: 180)
                var blocked = 0, looked = 0
                for (line, _) in lines {
                    for (a, b) in zip(line, line.dropFirst()) {
                        let away = a - opening
                        guard (away.x * away.x + away.z * away.z).squareRoot() <= 130 else { continue }
                        looked += 1
                        for across: Float in [-1.5, 0, 1.5] {
                            func at(_ p: SIMD3<Float>, _ y: Float) -> SIMD3<Float> { SIMD3(p.x, p.y + y, p.z + across) }
                            // Along the track, and up from the rails.
                            let ways = [Float(0.4), 1, 2.2, 3.4, 4.6].map { (at(a, $0), at(b, $0)) } + [(at(a, 0.3), at(a, 4.8))]
                            if ways.contains(where: { way in near.contains { $0.meets(way.0, way.1) != nil } }) { blocked += 1 }
                        }
                    }
                }
                XCTAssertGreaterThan(looked, 40, name)
                XCTAssertEqual(blocked, 0, name)
            }
        }
    }

    /// Seen from above there is something under every place round a mouth: no
    /// hole is left between the ground, the walls, the floor and the bank.
    func testTheGroundIsWholeRoundAMouth() throws {
        for (name, world) in try worlds() {
            let mesh = mesh(world)
            for opening in openings(WorldBox(world: world)) {
                let near = triangles(mesh, near: opening, within: 100)
                var holes: [SIMD2<Float>] = []
                for east in stride(from: Float(-79.7), through: 80, by: 3.1) {
                    for south in stride(from: Float(-14.3), through: 14, by: 0.7) {
                        let x = opening.x + east, z = opening.z + south
                        // Past the skirt far under it, which is no ground of this land.
                        let hits = near.compactMap { $0.meets(SIMD3(x, 200, z), SIMD3(x, opening.y - 30, z)) }
                        if hits.isEmpty { holes.append(SIMD2(east, south)) }
                    }
                }
                XCTAssertTrue(holes.isEmpty, "\(name): \(holes.count), first \(holes.prefix(3))")
            }
        }
    }

    /// Every triangle goes round the way its normal says, and is a triangle.
    func testEveryFaceIsSeenFromTheSideItsNormalIsOn() throws {
        for (name, world) in try worlds() {
            let mesh = mesh(world)
            XCTAssertTrue(mesh.indices.allSatisfy { Int($0) < mesh.vertices.count }, name)
            var turned = 0
            for first in stride(from: 0, to: mesh.indices.count, by: 3) {
                let v = (0..<3).map { mesh.vertices[Int(mesh.indices[first + $0])] }
                XCTAssertTrue(v.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite && $0.u.isFinite && $0.v.isFinite })
                let e = SIMD3(v[1].x - v[0].x, v[1].y - v[0].y, v[1].z - v[0].z), f = SIMD3(v[2].x - v[0].x, v[2].y - v[0].y, v[2].z - v[0].z)
                let cross = SIMD3(e.y * f.z - e.z * f.y, e.z * f.x - e.x * f.z, e.x * f.y - e.y * f.x), size = (cross * cross).sum().squareRoot()
                guard size > 0.01 else { continue }
                let n = decodeTangentNormal(tx: v[0].tx, ty: v[0].ty, tz: v[0].tz, tw: v[0].tw)
                if (cross * SIMD3(n.nx, n.ny, n.nz)).sum() / size < 0.5 { turned += 1 }
            }
            XCTAssertEqual(turned, 0, name)
        }
    }

    /// A portal at each mouth, one for two tracks side by side, its wall over the rails.
    func testEachMouthHasOnePortal() throws {
        for (name, world, portals) in [("dive", try divingWorld(), 2), ("stagger", try staggeredWorld(), 1), ("ridge", try ridgeWorld(), 2)] {
            let mesh = mesh(world)
            let trim = mesh.vertices.filter { $0.color == Scene3DPalette.portal }
            XCTAssertFalse(trim.isEmpty, name)
            // The highest of a portal is its coping, 7.5 m over the rails.
            var seen: [SIMD2<Float>] = []
            for opening in openings(WorldBox(world: world)) {
                let top = trim.filter { abs($0.x - opening.x) < 12 && abs($0.z - opening.z) < 12 }.map(\.y).max()
                XCTAssertEqual(try XCTUnwrap(top) - opening.y, 7.5, accuracy: 0.05, name)
                if !seen.contains(where: { abs($0.x - opening.x) < 12 && abs($0.y - opening.z) < 12 }) { seen.append(SIMD2(opening.x, opening.z)) }
            }
            XCTAssertEqual(seen.count, portals, name)
        }
    }

    /// Kotlin reads the ground's heights and squares from the mesh's first
    /// vertices, wherever it is cut (`TerrainHeights3D`, `RoadLand3D`).
    func testTheGroundsCornersStayFirstWhereItIsCut() throws {
        let cut = mesh(try divingWorld())
        let ground = cut.indices.prefix { Int($0) < Self.groundVertices }.count
        XCTAssertLessThan(ground, 84 * 84 * 6)
        XCTAssertGreaterThan(ground, 84 * 84 * 6 - 6 * 120)
        XCTAssertFalse(cut.indices.dropFirst(ground).contains { Int($0) < Self.groundVertices }, "the ground's own triangles are together")
        for square in 0..<84 * 84 {
            let v = cut.vertices[square * 4..<square * 4 + 4].map { $0 }
            XCTAssertEqual([v[1].x, v[2].x, v[3].x, v[1].z, v[2].z, v[3].z], [v[0].x, v[0].x + 120, v[0].x + 120, v[0].z + 120, v[0].z + 120, v[0].z])
        }
    }

    /// Decision 2512: what is left of a cut square is lit as the whole square was there, not by one corner of it.
    func testTheGroundRoundACutIsLitAsTheSquaresWere() throws {
        let mesh = mesh(try ridgeWorld())
        func way(_ v: RGVertex3D) -> SIMD3<Float> {
            let n = decodeTangentNormal(tx: v.tx, ty: v.ty, tz: v.tz, tw: v.tw)
            return SIMD3(n.nx, n.ny, n.nz)
        }
        let first = mesh.vertices[0], tail = mesh.indices.drop { Int($0) < Self.groundVertices }
        var looked = 0, turning = 0
        for index in Set(tail) {
            // Only the ground's pieces have where they lie as their surface's place.
            let v = mesh.vertices[Int(index)]
            guard v.u == v.x, v.v == v.z, v.meta == 0, v.x != 0 || v.z != 0 else { continue }
            let across = (v.x - first.x) / 120, down = (v.z - first.z) / 120
            let square = Int(down) * 84 + Int(across), u = across - across.rounded(.down), w = down - down.rounded(.down)
            // On a square's side it may be the next one's; the walls and portals have colours of their own.
            guard u > 1e-3, u < 0.999, w > 1e-3, w < 0.999, abs(u - w) > 1e-3, v.color == mesh.vertices[square * 4].color else { continue }
            let c = (0..<4).map { way(mesh.vertices[square * 4 + $0]) }
            let wanted = w > u ? c[0] + (c[1] - c[0]) * w + (c[2] - c[1]) * u : c[0] + (c[3] - c[0]) * u + (c[2] - c[3]) * w
            let gap = way(v) - wanted / (wanted * wanted).sum().squareRoot()
            XCTAssertLessThan((gap * gap).sum().squareRoot(), 2e-3)
            looked += 1
            if abs(c[0].x - c[2].x) > 0.02 { turning += 1 }
        }
        XCTAssertGreaterThan(looked, 20)
        XCTAssertGreaterThan(turning, 5)
    }

    /// Only a mouth, and a bore the ground does not cover, open the ground.
    func testADeepTunnelWithNoMouthLeavesTheGroundWhole() throws {
        var world = try makeWorld { _ in 20 }
        let nodes = [try node(&world, 100, 0), try node(&world, 900, 0)]
        let before = mesh(world)
        try world.buildTrackEdge(from: nodes[0], to: nodes[1], structure: .tunnel)
        let after = mesh(world)
        XCTAssertEqual(before.indices.count, after.indices.count)
        XCTAssertEqual(before.vertices, after.vertices)
    }

    /// The rails run out of the bore at the heights their trains do, and meet those laid on the ground.
    func testTheRailsOfACuttingAreWhereItsTrainsRun() throws {
        let world = try divingWorld(), mesh = mesh(world)
        let tops = mesh.vertices.filter { $0.color == Scene3DPalette.railTop }
        for (line, isTunnel) in rails(world) {
            for (index, point) in line.enumerated() where index > 0 && index < line.count - 1 {
                let here = tops.filter { abs($0.x - point.x) < 0.01 && abs($0.z - point.z) < 1 }
                if isTunnel { XCTAssertTrue(here.isEmpty) }
            }
        }
        for opening in openings(WorldBox(world: world)) {
            let at = tops.filter { abs($0.x - opening.x) < 0.05 && abs($0.z - opening.z) < 1 }
            XCTAssertFalse(at.isEmpty, "the rails end at the mouth itself")
            for vertex in at { XCTAssertEqual(vertex.y, opening.y, accuracy: 0.02) }
        }
    }
}
