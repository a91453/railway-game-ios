import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1847: the whole network opened from the 3D map's corner: how it
/// is moved and zoomed, what a tap on it means, its trains, its lists and
/// its layers, and how the app shows it.
final class NetworkOverviewTests: XCTestCase {
    private static let metre = Double(WorldCoordinate.unitsPerMetre)
    /// Taiwan-like: about 144 km by 394 km.
    private static let taiwan = WorldRegion(minX: 0, minY: 0, maxX: 144_000 * metre, maxY: 394_000 * metre)
    /// Kyushu-like: about 270 km by 330 km.
    private static let kyushu = WorldRegion(minX: 0, minY: 0, maxX: 270_000 * metre, maxY: 330_000 * metre)
    /// A blank map of 2 km.
    private static let small = WorldRegion(minX: 0, minY: 0, maxX: 2_000 * metre, maxY: 2_000 * metre)
    private static let halfSheet = ScreenSize(width: 390, height: 300)
    private static let fullSheet = ScreenSize(width: 390, height: 640)
    private static let sidePanel = ScreenSize(width: 340, height: 700)

    private func assertInside(_ region: WorldRegion, _ projection: NetworkOverviewProjection, _ label: String) {
        let first = projection.screenPoint(worldX: region.minX, worldY: region.minY)
        let last = projection.screenPoint(worldX: region.maxX, worldY: region.maxY)
        XCTAssertGreaterThanOrEqual(first.x, -1e-6, label)
        XCTAssertGreaterThanOrEqual(first.y, -1e-6, label)
        XCTAssertLessThanOrEqual(last.x, projection.size.width + 1e-6, label)
        XCTAssertLessThanOrEqual(last.y, projection.size.height + 1e-6, label)
    }

    // MARK: - Moving about

    func testTheWholeMapFitsInEveryShapeOfViewWithRoomRoundIt() {
        for (name, region) in [("Taiwan", Self.taiwan), ("Kyushu", Self.kyushu), ("small", Self.small)] {
            for size in [Self.halfSheet, Self.fullSheet, Self.sidePanel] {
                let projection = NetworkOverviewProjection(region: region, size: size)
                assertInside(region, projection, "\(name) in \(size)")
                XCTAssertFalse(projection.canZoomOut, "\(name): the whole map is the farthest out")
                XCTAssertTrue(projection.canZoomIn, name)
                let drawn = (region.width * projection.pointsPerUnit, region.height * projection.pointsPerUnit)
                let filled = max(drawn.0 / (size.width - 32), drawn.1 / (size.height - 32))
                XCTAssertEqual(filled, 1, accuracy: 1e-9, "\(name) fills the view's narrower side")
            }
        }
    }

    func testZoomingStopsAtTheWholeMapAndAtAMetreAPoint() {
        var projection = NetworkOverviewProjection(region: Self.taiwan, size: Self.fullSheet)
        for _ in 0..<40 { projection = projection.zoomed(by: NetworkOverviewProjection.zoomStep) }
        XCTAssertEqual(1 / (projection.pointsPerUnit * Self.metre), 1, accuracy: 1e-9)
        XCTAssertFalse(projection.canZoomIn)
        for _ in 0..<40 { projection = projection.zoomed(by: 1 / NetworkOverviewProjection.zoomStep) }
        XCTAssertEqual(projection.pointsPerUnit, projection.minimumPointsPerUnit)
        assertInside(Self.taiwan, projection, "zoomed back out")

        // A map so small that it fits closer than that still zooms.
        let tiny = WorldRegion(minX: 0, minY: 0, maxX: 250 * Self.metre, maxY: 250 * Self.metre)
        let whole = NetworkOverviewProjection(region: tiny, size: Self.fullSheet)
        XCTAssertEqual(whole.maximumPointsPerUnit, whole.minimumPointsPerUnit * 4, accuracy: 1e-12)
    }

    func testAPinchKeepsThePlaceUnderTheFingers() {
        let projection = NetworkOverviewProjection(region: Self.kyushu, size: Self.fullSheet).zoomed(by: 6)
        let anchor = ScreenPoint(x: 120, y: 400)
        let before = projection.worldPosition(at: anchor)
        let after = projection.zoomed(by: 1.7, about: anchor).worldPosition(at: anchor)
        XCTAssertEqual(after.x, before.x, accuracy: 1)
        XCTAssertEqual(after.y, before.y, accuracy: 1)
    }

    func testADragMovesTheMapWithTheFingerAndStopsAtItsEdge() {
        let projection = NetworkOverviewProjection(region: Self.kyushu, size: Self.fullSheet).zoomed(by: 8)
        let place = projection.worldPosition(at: ScreenPoint(x: 100, y: 100))
        let moved = projection.panned(byX: 30, y: -20)
        XCTAssertEqual(moved.screenPoint(worldX: place.x, worldY: place.y).x, 130, accuracy: 1e-6)
        XCTAssertEqual(moved.screenPoint(worldX: place.x, worldY: place.y).y, 80, accuracy: 1e-6)
        let edge = projection.panned(byX: 1e9, y: 1e9)
        let corner = edge.screenPoint(worldX: 0, worldY: 0)
        XCTAssertEqual(corner.x, NetworkOverviewProjection.padding, accuracy: 1e-6)
        XCTAssertEqual(corner.y, NetworkOverviewProjection.padding, accuracy: 1e-6)
        XCTAssertEqual(projection.panned(byX: .nan, y: 0), projection)
        XCTAssertEqual(projection.zoomed(by: .nan), projection)
        XCTAssertEqual(projection.zoomed(by: 0), projection)
    }

    func testWhatIsFramedIsFramedAgainInANewSizeUntilThePlayerMovesIt() {
        let island = WorldRegion(minX: 60_000 * Self.metre, minY: 20_000 * Self.metre, maxX: 90_000 * Self.metre, maxY: 60_000 * Self.metre)
        let half = NetworkOverviewProjection(region: Self.taiwan, size: Self.halfSheet, showing: island)
        assertInside(island, half, "half sheet")
        let full = half.resized(to: Self.fullSheet)
        assertInside(island, full, "full sheet")
        XCTAssertGreaterThan(full.pointsPerUnit, half.pointsPerUnit, "more room shows it larger")

        let moved = half.zoomed(by: 3).panned(byX: 40, y: 10)
        XCTAssertNil(moved.focus)
        let kept = moved.resized(to: Self.fullSheet)
        XCTAssertEqual(kept.pointsPerUnit, moved.pointsPerUnit, accuracy: 1e-12)
        XCTAssertEqual(kept.centre, moved.centre)
        // A view of no size yet draws nothing wrong.
        let unsized = NetworkOverviewProjection(region: Self.taiwan, size: ScreenSize(width: 0, height: .nan))
        XCTAssertTrue(unsized.pointsPerUnit.isFinite && unsized.pointsPerUnit > 0)
    }

    func testItOpensOnTheLineAskedForOrOnWhatIsBuilt() {
        let line = LineID(rawValue: 7)
        let map = MiniMap(
            region: Self.small,
            track: [.init(from: .init(x: 1_000, y: 1_000), to: .init(x: 90_000, y: 40_000))],
            lines: [.init(id: line, color: nil, stops: [.init(x: 2_000, y: 5_000), .init(x: 30_000, y: 9_000)])],
            stationMarks: [
                .init(id: StationID(rawValue: 1), name: "A", point: .init(x: 2_000, y: 5_000)),
                .init(id: StationID(rawValue: 2), name: "Depot", point: .init(x: 120_000, y: 120_000), isDepot: true),
            ],
            lineNames: [line: "Main"]
        )
        XCTAssertEqual(map.overviewFocus(line: line), WorldRegion(minX: 2_000, minY: 5_000, maxX: 30_000, maxY: 9_000))
        let built = WorldRegion(minX: 1_000, minY: 1_000, maxX: 90_000, maxY: 40_000)
        XCTAssertEqual(map.overviewFocus(), built, "without the depot")
        XCTAssertEqual(map.overviewFocus(line: LineID(rawValue: 99)), built, "a line that is gone")
        XCTAssertEqual(MiniMap(region: Self.small).overviewFocus(), Self.small)
        let framed = NetworkOverviewProjection(region: map.region, size: Self.halfSheet, showing: map.overviewFocus(line: line))
        assertInside(map.overviewFocus(line: line), framed, "the line")
        XCTAssertTrue(framed.canZoomOut, "closer than the whole map")
        // A lone station, with 500 m round it.
        let alone = NetworkOverviewProjection(region: Self.taiwan, size: Self.fullSheet)
            .showing(WorldRegion(minX: 5_000_000, minY: 5_000_000, maxX: 5_000_000, maxY: 5_000_000))
        XCTAssertEqual(alone.pointsPerUnit * 500 * Self.metre, Self.fullSheet.width - 32, accuracy: 1e-6)
    }

    // MARK: - A tap

    private static func station(_ id: Int, at point: ScreenPoint, in projection: NetworkOverviewProjection, isDepot: Bool = false) -> MiniMap.StationMark {
        let place = projection.worldPosition(at: point)
        return .init(id: StationID(rawValue: id), name: "S\(id)", point: .init(x: place.x, y: place.y), isDepot: isDepot)
    }

    private static func train(_ id: Int, at point: ScreenPoint, in projection: NetworkOverviewProjection) -> NetworkOverviewTrains.Mark {
        let place = projection.worldPosition(at: point)
        return .init(id: TrainID(rawValue: id), line: nil, point: .init(x: place.x, y: place.y))
    }

    func testAStationWinsOverATrainAndAFingerReachesTwentyTwoPoints() {
        let projection = NetworkOverviewProjection(region: Self.small, size: Self.halfSheet)
        let tap = ScreenPoint(x: 200, y: 150)
        let far = Self.station(1, at: .init(x: 218, y: 150), in: projection)
        let near = Self.station(2, at: .init(x: 190, y: 150), in: projection)
        let onTap = Self.train(5, at: tap, in: projection)
        func pick(_ stations: [MiniMap.StationMark], _ trains: [NetworkOverviewTrains.Mark]) -> NetworkOverviewHit? {
            NetworkOverviewHit.pick(point: tap, projection: projection, stations: stations, trains: trains)
        }
        XCTAssertEqual(NetworkOverviewHit.radius, 22)
        XCTAssertEqual(pick([far, near], [onTap]), .station(near.id), "the nearest station, though a train is nearer")
        XCTAssertEqual(pick([far], [onTap]), .station(far.id))
        XCTAssertEqual(pick([], [Self.train(4, at: .init(x: 215, y: 150), in: projection), onTap]), .train(onTap.id))
        XCTAssertEqual(pick([Self.station(3, at: .init(x: 221.9, y: 150), in: projection)], []), .station(StationID(rawValue: 3)))
        XCTAssertEqual(pick([Self.station(3, at: .init(x: 222.1, y: 150), in: projection)], [onTap]), .train(onTap.id))
        XCTAssertEqual(pick([Self.station(3, at: tap, in: projection, isDepot: true)], [onTap]), .train(onTap.id), "a depot is no place to pick")
    }

    func testOpenGroundIsAPlaceOnTheMap() throws {
        let projection = NetworkOverviewProjection(region: Self.small, size: Self.halfSheet)
        let middle = NetworkOverviewHit.pick(point: .init(x: 195, y: 150), projection: projection, stations: [], trains: [])
        XCTAssertEqual(middle, .ground(PlanPoint(x: 64_000, y: 64_000)))
        // Beside the map, its nearest edge.
        XCTAssertEqual(NetworkOverviewHit.pick(point: .init(x: 0, y: 150), projection: projection, stations: [], trains: []),
                       .ground(PlanPoint(x: 0, y: 64_000)))
        XCTAssertNil(NetworkOverviewHit.pick(point: .init(x: .nan, y: 1), projection: projection, stations: [], trains: []))
        XCTAssertNil(NetworkOverviewHit.pick(point: .init(x: 1, y: .infinity), projection: projection, stations: [], trains: []))
    }

    // MARK: - The track, the trains and the lists

    /// Zoomed in, a train on a curve is on the track drawn, not beside it.
    func testTheTrackCurvesWhereTheTrainsRun() throws {
        let world = DemoWorld.make(in: .english)
        let curved = try XCTUnwrap(world.network.edges.first { $0.curve != .straight }, "the demo's ring")
        XCTAssertGreaterThan(NetworkOverviewTrack(world: world).segments.count, MiniMap(world: world).track.count)
        let line = NetworkOverviewTrack.line(of: curved, in: world.network)
        let geometry = try XCTUnwrap(world.trackGeometry(of: curved.id))
        XCTAssertEqual(line.first, .init(x: Double(geometry.points[0].x), y: Double(geometry.points[0].y)))
        for share in stride(from: 0.0, through: 1.0, by: 0.05) {
            let at = geometry.location(at: Int64(Double(geometry.length) * share)).position
            let away = zip(line, line.dropFirst()).map { a, b -> Double in
                let dx = b.x - a.x, dy = b.y - a.y
                let t = min(max(((Double(at.x) - a.x) * dx + (Double(at.y) - a.y) * dy) / (dx * dx + dy * dy), 0), 1)
                return hypot(Double(at.x) - a.x - t * dx, Double(at.y) - a.y - t * dy)
            }.min() ?? .infinity
            XCTAssertLessThan(away / Self.metre, 3, "within 3 m of the rails")
        }
        let whole = NetworkOverviewFlow.part(of: line, from: 0, to: .infinity)
        XCTAssertEqual(whole.count, line.count)
        XCTAssertEqual(NetworkOverviewFlow.part(of: [.init(x: 0, y: 0), .init(x: 100, y: 0)], from: 25, to: 75), [.init(x: 25, y: 0), .init(x: 75, y: 0)])
        XCTAssertEqual(NetworkOverviewFlow.part(of: line, from: 5, to: 5), [])
    }

    func testTheTrainsAreTheOnesOnTheTrackWithTheirLinesAndMoveWithTheClock() throws {
        var world = DemoWorld.make(in: .english)
        try world.advance(ticks: 60)
        let trains = NetworkOverviewTrains(world: world)
        XCTAssertFalse(trains.marks.isEmpty)
        XCTAssertEqual(Set(trains.marks.map(\.id)), Set(world.trains.filter { $0.position != nil }.map(\.id)))
        for mark in trains.marks {
            let line = try XCTUnwrap(mark.line.flatMap { world.line(id: $0) })
            XCTAssertTrue(line.trains.contains(mark.id) || line.patterns.contains { $0.trains.contains(mark.id) })
        }
        let before = trains
        for _ in 0..<20 where NetworkOverviewTrains(world: world) == before { try world.advance(ticks: 30) }
        XCTAssertNotEqual(NetworkOverviewTrains(world: world), before, "they run")
    }

    func testTheListsNameWhatTheMapShows() {
        let main = LineID(rawValue: 1), loop = LineID(rawValue: 2)
        let a = MiniMap.WorldPoint(x: 1_000, y: 1_000), b = MiniMap.WorldPoint(x: 2_000, y: 1_000), c = MiniMap.WorldPoint(x: 2_000, y: 2_000)
        let map = MiniMap(
            region: Self.small,
            lines: [.init(id: main, color: nil, stops: [a, b]), .init(id: loop, color: nil, stops: [a, b, c, a])],
            stationMarks: [
                .init(id: StationID(rawValue: 1), name: "臺北", point: a),
                .init(id: StationID(rawValue: 2), name: "Depot", point: b, isDepot: true),
                .init(id: StationID(rawValue: 3), name: "Beta", point: c),
            ],
            lineNames: [main: "Main", loop: "Loop"]
        )
        XCTAssertEqual(NetworkOverviewList.stations(of: map).map(\.name), ["臺北", "Beta"], "without the depot")
        XCTAssertEqual(NetworkOverviewList.stations(of: map, matching: ListSearch("台北")).map(\.name), ["臺北"])
        XCTAssertEqual(NetworkOverviewList.lines(of: map).map(\.stopCount), [2, 3], "a ring's first stop counts once")
        XCTAssertEqual(NetworkOverviewList.lines(of: map, matching: ListSearch("loo")).map(\.id), [loop])
    }

    func testNamesNeverLieOverEachOtherAndStopFarOut() {
        let projection = NetworkOverviewProjection(region: Self.small, size: Self.halfSheet)
        let apart = [Self.station(1, at: .init(x: 80, y: 80), in: projection), Self.station(2, at: .init(x: 80, y: 200), in: projection)]
        XCTAssertEqual(NetworkOverviewNames.labels(of: apart, projection: projection).map(\.name), ["S1", "S2"])
        let close = [Self.station(1, at: .init(x: 80, y: 80), in: projection), Self.station(2, at: .init(x: 84, y: 82), in: projection)]
        XCTAssertLessThan(NetworkOverviewNames.labels(of: close, projection: projection).count, 2)
        let many = (0...NetworkOverviewNames.maximumStations).map {
            Self.station($0 + 1, at: .init(x: 70 + Double($0 % 9) * 25, y: 30 + Double($0 / 9) * 25), in: projection)
        }
        XCTAssertEqual(NetworkOverviewNames.labels(of: many, projection: projection), [])
    }

    // MARK: - The layers

    func testThreeLayersOneAtATimeAndAPressPutsItAway() {
        XCTAssertEqual(NetworkOverviewLayers.offered, [.population, .sectionFlow, .coverage])
        XCTAssertNil(NetworkOverviewLayers.mode(stored: ""))
        XCTAssertNil(NetworkOverviewLayers.mode(stored: PopTravelMode.terrain.rawValue), "one it does not offer")
        let people = NetworkOverviewLayers.pressing(.population, stored: "")
        XCTAssertEqual(NetworkOverviewLayers.mode(stored: people), .population)
        let flow = NetworkOverviewLayers.pressing(.sectionFlow, stored: people)
        XCTAssertEqual(NetworkOverviewLayers.mode(stored: flow), .sectionFlow)
        XCTAssertEqual(NetworkOverviewLayers.pressing(.sectionFlow, stored: flow), "")
        for language in DisplayLanguage.allCases {
            XCTAssertEqual(Set(NetworkOverviewLayers.offered.map { NetworkOverviewLayers.title(of: $0, in: language) }).count, 3)
            XCTAssertEqual(Set(NetworkOverviewPage.allCases.map { $0.title(in: language) }).count, 3)
        }
    }

    func testALayerIsWorkedOutAgainByTheDayOrTheNetworkNotByTheTick() throws {
        var world = DemoWorld.make(in: .english)
        try world.advance(ticks: 60)
        func key(_ mode: PopTravelMode?, revision: Int = 0) -> NetworkOverviewLayerKey {
            NetworkOverviewLayerKey(mode: mode, world: world, commandRevision: revision, hasPopulation: false)
        }
        let before = (none: key(nil), people: key(.population), flow: key(.sectionFlow), coverage: key(.coverage))
        try world.advance(ticks: 60)
        XCTAssertEqual(key(nil), before.none)
        XCTAssertEqual(key(.population), before.people)
        XCTAssertEqual(key(.sectionFlow), before.flow)
        XCTAssertEqual(key(.coverage), before.coverage)
        XCTAssertNotEqual(key(.coverage, revision: 1), before.coverage)
        XCTAssertEqual(key(nil, revision: 1), before.none, "no layer, nothing to work out")
        XCTAssertNotEqual(before.people, before.coverage)
    }

    /// The layers' data are the 2D map's own types' answers. On the main
    /// actor: an unoptimized `advance` needs more stack than the threads an
    /// `async` test otherwise runs on have.
    @MainActor
    func testTheLayersAreTheFlatMapsOwn() async throws {
        var world = DemoWorld.make(in: .english)
        try world.advance(ticks: 60)
        let people = await NetworkOverviewLayerData.build(mode: .population, world: world, population: nil)
        if world.geoAnchor == nil {
            guard case .land(let tiles) = people else { return XCTFail("a blank map's people are its land's") }
            XCTAssertEqual(tiles, LandMap.tiles(of: world.land))
        }
        guard case .coverage(let city) = await NetworkOverviewLayerData.build(mode: .coverage, world: world, population: nil) else {
            return XCTFail("coverage")
        }
        XCTAssertEqual(city.coverage, CityMap(world: world).coverage)
        guard case .flow(let flow) = await NetworkOverviewLayerData.build(mode: .sectionFlow, world: world, population: nil) else {
            return XCTFail("flow")
        }
        XCTAssertEqual(flow.flow, SectionFlow(world: world))
        let none = await NetworkOverviewLayerData.build(mode: .terrain, world: world, population: nil)
        XCTAssertNil(none, "a layer it does not offer")

        let map = MiniMap(world: world)
        let projection = NetworkOverviewProjection(region: map.region, size: Self.fullSheet, showing: map.overviewFocus())
        let hour = try XCTUnwrap((0..<24).first { !flow.flow.strokes(at: $0).isEmpty })
        let strokes = flow.strokes(at: hour, projection: projection)
        XCTAssertFalse(strokes.isEmpty)
        XCTAssertTrue(strokes.allSatisfy { $0.width >= 1.5 && $0.width <= 6 && $0.from != $0.to })
        XCTAssertEqual(strokes.last?.color, flow.flow.strokes(at: hour).last?.color, "the busiest on top")
    }

    /// The two ways of one track lie side by side, each on the left of the
    /// way it is ridden.
    func testTheTwoWaysOfATrackLieSideBySide() throws {
        let world = DemoWorld.make(in: .english)
        let edge = try XCTUnwrap(world.network.edges.first { $0.curve == .straight })
        let length = try XCTUnwrap(world.trackGeometry(of: edge.id)).length
        func section(forward: Bool) -> SectionFlow.Section {
            SectionFlow.Section(
                pieces: [.init(edge: edge.id, start: 0, end: length, forward: forward)],
                from: StationID(rawValue: forward ? 1 : 2), to: StationID(rawValue: forward ? 2 : 1), lines: [LineID(rawValue: 1)],
                loads: Array(repeating: 100, count: 24), capacities: Array(repeating: 200, count: 24)
            )
        }
        let flow = NetworkOverviewFlow(flow: SectionFlow(sections: [section(forward: true), section(forward: false)], hasPlan: true), world: world)
        let map = MiniMap(world: world)
        let strokes = flow.strokes(at: 8, projection: NetworkOverviewProjection(region: map.region, size: Self.fullSheet, showing: map.overviewFocus()))
        XCTAssertEqual(strokes.count, 2)
        let out = strokes[0], back = strokes[1]
        let apart = hypot(out.from.x - back.to.x, out.from.y - back.to.y)
        XCTAssertEqual(apart, out.width, accuracy: 1e-6, "edge to edge")
        // Left of the way out: turning from its direction to the offset is
        // anticlockwise on a screen whose y runs down.
        let along = (x: out.to.x - out.from.x, y: out.to.y - out.from.y)
        let across = (x: out.from.x - back.to.x, y: out.from.y - back.to.y)
        XCTAssertLessThan(along.x * across.y - along.y * across.x, 0)
    }

    // MARK: - In the app

    private static let views = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Views")

    private func source(_ file: String) throws -> String {
        try String(contentsOf: Self.views.appendingPathComponent(file), encoding: .utf8)
    }

    private func type(_ opening: String, in text: String) throws -> String {
        let start = try XCTUnwrap(text.range(of: "\n" + opening), opening)
        let end = try XCTUnwrap(text.range(of: "\n}\n", range: start.upperBound..<text.endIndex), opening)
        return String(text[start.lowerBound..<end.upperBound])
    }

    /// A station flown to stands over the half sheet, not behind it, at
    /// every distance and heading, seen from as far.
    func testAPlaceFlownToStandsOverTheHalfSheet() throws {
        for distance in [Float(150), 600, 3_000, 12_000] {
            for heading in [Float(0), 1.2, -2.5] {
                let place = Map3DPoint(400, 12, -900)
                let camera = Map3DCamera(target: place, distance: distance, heading: heading, viewport: (393, 852))
                let moved = camera.clearOfOverviewSheet()
                let seen = try XCTUnwrap(moved.screenPoint(of: place), "\(distance) \(heading)")
                XCTAssertEqual(seen.x, 393 / 2, accuracy: 1)
                XCTAssertEqual(seen.y, 852 / 3, accuracy: 1)
                XCTAssertEqual(moved.distance, camera.distance)
                XCTAssertEqual(moved.tilt, camera.tilt)
            }
        }
    }

    /// Its trains are read only by the map page's own loop, so closed, or
    /// on a list, it works out none; and it reads the world the 3D map does.
    func testTheTrainsAreReadOnlyWhileTheMapShows() throws {
        let text = try source("MiniMapView.swift")
        XCTAssertEqual(text.components(separatedBy: "NetworkOverviewTrains(world:").count - 1, 1)
        let map = try type("private struct NetworkOverviewMap: View {", in: text)
        XCTAssertTrue(map.contains("NetworkOverviewTrains(world: session.map3DWorld)"))
        XCTAssertTrue(map.contains("NetworkOverviewTrains.refreshInterval"))
        XCTAssertFalse(text.contains("session.world"), "under the 3D map only map3DWorld tells of a change")
        XCTAssertFalse(try source("Map3D/Map3DPreviewScreen.swift").contains("NetworkOverviewTrains"))
    }

    /// One panel like the others: no sheet of its own, never leaving 3D.
    func testItIsOneOfTheGamesPanelsAndNeverLeavesTheThreeDMap() throws {
        let panel = try type("struct NetworkOverviewPanel: View {", in: source("MiniMapView.swift"))
        XCTAssertFalse(panel.contains(".sheet("))
        XCTAssertFalse(panel.contains("showsMap3D"))
        let screen = try source("Map3D/Map3DPreviewScreen.swift")
        XCTAssertTrue(screen.contains("case .networkOverview: overview.page == .stations ? .stations : nil"))
        XCTAssertTrue(screen.contains("goal.clearOfOverviewSheet()"), "a station picked stands clear of the half sheet")
        XCTAssertTrue(screen.contains("NetworkOverviewOpenButton("))
    }
}
