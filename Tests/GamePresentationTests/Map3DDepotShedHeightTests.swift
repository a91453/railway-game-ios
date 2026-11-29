import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Height-placement audit 2 (2026-11-29, `a91453/railway-assets-private-2`
/// `docs/audits/height-placement-2026-11-29/`): a depot's shed stands
/// with its floor level with its sidings' track, on a concrete base down
/// to the ground where the yard is raised, not on the drawn ground at
/// its middle (2 to 16 m under the sidings of seven depots on a viaduct
/// or in a cutting).
@MainActor
final class Map3DDepotShedHeightTests: XCTestCase {
    /// The floor follows the track where that is raised, otherwise the
    /// highest ground under it; a base only where the floor stands over
    /// the lowest.
    func testTheFloorAndItsBase() {
        // Raised: on the track, a base from under the lowest ground.
        XCTAssertEqual(Map3DDepotFacilities.shedFloor(track: 30, low: 14, high: 15), 30)
        XCTAssertEqual(Map3DDepotFacilities.baseFoot(floor: 30, low: 14) ?? .nan, 14 - Map3DDepotFacilities.baseTuck, accuracy: 0.001)
        // Level: on the track, no base.
        XCTAssertEqual(Map3DDepotFacilities.shedFloor(track: 10, low: 10, high: 10), 10)
        XCTAssertNil(Map3DDepotFacilities.baseFoot(floor: 10, low: 10))
        // On a slope: on the highest ground, a base down the low side.
        XCTAssertEqual(Map3DDepotFacilities.shedFloor(track: 10, low: 9, high: 11), 11)
        XCTAssertNotNil(Map3DDepotFacilities.baseFoot(floor: 11, low: 9))
        // Beside a trench: on the ground, not sunk to its floor.
        XCTAssertEqual(Map3DDepotFacilities.shedFloor(track: 0.5, low: 8.8, high: 9), 9)
    }

    /// The Sanxia depot (the audit: its shed 3.49 m under its sidings):
    /// its floor level with them, its base down into the ground.
    func testTheSanxiaShedStandsLevelWithItsSidings() throws {
        let session = try RealLineAcquisitionTests.game(round: "sanying:LB", side: 1 << 21, heights: true)
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == "sanying:LB" })
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? "")
        let depot = try XCTUnwrap(session.world.stations.first(where: \.isDepot))
        let found = try XCTUnwrap(Self.measure(session, depot: depot))
        XCTAssertEqual(found.floor, found.track, accuracy: 0.01, "\(found)")
        XCTAssertLessThanOrEqual(found.base, found.low - Map3DDepotFacilities.baseTuck + 0.01, "\(found)")
        XCTAssertGreaterThan(found.track - found.ground, 1, "still a raised yard: \(found)")
    }

    /// Ōmura depot's sheds stand on a base where the ground under them
    /// slopes (the audit: their high end 5.02 m into the hillside).
    func testTheOmuraShedsHaveABase() {
        XCTAssertEqual(Map3DOmuraDepotSheds.registration.plinth, Map3DPalette.concrete)
    }

    // MARK: - The report

    struct Measured: CustomStringConvertible {
        let name: String
        /// The sidings' track, the drawn ground at the shed's middle (its
        /// floor before), the lowest and highest ground under it, its
        /// floor and its base's foot.
        let track: Float, ground: Float, low: Float, high: Float, floor: Float, base: Float

        var description: String {
            func f(_ value: Float) -> String { String(format: "%.2f", value) }
            return "\(name): track \(f(track)) ground \(f(ground)) (before \(f(ground - track))) "
                + "under \(f(low))…\(f(high)) floor \(f(floor)) (now \(f(floor - track))) base \(f(base))"
        }
    }

    /// The shed of `depot` in a scene round it, as the game builds it.
    static func measure(_ session: GameSession, depot: Station) throws -> Measured? {
        let world = session.world
        let metre = Double(WorldCoordinate.unitsPerMetre), reach = 1_200 * metre
        let x = Double(depot.location.x), y = Double(depot.location.y)
        let region = WorldRegion(minX: x - reach, minY: y - reach, maxX: x + reach, maxY: y + reach)
        var builder = Map3DScene.Builder(originX: x, originY: y, region: region, world: world, heights: session.heights)
        let snapshot = world.railwaySnapshot()
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        _ = builder.addTrack(snapshot)
        builder.addPlatforms(snapshot)
        _ = builder.addStations(snapshot, frame: RealWorldFrame(world: world))
        guard let shed = builder.state.stations.depotSheds[depot.id] else { return nil }
        let centre = shed.corners.reduce(Map3DPoint.zero) { $0 + $1 } * 0.25
        let heights = Map3DDepotFacilities.samples(shed.corners).map { builder.drawnGround(x: $0.x, z: $0.z) }
        // The sidings' track: the rails nearest the shed, less their lift.
        let rails = builder.state.track.trackLines.flatMap(\.points).min { a, b in
            Map3DPoint(a.x - centre.x, 0, a.z - centre.z).length < Map3DPoint(b.x - centre.x, 0, b.z - centre.z).length
        }
        return Measured(name: depot.name, track: (rails?.y ?? .nan) - Map3DScene.railLift, ground: builder.drawnGround(x: centre.x, z: centre.z),
                        low: heights.min() ?? .nan, high: heights.max() ?? .nan, floor: centre.y, base: shed.base)
    }

    /// `DEPOT_SHED_REPORT=1`: every depot a real line is bought with, its
    /// shed's floor against its sidings' track and the ground.
    func testReport() throws {
        guard ProcessInfo.processInfo.environment["DEPOT_SHED_REPORT"] != nil else {
            throw XCTSkip("Set DEPOT_SHED_REPORT=1 to measure every real depot's shed (height-placement audit 2).")
        }
        var text = "DEPOT_SHED_REPORT\n"
        func report(_ session: GameSession) throws {
            for depot in session.world.stations where depot.isDepot {
                let row = (try Self.measure(session, depot: depot))?.description ?? "\(depot.name): no shed"
                print("DEPOT_SHED", row)
                text += "  " + row + "\n"
            }
        }
        let taiwan: [(String, Int64, Money)] = [
            ("sanying:LB", 1 << 21, Money(100_000_000_000)), ("ntalrt:K", 1 << 21, Money(100_000_000_000)),
            ("tymc:A", 1 << 22, Money(100_000_000_000)), ("trtc:BR", 1 << 21, Money(100_000_000_000)),
            ("ntdlrt:V", 1 << 21, Money(100_000_000_000)), ("krtc:C", 1 << 21, Money(100_000_000_000)),
            (ThsrSaleTests.id, 1 << 25, Money(1_000_000_000_000)),
        ]
        for (id, side, balance) in taiwan {
            let session = try RealLineAcquisitionTests.game(round: id, balance: balance, side: side, heights: true)
            guard let line = session.buyableRealLines.first(where: { $0.id == id }) else { text += "  \(id) not on sale\n"; continue }
            XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), "\(id): \(session.message?.text ?? "")")
            text += " \(id)\n"
            try report(session)
        }
        for (ids, start) in [(["fksubway:K", "fksubway:H", "fksubway:N"], 0), (["kyushushinkansen:KS"], 0),
                             (["kyushushinkansen:KS2"], 2), (["kumamotocity:A", "kumamotocity:B"], 2)] {
            let session = try FukuokaRailwaysTests.fukuoka(start: start, balance: Money(1_000_000_000_000))
            if ids.count > 1 {
                try TimetableCheckupAllBoughtTests.buyTogether(ids, in: session)
            } else {
                _ = TimetableCheckupAllBoughtTests.buy(Set(ids), in: session)
            }
            text += " \(ids.joined(separator: " "))\n"
            try report(session)
        }
        let hongKong = try HongKongMapTests.hongKong()
        _ = TimetableCheckupAllBoughtTests.buy(["hkmtr:SIL", "hkmtr:TCL"], in: hongKong)
        text += " hkmtr:SIL hkmtr:TCL\n"
        try report(hongKong)
        print(text)
    }
}
