import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1385: the Limited Express Haruka's bay at Kyoto (`KansaiStationAlignment`).
/// Decision 1452 (CIOPT-35): a class of its own, in its own CI shard.
@MainActor
final class KansaiStationAlignmentKyotoTests: XCTestCase {
    static let metre = KansaiStationAlignment.metre

    /// What both tests buy on the real ground (decision 1452): the bundle,
    /// with the JR Kyoto Line first or not, under realistic rules. Neither
    /// test changes the game it is handed (they read its world, its
    /// railways and the model measured from them), so each such game is
    /// bought once a run, and the second test that asks for it takes it out
    /// of the cache, which is empty again once both have run. On flat
    /// ground only the first test asks, so that game is not kept.
    struct Bought: Hashable {
        let order: [String]
        let flat: Bool
    }

    static var cache: [Bought: (session: GameSession, laidBy: [TrackPlatform: String])] = [:]

    static func bought(_ order: [String], flat: Bool) throws -> (session: GameSession, laidBy: [TrackPlatform: String]) {
        let key = Bought(order: order, flat: flat)
        if let held = cache.removeValue(forKey: key) { return held }
        let session = try KansaiRailwaysTests.kansai(flat: flat, rules: .realistic)
        let made = (session: session, laidBy: try SharedStationLayoutTests.buy(order, on: session))
        if !flat { cache[key] = made }
        return made
    }

    // MARK: - Kyoto

    /// ``Map3DKyotoStation``'s parts the Haruka's bay lies among, in its
    /// own metres (its mesh, measured): platform 0's slab from 135.7 m
    /// west of the middle, the west tower from the ground (its south wall
    /// 28.9 m north, from 162.9 m to 123.6 m west), and the west block
    /// from 245.2 m to 161.0 m west, open under 7.2 m: the recess of
    /// tracks 30 to 34.
    enum Kyoto {
        static let platformZeroWestEnd = -135.7
        static let towerSouthWall = 28.9
        static let towerWest = -162.9
        static let recess = -245.2 ... -161.0
        static let modelWest = -254.8
        /// Where the bay's buffer stop stands.
        static let buffer = (east: -138.0, north: 25.0)
    }

    /// The Haruka's track at Kyoto ends at its buffer stop, 138 m west and
    /// 25 m north of the model's middle: no track in the building (the
    /// west tower and the hall east of it), its other tracks on the south
    /// side, its platform over the whole recess of track 30.
    func testTheHarukaEndsAtItsBufferStopShortOfKyotosBuilding() throws {
        let bundle = KansaiHanwaKankuTests.bundle
        for (order, ground) in [(bundle, false), (bundle, true), ([Map3DKansaiStationsTests.jr] + bundle, false)] {
            let flat = "\(ground), \(order.count) lines"
            let (session, laidBy) = try Self.bought(order, flat: ground)
            let world = session.world
            let local = try KansaiStationAlignment.registered(Map3DKyotoStation.registration, in: world)
            let lines = try KansaiStationAlignment.track(of: "jrwest:HRK", in: world).map { $0.map(local) }
            let near = lines.flatMap { $0 }.filter { abs($0.east) < 600 && abs($0.north) < 300 }
            let north = try XCTUnwrap(near.filter { $0.east > -300 }.map(\.north).max())
            let south = try XCTUnwrap(near.filter { $0.east > -300 }.map(\.north).min())
            // The bay's own track is the northernmost; the track beside it
            // ends level with it, 6 m south.
            let end = try XCTUnwrap(near.filter { $0.north > north - 1 }.max { $0.east < $1.east })
            let furthest = try XCTUnwrap(near.map(\.east).max())
            print("KANSAI-ALIGN kyoto flat=\(flat): the bay ends \(end.east) m east, \(end.north) m north; no track past \(furthest) m east; "
                  + "within 300 m its tracks \(south)...\(north) m north")

            // The buffer stop, short of platform 0's slab.
            XCTAssertEqual(end.east, Kyoto.buffer.east, accuracy: 1.5, "flat=\(flat)")
            XCTAssertEqual(end.north, Kyoto.buffer.north, accuracy: 1, "flat=\(flat)")
            XCTAssertLessThan(furthest, Kyoto.platformZeroWestEnd - 1, "flat=\(flat): short of platform 0")
            // Before: on 260 m east, through the tower and the hall.
            XCTAssertFalse(near.contains { $0.east > -120 && $0.north > 25 }, "flat=\(flat): no track in the building")
            XCTAssertFalse(near.contains { $0.east > -120 }, "flat=\(flat): no track past the buffer")
            XCTAssertGreaterThan(south, 0, "flat=\(flat): nor south of the model's middle, where the JR Kyoto Line's are")
            // A car's half width clear of the tower's south wall, and no
            // track north of the bay's own.
            XCTAssertLessThan(north + Double(Map3DScene.Builder.stationCarHalf), Kyoto.towerSouthWall, "flat=\(flat)")

            // The platforms: each ends a platform's margin short of the
            // buffer and lies over the whole recess; the bay's own, the
            // northernmost, beside the building.
            let tracks = try XCTUnwrap(session.railways?.metroRuns["jrwest:HRK"]?.tracks["京都"])
            let platforms = world.railwaySnapshot().platforms.filter { laidBy[$0.platform] == "jrwest:HRK" }.map { $0.points.map(local) }
                .filter { $0.contains { abs($0.east) < 600 && abs($0.north) < 300 } }
            XCTAssertEqual(tracks, 2, "the bay and one track beside it")
            XCTAssertEqual(platforms.count, tracks, "flat=\(flat): a platform for each track its timetable stands a train on")
            let length = Double(RealBranchLine.platformLength(cars: 6, of: .b, real: world.realCarLengths)) / Self.metre
            for platform in platforms {
                let east = try XCTUnwrap(platform.map(\.east).max()), west = try XCTUnwrap(platform.map(\.east).min())
                let across = try XCTUnwrap(platform.map(\.north).max())
                print("KANSAI-ALIGN kyoto flat=\(flat): platform \(west)...\(east) m east, \(across) m north, middle \((west + east) / 2), "
                      + "\(max(0, Kyoto.modelWest - west)) m of it past the model's west end")
                XCTAssertEqual(end.east - east, Double(RealWorldDemo.platformMargin) / Self.metre, accuracy: 1.5, "flat=\(flat)")
                XCTAssertEqual(east - west, length, accuracy: 1.5, "flat=\(flat): six real cars")
                XCTAssertGreaterThan(east, Kyoto.recess.upperBound, "flat=\(flat): to the recess's east end")
                XCTAssertLessThan(west, Kyoto.recess.lowerBound, "flat=\(flat): and its west end")
                // Before, its middle 254.6 m west, half of it past the
                // model's west end; now a tenth (Decision 1781: 117 m real
                // length shifts the west end 5 m west, middle ~-212.5 m).
                XCTAssertEqual((west + east) / 2, -212.5, accuracy: 3, "flat=\(flat)")
                XCTAssertLessThan(Kyoto.modelWest - west, length / 5, "flat=\(flat)")
                XCTAssertLessThanOrEqual(across, end.north + 0.5, "flat=\(flat): the other track on the south side")
            }
        }
    }

    /// Kyoto Station still stands over the Haruka's bay, bought with the
    /// JR Kyoto Line or without it: what the bay and its platforms need
    /// of the model is cut clear, and little of it.
    func testKyotoStandsOverTheHarukasBay() throws {
        for order in [KansaiHanwaKankuTests.bundle, [Map3DKansaiStationsTests.jr] + KansaiHanwaKankuTests.bundle] {
            let session = try Self.bought(order, flat: false).session
            let m = try Map3DKansaiStationsTests.measure(Map3DKyotoStation.registration, in: session)
            Map3DKansaiStationsTests.report(Map3DKyotoStation.registration, order.joined(separator: ", "), m)
            XCTAssertTrue(m.built, "\(order)")
            XCTAssertTrue(m.place.stands, "\(order): share \(m.place.share)")
            XCTAssertLessThan(m.nearCut, 0.01, "\(order)")
            XCTAssertLessThan(m.farCut, 0.01, "\(order)")
        }
    }
}
