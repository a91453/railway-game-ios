import Foundation
import GameCore
import GamePresentation
import XCTest

/// ARCHITECTURE decision 116: the whole map, small, with the track, the
/// lines through their stops and the stations, a frame round what the map
/// view shows, and a tap that goes there.
final class MiniMapTests: XCTestCase {
    private static let alpha = StationID(rawValue: 1)
    private static let beta = StationID(rawValue: 2)

    func testAnEmptyWorldIsJustItsGround() throws {
        let world = try makeWorld(width: 8_192, height: 4_096)
        let map = MiniMap(world: world)
        XCTAssertEqual(map.region, WorldRegion(minX: 0, minY: 0, maxX: 8_192, maxY: 4_096))
        XCTAssertEqual(map.track, [])
        XCTAssertEqual(map.lines, [])
        XCTAssertEqual(map.stations, [])
    }

    func testTheTrackTheStationsAndALineThroughItsStops() throws {
        var world = try makeWorld(width: 8_192, height: 4_096, balance: 100_000)
        for (name, x) in [("Alpha", 1), ("Beta", 3)] {
            try world.buildStation(named: name, at: TestLine.centre(x, 0))
        }
        try world.createLine(named: "Main", stops: [Self.beta, Self.alpha])
        let west = try world.buildTrackNode(at: WorldCoordinate(x: 512, y: 1_536))
        let east = try world.buildTrackNode(at: WorldCoordinate(x: 1_536, y: 1_536))
        _ = try world.buildTrackEdge(from: west, to: east)
        let map = MiniMap(world: world)
        XCTAssertEqual(map.track, [MiniMap.Segment(from: .init(x: 512, y: 1_536), to: .init(x: 1_536, y: 1_536))])
        let points = [Self.alpha, Self.beta].map { id -> MiniMap.WorldPoint in
            let location = world.station(id: id)!.location
            return MiniMap.WorldPoint(x: Double(location.x), y: Double(location.y))
        }
        XCTAssertEqual(map.stations, points)
        XCTAssertEqual(map.lines, [MiniMap.Line(id: LineID(rawValue: 1), color: nil, stops: [points[1], points[0]])])
    }

    func testARingGoesBackToItsFirstStop() throws {
        var world = try makeWorld(width: 8_192, height: 4_096, balance: 100_000)
        for (name, x) in [("Alpha", 1), ("Beta", 3), ("Gamma", 5)] {
            try world.buildStation(named: name, at: TestLine.centre(x, 0))
        }
        let line = try world.createLine(named: "Loop", stops: [Self.alpha, Self.beta, StationID(rawValue: 3)])
        try world.setLineRing(line.id, to: true)
        let stops = try XCTUnwrap(MiniMap(world: world).lines.first?.stops)
        XCTAssertEqual(stops.count, 4)
        XCTAssertEqual(stops.first, stops.last)
    }

    /// Decision 1847: each station's ID and name, a depot marked as one.
    func testTheStationsCarryTheirIDsAndNames() async throws {
        var world = try makeWorld(width: 8_192, height: 4_096, balance: 100_000)
        for (name, x) in [("Alpha", 1), ("Beta", 3)] {
            try world.buildStation(named: name, at: TestLine.centre(x, 0))
        }
        try world.setStationDepot(Self.beta, to: true)
        let map = MiniMap(world: world)
        XCTAssertEqual(map.stationMarks.map(\.id), [Self.alpha, Self.beta])
        XCTAssertEqual(map.stationMarks.map(\.name), ["Alpha", "Beta"])
        XCTAssertEqual(map.stationMarks.map(\.isDepot), [false, true])
        XCTAssertEqual(map.stationMarks.map(\.point), map.stations)
        let built = await MiniMap.build(world: world)
        XCTAssertEqual(built, map)
    }

    /// Decision 1847: the contract the small map's cost rests on. It is
    /// worked out again only when the network changes, so neither it nor
    /// its key may hold a train or the clock: trains running for minutes
    /// leave both as they were.
    func testNeitherTheMapNorItsKeyKnowsTheClockOrATrain() throws {
        var world = DemoWorld.make(in: .english)
        try world.advance(ticks: 60)
        let map = MiniMap(world: world), key = MiniMapWorldKey(world: world, commandRevision: 3)
        let clock = world.clock.now, trains = world.trains.map(\.position)
        for _ in 0..<20 where world.trains.map(\.position) == trains { try world.advance(ticks: 30) }
        XCTAssertNotEqual(world.clock.now, clock)
        XCTAssertNotEqual(world.trains.map(\.position), trains, "trains ran")
        XCTAssertEqual(MiniMap(world: world), map)
        XCTAssertEqual(MiniMapWorldKey(world: world, commandRevision: 3), key)

        for (name, mirror) in [("MiniMap", Mirror(reflecting: map)), ("MiniMapWorldKey", Mirror(reflecting: key))] {
            let labels = mirror.children.compactMap(\.label)
            XCTAssertFalse(labels.isEmpty)
            for label in labels {
                for word in ["train", "clock", "time", "tick", "second", "minute", "hour", "now"] {
                    XCTAssertFalse(label.lowercased().contains(word), "\(name).\(label): what moves belongs in NetworkOverviewTrains")
                }
            }
        }
    }

    func testTheSizeKeepsTheMapsShapeAndATappableWidth() {
        let wide = WorldRegion(minX: 0, minY: 0, maxX: 2_000, maxY: 1_000)
        XCTAssertEqual(MiniMap.size(of: wide, longestSide: 120), ScreenSize(width: 120, height: 60))
        let tall = WorldRegion(minX: 0, minY: 0, maxX: 1_000, maxY: 2_000)
        XCTAssertEqual(MiniMap.size(of: tall, longestSide: 120), ScreenSize(width: 60, height: 120))
        // Taiwan-like: ten times as tall as wide.
        let thin = WorldRegion(minX: 0, minY: 0, maxX: 100, maxY: 1_000)
        XCTAssertEqual(MiniMap.size(of: thin, longestSide: 120), ScreenSize(width: MiniMap.shortestSide, height: 120))
    }

    func testTheProjectionFitsTheMapAndATapGoesBack() {
        // A 2:1 map in a square: half a side of margin above and below.
        let region = WorldRegion(minX: 1_000, minY: 0, maxX: 5_000, maxY: 2_000)
        let projection = MiniMapProjection(region: region, size: ScreenSize(width: 100, height: 100))
        XCTAssertEqual(projection.scale, 0.025)
        XCTAssertEqual(projection.origin, ScreenPoint(x: 0, y: 25))
        XCTAssertEqual(projection.screenPoint(of: .init(x: 3_000, y: 1_000)), ScreenPoint(x: 50, y: 50))
        XCTAssertEqual(projection.worldPoint(at: ScreenPoint(x: 50, y: 50)), .init(x: 3_000, y: 1_000))
        // In the margin: to the map's nearest edge.
        XCTAssertEqual(projection.worldPoint(at: ScreenPoint(x: 10, y: 5)), .init(x: 1_400, y: 0))
    }

    func testTheFrameIsCutToTheMap() throws {
        let region = WorldRegion(minX: 0, minY: 0, maxX: 4_000, maxY: 4_000)
        let projection = MiniMapProjection(region: region, size: ScreenSize(width: 100, height: 100))
        let inside = try XCTUnwrap(projection.frame(of: WorldRegion(minX: 1_000, minY: 1_000, maxX: 2_000, maxY: 3_000)))
        XCTAssertEqual(inside.topLeft, ScreenPoint(x: 25, y: 25))
        XCTAssertEqual(inside.bottomRight, ScreenPoint(x: 50, y: 75))
        let overhanging = try XCTUnwrap(projection.frame(of: WorldRegion(minX: -1_000, minY: 3_000, maxX: 1_000, maxY: 6_000)))
        XCTAssertEqual(overhanging.topLeft, ScreenPoint(x: 0, y: 75))
        XCTAssertEqual(overhanging.bottomRight, ScreenPoint(x: 25, y: 100))
        XCTAssertNil(projection.frame(of: WorldRegion(minX: 5_000, minY: 0, maxX: 6_000, maxY: 1_000)))
    }

    /// IPHLAND: a new real-world game showed an empty frame on the right
    /// of the map: nothing drawn yet, and the view showing all of it.
    func testItIsShownOnlyWithSomethingToDrawAndSomewhereToGo() {
        let region = WorldRegion(minX: 0, minY: 0, maxX: 4_000, maxY: 4_000)
        let part = WorldRegion(minX: 1_000, minY: 1_000, maxX: 2_000, maxY: 2_000)
        let all = WorldRegion(minX: -500, minY: -100, maxX: 4_200, maxY: 4_000)
        let empty = MiniMap(region: region)
        XCTAssertFalse(empty.isShown(beside: part), "Nothing drawn")
        XCTAssertFalse(empty.isShown(beside: all))
        let station = MiniMap(region: region, stationMarks: [.init(id: Self.alpha, name: "Alpha", point: .init(x: 100, y: 100))])
        XCTAssertTrue(station.isShown(beside: part))
        XCTAssertFalse(station.isShown(beside: all), "The view already shows all of it")
        XCTAssertFalse(station.isShown(beside: region), "Exactly all of it")
        let track = MiniMap(region: region, track: [.init(from: .init(x: 0, y: 0), to: .init(x: 10, y: 0))])
        XCTAssertTrue(track.isShown(beside: part), "Track alone, no station yet")
        // Wider than the map but not as tall: somewhere left to go.
        XCTAssertTrue(track.isShown(beside: WorldRegion(minX: -500, minY: 1_000, maxX: 4_500, maxY: 2_000)))
        XCTAssertFalse(empty.hasContent)
        XCTAssertTrue(station.hasContent)
        XCTAssertTrue(track.hasContent)
    }

    // MARK: - Decision 1648 (`YEO-2`): 3D camera FOV cone on the corner minimap

    func testCameraConeCardinalHeadingsNorthEastSouthWest() throws {
        let region = WorldRegion(minX: 0, minY: 0, maxX: 4_000, maxY: 4_000)
        let projection = MiniMapProjection(region: region, size: ScreenSize(width: 120, height: 120))
        let centre = MiniMap.WorldPoint(x: 2_000, y: 2_000)
        // scale = 0.03 pt/unit -> 1_000 world units = 30 pt (strictly inside 14...50.4).
        let fov = Double.pi / 3 // 60°

        func assertPoint(_ actual: ScreenPoint, x: Double, y: Double, accuracy: Double = 1e-6, _ label: String) {
            XCTAssertEqual(actual.x, x, accuracy: accuracy, "\(label) x")
            XCTAssertEqual(actual.y, y, accuracy: accuracy, "\(label) y")
        }

        // North (heading = 0): centre ray straight up (0, -1).
        let north = try XCTUnwrap(projection.cameraCone(at: centre, heading: 0, horizontalFieldOfView: fov, viewRadiusWorld: 1_000, arcSegments: 8))
        assertPoint(north.apex, x: 60, y: 60, "north apex")
        XCTAssertEqual(north.radius, 30, accuracy: 1e-6)
        XCTAssertEqual(north.arcPoints.count, 9)
        XCTAssertEqual(north.polygon.count, 10)
        XCTAssertFalse(north.isApexClamped)
        assertPoint(north.arcPoints[4], x: 60, y: 30, "north mid ray")
        assertPoint(north.arcPoints[0], x: 60 - 15, y: 60 - 30 * cos(.pi / 6), "north left edge (NW)")
        assertPoint(north.arcPoints[8], x: 60 + 15, y: 60 - 30 * cos(.pi / 6), "north right edge (NE)")

        // East (heading = +π/2): centre ray straight right (+1, 0).
        let east = try XCTUnwrap(projection.cameraCone(at: centre, heading: .pi / 2, horizontalFieldOfView: fov, viewRadiusWorld: 1_000, arcSegments: 8))
        assertPoint(east.arcPoints[4], x: 90, y: 60, "east mid ray")
        assertPoint(east.arcPoints[0], x: 60 + 30 * cos(.pi / 6), y: 60 - 15, "east left edge (ENE)")
        assertPoint(east.arcPoints[8], x: 60 + 30 * cos(.pi / 6), y: 60 + 15, "east right edge (ESE)")

        // South (heading = +π and -π): centre ray straight down (0, +1).
        let south = try XCTUnwrap(projection.cameraCone(at: centre, heading: .pi, horizontalFieldOfView: fov, viewRadiusWorld: 1_000, arcSegments: 8))
        let southNeg = try XCTUnwrap(projection.cameraCone(at: centre, heading: -.pi, horizontalFieldOfView: fov, viewRadiusWorld: 1_000, arcSegments: 8))
        assertPoint(south.arcPoints[4], x: 60, y: 90, "south mid ray")
        assertPoint(south.arcPoints[0], x: 60 + 15, y: 60 + 30 * cos(.pi / 6), "south left edge (SE)")
        assertPoint(south.arcPoints[8], x: 60 - 15, y: 60 + 30 * cos(.pi / 6), "south right edge (SW)")
        XCTAssertEqual(south.heading, .pi, accuracy: 1e-9)
        XCTAssertEqual(southNeg.heading, .pi, accuracy: 1e-9)
        assertPoint(southNeg.arcPoints[4], x: 60, y: 90, "south (-π) mid ray")

        // West (heading = -π/2 and wrapped 3π/2): centre ray straight left (-1, 0).
        let west = try XCTUnwrap(projection.cameraCone(at: centre, heading: -.pi / 2, horizontalFieldOfView: fov, viewRadiusWorld: 1_000, arcSegments: 8))
        let westWrapped = try XCTUnwrap(projection.cameraCone(at: centre, heading: 3 * .pi / 2, horizontalFieldOfView: fov, viewRadiusWorld: 1_000, arcSegments: 8))
        assertPoint(west.arcPoints[4], x: 30, y: 60, "west mid ray")
        assertPoint(west.arcPoints[0], x: 60 - 30 * cos(.pi / 6), y: 60 + 15, "west left edge (WSW)")
        assertPoint(west.arcPoints[8], x: 60 - 30 * cos(.pi / 6), y: 60 - 15, "west right edge (WNW)")
        XCTAssertEqual(west.heading, -.pi / 2, accuracy: 1e-9)
        XCTAssertEqual(westWrapped.heading, -.pi / 2, accuracy: 1e-9)
        assertPoint(westWrapped.arcPoints[4], x: 30, y: 60, "west (3π/2) mid ray")
    }

    func testCameraConeClampsZoomRadiusAndFieldOfView() throws {
        let region = WorldRegion(minX: 0, minY: 0, maxX: 4_000, maxY: 4_000)
        let square = MiniMapProjection(region: region, size: ScreenSize(width: 120, height: 120))
        let centre = MiniMap.WorldPoint(x: 2_000, y: 2_000)
        let bounds = MiniMapCameraCone.radiusBounds(for: square.size)

        // Very zoomed in (or zero world radius): clamped up to minimumRadius so it stays readable.
        let near = try XCTUnwrap(square.cameraCone(at: centre, heading: 0, horizontalFieldOfView: .pi / 3, viewRadiusWorld: 10))
        let zero = try XCTUnwrap(square.cameraCone(at: centre, heading: 0, horizontalFieldOfView: .pi / 3, viewRadiusWorld: 0))
        XCTAssertEqual(near.radius, MiniMapCameraCone.minimumRadius, accuracy: 1e-6)
        XCTAssertEqual(zero.radius, MiniMapCameraCone.minimumRadius, accuracy: 1e-6)

        // Mid zoom: proportional to viewRadiusWorld * scale.
        let mid = try XCTUnwrap(square.cameraCone(at: centre, heading: 0, horizontalFieldOfView: .pi / 3, viewRadiusWorld: 1_000))
        XCTAssertEqual(mid.radius, 30, accuracy: 1e-6)

        // Very zoomed out: capped to radiusBounds.upperBound so it never overwhelms the minimap.
        let far = try XCTUnwrap(square.cameraCone(at: centre, heading: 0, horizontalFieldOfView: .pi / 3, viewRadiusWorld: 200_000))
        XCTAssertEqual(far.radius, bounds.upperBound, accuracy: 1e-6)
        XCTAssertLessThan(near.radius, mid.radius)
        XCTAssertLessThan(mid.radius, far.radius)

        // Narrow Taiwan-like minimap: upper radius respects shortestSide share.
        let thinRegion = WorldRegion(minX: 0, minY: 0, maxX: 1_000, maxY: 10_000)
        let thinSize = MiniMap.size(of: thinRegion, longestSide: 120)
        let thinProjection = MiniMapProjection(region: thinRegion, size: thinSize)
        let thinFar = try XCTUnwrap(thinProjection.cameraCone(at: .init(x: 500, y: 5_000), heading: 0, horizontalFieldOfView: .pi / 3, viewRadiusWorld: 500_000))
        XCTAssertEqual(thinFar.radius, thinSize.width * MiniMapCameraCone.maximumShortestSideShare, accuracy: 1e-6)

        // FOV clamping.
        let narrowFov = try XCTUnwrap(square.cameraCone(at: centre, heading: 0, horizontalFieldOfView: 0.01, viewRadiusWorld: 1_000))
        let wideFov = try XCTUnwrap(square.cameraCone(at: centre, heading: 0, horizontalFieldOfView: 3.1, viewRadiusWorld: 1_000))
        XCTAssertEqual(narrowFov.fieldOfView, MiniMapCameraCone.minimumFieldOfView, accuracy: 1e-6)
        XCTAssertEqual(wideFov.fieldOfView, MiniMapCameraCone.maximumFieldOfView, accuracy: 1e-6)
    }

    func testCameraConeClipsNearEdgesAndGuardsAgainstOutOfBoundsAndNaN() throws {
        let region = WorldRegion(minX: 0, minY: 0, maxX: 4_000, maxY: 4_000)
        let size = ScreenSize(width: 120, height: 120)
        let projection = MiniMapProjection(region: region, size: size)

        // Near top-right corner looking northeast: clipped cleanly inside 0...120 × 0...120.
        let corner = try XCTUnwrap(projection.cameraCone(
            at: .init(x: 3_800, y: 200),
            heading: .pi / 4,
            horizontalFieldOfView: .pi / 2,
            viewRadiusWorld: 2_000
        ))
        XCTAssertFalse(corner.isApexClamped)
        XCTAssertGreaterThanOrEqual(corner.polygon.count, 3)
        for point in [corner.apex] + corner.arcPoints + corner.polygon {
            XCTAssertTrue(point.x.isFinite && point.y.isFinite, "All cone vertices must stay finite")
            XCTAssertGreaterThanOrEqual(point.x, -1e-9)
            XCTAssertLessThanOrEqual(point.x, size.width + 1e-9)
            XCTAssertGreaterThanOrEqual(point.y, -1e-9)
            XCTAssertLessThanOrEqual(point.y, size.height + 1e-9)
        }

        // Camera far outside map region: apex clamps to nearest corner with finite clipped vertices.
        let outside = try XCTUnwrap(projection.cameraCone(
            at: .init(x: -5_000, y: 9_000),
            heading: .pi / 4,
            horizontalFieldOfView: .pi / 3,
            viewRadiusWorld: 1_000
        ))
        XCTAssertTrue(outside.isApexClamped)
        XCTAssertEqual(outside.apex.x, 0, accuracy: 1e-6)
        XCTAssertEqual(outside.apex.y, 120, accuracy: 1e-6)
        for point in [outside.apex] + outside.arcPoints + outside.polygon {
            XCTAssertTrue(point.x.isFinite && point.y.isFinite)
            XCTAssertGreaterThanOrEqual(point.x, -1e-9)
            XCTAssertLessThanOrEqual(point.x, size.width + 1e-9)
            XCTAssertGreaterThanOrEqual(point.y, -1e-9)
            XCTAssertLessThanOrEqual(point.y, size.height + 1e-9)
        }

        // Non-finite or invalid inputs return nil without crashing or propagating NaN.
        let valid = MiniMap.WorldPoint(x: 2_000, y: 2_000)
        XCTAssertNil(projection.cameraCone(at: .init(x: .nan, y: 2_000), heading: 0, horizontalFieldOfView: 1, viewRadiusWorld: 500))
        XCTAssertNil(projection.cameraCone(at: .init(x: 2_000, y: .infinity), heading: 0, horizontalFieldOfView: 1, viewRadiusWorld: 500))
        XCTAssertNil(projection.cameraCone(at: valid, heading: .nan, horizontalFieldOfView: 1, viewRadiusWorld: 500))
        XCTAssertNil(projection.cameraCone(at: valid, heading: -.infinity, horizontalFieldOfView: 1, viewRadiusWorld: 500))
        XCTAssertNil(projection.cameraCone(at: valid, heading: 0, horizontalFieldOfView: .nan, viewRadiusWorld: 500))
        XCTAssertNil(projection.cameraCone(at: valid, heading: 0, horizontalFieldOfView: 0, viewRadiusWorld: 500))
        XCTAssertNil(projection.cameraCone(at: valid, heading: 0, horizontalFieldOfView: -0.5, viewRadiusWorld: 500))
        XCTAssertNil(projection.cameraCone(at: valid, heading: 0, horizontalFieldOfView: 1, viewRadiusWorld: .nan))
        XCTAssertNil(projection.cameraCone(at: valid, heading: 0, horizontalFieldOfView: 1, viewRadiusWorld: -1))
        XCTAssertNil(projection.cameraCone(at: valid, heading: 0, horizontalFieldOfView: 1, viewRadiusWorld: .infinity))

        let degenerate = MiniMapProjection(region: region, size: ScreenSize(width: 0, height: 120))
        XCTAssertNil(degenerate.cameraCone(at: valid, heading: 0, horizontalFieldOfView: 1, viewRadiusWorld: 500))

        // worldPoint(at:) also stays finite and within region on NaN/infinite screen coordinates.
        let fallback = projection.worldPoint(at: ScreenPoint(x: .nan, y: .infinity))
        XCTAssertTrue(fallback.x.isFinite && fallback.y.isFinite)
        XCTAssertGreaterThanOrEqual(fallback.x, region.minX)
        XCTAssertLessThanOrEqual(fallback.x, region.maxX)
        XCTAssertGreaterThanOrEqual(fallback.y, region.minY)
        XCTAssertLessThanOrEqual(fallback.y, region.maxY)
    }

    func testTapToWorldPointRoundTripsWithCameraConeApex() throws {
        let region = WorldRegion(minX: 1_000, minY: 2_000, maxX: 9_000, maxY: 6_000)
        let size = MiniMap.size(of: region, longestSide: 120) // 120 × 60
        let projection = MiniMapProjection(region: region, size: size)

        let tap = ScreenPoint(x: 90, y: 15)
        let jumpedWorld = projection.worldPoint(at: tap)
        XCTAssertEqual(jumpedWorld.x, 7_000, accuracy: 1e-6)
        XCTAssertEqual(jumpedWorld.y, 3_000, accuracy: 1e-6)

        let cone = try XCTUnwrap(projection.cameraCone(at: jumpedWorld, heading: .pi / 2, horizontalFieldOfView: .pi / 3, viewRadiusWorld: 1_000))
        XCTAssertEqual(cone.apex.x, tap.x, accuracy: 1e-6)
        XCTAssertEqual(cone.apex.y, tap.y, accuracy: 1e-6)
        XCTAssertFalse(cone.isApexClamped)

        // Tap outside the minimap bounds clamps cleanly to the nearest world edge.
        let outsideTap = projection.worldPoint(at: ScreenPoint(x: -40, y: 200))
        XCTAssertEqual(outsideTap.x, region.minX, accuracy: 1e-6)
        XCTAssertEqual(outsideTap.y, region.maxY, accuracy: 1e-6)
    }

    func testCameraPoseExtractsWorldPositionHeadingFOVAndZoomRadiusFromMap3DCamera() throws {
        let world = try makeWorld(width: 256_000, height: 256_000)
        let scene = Map3DScene(world: world)
        let targetWorld = MiniMap.WorldPoint(x: 160_000, y: 96_000)
        let sceneTarget = scene.point(worldX: targetWorld.x, worldY: targetWorld.y, height: 0)

        let nearCamera = Map3DCamera(target: sceneTarget, distance: 200, heading: .pi / 2, viewport: (width: 844, height: 390))
        let farCamera = Map3DCamera(target: sceneTarget, distance: 4_000, heading: .pi / 2, viewport: (width: 844, height: 390))

        let nearPose = try XCTUnwrap(MiniMapCameraPose(camera: nearCamera, in: scene))
        let farPose = try XCTUnwrap(MiniMapCameraPose(camera: farCamera, in: scene))

        XCTAssertEqual(nearPose.position.x, targetWorld.x, accuracy: 1.0)
        XCTAssertEqual(nearPose.position.y, targetWorld.y, accuracy: 1.0)
        XCTAssertEqual(nearPose.heading, .pi / 2, accuracy: 1e-5)

        let expectedHFov = 2 * atan(tan(Double(Map3DCamera.fieldOfView) / 2) * (844.0 / 390.0))
        XCTAssertEqual(nearPose.horizontalFieldOfView, expectedHFov, accuracy: 1e-5)
        XCTAssertLessThan(nearPose.viewRadiusWorld, farPose.viewRadiusWorld)

        let projection = MiniMapProjection(region: WorldRegion(bounds: world.bounds), size: ScreenSize(width: 120, height: 120))
        let nearCone = try XCTUnwrap(projection.cameraCone(for: nearPose))
        let farCone = try XCTUnwrap(projection.cameraCone(for: farPose))
        XCTAssertLessThanOrEqual(nearCone.radius, farCone.radius)

        var badCamera = nearCamera
        badCamera.heading = .nan
        XCTAssertNil(MiniMapCameraPose(camera: badCamera, in: scene))
    }

    // MARK: - Decision 1662: 3D minimap hot-path throttling, cancellation & contracts

    func testMiniMapWorldKeyStaysStableOnClockTicksAndTracksStructureOrRevision() throws {
        var world = try makeWorld(width: 16_384, height: 16_384, balance: 200_000)
        try world.buildStation(named: "Alpha", at: TestLine.centre(1, 0))
        try world.buildStation(named: "Beta", at: TestLine.centre(3, 0))
        let n1 = try world.buildTrackNode(at: WorldCoordinate(x: 512, y: 1_536))
        let n2 = try world.buildTrackNode(at: WorldCoordinate(x: 1_536, y: 1_536))
        _ = try world.buildTrackEdge(from: n1, to: n2)
        try world.createLine(named: "Main", stops: [Self.alpha, Self.beta])

        let baseline = MiniMapWorldKey(world: world, commandRevision: 7)

        // Advancing simulation time alone never changes the minimap world key.
        var ticked = world
        try ticked.advance(ticks: 60)
        XCTAssertEqual(MiniMapWorldKey(world: ticked, commandRevision: 7), baseline)

        // Player commands increment commandRevision and invalidate the key immediately.
        XCTAssertNotEqual(MiniMapWorldKey(world: world, commandRevision: 8), baseline)

        // Structural changes (node, edge, station, line) also invalidate the key directly.
        var withExtraNode = world
        let n3 = try withExtraNode.buildTrackNode(at: WorldCoordinate(x: 2_560, y: 1_536))
        XCTAssertNotEqual(MiniMapWorldKey(world: withExtraNode, commandRevision: 7), baseline)

        var withExtraEdge = withExtraNode
        _ = try withExtraEdge.buildTrackEdge(from: n2, to: n3)
        XCTAssertNotEqual(
            MiniMapWorldKey(world: withExtraEdge, commandRevision: 7),
            MiniMapWorldKey(world: withExtraNode, commandRevision: 7)
        )

        var withExtraStation = world
        try withExtraStation.buildStation(named: "Gamma", at: TestLine.centre(5, 0))
        XCTAssertNotEqual(MiniMapWorldKey(world: withExtraStation, commandRevision: 7), baseline)

        var withExtraLine = world
        try withExtraLine.createLine(named: "Branch", stops: [Self.beta, Self.alpha])
        XCTAssertNotEqual(MiniMapWorldKey(world: withExtraLine, commandRevision: 7), baseline)
    }

    func testAsyncBuildMatchesSyncInitializerAndRespectsCancellation() async throws {
        var world = try makeWorld(width: 8_192, height: 4_096, balance: 100_000)
        for (name, x) in [("Alpha", 1), ("Beta", 3), ("Gamma", 5)] {
            try world.buildStation(named: name, at: TestLine.centre(x, 0))
        }
        let west = try world.buildTrackNode(at: WorldCoordinate(x: 512, y: 1_536))
        let east = try world.buildTrackNode(at: WorldCoordinate(x: 1_536, y: 1_536))
        _ = try world.buildTrackEdge(from: west, to: east)
        let line = try world.createLine(named: "Loop", stops: [Self.alpha, Self.beta, StationID(rawValue: 3)])
        try world.setLineRing(line.id, to: true)

        let snapshot = world
        let built = await MiniMap.build(world: snapshot)
        XCTAssertEqual(built, MiniMap(world: snapshot))

        let cancelledResult: MiniMap? = await withTaskGroup(of: MiniMap?.self) { group in
            group.cancelAll()
            group.addTask {
                await MiniMap.build(world: snapshot)
            }
            return await group.next() ?? nil
        }
        XCTAssertNil(cancelledResult)
    }

    func testCameraPoseTrackerSuppressesWhileCollapsedAndSyncsImmediatelyOnExpand() throws {
        let originX = 100_000.0, originY = 80_000.0
        let startCamera = Map3DCamera(
            target: Map3DPoint(0, 0, 0),
            distance: 600,
            heading: 0,
            viewport: (width: 844, height: 390)
        )
        let movedCamera = Map3DCamera(
            target: Map3DPoint(500, 0, -300),
            distance: 900,
            heading: .pi / 2,
            viewport: (width: 844, height: 390)
        )
        let startSample = MiniMapCameraPoseTracker.Sample(camera: startCamera, originX: originX, originY: originY)
        let movedSample = MiniMapCameraPoseTracker.Sample(camera: movedCamera, originX: originX, originY: originY)

        var tracker = MiniMapCameraPoseTracker(isActive: false)
        XCTAssertFalse(tracker.shouldPublish(startSample, at: 1.0))
        XCTAssertFalse(tracker.shouldPublish(startSample, at: 1.0, force: true))
        XCTAssertFalse(tracker.update(startSample, at: 1.0, force: true))
        XCTAssertNil(tracker.currentPose, "Collapsed minimap must not publish poses")

        // Moving 500 m while collapsed updates only the cached sample, never currentPose.
        XCTAssertFalse(tracker.update(movedSample, at: 2.0))
        XCTAssertNil(tracker.currentPose)

        // Expanding immediately syncs the latest camera pose without waiting for the next frame.
        XCTAssertTrue(tracker.setActive(true, at: 2.01))
        let expectedMoved = try XCTUnwrap(MiniMapCameraPose(camera: movedCamera, originX: originX, originY: originY))
        XCTAssertEqual(tracker.currentPose, expectedMoved)

        // Redundant setActive(true) while already active does not republish.
        XCTAssertFalse(tracker.setActive(true, at: 2.02))

        // Collapsing freezes pose; camera movement while collapsed emits no updates.
        XCTAssertFalse(tracker.setActive(false, at: 3.0))
        let farCamera = Map3DCamera(
            target: Map3DPoint(1_500, 0, 400),
            distance: 1_200,
            heading: -.pi / 2,
            viewport: (width: 844, height: 390)
        )
        let farSample = MiniMapCameraPoseTracker.Sample(camera: farCamera, originX: originX, originY: originY)
        XCTAssertFalse(tracker.update(farSample, at: 4.0))
        XCTAssertEqual(tracker.currentPose, expectedMoved, "Pose stays untouched while collapsed")

        // Re-expanding immediately jumps to the latest recorded pose.
        XCTAssertTrue(tracker.setActive(true, at: 4.005))
        let expectedFar = try XCTUnwrap(MiniMapCameraPose(camera: farCamera, originX: originX, originY: originY))
        XCTAssertEqual(tracker.currentPose, expectedFar)
    }

    func testCameraPoseTrackerTimeAndDeltaThresholds() throws {
        let originX = 128_000.0, originY = 128_000.0
        let baseCamera = Map3DCamera(
            target: Map3DPoint(100, 0, 100),
            distance: 500,
            heading: 0.2,
            viewport: (width: 844, height: 390)
        )
        let baseSample = MiniMapCameraPoseTracker.Sample(camera: baseCamera, originX: originX, originY: originY)

        var tracker = MiniMapCameraPoseTracker(isActive: true)
        XCTAssertTrue(tracker.update(baseSample, at: 10.0))
        let initialPose = try XCTUnwrap(tracker.currentPose)

        // Large movement within the 30 Hz throttle window (< 33.3 ms) is suppressed.
        var bigMove = baseCamera
        bigMove.target = Map3DPoint(400, 0, 100)
        let bigMoveSample = MiniMapCameraPoseTracker.Sample(camera: bigMove, originX: originX, originY: originY)
        XCTAssertFalse(tracker.shouldPublish(bigMoveSample, at: 10.010))
        XCTAssertFalse(tracker.update(bigMoveSample, at: 10.020))
        XCTAssertEqual(tracker.currentPose, initialPose)

        // Once the throttle window elapses, sub-threshold jitter still does not trigger a redraw.
        var jitter = baseCamera
        jitter.target = Map3DPoint(100.3, 0, 100.3)
        jitter.heading = 0.2 + 0.002 + 2 * .pi // wrapped equivalent within threshold
        jitter.distance = 502.0 // 0.4% < 1%
        let jitterSample = MiniMapCameraPoseTracker.Sample(camera: jitter, originX: originX, originY: originY)
        XCTAssertFalse(tracker.hasMeaningfulDelta(from: baseSample, to: jitterSample))
        XCTAssertFalse(tracker.update(jitterSample, at: 10.050))
        XCTAssertEqual(tracker.currentPose, initialPose)

        // Crossing position threshold after the interval publishes.
        var moved = baseCamera
        moved.target = Map3DPoint(102.0, 0, 100)
        let movedSample = MiniMapCameraPoseTracker.Sample(camera: moved, originX: originX, originY: originY)
        XCTAssertTrue(tracker.hasMeaningfulDelta(from: baseSample, to: movedSample))
        XCTAssertTrue(tracker.update(movedSample, at: 10.050))

        // Crossing heading threshold publishes after interval.
        var rotated = moved
        rotated.heading += 0.02
        let rotatedSample = MiniMapCameraPoseTracker.Sample(camera: rotated, originX: originX, originY: originY)
        XCTAssertTrue(tracker.update(rotatedSample, at: 10.100))

        // Crossing distance threshold (relative >= 1%) publishes after interval.
        var zoomed = rotated
        zoomed.distance = 520
        let zoomedSample = MiniMapCameraPoseTracker.Sample(camera: zoomed, originX: originX, originY: originY)
        XCTAssertTrue(tracker.update(zoomedSample, at: 10.150))

        // Crossing tilt threshold publishes after interval.
        var tilted = zoomed
        tilted.pitch = zoomed.tilt + 0.02
        let tiltedSample = MiniMapCameraPoseTracker.Sample(camera: tilted, originX: originX, originY: originY)
        XCTAssertTrue(tracker.update(tiltedSample, at: 10.200))

        // Forced update (e.g. direct drag on the minimap) bypasses the time window while active.
        var dragged = tilted
        dragged.target = Map3DPoint(250, 0, 250)
        let draggedSample = MiniMapCameraPoseTracker.Sample(camera: dragged, originX: originX, originY: originY)
        XCTAssertTrue(tracker.update(draggedSample, at: 10.205, force: true))

        // Scene origin shift or viewport resize is treated as meaningful.
        let shiftedOrigin = MiniMapCameraPoseTracker.Sample(camera: dragged, originX: originX + 512, originY: originY)
        XCTAssertTrue(tracker.hasMeaningfulDelta(from: draggedSample, to: shiftedOrigin))
        var resized = dragged
        resized.viewport = (width: 390, height: 844)
        XCTAssertTrue(tracker.hasMeaningfulDelta(
            from: draggedSample,
            to: MiniMapCameraPoseTracker.Sample(camera: resized, originX: originX, originY: originY)
        ))

        // Non-finite camera clears pose safely.
        var bad = dragged
        bad.heading = .nan
        XCTAssertTrue(tracker.update(
            MiniMapCameraPoseTracker.Sample(camera: bad, originX: originX, originY: originY),
            at: 10.300
        ))
        XCTAssertNil(tracker.currentPose)
    }

    func testMap3DMiniMapSourceContractsAndLocalization() throws {
        let viewsDir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Views")

        func readView(_ rel: String) throws -> String {
            try String(contentsOf: viewsDir.appendingPathComponent(rel), encoding: .utf8)
        }

        func typeBlock(_ opening: String, in source: String) throws -> String {
            let start = try XCTUnwrap(source.range(of: "\n" + opening), opening)
            let end = try XCTUnwrap(source.range(of: "\n}\n", range: start.upperBound..<source.endIndex), opening)
            return String(source[start.lowerBound..<end.upperBound])
        }

        // 1. Map3DMiniMapOverlay must never read state.pose directly (collapsed state stays isolated).
        let overlaySource = try readView("Map3D/Map3DOverlayViews.swift")
        let overlayType = try typeBlock("struct Map3DMiniMapOverlay: View {", in: overlaySource)
        XCTAssertFalse(overlayType.contains("state.pose"), "Map3DMiniMapOverlay must not read state.pose directly")
        XCTAssertTrue(overlayType.contains("@AppStorage(MiniMapView.openKey)"))
        XCTAssertTrue(overlayType.contains("Map3DExpandedMiniMap("))
        XCTAssertTrue(overlayType.contains("MiniMapCollapsedButton("))
        XCTAssertTrue(overlayType.contains("state.setActive("))

        let expandedType = try typeBlock("private struct Map3DExpandedMiniMap: View {", in: overlaySource)
        XCTAssertTrue(expandedType.contains("state.pose"))

        // 2. Map3DPreviewScreen uses MiniMapWorldKey + structured MiniMap.build, excludes discoveryTour.
        let screenSource = try readView("Map3D/Map3DPreviewScreen.swift")
        XCTAssertFalse(screenSource.contains("struct Map3DMiniMapKey"), "Legacy RailwayNetwork-copying key must stay removed")
        XCTAssertTrue(screenSource.contains("MiniMapWorldKey(world: session.map3DWorld, commandRevision: session.commandRevision)"))
        XCTAssertTrue(screenSource.contains("MiniMap.build(world: world)"))
        XCTAssertFalse(screenSource.contains("Task.detached"), "Map3DPreviewScreen must not run unprotected Task.detached")
        XCTAssertTrue(screenSource.contains("&& discoveryTour == nil"))

        // 3. Map3DViewRepresentable passes frame timestamp into updateMiniMapCamera.
        let representableSource = try readView("Map3D/Map3DViewRepresentable.swift")
        XCTAssertTrue(representableSource.contains("updateMiniMapCamera(camera: camera, at: time)"))

        // 4. MiniMapView localizes collapsed button via in-game language and resets drag state on cancellation.
        let miniMapViewSource = try readView("MiniMapView.swift")
        XCTAssertFalse(miniMapViewSource.contains("Text(\"Overview Map\")"))
        XCTAssertTrue(miniMapViewSource.contains("language.text(\"Show the overview map\", \"顯示小地圖\")"))
        XCTAssertTrue(miniMapViewSource.contains("@GestureState private var isJumpGestureActive"))
        XCTAssertTrue(miniMapViewSource.contains(".updating($isJumpGestureActive)"))

        // 5. Trilingual check for the reopen accessibility label.
        XCTAssertEqual(DisplayLanguage.english.text("Show the overview map", "顯示小地圖"), "Show the overview map")
        XCTAssertEqual(DisplayLanguage.traditionalChinese.text("Show the overview map", "顯示小地圖"), "顯示小地圖")
        XCTAssertEqual(DisplayLanguage.japanese.text("Show the overview map", "顯示小地圖"), "ミニマップを表示")
    }
}
