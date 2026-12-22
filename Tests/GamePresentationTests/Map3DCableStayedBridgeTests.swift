import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 873 (TW-BRIDGES) & Decision 1069 (TW-CABLE-STAYED-MORE):
/// 淡江大橋, 高屏溪斜張橋, 新北大橋, and 大直橋 on Taiwan's base map.
/// Each mast has its own silhouette and palette colours, its stays fan down
/// to the deck in chunk-consistent pieces, and no pier stands under the
/// spans the stays carry.
final class Map3DCableStayedBridgeTests: XCTestCase {
    private typealias Bridge = Map3DSuspensionBridge

    private static let tiles = Result {
        try BaseMapTiles(data: Data(contentsOf: Map3DTrenchTests.root.appendingPathComponent("RailwayGameApp/Resources/BaseMap/taiwan.pmtiles"),
                                    options: .alwaysMapped))
    }

    /// A game centred at `bridge`'s mast, a scene `reach` metres round the
    /// point `station` metres along `bridge` from its mast, with the app's
    /// base map when `road`.
    private func scene(for target: Bridge = .danjiang, station: Float? = nil, reach: Double = 900, road: Bool = true) throws -> (builder: Map3DScene.Builder, bridge: Bridge.Placed) {
        let mast = target.towers[0]
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: mast.latitude, longitudeDegrees: mast.longitude)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let origin = frame.worldPosition(latitude: mast.latitude, longitude: mast.longitude)
        let placed = try XCTUnwrap(target.placed(frame: frame, origin: origin))
        let atStation = station ?? (placed.hung.lowerBound + placed.hung.upperBound) / 2
        let middle = placed.point(along: atStation, across: 0)
        let at = (x: origin.x + Double(middle.x) * metre, y: origin.y + Double(middle.z) * metre)
        let region = WorldRegion(minX: at.x - reach * metre, minY: at.y - reach * metre, maxX: at.x + reach * metre, maxY: at.y + reach * metre)
        var builder = Map3DScene.Builder(originX: origin.x, originY: origin.y, region: region, world: world, heights: nil)
        if road {
            _ = builder.addBaseMap(Map3DBaseMap(tiles: try Self.tiles.get(), frame: frame, region: region, originX: origin.x, originY: origin.y))
        }
        return (builder, placed)
    }

    /// The spans as published: 450 m from the mast towards 八里, 175 m
    /// behind it, both carried by the stays.
    func testTheSpansAsPublished() throws {
        let (_, bridge) = try scene(for: .danjiang, station: 137, road: false)
        XCTAssertEqual(bridge.span, 450, accuracy: 3)
        XCTAssertEqual(bridge.hung, -175...bridge.span)
        XCTAssertEqual(bridge.ends, -175...bridge.span)
        // Towards 八里: south and a little west.
        XCTAssertGreaterThan(bridge.along.z, 0.9)
        XCTAssertLessThan(bridge.along.x, 0)
    }

    /// Decision 1069: 高屏溪斜張橋 (330 m + 180 m ESE), 新北大橋 (200 m +
    /// 200 m ESE), and 大直橋 (172 m + 60 m N) spans and bearings as published.
    func testNewBridgesSpansAsPublished() throws {
        let (_, gaoping) = try scene(for: .gaoping, road: false)
        XCTAssertEqual(gaoping.span, 330, accuracy: 4)
        XCTAssertEqual(gaoping.hung, -180...gaoping.span)
        // Towards 屏東: east and south.
        XCTAssertGreaterThan(gaoping.along.x, 0.85)
        XCTAssertGreaterThan(gaoping.along.z, 0.35)

        let (_, newTaipei) = try scene(for: .newTaipei, road: false)
        XCTAssertEqual(newTaipei.span, 200, accuracy: 4)
        XCTAssertEqual(newTaipei.hung, -200...newTaipei.span)
        // Across 二重疏洪道: east and slightly south.
        XCTAssertGreaterThan(newTaipei.along.x, 0.95)

        let (_, dazhi) = try scene(for: .dazhi, road: false)
        XCTAssertEqual(dazhi.span, 172, accuracy: 4)
        XCTAssertEqual(dazhi.hung, -60...dazhi.span)
        // Across 基隆河 towards 大直: almost due north (-z).
        XCTAssertLessThan(dazhi.along.z, -0.95)
    }

    /// The stays: 27 pairs to the main span and 20 behind the mast (the
    /// owner's earlier version of the bridge), the
    /// farther anchored the higher held, each a straight line from the
    /// mast down to the deck, drawn in pieces that leave no gap.
    func testTheStaysFanFromTheMast() throws {
        let look = try XCTUnwrap(Bridge.danjiang.stays)
        let stays = look.stays
        XCTAssertEqual(stays.count, 47)
        XCTAssertEqual(stays.filter { $0.anchor > 0 }.count, 27)
        for side in [stays.filter { $0.anchor > 0 }, stays.filter { $0.anchor < 0 }] {
            for (near, far) in zip(side, side.dropFirst()) {
                XCTAssertGreaterThan(abs(far.anchor), abs(near.anchor))
                XCTAssertGreaterThan(far.hold, near.hold)
            }
        }
        XCTAssertLessThanOrEqual(try XCTUnwrap(stays.map(\.anchor).max()), 450)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(stays.map(\.anchor).min()), -175)
        XCTAssertLessThan(try XCTUnwrap(stays.map(\.hold).max()), look.top)
        for stay in stays {
            XCTAssertEqual(look.height(of: stay, at: stay.start), stay.hold)
            // Held on the face of the leg on its own side.
            let leg = look.leg(at: stay.hold)
            XCTAssertEqual(stay.start, leg.offset + leg.along, accuracy: 0.01)
            XCTAssertEqual(look.height(of: stay, at: abs(stay.anchor)), Map3DCableStays.anchorRise, accuracy: 0.01)
            XCTAssertEqual(look.across(of: stay, at: abs(stay.anchor)), look.plane.deck, accuracy: 0.01)
            let pieces = look.pieces(of: stay)
            XCTAssertEqual(pieces.first?.from, stay.start)
            XCTAssertEqual(try XCTUnwrap(pieces.last?.to), abs(stay.anchor), accuracy: 0.01)
            for (piece, next) in zip(pieces, pieces.dropFirst()) { XCTAssertEqual(piece.to, next.from) }
            XCTAssertTrue(pieces.allSatisfy { $0.to - $0.from > 5 && $0.to - $0.from < 70 }, "\(pieces)")
        }
    }

    /// Decision 1069: stays and mast profiles for 高屏溪斜張橋, 新北大橋,
    /// and 大直橋: monotonic fan, no crossing stays, gapless pieces, and
    /// distinct mast geometries.
    func testNewBridgesStaysAndMastProfiles() throws {
        let specs: [(name: String, bridge: Bridge, mainCount: Int, backCount: Int, totalHeight: Float)] = [
            ("高屏溪斜張橋", .gaoping, 14, 14, 183.5),
            ("新北大橋", .newTaipei, 13, 13, 135.75),
            ("大直橋", .dazhi, 13, 5, 70),
        ]
        for spec in specs {
            let look = try XCTUnwrap(spec.bridge.stays)
            XCTAssertEqual(look.road + look.top, spec.totalHeight, accuracy: 0.05, spec.name)
            let stays = look.stays
            XCTAssertEqual(stays.filter { $0.anchor > 0 }.count, spec.mainCount, spec.name)
            XCTAssertEqual(stays.filter { $0.anchor < 0 }.count, spec.backCount, spec.name)
            for side in [stays.filter { $0.anchor > 0 }, stays.filter { $0.anchor < 0 }] {
                for (near, far) in zip(side, side.dropFirst()) {
                    XCTAssertGreaterThan(abs(far.anchor), abs(near.anchor), spec.name)
                    XCTAssertGreaterThan(far.hold, near.hold, spec.name)
                }
            }
            for stay in stays {
                XCTAssertLessThan(stay.start, abs(stay.anchor) - 5, "\(spec.name) stay \(stay)")
                XCTAssertEqual(look.height(of: stay, at: stay.start), stay.hold, accuracy: 0.01, spec.name)
                XCTAssertEqual(look.height(of: stay, at: abs(stay.anchor)), Map3DCableStays.anchorRise, accuracy: 0.01, spec.name)
                let pieces = look.pieces(of: stay)
                XCTAssertFalse(pieces.isEmpty, spec.name)
                XCTAssertEqual(pieces.first?.from, stay.start, spec.name)
                XCTAssertEqual(try XCTUnwrap(pieces.last?.to), abs(stay.anchor), accuracy: 0.01, spec.name)
                for (piece, next) in zip(pieces, pieces.dropFirst()) { XCTAssertEqual(piece.to, next.from, spec.name) }
            }
        }
        // Inverted-Y legs converge to 0 across at the crotch.
        XCTAssertGreaterThan(Map3DCableStays.gaoping.legAcrossOffset(at: 0), 18)
        XCTAssertEqual(Map3DCableStays.gaoping.legAcrossOffset(at: 92), 0, accuracy: 0.01)
        XCTAssertGreaterThan(Map3DCableStays.newTaipei.legAcrossOffset(at: 0), 20)
        XCTAssertEqual(Map3DCableStays.newTaipei.legAcrossOffset(at: 64), 0, accuracy: 0.01)
        // Fishing-rod mast leans backward along -along.
        XCTAssertEqual(Map3DCableStays.dazhi.mastAlongOffset(at: 0), 0, accuracy: 0.01)
        XCTAssertEqual(Map3DCableStays.dazhi.mastAlongOffset(at: 60), -18, accuracy: 0.01)
    }

    /// On the map: the mast between the carriageways, 180 m over the
    /// road and down to the river; the stays down to the deck; one deck
    /// from edge to edge; nothing under the spans down to the water.
    func testOnTaiwansMap() throws {
        var (builder, bridge) = try scene(for: .danjiang, station: 137)
        let look = try XCTUnwrap(bridge.bridge.stays)
        let deck = try XCTUnwrap(builder.suspendedDeck(bridge, at: 0))
        XCTAssertGreaterThan(deck.road, 5)
        // A carriageway each side of the mast, none through it.
        XCTAssertLessThan(deck.left, -10)
        XCTAssertGreaterThan(deck.right, 10)
        // Its two legs stand apart along the bridge, each between the
        // carriageways where it passes the road.
        let leg = look.leg(at: 0)
        XCTAssertGreaterThan(leg.offset, 10)
        for station in [-leg.offset, 0, leg.offset] {
            var offset = -leg.across - 1
            while offset <= leg.across + 1 {
                let p = bridge.point(along: station, across: offset)
                let raised = builder.roadRise(at: Map3DBaseMap.Point(x: Double(p.x), z: Double(p.z)), along: (Double(bridge.along.x), Double(bridge.along.z)), onDeck: true)
                XCTAssertFalse(raised.onBridge, "a carriageway through the mast, \(station) m along, \(offset) m across")
                offset += 0.5
            }
        }
        // A road bridge all the way under the stays.
        var station = bridge.hung.lowerBound
        while station <= bridge.hung.upperBound {
            XCTAssertEqual(try XCTUnwrap(builder.suspendedDeck(bridge, at: station), "at \(station)").road, deck.road, accuracy: 2.5, "at \(station)")
            station += 25
        }
        let before = builder.meshes.values.reduce(0) { $0 + $1.indices.count }
        builder.addSuspensionBridges()
        let added = (builder.meshes.values.reduce(0) { $0 + $1.indices.count } - before) / 3
        XCTAssertGreaterThan(added, 2_000)
        XCTAssertLessThan(added, 9_000)
        XCTAssertTrue(builder.nearMeshes.isEmpty || builder.nearMeshes.values.allSatisfy { mesh in
            !mesh.vertices.contains { $0.y > deck.road + 30 }
        }, "the stays are drawn from any distance")
        let all = builder.meshes.values.flatMap(\.vertices).map { (at: bridge.station(x: $0.x, z: $0.z), y: $0.y) }
        // The mast's top, and its foot in the river.
        let mast = all.filter { abs($0.at.along) < 14 && abs($0.at.across) < 14 }.map(\.y)
        XCTAssertEqual(try XCTUnwrap(mast.max()), deck.road + look.top, accuracy: 0.5)
        XCTAssertEqual(try XCTUnwrap(all.map(\.y).max()), deck.road + look.top, accuracy: 0.5)
        XCTAssertLessThan(try XCTUnwrap(mast.min()), 4)
        // Two legs apart at the road, one at the top.
        let waist = all.filter { abs($0.y - deck.road) < 0.01 && abs($0.at.across) < 6 && abs($0.at.along) < 20 }.map { abs($0.at.along) }
        XCTAssertGreaterThan(try XCTUnwrap(waist.min()), 8, "the legs stand apart at the road")
        let crown = all.filter { abs($0.y - deck.road - look.top) < 0.01 }.map { abs($0.at.along) }
        XCTAssertLessThan(try XCTUnwrap(crown.max()), 3, "the legs are one at the top")
        // The farthest stay each way: by the road at its anchorage, both
        // planes, and half way up half way along.
        for anchor in [look.reach.main, -look.reach.back] {
            let here = try XCTUnwrap(builder.suspendedDeck(bridge, at: anchor))
            for side in [Float(-1), 1] {
                XCTAssertTrue(all.contains { abs($0.at.along - anchor) < 1 && abs($0.at.across - side * look.plane.deck) < 1 && abs($0.y - here.road - Map3DCableStays.anchorRise) < 1 },
                              "the stay anchored at \(anchor), side \(side)")
            }
        }
        let half = look.reach.main / 2
        XCTAssertTrue(all.contains { abs($0.at.along - half) < 13 && abs($0.at.across) < 5 && abs($0.y - deck.road - look.holds.upperBound / 2) < 8 })
        // One deck between the carriageways, a little under the road.
        let amid = all.filter { abs($0.at.along - 200) < 13 && abs($0.at.across) < 2 && abs($0.y - deck.road) < 0.5 }
        XCTAssertFalse(amid.isEmpty, "the deck's middle")
        XCTAssertTrue(amid.allSatisfy { $0.y < deck.road }, "under the road's top")
        // Under the spans, clear of the mast, nothing reaches down to the
        // water: no pier of the road's.
        let under = all.filter { $0.at.along > -165 && $0.at.along < bridge.span - 10 && abs($0.at.along) > 20 && abs($0.at.across) < Bridge.corridor
            && $0.y < deck.road - 8 && $0.y > 0.5 }
        XCTAssertTrue(under.isEmpty, "\(under.count) vertices under the spans")
        print("Map3DCableStayedBridgeTests: 淡江大橋 road \(deck.road) m, carriageways \(deck.left)…\(deck.right) m, \(added) triangles")
    }

    /// Decision 1069: 高屏溪斜張橋, 新北大橋, and 大直橋 on Taiwan's base map:
    /// deck continuous under all hung spans, mast reaches published height over
    /// road, unique mast silhouette verified, stays reach anchorages, and no
    /// road piers stand under the hung spans.
    func testNewBridgesOnTaiwansMap() throws {
        let cases: [(name: String, bridge: Bridge, reach: Double)] = [
            ("高屏溪斜張橋", .gaoping, 700),
            ("新北大橋", .newTaipei, 600),
            ("大直橋", .dazhi, 500),
        ]
        for entry in cases {
            var (builder, bridge) = try scene(for: entry.bridge, reach: entry.reach)
            let look = try XCTUnwrap(bridge.bridge.stays)
            let deck = try XCTUnwrap(builder.suspendedDeck(bridge, at: 0), "\(entry.name) deck at mast")
            XCTAssertGreaterThanOrEqual(deck.road, look.road - 0.5, "\(entry.name) road height")

            // Continuous road bridge under the entire hung range.
            var station = bridge.hung.lowerBound
            while station <= bridge.hung.upperBound {
                let here = try XCTUnwrap(builder.suspendedDeck(bridge, at: station), "\(entry.name) deck at \(station)")
                XCTAssertGreaterThan(here.road, 5, "\(entry.name) deck raised at \(station)")
                station += 25
            }

            let before = builder.meshes.values.reduce(0) { $0 + $1.indices.count }
            builder.addSuspensionBridges()
            let added = (builder.meshes.values.reduce(0) { $0 + $1.indices.count } - before) / 3
            XCTAssertGreaterThan(added, 500, "\(entry.name) triangles")
            XCTAssertLessThan(added, 9_000, "\(entry.name) triangles")

            let all = builder.meshes.values.flatMap(\.vertices).map { (at: bridge.station(x: $0.x, z: $0.z), y: $0.y) }
            // Mast top height over road.
            XCTAssertEqual(try XCTUnwrap(all.map(\.y).max()), deck.road + look.top, accuracy: 1.0, "\(entry.name) mast top")

            switch look.style {
            case .invertedY(_, let roadAcross, _, _):
                // Legs straddle the carriageways outside the deck at road level.
                XCTAssertLessThan(deck.right, roadAcross - 1, "\(entry.name) right carriageway clear of leg")
                XCTAssertGreaterThan(deck.left, -(roadAcross - 1), "\(entry.name) left carriageway clear of leg")
                let atRoad = all.filter { abs($0.y - deck.road) < 0.5 && abs($0.at.along) < 8 }.map { abs($0.at.across) }
                XCTAssertGreaterThan(try XCTUnwrap(atRoad.max()), roadAcross - 3, "\(entry.name) inverted-Y legs apart at road")
                let peak = all.filter { abs($0.y - deck.road - look.top) < 0.5 }.map { abs($0.at.across) }
                XCTAssertLessThan(try XCTUnwrap(peak.max()), 3, "\(entry.name) inverted-Y merged at top")
            case .fishingRod(let lean, _):
                // Peak leans backward along -along.
                let peak = all.filter { abs($0.y - deck.road - look.top) < 0.5 }.map(\.at.along)
                XCTAssertLessThan(try XCTUnwrap(peak.max()), -lean + 3, "\(entry.name) fishing-rod leans backward")
            case .twinAlong, .monopole:
                break
            }

            // Farthest stays reach their anchorages.
            for anchor in [look.reach.main, -look.reach.back] {
                let here = try XCTUnwrap(builder.suspendedDeck(bridge, at: anchor), "\(entry.name) anchor deck at \(anchor)")
                XCTAssertTrue(all.contains { abs($0.at.along - anchor) < 1.5 && abs($0.at.across) <= look.plane.deck + 1.5 && abs($0.y - here.road - Map3DCableStays.anchorRise) < 1.5 },
                              "\(entry.name) stay anchored at \(anchor)")
            }

            // No road piers standing under the hung spans clear of the mast.
            let under = all.filter {
                $0.at.along > bridge.hung.lowerBound + 15 && $0.at.along < bridge.hung.upperBound - 15
                    && abs($0.at.along) > 25 && abs($0.at.across) < 10
                    && $0.y < deck.road - 8 && $0.y > 0.5
            }
            XCTAssertTrue(under.isEmpty, "\(entry.name): \(under.count) pier vertices under hung spans")
            print("Map3DCableStayedBridgeTests: \(entry.name) road \(deck.road) m, carriageways \(deck.left)…\(deck.right) m, \(added) triangles")
        }
    }

    /// A chunk built apart draws what the whole scene does: a scene round
    /// the middle of the main span, the mast not in it, holds its stays
    /// where the whole scene draws them.
    func testASceneAmidTheSpanHoldsItsStays() throws {
        var (whole, bridge) = try scene(for: .danjiang, station: 137)
        whole.addSuspensionBridges()
        var (part, _) = try scene(for: .danjiang, station: 225, reach: 160)
        part.addSuspensionBridges()
        let road = try XCTUnwrap(whole.suspendedDeck(bridge, at: 225)).road
        func stays(_ builder: Map3DScene.Builder) -> [Float] {
            builder.meshes.values.flatMap(\.vertices).filter { $0.y > road + 3 && abs(bridge.station(x: $0.x, z: $0.z).along - 225) < 60 }
                .map { ($0.y * 100).rounded() / 100 }.sorted()
        }
        XCTAssertGreaterThan(stays(part).count, 100)
        XCTAssertEqual(stays(part), stays(whole))
        // And not the mast.
        XCTAssertLessThan(try XCTUnwrap(part.meshes.values.flatMap(\.vertices).map(\.y).max()), road + Map3DCableStays.danjiang.top - 10)
    }

    /// Without the base map's road there is no deck, so no bridge; and
    /// none of Taiwan's on Hong Kong's map, which has its own (decision
    /// 1807), as 青馬大橋 is not on Taiwan's.
    func testNoBridgeWithoutItsRoadOrOffItsMap() throws {
        var (builder, _) = try scene(for: .danjiang, station: 137, road: false)
        builder.addSuspensionBridges()
        XCTAssertTrue(builder.meshes.isEmpty)
        XCTAssertEqual(builder.suspensionBridges().map(\.bridge.towers.first?.latitude), [Bridge.danjiang.towers[0].latitude])
        let world = GameWorld.newOverseasGame(try HongKongBaseMapTests.ground())
        var hongKong = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        XCTAssertEqual(hongKong.suspensionBridges().filter { $0.bridge.stays != nil }.map(\.bridge.towers[0].latitude),
                       [Bridge.stonecutters, .tingKau].map(\.towers[0].latitude))
    }
}
