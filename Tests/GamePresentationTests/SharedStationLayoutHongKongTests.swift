import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// SHARED-STATION-LEVEL on Hong Kong's map: Tsing Yi's and Sunny Bay's
/// interchanges in each order the airport lines are bought in.
/// A class of its own so the GamePresentation tests' parts and the
/// campaign shards can deal it apart from ``SharedStationLayoutTests``
/// (CIOPT-19: that class took 635 s of tests, more than a part can hold on
/// a slow runner); its helpers stay there.
@MainActor
final class SharedStationLayoutHongKongTests: XCTestCase {
    private typealias Layout = SharedStationLayoutTests

    /// Decision 875 (TSING-YI-LEVEL): the Airport Express and the Tung
    /// Chung Line at Tsing Yi, in the order the three are sold together
    /// (decision 862) and the two others a game may have bought them in:
    /// both lines' platforms up on the station's real viaduct (decision
    /// 462), at one height, the Airport Express's in its lane beside the
    /// Tung Chung Line's. Before, the Airport Express's stood 4.4 m over
    /// the ground (6.5 m bought second) under the Tung Chung Line's 16 m:
    /// laid 25 m beside the drawing (decision 753), it found none of the
    /// viaduct, looked for within 20 m.
    func testTsingYisTwoLinesStandOnOneViaduct() throws {
        for order in [["hkmtr:AEL", "hkmtr:TCL", "hkmtr:DRL"], ["hkmtr:TCL", "hkmtr:AEL", "hkmtr:DRL"], ["hkmtr:DRL", "hkmtr:TCL", "hkmtr:AEL"]] {
            let session = try HongKongMapTests.hongKong()
            let laidBy = try Layout.buy(order, on: session)
            let world = session.world
            let laid = Layout.platforms(of: world, laidBy: laidBy)
            XCTAssertEqual(Layout.stacked(laid, in: world), [], "\(order)")
            XCTAssertEqual(Layout.uneven(laid, in: world), [], "\(order)")
            let tsingYi = try XCTUnwrap(world.stations.first { $0.name == "青衣" }?.id)
            let pair = try XCTUnwrap(Layout.between("hkmtr:AEL", "hkmtr:TCL", at: tsingYi, in: laid), "\(order)")
            XCTAssertLessThanOrEqual(pair.height, 0.5, "\(order): the two lines' platforms at one height")
            XCTAssertGreaterThanOrEqual(pair.distance, 8, "\(order): an island's width or more between the two lines")
            let over = Layout.overGround(tsingYi, in: world)
            XCTAssertEqual(over.count, 4, "\(order): two platforms of each line")
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(over.min()), 10, "\(order): every platform up on the viaduct")
        }
    }

    /// Decision 753 (later, LANE-SHARED-ISLAND): the Airport Express and
    /// the Tung Chung Line at Tsing Yi, the Disneyland Resort Line and the
    /// Tung Chung Line at Sunny Bay, are each one station of one island
    /// between the two lines, as the real cross-platform interchanges
    /// are: the two lines' nearest tracks an island's width apart (8 to
    /// 15 m), and the 3D map draws an island platform of each line there
    /// (``Map3DScene/Builder/addPlatforms(_:)``, what it actually draws).
    /// Before, they stood 20 m and 35 m apart, two stations side by side:
    /// the lanes (decision 753) held the lines 25 m and 45 m off the Tung
    /// Chung Line's drawing at their shared stations too, and the Airport
    /// Express ran between the Tung Chung Line and the Disneyland Resort
    /// Line at Sunny Bay (it now keeps to the other side, as the real one
    /// passes through the middle of the station, not on the Disneyland
    /// side).
    func testTheAirportLinesShareAnIslandAtTsingYiAndSunnyBay() throws {
        for order in [["hkmtr:TCL", "hkmtr:AEL", "hkmtr:DRL"], ["hkmtr:DRL", "hkmtr:TCL", "hkmtr:AEL"]] {
            let session = try HongKongMapTests.hongKong()
            let laidBy = try Layout.buy(order, on: session)
            let world = session.world
            let laid = Layout.platforms(of: world, laidBy: laidBy)
            XCTAssertEqual(Layout.stacked(laid, in: world), [], "\(order)")
            XCTAssertEqual(Layout.uneven(laid, in: world), [], "\(order)")
            // The Tung Chung Line laid before the Airport Express, now on
            // its north side, keeps its depot north of both.
            let tungChung = try XCTUnwrap(world.acquisition(of: "hkmtr:TCL")?.line.flatMap { world.line(id: $0) })
            XCTAssertEqual(tungChung.depots.compactMap { world.station(id: $0)?.name }, ["小蠔灣車廠"], "\(order)")
            let lineOf = Dictionary(laidBy.map { ($0.key.edge, $0.value) }, uniquingKeysWith: { first, _ in first })
            let snapshot = world.railwaySnapshot()
            for (name, ids) in [("青衣", ["hkmtr:AEL", "hkmtr:TCL"]), ("欣澳", ["hkmtr:DRL", "hkmtr:TCL"])] {
                let station = try XCTUnwrap(world.stations.first { $0.name == name }, name)
                let pair = try XCTUnwrap(Layout.between(ids[0], ids[1], at: station.id, in: laid), "\(order): \(name)")
                XCTAssertGreaterThanOrEqual(pair.distance, 8, "\(order): \(name): an island's width between the two lines")
                XCTAssertLessThanOrEqual(pair.distance, 15, "\(order): \(name): one island, within the 3D map's pairing")
                let frame = Map3DScene.frame(world: world, focus: (x: Double(station.location.x), y: Double(station.location.y)))
                var builder = Map3DScene.Builder(originX: frame.originX, originY: frame.originY, region: frame.region, world: world)
                _ = builder.addTrack(snapshot)
                builder.addPlatforms(snapshot)
                let islands = builder.state.platforms.laidPlatforms.filter { $0.station == station.id && $0.island }.compactMap { $0.edge.flatMap { lineOf[$0] } }
                XCTAssertEqual(Set(islands), Set(ids), "\(order): \(name): an island platform of each line, facing each other")
            }
        }
    }
}
