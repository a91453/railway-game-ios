import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2583: the landmarks told of before they come by the window.
final class Map3DWindowSightsTests: XCTestCase {
    private typealias Sights = Map3DWindowSights

    // MARK: On values

    private func landmark(_ id: String = "tower", x: Double, y: Double, height: Double = 100, isLead: Bool = false) -> Sights.Landmark {
        .init(id: id, title: .init("Tower \(id)", "塔 \(id)", "塔 \(id)"), x: x, y: y, height: height, isLead: isLead)
    }

    /// A straight way of `count` places 200 m apart from (0, 0), south when
    /// `dy` is 1 (the plan's y runs south).
    private func way(dx: Double = 0, dy: Double = 1, count: Int = 21, tunnel: ClosedRange<Int>? = nil, turnedFrom: Int = .max) -> [Sights.Spot] {
        (0..<count).map { index in
            let along = Double(index) * 200
            return .init(along: along, x: dx * along, y: dy * along, dx: dx, dy: dy, inTunnel: tunnel?.contains(index) ?? false, isTurned: index >= turnedFrom)
        }
    }

    /// 20 m a second from the clock's zero.
    private func sights(_ landmarks: [Sights.Landmark], along way: [Sights.Spot], endsOpen: Bool = false, inCity: Bool = false) -> [Sights.Sight] {
        Sights.sights(of: landmarks, along: way, endsOpen: endsOpen, inCity: { _ in inCity }, passAt: { $0 / 20 })
    }

    /// East of the line: on the left going south, on the right going north.
    func testTheSideTurnsWithTheWayItRuns() throws {
        let south = way(), north = way(dy: -1)
        let down = try XCTUnwrap(sights([landmark(x: 250, y: 2_050)], along: south).first)
        XCTAssertEqual(down.side, .left)
        XCTAssertEqual(down.along, 2_050, accuracy: 0.01)
        XCTAssertEqual(down.away, 250, accuracy: 0.01)
        XCTAssertEqual(down.passAt, 102.5, accuracy: 0.01)
        XCTAssertEqual(sights([landmark(x: 250, y: -2_050)], along: north).first?.side, .right)
        // And west of it, the other way about; east and west run alike.
        XCTAssertEqual(sights([landmark(x: -250, y: 2_050)], along: south).first?.side, .right)
        XCTAssertEqual(sights([landmark(x: -250, y: -2_050)], along: north).first?.side, .left)
        XCTAssertEqual(sights([landmark(x: 2_050, y: -250)], along: way(dx: 1, dy: 0)).first?.side, .left)
        XCTAssertEqual(sights([landmark(x: -2_050, y: -250)], along: way(dx: -1, dy: 0)).first?.side, .right)
    }

    /// What it would pass only after turning back is not told yet.
    func testNothingPastTheTurn() {
        XCTAssertEqual(sights([landmark(x: 250, y: 3_000)], along: way(turnedFrom: 10)), [])
        XCTAssertEqual(sights([landmark(x: 250, y: 1_000)], along: way(turnedFrom: 10)).map(\.side), [.left])
    }

    func testNothingFromATunnel() throws {
        XCTAssertEqual(sights([landmark(x: 250, y: 2_050)], along: way(tunnel: 0...20)), [])
        XCTAssertEqual(sights([landmark(x: 100, y: 2_050)], along: way(tunnel: 5...15)), [], "ahead before the tunnel, behind after it")
        XCTAssertEqual(sights([landmark(x: 250, y: 400)], along: way(tunnel: 5...15)).map(\.side), [.left])
    }

    func testWhatIsWorthTelling() {
        func told(x: Double, height: Double, isLead: Bool = false, inCity: Bool = false) -> Bool {
            !sights([landmark(x: x, y: 2_050, height: height, isLead: isLead)], along: way(), inCity: inCity).isEmpty
        }
        XCTAssertTrue(told(x: 300, height: 5), "always within 300 m")
        XCTAssertFalse(told(x: 310, height: 29))
        XCTAssertTrue(told(x: 310, height: 30))
        XCTAssertTrue(told(x: 1_500, height: 30))
        XCTAssertTrue(told(x: 1_500, height: 5, isLead: true))
        XCTAssertFalse(told(x: 1_510, height: 300, isLead: true))
        XCTAssertTrue(told(x: 600, height: 30, inCity: true))
        XCTAssertFalse(told(x: 610, height: 300, isLead: true, inCity: true))
        XCTAssertTrue(told(x: 290, height: 5, inCity: true))
    }

    /// Not one already behind, nor one ahead of a way that goes on; the
    /// first to come by first.
    func testOnlyWhatComesBy() {
        XCTAssertEqual(sights([landmark(x: 250, y: -100)], along: way()), [])
        XCTAssertEqual(sights([landmark(x: 250, y: 3_990)], along: way(), endsOpen: true), [])
        XCTAssertEqual(sights([landmark(x: 250, y: 3_990)], along: way()).count, 1)
        XCTAssertEqual(sights([landmark(x: 20, y: 4_900)], along: way()), [], "dead ahead of the last stop")
        XCTAssertEqual(sights([landmark("far", x: 250, y: 3_000), landmark("near", x: -250, y: 1_000)], along: way()).map(\.id), ["near", "far"])
    }

    // MARK: No stations

    /// Every landmark that is a station's own building is left out, and
    /// nothing else of the postcards.
    func testStationsAreNotTold() {
        for spot in PostcardCatalogue.spots {
            let isStation = Map3DLandmarkRegistry.registration(spot.id)?.station != nil
            if isStation { XCTAssertTrue(Sights.isStation(spot.id), spot.id) }
        }
        XCTAssertEqual(PostcardCatalogue.spots.map(\.id).filter(Sights.isStation).sorted(),
                       ["hakata-station", "hk-west-kowloon-station", "jp-station-kagoshima-chuo", "jp-station-kyoto", "tw-station-hsr-tainan", "tw-station-tra-taichung"])
        XCTAssertEqual(sights([landmark("hakata-station", x: 50, y: 2_000)], along: way()), [])
    }

    // MARK: What is told

    private func moment(_ now: Double, speed: GameSpeed = .x1, train: Int = 1, cycle: Int64 = 0, turns: Int = 0, inTunnel: Bool = false) -> Sights.Moment {
        .init(trip: .init(train: train, cycle: cycle, turns: turns), now: now, tenthsPerTick: speed.tenthsPerTick, inTunnel: inTunnel)
    }

    private func sight(_ id: String = "tower", at passAt: Double, side: Map3DWindowSide = .left) -> Sights.Sight {
        .init(id: id, title: .init("Turtle Island", "龜山島", "亀山島"), side: side, along: passAt * 20, away: 200, passAt: passAt)
    }

    func testTheLineAtEachSpeed() {
        var guide = Sights.Guide()
        let ahead = [sight(at: 1_000)]
        XCTAssertNil(guide.line(at: moment(800), of: ahead), "more than three minutes off")
        XCTAssertEqual(guide.line(at: moment(880), of: ahead)?.text(in: .traditionalChinese), "左側，約 2 分鐘後：龜山島")
        XCTAssertEqual(guide.line(at: moment(880), of: ahead)?.text(in: .english), "Left, in about 2 min: Turtle Island")
        XCTAssertEqual(guide.line(at: moment(880), of: ahead)?.text(in: .japanese), "左側、約2分後：亀山島")
        XCTAssertEqual(guide.line(at: moment(880, speed: .x10), of: ahead)?.text(in: .traditionalChinese), "左側，快到了：龜山島")
        for speed in [GameSpeed.x60, .normal, .double, .fast] {
            XCTAssertNil(guide.line(at: moment(880, speed: speed), of: ahead), "\(speed)")
        }
        XCTAssertEqual(guide.line(at: moment(970), of: ahead)?.stage, .soon)
        XCTAssertEqual(guide.line(at: moment(990), of: ahead)?.text(in: .traditionalChinese), "左側：龜山島")
        // Just gone by, it is no longer among those ahead.
        XCTAssertEqual(guide.line(at: moment(1_015), of: [])?.stage, .beside)
        XCTAssertNil(guide.line(at: moment(1_021), of: []))
        XCTAssertEqual(Sights.Guide.stage(seconds: 35, tenthsPerTick: GameSpeed.x10.tenthsPerTick), .beside)
        XCTAssertEqual(Sights.Guide.stage(seconds: 50, tenthsPerTick: GameSpeed.x1.tenthsPerTick), .ahead(minutes: 1))
    }

    func testTheSameLandmarkOnceATrip() {
        var guide = Sights.Guide()
        XCTAssertNotNil(guide.line(at: moment(900), of: [sight(at: 1_000)]))
        XCTAssertNil(guide.line(at: moment(1_100), of: []))
        // The line loops back by it on the same trip, long after.
        XCTAssertNil(guide.line(at: moment(1_900), of: [sight(at: 2_000)]))
        // Turned back, it is told again, out of the other side.
        let back = guide.line(at: moment(1_900, turns: 1), of: [sight(at: 2_000, side: .right)])
        XCTAssertEqual(back?.text(in: .traditionalChinese), "右側，約 2 分鐘後：龜山島")
        // And on the next round.
        XCTAssertNil(guide.line(at: moment(2_100, turns: 1), of: []))
        XCTAssertNotNil(guide.line(at: moment(2_900, cycle: 1), of: [sight(at: 3_000)]))
    }

    func testThreeMinutesBetweenTwo() {
        var guide = Sights.Guide()
        let ahead = [sight("a", at: 1_000), sight("b", at: 1_060), sight("c", at: 1_150)]
        XCTAssertEqual(guide.line(at: moment(900), of: ahead)?.id, "a")
        XCTAssertEqual(guide.line(at: moment(1_010), of: ahead)?.id, "a")
        XCTAssertNil(guide.line(at: moment(1_030), of: ahead), "b waits, and is gone before the three minutes are")
        XCTAssertNil(guide.line(at: moment(1_079), of: ahead))
        XCTAssertEqual(guide.line(at: moment(1_080), of: ahead)?.id, "c")
    }

    func testNothingInATunnelNorSwitchedOff() {
        var guide = Sights.Guide()
        let ahead = [sight(at: 1_000)]
        XCTAssertNil(guide.line(at: moment(880), of: ahead, isEnabled: false))
        XCTAssertNil(guide.line(at: moment(880, inTunnel: true), of: ahead))
        XCTAssertNotNil(guide.line(at: moment(890), of: ahead), "neither counted as told")
        XCTAssertNil(guide.line(at: moment(895, inTunnel: true), of: ahead))
        XCTAssertNotNil(guide.line(at: moment(900), of: ahead))
        XCTAssertNil(guide.line(at: moment(905), of: ahead, isEnabled: false))
        // Another train starts from nothing told.
        XCTAssertNotNil(guide.line(at: moment(910), of: ahead))
        XCTAssertNotNil(guide.line(at: moment(915, train: 2), of: ahead))
    }

    /// The same way, landmarks and hour the Android twin is held to, in
    /// `Map3DWindowSightsEngineTest.kt`: a way that bends, a tunnel, a city
    /// past 4 km, and the speed changed every 50 seconds.
    func testTheLinesOfTheAndroidTwin() {
        var spots: [Sights.Spot] = [], x = 0.0, y = 0.0
        for index in 0..<40 {
            let bearing = Double(index) * 0.1, dx = sin(bearing), dy = cos(bearing)
            spots.append(.init(along: Double(index) * 200, x: x, y: y, dx: dx, dy: dy, inTunnel: (12...15).contains(index), isTurned: index >= 36))
            (x, y) = (x + dx * 200, y + dy * 200)
        }
        let landmarks = (0..<40).map { (index: Int) -> Sights.Landmark in
            let east = Double(index * 7_919 % 6_001) - 1_500, south = Double(index * 104_729 % 5_003) - 2_500
            return landmark("t\(index)", x: east, y: south, height: Double(index * 13 % 60), isLead: index % 5 == 0)
        }
        let found = Sights.sights(of: landmarks, along: spots, endsOpen: true, inCity: { $0.along > 4_000 }, passAt: { $0 / 20 })
        var lines: [String] = found.map { sight -> String in
            let numbers = String(format: "%.1f %.1f %.2f", sight.along, sight.away, sight.passAt)
            return "\(sight.id) \(sight.side.rawValue) \(numbers)"
        }
        var guide = Sights.Guide(), before: String?
        for now in stride(from: 0.0, to: 420, by: 5) {
            let speeds: [GameSpeed] = [.x1, .x1, .x10, .x1, .x60], speed = speeds[Int(now / 50) % speeds.count]
            let line = guide.line(at: moment(now, speed: speed), of: found.filter { $0.passAt >= now })?.text(in: .english)
            if line != before { lines.append("\(Int(now)) \(line ?? "-")") }
            before = line
        }
        XCTAssertEqual(lines, Self.twinLines)
    }

    private static let twinLines: [String] = [
        "t22 right 158.0 1311.0 7.90",
        "t7 right 165.0 76.0 8.25",
        "t35 right 683.7 487.2 34.19",
        "t4 right 1160.3 116.8 58.02",
        "t20 left 1253.1 643.9 62.65",
        "t32 right 1442.6 741.3 72.13",
        "t36 left 1497.3 1397.5 74.86",
        "t17 left 2200.0 98.5 110.00",
        "t30 right 3262.9 390.6 163.14",
        "t5 left 3495.5 1259.8 174.77",
        "t2 left 3634.6 232.0 181.73",
        "t15 right 4200.0 710.1 210.00",
        "t18 left 4504.8 270.6 225.24",
        "t34 right 5275.9 4.3 263.80",
        "t6 right 5993.2 47.5 299.66",
        "0 Right: Tower t22",
        "30 -",
        "180 Left: Tower t2",
        "200 -",
    ]

    // MARK: Looking at it

    func testTheViewTurnsToItWhereItsEyeIs() {
        let viewport: (Float, Float) = (390, 844)
        var follow = Map3DFollow(train: TrainID(rawValue: 1), view: .window)
        follow.windowSide = .left
        let pose = Map3DFollow.Pose(forward: .init(0, 0, -1), nose: .init(0, 1, 0), rail: .init(0, 1, 0), length: 100, bodyHeight: 4)
        let camera = follow.camera(following: pose, from: Map3DCamera(target: .init(0, 0, 0), distance: 500, heading: 0, viewport: viewport),
                                   elapsed: 0, turnsAtOnce: true)
        let eye = camera.eye
        // North-west and up, seen out of the left of a train running north.
        let point = eye + Map3DPoint(-300, 60, -200)
        let turned = Sights.looking(camera, at: point, from: .window)
        for (a, b) in [(turned.eye.x, eye.x), (turned.eye.y, eye.y), (turned.eye.z, eye.z)] { XCTAssertEqual(a, b, accuracy: 0.02) }
        let way = turned.target - turned.eye, to = point - eye
        XCTAssertEqual((way.x * to.x + way.y * to.y + way.z * to.z) / (way.length * to.length), 1, accuracy: 0.0001)
        // On the other side: no farther round than along the car.
        let behind = Sights.looking(camera, at: eye + Map3DPoint(300, 0, -10), from: .window)
        XCTAssertEqual(abs(Map3DCamera.turnFromNorth(behind.heading - camera.heading)), 70 * .pi / 180, accuracy: 0.001)
    }

    /// The postcards' names, in the three languages and with no number of
    /// metres or name of a program in the line.
    func testEveryTitleMakesALine() {
        for spot in PostcardCatalogue.spots where !Sights.isStation(spot.id) {
            for side in [Map3DWindowSide.left, .right] {
                for language in DisplayLanguage.allCases {
                    let line = Sights.Line(id: spot.id, title: spot.title, side: side, stage: .beside)
                    XCTAssertTrue(line.text(in: language).hasSuffix(spot.title.text(in: language)))
                }
            }
        }
        XCTAssertTrue(Sights.allows(view: .window) && Sights.allows(view: .cab))
        XCTAssertFalse(Sights.allows(view: .back) || Sights.allows(view: nil))
        XCTAssertTrue(Sights.defaultEnabled)
    }

    // MARK: In a world

    /// 1 km east and back, 128 m from the map's north edge, the Umeda Sky
    /// Building 600 m along it and 200 m south.
    private func world(tunnel: Bool = false) throws -> (world: GameWorld, train: TrainID) {
        var world = try GameWorld(
            bounds: WorldBounds(width: 262_144, height: 262_144),
            economy: GameEconomy(balance: 1_000_000_000_000, costs: ConstructionCosts(track: 100, station: 1_000, train: 500)),
            clock: GameClock(now: .zero)
        )
        let place = try XCTUnwrap(RailPassportPhotoEvaluator.place(landmarkID: "kansai-umeda-sky"))
        let x: Int64 = 8_192, y: Int64 = 8_192, between: Int64 = 64_000, metre = Double(WorldCoordinate.unitsPerMetre)
        let there = try RealWorldFrame(anchor: XCTUnwrap(GeoAnchor(latitudeDegrees: place.latitude, longitudeDegrees: place.longitude)), bounds: world.bounds)
        let wanted = (x: Double(x) + 600 * metre, y: Double(y) + 200 * metre)
        let middle = there.coordinate(worldX: 2 * there.middleX - wanted.x, worldY: 2 * there.middleY - wanted.y)
        world.setGeoAnchor(GeoAnchor(latitudeDegrees: middle.latitude, longitudeDegrees: middle.longitude))

        let nodes = try [x, x + 4_096, x + 4_096 + between, x + 8_192 + between].map { try world.buildTrackNode(at: WorldCoordinate(x: $0, y: y)) }
        let first = try world.buildTrackEdge(from: nodes[0], to: nodes[1])
        _ = try world.buildTrackEdge(from: nodes[1], to: nodes[2], structure: tunnel ? .tunnel : .surface)
        let last = try world.buildTrackEdge(from: nodes[2], to: nodes[3])
        let a = try world.buildStation(named: "A", at: PlanPoint(x: x + 2_048, y: y + 512)).id
        try world.addTrackPlatform(a, on: first, from: 0, to: 4_096)
        let b = try world.buildStation(named: "B", at: PlanPoint(x: x + 6_144 + between, y: y + 512)).id
        try world.addTrackPlatform(b, on: last, from: 0, to: 4_096)
        try world.createLine(named: "Main", stops: [a, b])
        let line = LineID(rawValue: 1)
        try world.setLineServiceWindow(line, to: .allDay)
        try world.setLineTrainsInService(line, to: TrainsInService(peak: 1, offPeak: 1, low: 1))
        world.setRealisticOperation(true)
        let train = try world.purchaseTrain(named: "Blue").id
        try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: first, direction: .forward), offset: 4_096))
        try world.setTrainMovementRate(train, to: 1_024)
        try world.assignTrain(train, to: line)
        return (world, train)
    }

    /// Run second by second, out and back: the landmark is told on the right
    /// eastward and on the left westward, once each way, and the time told
    /// is the time it comes by. Looking changes nothing of the world.
    func testOutAndBackInARunningWorld() throws {
        var (world, id) = try world()
        XCTAssertTrue(Sights.landmarks(in: world).contains { $0.id == "kansai-umeda-sky" })
        world.setSpeed(.normal)
        try world.advance(ticks: 1)
        world.setSpeed(.x10)
        var guide = Sights.Guide()
        var told: [(east: Bool, side: Map3DWindowSide, passAt: Double)] = [], passed: [(east: Bool, now: Double)] = []
        var shown = false, before: Double?
        let x = 8_192.0 + 600 * Double(WorldCoordinate.unitsPerMetre)
        for _ in 0..<7_200 where passed.count < 4 {
            try world.advance(ticks: 1)
            let train = try XCTUnwrap(world.train(id: id)), moment = Sights.moment(of: train, in: world)
            guard case .travellingToStop? = train.execution, case .onEdge(let way, let offset)? = train.position,
                  let at = world.trackGeometry(of: way.edge)?.location(at: offset, going: way.direction).position else {
                (shown, before) = (guide.line(at: moment, of: Sights.sights(ahead: train, in: world)) != nil, nil)
                continue
            }
            let east = way.direction == .forward, here = Double(at.x)
            let sights = Sights.sights(ahead: train, in: world), line = guide.line(at: moment, of: sights)
            if let line, !shown, let sight = sights.first { told.append((east, line.side, sight.passAt)) }
            shown = line != nil
            if let before, (before - x) * (here - x) <= 0, before != here { passed.append((east, moment.now)) }
            before = here
        }
        XCTAssertEqual(passed.count, 4)
        XCTAssertTrue(passed.contains { $0.east } && passed.contains { !$0.east })
        XCTAssertFalse(told.isEmpty)
        for one in told { XCTAssertEqual(one.side, one.east ? .right : .left) }
        XCTAssertTrue(told.contains { $0.east } && told.contains { !$0.east })
        for one in told {
            let nearest = passed.map { abs($0.now - one.passAt) }.min() ?? .infinity
            XCTAssertLessThan(nearest, 3, "told to come by at \(one.passAt), came by at \(passed.map(\.now))")
        }
    }

    func testATunnelledLineTellsNothing() throws {
        var (world, id) = try world(tunnel: true)
        world.setSpeed(.x10)
        for _ in 0..<600 {
            try world.advance(ticks: 1)
            XCTAssertEqual(Sights.sights(ahead: try XCTUnwrap(world.train(id: id)), in: world), [])
        }
        let train = try XCTUnwrap(world.train(id: id))
        world.setSpeed(.normal)
        XCTAssertNil(Sights.Outing(train: train, in: world), "nothing is looked up at 60× and faster")
    }

    /// The way the seat picker's sea and sun are told from is as before, and
    /// each stop is where the way comes to it.
    func testTheWayAheadAndItsStops() throws {
        var (world, id) = try world()
        world.setSpeed(.normal)
        try world.advance(ticks: 1)
        let train = try XCTUnwrap(world.train(id: id))
        let way = Map3DWindowSeatOutlook.way(ahead: train, in: world, step: 200, reach: 4_000)
        XCTAssertTrue(way.spots.contains(where: \.isTurned))
        XCTAssertFalse(try XCTUnwrap(way.spots.first).isTurned)
        XCTAssertGreaterThanOrEqual(way.stops.count, 2)
        // The far stop, and back from it at the near one: 1,128 m apart.
        XCTAssertEqual(way.stops[0], 1_064, accuracy: 70)
        XCTAssertEqual(way.stops[1] - way.stops[0], 1_128, accuracy: 70)
        let turn = way.spots.firstIndex(where: \.isTurned) ?? 0
        XCTAssertEqual(Double(turn) * 200, way.stops[0], accuracy: 200)
    }

    /// The seat across the aisle, and back to the player's own.
    func testFacingTheOtherSide() throws {
        let (world, id) = try world()
        let train = try XCTUnwrap(world.train(id: id))
        var follow = Map3DFollow(train: id, view: .window)
        follow.windowSeat = .init(carIndex: 0, bayIndex: 1, side: .left)
        let seats = try XCTUnwrap(Map3DWindowSeatConsist(train: train, in: world))
        for side in [Map3DWindowSide.left, .right] {
            let turned = Sights.facing(side, follow, of: train, in: world), seat = try XCTUnwrap(turned.windowSeat)
            XCTAssertEqual(seats.place(of: seat).side, side)
            XCTAssertEqual(turned.windowSide, side == .left ? .left : .right)
            XCTAssertEqual([seat.carIndex, seat.bayIndex], [0, 1])
        }
        follow.view = .cab
        XCTAssertEqual(Sights.facing(.right, follow, of: train, in: world), follow)
    }

    func testACityIsWhereManyLiveAndWork() throws {
        var world = try makeWorld(width: 262_144, height: 262_144)
        XCTAssertFalse(Sights.isCity(x: 2_048, y: 2_048, in: world))
        let cell = Int(Double(Land.cellLength) / Double(WorldCoordinate.unitsPerMetre)), middle = 2_048 / cell
        try world.setLand((-2...2).flatMap { row in
            (-2...2).map { LandCell(row: middle + row, column: middle + $0, use: .residential, residents: 100, jobs: 0) }
        })
        XCTAssertTrue(Sights.isCity(x: 2_048, y: 2_048, in: world))
        XCTAssertFalse(Sights.isCity(x: 500, y: 500, in: world))
    }

    // MARK: The famous trains' seats

    /// Decision 2085's sides, for the trains the game's maps really run.
    func testTheFamousTrainsSides() throws {
        for route in Map3DScenicSeatHint.routes {
            let entry = try XCTUnwrap(Map3DScenicWindowCatalogEngine.lookup(trainKey: route.trainKey), route.trainKey)
            let out = Map3DScenicSeatHint(route: route, isOutbound: true), back = Map3DScenicSeatHint(route: route, isOutbound: false)
            if out.side == .both {
                XCTAssertEqual(back.side, .both, entry.trainKey)
            } else {
                XCTAssertNotEqual(out.side, back.side, "\(entry.trainKey): turned back, the other side")
            }
            for language in DisplayLanguage.allCases { XCTAssertTrue(out.text(in: language).contains(route.view.text(in: language))) }
        }
        // Beppu Bay lies east of the line, Oita south of Kokura.
        for key in ["kyushu885", "kyushu883"] {
            let route = try XCTUnwrap(Map3DScenicSeatHint.routes.first { $0.trainKey == key })
            XCTAssertEqual(Map3DScenicSeatHint(route: route, isOutbound: true).side, .left, key)
            XCTAssertEqual(Map3DScenicSeatHint(route: route, isOutbound: false).text(in: .traditionalChinese), "這班車的名景是別府灣，看右側車窗。", key)
        }
    }

    /// On the line bought: as its trains run now, and on no other train.
    @MainActor
    func testTheHintOfALineBought() throws {
        let session = try FukuokaRailwaysTests.fukuoka(start: 2, balance: RelayKamomeTests.everyLine)
        let real = try XCTUnwrap(session.buyableRealLines.first { $0.id == RealLineStock.hohiLine })
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: real)), session.message?.text ?? "")
        var world = session.world
        let line = try XCTUnwrap(world.acquisition(of: RealLineStock.hohiLine)?.line)
        var hints: Set<Map3DScenicSeatHint> = [], without = 0
        for _ in 0..<(12 * 60) {
            try world.advance(ticks: 1)
            guard world.clock.now.minute % 30 == 0 else { continue }
            for id in world.line(id: line)?.assignedTrains ?? [] {
                guard let train = world.train(id: id), train.position != nil else { continue }
                if let hint = Map3DScenicSeatHint(train: train, in: world) { hints.insert(hint) } else { without += 1 }
            }
        }
        XCTAssertFalse(hints.isEmpty)
        XCTAssertGreaterThan(without, 0, "the line's locals have none")
        for train in world.trains where !(world.line(id: line)?.assignedTrains.contains(train.id) ?? false) {
            XCTAssertNil(Map3DScenicSeatHint(train: train, in: world))
        }
    }
}
