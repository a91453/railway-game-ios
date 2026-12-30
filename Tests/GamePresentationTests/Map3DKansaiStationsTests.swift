import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1284 (KANSAI-4-HERO-STATIONS-INTEGRATE): Kansai's four hero
/// stations (``Map3DOsakaStation``, ``Map3DShinOsakaStation``,
/// ``Map3DKyotoStation``, ``Map3DHankyuOsakaUmedaStation``) on the Kansai
/// map's real ground, before the three lines on sale (`jrwest:A`,
/// `osakametro:M`, `hankyu:HK`) are bought and after, in each order
/// that reaches them: each stands, its floor not under the drawn ground
/// (decision 1162's half metre), little of it in the trains' room
/// (``Map3DScene/Builder/stationCutShare``), its rails on the drawn
/// ones where it has them, the game's station under it without a
/// building of its own; and the four keep clear of each other and of
/// Kyoto Tower.
///
/// Decision 1293 (KANSAI-4-STATIONS-SOUTH-INTEGRATE): four of Kansai's
/// south (``Map3DKansaiAirportStation``, ``Map3DNankaiNambaStation``,
/// ``Map3DShinImamiyaStation``, ``Map3DTennojiStation``), whose own lines
/// (JR's Osaka Loop, Yamatoji, Hanwa and Kansai Airport Lines, Nankai's)
/// are not on sale: each stands on its ground before anything is bought
/// and once the Midosuji Line, which runs under three of them, is; and
/// Shin-Imamiya keeps clear of Tsutenkaku.
@MainActor
final class Map3DKansaiStationsTests: XCTestCase {
    static let jr = KansaiShinOsakaTests.jr, midosuji = KansaiShinOsakaTests.midosuji, hankyu = KansaiShinOsakaTests.hankyu

    /// A game on Kansai's real ground (or flat) round the `start`th of
    /// its places, `order` bought.
    static func session(start: Int = 0, buying order: [String], flat: Bool = false) throws -> GameSession {
        let session = try KansaiRailwaysTests.kansai(start: start, flat: flat)
        if !order.isEmpty { _ = try SharedStationLayoutTests.buy(order, on: session) }
        return session
    }

    // MARK: - Each purchase made once (decision 2435)

    /// A game begun at `start` with `order` bought.
    private struct Purchases: Hashable {
        let start: Int
        let flat: Bool
        let order: [String]
    }

    /// The games this class's tests look at, only read once made.
    private static var shared: [Purchases: GameSession] = [:]

    override class func tearDown() {
        MainActor.assumeIsolated {
            shared = [:]
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    /// ``session(start:buying:flat:)``'s game, made once for the class:
    /// the last line of `order` is bought in a copy of the game that has
    /// the ones before it.
    private static func bought(start: Int = 0, _ order: [String], flat: Bool = false) throws -> GameSession {
        let key = Purchases(start: start, flat: flat, order: order)
        if let made = shared[key] { return made }
        let made: GameSession
        if let last = order.last {
            made = try bought(start: start, Array(order.dropLast()), flat: flat).copy()
            _ = try SharedStationLayoutTests.buy([last], on: made)
        } else {
            made = try session(start: start, buying: [], flat: flat)
        }
        shared[key] = made.kept()
        return made
    }

    /// How `landmark` stands in `session`'s world, measured.
    struct Measured {
        let place: Map3DScene.Builder.StationLandmarkPlace
        let built: Bool
        let builder: Map3DScene.Builder
        /// The drawn ground under its foot, lowest and highest, and how far
        /// the highest rises over its floor.
        let ground: ClosedRange<Float>
        let sunk: Float
        /// The rails drawn nearest its middle (the ones it stands on).
        let drawn: Float?
        let nearCut: Float
        let farCut: Float
    }

    static func measure(_ landmark: Map3DLandmarkRegistration, in session: GameSession) throws -> Measured {
        let world = session.world
        let (builder, built) = try Map3DStationLandmarksTests.built(round: landmark, world: world, heights: session.heights,
                                                                    railways: session.railways)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        var probe = builder
        let place = probe.stationLandmarkPlace(landmark, snapshot: world.railwaySnapshot(), frame: frame)
        let near = landmark.model(full: true)
        let half = Map3DHongKongLandmark.body(of: near)
        let foot = try XCTUnwrap(near.footOutline())
        let heights = LandmarkMesh.plinthSamples(foot.ring, step: 2).map {
            probe.drawnGround(x: place.centre.x + $0.x, z: place.centre.z - $0.y)
        }
        let low = try XCTUnwrap(heights.min()), high = try XCTUnwrap(heights.max())
        let drawn = place.room.railHeight(near: place.centre, within: max(half.x, half.y))
        return Measured(place: place, built: built.contains(landmark.id), builder: builder, ground: low...high, sunk: high - (place.ground + foot.z), drawn: drawn,
                        nearCut: place.room.intrusion(of: place.mesh(near)),
                        farCut: place.room.intrusion(of: place.mesh(landmark.model(full: false))))
    }

    static func report(_ landmark: Map3DLandmarkRegistration, _ said: String, _ m: Measured) {
        print("KANSAI-STATION \(landmark.id) [\(said)]: ground \(m.place.ground) m, foot ground \(m.ground), sunk \(m.sunk) m, "
              + "rails \(String(describing: m.place.rails)), drawn \(String(describing: m.drawn)) m, centre \(m.place.centre), "
              + "cut \(m.place.intrusion) m² (\(m.place.share * 100) %), nearCut \(m.nearCut), farCut \(m.farCut), stands \(m.place.stands)")
    }

    /// Every check of one landmark standing over `stationName` with
    /// `order` bought. `sinking` is how far its foot goes under its middle
    /// by design, where that is under its floor (its `sink`).
    @discardableResult
    func verify(_ landmark: Map3DLandmarkRegistration, over stationName: String, start: Int = 0, buying order: [String], flat: Bool = false,
                sinking: Float = 0, file: StaticString = #filePath, line: UInt = #line) throws -> Measured {
        let said = order.joined(separator: ", ") + (flat ? ", flat" : "")
        let session = try Self.bought(start: start, order, flat: flat)
        let m = try Self.measure(landmark, in: session)
        Self.report(landmark, said, m)
        XCTAssertTrue(m.place.stands, "\(landmark.id) [\(said)] stands (share \(m.place.share))", file: file, line: line)
        XCTAssertTrue(m.built, "\(landmark.id) [\(said)] built", file: file, line: line)
        XCTAssertLessThan(m.sunk - sinking, Map3DLandmarkGroundTests.sunk, "\(landmark.id) [\(said)]: the ground over its floor", file: file, line: line)
        XCTAssertLessThan(m.nearCut, 0.01, file: file, line: line)
        XCTAssertLessThan(m.farCut, 0.01, file: file, line: line)
        if let model = landmark.station?.railHeight, let rails = m.place.rails {
            XCTAssertEqual(m.place.ground + rails.drawn, try XCTUnwrap(m.drawn), accuracy: 0.01,
                           "\(landmark.id) [\(said)]: its \(model) m rails on the drawn ones", file: file, line: line)
        }
        let world = session.world
        let snapshot = world.railwaySnapshot()
        let stop = try XCTUnwrap(world.stations.first { $0.name == stationName }?.id, stationName, file: file, line: line)
        let laid = m.builder.state.platforms.laidPlatforms.filter { $0.station == stop }
        let snap = snapshot.platforms.filter { $0.platform.station == stop && $0.structure != .tunnel }
        print("KANSAI-STATION \(landmark.id) [\(said)] \(stationName): snapshot \(snap.map(\.structure)), laid \(laid.map(\.structure))")
        XCTAssertTrue(m.builder.state.stations.underStationLandmarks.contains(stop), "\(stationName) under \(landmark.id) [\(said)]",
                      file: file, line: line)
        XCTAssertTrue(m.builder.state.stations.shellRoofed.contains(stop), "\(stationName): no kit canopy [\(said)]", file: file, line: line)
        // Standing on the ground under rails it was not built round, it
        // leaves the game's platforms (``Map3DScene/Builder/stationLandmarkSuppressions``).
        let declared = try XCTUnwrap(landmark.station?.suppressesPlatforms)
        switch landmark.station?.railHeight != nil && m.place.rails == nil ? .none : declared {
        case .all: XCTAssertTrue(laid.isEmpty, "\(stationName): every generic slab left out [\(said)]", file: file, line: line)
        case .elevated: XCTAssertTrue(laid.allSatisfy { $0.structure == .surface }, "\(stationName) [\(said)]", file: file, line: line)
        case .none: XCTAssertEqual(laid.count, snap.count, "\(stationName) [\(said)]", file: file, line: line)
        }
        for footprint in m.builder.state.stations.houseFootprints {
            let middle = footprint.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(footprint.count))
            XCTAssertFalse(m.place.plan.covers(middle), "no generic station house under \(landmark.id) [\(said)]", file: file, line: line)
        }
        return m
    }

    // MARK: - Before any line is bought

    /// With nothing bought each stands as scenery on the real ground,
    /// its floor not under it.
    func testTheyStandOnTheGroundBeforeAnyLineIsBought() throws {
        for (landmark, start) in [(Map3DOsakaStation.registration, 0), (Map3DShinOsakaStation.registration, 0),
                                  (Map3DHankyuOsakaUmedaStation.registration, 0), (Map3DKyotoStation.registration, 1)] {
            let m = try Self.measure(landmark, in: try Self.bought(start: start, []))
            Self.report(landmark, "nothing bought", m)
            XCTAssertTrue(m.built, landmark.id)
            XCTAssertNil(m.place.rails, landmark.id)
            XCTAssertLessThan(m.sunk, Map3DLandmarkGroundTests.sunk, "\(landmark.id): the ground over its floor")
        }
    }

    // MARK: - Kansai's south (decision 1293)

    /// The four of the south, with the start each is measured from.
    static let south: [(landmark: Map3DLandmarkRegistration, start: Int)] = [
        (Map3DKansaiAirportStation.registration, southAirportStart), (Map3DNankaiNambaStation.registration, 0),
        (Map3DShinImamiyaStation.registration, 0), (Map3DTennojiStation.registration, 0),
    ]
    static let southAirportStart = 0

    /// Before anything is bought each of the south stands on its ground
    /// as scenery, its floor not under it, its rails on nothing.
    func testTheSouthStandsOnTheGroundBeforeAnyLineIsBought() throws {
        for (landmark, start) in Self.south {
            for flat in [false, true] {
                let m = try Self.measure(landmark, in: try Self.bought(start: start, [], flat: flat))
                Self.report(landmark, "nothing bought" + (flat ? ", flat" : ""), m)
                XCTAssertTrue(m.built, landmark.id)
                XCTAssertTrue(m.place.stands, landmark.id)
                XCTAssertNil(m.place.rails, landmark.id)
                XCTAssertLessThan(m.sunk, Map3DLandmarkGroundTests.sunk, "\(landmark.id): the ground over its floor")
                XCTAssertEqual(m.place.share, 0, landmark.id)
            }
        }
    }

    /// With the Midosuji Line bought (its Namba, Dobutsuen-mae and
    /// Tennoji under the ground, out of the trains' room the stations are
    /// cut clear of) each still stands on its ground, uncut: none of its
    /// own rails on the subway's, and no game platform left out, the
    /// subway's being underground.
    func testTheSouthStandsOverTheMidosujiLine() throws {
        for flat in [false, true] {
            let session = try Self.bought([Self.midosuji], flat: flat)
            for (landmark, start) in Self.south where start == 0 {
                let m = try Self.measure(landmark, in: session)
                Self.report(landmark, Self.midosuji + (flat ? ", flat" : ""), m)
                XCTAssertTrue(m.built, landmark.id)
                XCTAssertTrue(m.place.stands, landmark.id)
                XCTAssertNil(m.place.rails, "\(landmark.id): nothing of the subway's in its room")
                XCTAssertLessThan(m.sunk, Map3DLandmarkGroundTests.sunk, "\(landmark.id): the ground over its floor")
                XCTAssertLessThan(m.nearCut, 0.01, landmark.id)
                XCTAssertLessThan(m.farCut, 0.01, landmark.id)
                let snapshot = session.world.railwaySnapshot()
                for station in session.world.stations where m.builder.state.stations.underStationLandmarks.contains(station.id) {
                    let laid = m.builder.state.platforms.laidPlatforms.filter { $0.station == station.id }
                    let snap = snapshot.platforms.filter { $0.platform.station == station.id && $0.structure != .tunnel }
                    print("KANSAI-STATION \(landmark.id) [\(Self.midosuji)] over \(station.name): snapshot \(snap.map(\.structure)), laid \(laid.map(\.structure))")
                    XCTAssertEqual(laid.count, snap.count, "\(station.name) under \(landmark.id): its platforms stay")
                }
            }
        }
    }

    // MARK: - Over the lines on sale

    /// Osaka Station on the JR Kyoto and Kobe Lines' viaduct, its 7.00 m
    /// rails on the drawn ones (10.55 m over its ground on 2026-12-10,
    /// what is under them stretched).
    func testOsakaStandsOverTheJRKyotoAndKobeLines() throws {
        for (order, flat) in [([Self.jr], false), ([Self.hankyu, Self.midosuji, Self.jr], false), ([Self.jr], true)] {
            let m = try verify(Map3DOsakaStation.registration, over: "大阪", buying: order, flat: flat)
            XCTAssertNotNil(m.place.rails, "\(order): on the viaduct's rails")
        }
    }

    /// Shin-Osaka: with JR alone on the ground (its rails under half its
    /// Midosuji Line's 5.90 m), with the Midosuji Line its rails on the
    /// viaduct the game lays 10 m up (decision 1273), in either order.
    func testShinOsakaStandsOverTheJRAndMidosujiLines() throws {
        XCTAssertNil(try verify(Map3DShinOsakaStation.registration, over: "新大阪", buying: [Self.jr]).place.rails)
        for (order, flat) in [([Self.midosuji], false), ([Self.jr, Self.midosuji], false), ([Self.midosuji, Self.jr], false),
                              ([Self.jr, Self.midosuji], true)] {
            let m = try verify(Map3DShinOsakaStation.registration, over: "新大阪", buying: order, flat: flat)
            XCTAssertNotNil(m.place.rails, "\(order): on the Midosuji Line's rails")
        }
    }

    /// Kyoto: the JR Kyoto Line on the ground under its Shinkansen
    /// floor (11.50 m), which is not on sale: it stands on its ground,
    /// the JR platforms the game's.
    func testKyotoStandsOverTheJRKyotoLine() throws {
        for flat in [false, true] {
            XCTAssertNil(try verify(Map3DKyotoStation.registration, over: "京都", start: 1, buying: [Self.jr], flat: flat).place.rails)
        }
    }

    /// Hankyu's Osaka-umeda over the Kyoto Main Line: bought before the
    /// JR Kyoto and Kobe Lines its terminus is laid 5.73 m up and the
    /// model's 9.00 m deck is squeezed onto it; bought after them (on
    /// 2026-12-10) the game lays it on the ground, and the model stands on
    /// its ground over it, the game's platforms left (decision 1284 §4).
    func testHankyuOsakaUmedaStandsOverTheKyotoMainLine() throws {
        for (order, flat) in [([Self.hankyu], false), ([Self.midosuji, Self.hankyu], false), ([Self.hankyu], true)] {
            let m = try verify(Map3DHankyuOsakaUmedaStation.registration, over: "大阪梅田", buying: order, flat: flat)
            XCTAssertNotNil(m.place.rails, "\(order): on the terminus's rails")
        }
        try verify(Map3DHankyuOsakaUmedaStation.registration, over: "大阪梅田", buying: [Self.jr, Self.midosuji, Self.hankyu])
    }

    // MARK: - Apart

    /// The nearest two placed models come on the ground (metres): the
    /// least distance from a vertex of either to an edge of the other's
    /// triangles; 0 where one's vertex is over the other's plan.
    static func apart(_ a: Map3DMesh, _ aPlan: LandmarkPlan, _ b: Map3DMesh, _ bPlan: LandmarkPlan) -> Float {
        func flat(_ p: Map3DPoint) -> (Float, Float) { (p.x, p.z) }
        func edges(_ mesh: Map3DMesh) -> [((Float, Float), (Float, Float))] {
            stride(from: 0, to: mesh.indices.count - 2, by: 3).flatMap { at -> [((Float, Float), (Float, Float))] in
                let p = (0..<3).map { flat(mesh.vertices[Int(mesh.indices[at + $0])].position) }
                return [(p[0], p[1]), (p[1], p[2]), (p[2], p[0])]
            }
        }
        func distance(_ p: (Float, Float), _ s: ((Float, Float), (Float, Float))) -> Float {
            let (ax, az) = s.0, (bx, bz) = s.1
            let dx = bx - ax, dz = bz - az
            let t = max(0, min(1, ((p.0 - ax) * dx + (p.1 - az) * dz) / max(dx * dx + dz * dz, 1e-9)))
            let qx = ax + dx * t - p.0, qz = az + dz * t - p.1
            return (qx * qx + qz * qz).squareRoot()
        }
        /// Decision 2435: `items` in their order, 64 at a time, each lot
        /// with the box on the ground that holds it: two lots are looked
        /// at only where their boxes are nearer than the least so far.
        struct Lot {
            let items: Range<Int>
            var low = (Float.infinity, Float.infinity), high = (-Float.infinity, -Float.infinity)

            func apart(from other: Lot) -> Float {
                let dx = max(low.0 - other.high.0, other.low.0 - high.0, 0), dz = max(low.1 - other.high.1, other.low.1 - high.1, 0)
                return (dx * dx + dz * dz).squareRoot()
            }
        }
        func lots(_ count: Int, _ corners: (Int) -> [(Float, Float)]) -> [Lot] {
            stride(from: 0, to: count, by: 64).map { start in
                var lot = Lot(items: start..<min(start + 64, count))
                for corner in lot.items.flatMap(corners) {
                    lot.low = (min(lot.low.0, corner.0), min(lot.low.1, corner.1))
                    lot.high = (max(lot.high.0, corner.0), max(lot.high.1, corner.1))
                }
                return lot
            }
        }
        var best = Float.greatestFiniteMagnitude
        for (mesh, plan, other) in [(a, bPlan, b), (b, aPlan, a)] {
            let points = mesh.vertices.map(\.position)
            if points.contains(where: { plan.covers($0) }) { return 0 }
            let otherEdges = edges(other)
            let pointLots = lots(points.count) { [flat(points[$0])] }, edgeLots = lots(otherEdges.count) { [otherEdges[$0].0, otherEdges[$0].1] }
            let pairs = pointLots.indices.flatMap { i in edgeLots.indices.map { (apart: pointLots[i].apart(from: edgeLots[$0]), points: i, edges: $0) } }
            // A centimetre over what rounding could take from a box's distance.
            for pair in pairs.sorted(by: { $0.apart < $1.apart }) {
                guard pair.apart <= best + 0.01 else { break }
                for point in pointLots[pair.points].items {
                    for edge in edgeLots[pair.edges].items { best = min(best, distance(flat(points[point]), otherEdges[edge])) }
                }
            }
        }
        return best
    }

    /// Osaka Station and Hankyu's Osaka-umeda stand apart; Kyoto Station
    /// stands clear of Kyoto Tower (decision 1274) across the plaza.
    func testTheyStandClearOfTheirNeighbours() throws {
        let session = try Self.bought([])
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        var (builder, _) = try Map3DStationLandmarksTests.built(round: Map3DOsakaStation.registration, world: session.world,
                                                                 heights: session.heights, reach: 800)
        let snapshot = session.world.railwaySnapshot()
        func placed(_ landmark: Map3DLandmarkRegistration) -> (Map3DMesh, LandmarkPlan) {
            let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
            return (place.stood(landmark.model(full: true)), place.plan)
        }
        let osaka = placed(Map3DOsakaStation.registration), umeda = placed(Map3DHankyuOsakaUmedaStation.registration)
        let osakaUmeda = Self.apart(osaka.0, osaka.1, umeda.0, umeda.1)
        print("KANSAI-STATION apart: jp-station-osaka to jp-station-hankyu-osaka-umeda \(osakaUmeda) m")
        XCTAssertGreaterThan(osakaUmeda, 5)

        let kyotoSession = try Self.bought(start: 1, [])
        let kyotoFrame = try XCTUnwrap(RealWorldFrame(world: kyotoSession.world))
        var (kyotoBuilder, _) = try Map3DStationLandmarksTests.built(round: Map3DKyotoStation.registration, world: kyotoSession.world,
                                                                      heights: kyotoSession.heights)
        let kyotoPlace = kyotoBuilder.stationLandmarkPlace(Map3DKyotoStation.registration, snapshot: kyotoSession.world.railwaySnapshot(),
                                                           frame: kyotoFrame)
        let tower = Map3DKyotoTower.registration
        let at = kyotoFrame.worldPosition(latitude: tower.latitude, longitude: tower.longitude)
        let centre = kyotoBuilder.point(x: at.x, y: at.y, height: 0)
        let towerMesh = tower.model(full: true).placed(origin: centre, ground: 0, rotation: 0)
        let towerPlan = LandmarkPlan(tower.model(full: false).placed(origin: centre, ground: 0, rotation: 0))
        let kyotoTower = Self.apart(kyotoPlace.stood(Map3DKyotoStation.registration.model(full: true)), kyotoPlace.plan, towerMesh, towerPlan)
        print("KANSAI-STATION apart: jp-station-kyoto to kansai-kyoto-tower \(kyotoTower) m")
        XCTAssertGreaterThan(kyotoTower, 5)
    }

    /// Decision 1293: the south's three in Osaka's Minami (Nankai's Namba,
    /// Shin-Imamiya and Tennoji, some 1.3 km apart) stand apart, and
    /// Shin-Imamiya clear of Tsutenkaku (decision 1274) across Shinsekai.
    func testTheSouthStandsClearOfItsNeighbours() throws {
        let session = try Self.bought([])
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        var (builder, _) = try Map3DStationLandmarksTests.built(round: Map3DShinImamiyaStation.registration, world: session.world,
                                                                 heights: session.heights, reach: 1_500)
        let snapshot = session.world.railwaySnapshot()
        func placed(_ landmark: Map3DLandmarkRegistration) -> (Map3DMesh, LandmarkPlan) {
            let place = builder.stationLandmarkPlace(landmark, snapshot: snapshot, frame: frame)
            return (place.stood(landmark.model(full: true)), place.plan)
        }
        let namba = placed(Map3DNankaiNambaStation.registration), shinImamiya = placed(Map3DShinImamiyaStation.registration)
        let tennoji = placed(Map3DTennojiStation.registration)
        for (name, a, b) in [("jp-station-nankai-namba to jp-station-shin-imamiya", namba, shinImamiya),
                             ("jp-station-shin-imamiya to jp-station-tennoji", shinImamiya, tennoji)] {
            let apart = Self.apart(a.0, a.1, b.0, b.1)
            print("KANSAI-STATION apart: \(name) \(apart) m")
            XCTAssertGreaterThan(apart, 5, name)
        }
        let tower = Map3DOsakaTsutenkaku.registration
        let at = frame.worldPosition(latitude: tower.latitude, longitude: tower.longitude)
        let centre = builder.point(x: at.x, y: at.y, height: 0)
        let towerMesh = tower.model(full: true).placed(origin: centre, ground: 0, rotation: 0)
        let towerPlan = LandmarkPlan(tower.model(full: false).placed(origin: centre, ground: 0, rotation: 0))
        let apart = Self.apart(shinImamiya.0, shinImamiya.1, towerMesh, towerPlan)
        print("KANSAI-STATION apart: jp-station-shin-imamiya to kansai-tsutenkaku \(apart) m")
        XCTAssertGreaterThan(apart, 5)
    }
}
