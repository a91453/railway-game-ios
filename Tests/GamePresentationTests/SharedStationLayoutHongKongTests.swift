import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// SHARED-STATION-LEVEL on Hong Kong's map: Tsing Yi's viaduct in each
/// order the airport lines are bought in.
/// A class of its own so the GamePresentation tests' parts and the
/// campaign shards can deal it apart from ``SharedStationLayoutTests``
/// (CIOPT-19: that class took 635 s of tests, more than a part can hold on
/// a slow runner); its helpers stay there. The airport lines' shared
/// islands are ``SharedStationLayoutAirportLinesTests`` since CIOPT-20.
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
}
