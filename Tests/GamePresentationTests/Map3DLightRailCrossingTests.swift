import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1901: where a road crosses a light rail's or a street tram's
/// track there are no barriers, no warning post, no flashing lamps and no
/// bells, only the paint on the road; a railway's level crossing keeps all
/// of them.
final class Map3DLightRailCrossingTests: XCTestCase {
    /// The systems on sale and on the map whose lines run in the street or
    /// across it with no barriers: Kaohsiung's Circular Light Rail, Danhai,
    /// Ankeng, and the trams of Kumamoto, Nagasaki and Kagoshima.
    private static let lightRails = ["krtc:C", "ntdlrt:VG", "ntalrt:K", "kumamotocity:A", "nagasakitram:1", "kagoshimatram:2"]
    private static let railways = ["tra:PINGXI", "jrkyushu:HH", "krtc:R", "trtc:BL", "afr:ALISHAN"]

    private static let bounds = Map3DBaseMap.Bounds(minX: 0, minZ: 0, maxX: 1_024, maxZ: 1_024)
    private let gateColours: Set<UInt32> = [Map3DScene.Builder.barrierYellow, Map3DScene.Builder.barrierRed]

    private func road(_ points: [(Double, Double)], kind: Map3DBaseMap.RoadKind = .secondary) -> Map3DBaseMap.Road {
        Map3DBaseMap.Road(kind: kind, isRamp: false, points: points.map { Map3DBaseMap.Point(x: $0.0, z: $0.1) }, bounds: Self.bounds)
    }

    /// A flat world 1,024 m square; with `type`, a line along z 512 m from
    /// x 100 m to 900 m and a train of it.
    private func flatWorld(_ type: TrainType? = nil, anchor: GeoAnchor? = nil) throws -> GameWorld {
        var world = GameWorld(bounds: try WorldBounds(width: 65_536, height: 65_536), economy: GameEconomy(balance: 100_000_000, costs: testCosts),
                              clock: GameClock(now: GameTime(minutes: 600), speed: .x10))
        if let anchor { world.setGeoAnchor(anchor) }
        guard let type else { return world }
        let u = WorldCoordinate.unitsPerMetre
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 100 * u, y: 512 * u)), b = try world.buildTrackNode(at: WorldCoordinate(x: 900 * u, y: 512 * u))
        let edge = try world.buildTrackEdge(from: a, to: b)
        let west = try world.buildStation(named: "West", at: PlanPoint(x: 150 * u, y: 520 * u)).id
        let east = try world.buildStation(named: "East", at: PlanPoint(x: 850 * u, y: 520 * u)).id
        try world.addTrackPlatform(west, on: edge, from: 16 * u, to: 116 * u)
        try world.addTrackPlatform(east, on: edge, from: 684 * u, to: 784 * u)
        let line = try world.createLine(named: "Line", stops: [west, east]).id
        try world.assignTrain(try world.purchaseTrain(named: "One", as: type).id, to: line)
        return world
    }

    /// `world` and its track with `roads`, as the scene of a real map lays
    /// them; `prepare` before the level crossings.
    private func built(_ world: GameWorld, roads: [Map3DBaseMap.Road], prepare: (inout Map3DScene.Builder) -> Void = { _ in }) -> Map3DScene.Builder {
        let snapshot = world.railwaySnapshot()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        let map = Map3DBaseMap(roads: roads)
        builder.state.roadBed = builder.roadBed(of: map)
        builder.suppressEmbeddedTrenchesOnRoads()
        builder.addGround()
        _ = builder.addBaseMap(map)
        _ = builder.addTrack(snapshot)
        prepare(&builder)
        builder.addRealLevelCrossings()
        return builder
    }

    /// Every colour drawn: the meshes', and (decision 1912) those of the
    /// warning posts and relay cabinets, which are instances.
    private func colours(_ builder: Map3DScene.Builder) -> Set<UInt32> {
        var colours = Set((Array(builder.meshes.values) + Array(builder.nearMeshes.values)).flatMap(\.vertices).map(\.color))
        for (unit, count) in kit(builder.props.values.joined()) where count > 0 {
            colours.formUnion(Map3DCrossingGate.model(unit)?.vertices.map(\.color) ?? [])
        }
        return colours
    }

    /// How many of each of the crossing kit's models are among `props`.
    private func kit(_ props: some Sequence<Map3DInstance>) -> [Map3DCrossingGate.Unit: Int] {
        let units = Dictionary(uniqueKeysWithValues: Map3DScene.Builder.crossingGateModels.map { ($0.value, $0.key) })
        return props.reduce(into: [:]) { counts, prop in
            if let unit = units[prop.model] { counts[unit, default: 0] += 1 }
        }
    }

    /// `crossings` with a train of every speed and place on their track:
    /// no booms, no lamps, no bells.
    private func assertSilent(_ crossings: [Map3DLevelCrossing], _ message: String) {
        let pack = Map3DModelPack.standard, budget = Map3DMicroAnim.budget(quality: .saving, lowPower: false, heat: .nominal, tier: .higher)
        for crossing in crossings {
            for distance: Float in [-60, -20, 0, 10] {
                var head = Map3DTrains.Head(train: TrainID(rawValue: 1), point: crossing.point, forward: crossing.trackWay)
                head.middle = crossing.point + crossing.trackWay * distance
                (head.length, head.speed) = (30, 10)
                var frame = Map3DTrains.Frame()
                frame.heads = [head]
                Map3DCrossingBooms.add(to: &frame, crossings: [crossing], pack: pack, eye: crossing.point + Map3DPoint(0, 15, 20), second: 0.1,
                                       lit: true, budget: budget)
                XCTAssertTrue(frame.instances.isEmpty, "\(message): a boom")
                XCTAssertTrue(frame.lamps.isEmpty, "\(message): a flashing lamp")
                XCTAssertFalse(Map3DCrossingBooms.crossingState(crossing, heads: [head]).bells, "\(message): bells")
            }
        }
    }

    // MARK: Which lines

    func testWhichRealLinesAreLightRails() {
        for line in Self.lightRails { XCTAssertTrue(Map3DTrackKind.isLightRail(realLine: line), line) }
        for line in Self.railways { XCTAssertFalse(Map3DTrackKind.isLightRail(realLine: line), line) }
    }

    // MARK: Real lines not bought

    /// A real line's track along the ground, 1.4 km across a road: a light
    /// rail's crossing has nothing but paint, a railway's its barriers. On
    /// Japan's map the paint is the white stop lines alone (decision 1960).
    func testARealLightRailsCrossingHasNoBarriersAndARealRailwaysHas() throws {
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 32.8, longitudeDegrees: 130.7)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world)), metre = Double(WorldCoordinate.unitsPerMetre)
        let origin = frame.worldPosition(latitude: 32.8, longitude: 130.7)
        let box = Map3DBaseMap.Bounds(minX: -600, minZ: -600, maxX: 600, maxZ: 600)
        let street = Map3DBaseMap.Road(kind: .secondary, isRamp: false, points: [Map3DBaseMap.Point(x: 0, z: -300), Map3DBaseMap.Point(x: 0, z: 300)],
                                       bounds: box)
        let stretch = stride(from: -400.0, through: 400, by: 50).map { x in
            (point: WorldVector(x: origin.x + x * metre, y: origin.y), km: (x + 400) / 1_000)
        }
        func crossing(of system: String) throws -> (crossings: [Map3DLevelCrossing], colours: Set<UInt32>) {
            var builder = Map3DScene.Builder(originX: origin.x, originY: origin.y,
                                             region: WorldRegion(minX: origin.x - 600 * metre, minY: origin.y - 600 * metre,
                                                                 maxX: origin.x + 600 * metre, maxY: origin.y + 600 * metre), world: world)
            let map = Map3DBaseMap(roads: [street])
            builder.state.roadBed = builder.roadBed(of: map)
            builder.addGround()
            _ = builder.addBaseMap(map)
            _ = try XCTUnwrap(builder.realTrack(.init(points: stretch, core: 0...0.8), system: system, structures: nil, frame: frame,
                                                clearOf: Map3DRealTrains.PlayerTrack([])))
            builder.addRealLevelCrossings()
            return (builder.state.streets.crossings, colours(builder))
        }
        for system in Set(Self.lightRails.map { String($0.prefix { $0 != ":" }) }).sorted() {
            let (crossings, colours) = try crossing(of: system)
            XCTAssertEqual(crossings.count, 1, system)
            XCTAssertTrue(crossings.allSatisfy { $0.isLightRail && $0.isFlush && $0.gateFeet.isEmpty }, system)
            XCTAssertTrue(colours.isDisjoint(with: gateColours), "\(system): a barrier's post")
            XCTAssertTrue(colours.contains(Map3DScene.Builder.stopWhite), "\(system): the paint")
            XCTAssertFalse(colours.contains(Map3DPalette.crossingHatch), "\(system): Taiwan's hatching")
            assertSilent(crossings, system)
        }
        for system in ["tra_sched", "jrkyushu", "jrwest"] {
            let (crossings, colours) = try crossing(of: system)
            XCTAssertEqual(crossings.count, 1, system)
            XCTAssertTrue(crossings.allSatisfy { !$0.isLightRail && !$0.isFlush && $0.gateFeet.map(\.end) == [-1, 1] }, system)
            XCTAssertTrue(colours.isSuperset(of: gateColours), system)
        }
    }

    // MARK: The player's track

    /// A tram of the player's own across a street: open, its paint on the
    /// street, whose traffic does not climb anything; a railway's as ever.
    func testThePlayersTramCrossingIsOpenAndItsRailwaysIsNot() throws {
        let street = road([(500, 300), (500, 724)])
        let tram = built(try flatWorld(.c), roads: [street])
        let crossing = try XCTUnwrap(tram.state.streets.crossings.first)
        XCTAssertEqual(tram.state.streets.crossings.count, 1)
        XCTAssertTrue(crossing.isLightRail && crossing.isFlush && crossing.gateFeet.isEmpty)
        XCTAssertTrue(colours(tram).isDisjoint(with: gateColours))
        assertSilent([crossing], "the player's tram")
        let surface = Map3DScene.Builder.lift(of: .secondary)
        let paint = Array(tram.nearMeshes.values).flatMap(\.vertices).filter { $0.color == Map3DPalette.crossingHatch }
        XCTAssertFalse(paint.isEmpty, "the street keeps its paint")
        XCTAssertTrue(paint.allSatisfy { abs($0.y - surface - Map3DLevelCrossingDeck.paintLift) < 0.01 }, "on the street's surface")
        XCTAssertTrue(paint.allSatisfy { abs($0.z - 512) > 1.5 }, "clear of the rails")
        let lanes = tram.streetLife.lanes.flatMap(\.path.points).filter { abs($0.x - 500) < 1 }
        XCTAssertFalse(lanes.isEmpty)
        XCTAssertTrue(lanes.allSatisfy { $0.y < surface + 0.05 }, "the traffic drives level over the rails")

        let railway = built(try flatWorld(.emu3000), roads: [street])
        let gated = try XCTUnwrap(railway.state.streets.crossings.first)
        XCTAssertFalse(gated.isLightRail || gated.isFlush)
        XCTAssertEqual(gated.gateFeet.map(\.end), [-1, 1])
        XCTAssertTrue(colours(railway).isSuperset(of: gateColours))
    }

    /// A tram along a street has no stop lines painted across that street
    /// where another crosses it: the junction has its own.
    func testATramAlongAStreetPaintsNoStopLinesInIt() throws {
        func stopLines(_ roads: [Map3DBaseMap.Road]) throws -> Int {
            var builder = built(try flatWorld(.c), roads: roads)
            let crossing = try XCTUnwrap(builder.state.streets.crossings.first { abs($0.along.z) > 0.9 })
            (builder.meshes, builder.nearMeshes) = ([:], [:])
            builder.addLevelCrossing(crossing)
            return builder.nearMeshes.values.flatMap(\.vertices).filter { $0.color == Map3DScene.Builder.stopWhite }.count
        }
        let side = road([(500, 300), (500, 724)], kind: .minor)
        XCTAssertGreaterThan(try stopLines([side]), 0)
        // Wide enough that both would lie in its lanes.
        XCTAssertLessThan(try stopLines([side, road([(100, 503), (900, 503)], kind: .trunk), road([(100, 521), (900, 521)], kind: .trunk)]),
                          try stopLines([side]))
    }

    /// A railway beside a tram on the same deck keeps its barriers.
    func testARailwayBesideATramKeepsItsBarriers() throws {
        let rail = Map3DScene.railLift
        let builder = built(try flatWorld(.c), roads: [road([(500, 300), (500, 724)])]) { builder in
            builder.state.realTrains.realSurfaceLines = [[Map3DPoint(100, rail, 517), Map3DPoint(900, rail, 517)]]
        }
        let crossing = try XCTUnwrap(builder.state.streets.crossings.first)
        XCTAssertEqual(builder.state.streets.crossings.count, 1)
        XCTAssertFalse(crossing.isLightRail)
        XCTAssertEqual(crossing.gateFeet.map(\.end), [-1, 1])
    }

    /// The depot's track of a tram, which no train is timetabled over, is
    /// the tram's; track a railway's trains call on too is not.
    func testTheTrackJoinedToATramsIsTheTrams() throws {
        var world = try flatWorld(.c)
        let u = WorldCoordinate.unitsPerMetre
        let line = try XCTUnwrap(world.network.edges.first)
        let end = try world.buildTrackNode(at: WorldCoordinate(x: 1_000 * u, y: 512 * u))
        let lead = try world.buildTrackEdge(from: line.to, to: end)
        func lightRail(_ world: GameWorld) -> Set<TrackEdgeID> {
            Map3DTrackKind.lightRailEdges(in: world, kinds: Map3DTrackKind.edges(in: world))
        }
        XCTAssertEqual(Map3DTrackKind.edges(in: world)[lead], .embedded, "drawn as the tram's own: decision 2445")
        XCTAssertEqual(lightRail(world), [line.id, lead])
        XCTAssertEqual(lightRail(try flatWorld(.emu3000)), [])
        XCTAssertEqual(lightRail(try flatWorld(.a)), [])

        let far = try world.buildTrackNode(at: WorldCoordinate(x: 1_000 * u, y: 1_000 * u)), last = try world.buildTrackNode(at: WorldCoordinate(x: 200 * u, y: 1_000 * u))
        let own = try world.buildTrackEdge(from: far, to: last)
        let north = try world.buildStation(named: "North", at: PlanPoint(x: 900 * u, y: 1_008 * u)).id
        let south = try world.buildStation(named: "South", at: PlanPoint(x: 300 * u, y: 1_008 * u)).id
        try world.addTrackPlatform(north, on: own, from: 16 * u, to: 116 * u)
        try world.addTrackPlatform(south, on: own, from: 600 * u, to: 700 * u)
        let other = try world.createLine(named: "Other", stops: [north, south]).id
        try world.assignTrain(try world.purchaseTrain(named: "Two", as: .emu3000).id, to: other)
        XCTAssertEqual(lightRail(world), [line.id, lead], "a railway apart from it")
        _ = try world.buildTrackEdge(from: end, to: far)
        XCTAssertEqual(lightRail(world), [line.id], "joined to a railway's")
        XCTAssertEqual(Map3DTrackKind.edges(in: world), [line.id: .embedded], "and drawn on ballast")
    }

    // MARK: A map with no base map

    /// The seeded streets of a blank map: a tram through two towns crosses
    /// them on its decks with no barriers, a railway with them.
    func testABlankMapsTramHasNoBarriers() throws {
        let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
        func scene(_ type: TrainType) throws -> Map3DScene {
            var world = try newGameLine(through: [towns[0], towns[1]])
            let line = try XCTUnwrap(world.lines.first)
            for train in line.assignedTrains { try world.unassignTrain(train) }
            try world.assignTrain(try world.purchaseTrain(named: "New", as: type).id, to: line.id)
            return Map3DScene(world: world)
        }
        let tramScene = try scene(.c), railwayScene = try scene(.emu3000)
        let tram = tramScene.levelCrossings, railway = railwayScene.levelCrossings
        // Decision 1912: no post and no cabinet by a tram's.
        XCTAssertTrue(kit(tramScene.chunks.flatMap(\.props)).isEmpty)
        let standing = kit(railwayScene.chunks.flatMap(\.props))
        XCTAssertEqual(standing[.taiwanPost], railway.count * 2)
        XCTAssertGreaterThan(standing[.relayBox] ?? 0, 0)
        XCTAssertFalse(tram.isEmpty)
        XCTAssertTrue(tram.allSatisfy { $0.isLightRail && $0.gateFeet.isEmpty })
        assertSilent(tram, "a blank map's tram")
        XCTAssertFalse(railway.isEmpty)
        XCTAssertTrue(railway.allSatisfy { !$0.isLightRail && $0.gateFeet.count == 2 })
    }

    // MARK: Taiwan Railway's official crossings

    /// An official crossing is Taiwan Railway's: never put on a light
    /// rail's track beside it, and one on its own track keeps its barriers.
    func testAnOfficialCrossingIsNeverPutOnALightRail() throws {
        let entry = try XCTUnwrap(TraOfficialCrossings.all.first { $0.name == "成功路" && $0.line == "縱貫線北段" })
        let world = try flatWorld(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: entry.latitude, longitudeDegrees: entry.longitude)))
        let rail = Map3DScene.railLift
        let tram = [[Map3DPoint(100, rail, 512), Map3DPoint(900, rail, 512)]], railway = [[Map3DPoint(100, rail, 530), Map3DPoint(900, rail, 530)]]
        let alone = built(world, roads: [road([(512, 300), (512, 724)])]) { $0.state.realTrains.realLightRailLines = tram }
        XCTAssertEqual(alone.state.streets.crossings.count, 1)
        XCTAssertTrue(alone.state.streets.crossings.allSatisfy { $0.isLightRail && $0.officialName == nil && $0.gateFeet.isEmpty })
        let both = built(world, roads: [road([(512, 300), (512, 724)])]) {
            $0.state.realTrains.realLightRailLines = tram
            $0.state.realTrains.realSurfaceLines = railway
        }
        let official = try XCTUnwrap(both.state.streets.crossings.first { $0.officialName == "成功路" })
        XCTAssertFalse(official.isLightRail)
        XCTAssertEqual(official.gateFeet.map(\.end), [-1, 1])
        XCTAssertEqual(both.state.streets.crossings.filter(\.isLightRail).count, 1)
        XCTAssertEqual(both.state.streets.crossings.count, 2)
    }

    // MARK: The bell

    /// Riding a tram past a road rings no crossing bell; a railway's train
    /// at the same place does.
    func testATramRingsNoCrossingBell() throws {
        func rings(_ type: TrainType) throws -> Bool {
            // The official crossing half way along the line, out of the
            // bell's reach from its ends.
            let entry = try XCTUnwrap(TraOfficialCrossings.all.first { $0.name == "成功路" && $0.line == "縱貫線北段" })
            var world = try flatWorld(type, anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: entry.latitude, longitudeDegrees: entry.longitude)))
            let edge = try XCTUnwrap(world.network.edges.first).id, id = try XCTUnwrap(world.trains.first).id, u = WorldCoordinate.unitsPerMetre
            try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: edge, direction: .forward), offset: 116 * u))
            let track = try XCTUnwrap(ManualDriveTrack(train: try XCTUnwrap(world.train(id: id)), in: world, remaining: 600 * u))
            // Driven by hand from the west platform to past the crossing,
            // some 296 m on.
            var detector = RailEventDetector(), cues: [SoundCue] = []
            for second in 0..<40 {
                let manual = RailEventDetector.ManualState(track: track, distance: Double(second * 10), speedKMH: 36, phase: .driving)
                cues += detector.step(world: world, followedTrainID: id, isMap3DOpen: true, inCab: false, manual: manual, at: Double(second), compressorRoll: { 1 })
            }
            return cues.contains(.levelCrossingBell)
        }
        XCTAssertTrue(try rings(.emu3000))
        XCTAssertFalse(try rings(.c))
    }

    /// Decision 1976: a train running past a road on the flat rings the bell
    /// on every map but Hong Kong's, whose railways have no level crossings
    /// (decisions 1936 and 1960); its points and its tunnels sound there as
    /// anywhere.
    func testARoadRingsNoCrossingBellInHongKong() throws {
        let u = WorldCoordinate.unitsPerMetre
        /// What a train driven from the west platform sounds: past a road
        /// some 200 m on (`roads`), over the points at 500 m and into a
        /// tunnel past them.
        func cues(latitude: Double, longitude: Double, roads: Bool) throws -> [SoundCue] {
            var world = GameWorld(bounds: try WorldBounds(width: 65_536, height: 65_536), economy: GameEconomy(balance: 100_000_000, costs: testCosts),
                                  clock: GameClock(now: GameTime(minutes: 600), speed: .x10))
            world.setGeoAnchor(try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude)))
            // Three cells of road square, from 320 m to 512 m along the line's
            // flat stretch.
            if roads { world.enableRoads(towns: [PlanPoint(x: 416 * u, y: 512 * u)]) }
            let a = try world.buildTrackNode(at: WorldCoordinate(x: 100 * u, y: 512 * u)), b = try world.buildTrackNode(at: WorldCoordinate(x: 600 * u, y: 512 * u))
            let c = try world.buildTrackNode(at: WorldCoordinate(x: 950 * u, y: 512 * u)), side = try world.buildTrackNode(at: WorldCoordinate(x: 800 * u, y: 600 * u))
            let flat = try world.buildTrackEdge(from: a, to: b)
            _ = try world.buildTrackEdge(from: b, to: c, structure: .tunnel)
            _ = try world.buildTrackEdge(from: b, to: side)
            let id = try world.purchaseTrain(named: "One", as: .emu3000).id
            try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: flat, direction: .forward), offset: 180 * u))
            let track = try XCTUnwrap(ManualDriveTrack(train: try XCTUnwrap(world.train(id: id)), in: world, remaining: 400 * u))
            XCTAssertTrue(track.isOnSurface(at: 100))
            var detector = RailEventDetector(), cues: [SoundCue] = []
            for second in 0..<40 {
                let manual = RailEventDetector.ManualState(track: track, distance: Double(second * 10), speedKMH: 36, phase: .driving)
                cues += detector.step(world: world, followedTrainID: id, isMap3DOpen: true, inCab: false, manual: manual, at: Double(second), compressorRoll: { 1 })
            }
            return cues
        }
        for (name, latitude, longitude, bell) in [
            ("Taichung", 24.1618, 120.6469, true), ("Fukuoka", 33.5906, 130.3989, true), ("Rovaniemi", 66.4978, 25.7056, true),
            ("Hong Kong", 22.4442, 114.1701, false),
        ] {
            let heard = try cues(latitude: latitude, longitude: longitude, roads: true)
            XCTAssertEqual(heard.filter { $0 == .levelCrossingBell }.count, bell ? 1 : 0, "\(name): \(heard)")
            XCTAssertTrue(heard.contains(.turnoutCross(variant: 0)), "\(name): the points, \(heard)")
            XCTAssertTrue(heard.contains(.tunnelEntry), "\(name): the tunnel, \(heard)")
            // With no road there is nothing to ring for: the bell above is
            // the road's, not one of Taiwan's official crossings.
            XCTAssertFalse(try cues(latitude: latitude, longitude: longitude, roads: false).contains(.levelCrossingBell), "\(name): no road")
        }
    }
}
