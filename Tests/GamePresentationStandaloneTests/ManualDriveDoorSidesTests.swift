@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2503: which side the doors open on at the stop a hand-driven
/// run goes to, in the driver's left and right. Android's
/// `ManualDriveDoorSidesTest` runs the same compass table and the same
/// fixed-seed sweep.
@MainActor
final class ManualDriveDoorSidesTests: XCTestCase {
    private typealias Sides = Map3DTrainDoors.Sides
    private typealias Car = ManualDriveDoorSides.Car
    private typealias Guide = TrainDoorSideEngine.PlatformGuideGeometry

    private func mirrored(_ sides: Sides) -> Sides {
        var other: Sides = []
        if sides.contains(.left) { other.insert(.right) }
        if sides.contains(.right) { other.insert(.left) }
        return other
    }

    /// x east, y up, z south: facing a compass point, the one before it is
    /// on the left. Worked out here without the engine's own vectors.
    func testLeftAndRightAreTheDriversWhicheverWayTheTrainRuns() {
        let north = Map3DPoint(0, 0, -1), east = Map3DPoint(1, 0, 0), south = Map3DPoint(0, 0, 1), west = Map3DPoint(-1, 0, 0)
        let compass = [north, east, south, west]
        for way in 0..<4 {
            let ahead = compass[way], left = compass[(way + 3) % 4], right = compass[(way + 1) % 4]
            let cars = (0..<3).map { Car(front: ahead * Float(-20 * $0), back: ahead * Float(-20 * $0 - 19)) }
            /// A platform whose edge is 1.6 m towards `side`, its line laid
            /// either way along the track, `up` metres over the rails.
            func platform(_ side: Map3DPoint, laidAhead: Bool, up: Float = 0) -> Guide {
                let along = laidAhead ? ahead : ahead * -1
                // What `Map3DScene.PlatformGuide.offset` is measured along.
                let across = Map3DPoint(-along.z, 0, along.x)
                let lift = Map3DPoint(0, up, 0)
                return Guide(line: [along * -100 + lift, along * 100 + lift], offset: across.dot(side) * 1.6)
            }
            for laidAhead in [true, false] {
                let onLeft = platform(left, laidAhead: laidAhead), onRight = platform(right, laidAhead: laidAhead)
                XCTAssertEqual(ManualDriveDoorSides.sides(of: cars, guides: [onLeft]), .left, "way \(way)")
                XCTAssertEqual(ManualDriveDoorSides.sides(of: cars, guides: [onRight]), .right, "way \(way)")
                XCTAssertEqual(ManualDriveDoorSides.sides(of: cars, guides: [onLeft, onRight]), [.left, .right], "way \(way)")
                // Another storey's platform is not this train's.
                for up: Float in [-6, -1.5, 1.5, 6] {
                    XCTAssertEqual(ManualDriveDoorSides.sides(of: cars, guides: [platform(left, laidAhead: laidAhead, up: up)]), [], "\(up) m")
                    XCTAssertEqual(ManualDriveDoorSides.sides(of: cars, guides: [platform(left, laidAhead: laidAhead, up: up), onRight]), .right)
                }
            }
        }
        XCTAssertEqual(ManualDriveDoorSides.sides(of: [Car(front: .zero, back: Map3DPoint(-19, 0, 0))], guides: []), [], "no platform, no side")
        XCTAssertEqual(ManualDriveDoorSides.sides(of: [], guides: [Guide(line: [.zero, .init(100, 0, 0)], offset: 1.6)]), [])
    }

    func testTheSameFixedSeedSweepAsAndroid() {
        var state: UInt64 = 0x2503_D001_51DE_CAFE
        func next(_ range: Int) -> Int {
            state &+= 0x9e3779b97f4a7c15
            var z = state
            z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
            z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
            return Int((z ^ (z >> 31)) % UInt64(range))
        }
        // Exact 1/16 m steps.
        func metres(_ range: Int) -> Float { Float(next(2 * range + 1) - range) * 0.0625 }
        let ways: [Map3DPoint] = [
            .init(10, 0, 0), .init(-10, 0, 0), .init(0, 0, 10), .init(0, 0, -10),
            .init(6, 0, 8), .init(-6, 0, 8), .init(8, 0, -6), .init(-5, 0, 12),
        ]
        var fnv: UInt64 = 0xcbf29ce484222325, seen: Set<UInt8> = []
        for _ in 0..<256 {
            let way = ways[next(ways.count)], head = Map3DPoint(metres(2_048), metres(256), metres(2_048))
            let cars = (0...next(4)).map { Car(front: head + way * (Float($0) * -2), back: head + way * (Float($0) * -2 - 1.5)) }
            let guides = (0..<next(4)).map { _ -> Guide in
                let beside = cars[next(cars.count)]
                // Mostly along the train; now and then across it.
                let along = next(4) == 0 ? ways[next(ways.count)] : way * (next(2) == 0 ? 1 : -1)
                let middle = (beside.front + beside.back) * 0.5 + Map3DPoint(metres(40), metres(40), metres(40))
                return Guide(line: [middle + along * -2, middle + along * 2], offset: metres(144))
            }
            let sides = ManualDriveDoorSides.sides(of: cars, guides: guides)
            // Run the other way, the driver's sides change over.
            XCTAssertEqual(ManualDriveDoorSides.sides(of: cars.map { Car(front: $0.back, back: $0.front) }, guides: guides), mirrored(sides))
            seen.insert(sides.rawValue)
            fnv = (fnv ^ UInt64(sides.rawValue)) &* 0x100000001b3
        }
        XCTAssertEqual(seen, [0, 1, 2, 3])
        XCTAssertEqual(String(fnv, radix: 16), "ebe199b61fffdb65")
    }

    func testThePromptSaysTheSideAndPointsThere() throws {
        func text(_ sides: Sides) -> [String?] {
            [DisplayLanguage.english, .traditionalChinese, .japanese].map { Map3DDriverHUD.DoorPrompt(sides, in: $0)?.text }
        }
        XCTAssertEqual(text(.left), ["Doors on the left", "左側開門", "左側開扉"])
        XCTAssertEqual(text(.right), ["Doors on the right", "右側開門", "右側開扉"])
        XCTAssertEqual(text([.left, .right]), ["Doors on both sides", "雙側開門", "両側開扉"])
        XCTAssertEqual(text([]), [nil, nil, nil])
        XCTAssertEqual(text(.init(rawValue: 4)), [nil, nil, nil], "no side there is")
        let left = try XCTUnwrap(Map3DDriverHUD.DoorPrompt(.left, in: .english)), right = try XCTUnwrap(Map3DDriverHUD.DoorPrompt(.right, in: .english))
        let both = try XCTUnwrap(Map3DDriverHUD.DoorPrompt([.left, .right], in: .english))
        XCTAssertEqual([left, right, both].map(\.leadingSymbol), ["arrow.left", nil, "arrow.left"])
        XCTAssertEqual([left, right, both].map(\.trailingSymbol), [nil, "arrow.right", "arrow.right"])
    }

    // MARK: On the map

    /// A two-car high-speed train standing at the first of two stations
    /// 2.7 km apart on one track, running along it or (`back`) against it.
    private func makeSession(back: Bool = false) throws -> (session: GameSession, train: TrainID) {
        var world = try makeWorld(width: 262_144, height: 32_768, balance: 100_000_000, speed: .x1)
        let a = try world.buildTrackNode(at: .init(x: 6_400, y: 16_384)), b = try world.buildTrackNode(at: .init(x: 230_400, y: 16_384))
        let edge = try world.buildTrackEdge(from: a, to: b, gauge: .shinkansen)
        let west = try world.buildStation(named: "West", at: .init(x: 24_000, y: 16_896)).id
        let east = try world.buildStation(named: "East", at: .init(x: 212_800, y: 16_896)).id
        try world.addTrackPlatform(west, on: edge, from: 6_400, to: 32_000)
        try world.addTrackPlatform(east, on: edge, from: 192_000, to: 217_600)
        let train = try world.purchaseTrain(named: "HSR", as: .highSpeed).id
        try world.setTrainCars(train, to: 2)
        // Its head at the platform's end, whichever way it runs.
        let offset: Int64 = back ? 192_000 : 32_000
        try world.placeTrain(train, at: .onEdge(.init(edge: edge, direction: back ? .backward : .forward), offset: back ? 224_000 - offset : offset))
        try world.setTrainContinuation(train, along: [], stoppingAt: back ? 224_000 - offset : offset)
        try world.setTrainTimetable(train, to: [
            .init(station: back ? east : west, arrival: .zero, departure: .init(minutes: 1)),
            .init(station: back ? west : east, arrival: .init(minutes: 5), departure: .init(minutes: 8)),
        ])
        world.setRealisticOperation(true)
        try world.setTrainMovementRate(train, to: 1_024)
        try world.startTrainService(train)
        let session = GameSession(world: world)
        session.followTrain(train)
        return (session, train)
    }

    private func read(_ session: GameSession, in scene: Map3DScene, models: Map3DModelPack? = nil) -> Sides {
        session.readManualDriveDoorSides(in: scene, motion: TrainMotion(world: session.world, time: 0), heights: Map3DTrains.Heights(world: session.world),
                                         models: models)
        return session.manualDriveDoorSides
    }

    /// The doors the map draws open at the stop, in the driver's left and
    /// right: a car whose model is turned round has them changed over.
    private func drawnDoors(_ motion: TrainMotion, _ session: GameSession, in scene: Map3DScene, _ pack: Map3DModelPack) throws -> [Sides] {
        let run = try XCTUnwrap(motion.runs.first), head = try XCTUnwrap(run.head(at: 1))
        let eye = scene.point(worldX: head.point.x, worldY: head.point.y, height: 640)
        let budget = Map3DMicroAnim.budget(quality: .high, lowPower: false, heat: .nominal, tier: .higher)
        let frame = Map3DTrains.frame(motion, progress: 1, heights: .init(world: session.world), in: scene, models: pack, eye: eye, microAnim: budget)
        return frame.instances.filter { $0.doorOpening > 0 }.map { car in
            let isTurned = Double(car.transform[0]) * head.heading.x + Double(car.transform[2]) * head.heading.y < 0
            return isTurned ? mirrored(car.doorSides) : car.doorSides
        }
    }

    func testTheCardSaysTheSideTheDrawnDoorsOpenOn() throws {
        let pack = Map3DModelPack.standard.withoutVertices()
        for back in [false, true] {
            let (session, train) = try makeSession(back: back)
            for _ in 0..<200 { session.advance(realElapsed: GameSession.tickInterval) }
            let scene = Map3DScene(world: session.world)
            XCTAssertEqual(read(session, in: scene), [], "nothing is driven")
            session.startManualDrive()
            let motion = TrainMotion(world: session.world, time: 0)
            XCTAssertNotNil(motion.runs.first?.doorStop, "it stands at its stop")
            // One track, its platform on the left of the way it is laid.
            let expected: Sides = back ? .right : .left
            XCTAssertEqual(read(session, in: scene, models: pack), expected)
            XCTAssertEqual(read(session, in: scene), expected, "as boxes too")
            for drawn in [motion, motion.pushing([train])] {
                let doors = try drawnDoors(drawn, session, in: scene, pack)
                XCTAssertEqual(doors, [expected, expected], "back \(back)")
            }
            session.endManualDrive()
            XCTAssertEqual(session.manualDriveDoorSides, [])
        }
    }

    func testTheSideIsToldNearTheStopAndWhereThePlayerStops() throws {
        let (session, _) = try makeSession()
        let scene = Map3DScene(world: session.world)
        session.startManualDrive()
        var time = 0.0
        session.stepManualDrive(at: time)
        for _ in 0..<2_000 where session.manualDriveReading?.phase != .driving {
            session.advance(realElapsed: GameSession.tickInterval)
            time += 0.1
            session.stepManualDrive(at: time)
        }
        XCTAssertEqual(session.manualDriveReading?.phase, .driving)
        XCTAssertGreaterThan(try XCTUnwrap(session.manualDriveRun?.driving).drive.remaining, 1_000)
        XCTAssertEqual(read(session, in: scene), [], "on its way: the stop is far")

        session.nearStopForScreenshot(standing: 900)
        XCTAssertEqual(read(session, in: scene), .left, "at the stop it nears")
        let place = session.manualDriveDoorPlace
        session.nearStopForScreenshot(standing: 40)
        XCTAssertEqual(read(session, in: scene), .left)
        XCTAssertEqual(session.manualDriveDoorPlace, place, "the same stop, not worked out again")

        // A scene with no platform laid there says no side.
        let nowhere = WorldRegion(minX: 100_000, minY: 0, maxX: 140_000, maxY: 32_768)
        let bare = Map3DScene(world: session.world, snapshot: nil, skyline: nil, frame: (nowhere, scene.originX, scene.originY),
                              baseMap: nil, cityTiles: [], heights: nil, lineBands: nil, railways: nil, temples: nil)
        XCTAssertTrue(bare.platformGuides.isEmpty)
        XCTAssertEqual(read(session, in: bare), [])
        XCTAssertEqual(read(session, in: scene), .left)

        session.finishManualDriveForScreenshot()
        XCTAssertEqual(session.manualDriveReading?.result?.outcome, .stopped)
        XCTAssertEqual(read(session, in: scene), .left, "where the player stopped")
        XCTAssertTrue(session.continueManualDrive() || !session.canContinueManualDrive)
        session.endManualDrive()
        XCTAssertEqual(session.manualDriveDoorSides, [])
        XCTAssertNil(session.manualDriveDoorPlace)
    }

    func testARunThatEndsPastItsStopHasNoSide() throws {
        let (session, _) = try makeSession()
        let scene = Map3DScene(world: session.world)
        session.startManualDrive()
        var time = 0.0
        session.stepManualDrive(at: time)
        for _ in 0..<6_000 where session.manualDriveReading?.phase != .over {
            session.advance(realElapsed: GameSession.tickInterval)
            time += 0.1
            session.setManualDriveNotch(.fullPower)
            session.stepManualDrive(at: time)
        }
        XCTAssertEqual(session.manualDriveReading?.result?.outcome, .passed)
        XCTAssertEqual(read(session, in: scene), [])
    }
}
