import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2258: riding in the window seat the player picked: the camera
/// (``Map3DFollow/windowSeat``), the train's seats
/// (``Map3DWindowSeatConsist``), the sea and the evening sun ahead
/// (``Map3DWindowSeatOutlook``) and the picker (``Map3DWindowSeatPicker``).
final class Map3DWindowSeatRideTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private let id = TrainID(rawValue: 7)

    private func consist(_ layout: Map3DPassengerSeatLayout = .expressReserved, cars: Int = 8, reversed: Bool = false,
                         ahead: Int = 0, behind: Int = 0) -> Map3DWindowSeatConsist {
        .init(layout: layout, carCount: cars, carLengthMm: 20_000, carWidthMm: 2_900, isReversed: reversed,
              locomotivesAhead: ahead, locomotivesBehind: behind, stopSequence: 3, trainSeed: 7)
    }

    /// Eight 20 m cars round a curve of `radius` metres centred on the
    /// origin, running clockwise as seen from above, the first at the front.
    private func curve(radius: Float, cars: Int = 8, ground: Float? = nil) -> [Map3DFollow.Pose.Car] {
        let step = 2 * asinf(10.3 / radius)
        func point(_ index: Int) -> Map3DPoint {
            let angle = -Float(index) * step
            return Map3DPoint(radius * sinf(angle), 5, -radius * cosf(angle))
        }
        return (0..<cars).map { .init(front: point($0), back: point($0 + 1), ground: ground) }
    }

    private func pose(cars: [Map3DFollow.Pose.Car], seats: Map3DWindowSeatConsist?) -> Map3DFollow.Pose {
        let front = cars.first?.front ?? .zero
        return .init(forward: Map3DPoint(1, 0, 0), nose: front, rail: front, middle: Map3DPoint(-60, 5, -290), length: 160, speed: 20,
                     cars: cars, seats: seats)
    }

    private func eye(_ camera: Map3DCamera) -> Map3DPoint {
        camera.target - camera.forward * (camera.distance * sinf(camera.tilt)) + Map3DPoint(0, camera.distance * cosf(camera.tilt), 0)
    }

    private let phone = Map3DCamera(viewport: (390, 844))

    // MARK: The camera

    /// With no seat picked the window view is what it was, to the bit, cars
    /// and seats known or not.
    func testNoSeatIsTheWindowViewAsBefore() {
        for side in Map3DFollow.WindowSide.allCases {
            var follow = Map3DFollow(train: id, view: .window)
            follow.windowSide = side
            let known = pose(cars: curve(radius: 300), seats: consist()), bare = pose(cars: [], seats: nil)
            let camera = follow.camera(following: known, from: phone, elapsed: 0.1)
            XCTAssertEqual(camera, follow.camera(following: bare, from: phone, elapsed: 0.1))
            // The numbers of decision 578, worked out here again.
            let left = Map3DPoint(0, 0, -1) * (side == .left ? 1 : -1)
            let wanted = Map3DPoint(-60, 5, -290) + left * Map3DFollow.windowEyeAcross + Map3DPoint(0, 2, 0)
            XCTAssertLessThan((eye(camera) - wanted).length, 0.001)
        }
    }

    /// A seat needs its train's cars: until they are drawn, and in any other
    /// view or vehicle, nothing changes.
    func testASeatWithNoCarsOrInAnotherViewChangesNothing() {
        let seat = Map3DPassengerWindowSeatSelection(carIndex: 5, bayIndex: 2, side: .right)
        let known = pose(cars: curve(radius: 300), seats: consist())
        for poses in [pose(cars: [], seats: consist()), pose(cars: curve(radius: 300), seats: nil)] {
            var follow = Map3DFollow(train: id, view: .window)
            let before = follow.camera(following: poses, from: phone, elapsed: 0.1)
            follow.windowSeat = seat
            XCTAssertEqual(follow.camera(following: poses, from: phone, elapsed: 0.1), before)
        }
        for view in Map3DFollow.View.allCases where view != .window {
            var follow = Map3DFollow(train: id, view: view)
            let before = follow.camera(following: known, from: phone, elapsed: 0.1)
            follow.windowSeat = seat
            XCTAssertEqual(follow.camera(following: known, from: phone, elapsed: 0.1), before, view.rawValue)
        }
        var bus = Map3DFollow(bus: BusID(route: BusRouteID(rawValue: 1), run: 0), view: .window)
        let before = bus.camera(following: known, from: phone, elapsed: 0.1)
        bus.windowSeat = seat
        XCTAssertEqual(bus.camera(following: known, from: phone, elapsed: 0.1), before)
    }

    /// Round a tight curve the eye stays at its own car's side, 1.59 m from
    /// the car's middle line and 2 m over its rail, and looks square out of
    /// that car.
    func testOnACurveTheEyeStaysAtItsOwnCar() {
        let cars = curve(radius: 150), seats = consist()
        for reversed in [false, true] {
            let seats = reversed ? consist(reversed: true) : seats
            for car in 0..<8 {
                for side in Map3DWindowSide.allCases {
                    for bay in [0, 7, 15] {
                        var follow = Map3DFollow(train: id, view: .window)
                        follow.windowSeat = .init(carIndex: car, bayIndex: bay, side: side)
                        let camera = follow.camera(following: pose(cars: cars, seats: seats), from: phone, elapsed: 0.1)
                        let own = cars[reversed ? 7 - car : car]
                        let way = (own.front - own.back).normalized!
                        let out = eye(camera) - (own.front + own.back) * 0.5
                        XCTAssertEqual(out.y, 2, accuracy: 0.001)
                        XCTAssertEqual(abs(out.dot(Map3DPoint(way.z, 0, -way.x))), 1.59, accuracy: 0.002)
                        XCTAssertLessThanOrEqual(abs(out.dot(way)), (own.front - own.back).length / 2 - 1.49)
                        XCTAssertEqual(camera.forward.dot(way), 0, accuracy: 0.001, "square to its own car")
                        // Its left is the running train's right once turned.
                        let toLeft = out.dot(Map3DPoint(way.z, 0, -way.x)) > 0
                        XCTAssertEqual(toLeft, (side == .left) != reversed)
                    }
                }
            }
        }
    }

    /// The camera's seat is the one decision 2064 works out.
    func testTheCameraAgreesWithTheSeatEngine() {
        for layout in Map3DPassengerSeatLayout.allCases {
            for reversed in [false, true] {
                let seats = consist(layout, reversed: reversed)
                for bay in 0..<seats.profile.baysPerSide {
                    let seat = Map3DPassengerWindowSeatSelection(carIndex: 2, bayIndex: bay, side: .left)
                    let engine = Map3DPassengerWindowSeatEngine.resolve(.init(
                        trainSeed: 7, stopSequenceIndex: 3, carCount: 8, layout: layout, carLengthMm: 20_000, carWidthMm: 2_900, carGapMm: 600,
                        loadPermille: 0, isReversed: reversed, seatsAlignedToTravel: seats.seatsAlignedToTravel, leftWaterSharePermille: 0,
                        rightWaterSharePermille: 0, sunElevationDecideg: nil, sunRelativeBearingDecideg: nil, selection: seat, carSegments: [],
                        fallbackTrainMiddleMm: .init(xMm: 0, yMm: 0, zMm: 0), fallbackHeadingDecideg: 0, fallbackInTunnel: false)).pose
                    let floats = Map3DPassengerWindowSeatEngine.windowPoseFloatParams(from: engine)
                    let place = seats.place(of: seat)
                    XCTAssertEqual(place.car, engine.travelCarIndex)
                    XCTAssertEqual(place.side, engine.effectiveWindowSide)
                    XCTAssertEqual(Double(place.ahead), floats.aheadOfCarCenterMetres, accuracy: 1e-4)
                    XCTAssertEqual(Double(place.across), floats.acrossMetres, accuracy: 1e-4)
                    XCTAssertEqual(Double(place.height), floats.heightMetres, accuracy: 1e-4)
                    XCTAssertEqual(Double(place.lookDown), floats.lookDownRadians, accuracy: 1e-6)
                }
            }
        }
    }

    /// In a cutting the ground covers, over the ground; in a tunnel, in it.
    func testTheEyeStaysOutOfTheGround() {
        var follow = Map3DFollow(train: id, view: .window)
        follow.windowSeat = .init(carIndex: 3, bayIndex: 4, side: .left)
        var cars = curve(radius: 300, ground: 9)
        XCTAssertEqual(eye(follow.camera(following: pose(cars: cars, seats: consist()), from: phone, elapsed: 0.1)).y, 11, accuracy: 0.001)
        for index in cars.indices { cars[index].inTunnel = true }
        XCTAssertEqual(eye(follow.camera(following: pose(cars: cars, seats: consist()), from: phone, elapsed: 0.1)).y, 7, accuracy: 0.001)
    }

    /// The same eighteen seats the Android twin (`Map3DFollowEngine`) is held
    /// to, in `FollowStreamingInspectionEnginesTest.kt`: a train on
    /// a falling curve, its third car in a cutting, its last in a tunnel.
    func testTheSeatsOfTheAndroidTwin() {
        let points = [Map3DPoint(0, 5, 0), Map3DPoint(-19.8, 5.2, 2.6), Map3DPoint(-38.9, 5.4, 8.1), Map3DPoint(-56.7, 5.6, 17), Map3DPoint(-72.6, 5.8, 29)]
        let cars = (0..<4).map { Map3DFollow.Pose.Car(front: points[$0], back: points[$0 + 1], ground: $0 == 2 ? 9 : $0 == 3 ? 20 : nil, inTunnel: $0 == 3) }
        var lines: [String] = []
        for layout in Map3DPassengerSeatLayout.allCases {
            for reversed in [false, true] {
                for (car, bay, side) in [(0, 0, Map3DWindowSide.left), (2, 3, .right), (9, 99, .left)] {
                    var follow = Map3DFollow(train: id, view: .window)
                    follow.windowSeat = .init(carIndex: car, bayIndex: bay, side: side)
                    let camera = follow.camera(following: pose(cars: cars, seats: consist(layout, cars: 4, reversed: reversed, ahead: 1)), from: phone, elapsed: 0.1)
                    lines.append([camera.target.x, camera.target.y, camera.target.z, camera.heading].map { String(format: "%.3f", $0) }.joined(separator: " "))
                }
            }
        }
        XCTAssertEqual(lines, Self.twinSeats)
    }

    private static let twinSeats: [String] = [
        "-40.617 5.146 -55.460 -0.280",
        "-25.639 8.906 70.288 2.678",
        "-106.519 5.666 -22.517 -0.647",
        "-32.359 5.666 75.746 2.495",
        "-40.617 5.146 -55.460 -0.280",
        "-6.552 5.146 62.840 2.861",
        "-39.897 5.138 -55.668 -0.280",
        "-18.260 8.906 66.599 2.678",
        "-107.118 5.674 -22.065 -0.647",
        "-32.957 5.674 76.197 2.495",
        "-48.545 5.229 -53.177 -0.280",
        "-5.831 5.138 62.632 2.861",
        "-39.825 5.137 -55.688 -0.280",
        "-16.986 8.906 65.962 2.678",
        "-107.178 5.675 -22.020 -0.647",
        "-33.017 5.675 76.243 2.495",
        "-49.914 5.243 -52.783 -0.280",
        "-5.759 5.137 62.611 2.861",
    ]

    // MARK: The train

    func testNobodySitsInTheLocomotive() {
        let seats = consist(cars: 6, ahead: 1, behind: 1)
        XCTAssertEqual(seats.fitted(.init(carIndex: 0, bayIndex: 0, side: .left)).carIndex, 1)
        XCTAssertEqual(seats.fitted(.init(carIndex: 40, bayIndex: 99, side: .left)), .init(carIndex: 4, bayIndex: 13, side: .left))
        // Turned back, the locomotive leading is at car 6's end.
        let back = consist(cars: 6, reversed: true, ahead: 1)
        XCTAssertEqual(back.fitted(.init(carIndex: 5, bayIndex: 0, side: .left)).carIndex, 4)
        XCTAssertEqual(back.fitted(.init(carIndex: 0, bayIndex: 0, side: .left)).carIndex, 0)
        XCTAssertEqual(Map3DWindowSeatPicker(consist: back).cars.map(\.isLocomotive), [true, false, false, false, false, false])
        XCTAssertEqual(Map3DWindowSeatPicker(consist: back).cars.map(\.id), [5, 4, 3, 2, 1, 0])
    }

    func testEachTypeHasItsSeats() {
        XCTAssertEqual(Map3DWindowSeatConsist.layout(of: nil), .commuterLongitudinal)
        XCTAssertEqual(Map3DWindowSeatConsist.layout(of: .c381), .commuterLongitudinal)
        XCTAssertEqual(Map3DWindowSeatConsist.layout(of: .jrEastCommuter), .commuterLongitudinal)
        XCTAssertEqual(Map3DWindowSeatConsist.layout(of: .emu800), .regionalTransverse)
        XCTAssertEqual(Map3DWindowSeatConsist.layout(of: .emu3000), .expressReserved)
        XCTAssertEqual(Map3DWindowSeatConsist.layout(of: .highSpeed), .expressReserved)
    }

    /// The A–B line of the 3D follow tests: 1 km east and back.
    private func world(now: GameTime = .zero, sea: Bool = false) throws -> (world: GameWorld, train: TrainID) {
        var world = try GameWorld(
            bounds: WorldBounds(width: 262_144, height: 262_144),
            economy: GameEconomy(balance: 1_000_000_000, costs: ConstructionCosts(track: 100, station: 1_000, train: 500)),
            clock: GameClock(now: now)
        )
        // The sea from 320 m south of the track on.
        if sea { try world.setWater((7..<64).flatMap { row in (0..<64).map { CellPosition(row: row, column: $0) } }) }
        let x: Int64 = 8_192, y: Int64 = 8_192, between: Int64 = 64_000
        let nodes = try [x, x + 4_096, x + 4_096 + between, x + 8_192 + between].map { try world.buildTrackNode(at: WorldCoordinate(x: $0, y: y)) }
        let first = try world.buildTrackEdge(from: nodes[0], to: nodes[1])
        _ = try world.buildTrackEdge(from: nodes[1], to: nodes[2])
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
        world.setSpeed(.normal)
        return (world, train)
    }

    /// Out and back: the car the player sits in stays the same car, its
    /// window the same wall, though the train's front changes ends. And the
    /// train really heads the other way when it says it is turned.
    func testASeatStaysInItsCarWhenTheTrainTurnsBack() throws {
        var (world, id) = try world()
        var seen: Set<Bool> = []
        var firstWay: Bool?
        for _ in 0..<2_500 {
            try world.advance(ticks: 1)
            let train = try XCTUnwrap(world.train(id: id))
            guard case .travellingToStop? = train.execution, case .onEdge(let way, _)? = train.position else { continue }
            let turned = try XCTUnwrap(Map3DWindowSeatConsist(train: train, in: world)).isReversed
            let east = way.direction == .forward
            if firstWay == nil { firstWay = east != turned }
            XCTAssertEqual(east != turned, firstWay)
            seen.insert(turned)
        }
        XCTAssertEqual(seen, [true, false], "both ways were run")
    }

    /// The cars the camera reads are the ones drawn, for the train followed
    /// and no other; a quad track's own list stays empty.
    func testTheFollowedTrainsCarsAreTheOnesDrawn() throws {
        var (world, id) = try world()
        try world.advance(ticks: 60)
        let scene = Map3DScene(world: world), motion = TrainMotion(world: world, time: 1)
        let heights = Map3DTrains.Heights(world: world)
        let followed = Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: nil, eye: nil, headlamp: id)
        let head = try XCTUnwrap(followed.heads.first { $0.train == id })
        XCTAssertEqual(head.rideCars.count, world.train(id: id)?.cars)
        XCTAssertEqual(head.rideCars.map { ($0.front + $0.back) * 0.5 }, followed.cars)
        XCTAssertTrue(head.carSegments.isEmpty)
        let other = Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: nil, eye: nil)
        XCTAssertEqual(other.heads.first?.rideCars, [])
        XCTAssertEqual(other.cars, followed.cars)
    }

    // MARK: The sea and the evening sun

    /// The sea along the south of the line: on the right out, still beside
    /// the same wall of the car on the way back. Looked at every seven minutes:
    /// the timetable goes round every ten.
    func testTheSeaStaysOnItsSideOfTheCar() throws {
        var (world, id) = try world(sea: true)
        var walls: Set<Map3DWindowSide> = [], sides: Set<Map3DWindowSide> = []
        for _ in 0..<60 {
            try world.advance(ticks: 7)
            let train = try XCTUnwrap(world.train(id: id))
            guard case .travellingToStop? = train.execution, let seats = Map3DWindowSeatConsist(train: train, in: world) else { continue }
            let hints = Map3DWindowSeatOutlook.ahead(of: train, in: world).hints(isReversed: seats.isReversed)
            XCTAssertNotEqual(hints.carLeft == .ocean, hints.carRight == .ocean, "the sea is on one side")
            walls.insert(hints.carLeft == .ocean ? .left : .right)
            sides.insert(hints.travelLeft == .ocean ? .left : .right)
        }
        XCTAssertEqual(walls.count, 1)
        XCTAssertEqual(sides.count, 2, "it runs both ways")
    }

    func testInlandHasNoSea() throws {
        let (world, id) = try world()
        let outlook = Map3DWindowSeatOutlook.ahead(of: try XCTUnwrap(world.train(id: id)), in: world)
        XCTAssertEqual(outlook.leftWaterPermille, 0)
        XCTAssertEqual(outlook.rightWaterPermille, 0)
    }

    /// The real coast: at Duoliang on the South-Link line, running north, the
    /// Pacific is on the right; at Taichung, on neither side; Lake Biwa,
    /// wide as it is, is no sea.
    func testTheRealCoastIsWhereItIs() throws {
        let grid = try WaterGrid(data: Data(contentsOf: Self.root.appendingPathComponent("RailwayGameApp/Resources/RealWorld/taiwan_water.json")))
        func sides(_ latitude: Double, _ longitude: Double) throws -> [Bool] {
            var world = try world().world
            world.setGeoAnchor(try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude)))
            let sea = Map3DWindowSeatOutlook.Sea(world: world, grid: grid)
            let frame = try XCTUnwrap(RealWorldFrame(world: world))
            let middle = frame.worldPosition(east: 0, south: 0)
            let north = Map3DWindowSeatOutlook.Spot(x: middle.x, y: middle.y, dx: 0, dy: -1, inTunnel: false, isTurned: false)
            return [sea.isSeen(from: north, toLeft: true), sea.isSeen(from: north, toLeft: false)]
        }
        XCTAssertEqual(try sides(22.5066, 120.9587), [false, true])
        XCTAssertEqual(try sides(24.137, 120.685), [false, false])
        XCTAssertTrue(Map3DWindowSeatOutlook.Sea.isLake(latitude: 35.25, longitude: 136.08))
        XCTAssertFalse(Map3DWindowSeatOutlook.Sea.isLake(latitude: 34.63, longitude: 135.05), "Suma's sea")
    }

    /// The sun going down, and only then: not in the morning, though it
    /// stands as low, nor at noon or at night.
    func testOnlyTheEveningSunIsMarked() throws {
        func sun(hour: Int64) throws -> (elevation: Double, azimuth: Double)? {
            var world = try world(now: GameTime(seconds: hour * 3_600)).world
            world.setGeoAnchor(GeoAnchor(latitudeDegrees: 24.137, longitudeDegrees: 120.685))
            return Map3DWindowSeatOutlook.afternoonSun(over: world)
        }
        XCTAssertNil(try sun(hour: 7))
        XCTAssertNil(try sun(hour: 22))
        let evening = try XCTUnwrap(try sun(hour: 16))
        XCTAssertTrue((225...270).contains(evening.azimuth), "\(evening)")
        // Running north, on the left; running south, on the right.
        func outlook(heading: Double) -> Map3DScenicHintsResult {
            Map3DWindowSeatOutlook(sunElevationDecideg: Int(evening.elevation * 10),
                                   sunBearingDecideg: Int((evening.azimuth - heading) * 10)).hints(isReversed: false)
        }
        XCTAssertEqual(outlook(heading: 0).travelLeft, .sunset)
        XCTAssertEqual(outlook(heading: 180).travelRight, .sunset)
        XCTAssertEqual(outlook(heading: 90).travelLeft, .none, "behind the train")
    }

    /// The bearing is told from the way the train faces: this line runs east
    /// and back, so clockwise of east while it runs out.
    func testTheSunsBearingIsFromTheWayTheTrainFaces() throws {
        var (world, id) = try world(now: GameTime(seconds: 16 * 3_600))
        world.setGeoAnchor(GeoAnchor(latitudeDegrees: 24.137, longitudeDegrees: 120.685))
        var checked: Set<Bool> = []
        for _ in 0..<60 {
            try world.advance(ticks: 7)
            let train = try XCTUnwrap(world.train(id: id))
            guard case .travellingToStop? = train.execution, case .onEdge(let way, _)? = train.position,
                  let sun = Map3DWindowSeatOutlook.afternoonSun(over: world) else { continue }
            let bearing = try XCTUnwrap(Map3DWindowSeatOutlook.ahead(of: train, in: world).sunBearingDecideg)
            let heading: Double = way.direction == .forward ? 90 : 270
            let wanted = Map3DPassengerWindowSeatEngine.normalizeSignedBearing(Int(((sun.azimuth - heading) * 10).rounded()))
            XCTAssertEqual(bearing, wanted)
            checked.insert(way.direction == .forward)
        }
        XCTAssertEqual(checked, [true, false])
    }

    // MARK: The picker

    func testThePickerLaysTheSeatsAsTheTrainRuns() {
        let sea = Map3DWindowSeatOutlook(leftWaterPermille: 900, rightWaterPermille: 0)
        for reversed in [false, true] {
            let picker = Map3DWindowSeatPicker(consist: consist(reversed: reversed), outlook: sea, loadPermille: 700)
            let rows = picker.rows(ofCar: 2)
            XCTAssertEqual(rows.count, 14)
            XCTAssertEqual(rows.first?.id, reversed ? 13 : 0, "the front row first")
            XCTAssertEqual(rows.first?.left.selection.side, reversed ? .right : .left)
            XCTAssertEqual(picker.hint(.left), .ocean)
            XCTAssertEqual(picker.hint(.right), .none)
            // The places the camera takes run front to back too.
            let ahead = rows.map { picker.consist.place(of: $0.left.selection) }
            XCTAssertEqual(ahead.map(\.ahead), ahead.map(\.ahead).sorted(by: >))
            XCTAssertTrue(ahead.allSatisfy { $0.side == .left })
            let best = picker.recommended(inCar: 2)
            XCTAssertEqual(picker.consist.place(of: best).side, .left, "on the sea side")
            XCTAssertEqual(rows.flatMap { [$0.left, $0.right] }.first { $0.selection == best }?.isTaken, false)
        }
    }

    func testTheOppositeSeatIsAcrossTheAisle() {
        let choice = Map3DWindowSeatChoice(train: id, seat: .init(carIndex: 3, bayIndex: 5, side: .left))
        XCTAssertEqual(choice.opposite.seat, .init(carIndex: 3, bayIndex: 5, side: .right))
        XCTAssertEqual(choice.opposite.opposite, choice)
    }

    func testThePickersWordsAreInEveryLanguage() {
        for language in DisplayLanguage.allCases {
            let words = [Map3DWindowSeatPicker.title(in: language), Map3DWindowSeatPicker.buttonHint(in: language), Map3DWindowSeatPicker.carTitle(2, in: language),
                         Map3DWindowSeatPicker.locomotiveTitle(in: language), Map3DWindowSeatPicker.frontTitle(in: language),
                         Map3DWindowSeatPicker.recommendTitle(in: language), Map3DWindowSeatPicker.resetTitle(in: language),
                         Map3DWindowSeatPicker.takenTitle(in: language), Map3DWindowSeatPicker.freeTitle(in: language), Map3DWindowSeatPicker.yoursTitle(in: language)]
                + [.ocean, .sunset, .oceanAndSunset].compactMap { Map3DWindowSeatPicker.hintTitle($0, in: language) }
            XCTAssertEqual(words.count, 13)
            XCTAssertEqual(Set(words).count, 13, "\(words)")
        }
        XCTAssertNil(Map3DWindowSeatPicker.hintTitle(.none, in: .english))
        XCTAssertEqual(Map3DWindowSeatPicker.carTitle(2, in: .traditionalChinese), "第 3 節")
        let seat = Map3DWindowSeatPicker(consist: consist()).rows(ofCar: 2)[0].left
        XCTAssertTrue(seat.summary(in: .traditionalChinese).hasPrefix("第 3 節・左窗"))
        XCTAssertTrue(seat.summary(in: .japanese).hasPrefix("3号車"))
    }
}
