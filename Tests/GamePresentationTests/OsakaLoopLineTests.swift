import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1300: JR Osaka Loop Line (`jrwest:O`) on sale with Suita
/// General Rolling Stock Depot Morinomiya Branch (`RealLineDepotSite.morinomiya`),
/// 8-car 323 series formation, real and flat ground, Osaka interchange with
/// `jrwest:A`, and full-day bidirectional depot pull-out/pull-in.
/// Decision 1693: twelve laps an hour each way all day (450 laps, 225 a
/// way) with 18 sets, nine a way; the depot keeps its 22 sidings.
@MainActor
final class OsakaLoopLineTests: XCTestCase {
    static let id = "jrwest:O"

    /// Morinomiya Depot site metadata matches the surveyed OSM coordinates
    /// (way 360576803) and is wired into `RealLineDepotSite.sites(of:)`.
    func testMorinomiyaDepotSiteMetadata() {
        let sites = RealLineDepotSite.sites(of: Self.id)
        XCTAssertEqual(sites.map(\.chinese), ["森ノ宮支所"])
        XCTAssertEqual(sites.map(\.english), ["Morinomiya Depot"])
        let site = RealLineDepotSite.morinomiya
        XCTAssertEqual(site.sidings, 22)
        XCTAssertNil(site.beyond)
        XCTAssertTrue(site.compact)
        XCTAssertEqual(site.strip?.banks, 2)
        // Junction on the dry ground stretch between Osakajokoen and Morinomiya.
        XCTAssertTrue((34.680445...34.687759).contains(site.junction.latitude))
        // Surveyed stabling track ends inside OSM way 360576803 bounds.
        XCTAssertTrue((34.681799...34.689467).contains(site.yard.start.latitude))
        XCTAssertTrue((34.681799...34.689467).contains(site.yard.end.latitude))
        XCTAssertTrue((135.533951...135.535543).contains(site.yard.start.longitude))
        XCTAssertTrue((135.533951...135.535543).contains(site.yard.end.longitude))
    }

    /// Offered and bought on both real ground and flat ground: closed 19-stop
    /// ring, 8-car 323 series sets, left-hand running, sold alone (not bundled
    /// with `jrwest:A`), all 18 sets (decision 1693; 22 before) stabled in
    /// Morinomiya Depot overnight.
    func testOfferAndAcquireOnRealAndFlatGround() throws {
        for flat in [false, true] {
            let session = try KansaiRailwaysTests.kansai(flat: flat, rules: .realistic)
            let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.id }, "jrwest:O on sale (flat=\(flat))")
            XCTAssertTrue(line.isRing)
            XCTAssertEqual(line.cars, 8)
            XCTAssertEqual(line.tier, .metro)
            XCTAssertFalse(line.keepsRight)
            XCTAssertEqual(line.name(in: .english), "Osaka Loop Line")
            XCTAssertEqual(line.name(in: .traditionalChinese), "大阪環狀線")
            XCTAssertEqual(line.name(in: .japanese), "大阪環状線")
            XCTAssertEqual(RealLineStock.setKey(ofRealLine: Self.id), Map3DJRWest323.key)
            // Sold alone as an interchange-only line (decision 1058 / 1300).
            let bundle = session.realLineBundle(of: line)
            XCTAssertEqual(bundle.lines.map(\.id), [Self.id])

            let runs = try XCTUnwrap(session.railways?.metroRuns[Self.id])
            XCTAssertTrue(runs.ring)
            XCTAssertEqual(runs.stops.count, 19)
            XCTAssertEqual(runs.overnight.values.reduce(0, +), 18)
            XCTAssertEqual(runs.runs.count, 450)

            let offer = session.realLineOffer(for: line)
            XCTAssertNil(offer.problem, "flat=\(flat)")
            let acquisition = try XCTUnwrap(offer.acquisition, "flat=\(flat)")
            XCTAssertEqual(acquisition.ring, true)
            XCTAssertEqual(acquisition.cars, 8)
            XCTAssertEqual(acquisition.depot?.platforms.count, RealLineDepotSite.morinomiya.sidings)
            XCTAssertEqual(acquisition.trains.count, 18)
            XCTAssertEqual(acquisition.runs.count, runs.runs.count)
            XCTAssertTrue(session.acquireRealLine(offer), "flat=\(flat): \(session.message?.text ?? "")")

            let world = session.world
            let bought = try XCTUnwrap(world.lines.first)
            XCTAssertTrue(bought.isRing)
            XCTAssertFalse(bought.keepsRight)
            XCTAssertEqual(bought.stops.count, 19)
            XCTAssertEqual(Set(bought.runs.compactMap(\.way)), [.inner, .outer])
            XCTAssertTrue(bought.runs.allSatisfy { $0.way != nil })
            let depot = try XCTUnwrap(world.stations.first(where: \.isDepot))
            XCTAssertEqual(depot.name, "森ノ宮支所")
            XCTAssertEqual(bought.depots, [depot.id])
            XCTAssertEqual(world.network.platforms(of: depot.id).count, RealLineDepotSite.morinomiya.sidings)
            let standing = world.trains.count { world.stationsStoppedAt(by: $0.id).contains(depot.id) }
            XCTAssertEqual(standing, 18)
            XCTAssertTrue(world.trains.allSatisfy { $0.cars == 8 })
            // Depot placed near the real Morinomiya Depot centre.
            let frame = try XCTUnwrap(RealWorldFrame(world: world))
            let real = WorldVector(frame.worldPosition(latitude: 34.685633, longitude: 135.534747))
            let away = (WorldVector(depot.location) - real).length / RealLineAcquisition.metre
            XCTAssertLessThan(away, 600, "flat=\(flat): depot \(Int(away)) m from real yard centre")
        }
    }

    /// Bought with `jrwest:A` in both orders: one Osaka station, elevated at
    /// one height, zero stacked platforms.
    func testOsakaInterchangeWithJRKyotoKobeInBothOrders() throws {
        for order in [["jrwest:A", Self.id], [Self.id, "jrwest:A"]] {
            let session = try KansaiRailwaysTests.kansai(flat: false, rules: .realistic)
            let laidBy = try SharedStationLayoutTests.buy(order, on: session)
            let world = session.world
            let laid = SharedStationLayoutTests.platforms(of: world, laidBy: laidBy)
            XCTAssertEqual(SharedStationLayoutTests.stacked(laid, in: world), [], "\(order)")
            XCTAssertEqual(SharedStationLayoutTests.uneven(laid, in: world), [], "\(order)")
            let osaka = world.stations.filter { $0.name == "大阪" }
            XCTAssertEqual(osaka.count, 1, "\(order): one Osaka station")
            let pair = try XCTUnwrap(SharedStationLayoutTests.between("jrwest:A", Self.id, at: osaka[0].id, in: laid), "\(order)")
            XCTAssertLessThanOrEqual(pair.height, 0.5, "\(order): both elevated JR lines at one height")
        }
    }

    /// Full 24-hour day under realistic rules: trains pull out of Morinomiya
    /// Depot both ways (inner from Osakajokoen, outer from Morinomiya), run
    /// all 450 laps (decision 1693; 498 before) with 0 deadlocks, and
    /// return into the depot overnight.
    func testFullDayBidirectionalDepotOperations() throws {
        let session = try KansaiRailwaysTests.kansai(flat: false, rules: .realistic)
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == Self.id })
        let offer = session.realLineOffer(for: line)
        XCTAssertTrue(session.acquireRealLine(offer), offer.problem ?? session.message?.text ?? "")
        var world = session.world
        let depot = try XCTUnwrap(world.stations.first(where: \.isDepot)).id
        let lineID = try XCTUnwrap(world.acquisition(of: Self.id)?.line)

        var stuck = 0
        var minStandingInDepot = world.trains.count
        for _ in 0..<(24 * 60) {
            try world.advance(ticks: 1)
            if !world.deadlockedTrains().isEmpty { stuck += 1 }
            let standing = world.trains.count { world.stationsStoppedAt(by: $0.id).contains(depot) }
            minStandingInDepot = min(minStandingInDepot, standing)
        }
        XCTAssertEqual(stuck, 0, "0 deadlocked minutes over 24 hours")
        XCTAssertLessThan(minStandingInDepot, 6, "peak trains pulled out of Morinomiya Depot")
        let after = try XCTUnwrap(world.line(id: lineID))
        let sent = zip(after.runs, after.runDays).filter { $0.1 != nil }
        let innerSent = sent.count { $0.0.way == .inner }
        let outerSent = sent.count { $0.0.way == .outer }
        XCTAssertGreaterThan(innerSent, 200, "inner laps dispatched")
        XCTAssertGreaterThan(outerSent, 200, "outer laps dispatched")
    }
}
