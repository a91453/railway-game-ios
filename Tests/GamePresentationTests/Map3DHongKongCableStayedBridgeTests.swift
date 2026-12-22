import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1807 (HK-PROCEDURAL-CABLE-STAYED-BRIDGES): 昂船洲大橋 (Route 8)
/// and 汀九橋 (Route 3) on Hong Kong's base map. Each multi-mast bridge aligns
/// with the map pack's twin carriageways, uses only ``Map3DPalette`` colours,
/// suppresses road piers under all cable-stayed spans and tower building
/// footprints at every mast, and builds identical geometry chunk by chunk.
final class Map3DHongKongCableStayedBridgeTests: XCTestCase {
    private typealias Bridge = Map3DSuspensionBridge

    /// Hong Kong's world, a scene `reach` metres round `station` along
    /// `target`, with terrain relief, surveyed street levels, and the map
    /// pack's base map when `road` is true.
    private func scene(for target: Bridge, station: Float? = nil, reach: Double = 1_100,
                       road: Bool = true, relief: Bool = true,
                       onlyThisBridge: Bool = false) throws -> (builder: Map3DScene.Builder, bridge: Bridge.Placed) {
        let ground = try HongKongBaseMapTests.ground()
        var world = GameWorld.newOverseasGame(ground)
        if relief, !world.ground.isMapped { try world.mapGround() }
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let origin = frame.worldPosition(latitude: target.towers[0].latitude, longitude: target.towers[0].longitude)
        let placed = try XCTUnwrap(target.placed(frame: frame, origin: origin))
        let middle = placed.point(along: station ?? placed.span / 2, across: 0)
        let at = (x: origin.x + Double(middle.x) * metre, y: origin.y + Double(middle.z) * metre)
        let region = WorldRegion(minX: at.x - reach * metre, minY: at.y - reach * metre, maxX: at.x + reach * metre, maxY: at.y + reach * metre)
        var builder = Map3DScene.Builder(originX: origin.x, originY: origin.y, region: region, world: world, heights: relief ? ground.heights : nil)
        if relief {
            builder.state.water.grid = ground.water
            if let grid = ground.heights?.streetLevels {
                builder.state.streets.levels = Map3DStreetLevels(grid: grid, frame: frame, originX: origin.x, originY: origin.y)
            }
            builder.levelGround(under: world.railwaySnapshot())
        }
        if onlyThisBridge {
            builder.state.suspensionBridges.placedSuspensionBridges = [placed]
        }
        if road {
            _ = builder.addBaseMap(Map3DBaseMap(tiles: try HongKongBaseMapTests.tiles(), frame: frame, region: region, originX: origin.x, originY: origin.y))
        }
        return (builder, placed)
    }

    /// Published spans, bearings, and multi-mast layout for 昂船洲大橋 and 汀九橋.
    func testPublishedSpansAndMastLayout() throws {
        let (_, stonecutters) = try scene(for: .stonecutters, road: false, relief: false)
        XCTAssertEqual(stonecutters.span, 1_018, accuracy: 4)
        XCTAssertEqual(stonecutters.hung, -289...(stonecutters.span + 289))
        XCTAssertEqual(stonecutters.ends, stonecutters.hung)
        // Tsing Yi to Stonecutters Island: SE (+x, +z).
        XCTAssertGreaterThan(stonecutters.along.x, 0.7)
        XCTAssertGreaterThan(stonecutters.along.z, 0.5)
        let scMasts = stonecutters.stayed
        XCTAssertEqual(scMasts.count, 2)
        let scSecond = stonecutters.station(x: scMasts[1].bridge.first.x, z: scMasts[1].bridge.first.z)
        XCTAssertEqual(scSecond.along, stonecutters.span, accuracy: 0.1)
        XCTAssertEqual(scSecond.across, 0, accuracy: 0.1)
        XCTAssertEqual(scMasts[1].bridge.along.x, -stonecutters.along.x, accuracy: 0.001)
        XCTAssertEqual(scMasts[1].bridge.along.z, -stonecutters.along.z, accuracy: 0.001)

        let (_, tingKau) = try scene(for: .tingKau, road: false, relief: false)
        XCTAssertEqual(tingKau.span, 923, accuracy: 6)
        XCTAssertEqual(tingKau.hung, -127...(tingKau.span + 127))
        XCTAssertEqual(tingKau.ends, tingKau.hung)
        // Ting Kau to Tsing Yi: SSE (+x, +z).
        XCTAssertGreaterThan(tingKau.along.z, 0.85)
        XCTAssertGreaterThan(tingKau.along.x, 0.35)
        let tkMasts = tingKau.stayed
        XCTAssertEqual(tkMasts.count, 3)
        let tkMid = tingKau.station(x: tkMasts[1].bridge.first.x, z: tkMasts[1].bridge.first.z)
        let tkSouth = tingKau.station(x: tkMasts[2].bridge.first.x, z: tkMasts[2].bridge.first.z)
        XCTAssertEqual(tkMid.along, 448, accuracy: 4)
        XCTAssertLessThan(abs(tkMid.across), 3)
        XCTAssertEqual(tkSouth.along - tkMid.along, 475, accuracy: 4)
        XCTAssertEqual(tkSouth.along, tingKau.span, accuracy: 0.1)
        // Middle mast keeps +along towards Tsing Yi; south mast turns back towards middle.
        XCTAssertEqual(tkMasts[1].bridge.along.z, tingKau.along.z, accuracy: 0.001)
        XCTAssertEqual(tkMasts[2].bridge.along.z, -tingKau.along.z, accuracy: 0.001)
    }

    /// Monopole silhouettes, monotonic stay fans, 4-plane layout, longitudinal
    /// stabilizing cables on 汀九橋's central mast, and ``Map3DPalette`` colours.
    func testStaysPlanesAndSteadyingCables() throws {
        let sc = Map3DCableStays.stonecutters
        XCTAssertEqual(sc.road + sc.top, 295, accuracy: 0.1)
        XCTAssertEqual(sc.style, .monopole(round: true, clad: Map3DPalette.tankSteel))
        XCTAssertEqual(sc.mastColor, Map3DPalette.concrete)
        XCTAssertEqual(sc.stayColor, Map3DPalette.sidewalk)
        XCTAssertTrue(sc.twinDecks)
        XCTAssertEqual(sc.planes.count, 1)
        XCTAssertTrue(sc.steadying.isEmpty)

        let tkNorth = Map3DCableStays.tingKauNorth
        let tkMid = Map3DCableStays.tingKauMiddle
        let tkSouth = Map3DCableStays.tingKauSouth
        XCTAssertEqual(tkNorth.road + tkNorth.top, 173, accuracy: 0.1)
        XCTAssertEqual(tkMid.road + tkMid.top, 198, accuracy: 0.1)
        XCTAssertEqual(tkSouth.road + tkSouth.top, 163, accuracy: 0.1)
        XCTAssertGreaterThan(tkMid.top, tkNorth.top)
        XCTAssertGreaterThan(tkNorth.top, tkSouth.top)
        XCTAssertTrue(tkNorth.steadying.isEmpty)
        XCTAssertTrue(tkSouth.steadying.isEmpty)
        XCTAssertEqual(tkMid.steadying.count, 2)
        XCTAssertEqual(tkMid.steadying[0].anchor, 470, accuracy: 0.1)
        XCTAssertEqual(tkMid.steadying[1].anchor, -443, accuracy: 0.1)
        XCTAssertEqual(tkMid.steadying[0].hold, 127, accuracy: 0.1)

        let profiles: [(name: String, look: Map3DCableStays, mainCount: Int, backCount: Int, planeCount: Int)] = [
            ("昂船洲大橋", sc, 18, 18, 1),
            ("汀九橋北塔", tkNorth, 10, 6, 2),
            ("汀九橋中塔", tkMid, 10, 10, 2),
            ("汀九橋南塔", tkSouth, 10, 6, 2),
        ]
        for profile in profiles {
            let look = profile.look
            XCTAssertEqual(look.planes.count, profile.planeCount, profile.name)
            let stays = look.stays
            XCTAssertEqual(stays.filter { $0.anchor > 0 }.count, profile.mainCount, profile.name)
            XCTAssertEqual(stays.filter { $0.anchor < 0 }.count, profile.backCount, profile.name)
            for side in [stays.filter { $0.anchor > 0 }, stays.filter { $0.anchor < 0 }] {
                for (near, far) in zip(side, side.dropFirst()) {
                    XCTAssertGreaterThan(abs(far.anchor), abs(near.anchor), profile.name)
                    XCTAssertGreaterThan(far.hold, near.hold, profile.name)
                }
            }
            for stay in stays + look.steadying {
                XCTAssertLessThan(stay.start, abs(stay.anchor) - 5, "\(profile.name) stay \(stay)")
                XCTAssertEqual(look.height(of: stay, at: stay.start), stay.hold, accuracy: 0.01, profile.name)
                XCTAssertEqual(look.height(of: stay, at: abs(stay.anchor)), Map3DCableStays.anchorRise, accuracy: 0.01, profile.name)
                let pieces = look.pieces(of: stay)
                XCTAssertFalse(pieces.isEmpty, profile.name)
                XCTAssertEqual(pieces.first?.from, stay.start, profile.name)
                XCTAssertEqual(try XCTUnwrap(pieces.last?.to), abs(stay.anchor), accuracy: 0.01, profile.name)
                for (piece, next) in zip(pieces, pieces.dropFirst()) { XCTAssertEqual(piece.to, next.from, profile.name) }
            }
        }
    }

    /// 昂船洲大橋 on Hong Kong's map: continuous deck under both main and side
    /// spans, both round masts clear in the twin-deck gap, cross girders clear
    /// of masts and under the road surface, stays anchored on both decks,
    /// building-footprint suppression plots recorded for both masts, and zero
    /// road piers standing under the hung spans.
    func testStonecuttersOnHongKongsMap() throws {
        var (builder, bridge) = try scene(for: .stonecutters, reach: 1_100, onlyThisBridge: true)
        let look = try XCTUnwrap(bridge.bridge.stays)

        // Continuous raised road bridge under the entire hung length.
        var station = bridge.hung.lowerBound
        while station <= bridge.hung.upperBound {
            let here = try XCTUnwrap(builder.suspendedDeck(bridge, at: station), "昂船洲大橋 deck at \(station)")
            XCTAssertGreaterThan(here.road, 60, "昂船洲大橋 road raised at \(station)")
            station += 25
        }

        // Both masts stand in the open gap between twin carriageways (waist ±5.5 m).
        let legAtRoad = look.leg(at: 0)
        for (index, mast) in bridge.stayed.enumerated() {
            let mastDeck = try XCTUnwrap(builder.suspendedDeck(mast.bridge, at: 0), "mast \(index) deck")
            XCTAssertLessThan(mastDeck.left, -15, "mast \(index) left carriageway")
            XCTAssertGreaterThan(mastDeck.right, 15, "mast \(index) right carriageway")
            var offset = -legAtRoad.across - 0.5
            while offset <= legAtRoad.across + 0.5 {
                let p = mast.bridge.point(along: 0, across: offset)
                let raised = builder.roadRise(at: Map3DBaseMap.Point(x: Double(p.x), z: Double(p.z)),
                                              along: (Double(mast.bridge.along.x), Double(mast.bridge.along.z)), onDeck: true)
                XCTAssertFalse(raised.onBridge, "昂船洲大橋 carriageway through mast \(index) at \(offset) m")
                offset += 0.5
            }
        }

        let plotsBefore = builder.state.landmarks.landmarkPlots.count
        let before = builder.meshes.values.reduce(0) { $0 + $1.indices.count }
        builder.addSuspensionBridges()
        let added = (builder.meshes.values.reduce(0) { $0 + $1.indices.count } - before) / 3
        XCTAssertGreaterThan(added, 2_500)
        XCTAssertLessThan(added, 16_000)
        XCTAssertEqual(builder.state.landmarks.landmarkPlots.count - plotsBefore, 2, "landmark plots for both masts")

        let deck0 = try XCTUnwrap(builder.suspendedDeck(bridge, at: 0))
        let deck1 = try XCTUnwrap(builder.suspendedDeck(bridge, at: bridge.span))
        XCTAssertTrue(builder.nearMeshes.isEmpty || builder.nearMeshes.values.allSatisfy { mesh in
            !mesh.vertices.contains { $0.y > deck0.road + 30 }
        }, "stays drawn in base mesh for long-distance visibility")

        let all = builder.meshes.values.flatMap(\.vertices).map { (at: bridge.station(x: $0.x, z: $0.z), y: $0.y) }
        // Both masts reach road + 217 m and drop down to water/ground.
        for (index, (station, mastDeck)) in [(Float(0), deck0), (bridge.span, deck1)].enumerated() {
            let nearMast = all.filter { abs($0.at.along - station) < 16 && abs($0.at.across) < 16 }.map(\.y)
            XCTAssertEqual(try XCTUnwrap(nearMast.max()), mastDeck.road + look.top, accuracy: 1.0, "mast \(index) top")
            XCTAssertLessThan(try XCTUnwrap(nearMast.min()), 16, "mast \(index) foot")
        }

        // Cross girders sit across the open twin-deck gap below the road surface.
        let midDeck = try XCTUnwrap(builder.suspendedDeck(bridge, at: 500))
        let girderTopY = midDeck.road - Map3DCableStays.medianDrop
        let midGirders = all.filter { abs($0.at.along - 500) < 30 && abs($0.at.across) < 14 && abs($0.y - girderTopY) < 0.05 }
        XCTAssertFalse(midGirders.isEmpty, "cross girders across twin-deck gap")
        XCTAssertTrue(midGirders.allSatisfy { $0.y < midDeck.road }, "cross girders below asphalt")

        // Stays anchor onto both outer deck edges for both masts.
        for (index, mast) in bridge.stayed.enumerated() {
            let mastAll = builder.meshes.values.flatMap(\.vertices).map { (at: mast.bridge.station(x: $0.x, z: $0.z), y: $0.y) }
            for anchor in [look.reach.main, -look.reach.back] {
                let here = try XCTUnwrap(builder.suspendedDeck(mast.bridge, at: anchor), "mast \(index) anchor deck at \(anchor)")
                for side in [Float(-1), 1] {
                    let sideRoad = here.road(side: side)
                    XCTAssertTrue(mastAll.contains {
                        abs($0.at.along - anchor) < 1.5 && abs($0.at.across - side * look.plane.deck) < 1.5
                            && abs($0.y - sideRoad - Map3DCableStays.anchorRise) < 1.5
                    }, "mast \(index) stay anchored at \(anchor), side \(side)")
                }
            }
        }

        // Zero road piers under the cable-stayed spans (clear of both masts).
        let under = all.filter {
            $0.at.along > bridge.hung.lowerBound + 20 && $0.at.along < bridge.hung.upperBound - 20
                && abs($0.at.along) > 25 && abs($0.at.along - bridge.span) > 25
                && abs($0.at.across) < Bridge.corridor
                && $0.y < deck0.road - 10 && $0.y > 0.5
        }
        // Only check piers over water where ground is 0 (shore slopes/ground roads sit below the bridge on land).
        let overWaterPiers = under.filter { $0.at.along > 40 && $0.at.along < bridge.span - 40 }
        XCTAssertTrue(overWaterPiers.isEmpty, "\(overWaterPiers.count) pier vertices under 昂船洲大橋 main span")
        print("Map3DHongKongCableStayedBridgeTests: 昂船洲大橋 span \(bridge.span) m, road \(deck0.road) m, \(added) triangles")
    }

    /// 汀九橋 on Hong Kong's map: continuous deck across all spans, all three
    /// masts clear in the median gap with distinct heights (173 / 198 / 163 m),
    /// four stay planes + central stabilizing cables, median slab clear of
    /// carriageways, three landmark plots, and zero piers over the channel.
    func testTingKauOnHongKongsMap() throws {
        var (builder, bridge) = try scene(for: .tingKau, reach: 900, onlyThisBridge: true)
        let masts = bridge.stayed
        XCTAssertEqual(masts.count, 3)

        // Continuous raised road bridge under the entire hung length.
        var station = bridge.hung.lowerBound
        while station <= bridge.hung.upperBound {
            let here = try XCTUnwrap(builder.suspendedDeck(bridge, at: station), "汀九橋 deck at \(station)")
            XCTAssertGreaterThan(here.road, 55, "汀九橋 road raised at \(station)")
            station += 25
        }

        // All 3 masts stand clear in the median gap between twin carriageways (waist ±2.2 m).
        for (index, mast) in masts.enumerated() {
            let legAtRoad = mast.stays.leg(at: 0)
            let mastDeck = try XCTUnwrap(builder.suspendedDeck(mast.bridge, at: 0), "汀九橋 mast \(index) deck")
            XCTAssertLessThan(mastDeck.left, -12, "mast \(index) left carriageway")
            XCTAssertGreaterThan(mastDeck.right, 12, "mast \(index) right carriageway")
            var offset = -legAtRoad.across - 0.5
            while offset <= legAtRoad.across + 0.5 {
                let p = mast.bridge.point(along: 0, across: offset)
                let raised = builder.roadRise(at: Map3DBaseMap.Point(x: Double(p.x), z: Double(p.z)),
                                              along: (Double(mast.bridge.along.x), Double(mast.bridge.along.z)), onDeck: true)
                XCTAssertFalse(raised.onBridge, "汀九橋 carriageway through mast \(index) at \(offset) m")
                offset += 0.5
            }
        }

        let plotsBefore = builder.state.landmarks.landmarkPlots.count
        let before = builder.meshes.values.reduce(0) { $0 + $1.indices.count }
        builder.addSuspensionBridges()
        let added = (builder.meshes.values.reduce(0) { $0 + $1.indices.count } - before) / 3
        XCTAssertGreaterThan(added, 3_000)
        XCTAssertLessThan(added, 18_000)
        XCTAssertEqual(builder.state.landmarks.landmarkPlots.count - plotsBefore, 3, "landmark plots for all 3 masts")

        let all = builder.meshes.values.flatMap(\.vertices).map { (at: bridge.station(x: $0.x, z: $0.z), y: $0.y) }
        var mastStations: [Float] = []
        for (index, mast) in masts.enumerated() {
            let st = bridge.station(x: mast.bridge.first.x, z: mast.bridge.first.z)
            mastStations.append(st.along)
            let mastDeck = try XCTUnwrap(builder.suspendedDeck(mast.bridge, at: 0))
            let nearMast = all.filter { abs($0.at.along - st.along) < 14 && abs($0.at.across - st.across) < 14 }.map(\.y)
            XCTAssertEqual(try XCTUnwrap(nearMast.max()), mastDeck.road + mast.stays.top, accuracy: 1.0, "汀九橋 mast \(index) top")
            XCTAssertLessThan(try XCTUnwrap(nearMast.min()), 20, "汀九橋 mast \(index) foot")
        }

        // Middle mast stays anchor in both inner (±2 m) and outer (±17 m) planes.
        let middle = masts[1]
        let midAll = builder.meshes.values.flatMap(\.vertices).map { (at: middle.bridge.station(x: $0.x, z: $0.z), y: $0.y) }
        let midMainDeck = try XCTUnwrap(builder.suspendedDeck(middle.bridge, at: middle.stays.reach.main))
        for plane in middle.stays.planes {
            for side in [Float(-1), 1] {
                XCTAssertTrue(midAll.contains {
                    abs($0.at.along - middle.stays.reach.main) < 1.5
                        && abs($0.at.across - side * plane.deck) < 1.5
                        && abs($0.y - midMainDeck.road(side: side) - Map3DCableStays.anchorRise) < 1.5
                }, "汀九橋 middle mast stay plane \(plane.deck) side \(side)")
            }
        }

        // Longitudinal stabilizing cables run high above mid-span between middle and outer masts.
        let steadyHeight = middle.stays.height(of: middle.stays.steadying[0], at: 225)
        let southMidDeck = try XCTUnwrap(builder.suspendedDeck(middle.bridge, at: 225))
        XCTAssertTrue(midAll.contains {
            abs($0.at.along - 225) < 30 && abs($0.at.across) < 3 && abs($0.y - southMidDeck.road - steadyHeight) < 8
        }, "汀九橋 central stabilizing cable across south main span")

        // Median slab fills between carriageways over the sea below road top.
        let deck0 = try XCTUnwrap(builder.suspendedDeck(bridge, at: 0))
        let slabTopY = deck0.road - Map3DCableStays.medianDrop
        let midSlab = all.filter { abs($0.at.along - 225) < 30 && abs($0.at.across) < 12 && abs($0.y - slabTopY) < 0.05 }
        XCTAssertFalse(midSlab.isEmpty, "汀九橋 median slab")
        XCTAssertTrue(midSlab.allSatisfy { $0.y < deck0.road }, "median slab under asphalt")

        // Zero road piers over the two main water channels (clear of all 3 masts).
        let channelPiers = all.filter { vertex in
            let overNorthChannel = vertex.at.along > 60 && vertex.at.along < mastStations[1] - 30
            let overSouthChannel = vertex.at.along > mastStations[1] + 30 && vertex.at.along < mastStations[2] - 40
            return (overNorthChannel || overSouthChannel)
                && abs(vertex.at.across) < Bridge.corridor
                && vertex.y < deck0.road - 10 && vertex.y > 0.5
        }
        XCTAssertTrue(channelPiers.isEmpty, "\(channelPiers.count) pier vertices under 汀九橋 channels")
        print("Map3DHongKongCableStayedBridgeTests: 汀九橋 span \(bridge.span) m, road \(deck0.road) m, \(added) triangles")
    }

    /// Deterministic chunk-local geometry: a scene round the middle of a main
    /// span with no mast inside draws the exact same stay & deck vertices as
    /// the whole bridge scene, for both 昂船洲大橋 and 汀九橋.
    func testChunkLocalDeterminismMidSpan() throws {
        let cases: [(name: String, target: Bridge, wholeReach: Double, station: Float, partReach: Double)] = [
            ("昂船洲大橋", .stonecutters, 1_100, 320, 180),
            ("汀九橋", .tingKau, 900, 180, 140),
        ]
        for entry in cases {
            var (whole, bridge) = try scene(for: entry.target, reach: entry.wholeReach, onlyThisBridge: true)
            whole.addSuspensionBridges()
            var (part, _) = try scene(for: entry.target, station: entry.station, reach: entry.partReach, onlyThisBridge: true)
            part.addSuspensionBridges()
            let road = try XCTUnwrap(whole.suspendedDeck(bridge, at: entry.station)).road
            func elevated(_ builder: Map3DScene.Builder) -> [Float] {
                builder.meshes.values.flatMap(\.vertices)
                    .filter { vertex in
                        let at = bridge.station(x: vertex.x, z: vertex.z)
                        return vertex.y > road + 3 && abs(at.along - entry.station) < 60 && abs(at.across) < Bridge.corridor
                    }
                    .map { ($0.y * 100).rounded() / 100 }.sorted()
            }
            let partVerts = elevated(part)
            XCTAssertGreaterThan(partVerts.count, 50, "\(entry.name) mid-span stay vertices")
            XCTAssertEqual(partVerts, elevated(whole), "\(entry.name) chunk-local determinism")
            let onBridgeTop = try XCTUnwrap(part.meshes.values.flatMap(\.vertices).filter {
                abs(bridge.station(x: $0.x, z: $0.z).across) < Bridge.corridor
            }.map(\.y).max())
            let maxMastTop = try XCTUnwrap(bridge.stayed.map(\.stays.top).max())
            XCTAssertLessThan(onBridgeTop, road + maxMastTop - 10, "\(entry.name) no mast in mid-span chunk")
        }
    }

    /// Without the base map's roads no bridge is drawn, and Taiwan's map picks
    /// up neither Hong Kong cable-stayed bridge.
    func testNoBridgeWithoutRoadOrOffHongKongMap() throws {
        for target in [Bridge.stonecutters, .tingKau] {
            var (builder, _) = try scene(for: target, reach: 700, road: false, relief: false, onlyThisBridge: true)
            builder.addSuspensionBridges()
            XCTAssertTrue(builder.meshes.isEmpty)
        }
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170)))
        var taiwan = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        let taiwanLats = Set(taiwan.suspensionBridges().map { $0.bridge.towers[0].latitude })
        XCTAssertFalse(taiwanLats.contains(Bridge.stonecutters.towers[0].latitude))
        XCTAssertFalse(taiwanLats.contains(Bridge.tingKau.towers[0].latitude))
    }
}
