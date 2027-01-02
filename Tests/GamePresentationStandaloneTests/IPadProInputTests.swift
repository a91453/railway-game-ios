import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decisions 2500, 2506 and 2567: the iPad's keyboard, trackpad and pencil on the
/// 3D map, and what the hand feels of them.
@MainActor
final class IPadProInputTests: XCTestCase {
    private typealias Binding = IPadProKeyBinding
    private typealias Palette = PencilRadialPalette

    // MARK: The keyboard

    func testTheMapsKeys() {
        let expected: [(Binding.Key, IPadProAction)] = [
            (.character("w"), .moveForward), (.character("a"), .moveLeft), (.character("s"), .moveBack), (.character("d"), .moveRight),
            (.up, .moveForward), (.left, .moveLeft), (.down, .moveBack), (.right, .moveRight),
            (.character("q"), .turnLeft), (.character("e"), .turnRight), (.character("r"), .raiseView), (.character("f"), .lowerView),
            (.space, .togglePause),
            (.character("1"), .speed(.x1)), (.character("2"), .speed(.x10)), (.character("3"), .speed(.x60)), (.character("4"), .speed(.normal)),
            (.character("t"), .tool(.track)), (.character("p"), .tool(.station)), (.character("x"), .tool(.remove)),
            (.character("h"), .layer(.elevated)), (.character("g"), .layer(.ground)), (.character("u"), .layer(.underground)),
            (.tab, .nextTrain), (.escape, .cancel),
        ]
        for (key, action) in expected {
            XCTAssertEqual(Binding.action(for: key, in: .map), action, "\(key)")
        }
        XCTAssertEqual(Binding.action(for: .character("z"), command: true, in: .map), .undo)
        XCTAssertEqual(Binding.action(for: .character("z"), command: true, shift: true, in: .map), .redo)
        XCTAssertNil(Binding.action(for: .character("z"), in: .map))
        XCTAssertNil(Binding.action(for: .character("w"), command: true, in: .map), "⌘W is the system's")
        XCTAssertEqual(Binding.all(in: .map).count, expected.count + 2)
    }

    func testDrivingTheKeyboardIsTheConsole() {
        let expected: [(Binding.Key, IPadProAction)] = [
            (.character("w"), .power), (.up, .power), (.character("s"), .brake), (.down, .brake), (.character("b"), .emergencyBrake),
            (.space, .horn), (.character("o"), .doors), (.character("l"), .headlights), (.character("c"), .changeView),
        ]
        for (key, action) in expected {
            XCTAssertEqual(Binding.action(for: key, in: .driving), action, "\(key)")
        }
        XCTAssertEqual(Binding.all(in: .driving).count, expected.count, "nothing builds, pauses or leaves the cab by a key brushed")
    }

    func testTheOtherModesTakeOnlyWhatTheyCanDo() {
        XCTAssertTrue(Binding.all(in: .off).isEmpty)
        XCTAssertTrue(Binding.all(in: .viewing).allSatisfy(\.action.movesView))
        XCTAssertFalse(Binding.all(in: .following).contains { $0.action.movesView }, "the camera is on the vehicle")
        XCTAssertEqual(Binding.action(for: .tab, in: .following), .nextTrain)
        for mode in IPadProInputMode.allCases {
            let keys = Binding.all(in: mode).map { "\($0.key) \($0.command) \($0.shift)" }
            XCTAssertEqual(Set(keys).count, keys.count, "a key twice in \(mode)")
        }
    }

    func testTheModeFollowsWhatTheScreenDoes() {
        func mode(_ covered: Bool = false, manage: Bool = true, photo: Bool = false, follow: Bool = false, drive: Bool = false) -> IPadProInputMode {
            IPadProInputMode(isCovered: covered, canManage: manage, isPhotographing: photo, isFollowing: follow, isDriving: drive)
        }
        XCTAssertEqual(mode(), .map)
        XCTAssertEqual(mode(follow: true), .following)
        XCTAssertEqual(mode(follow: true, drive: true), .driving)
        XCTAssertEqual(mode(photo: true, follow: true, drive: true), .viewing)
        XCTAssertEqual(mode(manage: false), .viewing)
        XCTAssertEqual(mode(true, follow: true, drive: true), .off)
    }

    func testHeldKeysMoveTheViewEvenly() {
        XCTAssertTrue(KeyboardCameraStep([IPadProAction](), seconds: 1).isStill)
        XCTAssertTrue(KeyboardCameraStep([.moveLeft, .moveRight], seconds: 0.05).isStill)
        let one = KeyboardCameraStep([.moveForward], seconds: 0.05)
        XCTAssertGreaterThan(one.dragY, 0, "the ground comes towards the player")
        let two = KeyboardCameraStep([.moveForward, .moveLeft], seconds: 0.05)
        XCTAssertEqual((two.dragX * two.dragX + two.dragY * two.dragY).squareRoot(), one.dragY, accuracy: 1e-9)
        XCTAssertGreaterThan(two.dragX, 0)
        XCTAssertEqual(KeyboardCameraStep([.turnRight], seconds: 5), KeyboardCameraStep([.turnRight], seconds: 0.1), "a late frame is no leap")
        XCTAssertEqual(KeyboardCameraStep([.turnRight], seconds: 0.05).turn, -KeyboardCameraStep([.turnLeft], seconds: 0.05).turn)
        XCTAssertGreaterThan(KeyboardCameraStep([.raiseView], seconds: 0.05).leanY, 0)
    }

    func testTheLayersGoByTheBarsHeights() {
        let range = NetworkBuilding.heightRange
        XCTAssertEqual(TrackLayer.elevated.height(from: 0), TrackStructure.clearance)
        XCTAssertEqual(TrackLayer.elevated.height(from: -TrackStructure.clearance), TrackStructure.clearance, "up from a tunnel is a viaduct, not the ground")
        XCTAssertEqual(TrackLayer.elevated.height(from: range.upperBound), range.upperBound)
        XCTAssertEqual(TrackLayer.underground.height(from: 0), -TrackStructure.clearance)
        XCTAssertEqual(TrackLayer.underground.height(from: range.lowerBound), range.lowerBound)
        XCTAssertEqual(TrackLayer.ground.height(from: range.upperBound), 0)
        for layer in TrackLayer.allCases { XCTAssertEqual(TrackLayer(height: layer.height(from: 0)), layer) }
    }

    // MARK: Double tap

    func testADoubleTapGoesToTheRemoverAndBack() {
        var tools = PencilToolMemory()
        XCTAssertEqual(tools.result(of: .switchEraser), .choose(.track), "nothing out yet: track")
        tools.note(.station)
        for _ in 0..<3 {
            XCTAssertEqual(tools.result(of: .switchEraser), .choose(.remove))
            tools.note(.remove)
            XCTAssertEqual(tools.result(of: .switchEraser), .choose(.station))
            tools.note(.station)
        }
    }

    func testADoubleTapGoesBackToTheToolBefore() {
        var tools = PencilToolMemory()
        tools.note(.track)
        XCTAssertEqual(tools.result(of: .switchPrevious), .choose(.remove))
        tools.note(.station)
        XCTAssertEqual(tools.result(of: .switchPrevious), .choose(.track))
        tools.note(.track)
        XCTAssertEqual(tools.result(of: .switchPrevious), .choose(.station))
        tools.note(nil)
        XCTAssertEqual(tools.result(of: .switchPrevious), .choose(.track), "put away: the same one out again")
        tools.note(.remove)
        tools.note(nil)
        XCTAssertEqual(tools.result(of: .switchEraser), .choose(.remove))
    }

    func testThePlayersSettingIsKept() {
        let tools = PencilToolMemory()
        XCTAssertEqual(tools.result(of: .ignore), PencilGestureResult.none)
        XCTAssertEqual(tools.result(of: .runShortcut), PencilGestureResult.none)
        XCTAssertEqual(tools.result(of: .showPalette), .togglePalette)
    }

    // MARK: The round palette

    private let room = Palette.Room(minX: 20, minY: 30, maxX: 1_000, maxY: 700)

    func testThePaletteOpensUnderTheTipAndStaysInTheRoom() {
        XCTAssertEqual(Palette(at: .init(x: 500, y: 350), in: room).centre, .init(x: 500, y: 350))
        let reach = Palette.radius + Palette.margin
        for (tip, centre) in [
            ((0.0, 0.0), (room.minX + reach, room.minY + reach)),
            ((2_000, 350), (room.maxX - reach, 350)),
            ((500, 699), (500, room.maxY - reach)),
        ] {
            XCTAssertEqual(Palette(at: .init(x: tip.0, y: tip.1), in: room).centre, .init(x: centre.0, y: centre.1))
        }
        let small = Palette.Room(minX: 0, minY: 0, maxX: 100, maxY: 60)
        XCTAssertEqual(Palette(at: .init(x: 90, y: 5), in: small).centre, .init(x: 50, y: 30))
        XCTAssertEqual(Palette(at: .init(x: .nan, y: 350), in: room).centre.x, 510)
    }

    func testAToolIsChosenByItsDirection() {
        let palette = Palette(at: .init(x: 500, y: 350), in: room)
        for item in Palette.Item.allCases {
            XCTAssertEqual(palette.item(at: palette.position(of: item)), item)
        }
        XCTAssertEqual(palette.item(at: .init(x: 500, y: 350 - 60)), .track, "the first is at the top")
        XCTAssertEqual(palette.item(at: .init(x: 499, y: 350 - 60)), .track, "and on both sides of it")
        XCTAssertNil(palette.item(at: palette.centre))
        XCTAssertNil(palette.item(at: .init(x: 500 + Palette.holeRadius - 1, y: 350)))
        XCTAssertNil(palette.item(at: .init(x: 500 + Palette.radius + Palette.outerSlack + 1, y: 350)))
        // The buttons stand clear of each other at 44 points.
        let a = palette.position(of: .track), b = palette.position(of: .station)
        XCTAssertGreaterThan(((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y)).squareRoot(), 44)
    }

    func testAPalettesLayerChosenAgainIsTheGround() {
        let up = TrackStructure.clearance
        XCTAssertEqual(Palette.Item.elevated.action(height: 0), .layer(.elevated))
        XCTAssertEqual(Palette.Item.elevated.action(height: up), .layer(.ground))
        XCTAssertEqual(Palette.Item.underground.action(height: up), .layer(.underground))
        XCTAssertEqual(Palette.Item.underground.action(height: -up), .layer(.ground))
        XCTAssertTrue(Palette.Item.elevated.isChosen(tool: .track, height: up))
        XCTAssertFalse(Palette.Item.elevated.isChosen(tool: .track, height: 0))
        XCTAssertTrue(Palette.Item.remove.isChosen(tool: .remove, height: 0))
    }

    // MARK: The barrel

    func testTheBarrelClicksOnceANotchAndNotForAShake() {
        let notch = PencilRollRatchet.notch, dead = PencilRollRatchet.dead
        var barrel = PencilRollRatchet()
        XCTAssertEqual(barrel.clicks(at: 1), 0, "where it starts")
        XCTAssertEqual(barrel.clicks(at: 1 + notch), 0, "on the notch is not past it")
        XCTAssertEqual(barrel.clicks(at: 1 + notch + dead * 1.1), 1)
        for shake in [0.9, 1.1, 0.5, 1.2] {
            XCTAssertEqual(barrel.clicks(at: 1 + notch + dead * shake), 0)
        }
        XCTAssertEqual(barrel.clicks(at: 1 - dead * 1.1), -1)
        XCTAssertEqual(barrel.clicks(at: 1 + 2 * notch + dead * 1.1), 2, "a quick turn is as many")
        XCTAssertEqual(barrel.clicks(at: .nan), 0)
    }

    func testTheBarrelGoesRoundPastHalfATurn() {
        let notch = PencilRollRatchet.notch
        var barrel = PencilRollRatchet(), clicks = 0
        for step in 0...36 {
            let angle = (Double(step) * notch / 2 + 0.01).remainder(dividingBy: 2 * .pi)
            clicks += barrel.clicks(at: angle)
        }
        XCTAssertEqual(clicks, 17, "a full turn is 18 notches, the last still short of its dead zone")
        XCTAssertEqual(barrel.clicks(at: 2), 0, "a leap is the pencil waking elsewhere")
        barrel.reset()
        XCTAssertEqual(barrel.clicks(at: 0), 0)
    }

    func testThePhotoModesTurnIsSmoothPastTheFirstDegrees() {
        var barrel = PencilRollTurn()
        XCTAssertEqual(barrel.turn(to: 0), 0)
        XCTAssertEqual(barrel.turn(to: PencilRollTurn.dead * 0.9), 0)
        XCTAssertEqual(barrel.turn(to: PencilRollTurn.dead + 0.02), 0.02, accuracy: 1e-9)
        XCTAssertEqual(barrel.turn(to: PencilRollTurn.dead + 0.021), 0.001, accuracy: 1e-9)
        XCTAssertEqual(barrel.turn(to: PencilRollTurn.dead), -0.021, accuracy: 1e-9)
        XCTAssertEqual(barrel.turn(to: 3), 0, "a leap turns nothing")
    }

    func testTheHandleNeverSlipsIntoTheEmergencyBrake() {
        XCTAssertEqual(ManualDrive.Notch.neutral.moved(by: 1).mark, "P1")
        XCTAssertEqual(ManualDrive.Notch.fullPower.moved(by: 3), .fullPower)
        XCTAssertEqual(ManualDrive.Notch.neutral.moved(by: -20), .fullBrake)
        XCTAssertEqual(ManualDrive.Notch.fullBrake.moved(by: -1), .fullBrake)
        XCTAssertEqual(ManualDrive.Notch.emergency.moved(by: -1), .emergency)
        XCTAssertEqual(ManualDrive.Notch.emergency.moved(by: 1), .fullBrake)
    }

    // MARK: The hand, the readout, the switches

    func testAHandBesideThePencilMovesNothing() {
        XCTAssertFalse(PencilTouchRule.takes(isPencil: false, isFinger: true, pencilIsDown: true))
        XCTAssertTrue(PencilTouchRule.takes(isPencil: false, isFinger: true, pencilIsDown: false))
        XCTAssertTrue(PencilTouchRule.takes(isPencil: true, isFinger: false, pencilIsDown: true))
        XCTAssertTrue(PencilTouchRule.takes(isPencil: false, isFinger: false, pencilIsDown: true), "a pointer")
        XCTAssertTrue(PencilTouchRule.draws(isPencil: true, fingerDraws: false))
        XCTAssertFalse(PencilTouchRule.draws(isPencil: false, fingerDraws: false))
        XCTAssertTrue(PencilTouchRule.draws(isPencil: false, fingerDraws: true))
    }

    func testTheReadoutIsAFewFigures() throws {
        let cost = Money(1_200_000)
        let full = try XCTUnwrap(HoverReadout(length: 4_096, tightestRadius: 320, perMille: 27, cost: cost, in: .english))
        XCTAssertEqual(full.text, "\(TrackCurvature.radiusText(320, in: .english)) · 27‰ · \(cost.moneyText)")
        XCTAssertFalse(full.isProblem)
        let straight = try XCTUnwrap(HoverReadout(length: 4_096, tightestRadius: nil, perMille: nil, cost: nil, in: .japanese))
        XCTAssertEqual(straight.text, NetworkBuilding.lengthText(4_096, in: .japanese))
        XCTAssertNil(HoverReadout(length: 0, tightestRadius: 320, perMille: 27, cost: cost, in: .english))
    }

    func testTheDriversDoorsShutAndOpenFromWhereTheyAre() {
        var cab = CabSwitches()
        XCTAssertTrue(cab.isIdle(at: 0))
        cab.toggleDoors(at: 100)
        XCTAssertEqual(cab.doorShare(at: 100), 1, accuracy: 1e-9)
        XCTAssertEqual(cab.doorShare(at: 100 + CabSwitches.doorSeconds / 2), 0.5, accuracy: 1e-9)
        cab.toggleDoors(at: 100 + CabSwitches.doorSeconds / 2)
        XCTAssertEqual(cab.doorShare(at: 100 + CabSwitches.doorSeconds / 2), 0.5, accuracy: 1e-9, "no jump")
        XCTAssertEqual(cab.doorShare(at: 200), 1)
        cab.toggleDoors(at: 300)
        XCTAssertEqual(cab.doorShare(at: 400), 0)
        cab.leaveStop()
        XCTAssertEqual(cab.doorShare(at: 400), 1)
        cab.toggleHeadlights()
        XCTAssertFalse(cab.isIdle(at: 400))
    }

    func testTheViewKeyGoesRound() {
        XCTAssertEqual(Map3DFollow.View.cab.nextFromConsole, .window)
        XCTAssertEqual(Map3DFollow.View.window.nextFromConsole, .back)
        XCTAssertEqual(Map3DFollow.View.back.nextFromConsole, .cab)
        XCTAssertEqual(Map3DFollow.View.side.nextFromConsole, .cab)
    }

    // MARK: On a session

    private func blankSession() -> GameSession {
        GameSession(world: GameWorld(
            bounds: try! WorldBounds(width: 16_384, height: 8_192),
            economy: GameEconomy(balance: Money(1_000_000), costs: testCosts), clock: GameClock(speed: .paused)
        ))
    }

    func testALayersKeyBringsTheTrackToolOut() {
        let session = blankSession()
        session.chooseTrackLayer(.elevated)
        XCTAssertEqual(session.map3DQuickBuildTool, .track)
        XCTAssertEqual(session.networkHeight, TrackStructure.clearance)
        session.chooseMap3DTool(.station)
        session.chooseTrackLayer(.ground)
        XCTAssertEqual(session.map3DQuickBuildTool, .station, "a station is put on a layer too")
        XCTAssertEqual(session.networkHeight, 0)
    }

    func testHoveringSaysWhatTheTrackToHereCostsAndEscapeLetsGo() throws {
        let session = blankSession()
        let there = PlanPoint(x: 9_216, y: 2_048)
        session.chooseMap3DTool(.track)
        XCTAssertNil(session.hoverReadout(at: there, reach: 512), "nothing picked yet")
        XCTAssertFalse(session.letGoOfMap3DDraft())
        session.tapNetwork(at: PlanPoint(x: 1_024, y: 2_048), reach: 512)
        let before = session.world
        let readout = try XCTUnwrap(session.hoverReadout(at: there, reach: 512))
        XCTAssertFalse(readout.isProblem, readout.text)
        XCTAssertFalse(readout.text.isEmpty)
        XCTAssertEqual(session.world, before, "looking buys nothing")
        XCTAssertNil(session.networkEnd)
        XCTAssertTrue(session.letGoOfMap3DDraft())
        XCTAssertNil(session.networkStart)
        XCTAssertEqual(session.map3DQuickBuildTool, .track, "the tool stays out")
    }

    func testHoveringAStationSaysItsName() throws {
        let start = try makeWorld(width: 262_144, height: 32_768, balance: 1_000_000_000, speed: .x1)
        let world = try LineBuilder.line(through: (0..<3).map { PlanPoint(x: 8_192 + Int64($0) * 64_000, y: 8_192) }, in: start)
        let session = GameSession(world: world)
        session.setMap3DOpen(true)
        let station = try XCTUnwrap(world.stations.first)
        XCTAssertEqual(session.hoverReadout(at: station.location, reach: 512)?.text, station.name)
        XCTAssertNil(session.hoverReadout(at: PlanPoint(x: 40_000, y: 30_000), reach: 512))
    }

    func testTabGoesRoundTheTrains() throws {
        XCTAssertNil(blankSession().nextTrainToFollow)
        let start = try makeWorld(width: 262_144, height: 32_768, balance: 1_000_000_000, speed: .x1)
        let world = try LineBuilder.line(through: (0..<3).map { PlanPoint(x: 8_192 + Int64($0) * 64_000, y: 8_192) }, in: start)
        let session = GameSession(world: world)
        session.setMap3DOpen(true)
        let trains = world.trains.filter { $0.position != nil }.map(\.id).sorted()
        let first = try XCTUnwrap(trains.first)
        XCTAssertEqual(session.nextTrainToFollow, first)
        session.followTrain(first)
        XCTAssertEqual(session.nextTrainToFollow, trains.count > 1 ? trains[1] : nil)
    }

    func testABuildingsLookTurnsBothWays() {
        let session = blankSession()
        XCTAssertFalse(session.turnBuildingLook(by: 1), "no building tool out")
        session.chooseMap3DTool(.city)
        guard session.buildingKind.looks > 1 else { return XCTAssertFalse(session.turnBuildingLook(by: 1)) }
        session.buildingLook = 0
        XCTAssertTrue(session.turnBuildingLook(by: -1))
        XCTAssertEqual(session.buildingLook, session.buildingKind.looks - 1)
        XCTAssertTrue(session.turnBuildingLook(by: 1))
        XCTAssertEqual(session.buildingLook, 0)
    }

    func testNothingMovesAHandleNobodyHolds() {
        let session = blankSession()
        XCTAssertFalse(session.moveManualDriveNotch(by: 1))
        XCTAssertFalse(session.canWorkDrivenDoors)
    }

    // MARK: Decision 2506: what the hand feels

    func testTheHandleClicksOnceAMoveAndNotAtItsEnds() {
        typealias Notch = ManualDrive.Notch
        let up = IPadProFeedback(from: .neutral, to: Notch(step: 3))
        XCTAssertEqual(up?.cue, .throttleNotch)
        XCTAssertEqual(up?.notch?.mark, "P3")
        XCTAssertEqual(IPadProFeedback(from: Notch(step: 1), to: .neutral)?.notch?.mark, "N")
        XCTAssertEqual(IPadProFeedback(from: .neutral, to: Notch(step: -4))?.notch?.mark, "B4")
        XCTAssertNil(IPadProFeedback(from: .fullPower, to: Notch.fullPower.moved(by: 1)), "nothing past full power")
        XCTAssertNil(IPadProFeedback(from: .fullBrake, to: Notch.fullBrake.moved(by: -1)), "nor past B7")
        XCTAssertEqual(IPadProFeedback(from: .neutral, to: .emergency)?.cue, .emergencyBrake)
        XCTAssertNil(IPadProFeedback(from: .emergency, to: .emergency))
        XCTAssertEqual(IPadProFeedback(from: .emergency, to: .fullBrake)?.cue, .throttleNotch)
        XCTAssertNil(IPadProFeedback(.elevationSwitch).notch)
    }

    func testThePalettesToolsAreFeltAsThePencilComesOntoThem() {
        XCTAssertEqual(IPadProHapticCue.sector(from: nil, to: .track), .radialSectorChange)
        XCTAssertEqual(IPadProHapticCue.sector(from: .track, to: .station), .radialSectorChange)
        XCTAssertNil(IPadProHapticCue.sector(from: .track, to: .track))
        XCTAssertNil(IPadProHapticCue.sector(from: .track, to: nil))
    }

    private func drivingSession() throws -> GameSession {
        let start = try makeWorld(width: 262_144, height: 32_768, balance: 1_000_000_000, speed: .x1)
        var world = try LineBuilder.line(through: (0..<3).map { PlanPoint(x: 8_192 + Int64($0) * 64_000, y: 8_192) }, in: start)
        world.setRealisticOperation(true)
        let session = GameSession(world: world)
        session.setMap3DOpen(true)
        let train = try XCTUnwrap(world.trains.first).id
        session.followTrain(train)
        session.startManualDrive()
        for _ in 0..<120 where session.manualDriveRun?.driving == nil {
            session.advance(ticks: 50)
            session.stepManualDrive(at: nil)
        }
        XCTAssertNotNil(session.manualDriveRun?.driving)
        return session
    }

    func testTheDrivenHandleIsFeltNotchByNotchToItsEnds() throws {
        XCTAssertNil(blankSession().workHandle(by: 1), "nobody drives")
        XCTAssertNil(blankSession().pullEmergencyBrake())
        let session = try drivingSession()
        session.setManualDriveNotch(.neutral)
        var barrel = PencilRollRatchet(), marks: [String] = []
        _ = barrel.clicks(at: 0)
        // The barrel turned 200° clockwise, 5° at a time: ten notches, of
        // which the handle has only so many.
        for step in 1...41 {
            let clicks = barrel.clicks(at: (Double(step) * .pi / 36).remainder(dividingBy: 2 * .pi))
            guard clicks != 0, let felt = session.workHandle(by: clicks) else { continue }
            XCTAssertEqual(felt.cue, .throttleNotch)
            marks.append(try XCTUnwrap(felt.notch).mark)
        }
        XCTAssertEqual(marks, (1...ManualDrive.Notch.fullPower.step).map { "P\($0)" }, "one cue a notch, none at the end")
        XCTAssertEqual(session.workHandle(by: -40)?.notch, .fullBrake)
        XCTAssertNil(session.workHandle(by: -1), "B7 is the end of the brake")
        XCTAssertEqual(session.manualDriveRun?.driving?.drive.notch, .fullBrake)
        XCTAssertEqual(session.pullEmergencyBrake()?.cue, .emergencyBrake)
        XCTAssertNil(session.pullEmergencyBrake(), "felt once")
        XCTAssertNil(session.workHandle(by: -1))
        XCTAssertGreaterThanOrEqual(session.hornBlastSeconds, 0.45)
    }

    // MARK: Decision 2506: the horn's key

    func testATapOfTheHornIsOneBlast() {
        var horn = HornKey()
        XCTAssertTrue(horn.press(at: 10, every: 1))
        XCTAssertEqual(horn.phase, .tapped)
        for frame in 1...10 { XCTAssertFalse(horn.hold(at: 10 + Double(frame) / 60, every: 0.1)) }
        horn.release()
        XCTAssertEqual(horn.phase, .up)
        XCTAssertFalse(horn.hold(at: 12, every: 1), "let go, it blows no more")
        XCTAssertTrue(horn.press(at: 12.5, every: 1), "a tap again, a blast again")
    }

    func testTheHornHeldBlowsOnWithoutOverlapping() {
        for horn in TrainHorn.allCases {
            let length = horn.blastSeconds
            var key = HornKey(), blasts: [Double] = []
            if key.press(at: 0, every: length) { blasts.append(0) }
            for frame in 1...600 {
                let now = Double(frame) / 60
                // The keyboard's repeats and the frames ask together.
                let repeats = now > 0.5 && frame.isMultiple(of: 5) && key.press(at: now, every: length)
                if key.hold(at: now, every: length) || repeats { blasts.append(now) }
            }
            XCTAssertEqual(key.phase, .held)
            XCTAssertGreaterThan(blasts.count, 4, "\(horn)")
            for (a, b) in zip(blasts, blasts.dropFirst()) {
                XCTAssertGreaterThanOrEqual(b - a, length, "\(horn)")
                XCTAssertLessThan(b - a, length + 0.05, "\(horn) goes on")
            }
        }
    }

    func testAKeyboardThatOnlyRepeatsIsNoRunOfTaps() {
        // Where nobody can say the key is still down, it is let go between
        // the repeats.
        var horn = HornKey(), blasts = 0
        for index in 0..<60 {
            if horn.press(at: 5 + Double(index) * 0.08, every: 1.07) { blasts += 1 }
            horn.release()
        }
        XCTAssertLessThanOrEqual(blasts, 5, "4.8 seconds of repeats")
        XCTAssertGreaterThanOrEqual(blasts, 1)
    }

    /// The lengths ``TrainHorn/blastSeconds`` says are the files' own.
    func testABlastIsAsLongAsItsFile() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Resources/Audio")
        for horn in TrainHorn.allCases {
            let data = [UInt8](try Data(contentsOf: folder.appendingPathComponent("\(horn.resource.name).\(horn.resource.extension)")))
            func number(at index: Int) -> Int { (0..<4).reduce(0) { $0 | Int(data[index + $1]) << (8 * $1) } }
            var index = 12, bytesPerSecond = 0, seconds = 0.0
            while index + 8 <= data.count {
                let name = String(decoding: data[index..<index + 4], as: UTF8.self), size = number(at: index + 4)
                if name == "fmt " { bytesPerSecond = number(at: index + 16) }
                if name == "data" { seconds = Double(size) / Double(bytesPerSecond) }
                index += 8 + size + size % 2
            }
            XCTAssertGreaterThan(seconds, 0, "\(horn)")
            XCTAssertGreaterThanOrEqual(horn.blastSeconds, seconds, "\(horn) would sound over itself")
            XCTAssertLessThan(horn.blastSeconds, seconds + 0.2, "\(horn) would stop between blasts")
        }
    }

    // MARK: Decision 2506: two hands on one stretch

    func testTheLeftHandChangesTheLevelUnderTheRightHandsStretch() throws {
        let session = blankSession()
        let there = PlanPoint(x: 9_216, y: 2_048)
        XCTAssertNil(session.hoverCallout(at: there, reach: 512), "no tool out")
        session.chooseMap3DTool(.track)
        XCTAssertNil(session.hoverCallout(at: there, reach: 512), "nothing picked yet")
        session.tapTrackWithPencil(at: PlanPoint(x: 1_024, y: 2_048), reach: 512)
        let start = try XCTUnwrap(session.networkStart)
        let ground = try XCTUnwrap(session.hoverCallout(at: there, reach: 512))
        XCTAssertEqual(ground.layer, .ground)
        XCTAssertNotNil(ground.figures)

        XCTAssertEqual(session.chooseTrackLayer(.elevated), .elevationSwitch)
        XCTAssertEqual(session.networkStart, start, "the start stays picked")
        let elevated = try XCTUnwrap(session.hoverCallout(at: there, reach: 512))
        XCTAssertEqual(elevated.layer, .elevated)
        XCTAssertNotEqual(elevated.readout(in: .english), ground.readout(in: .english), "worked out again")
        XCTAssertEqual(session.chooseTrackLayer(.underground), .elevationSwitch)
        XCTAssertEqual(session.hoverCallout(at: there, reach: 512)?.layer, .underground)
        XCTAssertEqual(session.chooseTrackLayer(.ground), .elevationSwitch)
        XCTAssertNil(session.chooseTrackLayer(.ground), "there already: nothing to feel")
        XCTAssertEqual(session.hoverCallout(at: there, reach: 512), ground)

        XCTAssertFalse(session.takesOut(.track), "T with the track tool out lets go of nothing")
        XCTAssertTrue(session.takesOut(.station))
        XCTAssertEqual(session.networkStart, start)
    }

    func testTheKeysThatChangeTheRulerWorkItOutAgain() {
        let changing: [IPadProAction] = [.tool(.track), .layer(.elevated), .layer(.ground), .layer(.underground), .undo, .redo, .cancel]
        XCTAssertTrue(changing.allSatisfy(\.changesCallout))
        let others: [IPadProAction] = [.moveForward, .turnLeft, .togglePause, .speed(.x1), .power, .horn, .doors, .changeView]
        XCTAssertFalse(others.contains(where: \.changesCallout))
    }

    func testTheRulerSaysTheLevelThenTheFiguresOrTheProblem() {
        let up = TrackStructure.clearance, figures = HoverReadout(text: "Radius 320 m · 27‰")
        let metres = up / Int64(WorldCoordinate.unitsPerMetre)
        XCTAssertEqual(IPadProHoverCallout(height: up, figures: figures).readout(in: .english).text, "Elevated +\(metres) m · Radius 320 m · 27‰")
        XCTAssertEqual(IPadProHoverCallout(height: 0, figures: figures).readout(in: .traditionalChinese).text, "地面 · Radius 320 m · 27‰")
        XCTAssertEqual(IPadProHoverCallout(height: -up, figures: nil).readout(in: .traditionalChinese).text, "地下 -\(metres) 公尺")
        let problem = IPadProHoverCallout(height: up, figures: HoverReadout(text: "Too steep", isProblem: true)).readout(in: .english)
        XCTAssertTrue(problem.isProblem)
        XCTAssertEqual(problem.text, "Elevated +\(metres) m · Too steep")
        for height in [up, 0, -up] {
            let texts = [DisplayLanguage.english, .traditionalChinese, .japanese].map { IPadProHoverCallout(height: height, figures: nil).readout(in: $0).text }
            XCTAssertNotEqual(texts[0], texts[1])
            XCTAssertNotEqual(texts[0], texts[2], "no Japanese")
        }
    }

    func testThePencilDrawsAStretchAndItsEndIsFelt() throws {
        let session = blankSession()
        let from = PlanPoint(x: 1_024, y: 2_048), to = PlanPoint(x: 9_216, y: 2_048)
        XCTAssertNil(session.drawTrackWithPencil(from: from, to: to, reach: 256, .moved), "no tool out")
        XCTAssertNil(session.networkStart)
        session.chooseMap3DTool(.track)
        XCTAssertTrue(session.pencilDrawsTrack)
        XCTAssertFalse(session.map3DFingerDraws, "a finger still moves the map")
        let before = session.world
        session.drawTrackWithPencil(from: from, to: PlanPoint(x: 5_000, y: 2_600), reach: 256, .moved)
        // The left hand's key in the middle of the stroke.
        XCTAssertEqual(session.chooseTrackLayer(.elevated), .elevationSwitch)
        XCTAssertEqual(session.drawTrackWithPencil(from: from, to: to, reach: 256, .ended), .trackSnap)
        XCTAssertEqual(session.networkStart, .point(from))
        XCTAssertEqual(session.networkEnd, .point(to))
        XCTAssertEqual(session.networkHeight, TrackStructure.clearance)
        XCTAssertEqual(session.world, before, "nothing is built until ✓")

        // Built, the next stroke goes on from its end, begun in the open.
        session.buildNetworkTrack()
        let end = try XCTUnwrap(session.networkStart)
        let on = PlanPoint(x: 14_000, y: 2_048)
        session.drawTrackWithPencil(from: PlanPoint(x: 12_000, y: 6_000), to: on, reach: 256, .ended)
        XCTAssertEqual(session.networkStart, end)
        XCTAssertNotNil(session.networkEnd)
        session.drawTrackWithPencil(from: on, to: PlanPoint(x: 13_000, y: 3_000), reach: 256, .moved)
        session.drawTrackWithPencil(from: on, to: PlanPoint(x: 13_000, y: 3_000), reach: 256, .cancelled)
        XCTAssertNotNil(session.networkEnd, "a stroke let go of puts the end back")
    }

    func testAStretchThatCannotBeBuiltIsFeltSo() throws {
        let session = blankSession()
        session.chooseMap3DTool(.track)
        XCTAssertNil(session.tapTrackWithPencil(at: PlanPoint(x: 1_024, y: 2_048), reach: 16), "a start in the open")
        // Too short to be track.
        XCTAssertEqual(session.tapTrackWithPencil(at: PlanPoint(x: 1_060, y: 2_048), reach: 16), .trackInvalid)
        XCTAssertEqual(session.tapTrackWithPencil(at: PlanPoint(x: 9_216, y: 2_048), reach: 16), .trackSnap)
        XCTAssertNil(session.tapTrackWithPencil(at: PlanPoint(x: 9_216, y: 2_048), reach: 16), "the same end again")
    }

    func testJoiningTrackIsFeltOnceNotAllAlongIt() throws {
        let session = blankSession()
        session.chooseMap3DTool(.track)
        session.tapNetwork(at: PlanPoint(x: 1_024, y: 2_048), reach: 128)
        session.tapNetwork(at: PlanPoint(x: 9_216, y: 2_048), reach: 128)
        session.buildNetworkTrack()
        session.clearNetworkDraft()
        XCTAssertEqual(session.tapTrackWithPencil(at: PlanPoint(x: 1_024, y: 2_048), reach: 128), .trackSnap, "a start on track")
        session.clearNetworkDraft()
        let from = PlanPoint(x: 1_024, y: 6_000)
        session.networkSnapsToTrack = true
        XCTAssertNil(session.drawTrackWithPencil(from: from, to: PlanPoint(x: 3_300, y: 4_400), reach: 128, .moved))
        XCTAssertEqual(session.drawTrackWithPencil(from: from, to: PlanPoint(x: 5_000, y: 2_048), reach: 128, .moved), .trackSnap)
        XCTAssertNil(session.drawTrackWithPencil(from: from, to: PlanPoint(x: 5_100, y: 2_048), reach: 128, .moved), "still on it")
    }

    // MARK: Decision 2567: the keyboard's focus, read as text (the app is not built on Linux)

    /// Giving the focus up inside SwiftUI's update of the map asked its
    /// hosting view for the next responder, and the main thread never came
    /// back.
    func testTheFocusNeverMovesInsideAnUpdateOrATouch() throws {
        let bridge = try bridgeSource()
        let calls = #"\b(resignFirstResponder|becomeFirstResponder|resign|claim)\(\)"#
        for signature in ["func modeChanged()", "func takes(_ touch: UITouch)", "func update(_ host: Host)", "func didMoveToWindow()"] {
            let body = try body(of: signature, in: bridge)
            XCTAssertNil(body.range(of: calls, options: .regularExpression), "\(signature) moves the focus at once")
        }
        XCTAssertTrue(try body(of: "func takes(_ touch: UITouch)", in: bridge).contains("keys?.claimSoon()"))
        XCTAssertTrue(try body(of: "func modeChanged()", in: bridge).contains("if host.mode == .off { resignSoon() } else { claimSoon() }"))

        // Each is called in one place, besides the override's own `super`.
        let resign = try body(of: "func resign()", in: bridge), claim = try body(of: "func claim()", in: bridge)
        XCTAssertTrue(resign.contains("_ = resignFirstResponder()"))
        XCTAssertTrue(claim.contains("becomeFirstResponder()"))
        let whole = bridge.replacingOccurrences(of: "func resignFirstResponder()", with: "")
            .replacingOccurrences(of: "super.resignFirstResponder()", with: "")
        XCTAssertEqual(count("resignFirstResponder()", in: whole), 1)
        XCTAssertEqual(count("becomeFirstResponder()", in: whole), 1)
    }

    func testAChangeOfFocusWaitsInOneTaskThatCanBeCancelled() throws {
        let bridge = try bridgeSource()
        for (name, test) in [("resign", "isFirstResponder, input?.host.mode == .off"), ("claim", "!isFirstResponder, canBecomeFirstResponder")] {
            let soon = try body(of: "func \(name)Soon()", in: bridge)
            let cancels = try XCTUnwrap(soon.range(of: "responderTask?.cancel()"), name)
            let starts = try XCTUnwrap(soon.range(of: "responderTask = Task { @MainActor [weak self] in self?.\(name)() }"), name)
            XCTAssertLessThan(cancels.lowerBound, starts.lowerBound, name)
            XCTAssertTrue(try body(of: "func \(name)()", in: bridge).contains("guard !Task.isCancelled, \(test)"), name)
            // Nothing else runs it.
            XCTAssertEqual(count("\(name)()", in: bridge), 2, "\(name)() is called outside its task")
        }
        let letGo = try body(of: "func letGoOfKeys()", in: bridge)
        let offWindow = try XCTUnwrap(letGo.range(of: "if window == nil {"))
        XCTAssertTrue(letGo[offWindow.upperBound...].contains("responderTask?.cancel()"))
        XCTAssertTrue(try body(of: "func didMoveToWindow()", in: bridge).contains("if window == nil { letGoOfKeys() }"))
    }

    func testAnUpdateLeavesWhatTheLayerShowsForLater() throws {
        let bridge = try bridgeSource()
        let update = try body(of: "func update(_ host: Host)", in: bridge)
        for now in ["state.", "clearReadout()", "showNotch(", "closePalette()", "tidy()"] {
            XCTAssertFalse(update.contains(now), "update touches what the layer shows: \(now)")
        }
        XCTAssertTrue(update.contains("tidySoon()"))
        XCTAssertTrue(update.contains("keys?.modeChanged()"))
        let soon = try body(of: "func tidySoon()", in: bridge)
        XCTAssertTrue(soon.contains("tidyTask?.cancel()"))
        XCTAssertTrue(soon.contains("tidyTask = Task { @MainActor [weak self] in"))
        XCTAssertTrue(soon.contains("guard !Task.isCancelled else { return }"))
        let tidy = try body(of: "func tidy()", in: bridge)
        XCTAssertTrue(tidy.contains("if host.mode != .map { clearReadout() }"))
        XCTAssertTrue(tidy.contains("if notchTask == nil { showNotch(nil) }"))
        XCTAssertTrue(tidy.contains("if host.mode != .map, host.mode != .following, state.palette != nil { closePalette() }"))
    }

    /// The bridge without its comments.
    private func bridgeSource() throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent("RailwayGameApp/Views/Map3D/IPadProInputBridge.swift"), encoding: .utf8)
        return text.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.drop(while: { $0 == " " }).hasPrefix("//") }
            .joined(separator: "\n")
    }

    /// What is between the braces of the function with `signature`.
    private func body(of signature: String, in source: String) throws -> String {
        let start = try XCTUnwrap(source.range(of: signature), "no \(signature)")
        let open = try XCTUnwrap(source[start.upperBound...].firstIndex(of: "{"))
        var depth = 0
        for index in source[open...].indices {
            if source[index] == "{" { depth += 1 }
            if source[index] == "}" { depth -= 1 }
            if depth == 0 { return String(source[source.index(after: open)..<index]) }
        }
        XCTFail("\(signature) has no end")
        return ""
    }

    /// How often `name` stands in `source` as a word of its own.
    private func count(_ name: String, in source: String) -> Int {
        source.components(separatedBy: name).dropLast().filter { before in
            !(before.last.map { $0.isLetter || $0.isNumber } ?? false)
        }.count
    }

    // MARK: Three languages

    func testEveryTitleIsInThreeLanguages() {
        let actions = IPadProInputMode.allCases.flatMap(Binding.all).map(\.action)
        for action in actions {
            let titles = [DisplayLanguage.english, .traditionalChinese, .japanese].map(action.title)
            XCTAssertFalse(titles.contains(""), "\(action)")
            XCTAssertNotEqual(titles[0], titles[1], "\(action)")
            XCTAssertNotEqual(titles[0], titles[2], "\(action) has no Japanese")
        }
        for item in Palette.Item.allCases {
            XCTAssertNotEqual(item.title(in: .english), item.title(in: .japanese))
        }
        for mode in IPadProInputMode.allCases {
            let bindings = Binding.all(in: mode)
            for language in DisplayLanguage.allCases {
                let titles = Dictionary(grouping: bindings, by: { $0.action.title(in: language) })
                for (title, same) in titles { XCTAssertEqual(Set(same.map(\.action)).count, 1, "two keys called \(title) in \(mode)") }
            }
        }
    }
}
