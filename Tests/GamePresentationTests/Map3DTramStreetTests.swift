import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1055 & Decision 1196 (TRAM-EMBEDDED-FLUSH): a street tram's
/// embedded track sharing a road subdivides along its path and flushes
/// directly onto the unified `Map3DRoadBed` surface (+ anti-z-fighting lift)
/// instead of lifting roads into a hump or pulling floating chords across
/// slopes and crossings; non-embedded railways and viaducts stay untouched.
final class Map3DTramStreetTests: XCTestCase {
    private static let bounds = Map3DBaseMap.Bounds(minX: 0, minZ: 0, maxX: 1_024, maxZ: 1_024)

    private func road(_ points: [(Double, Double)], kind: Map3DBaseMap.RoadKind) -> Map3DBaseMap.Road {
        Map3DBaseMap.Road(kind: kind, isRamp: false, points: points.map { Map3DBaseMap.Point(x: $0.0, z: $0.1) }, bounds: Self.bounds)
    }

    /// A world 1,024 m square (flat at 0 m, or shaped by `groundHeight(col, row)`)
    /// with a straight track from `startX` to `endX` metres east at `trackZ` m south,
    /// node height `nodeZ` metres, a train of `type` on its line, and `roads` laid
    /// through the full `Map3DScene` roadbed -> ground -> basemap -> track -> platforms pipeline.
    private func built(
        _ type: TrainType,
        roads: [Map3DBaseMap.Road],
        startX: Int64 = 100,
        endX: Int64 = 500,
        trackZ: Int64 = 512,
        nodeHeightA: Int64 = 0,
        nodeHeightB: Int64 = 0,
        platform: Int64 = 24,
        groundHeight: ((Int, Int) -> Int16)? = nil
    ) throws -> Map3DScene.Builder {
        var world = GameWorld(bounds: try WorldBounds(width: 65_536, height: 65_536), economy: GameEconomy(balance: 100_000_000, costs: testCosts),
                              clock: GameClock(now: GameTime(minutes: 600), speed: .paused))
        if let groundHeight {
            let side = GroundBlock.side
            let heights = (0..<(side * side)).map { corner in groundHeight(corner % side, corner / side) }
            try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: heights))])
        }
        let u = Int64(WorldCoordinate.unitsPerMetre)
        let a = try world.buildTrackNode(at: WorldCoordinate(x: startX * u, y: trackZ * u, z: nodeHeightA * u))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: endX * u, y: trackZ * u, z: nodeHeightB * u))
        let edge = try world.buildTrackEdge(from: a, to: b, structure: .automatic)
        let west = try world.buildStation(named: "West", at: PlanPoint(x: (startX + 25) * u, y: (trackZ + 8) * u)).id
        let east = try world.buildStation(named: "East", at: PlanPoint(x: (endX - 25) * u, y: (trackZ + 8) * u)).id
        try world.addTrackPlatform(west, on: edge, from: 16 * u, to: (16 + platform) * u)
        try world.addTrackPlatform(east, on: edge, from: (endX - startX - 16 - platform) * u, to: (endX - startX - 16) * u)
        let line = try world.createLine(named: "Line", stops: [west, east]).id
        try world.assignTrain(try world.purchaseTrain(named: "One", as: type).id, to: line)
        let snapshot = world.railwaySnapshot()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
        let map = Map3DBaseMap(roads: roads)
        builder.state.roadGrade = builder.gradeMotorways(of: map)
        builder.state.roadBed = builder.roadBed(of: map)
        builder.suppressEmbeddedTrenchesOnRoads()
        builder.addGround()
        _ = builder.addBaseMap(map)
        _ = builder.addTrack(snapshot)
        builder.addTrenches()
        builder.addPlatforms(snapshot)
        return builder
    }

    /// The road's surface at (`x`, `z`), running along `along`.
    private func top(_ builder: inout Map3DScene.Builder, _ x: Double, _ z: Double, kind: Map3DBaseMap.RoadKind, along: (x: Double, z: Double) = (1, 0)) -> Float {
        builder.roadSurface(at: Map3DBaseMap.Point(x: x, z: z), along: along, onDeck: false).height + Map3DScene.Builder.lift(of: kind)
    }

    /// Decision 1196: bought embedded tram rails flush cleanly onto the roadbed's
    /// surface (+ `embeddedFlushLift`), without humping the road up to `railLift`,
    /// and omit grass lawn/kerbs inside the street while keeping moving cars
    /// (`trackCover.embeddedRailY`) and tram stops aligned to the same flush plane.
    func testEmbeddedTramFlushesToRoadBedWithoutLiftingRoad() throws {
        var builder = try built(.c, roads: [road([(40, 512), (900, 512)], kind: .primary), road([(300, 512), (300, 900)], kind: .minor)])
        let ownRoadTop = Map3DScene.Builder.lift(of: .primary)
        let expectedRail = ownRoadTop + Map3DScene.Builder.embeddedFlushLift
        for x in stride(from: 110.0, through: 490, by: 20) {
            // Road stays at its own smooth profile (NOT lifted to 0.85 m!).
            XCTAssertEqual(top(&builder, x, 512, kind: .primary), ownRoadTop, accuracy: 0.01, "road at \(x) m stays unhumped")
            // Drawn rail and moving tram car lookup sit flush at roadTop + 0.015 m.
            let flushY = try XCTUnwrap(builder.trackCover.embeddedRailY(at: Map3DPoint(Float(x), Map3DScene.railLift, 512)), "flush lookup at \(x) m")
            XCTAssertEqual(flushY, expectedRail, accuracy: 0.005, "flushed rail at \(x) m")
        }
        // Intersecting side street is not yanked upward.
        XCTAssertEqual(top(&builder, 300, 514, kind: .minor, along: (0, 1)), Map3DScene.Builder.lift(of: .minor), accuracy: 0.01)
        // Tram stop platform aligns to the flushed rail surface.
        let stopLine = try XCTUnwrap(builder.state.platforms.laidPlatforms.first?.line)
        let stopRailY = stopLine[stopLine.count / 2].y - (Map3DTramStop.top - Map3DScene.Builder.platformHeight)
        XCTAssertEqual(stopRailY, expectedRail, accuracy: 0.01, "tram stop sits on flushed street rail")
        // Street-flushed embedded track draws no green lawn on the asphalt.
        let baseColours = Set(builder.meshes.values.flatMap { $0.vertices.map(\.color) })
        XCTAssertFalse(baseColours.contains(Map3DTrackKind.lawn), "no grass lawn drawn on shared street asphalt")
        XCTAssertTrue(baseColours.contains(Map3DPalette.railTop), "embedded rail heads still drawn")
        XCTAssertGreaterThanOrEqual(builder.state.crossings.count(.tramOnRoad), 1)
    }

    /// Decision 2468: a street tram's platform too long for the stop model
    /// ends short of a street that runs across it, keeping its longer part;
    /// one in the middle of its own avenue, where nothing is clear of it,
    /// and a railway's are laid whole.
    func testAStreetTramsPlatformStopsShortOfAStreetAcrossIt() throws {
        // The west platform is laid from 116 to 180 m, the east from 420 to 484 m.
        let across = road([(165, 400), (165, 640)], kind: .minor)
        let half = Float(Map3DBaseMap.RoadKind.minor.width(ramp: false)) / 2
        func platforms(_ type: TrainType, _ roads: [Map3DBaseMap.Road]) throws -> [ClosedRange<Float>] {
            let laid = try built(type, roads: roads, platform: 64).state.platforms.laidPlatforms
            XCTAssertEqual(laid.map(\.tramStop), [false, false])
            return laid.map { ($0.line.map(\.x).min() ?? 0)...($0.line.map(\.x).max() ?? 0) }
        }
        let cut = try platforms(.c, [across])
        XCTAssertEqual(cut[0].lowerBound, 116, accuracy: 0.1)
        XCTAssertLessThanOrEqual(cut[0].upperBound, 165 - half + 0.01, "clear of the street")
        XCTAssertGreaterThan(cut[0].upperBound, 165 - half - 1.1, "and up to it")
        XCTAssertEqual(cut[1].upperBound - cut[1].lowerBound, 64, accuracy: 0.1, "no street across it")
        let whole = try platforms(.c, [road([(40, 512), (900, 512)], kind: .primary)]) + platforms(.emu3000, [across])
        for platform in whole { XCTAssertEqual(platform.upperBound - platform.lowerBound, 64, accuracy: 0.1) }
    }

    /// Decision 1196: across a hillcrest / undulating roadbed, an embedded tram
    /// subdivides along `Map3DRoadBed` instead of pulling a floating straight chord
    /// or slicing underneath the asphalt, staying within `embeddedFlushLift` ± 0.02 m
    /// at every sample along the slope.
    func testEmbeddedTramFollowsSlopedRoadWithoutFloatingChord() throws {
        // Build a smooth ridge peaking at column 5 (x = 320 m, height 22 m) vs 20 m flat sides.
        var builder = try built(
            .c,
            roads: [road([(40, 512), (900, 512)], kind: .primary)],
            startX: 120,
            endX: 520,
            nodeHeightA: 20,
            nodeHeightB: 20
        ) { col, _ in
            col == 5 ? 22 : (col == 4 || col == 6 ? 21 : 20)
        }
        let line = try XCTUnwrap(builder.state.track.trackLines.first?.points)
        let path = try XCTUnwrap(Map3DStreetLife.Path(line))
        // Subdivided along the undulating slope (tracking the ridge without a straight chord).
        XCTAssertGreaterThanOrEqual(line.count, 28, "embedded track subdivides over sloped roadbed")
        var maxDeviation: Float = 0
        for d in stride(from: Float(2), through: path.length - 2, by: 2) {
            let pt = path.at(d).point
            let roadTop = top(&builder, Double(pt.x), Double(pt.z), kind: .primary)
            let delta = pt.y - roadTop
            maxDeviation = max(maxDeviation, abs(delta - Map3DScene.Builder.embeddedFlushLift))
            XCTAssertGreaterThanOrEqual(delta, 0.005, "never buried under road at x=\(pt.x)")
            XCTAssertLessThanOrEqual(delta, 0.035, "never floating above road at x=\(pt.x)")
        }
        XCTAssertLessThan(maxDeviation, 0.015, "tracks roadbed profile tightly over ridge")
    }

    /// Decision 1196: when an embedded track leaves a road onto dedicated off-road
    /// right-of-way (or crosses a perpendicular road), it ramps smoothly without a
    /// vertical cliff, keeps green lawn off-road, and stays flush on the road.
    func testEmbeddedTramRampsSmoothlyBetweenRoadAndOffRoad() throws {
        // Road runs only from x = 100..260 m; track continues off-road to x = 500 m.
        let builder = try built(.c, roads: [road([(80, 512), (260, 512)], kind: .primary)], startX: 100, endX: 500)
        let line = try XCTUnwrap(builder.state.track.trackLines.first?.points)
        let path = try XCTUnwrap(Map3DStreetLife.Path(line))
        let roadTop = Map3DScene.Builder.lift(of: .primary)
        // Inside the street: flush.
        let onStreet = path.at(80).point
        XCTAssertEqual(onStreet.y, roadTop + Map3DScene.Builder.embeddedFlushLift, accuracy: 0.01)
        // Far off-road: normal railLift (0.85 m) with grass lawn restored.
        let offRoad = path.at(300).point
        XCTAssertEqual(offRoad.y, Map3DScene.railLift, accuracy: 0.01)
        let baseColours = Set(builder.meshes.values.flatMap { $0.vertices.map(\.color) })
        XCTAssertTrue(baseColours.contains(Map3DTrackKind.lawn), "dedicated off-road segment keeps green lawn")
        // Verify smooth grade across the exit transition (no vertical step > 8%).
        var previous = path.at(150).point
        for d in stride(from: Float(152), through: 190, by: 2) {
            let current = path.at(d).point
            let slope = abs(current.y - previous.y) / 2.0
            XCTAssertLessThan(slope, 0.08, "smooth off-road transition ramp at d=\(d)")
            previous = current
        }

        // Transverse road crossing an off-road embedded track: flushes at the crossing.
        let crossingBuilder = try built(.c, roads: [road([(300, 350), (300, 680)], kind: .primary)], startX: 100, endX: 500)
        let crossingLine = try XCTUnwrap(crossingBuilder.state.track.trackLines.first?.points)
        let crossingPath = try XCTUnwrap(Map3DStreetLife.Path(crossingLine))
        let atCrossing = crossingPath.at(200).point
        XCTAssertEqual(atCrossing.y, roadTop + Map3DScene.Builder.embeddedFlushLift, accuracy: 0.01, "flushes across transverse crossing road")
    }

    /// Decision 1196: non-embedded regular railways (ballast) and elevated embedded
    /// viaducts are completely unaffected by street flushing.
    func testNonEmbeddedRailwaysAndViaductsAreUntouched() throws {
        // Regular railway (EMU3000 -> ballast) running along a road keeps railLift and ballast.
        let railway = try built(.emu3000, roads: [road([(40, 512), (900, 512)], kind: .primary)])
        let railLine = try XCTUnwrap(railway.state.track.trackLines.first?.points)
        XCTAssertEqual(railLine[railLine.count / 2].y, Map3DScene.railLift, accuracy: 0.005)
        XCTAssertNil(railway.trackCover.embeddedRailY(at: Map3DPoint(300, Map3DScene.railLift, 512)))
        XCTAssertEqual(railway.state.crossings.count(.tramOnRoad), 0)

        // Elevated embedded viaduct (10 m above ground) over a ground road stays at 10 + railLift.
        let viaduct = try built(.c, roads: [road([(40, 512), (900, 512)], kind: .primary)], nodeHeightA: 10, nodeHeightB: 10)
        let viaductLine = try XCTUnwrap(viaduct.state.track.trackLines.first?.points)
        XCTAssertEqual(viaductLine[viaductLine.count / 2].y, 10 + Map3DScene.railLift, accuracy: 0.01)
        XCTAssertNil(viaduct.trackCover.embeddedRailY(at: Map3DPoint(300, 10 + Map3DScene.railLift, 512)))
        XCTAssertEqual(viaduct.state.crossings.count(.tramOnRoad), 0)
    }

    /// Decision 1196: an embedded track slightly below terrain inside a road
    /// flushes up to the roadbed and suppresses phantom track trenches in the street.
    func testEmbeddedTramSlightlyBelowGroundSuppressesStreetTrench() throws {
        var builder = try built(
            .c,
            roads: [road([(40, 512), (900, 512)], kind: .primary)],
            startX: 100,
            endX: 500,
            nodeHeightA: 19,
            nodeHeightB: 19
        ) { _, _ in 20 }
        let roadTop = top(&builder, 300, 512, kind: .primary)
        let flushY = try XCTUnwrap(builder.trackCover.embeddedRailY(at: Map3DPoint(300, 19 + Map3DScene.railLift, 512)))
        XCTAssertEqual(flushY, roadTop + Map3DScene.Builder.embeddedFlushLift, accuracy: 0.01)
        XCTAssertNil(builder.trackCover.trenches.piece(at: Map3DBaseMap.Point(x: 300, z: 512)), "no phantom track trench cut through the street")
    }

    /// The surface a street tram not yet bought is drawn at: the road's,
    /// in its lanes only.
    func testTheSurfaceOfTheRoadARealTramRunsIn() throws {
        var builder = try built(.emu3000, roads: [road([(40, 700), (900, 700)], kind: .secondary)])
        let top = builder.streetTop(at: Map3DBaseMap.Point(x: 300, z: 701), along: (1, 0))
        XCTAssertEqual(top ?? .nan, Map3DScene.Builder.lift(of: .secondary), accuracy: 0.01)
        XCTAssertNil(builder.streetTop(at: Map3DBaseMap.Point(x: 300, z: 705.5), along: (1, 0)), "on its pavement")
        XCTAssertNil(builder.streetTop(at: Map3DBaseMap.Point(x: 300, z: 701), along: (0, 1)), "across it")
        XCTAssertNil(builder.streetTop(at: Map3DBaseMap.Point(x: 300, z: 600), along: (1, 0)), "off every road")

        let flush = builder.streetFlushTop(at: Map3DBaseMap.Point(x: 300, z: 701), near: Map3DScene.railLift)
        XCTAssertEqual(flush ?? .nan, Map3DScene.Builder.lift(of: .secondary), accuracy: 0.01)
        XCTAssertNil(builder.streetFlushTop(at: Map3DBaseMap.Point(x: 300, z: 701), near: 10), "ignores ground road when rail is 10 m overhead")
    }

    /// A station whose platforms are all street tram stops draws no
    /// building; one with an ordinary platform does, as before.
    func testAStreetTramsStopHasNoStationBuilding() {
        func footprints(tramStops: [Bool]) -> Int {
            var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(minX: -100_000, minY: -100_000, maxX: 100_000, maxY: 100_000),
                                             world: GameWorld.newGame())
            let line = [Map3DPoint(-30, 1, 0), Map3DPoint(30, 1, 0)]
            builder.state.platforms.laidPlatforms = tramStops.enumerated().map { number, stop in
                Map3DScene.Builder.LaidPlatform(station: StationID(rawValue: 7), line: line.map { $0 + Map3DPoint(0, 0, Float(number) * 8) }, offset: 3.5,
                                                width: 3.2, structure: .surface, tramStop: stop)
            }
            builder.state.track.trackLines = [(line, TrackSectionKind.surface)]
            _ = builder.addStations(GameWorld.newGame().railwaySnapshot(), frame: nil)
            return builder.state.stations.houseFootprints.count
        }
        XCTAssertGreaterThan(footprints(tramStops: [false]), 0)
        XCTAssertEqual(footprints(tramStops: [true]), 0)
        XCTAssertEqual(footprints(tramStops: [true, true]), 0)
        XCTAssertGreaterThan(footprints(tramStops: [true, false]), 0, "a station with a platform of its own keeps its building")
    }

    /// Decision 1196: lightweight opt-in 11-region RAIL-PROFILE-AUDIT probe
    /// (`RAIL_PROFILE_AUDIT=1`), measuring pre-flush vs post-flush embedded
    /// rail-to-roadbed height gaps alongside railway vertical profile health.
    @MainActor
    func testRailProfileAudit11Regions() throws {
        guard ProcessInfo.processInfo.environment["RAIL_PROFILE_AUDIT"] != nil else {
            throw XCTSkip("RAIL_PROFILE_AUDIT=1 runs the lightweight 11-region profile audit")
        }
        struct Corridor {
            let id: String
            let label: String
            let country: Map3DPlacementAuditTests.Country
            let start: Int
            let lat: Double
            let lon: Double
            let lines: Set<String>
        }
        let corridors: [Corridor] = [
            .init(id: "jp-kumamoto-karashimacho", label: "熊本市電／辛島町水道町", country: .japan, start: 2, lat: 32.8009, lon: 130.7065, lines: ["kumamotocity:A", "kumamotocity:B"]),
            .init(id: "jp-kumamoto-station", label: "熊本站／田崎橋市電", country: .japan, start: 2, lat: 32.7900, lon: 130.6894, lines: ["kumamotocity:A", "kumamotocity:B"]),
            .init(id: "jp-nagasaki-tram", label: "長崎電鐵／長崎站周邊", country: .japan, start: 3, lat: 32.7526, lon: 129.8715, lines: ["nagasakitram:1", "nagasakitram:3"]),
            .init(id: "jp-kagoshima-tram", label: "鹿兒島市電／天文館高見馬場", country: .japan, start: 4, lat: 31.5880, lon: 130.5565, lines: ["kagoshimatram:1", "kagoshimatram:2"]),
            .init(id: "tw-danhai-lrt", label: "淡海輕軌路面段／淡金路", country: .taiwan, start: 0, lat: 25.1824, lon: 121.4459, lines: ["ntdlrt:V", "ntdlrt:VB"]),
            .init(id: "tw-kaohsiung-lrt", label: "高雄環狀輕軌／愛河共用段", country: .taiwan, start: 0, lat: 22.6180, lon: 120.2958, lines: ["krtc:C"]),
            .init(id: "tw-linkou", label: "台灣林口坡／既有道路與輕軌", country: .taiwan, start: 0, lat: 25.0622, lon: 121.3943, lines: ["ntdlrt:V", "ntdlrt:VB"]),
            .init(id: "hk-admiralty", label: "香港中環金鐘／半山坡道", country: .hongKong, start: 0, lat: 22.2790, lon: 114.1655, lines: ["hkmtr:AEL", "hkmtr:SIL"]),
            .init(id: "hk-wongchukhang", label: "香港黃竹坑／南港島綫", country: .hongKong, start: 0, lat: 22.2479, lon: 114.1685, lines: ["hkmtr:SIL"]),
            .init(id: "jp-tenjin", label: "福岡天神／市營地下鐵", country: .japan, start: 0, lat: 33.5909, lon: 130.3990, lines: ["fksubway:K", "fksubway:N"]),
            .init(id: "fi-rovaniemi", label: "羅瓦涅米車站／VR鐵路", country: .finland, start: 0, lat: 66.4973, lon: 25.7070, lines: ["vr:KJA", "vr:MUL"]),
        ]
        let tiles = try Map3DPlacementAuditTests.tiles()
        var sessionCache: [String: (session: GameSession, grades: [String: Double])] = [:]
        func cachedGame(_ c: Corridor) throws -> (session: GameSession, grades: [String: Double]) {
            let key = "\(c.country.rawValue)|\(c.start)|\(c.lines.sorted().joined(separator: ","))"
            if let hit = sessionCache[key] { return hit }
            let made = try Map3DPlacementAuditTests.game(c.country, start: c.start, buying: c.lines, owned: [])
            sessionCache[key] = made
            return made
        }
        func percentile95(_ values: [Float]) -> Float {
            guard !values.isEmpty else { return 0 }
            let sorted = values.sorted()
            return sorted[min(sorted.count - 1, Int(Double(sorted.count - 1) * 0.95))]
        }
        for c in corridors {
            let (session, grades) = try cachedGame(c)
            let world = session.world
            let snapshot = world.railwaySnapshot()
            let frame = try XCTUnwrap(RealWorldFrame(world: world))
            let half = Map3DPlacementAuditTests.half
            let metre = Double(WorldCoordinate.unitsPerMetre), reach = half * metre
            let at = frame.worldPosition(latitude: c.lat, longitude: c.lon)
            let worldRegion = WorldRegion(minX: at.x - reach, minY: at.y - reach, maxX: at.x + reach, maxY: at.y + reach)
            var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: worldRegion, world: world, heights: session.heights)
            builder.state.water.grid = session.water
            if let grid = session.heights?.streetLevels {
                builder.state.streets.levels = Map3DStreetLevels(grid: grid, frame: frame, originX: at.x, originY: at.y)
            }
            builder.levelGround(under: snapshot)
            var real = Map3DBaseMap(tiles: tiles, frame: frame, region: worldRegion, originX: at.x, originY: at.y,
                                    names: builder.look.streets.hasStreetNameSigns)
            real = real.leavingOut(builder.landmarkDecks(frame: frame))
            builder.state.roadGrade = builder.gradeMotorways(of: real)
            builder.state.roadside.streetFrontage = true
            builder.trackCover = Map3DTrackCover(snapshot, builder: &builder)
            builder.state.roadBed = builder.roadBed(of: real)
            builder.suppressEmbeddedTrenchesOnRoads()
            _ = builder.addBaseMap(real)
            _ = builder.addTrack(snapshot)
            builder.addTrenches()
            builder.addPlatforms(snapshot)

            let kinds = builder.trackKinds(of: snapshot)
            let roadIndex = Map3DPlacementAuditTests.RoadIndex(real.roads)
            var rawGaps: [Float] = [], flushGaps: [Float] = []
            var rawOver = 0, flushOver = 0
            // Compare raw WorldCoordinate.z + railLift vs drawn flush rail height on embedded ground tracks.
            for alignment in snapshot.edges where kinds[alignment.edge.id] == .embedded && alignment.edge.structure != .tunnel {
                let rawLine = alignment.geometry.points.map { builder.point($0) + Map3DScene.Builder.lifted }
                guard rawLine.contains(where: { abs($0.x) <= Float(half) + 50 && abs($0.z) <= Float(half) + 50 }),
                      let path = Map3DStreetLife.Path(rawLine) else { continue }
                for d in stride(from: Float(0), through: path.length, by: 4) {
                    let pt = path.at(d).point
                    let p = Map3DBaseMap.Point(x: Double(pt.x), z: Double(pt.z))
                    guard abs(p.x) <= half, abs(p.z) <= half,
                          let under = Map3DPlacementAuditTests.surface(at: p, roads: real.roads, index: roadIndex, builder: &builder, highest: true),
                          under.carriageway, abs(pt.y - under.height) < Map3DScene.Builder.embeddedFlushReach else { continue }
                    let rawGap = abs(pt.y - under.height)
                    rawGaps.append(rawGap)
                    if rawGap > 0.05 { rawOver += 1 }
                    let drawnY = builder.trackCover.embeddedRailY(at: pt) ?? pt.y
                    let flushGap = abs(drawnY - under.height)
                    flushGaps.append(flushGap)
                    if flushGap > 0.05 { flushOver += 1 }
                }
            }
            // Railway vertical profile health in region.
            let inRegionEdges = snapshot.edges.filter { alignment in
                alignment.geometry.points.contains { abs(Double($0.x) - at.x) <= reach && abs(Double($0.y) - at.y) <= reach }
            }
            let maxGradePermille = inRegionEdges.map {
                let g = $0.steepestGrade
                return g.run > 0 ? abs(Double(g.rise)) / Double(g.run) * 1000 : 0
            }.max() ?? 0
            let r4 = Map3DPlacementAuditTests.overGrade(world: world, snapshot: snapshot, grades: grades).count
            let auditRegion = Map3DPlacementAuditTests.Region(country: c.country, name: c.label, latitude: c.lat, longitude: c.lon, start: c.start)
            let counts = Map3DPlacementAuditTests.roads(in: auditRegion, world: world, session: session, snapshot: snapshot, frame: frame, tiles: tiles)
            let line = String(
                format: "RAIL-PROFILE-AUDIT %@ | n=%d | raw_p95=%.3f raw_max=%.3f raw_over=%d | flush_p95=%.3f flush_max=%.3f flush_over=%d | edges=%d maxGrade=%.1f‰ R4=%d R1=%d D5=%d D11=%d\n",
                c.id, rawGaps.count, percentile95(rawGaps), rawGaps.max() ?? 0, rawOver,
                percentile95(flushGaps), flushGaps.max() ?? 0, flushOver,
                inRegionEdges.count, maxGradePermille, r4, counts["R1"] ?? 0, counts["D5"] ?? 0, counts["D11"] ?? 0
            )
            FileHandle.standardError.write(Data(line.utf8))
            XCTAssertLessThanOrEqual(flushOver, max(1, rawGaps.count / 100), "\(c.id): >= 99% of flushed embedded rail samples must stay within 0.05 m of Map3DRoadBed")
        }
    }
}
