import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2445: the author, 2026-12-30: at the south end of Taichung's
/// high-speed station the turnouts and sidings stood out as dark ballast,
/// cut off square, on the viaduct's pale deck. The track no line runs on
/// takes the kind of the track it is joined to.
final class HighSpeedTurnoutSlabTests: XCTestCase {
    private static let metre = Double(WorldCoordinate.unitsPerMetre)

    // MARK: The bought High Speed Rail

    /// Every piece of the bought line a viaduct or a bridge carries, every
    /// station's platform tracks and every track but the depots' yards on
    /// the ground is a slab.
    func testTheWholeBoughtLineIsASlabButItsYards() throws {
        let world = try HighSpeedDemoTests.built.get().world, network = world.network
        let kinds = Map3DTrackKind.edges(in: world)
        let others = network.edges.filter { kinds[$0.id] != .slab }
        XCTAssertEqual(Set(others.compactMap { kinds[$0.id] }), [], "nothing but slab and ballast")
        XCTAssertEqual(others.filter { !$0.sectionSpans.allSatisfy(\.kind.isGroundLevel) }.map(\.id), [], "ballast on a viaduct or in a tunnel")
        for station in world.stations {
            let platforms = network.platforms(of: station.id)
            XCTAssertFalse(platforms.isEmpty, station.name)
            guard !station.isDepot else { continue }
            XCTAssertEqual(platforms.filter { kinds[$0.edge] != .slab }.map(\.edge), [], station.name)
        }
        // The yards' ballast is by the depots.
        let depots = world.stations.filter(\.isDepot).map { WorldVector($0.location) }
        for edge in others {
            let node = try XCTUnwrap(network.node(edge.from))
            let away = depots.map { ($0 - WorldVector(x: Double(node.position.x), y: Double(node.position.y))).length / Self.metre }.min() ?? .infinity
            XCTAssertLessThan(away, 3_000, "ballast \(away) m from any depot")
        }
        print("DECISION-2445 the bought High Speed Rail: \(network.edges.count) edges, \(network.edges.count - others.count) slab, \(others.count) ballast, all of a yard on the ground")
    }

    /// As drawn round each station: no piece of the high-speed viaduct lies
    /// without its slab, so none gets the dark strip; at Taichung no ballast
    /// is drawn at all.
    func testNoStationsViaductHasADarkStrip() throws {
        let world = try HighSpeedDemoTests.built.get().world, snapshot = world.railwaySnapshot(), shared = Map3DSharedBuild()
        var raised = 0
        for station in world.stations {
            let x = Double(station.location.x), y = Double(station.location.y), reach = 600 * Self.metre
            var builder = Map3DScene.Builder(originX: x, originY: y, region: WorldRegion(minX: x - reach, minY: y - reach, maxX: x + reach, maxY: y + reach),
                                             world: world, heights: HighSpeedDemoTests.heights)
            builder.shared = shared
            _ = builder.addTrack(snapshot)
            let pieces = builder.state.elevated.viaducts.pieces.filter { $0.viaduct == .highSpeed }
            XCTAssertEqual(pieces.filter { !$0.hasTrackSlab }.count, 0, "\(station.name): of \(pieces.count)")
            raised += pieces.count
            guard station.name == "Taichung" else { continue }
            XCTAssertGreaterThan(pieces.count, 40, "its six tracks and their turnouts")
            builder.addViaducts()
            for (detail, meshes) in [("far", builder.meshes), ("near", builder.nearMeshes)] {
                XCTAssertEqual(meshes.values.flatMap(\.vertices).filter { $0.color == Map3DPalette.ballast }.count, 0, detail)
            }
        }
        XCTAssertGreaterThan(raised, 200)
    }

    /// Not bought, the real line's own tracks at Taichung are a slab too;
    /// only a yard's on the ground is ballast.
    func testTheRealLineNotBoughtIsASlab() throws {
        let place = Map3DTaichungHSRStation.registration, tracks = try XCTUnwrap(Map3DRealTracksTests.tracks)
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: place.latitude, longitudeDegrees: place.longitude))
        let world = GameWorld.newGame(anchor: anchor, land: []), frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: place.latitude, longitude: place.longitude), reach = 600 * Self.metre
        var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach),
                                         world: world, heights: HighSpeedDemoTests.heights)
        _ = builder.realTracks(tracks, systems: ["thsr_sched"], frame: frame, clearOf: Map3DRealTrains.PlayerTrack([]))
        let pieces = builder.state.elevated.viaducts.pieces
        XCTAssertGreaterThan(pieces.count, 10)
        XCTAssertTrue(pieces.allSatisfy { $0.viaduct == .highSpeed && $0.hasTrackSlab })
        builder.addViaducts()
        XCTAssertFalse(builder.nearMeshes.values.contains { $0.vertices.contains { $0.color == Map3DPalette.ballast } })

        for kind in TrackSectionKind.allCases {
            XCTAssertEqual(Map3DScene.Builder.realTrackKind(.highSpeed, on: kind), .slab)
            XCTAssertEqual(Map3DScene.Builder.realTrackKind(.highSpeed, on: kind, isService: true), kind.isGroundLevel ? .ballast : .slab)
            XCTAssertEqual(Map3DScene.Builder.realTrackKind(.railway, on: kind), .ballast)
            XCTAssertEqual(Map3DScene.Builder.realTrackKind(.metro, on: kind), .ballast)
        }
    }

    // MARK: Every kind

    private struct Laid {
        var world: GameWorld
        var line: LineID
        var crossover: TrackEdgeID, siding: TrackEdgeID, link: TrackEdgeID, beyond: TrackEdgeID
        var far: [StationID]
    }

    /// A line of `type` along two stations, with a crossover's worth of
    /// track between two points of it, a siding off its end, and past the
    /// siding a link to another stretch with two stations of its own.
    private func laid(_ type: TrainType) throws -> Laid {
        var world = GameWorld(bounds: try WorldBounds(width: 131_072, height: 32_768), economy: GameEconomy(balance: 1_000_000_000, costs: testCosts),
                              clock: GameClock(now: GameTime(minutes: 600), speed: .paused))
        func node(_ x: Int64, _ y: Int64 = 8_192) throws -> TrackNodeID { try world.buildTrackNode(at: WorldCoordinate(x: x, y: y)) }
        let gauge = type.gauge.map { TrackGauge($0.rail, loading: $0.loading) }
        let nodes = [try node(1_024), try node(8_192), try node(16_384), try node(24_576), try node(32_768), try node(40_960), try node(65_536)]
        var edges: [TrackEdgeID] = []
        for (a, b) in zip(nodes, nodes.dropFirst()) { edges.append(try world.buildTrackEdge(from: a, to: b, gauge: gauge)) }
        // Round the third edge, from its start to its end.
        let round = [try node(18_432, 9_216), try node(22_528, 9_216)]
        let loop = [try world.buildTrackEdge(from: nodes[2], to: round[0], gauge: gauge), try world.buildTrackEdge(from: round[0], to: round[1], gauge: gauge),
                    try world.buildTrackEdge(from: round[1], to: nodes[3], gauge: gauge)]
        func station(_ name: String, _ x: Int64, on edge: TrackEdgeID, from start: Int64) throws -> StationID {
            let id = try world.buildStation(named: name, at: PlanPoint(x: x, y: 8_704)).id
            try world.addTrackPlatform(id, on: edge, from: start, to: start + 4_096)
            return id
        }
        let west = try station("West", 4_096, on: edges[0], from: 1_024), east = try station("East", 28_672, on: edges[3], from: 2_048)
        let far = [try station("Far", 44_032, on: edges[5], from: 1_024), try station("End", 60_416, on: edges[5], from: 17_408)]
        let line = try world.createLine(named: "Line", stops: [west, east]).id
        try world.assignTrain(try world.purchaseTrain(named: "One", as: type).id, to: line)
        return Laid(world: world, line: line, crossover: loop[1], siding: loop[0], link: edges[4], beyond: edges[5], far: far)
    }

    /// The loop and the track past the end take the kind of the line's own,
    /// whichever it is.
    func testTheTrackNoLineRunsOnTakesTheKindItIsJoinedTo() throws {
        for (type, kind) in [(TrainType.highSpeed, Map3DTrackKind.slab), (.a, .thirdRail), (.apm, .rubber), (.c, .embedded)] {
            let laid = try laid(type), kinds = Map3DTrackKind.edges(in: laid.world)
            XCTAssertEqual(Set(kinds.values), [kind], "\(kind)")
            XCTAssertEqual(laid.world.network.edges.filter { kinds[$0.id] == nil }.map(\.id), [], "\(kind)")
            // And as drawn: no overhead line over a third rail's crossover.
            let (region, originX, originY) = Map3DScene.frame(world: laid.world, focus: nil)
            var builder = Map3DScene.Builder(originX: originX, originY: originY, region: region, world: laid.world, heights: nil)
            _ = builder.addTrack(laid.world.railwaySnapshot())
            XCTAssertGreaterThan(builder.state.track.trackLines.count, 5, "\(kind)")
            XCTAssertEqual(builder.state.track.guidedTrackLines.count, kind.hasOverheadLine ? 0 : builder.state.track.trackLines.count, "\(kind)")
        }
        let rail = try laid(.emu3000)
        XCTAssertEqual(Map3DTrackKind.edges(in: rail.world), [:])
    }

    /// Up to where another line's track begins: its own stays its own, with
    /// a train or none, and a link between two kinds stays ballast.
    func testItStopsAtAnotherLinesTrack() throws {
        for train in [TrainType.emu3000, nil] as [TrainType?] {
            var laid = try laid(.a)
            let other = try laid.world.createLine(named: "Other", stops: laid.far).id
            if let train { try laid.world.assignTrain(try laid.world.purchaseTrain(named: "Two", as: train).id, to: other) }
            let kinds = Map3DTrackKind.edges(in: laid.world)
            XCTAssertNil(kinds[laid.beyond], "\(String(describing: train))")
            XCTAssertNil(kinds[laid.link], "\(String(describing: train)): between the two lines")
            XCTAssertEqual(kinds[laid.crossover], .thirdRail)
            XCTAssertEqual(kinds[laid.siding], .thirdRail)
        }
        var two = try laid(.a)
        let other = try two.world.createLine(named: "Other", stops: two.far).id
        try two.world.assignTrain(try two.world.purchaseTrain(named: "Two", as: .apm).id, to: other)
        let kinds = Map3DTrackKind.edges(in: two.world)
        XCTAssertEqual(kinds[two.beyond], .rubber)
        XCTAssertNil(kinds[two.link], "between a third rail's track and a rubber-tyred one")
        XCTAssertEqual(kinds[two.crossover], .thirdRail)
    }

    /// Decision 2468: a street tram's depot keeps its ballast though part
    /// of a siding is off the ground (浦上車庫's, over a road), where a
    /// platform beside street track would be a tram stop in the air; a
    /// metro's takes the slab of the line's viaduct there, as before.
    func testATramsYardPartlyOffTheGroundIsOnBallast() throws {
        for (type, kind) in [(TrainType.c, nil), (.a, .thirdRail)] as [(TrainType, Map3DTrackKind?)] {
            var world = GameWorld(bounds: try WorldBounds(width: 65_536, height: 65_536), economy: GameEconomy(balance: 1_000_000_000, costs: testCosts),
                                  clock: GameClock(now: GameTime(minutes: 600), speed: .paused))
            // The ground falls away from 6 m to 0 half way along the siding.
            let side = GroundBlock.side
            try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: (0..<(side * side)).map { $0 % side < 11 ? 6 : 0 }))])
            let u = WorldCoordinate.unitsPerMetre
            let nodes = try [100, 500, 900].map { try world.buildTrackNode(at: WorldCoordinate(x: $0 * u, y: 512 * u, z: 9 * u)) }
            let gauge = type.gauge.map { TrackGauge($0.rail, loading: $0.loading) }
            let own = try world.buildTrackEdge(from: nodes[0], to: nodes[1], structure: .automatic, gauge: gauge)
            let siding = try world.buildTrackEdge(from: nodes[1], to: nodes[2], structure: .automatic, gauge: gauge)
            func station(_ name: String, at x: Int64, on edge: TrackEdgeID, from start: Int64) throws -> StationID {
                let id = try world.buildStation(named: name, at: PlanPoint(x: x * u, y: 520 * u)).id
                try world.addTrackPlatform(id, on: edge, from: start * u, to: (start + 64) * u)
                return id
            }
            let stops = [try station("West", at: 150, on: own, from: 16), try station("East", at: 430, on: own, from: 300)]
            let depot = try station("Depot", at: 600, on: siding, from: 50)
            try world.setStationDepot(depot, to: true)
            let line = try world.createLine(named: "Line", stops: stops).id
            try world.assignTrain(try world.purchaseTrain(named: "One", as: type).id, to: line)
            let spans = try XCTUnwrap(world.network.edge(siding)).sectionSpans.map(\.kind.isGroundLevel)
            XCTAssertEqual(Set(spans), [true, false], "\(type): on the ground, then off it")
            let kinds = Map3DTrackKind.edges(in: world)
            XCTAssertEqual(kinds[own], type == .c ? .embedded : .thirdRail)
            XCTAssertEqual(kinds[siding], kind, "\(type)")
        }
    }
}
