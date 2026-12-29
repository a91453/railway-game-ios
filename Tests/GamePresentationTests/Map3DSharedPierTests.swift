import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1417: three or four viaducts side by side that no four-track
/// group names stand on one pier (``Map3DViaducts/sharedPiers(of:)``), as a
/// pair always did, and two road decks side by side on one
/// (``Map3DRoadBridgePiers``). A pier found only the nearest one beside it,
/// so three tracks stood on a pair's pier and a single one next to it, four
/// on two; each road deck stood its own column whatever lay beside it.
final class Map3DSharedPierTests: XCTestCase {
    // MARK: The railway's viaducts

    /// A world 1,024 m square whose ground stands 20 m high, with a track
    /// along each of `lines` (scene z, metres) from x 64 m to 960 m, its
    /// rails' base 32 m over the sea: a viaduct, a pier every 32 m from
    /// x 80 m (``Map3DPierRoadTests``'s).
    private func viaductWorld(lines: [Int64]) throws -> GameWorld {
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        let side = GroundBlock.side
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: [Int16](repeating: 20, count: side * side)))])
        for z in lines {
            let nodes = try [64, 960].map { x in try world.buildTrackNode(at: WorldCoordinate(x: Int64(x) * 64, y: z * 64, z: 32 * 64)) }
            try world.buildTrackEdge(from: nodes[0], to: nodes[1], structure: .automatic)
        }
        return world
    }

    private static let bounds = Map3DBaseMap.Bounds(minX: 0, minZ: 0, maxX: 1_024, maxZ: 1_024)

    private func road(_ points: [(Double, Double)], kind: Map3DBaseMap.RoadKind = .secondary, level: Int = 0) -> Map3DBaseMap.Road {
        Map3DBaseMap.Road(kind: kind, isRamp: false, points: points.map { Map3DBaseMap.Point(x: $0.0, z: $0.1) }, bounds: Self.bounds, bridgeLevel: level)
    }

    /// `roads` laid on `world` as a real map's are, its track over them,
    /// and its viaducts' piers stood.
    private func built(_ world: GameWorld, roads: [Map3DBaseMap.Road] = [], viaducts: Bool = true) -> Map3DScene.Builder {
        let snapshot = world.railwaySnapshot()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        builder.addGround()
        _ = builder.addBaseMap(Map3DBaseMap(roads: roads))
        _ = builder.addTrack(snapshot)
        if viaducts { builder.addViaducts() }
        return builder
    }

    private func meshes(_ builder: Map3DScene.Builder) -> [Map3DMesh] {
        Array(builder.meshes.values) + Array(builder.nearMeshes.values)
    }

    /// The concrete of a pier's sides and top, as its boxes are shaded.
    private static let concrete = Set([0.92, 0.80, 0.70, 0.86, 1].map { Map3DColor.shaded(Map3DPalette.concrete, Float($0)) })

    /// Where across (z) the concrete of `builder`'s scene lies at height
    /// `y` (to `within`) between the ends of `x` along it.
    private func concrete(of builder: Map3DScene.Builder, y: Float, within: Float = 0.01, x: ClosedRange<Float>) -> [Float] {
        var found: [Float] = []
        for mesh in meshes(builder) {
            for vertex in mesh.vertices where Self.concrete.contains(vertex.color) {
                guard abs(vertex.y - y) < within, x.contains(vertex.x) else { continue }
                found.append(vertex.z)
            }
        }
        return found
    }

    /// How far each pier's foot stands from the middle line of `road`,
    /// seen from above, metres: the nearest first.
    private func gaps(of builder: Map3DScene.Builder, to road: Map3DBaseMap.Road) -> [Double] {
        builder.state.elevated.piers.map { pier in
            zip(road.points, road.points.dropFirst()).map { a, b in
                Map3DRoadBridges.nearest(Map3DBaseMap.Point(x: Double(pier.x), z: Double(pier.z)), a, b).distance
            }.min() ?? .infinity
        }.sorted()
    }

    /// Three viaducts 4 m apart that no group names: one pier a span under
    /// the middle one, not a pair's pier and a single one beside it; its
    /// wall as wide as the outer two lie apart and a pair's wall more.
    func testThreeViaductsSideBySideStandOnOnePier() throws {
        let builder = built(try viaductWorld(lines: [508, 512, 516]))
        let piers = builder.state.elevated.piers
        XCTAssertEqual(piers.count, 28, "one pier a span, as one track has")
        for (pier, x) in zip(piers, stride(from: Float(80), through: 944, by: 32)) {
            XCTAssertEqual(pier.x, x, accuracy: 0.01)
            XCTAssertEqual(pier.z, 512, accuracy: 0.01, "under the middle of the outer two")
            XCTAssertEqual(pier.y, 20, accuracy: 0.01)
        }
        XCTAssertTrue(builder.state.elevated.portals.isEmpty)
        // The wall at x 176 m, on the ground: 2.2 m and the 8 m between
        // the outer tracks.
        let foot = concrete(of: builder, y: 20, x: 175...177)
        XCTAssertEqual(try XCTUnwrap(foot.min()), 512 - 5.1, accuracy: 0.02)
        XCTAssertEqual(try XCTUnwrap(foot.max()), 512 + 5.1, accuracy: 0.02)
    }

    /// Four viaducts 4 m apart that no group names: one pier a span, not
    /// two side by side; its wall 14.2 m across under a cap 17 m across.
    func testFourViaductsSideBySideStandOnOnePier() throws {
        let builder = built(try viaductWorld(lines: [506, 510, 514, 518]))
        let piers = builder.state.elevated.piers
        XCTAssertEqual(piers.count, 28, "one pier a span, as one track has")
        for (pier, x) in zip(piers, stride(from: Float(80), through: 944, by: 32)) {
            XCTAssertEqual(pier.x, x, accuracy: 0.01)
            XCTAssertEqual(pier.z, 512, accuracy: 0.01, "under the middle of the outer two")
        }
        let foot = concrete(of: builder, y: 20, x: 175...177)
        XCTAssertEqual(try XCTUnwrap(foot.min()), 512 - 7.1, accuracy: 0.02)
        XCTAssertEqual(try XCTUnwrap(foot.max()), 512 + 7.1, accuracy: 0.02)
        // The cap's foot, 1.2 m under the girders' bottom.
        let girderBottom = 32 + Map3DScene.railLift - Map3DScene.Builder.bedDrop - Map3DViaduct.railwayLook.girderDepth
        let cap = concrete(of: builder, y: girderBottom - Map3DViaduct.railwayLook.capDepth, x: 175...177)
        XCTAssertEqual(try XCTUnwrap(cap.min()), 512 - 8.5, accuracy: 0.02)
        XCTAssertEqual(try XCTUnwrap(cap.max()), 512 + 8.5, accuracy: 0.02)
    }

    /// A pair stands as it did (decision 407), and so does a track alone:
    /// tracks further apart than a pair's reach each keep their own pier,
    /// and four too far apart for one pier are two pairs.
    func testAPairATrackAloneAndTracksTooFarApartStandAsTheyDid() throws {
        let pair = built(try viaductWorld(lines: [510, 514])).state.elevated.piers
        XCTAssertEqual(pair.count, 28)
        XCTAssertTrue(pair.allSatisfy { abs($0.z - 512) < 0.01 })
        let apart = built(try viaductWorld(lines: [508, 516])).state.elevated.piers
        XCTAssertEqual(apart.count, 56, "8 m apart: each its own")
        XCTAssertEqual(apart.filter { abs($0.z - 508) < 0.01 }.count, 28)
        XCTAssertEqual(apart.filter { abs($0.z - 516) < 0.01 }.count, 28)
        // Four 6 m apart, 18 m from the first to the last: past one
        // pier's 15 m, so a pair's pier under each two.
        let wide = built(try viaductWorld(lines: [503, 509, 515, 521])).state.elevated.piers
        XCTAssertEqual(wide.count, 56)
        XCTAssertEqual(wide.filter { abs($0.z - 506) < 0.01 }.count, 28)
        XCTAssertEqual(wide.filter { abs($0.z - 518) < 0.01 }.count, 28)
    }

    /// Decision 1052 on the shared pier: where a road crosses under four
    /// viaducts, their one pier is moved along the line off the
    /// carriageway, as one, and registered once.
    func testASharedPierInACrossingRoadIsMovedOffItAsOne() throws {
        let crossing = road([(496, 300), (496, 724)])
        let builder = built(try viaductWorld(lines: [506, 510, 514, 518]), roads: [crossing])
        let piers = builder.state.elevated.piers
        XCTAssertEqual(piers.count, 28, "none lost, none added")
        XCTAssertTrue(piers.allSatisfy { abs($0.z - 512) < 0.01 }, "still under the middle")
        // The secondary road's 4 m either side, and the wall's 0.8.
        let nearest = try XCTUnwrap(gaps(of: builder, to: crossing).first)
        XCTAssertGreaterThanOrEqual(nearest, 4 + 0.8 + Map3DPierRoads.clear - 0.001)
        XCTAssertLessThanOrEqual(nearest, 6, "the nearest clear place, not further")
        XCTAssertEqual(piers.filter { abs($0.x - 496) > 8 }.count, 27)
        XCTAssertEqual(builder.state.crossings.count(.pierOnRoad), 1)
        XCTAssertTrue(builder.state.elevated.portals.isEmpty)
    }

    /// Decision 1052 on the shared pier: over a lane running along under
    /// four viaducts their wall, 14.2 m across, has no room beside it, so
    /// each pier is a portal, a leg each side of the lane, whose beam
    /// reaches out to the outermost girders.
    func testASharedPierOverALaneUnderItsTracksIsAPortalUnderEveryGirder() throws {
        let lane = road([(290, 512), (710, 512)], kind: .service)
        let builder = built(try viaductWorld(lines: [506, 510, 514, 518]), roads: [lane])
        XCTAssertEqual(builder.state.elevated.portals.count, 13)
        for portal in builder.state.elevated.portals {
            XCTAssertEqual(portal.left.x, portal.right.x, accuracy: 0.01)
            for foot in [portal.left, portal.right] {
                XCTAssertGreaterThanOrEqual(abs(foot.z - 512), 1.75 + Map3DPierRoads.leg + Float(Map3DPierRoads.clear) - 0.001, "off the lane")
                XCTAssertLessThanOrEqual(abs(foot.z - 512), 3.5)
            }
            XCTAssertLessThan(min(portal.left.z, portal.right.z), 512)
            XCTAssertGreaterThan(max(portal.left.z, portal.right.z), 512)
        }
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(gaps(of: builder, to: lane).first), 1.75 + Double(Map3DPierRoads.leg) + Map3DPierRoads.clear - 0.001)
        XCTAssertEqual(builder.state.elevated.piers.count, 15 + 2 * 13)
        XCTAssertEqual(builder.state.crossings.count(.pierOnRoad), 13)
        // The beam's foot, just under the girders' bottom: out to the
        // outer girders' far edges, 6 m and half a girder from the middle.
        let girderBottom = 32 + Map3DScene.railLift - Map3DScene.Builder.bedDrop - Map3DViaduct.railwayLook.girderDepth
        let beam = concrete(of: builder, y: girderBottom - Map3DPierRoads.beamDrop, within: 0.004, x: 300...700)
        XCTAssertEqual(try XCTUnwrap(beam.min()), 512 - 7.4, accuracy: 0.02)
        XCTAssertEqual(try XCTUnwrap(beam.max()), 512 + 7.4, accuracy: 0.02)
    }

    /// Decision 1035 on the shared pier: the spans for shops under four of
    /// the player's viaducts are those between their shared piers, one row
    /// under the middle (two rows through each other before), as wide as
    /// the four decks.
    func testTheShopsSpansAreThoseBetweenTheSharedPiers() throws {
        let builder = built(try viaductWorld(lines: [506, 510, 514, 518]))
        let spans = builder.state.elevated.shopSpans
        XCTAssertEqual(spans.count, 27, "one between each two of the 28 piers")
        XCTAssertEqual(Set(spans.map { Int($0.middle.x.rounded()) }).count, spans.count, "one row")
        for span in spans {
            XCTAssertEqual(span.middle.z, 512, accuracy: 0.01)
            XCTAssertEqual(span.clear, 32 - 1.6 - 0.3, accuracy: 0.01)
            XCTAssertEqual(span.wide, Map3DViaduct.railwayLook.deckWidth + 12, accuracy: 0.01)
        }
        // A pair's as they were.
        let pair = built(try viaductWorld(lines: [510, 514])).state.elevated.shopSpans
        XCTAssertEqual(pair.count, 27)
        XCTAssertTrue(pair.allSatisfy { abs($0.wide - (Map3DViaduct.railwayLook.deckWidth + 4)) < 0.01 && abs($0.middle.z - 512) < 0.01 })
    }

    /// `count` tracks of `system` 400 m east, 12 m over the ground, each
    /// `apart` millionths of a degree (about 0.11 m each) south of the
    /// last, laid round Taipei and their viaducts drawn
    /// (``Map3DViaductTests``'s); the scene z of the first and the last.
    private func realTracks(_ system: String, count: Int, apart: Int) throws -> (builder: Map3DScene.Builder, first: Float, last: Float) {
        let latitude = 25.0478, longitude = 121.5170
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let origin = frame.worldPosition(latitude: latitude, longitude: longitude)
        var builder = Map3DScene.Builder(originX: origin.x, originY: origin.y,
                                         region: WorldRegion(minX: origin.x - 2_000 * metre, minY: origin.y - 2_000 * metre,
                                                             maxX: origin.x + 2_000 * metre, maxY: origin.y + 2_000 * metre),
                                         world: world)
        let lon = Int(longitude * 1e6) - 2_000, lat = Int(latitude * 1e6)
        let ways = (0..<count).map { #"{"system":0,"kind":"b","points":[\#(lon),\#(lat - $0 * apart),120,4000,0,0]}"# }
        let json = #"{"systems":["\#(system)"],"ways":[\#(ways.joined(separator: ","))]}"#
        _ = builder.realTracks(try RealRailTracks(data: Data(json.utf8)), systems: [system], frame: frame, clearOf: Map3DRealTrains.PlayerTrack([]))
        builder.addViaducts()
        func z(_ track: Int) -> Float {
            let at = frame.worldPosition(latitude: latitude - Double(track * apart) / 1e6, longitude: longitude)
            return builder.point(x: at.x, y: at.y, height: 0).z
        }
        return (builder, z(0), z(count - 1))
    }

    /// The High Speed Rail's and a metro's three and four tracks on one
    /// pier a span too, under the middle of the outer two: as many piers
    /// as one track has.
    func testTheHighSpeedRailsAndAMetrosThreeAndFourTracksStandOnOnePier() throws {
        for (system, apart) in [("thsr_sched", 41), ("mrt", 34), ("tra_sched", 36)] {
            let alone = try realTracks(system, count: 1, apart: apart).builder.state.elevated.piers
            XCTAssertGreaterThanOrEqual(alone.count, 8, system)
            for count in [2, 3, 4] {
                let (builder, first, last) = try realTracks(system, count: count, apart: apart)
                let piers = builder.state.elevated.piers
                XCTAssertEqual(piers.count, alone.count, "\(count) tracks of \(system): one pier a span")
                for pier in piers { XCTAssertEqual(pier.z, (first + last) / 2, accuracy: 0.3, "\(count) tracks of \(system): under their middle") }
                XCTAssertEqual(piers.map(\.x).sorted().map { ($0 * 10).rounded() }, alone.map(\.x).sorted().map { ($0 * 10).rounded() },
                               "\(count) tracks of \(system): where one track's stand along the line")
            }
        }
    }

    /// A column and a round column widen under three or four tracks by
    /// what the outer two lie apart past a pair's furthest, and not at
    /// all under a pair; a wall as it always did.
    func testAPiersFootUnderTracksApart() {
        XCTAssertEqual(Map3DViaduct.Pier.widening(spread: 0, tracks: 1), 0)
        XCTAssertEqual(Map3DViaduct.Pier.widening(spread: Map3DViaduct.neighbourReach, tracks: 3), 0)
        XCTAssertEqual(Map3DViaduct.Pier.widening(spread: 13.5, tracks: 4), 6.5, accuracy: 0.001)
        XCTAssertEqual(Map3DViaduct.Pier.widening(spread: 7.5, tracks: 2), 0, "a pair never, whatever it measures")
        for spread: Float in [0, 3.7, 4.5, 7, 7.5] {
            let column = Map3DViaduct.highSpeedLook.pier.foot(spread: spread), round = Map3DViaduct.metroLook.pier.foot(spread: spread)
            XCTAssertEqual(column.along, 1.5)
            XCTAssertEqual(column.across, 2.2, "a pair's column as it was")
            XCTAssertEqual(round.along, 0.9)
            XCTAssertEqual(round.across, 0.9, "a pair's round column as it was")
            XCTAssertEqual(Map3DViaduct.railwayLook.pier.foot(spread: spread).across, (2.2 + spread) / 2)
            XCTAssertEqual(Map3DViaduct.railwayLook.pier.foot(spread: spread, tracks: 4).across, (2.2 + spread) / 2, "a wall as it widens under a pair")
        }
        XCTAssertEqual(Map3DViaduct.highSpeedLook.pier.foot(spread: 13.5, tracks: 4).across, (4.4 + 6.5) / 2, accuracy: 0.001)
        XCTAssertEqual(Map3DViaduct.metroLook.pier.foot(spread: 11.1, tracks: 4).across, 0.9 + 4.1 / 2, accuracy: 0.001)
        XCTAssertEqual(Map3DViaduct.metroLook.pier.foot(spread: 7, tracks: 3).across, 0.9, "three within a pair's reach: a pair's")
        XCTAssertEqual(Map3DViaduct.railwayLook.pier.foot(spread: 12, tracks: 4).across, 7.1, accuracy: 0.001)
        // The roads are found as far as the widest foot reaches.
        let widest = Map3DViaduct.railwayLook.pier.foot(spread: Map3DViaducts.sharedPierSpread, tracks: Map3DViaducts.sharedPierTracks).across
        XCTAssertGreaterThanOrEqual(Map3DPierRoads.pad, Double(widest) + Map3DPierRoads.clear)
    }

    // MARK: The grouping

    /// A request of `viaduct` at (`x`, `z`), its line running at `heading`
    /// radians from east.
    private func request(_ x: Float, _ z: Float, heading: Float = 0, viaduct: Map3DViaduct = .railway, kind: TrackSectionKind = .viaduct,
                         piece: Int = 0) -> Map3DViaducts.Pier {
        Map3DViaducts.Pier(top: Map3DPoint(x, 30, z), foot: 20, forward: Map3DPoint(cosf(heading) * 8, 0, sinf(heading) * 8), kind: kind,
                           viaduct: viaduct, piece: piece)
    }

    /// As few piers as will do, at most four tracks and 15 m each, shared
    /// out as evenly as may be.
    func testTheTracksOfACrossSectionSharedOutOverPiers() {
        func groups(_ laterals: [Float]) -> [[Int]] { Map3DViaducts.sharedPierGroups(laterals).map { Array($0) } }
        XCTAssertEqual(groups([]), [])
        XCTAssertEqual(groups([0]), [[0]])
        XCTAssertEqual(groups([0, 4]), [[0, 1]])
        XCTAssertEqual(groups([0, 7]), [[0, 1]])
        XCTAssertEqual(groups([0, 4, 8]), [[0, 1, 2]])
        XCTAssertEqual(groups([0, 4, 8, 12]), [[0, 1, 2, 3]])
        XCTAssertEqual(groups([0, 4.5, 9, 13.5]), [[0, 1, 2, 3]], "the High Speed Rail's four")
        XCTAssertEqual(groups([0, 5, 10, 15]), [[0, 1, 2, 3]], "15 m: the widest")
        XCTAssertEqual(groups([0, 5.5, 11, 16.5]), [[0, 1], [2, 3]], "wider: two pairs")
        XCTAssertEqual(groups([0, 7, 14]), [[0, 1, 2]])
        XCTAssertEqual(groups([0, 4, 8, 12, 16]), [[0, 1, 2], [3, 4]])
        XCTAssertEqual(groups([0, 4, 8, 12, 16, 20]), [[0, 1, 2], [3, 4, 5]])
        XCTAssertEqual(groups([0, 4, 8, 12, 16, 20, 24]), [[0, 1, 2, 3], [4, 5, 6]])
        XCTAssertEqual(groups([0, 4, 8, 12, 16, 20, 24, 28]), [[0, 1, 2, 3], [4, 5, 6, 7]])
        XCTAssertEqual(groups([0, 7, 14, 21]), [[0, 1], [2, 3]], "none wider than 15 m")
        XCTAssertEqual(groups([0, 7, 14, 21, 28]), [[0, 1, 2], [3, 4]])
        for laterals in [[Float](), [0], [0, 4, 8], [0, 6, 12, 18, 24, 30, 36, 42, 48]] {
            let ranges = Map3DViaducts.sharedPierGroups(laterals)
            XCTAssertEqual(ranges.flatMap { Array($0) }, Array(laterals.indices), "every track once, in order")
            for range in ranges {
                XCTAssertLessThanOrEqual(range.count, Map3DViaducts.sharedPierTracks)
                XCTAssertLessThanOrEqual(laterals[range.upperBound - 1] - laterals[range.lowerBound], Map3DViaducts.sharedPierSpread)
            }
        }
    }

    /// What joins a cross-section and what does not: another kind of
    /// viaduct, a bridge beside a viaduct, a line at an angle, a track
    /// past the reach, one more than half a span along, and a second
    /// request of a track already in.
    func testWhatStandsOnOnePierAndWhatDoesNot() {
        func piers(_ requests: [Map3DViaducts.Pier]) -> [[Int]] { Map3DViaducts.sharedPiers(of: requests) }
        // Three and four in one cross-section, whichever comes first.
        XCTAssertEqual(piers([request(0, 0), request(0, 4), request(0, 8)]), [[0, 1, 2]])
        XCTAssertEqual(piers([request(0, 4), request(0, 0), request(0, 8)]), [[0, 1, 2]], "asked of the middle one")
        XCTAssertEqual(piers([request(0, 0), request(0, 4), request(0, 8), request(0, 12)]), [[0, 1, 2, 3]])
        XCTAssertEqual(piers([request(0, 12), request(0, 4), request(0, 0), request(0, 8)]), [[0, 1, 2, 3]])
        // Running the other way is the same way.
        XCTAssertEqual(piers([request(0, 0), request(0, 4, heading: .pi), request(0, 8), request(0, 12, heading: .pi)]), [[0, 1, 2, 3]])
        // Staggered along within half a span of each other.
        XCTAssertEqual(piers([request(0, 0), request(6, 4), request(-6, 8)]), [[0, 1, 2]])
        // Another kind of viaduct, or a bridge beside a viaduct: its own.
        XCTAssertEqual(piers([request(0, 0), request(0, 4), request(0, 8, viaduct: .metro)]), [[0, 1], [2]])
        XCTAssertEqual(piers([request(0, 0), request(0, 4, viaduct: .highSpeed), request(0, 8)]), [[0], [1], [2]], "8 m past a pair's reach")
        XCTAssertEqual(piers([request(0, 0), request(0, 4), request(0, 8, kind: .bridge)]), [[0, 1], [2]])
        // At an angle (30°: a cosine of 0.87).
        XCTAssertEqual(piers([request(0, 0), request(0, 4), request(0, 8, heading: .pi / 6)]), [[0, 1], [2]])
        XCTAssertEqual(piers([request(0, 0), request(0, 4), request(0, 8, heading: .pi / 9)]), [[0, 1, 2]], "20°: a cosine of 0.94")
        // Past the reach from the nearest of them: its own.
        XCTAssertEqual(piers([request(0, 0), request(0, 4), request(0, 11.5)]), [[0, 1], [2]])
        XCTAssertEqual(piers([request(0, 0), request(0, 4), request(0, 11)]), [[0, 1, 2]], "7 m from the nearest")
        // More than half a span (16 m) along from one of them: the next
        // cross-section's.
        XCTAssertEqual(piers([request(0, 0), request(10, 4), request(-10, 8)]), [[0, 1], [2]], "20 m along from the second")
        XCTAssertEqual(piers([request(0, 0), request(0, 4), request(20, 8)]), [[0, 1], [2]])
        // A track's next request is not another track: the nearest along
        // of each track, once.
        XCTAssertEqual(piers([request(0, 0), request(16, 4), request(-16, 4), request(0, 8)]), [[0, 1, 3], [2]])
        // Nearer than 1.5 m is the same track (or a turnout's branch).
        XCTAssertEqual(piers([request(0, 0), request(0, 1), request(0, 4)]), [[0, 2], [1]])
        // More than eight tracks across: the rest from the next request.
        let yard = (0..<10).map { request(0, Float($0) * 4) }
        XCTAssertEqual(piers(yard), [[0, 1, 2, 3], [4, 5, 6, 7], [8, 9]])
    }

    /// Decision 1447 (REVIEW-L54 P2-4): tracks on one level share a pier,
    /// a slight difference and a grade's rise along included; a track a
    /// level above or below (a flyover's ramp beside the line) stands on
    /// its own, its girders not left over a cap at the lower one's.
    func testOnlyTracksOnOneLevelStandOnOnePier() {
        func piers(_ requests: [Map3DViaducts.Pier]) -> [[Int]] { Map3DViaducts.sharedPiers(of: requests) }
        /// A railway's request at (`x`, `y`, `z`), its line running east
        /// up `grade`.
        func at(_ x: Float, _ y: Float, _ z: Float, grade: Float = 0) -> Map3DViaducts.Pier {
            Map3DViaducts.Pier(top: Map3DPoint(x, y, z), foot: 20, forward: Map3DPoint(8, 8 * grade, 0), kind: .viaduct, viaduct: .railway)
        }
        // One level: a pair, and a pair 0.3 m apart in height.
        XCTAssertEqual(piers([at(0, 30, 0), at(0, 30, 4)]), [[0, 1]])
        XCTAssertEqual(piers([at(0, 30, 0), at(0, 30.3, 4)]), [[0, 1]])
        XCTAssertEqual(piers([at(0, 30, 0), at(0, 30, 4), at(0, 30.3, 8), at(0, 29.8, 12)]), [[0, 1, 2, 3]])
        // On a 4% grade, 15 m along: 0.6 m higher, and level with it.
        XCTAssertEqual(piers([at(0, 30, 0, grade: 0.04), at(15, 30.6, 4, grade: 0.04)]), [[0, 1]])
        XCTAssertEqual(piers([at(15, 30.6, 4, grade: 0.04), at(0, 30, 0, grade: 0.04)]), [[0, 1]], "asked of the higher one")
        XCTAssertEqual(piers([at(0, 30, 0, grade: 0.04), at(15, 30, 4, grade: 0.04)]), [[0], [1]], "0.6 m under the grade")
        // Two levels: a pair beside a track 7 m above, and a ramp 1 m up.
        XCTAssertEqual(piers([at(0, 30, 0), at(0, 37, 4)]), [[0], [1]])
        XCTAssertEqual(piers([at(0, 37, 0), at(0, 30, 4)]), [[0], [1]])
        XCTAssertEqual(piers([at(0, 30, 0), at(0, 30, 4), at(0, 37, 8)]), [[0, 1], [2]])
        XCTAssertEqual(piers([at(0, 37, 8), at(0, 30, 0), at(0, 30, 4)]), [[0], [1, 2]])
        XCTAssertEqual(piers([at(0, 30, 0), at(0, 31, 4)]), [[0], [1]])
        // A track on another level between two on one: they stand apart,
        // too far across (8 m) to share without it.
        XCTAssertEqual(piers([at(0, 30, 0), at(0, 37, 4), at(0, 30, 8)]), [[0], [1], [2]])
    }

    /// A pier under one track or a pair stands exactly where decision 407
    /// stood it, and under three or four under the middle of the outer
    /// two at the lowest girder.
    func testWhereOnePierStandsUnderItsTracks() {
        let across = Map3DPoint(0, 0, 1)
        var a = request(3.25, 0.7), b = request(9.5, 4.9), c = request(1, 9.3)
        a = Map3DViaducts.Pier(top: Map3DPoint(a.top.x, 31.5, a.top.z), foot: 19.25, forward: a.forward, kind: a.kind, viaduct: a.viaduct)
        b = Map3DViaducts.Pier(top: Map3DPoint(b.top.x, 30.75, b.top.z), foot: 21.5, forward: b.forward, kind: b.kind, viaduct: b.viaduct)
        c = Map3DViaducts.Pier(top: Map3DPoint(c.top.x, 32, c.top.z), foot: 20.5, forward: c.forward, kind: c.kind, viaduct: c.viaduct)
        let alone = Map3DViaducts.place(under: [a], across: across)
        XCTAssertEqual(alone.top, a.top)
        XCTAssertEqual(alone.foot, a.foot)
        XCTAssertEqual(alone.spread, 0)
        // Decision 407's own sums, to the bit, from either of the pair.
        for (first, second) in [(a, b), (b, a)] {
            let pair = Map3DViaducts.place(under: [first, second], across: across)
            let offset = second.top - first.top
            XCTAssertEqual(pair.top, Map3DPoint((first.top.x + second.top.x) / 2, min(first.top.y, second.top.y), (first.top.z + second.top.z) / 2))
            XCTAssertEqual(pair.foot, (first.foot + second.foot) / 2)
            XCTAssertEqual(pair.spread, abs(offset.x * across.x + offset.z * across.z))
        }
        let three = Map3DViaducts.place(under: [b, c, a], across: across)
        XCTAssertEqual(three.top, Map3DPoint((a.top.x + c.top.x) / 2, 30.75, (a.top.z + c.top.z) / 2))
        XCTAssertEqual(three.foot, (a.foot + c.foot) / 2)
        XCTAssertEqual(three.spread, c.top.z - a.top.z, accuracy: 0.0001)
    }

    /// Decision 407's pairing, as it was written before decision 1417: the
    /// nearest along of the requests beside each (1.5 to 7 m across, half
    /// a span along, the same kind, the same way).
    private func pairsOfDecision407(_ requests: [Map3DViaducts.Pier]) -> [[Int]] {
        var cells: [Map3DScene.ChunkKey: [Int]] = [:]
        for (index, request) in requests.enumerated() { cells[Map3DViaducts.cell(request.top), default: []].append(index) }
        var used = [Bool](repeating: false, count: requests.count)
        var piers: [[Int]] = []
        for (index, request) in requests.enumerated() where !used[index] {
            used[index] = true
            let look = request.viaduct.look(over: request.kind)
            guard let forward = Map3DPoint(request.forward.x, 0, request.forward.z).normalized else {
                piers.append([index])
                continue
            }
            let across = Map3DPoint(-forward.z, 0, forward.x)
            var pair: (index: Int, ahead: Float)?
            let home = Map3DViaducts.cell(request.top)
            // Decision 2392: search enough 12 m cells to cover the full half-span + neighbourReach.
            let cellRadius = max(2, Int((hypot(look.span / 2, Map3DViaduct.neighbourReach) / 12).rounded(.up)))
            for dc in -cellRadius...cellRadius {
                for dr in -cellRadius...cellRadius {
                    for other in cells[Map3DScene.ChunkKey(column: home.column + dc, row: home.row + dr)] ?? [] where !used[other] {
                        let candidate = requests[other]
                        guard candidate.viaduct == request.viaduct, candidate.kind == request.kind,
                              let way = Map3DPoint(candidate.forward.x, 0, candidate.forward.z).normalized,
                              abs(way.x * forward.x + way.z * forward.z) >= 0.9 else { continue }
                        let offset = candidate.top - request.top
                        let lateral = abs(offset.x * across.x + offset.z * across.z), ahead = abs(offset.x * forward.x + offset.z * forward.z)
                        guard lateral >= 1.5, lateral <= Map3DViaduct.neighbourReach, ahead <= look.span / 2,
                              ahead < (pair?.ahead ?? .infinity) else { continue }
                        pair = (other, ahead)
                    }
                }
            }
            if let pair { used[pair.index] = true }
            piers.append([index] + (pair.map { [$0.index] } ?? []))
        }
        return piers
    }

    /// Where no more than two tracks run side by side, the piers are
    /// decision 407's, request for request: 240 places, each a track alone
    /// or two tracks at any spacing from 1 m to 9 m, any stagger along,
    /// either direction, straight beside each other or drawing apart by up
    /// to 8°, of each kind of viaduct.
    func testTracksAloneAndPairsStandAsDecision407StoodThem() {
        var state: UInt64 = 0x1417_2026_1213
        func next() -> Float {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Float(state >> 40) / Float(1 << 24)
        }
        var requests: [Map3DViaducts.Pier] = []
        var piece = 0
        for place in 0..<240 {
            let viaduct: Map3DViaduct = [.railway, .highSpeed, .metro][place % 3]
            let kind: TrackSectionKind = place % 7 == 0 ? .bridge : .viaduct
            let span = viaduct.look(over: kind).span
            let centre = Map3DPoint(Float(place % 16) * 2_000 + next() * 12, 30, Float(place / 16) * 2_000 + next() * 12)
            let heading = next() * 2 * .pi
            let tracks = place % 5 == 0 ? 1 : 2
            let spacing: Float = 1 + next() * 8, stagger: Float = next() * span
            // Every fourth place the second track draws away, by up to 8°.
            let turn: Float = (next() - 0.5) * 16 * Float.pi / 180
            let opens: Float = place % 4 == 0 ? turn : 0
            for track in 0..<tracks {
                let way = heading + (track == 1 ? opens : 0)
                let forward = Map3DPoint(cosf(way), 0, sinf(way)), side = Map3DPoint(-sinf(heading), 0, cosf(heading))
                let start = centre + side * (Float(track) * spacing) + forward * (track == 1 ? stagger : 0)
                let reversed = track == 1 && place % 2 == 0
                for step in 0..<10 {
                    let top = start + forward * (span / 2 + Float(step) * span)
                    requests.append(Map3DViaducts.Pier(top: top, foot: 20, forward: forward * (reversed ? -12 : 12), kind: kind, viaduct: viaduct,
                                                       piece: piece))
                }
                piece += 1
            }
        }
        let piers = Map3DViaducts.sharedPiers(of: requests), before = pairsOfDecision407(requests)
        XCTAssertEqual(piers, before)
        XCTAssertEqual(piers.flatMap { $0 }.sorted(), Array(requests.indices), "every request once")
        XCTAssertGreaterThan(piers.filter { $0.count == 2 }.count, 600, "pairs among them")
        XCTAssertGreaterThan(piers.filter { $0.count == 1 }.count, 600, "and tracks alone")
        XCTAssertFalse(piers.contains { $0.count > 2 })
    }

    // MARK: A four-track group (decision 1346)

    /// Four elevated Cape-gauge tracks of decision 1334's through section
    /// from x 100 m to 420 m round y 200 m, 12 m up, named as one
    /// four-track group (``QuadTrackPhase2BD2RenderTests``'s), and with
    /// `beside` three more that no group names, 4 m apart round y 304 m.
    private func quadWorld(beside: Bool) throws -> (world: GameWorld, group: Map3DQuadTrackGroup) {
        let unit = Int64(WorldCoordinate.unitsPerMetre), metre = Double(WorldCoordinate.unitsPerMetre)
        var world = try GameWorld(bounds: WorldBounds(width: 1_600 * unit, height: 400 * unit),
                                  economy: GameEconomy(balance: 1_000_000_000_000, costs: ConstructionCosts(track: 0, station: 0, train: 0)),
                                  clock: GameClock(speed: .paused))
        let order = QuadTrackOrder.directional(.outer)
        var slots: [Map3DQuadTrackGroup.TrackSlot] = []
        for (slot, offset) in zip(order.slots, Map3DTrackLayout.quad(.through).centres) {
            let y = Int64((200 + offset) * metre)
            let from = try world.buildTrackNode(at: WorldCoordinate(x: 100 * unit, y: y, z: 12 * unit))
            let to = try world.buildTrackNode(at: WorldCoordinate(x: 420 * unit, y: y, z: 12 * unit))
            slots.append(Map3DQuadTrackGroup.TrackSlot(track: slot, edges: [try world.buildTrackEdge(from: from, to: to, structure: .elevated, gauge: .cape)]))
        }
        if beside {
            for y: Int64 in [300, 304, 308] {
                let from = try world.buildTrackNode(at: WorldCoordinate(x: 100 * unit, y: y * unit, z: 12 * unit))
                let to = try world.buildTrackNode(at: WorldCoordinate(x: 420 * unit, y: y * unit, z: 12 * unit))
                try world.buildTrackEdge(from: from, to: to, structure: .elevated, gauge: .cape)
            }
        }
        return (world, Map3DQuadTrackGroup(id: "test-quad-1417", order: order, section: .through, gauge: .cape, viaduct: .railway, barrier: .parapet,
                                           tracks: slots))
    }

    /// A four-track group's spans never come to the piers of decision
    /// 1417: it stands on decision 1346's own, the same feet whether the
    /// other viaducts are drawn with it or not, and the same again with
    /// three tracks no group names beside it, which stand on one pier.
    func testAFourTrackGroupStandsOnItsOwnPiersAsItDid() throws {
        func drawn(beside: Bool, standard: Bool) throws -> Map3DScene.Builder {
            let (world, group) = try quadWorld(beside: beside)
            let snapshot = world.railwaySnapshot()
            var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
            Map3DQuadTrackGroups.$injected.withValue([group]) {
                _ = builder.addTrack(snapshot)
                if !beside {
                    XCTAssertTrue(builder.state.elevated.viaducts.isEmpty, "none of the group's spans is asked of decision 1417's piers")
                }
                XCTAssertFalse(builder.state.quadTrack.pending.isEmpty, "they wait for decision 1346's own")
                if standard { builder.addViaducts() } else { builder.addQuadViaducts() }
            }
            return builder
        }
        let whole = try drawn(beside: false, standard: true), own = try drawn(beside: false, standard: false)
        let run = try XCTUnwrap(whole.state.quadTrack.builtRuns.first)
        XCTAssertEqual(whole.state.quadTrack.builtRuns.count, 1)
        XCTAssertGreaterThanOrEqual(run.pierRowCount, 4)
        XCTAssertEqual(run.pierLegCount, run.pierRowCount * 2, "decision 1346's two legs a row")
        XCTAssertEqual(whole.state.elevated.piers.count, run.pierLegCount)
        XCTAssertEqual(whole.state.elevated.piers, own.state.elevated.piers)
        XCTAssertEqual(whole.meshes.mapValues(\.vertices), own.meshes.mapValues(\.vertices))
        XCTAssertEqual(whole.nearMeshes.mapValues(\.vertices), own.nearMeshes.mapValues(\.vertices))
        // With three tracks no group names beside it: theirs first, one
        // pier a span under the middle one, then the group's as they were.
        let mixed = try drawn(beside: true, standard: true)
        let shared = mixed.state.elevated.piers.filter { abs($0.z - 304) < 0.01 }
        XCTAssertEqual(shared.count, 10, "one a span of 32 m along 320 m")
        XCTAssertEqual(mixed.state.elevated.piers.count, shared.count + run.pierLegCount)
        XCTAssertEqual(Array(mixed.state.elevated.piers.suffix(run.pierLegCount)), own.state.elevated.piers)
        XCTAssertEqual(mixed.state.quadTrack.builtRuns, whole.state.quadTrack.builtRuns)
    }

    // MARK: Road bridges

    /// A request under a deck `width` wide at (`x`, `z`), its top
    /// `deckTop` over the sea, running at `heading` radians from east.
    private func deck(_ x: Float, _ z: Float, heading: Float = 0, deckTop: Float = 29, width: Float = 14) -> Map3DRoadBridgePiers.Request {
        Map3DRoadBridgePiers.Request(foot: Map3DPoint(x, 20, z), deckTop: deckTop, forward: Map3DPoint(cosf(heading) * 4, 0, sinf(heading) * 4),
                                     width: width, anchor: Map3DPoint(x, 0, z))
    }

    private func standing(_ decks: [Map3DRoadBridgePiers.Request], ground: Float? = 20) -> [Map3DRoadBridgePiers.Standing] {
        var piers = Map3DRoadBridgePiers()
        for deck in decks { piers.ask(deck) }
        return piers.standing(look: .roadBridge) { _, _ in ground }
    }

    /// Two decks' piers within 7 m across, half a span along, running the
    /// same way (either direction) at one height are one: a column as
    /// much wider as they stood apart, under the middle of one cap as far
    /// as both reached.
    func testTwoDecksSideBySideStandOnOnePier() throws {
        let look = Map3DElevatedLook.roadBridge
        let one = standing([deck(100, 600), deck(104, 606, heading: .pi)])
        XCTAssertEqual(one.count, 1)
        let pier = try XCTUnwrap(one.first)
        XCTAssertEqual(pier.requests, [0, 1])
        XCTAssertEqual(pier.foot.x, 102, accuracy: 0.001)
        XCTAssertEqual(pier.foot.z, 603, accuracy: 0.001)
        XCTAssertEqual(pier.foot.y, 20)
        XCTAssertEqual(pier.column, look.column + 6, accuracy: 0.001)
        XCTAssertEqual(pier.cap, 6 + 14 * look.capShare, accuracy: 0.001)
        XCTAssertEqual(pier.deckTop, 29)
        XCTAssertEqual(pier.lowTop, 29)
        // As far as 7 m, from 1.5 m.
        XCTAssertEqual(standing([deck(100, 600), deck(100, 607)]).count, 1)
        XCTAssertEqual(standing([deck(100, 600), deck(100, 601.5)]).count, 1)
        // Decks of two widths: the cap as far as both caps reached, the
        // column under its middle.
        let uneven = try XCTUnwrap(standing([deck(100, 600, width: 14), deck(100, 605, width: 5)]).first)
        let low = Float(600) - 14 * look.capShare / 2, high = max(Float(600) + 14 * look.capShare / 2, 605 + 5 * look.capShare / 2)
        XCTAssertEqual(uneven.cap, high - low, accuracy: 0.001)
        XCTAssertEqual(uneven.foot.z, (low + high) / 2, accuracy: 0.001)
        XCTAssertEqual(uneven.column, look.column + 5, accuracy: 0.001)
        // A deck a little higher than the other (under a parapet's 1 m):
        // one cap from under the lower girder up to the higher.
        let stepped = try XCTUnwrap(standing([deck(100, 600, deckTop: 29), deck(100, 606, deckTop: 29.6)]).first)
        XCTAssertEqual(stepped.requests, [0, 1])
        XCTAssertEqual(stepped.lowTop, 29)
        XCTAssertEqual(stepped.deckTop, 29.6)
        var mesh = Map3DMesh()
        mesh.addPier(stepped, look: look)
        let under = Float(29) - 0.04 - look.girderDepth
        XCTAssertEqual(try XCTUnwrap(mesh.vertices.map(\.y).max()), under + 0.6, accuracy: 0.001, "up to the higher girder")
        XCTAssertEqual(try XCTUnwrap(mesh.vertices.map(\.y).min()), 20, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(mesh.vertices.map(\.z).max()) - XCTUnwrap(mesh.vertices.map(\.z).min()), stepped.cap, accuracy: 0.001)
    }

    /// What is not one pier: decks further apart than 7 m, at an angle,
    /// at two heights, more than half a span along, one deck's own next
    /// pier, where no column may stand at their middle or its cap has no
    /// room, and a third deck (two share a pier, no more).
    func testDecksThatKeepTheirOwnPiers() throws {
        let look = Map3DElevatedLook.roadBridge
        func alone(_ decks: [Map3DRoadBridgePiers.Request], ground: Float? = 20, _ why: String, line: UInt = #line) {
            let piers = standing(decks, ground: ground)
            XCTAssertEqual(piers.map(\.requests), decks.indices.map { [$0] }, why, line: line)
            for (pier, deck) in zip(piers, decks) {
                XCTAssertEqual(pier.foot, deck.foot, why, line: line)
                XCTAssertEqual(pier.column, look.column, why, line: line)
                XCTAssertEqual(pier.cap, deck.width * look.capShare, why, line: line)
                XCTAssertEqual(pier.deckTop, deck.deckTop, why, line: line)
                XCTAssertEqual(pier.lowTop, deck.deckTop, why, line: line)
            }
        }
        alone([deck(100, 600)], "a deck alone")
        alone([deck(100, 600), deck(100, 607.5)], "further apart than 7 m")
        alone([deck(100, 600), deck(100, 614)], "two decks edge to edge")
        alone([deck(100, 600), deck(100, 606, heading: .pi / 6)], "at 30°")
        alone([deck(100, 600), deck(100, 606, deckTop: 30)], "a parapet's height higher")
        alone([deck(100, 600), deck(100, 606, deckTop: 35)], "a level higher")
        alone([deck(100, 600), deck(120, 606)], "20 m along, past half a span of 38 m")
        alone([deck(100, 600), deck(112, 600)], "the same deck's next piece")
        alone([deck(100, 600), deck(100, 601)], "nearer than 1.5 m: one deck drawn twice")
        alone([deck(100, 600), deck(100, 606)], ground: nil, "no column may stand at their middle")
        alone([deck(100, 600, deckTop: 23), deck(100, 606, deckTop: 23)], ground: 20.5, "no room under the cap at their middle")
        // Three decks: the first two one pier, the third its own.
        let three = standing([deck(100, 600), deck(100, 606), deck(100, 612)])
        XCTAssertEqual(three.map(\.requests), [[0, 1], [2]])
        // The nearest along of two beside it.
        XCTAssertEqual(standing([deck(100, 600), deck(110, 606), deck(96, 606)]).map(\.requests), [[0, 2], [1]])
    }

    /// A deck's own pier is drawn as decision 391 drew it: its column and
    /// its cap, vertex for vertex.
    func testADecksOwnPierIsDrawnAsItWas() throws {
        let look = Map3DElevatedLook.roadBridge
        let request = deck(100, 600, heading: 0.3, deckTop: 31.25, width: 13)
        let pier = try XCTUnwrap(standing([request]).first)
        var mesh = Map3DMesh()
        mesh.addPier(pier, look: look)
        // Decision 391's two boxes.
        var before = Map3DMesh()
        let under = request.deckTop - 0.04 - look.girderDepth
        let cap = under - look.capHeight
        before.addBox(base: request.foot, forward: request.forward, length: look.column, width: look.column, height: cap - request.foot.y,
                      top: look.colour, side: look.colour, frontPaint: look.paint, flankPaint: look.paint, capped: false)
        before.addBox(base: Map3DPoint(request.foot.x, cap, request.foot.z), forward: request.forward, length: look.capAlong,
                      width: request.width * look.capShare, height: look.capHeight, top: look.colour, side: look.colour, frontPaint: look.paint,
                      flankPaint: look.paint)
        XCTAssertFalse(mesh.vertices.isEmpty)
        XCTAssertEqual(mesh.vertices, before.vertices)
        XCTAssertEqual(mesh.indices, before.indices)
    }

    /// A world 1,024 m square whose ground stands 20 m high, no track
    /// (``Map3DRoadBridgeTests``'s).
    private func flatWorld() throws -> GameWorld {
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        let side = GroundBlock.side
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: [Int16](repeating: 20, count: side * side)))])
        return world
    }

    /// The feet of the road bridges' columns in `builder`'s scene between
    /// x 100 m and 400 m: their corners on the ground, across (z).
    private func columnFeet(_ builder: Map3DScene.Builder) -> [Float] {
        concrete(of: builder, y: 20, x: 100...400)
    }

    /// In the scene: two decks a level up whose middles are mapped 6 m
    /// apart (nearer than a deck is wide) stand on one row of piers under
    /// their middle, each column 8 m across; 8 m apart each keeps its own
    /// row of 2 m columns, twice as many.
    func testARoadsTwoDecksStandOnOneRowOfPiers() throws {
        let world = try flatWorld()
        let under = road([(250, 500), (250, 750)], kind: .minor)
        let near = built(world, roads: [road([(100, 600), (400, 600)], level: 1), road([(100, 606), (400, 606)], level: 1), under], viaducts: false)
        let shared = columnFeet(near)
        XCTAssertGreaterThanOrEqual(shared.count, 3 * 4, "piers under the decks")
        for z in shared { XCTAssertEqual(abs(z - 603), 4, accuracy: 0.02, "a column 8 m across under the middle of the two") }
        // The cap's foot: 6 m and 0.85 of a deck's 14 m across.
        let look = Map3DElevatedLook.roadBridge
        let top = try XCTUnwrap(Map3DTrenchTests.heights(over: 230, 600, in: meshes(near), colours: [Map3DPalette.road(.secondary)]).max())
        let capFoot = top - Map3DScene.Builder.lift(of: .secondary) - 0.04 - look.girderDepth - look.capHeight
        let cap = concrete(of: near, y: capFoot, x: 100...400)
        XCTAssertEqual(try XCTUnwrap(cap.min()), 603 - (6 + 14 * look.capShare) / 2, accuracy: 0.02)
        XCTAssertEqual(try XCTUnwrap(cap.max()), 603 + (6 + 14 * look.capShare) / 2, accuracy: 0.02)

        let far = built(world, roads: [road([(100, 600), (400, 600)], level: 1), road([(100, 608), (400, 608)], level: 1), under], viaducts: false)
        let own = columnFeet(far)
        XCTAssertEqual(own.count, shared.count * 2, "each deck its own row")
        for z in own { XCTAssertTrue(abs(abs(z - 600) - 1) < 0.02 || abs(abs(z - 608) - 1) < 0.02, "a 2 m column under each deck's middle: \(z)") }
    }
}
