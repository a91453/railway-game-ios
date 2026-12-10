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
    /// `order` bought.
    @discardableResult
    func verify(_ landmark: Map3DLandmarkRegistration, over stationName: String, start: Int = 0, buying order: [String], flat: Bool = false,
                file: StaticString = #filePath, line: UInt = #line) throws -> Measured {
        let said = order.joined(separator: ", ") + (flat ? ", flat" : "")
        let session = try Self.session(start: start, buying: order, flat: flat)
        let m = try Self.measure(landmark, in: session)
        Self.report(landmark, said, m)
        XCTAssertTrue(m.place.stands, "\(landmark.id) [\(said)] stands (share \(m.place.share))", file: file, line: line)
        XCTAssertTrue(m.built, "\(landmark.id) [\(said)] built", file: file, line: line)
        XCTAssertLessThan(m.sunk, Map3DLandmarkGroundTests.sunk, "\(landmark.id) [\(said)]: the ground over its floor", file: file, line: line)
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
            let m = try Self.measure(landmark, in: try Self.session(start: start, buying: []))
            Self.report(landmark, "nothing bought", m)
            XCTAssertTrue(m.built, landmark.id)
            XCTAssertNil(m.place.rails, landmark.id)
            XCTAssertLessThan(m.sunk, Map3DLandmarkGroundTests.sunk, "\(landmark.id): the ground over its floor")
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
        var best = Float.greatestFiniteMagnitude
        for (mesh, plan, other) in [(a, bPlan, b), (b, aPlan, a)] {
            let points = mesh.vertices.map(\.position)
            if points.contains(where: { plan.covers($0) }) { return 0 }
            let otherEdges = edges(other)
            for point in points {
                for edge in otherEdges { best = min(best, distance(flat(point), edge)) }
            }
        }
        return best
    }

    /// Osaka Station and Hankyu's Osaka-umeda stand apart; Kyoto Station
    /// stands clear of Kyoto Tower (decision 1274) across the plaza.
    func testTheyStandClearOfTheirNeighbours() throws {
        let session = try Self.session(buying: [])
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

        let kyotoSession = try Self.session(start: 1, buying: [])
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
}
