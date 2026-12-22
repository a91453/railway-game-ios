import Foundation
@testable import GameCore
@testable import GamePresentation
import Map3DMeshData
import XCTest

/// Decision 1819: Minquan West Road station's storeys, and their place on
/// the map where the two lines' islands are laid as the real ones are.
@MainActor
final class Map3DMinquanWestStationTests: XCTestCase {
    typealias Station = Map3DMinquanWestStation
    typealias Builder = Map3DScene.Builder
    typealias Placement = Station.Placement

    // MARK: The model

    func testEveryGroupDecodesWithItsStoreyPartAndMaterial() {
        XCTAssertEqual(Station.groups.count, Map3DMinquanWestMesh.groups.count, "every group decodes")
        XCTAssertEqual(Station.groups.count, 83)
        var triangles: [Station.Storey: Int] = [:], flat = 0
        for group in Station.groups {
            XCTAssertFalse(group.triangles.isEmpty, "\(group.storey) \(group.part) \(group.material)")
            XCTAssertEqual(Set(group.triangles.joined()).count, group.points.count, "no vertex left over")
            triangles[group.storey, default: 0] += group.triangles.count
            for corners in group.triangles {
                let p = corners.map { group.points[$0] }
                if (p[1] - p[0]).cross(p[2] - p[0]).length == 0 { flat += 1 }
            }
        }
        XCTAssertEqual(flat, 0, "no triangle without area")
        XCTAssertEqual(triangles, [.exits: 750, .hall: 2_924, .redPlatform: 3_500, .transfer: 4_004, .orangePlatform: 3_676])
        XCTAssertEqual(Station.mesh(.surface).triangleCount, 3_674)
        XCTAssertEqual(Station.mesh(.underground).triangleCount, 11_180)
    }

    /// Each storey shows alone, at its own heights, and each part can be
    /// taken away; a storey alone is open from above.
    func testEachStoreyAndPartShowsAlone() throws {
        let heights: [Station.Storey: ClosedRange<Float>] = [
            .exits: 0...3.8, .hall: 0...10.1, .redPlatform: -8.6...4.1, .transfer: -12.6...3.4, .orangePlatform: -22...(-2.8),
        ]
        var sum = 0
        for storey in Station.Storey.allCases {
            let mesh = Station.mesh(Station.Cutaway(storeys: [storey]))
            sum += mesh.triangleCount
            let bounds = try XCTUnwrap(mesh.bounds, storey.rawValue), range = try XCTUnwrap(heights[storey])
            XCTAssertEqual(bounds.min.y, range.lowerBound, accuracy: 0.06, storey.rawValue)
            XCTAssertEqual(bounds.max.y, range.upperBound, accuracy: 0.06, storey.rawValue)
            let covered = Station.groups.filter { $0.storey == storey && ($0.part == .ceiling || $0.part == .roof) }
                .reduce(0) { $0 + $1.triangles.count }
            XCTAssertEqual(Station.mesh(.only(storey)).triangleCount, mesh.triangleCount - covered, storey.rawValue)
        }
        XCTAssertEqual(sum, Station.mesh().triangleCount)
        for part in Station.Part.allCases {
            let without = Station.Cutaway(parts: Set(Station.Part.allCases).subtracting([part]))
            let alone = Station.mesh(Station.Cutaway(parts: [part])).triangleCount
            XCTAssertGreaterThan(alone, 0, part.rawValue)
            XCTAssertEqual(Station.mesh(without).triangleCount + alone, sum, part.rawValue)
        }
        XCTAssertTrue(Station.mesh(Station.Cutaway(storeys: [])).isEmpty)
    }

    func testItsColoursAreThePalettes() throws {
        let files = try Map3DPaletteGuardTests.sourceFiles()
        let palette = Set(Map3DPaletteGuardTests.paletteHexes(files).map { Map3DColor.rgb(UInt32($0, radix: 16)!) })
        XCTAssertEqual(Station.palette.filter { !palette.contains($0.value) }.keys.sorted(), [])
        XCTAssertEqual(Set(Station.groups.map(\.material)), Set(Station.palette.keys), "a colour for each material, and none over")
    }

    /// No word, name or maker on the model, and nothing of whoever made it
    /// or where it was made in the files.
    func testItsFilesNameNoOneAndNoPlaceOutsideTheRepository() throws {
        let root = Map3DPaletteGuardTests.root
        for path in ["Sources/Map3DMeshData/Map3DMinquanWestMesh.swift", "Sources/GamePresentation/Map3DMinquanWestStation.swift",
                     "tools/landmarks/storey_glb_to_swift.py", "docs/decisions/1819.md"] {
            let text = try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
            for word in ["/Users/", "/tmp/", "railway-assets", "Metro Taipei", "TRTC"] {
                XCTAssertFalse(text.contains(word), "\(path): \(word)")
            }
        }
    }

    // MARK: On the map

    /// How the two lines are laid: metres and degrees.
    struct Laid {
        var red: Double = 160, orange: Double = 91.6
        var redSpacing: Double = 12.4, orangeSpacing: Double = 14.6
        var depth: Double = 13, rise: Double = 12
        var length: Double = 132
        /// How far east and south the Red Line is moved.
        var aside: Double = 0, south: Double = 0
        var orangePlatforms = 2
    }

    /// Flat ground at 0 m, the Orange Line's two tunnels 25 m down and the
    /// Red Line's 13 m down across them, each 300 m long with a platform in
    /// its middle: the real lines' bearings and islands.
    private func world(_ laid: Laid = Laid()) throws -> GameWorld {
        var world = try GameWorld(bounds: WorldBounds(width: 81_920, height: 32_768),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        let station = try world.buildStation(named: "Crossing", at: PlanPoint(x: 40_960, y: 14_400))
        func line(bearing: Double, spacing: Double, x: Double, y: Double, down: Double, platforms: Int) throws {
            let way = (x: sin(bearing * .pi / 180), y: -cos(bearing * .pi / 180))
            for side in [-0.5, 0.5] {
                let middle = (x: x - way.y * spacing * side, y: y + way.x * spacing * side)
                func at(_ along: Double) -> WorldCoordinate {
                    WorldCoordinate(x: Int64(((middle.x + way.x * along) * 64).rounded()), y: Int64(((middle.y + way.y * along) * 64).rounded()),
                                    z: Int64((-down * 64).rounded()))
                }
                let edge = try world.buildTrackEdge(from: try world.buildTrackNode(at: at(-150)), to: try world.buildTrackNode(at: at(150)),
                                                    structure: .tunnel)
                if side < 0 || platforms == 2 {
                    try world.addTrackPlatform(station.id, on: edge, from: Int64((150 - laid.length / 2) * 64),
                                               to: Int64((150 + laid.length / 2) * 64))
                }
            }
        }
        try line(bearing: laid.orange, spacing: laid.orangeSpacing, x: 640, y: 180, down: laid.depth + laid.rise, platforms: laid.orangePlatforms)
        try line(bearing: laid.red, spacing: laid.redSpacing, x: 644 + laid.aside, y: 249 + laid.south, down: laid.depth, platforms: 2)
        return world
    }

    private func placed(_ world: GameWorld) -> (placement: Placement?, stations: Map3DUndergroundStations, scene: Map3DScene) {
        let scene = Map3DScene(world: world)
        let stations = Map3DUndergroundStations(world.railwaySnapshot(), point: scene.point, cover: scene.trackCover)
        return (Station.placement(of: stations.platforms.map { ($0.station, $0.line) }, cover: scene.trackCover), stations, scene)
    }

    func testItIsFoundWhereTheTwoIslandsCrossAsTheRealOnesDo() throws {
        let (found, stations, scene) = placed(try world())
        let placement = try XCTUnwrap(found)
        XCTAssertEqual(placement.station, stations.platforms.first?.station)
        XCTAssertEqual(stations.platforms.count, 4)
        XCTAssertTrue(stations.platforms.allSatisfy(\.island))
        XCTAssertEqual(placement.red.track, 6.2, accuracy: 0.03)
        XCTAssertEqual(placement.orange.track, 7.3, accuracy: 0.03)
        XCTAssertEqual(placement.red.edge, 6.2 - Builder.platformEdge, accuracy: 0.03, "the platform's edge where the game has it")
        XCTAssertEqual(placement.red.halfLength, 66, accuracy: 0.05, "as long as the game's platform")
        XCTAssertEqual(placement.red.middle.y - placement.orange.middle.y, 12, accuracy: 0.05)
        // The see-through view finds the same.
        let seen = Map3DXRay.platforms(try world().railwaySnapshot(), in: scene)
        XCTAssertEqual(Station.placement(of: seen.map { ($0.station, $0.line) }, cover: scene.trackCover), placement)
    }

    /// Any other station keeps its generic boxes: two tracks too close for
    /// an island, too little height between the lines, too near the street,
    /// the lines turned or moved, or one platform short.
    func testNoOtherStationIsTakenForIt() throws {
        let others: [(String, Laid)] = [
            ("5 m apart, side platforms", Laid(redSpacing: 5, orangeSpacing: 5)),
            ("an island too narrow", Laid(redSpacing: 10)),
            ("8 m between the lines", Laid(rise: 8.5)),
            ("too near the street", Laid(depth: 6)),
            ("the Red Line the other way across", Laid(red: 20)),
            ("both turned", Laid(red: 180, orange: 111.6)),
            ("the Red Line's platforms further off", Laid(aside: 20)),
            ("one platform short", Laid(orangePlatforms: 1)),
        ]
        for (what, laid) in others {
            XCTAssertNil(placed(try world(laid)).placement, what)
        }
    }

    // MARK: Clearance

    /// The triangles of `mesh` as their corners.
    private func triangles(_ mesh: Map3DMesh) -> [[Map3DPoint]] {
        stride(from: 0, to: mesh.indices.count, by: 3).map { at in (0..<3).map { mesh.vertices[Int(mesh.indices[at + $0])].position } }
    }

    /// How many of `triangles` reach into a car's outline with 0.1 m round
    /// it, cut across `track` every 5 m from `beyond` metres before its
    /// platform to as many after.
    private func struck(_ triangles: [[Map3DPoint]], along track: [Map3DPoint], beyond: Float) throws -> (cuts: Int, hits: [String]) {
        let half = Map3DTrains.carWidth / 2 + 0.1, low: Float = 0.1, high = Map3DTrains.carHeight + 0.1
        let first = track[0], last = track[track.count - 1]
        let length = Map3DPoint(last.x - first.x, 0, last.z - first.z).length
        let way = try XCTUnwrap(Map3DPoint(last.x - first.x, 0, last.z - first.z).normalized), across = Map3DPoint(-way.z, 0, way.x)
        let local = triangles.map { corners in
            corners.map { (s: ($0 - first).dot(way), u: ($0 - first).dot(across), y: $0.y - first.y) }
        }.filter { corners in
            corners.map(\.u).min()! < half && corners.map(\.u).max()! > -half && corners.map(\.y).min()! < high && corners.map(\.y).max()! > low
        }
        var cuts = 0, hits: [String] = []
        for along in stride(from: -beyond, through: length + beyond, by: 5) {
            cuts += 1
            for corners in local {
                // Where the triangle crosses the cut: a segment.
                var ends: [(u: Float, y: Float)] = []
                for (a, b) in [(0, 1), (1, 2), (2, 0)] {
                    let p = corners[a], q = corners[b]
                    guard (p.s - along) * (q.s - along) <= 0, p.s != q.s else { continue }
                    let t = (along - p.s) / (q.s - p.s)
                    ends.append((p.u + (q.u - p.u) * t, p.y + (q.y - p.y) * t))
                }
                guard ends.count >= 2 else { continue }
                for other in ends.dropFirst() where crosses(ends[0], other, half: half, low: low, high: high) {
                    hits.append("\(along) m: \(ends[0]) \(other)")
                }
            }
        }
        return (cuts, hits)
    }

    /// Whether the segment `a b` passes inside the car's outline.
    private func crosses(_ a: (u: Float, y: Float), _ b: (u: Float, y: Float), half: Float, low: Float, high: Float) -> Bool {
        var from: Float = 0, to: Float = 1
        for (p, d, least, most) in [(a.u, b.u - a.u, -half, half), (a.y, b.y - a.y, low, high)] {
            if abs(d) < 1e-6 {
                if p <= least || p >= most { return false }
            } else {
                let t = [(least - p) / d, (most - p) / d].sorted()
                from = max(from, t[0])
                to = min(to, t[1])
            }
        }
        return from < to
    }

    /// Every 5 m along its four tracks, from 60 m before the platforms to
    /// 60 m after, nothing of the station is in a car's way: as the real
    /// station is laid (its lines some 11 m off the model's places), and at
    /// the narrowest, widest, shortest, longest, closest and deepest it takes.
    func testNoTrainMeetsTheStation() throws {
        var cuts = 0
        for laid in [Laid(), Laid(redSpacing: 11.3, orangeSpacing: 11.3, length: 112), Laid(redSpacing: 14.9, orangeSpacing: 14.9, length: 160),
                     Laid(red: 157, orange: 93, rise: 11), Laid(depth: 9), Laid(depth: 20, rise: 18, aside: 12), Laid(aside: -12), Laid(south: -12), Laid(south: 12),
                     Laid(aside: -8, south: -8), Laid(redSpacing: 11.3, orangeSpacing: 11.3, aside: 8, south: -8)] {
            let (found, stations, _) = placed(try world(laid))
            let placement = try XCTUnwrap(found, "\(laid)")
            var mesh = Map3DMesh()
            placement.addSolid(to: &mesh)
            let solid = triangles(mesh)
            for platform in stations.platforms {
                let result = try struck(solid, along: platform.line, beyond: 60)
                cuts += result.cuts
                XCTAssertEqual(result.hits.count, 0, "\(laid): \(result.hits.prefix(3))")
            }
        }
        print("MINQUAN WEST clearance: \(cuts) cuts clear")
        // The check sees a wall in the way.
        let (found, stations, _) = placed(try world())
        let island = try XCTUnwrap(found).red
        let wall = [island.point(along: -20, across: island.track - 1.5, y: island.middle.y), island.point(along: 20, across: island.track - 1.5, y: island.middle.y),
                    island.point(along: 20, across: island.track - 1.5, y: island.middle.y + 3)]
        let hits = try stations.platforms.map { try struck([wall], along: $0.line, beyond: 0).hits.count }.reduce(0, +)
        XCTAssertGreaterThan(hits, 0)
    }

    // MARK: Drawn once

    /// How many faces that look up cover the point `at` from `low` to
    /// `high` over it.
    private func floors(_ triangles: [[Map3DPoint]], at: Map3DPoint, from low: Float, to high: Float) -> Int {
        triangles.filter { t in
            guard (t[1] - t[0]).cross(t[2] - t[0]).normalized.map({ $0.y > 0.9 }) == true else { return false }
            let y = t[0].y - at.y
            guard y >= low, y <= high else { return false }
            let sides = [(0, 1), (1, 2), (2, 0)].map { (a, b) in (t[b].x - t[a].x) * (at.z - t[a].z) - (t[b].z - t[a].z) * (at.x - t[a].x) }
            return sides.allSatisfy { $0 > 0 } || sides.allSatisfy { $0 < 0 }
        }.count
    }

    func testTheSceneHasItsStoreysOnceAndNoGenericBox() throws {
        let (found, stations, scene) = placed(try world())
        let placement = try XCTUnwrap(found)
        var own = Map3DMesh()
        placement.addSolid(to: &own)
        XCTAssertLessThanOrEqual(own.triangleCount, 9_500)
        XCTAssertLessThanOrEqual(own.bounds?.max.y ?? 99, placement.ground, "nothing of it over the street")
        XCTAssertGreaterThan(own.bounds?.min.y ?? -99, placement.orange.middle.y - 5)

        // Walled along both its lines, outside their tracks.
        let walls = triangles(own)
        for island in [placement.red, placement.orange] {
            for along in stride(from: -island.halfLength, through: island.halfLength, by: 10) {
                for side: Float in [-1, 1] {
                    let from = island.point(along: along, across: side * island.track, y: island.middle.y + 2)
                    let way = island.across * side
                    let hit = walls.contains { t in
                        // Both the wall's plane and its extent, seen square on.
                        guard let normal = (t[1] - t[0]).cross(t[2] - t[0]).normalized, normal.dot(way) < -0.99 else { return false }
                        let out = (t[0] - from).dot(way)
                        guard out > 2, out < 5 else { return false }
                        let p = t.map { (a: ($0 - from).dot(island.way), y: $0.y - from.y) }
                        let sides = [(0, 1), (1, 2), (2, 0)].map { (a, b) in p[a].a * p[b].y - p[b].a * p[a].y }
                        return sides.allSatisfy { $0 >= 0 } || sides.allSatisfy { $0 <= 0 }
                    }
                    XCTAssertTrue(hit, "a wall beside the track, \(along) m along")
                }
            }
        }

        let drawn = scene.chunks.flatMap { triangles($0.mesh) }
        for (island, line) in [(placement.red, "red"), (placement.orange, "orange")] {
            // One platform on each half of the island, at the game's height;
            // off the stairs and columns down its middle, clear of the props.
            for side: Float in [-1, 1] {
                let at = island.point(along: 3.3, across: side * (island.edge - 1.3), y: island.middle.y)
                XCTAssertEqual(floors(drawn, at: at, from: 0.6, to: Builder.platformHeight + 0.005), 1, "\(line): one platform")
            }
        }
        // The generic box's ceiling, a bore's crown over the rails, is not
        // there.
        let under = drawn.map { Array($0.reversed()) }
        for platform in stations.platforms {
            let middle = platform.line[platform.line.count / 2] 
            XCTAssertEqual(floors(under, at: middle, from: Builder.boreCrown - 0.05, to: Builder.boreCrown + 0.05), 0, "no generic roof")
        }
        // Nor is there a hole up to the sky, over the stairs either.
        for island in [placement.red, placement.orange] {
            for along in stride(from: -island.halfLength + 1.3, through: island.halfLength, by: 2.9) {
                let at = island.point(along: along, across: 0.83, y: island.middle.y)
                XCTAssertGreaterThan(floors(under, at: at, from: 3, to: 40), 0, "open to the sky \(along) m along")
            }
        }
        // The crowd, doors and boards still have their platforms.
        XCTAssertEqual(scene.platformGuides[placement.station]?.count, 4)

        // Without the second orange platform the generic boxes are back.
        let generic = placed(try world(Laid(orangePlatforms: 1)))
        XCTAssertNil(generic.placement)
        let at = placement.red.point(along: 3.3, across: placement.red.edge - 1.3, y: placement.red.middle.y)
        XCTAssertGreaterThanOrEqual(floors(generic.scene.chunks.flatMap { triangles($0.mesh) }, at: at, from: 0.6, to: Builder.platformHeight + 0.005), 1)
    }

    /// Through the ground: its storeys in place of the plain slabs, from
    /// the deepest up, in the budget of the see-through view.
    func testTheSeeThroughViewShowsItsStoreys() throws {
        let built = try world(), (found, _, scene) = placed(built)
        let placement = try XCTUnwrap(found)
        var own = Map3DMesh()
        placement.addXRay(to: &own)
        XCTAssertTrue((1_500...3_500).contains(own.triangleCount), "\(own.triangleCount)")
        var tunnels = Map3DMesh()
        Map3DXRay.addTunnels(scene.trackCover, to: &tunnels)
        let xray = Map3DXRay(scene: scene, snapshot: built.railwaySnapshot())
        XCTAssertEqual(xray.mesh.triangleCount, tunnels.triangleCount + own.triangleCount, "no second platforms")
        XCTAssertTrue(own.vertices.allSatisfy { $0.color >> 24 < 255 && $0.color >> 24 > 0 }, "all of it see-through")
        // The deepest floor first, the platforms' edges last, in the lines' colours.
        XCTAssertLessThan(own.vertices[0].y, placement.orange.middle.y)
        let edges = Set(own.vertices.suffix(60).map { $0.color & 0xFF_FFFF })
        XCTAssertTrue(edges.contains(Station.colour(of: "lineR") & 0xFF_FFFF))
        print("MINQUAN WEST triangles: solid \({ var m = Map3DMesh(); placement.addSolid(to: &m); return m.triangleCount }()), see-through \(own.triangleCount)")
    }
}
