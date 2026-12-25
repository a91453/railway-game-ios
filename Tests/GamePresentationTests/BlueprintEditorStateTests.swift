import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1917: what a tap puts on the blueprint, its budget and checks,
/// undo, the plans kept, and building it all as one command. Prices are
/// `testCosts`' (100 a 16 m of surface track, 1,000 a station).
@MainActor
final class BlueprintEditorStateTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() async throws {
        suiteName = "BlueprintEditorStateTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    private let reach: Int64 = 192

    private func session(cash: Money = 1_000_000) throws -> GameSession {
        GameSession(world: try makeWorld(width: 65_536, height: 32_768, balance: cash), language: .english)
    }

    private func entered(_ session: GameSession) -> BlueprintEditorState {
        var state = BlueprintEditorState()
        state.enter(in: session)
        return state
    }

    private func tap(_ state: inout BlueprintEditorState, _ x: Int64, _ y: Int64, in session: GameSession) {
        state.tap(at: PlanPoint(x: x, y: y), reach: reach, in: session)
    }

    private func check(_ state: inout BlueprintEditorState, in session: GameSession) async throws -> BlueprintCheck {
        let moment = state.moment(in: session)
        state.take(await session.blueprintCheck(state.plan), at: moment, in: session)
        return try XCTUnwrap(state.check(in: session))
    }

    /// 480 m of track with a station at each end and a line between them.
    private func drawn(in session: GameSession) -> BlueprintEditorState {
        var state = entered(session)
        tap(&state, 1_024, 8_192, in: session)
        tap(&state, 31_744, 8_192, in: session)
        state.choose(.station)
        tap(&state, 4_096, 8_192, in: session)
        tap(&state, 28_672, 8_192, in: session)
        state.choose(.line)
        for station in state.plan.stations { tap(&state, station.point.x, station.point.y, in: session) }
        state.finishLine(in: session)
        return state
    }

    // MARK: - Drawing

    func testTapsDrawTrackStationsAndALineAndTouchNothingBuilt() async throws {
        let session = try session()
        let before = session.world
        var state = drawn(in: session)
        XCTAssertEqual(state.plan.segments.count, 1)
        XCTAssertEqual(state.plan.stations.count, 2)
        XCTAssertEqual(state.plan.stations.map(\.platforms.count), [1, 1])
        XCTAssertNotEqual(state.plan.stations[0].name, state.plan.stations[1].name)
        XCTAssertEqual(state.plan.lines.map(\.stops), [state.plan.stations.map { .planned($0.id) }])
        XCTAssertEqual(state.plan.lines.map(\.name), ["Line 1"])
        XCTAssertFalse(state.isUnderWay)
        let check = try await check(&state, in: session)
        XCTAssertEqual(check.findings, [])
        XCTAssertFalse(check.isBlocked)
        XCTAssertEqual(session.world, before)
        XCTAssertEqual(session.commandLog.entries.count, 0)
    }

    func testTrackGoesOnFromItsEndUntilItsStartIsTappedAgain() throws {
        let session = try session()
        var state = entered(session)
        XCTAssertFalse(state.isUnderWay)
        tap(&state, 1_024, 8_192, in: session)
        XCTAssertTrue(state.isUnderWay)
        XCTAssertTrue(state.plan.isEmpty)
        tap(&state, 11_264, 8_192, in: session)
        tap(&state, 21_504, 8_192, in: session)
        XCTAssertEqual(state.plan.segments.count, 2)
        XCTAssertEqual(state.plan.segments[1].shape.from, state.plan.segments[0].shape.to, "one end, not two beside each other")
        tap(&state, 21_504, 8_192, in: session)
        XCTAssertFalse(state.isUnderWay)
        XCTAssertEqual(state.strokes.count, 2)
    }

    func testTheNetworkToolsDoubleTrackAndStructureAreFollowed() async throws {
        let session = try session()
        session.networkBuildsDouble = true
        session.networkStructure = .elevated
        session.networkHeight = 640
        var state = entered(session)
        tap(&state, 1_024, 8_192, in: session)
        tap(&state, 31_744, 8_192, in: session)
        XCTAssertEqual(state.plan.segments.map(\.shape.structure), [.elevated, .elevated])
        XCTAssertEqual(state.plan.segments.map(\.shape.from.z), [640, 640])
        state.choose(.station)
        tap(&state, 16_384, 8_192, in: session)
        XCTAssertEqual(state.plan.stations.map(\.platforms.count), [2], "a platform on each track of the pair")
        let check = try await check(&state, in: session)
        XCTAssertFalse(check.isBlocked)
        XCTAssertEqual(check.estimate.cost.elevatedTrack, 18_000, "two of 30 lengths at three times")
        state.undo()
        state.undo()
        XCTAssertTrue(state.plan.isEmpty, "the pair is one edit")
    }

    func testATapOnTheMiddleOfATrackStartsATurnout() async throws {
        let session = try session()
        var state = entered(session)
        tap(&state, 1_024, 8_192, in: session)
        tap(&state, 31_744, 8_192, in: session)
        tap(&state, 31_744, 8_192, in: session)
        tap(&state, 12_288, 8_192, in: session)
        guard case .track(.planned, _, _)? = state.start else { return XCTFail("\(String(describing: state.start))") }
        tap(&state, 24_576, 10_240, in: session)
        XCTAssertEqual(state.plan.junctions.count, 1, session.message?.text ?? "")
        let check = try await check(&state, in: session)
        XCTAssertFalse(check.isBlocked, "\(check.findings)")
        XCTAssertEqual(check.junctions.count, 1)
        XCTAssertEqual(state.strokes.count, 2, "the branch is drawn once checked")
        XCTAssertGreaterThan(check.estimate.cost.junctions, .zero)
        // And on from where the branch ends.
        tap(&state, 34_816, 12_288, in: session)
        XCTAssertEqual(state.plan.segments.count, 2, session.message?.text ?? "")
        let longer = try await self.check(&state, in: session)
        XCTAssertFalse(longer.isBlocked, "\(longer.findings)")
    }

    func testWhatCannotBeDrawnIsSaidAndDrawsNothing() throws {
        let session = try session()
        var state = entered(session)
        for tool in [BlueprintTool.station, .line, .erase] {
            state.choose(tool)
            session.message = nil
            tap(&state, 1_024, 8_192, in: session)
            XCTAssertEqual(session.message?.kind, .failure, "\(tool)")
            XCTAssertTrue(state.plan.isEmpty)
        }
        state.leave()
        state.choose(.track)
        tap(&state, 1_024, 8_192, in: session)
        XCTAssertNil(state.start, "taps are the map's again")
    }

    func testAStopTappedAgainComesOffTheLine() throws {
        let session = try session()
        var state = drawn(in: session)
        state.choose(.line)
        let first = state.plan.stations[0].point
        tap(&state, first.x, first.y, in: session)
        XCTAssertEqual(state.stops.count, 1)
        XCTAssertEqual(state.stopPlaces, [first])
        XCTAssertFalse(state.canFinishLine)
        tap(&state, first.x, first.y, in: session)
        XCTAssertEqual(state.stops, [])
        XCTAssertEqual(state.stopPlaces, [])
    }

    func testAPlannedLineCallsAtAStationThatStands() async throws {
        let session = try session()
        var first = drawn(in: session)
        _ = try await check(&first, in: session)
        XCTAssertTrue(first.build(in: session))
        var state = entered(session)
        tap(&state, 31_744, 8_192, in: session)
        tap(&state, 51_200, 8_192, in: session)
        state.choose(.station)
        tap(&state, 48_128, 8_192, in: session)
        state.choose(.line)
        let old = try XCTUnwrap(session.world.stations.first)
        tap(&state, old.location.x, old.location.y, in: session)
        tap(&state, state.plan.stations[0].point.x, state.plan.stations[0].point.y, in: session)
        state.finishLine(in: session)
        XCTAssertEqual(state.plan.lines.first?.stops, [.built(old.id), .planned(state.plan.stations[0].id)])
        XCTAssertEqual(state.plan.lines.first?.name, "Line 2")
        let check = try await check(&state, in: session)
        XCTAssertEqual(check.findings, [])
        XCTAssertTrue(state.build(in: session))
        XCTAssertEqual(session.world.lines.count, 2)
    }

    // MARK: - Taking back

    func testUndoTakesBackThePickThenTheEditAndClearComesBackWhole() throws {
        let session = try session()
        var state = drawn(in: session)
        let whole = state.plan
        state.choose(.line)
        tap(&state, whole.stations[0].point.x, whole.stations[0].point.y, in: session)
        state.undo()
        XCTAssertEqual(state.stops, [])
        XCTAssertTrue(state.plan.drawsTheSame(as: whole), "only the stop picked")
        state.clear()
        XCTAssertTrue(state.plan.isEmpty)
        XCTAssertEqual(state.strokes, [])
        state.undo()
        XCTAssertTrue(state.plan.drawsTheSame(as: whole))
        while state.canUndo { state.undo() }
        XCTAssertTrue(state.plan.isEmpty)
        while state.canRedo { state.redo() }
        XCTAssertTrue(state.plan.isEmpty, "to the clearing, the last edit made")
        state.undo()
        XCTAssertTrue(state.plan.drawsTheSame(as: whole))
    }

    func testErasingATrackTakesWhatStandsOnIt() throws {
        let session = try session()
        var state = drawn(in: session)
        state.choose(.erase)
        tap(&state, 16_384, 8_192, in: session)
        XCTAssertTrue(state.plan.segments.isEmpty)
        XCTAssertTrue(state.plan.stations.allSatisfy(\.platforms.isEmpty))
        state.undo()
        XCTAssertEqual(state.plan.segments.count, 1)
    }

    // MARK: - Checks

    func testStationsWithoutTrackOrLineArePointedOutWhereTheyAre() async throws {
        let session = try session()
        var state = drawn(in: session)
        // A second track apart from the first, with a station of its own.
        state.choose(.track)
        tap(&state, 1_024, 20_480, in: session)
        tap(&state, 31_744, 20_480, in: session)
        state.choose(.station)
        tap(&state, 16_384, 20_480, in: session)
        let alone = state.plan.stations[2]
        let advice = try await check(&state, in: session)
        XCTAssertEqual(advice.findings.map(\.reason), [.noLine])
        XCTAssertEqual(advice.findings.map(\.place), [alone.point])
        XCTAssertFalse(advice.isBlocked)
        XCTAssertTrue(state.canBuild(in: session), "advice stops nothing")

        state.choose(.line)
        tap(&state, state.plan.stations[0].point.x, state.plan.stations[0].point.y, in: session)
        tap(&state, alone.point.x, alone.point.y, in: session)
        state.finishLine(in: session)
        let stopped = try await check(&state, in: session)
        let finding = try XCTUnwrap(stopped.findings.first)
        XCTAssertEqual(finding.kind, .unconnected)
        XCTAssertTrue(finding.blocks)
        XCTAssertEqual(finding.reason, .noTrack(from: state.plan.stations[0].name, to: alone.name))
        XCTAssertEqual(finding.place, alone.point)
        XCTAssertEqual(state.blockedItems, [state.plan.lines[1].id])
        XCTAssertFalse(state.canBuild(in: session))
    }

    func testSteepAndConflictingTrackAreToldApart() async throws {
        typealias Shape = BlueprintTrackSegment.Shape
        func at(_ x: Int64, _ y: Int64, _ z: Int64 = 0) -> WorldCoordinate { WorldCoordinate(x: x, y: y, z: z) }
        let session = try session()
        var plan = BlueprintPlan()
        let steep = plan.addSegment(Shape(from: at(1_024, 4_096), to: at(21_504, 4_096, 768), structure: .elevated))
        let main = plan.addSegment(Shape(from: at(1_024, 12_288), to: at(31_744, 12_288), structure: .surface))
        let crossing = plan.addSegment(Shape(from: at(16_384, 9_216), to: at(16_384, 16_384), structure: .surface))
        let tooSteep = plan.addSegment(Shape(from: at(1_024, 24_576), to: at(5_120, 24_576, 2_048), structure: .elevated))
        let check = await session.blueprintCheck(plan)
        XCTAssertEqual(check.findings.map(\.item), [tooSteep, crossing, steep], "what stops it first")
        XCTAssertEqual(check.findings.map(\.kind), [.steep, .conflict, .steep])
        XCTAssertEqual(check.findings.map(\.blocks), [true, true, false])
        XCTAssertTrue(check.findings.allSatisfy { $0.place != nil })
        XCTAssertFalse(check.findings.contains { $0.item == main })
        guard case .steep(let perMille)? = check.findings.last?.reason else { return XCTFail() }
        XCTAssertGreaterThan(perMille, BlueprintCheck.steepPerMille)
        for language in DisplayLanguage.allCases {
            let texts = check.findings.map { $0.text(in: language) }
            XCTAssertEqual(Set(texts).count, 3, "\(texts)")
        }
    }

    func testACheckOfAnEarlierPlanOrNetworkIsNotTaken() async throws {
        let session = try session()
        var state = drawn(in: session)
        let moment = state.moment(in: session)
        let old = await session.blueprintCheck(state.plan)
        state.undo()
        state.take(old, at: moment, in: session)
        XCTAssertNil(state.lastCheck)
        _ = try await check(&state, in: session)
        XCTAssertNotNil(state.check(in: session))
        XCTAssertTrue(session.buildBlueprint(state.plan))
        XCTAssertNil(state.check(in: session), "the network is another now")
        XCTAssertNotNil(state.lastCheck, "its figures stay on screen meanwhile")
        XCTAssertFalse(state.canBuild(in: session))
    }

    // MARK: - The budget

    func testTheRowsAddUpToTheTotal() async throws {
        let session = try session()
        var state = drawn(in: session)
        let check = try await check(&state, in: session)
        let budget = BlueprintBudget(check.estimate, economy: session.world.economy)
        XCTAssertEqual(budget.rows.map(\.part), [.track, .bridgesAndTunnels, .stations])
        XCTAssertEqual(budget.rows.map(\.amount), [3_000, .zero, 2_000])
        XCTAssertEqual(budget.total, 5_000)
        XCTAssertEqual(budget.cash, 1_000_000)
        XCTAssertTrue(budget.isAffordable)
        XCTAssertEqual(budget.fundsText(in: .english), "Cash left after building: " + Money(995_000).wholeText)
        let said = try XCTUnwrap(state.confirmation(in: session))
        XCTAssertTrue(said.contains(budget.total.wholeText), said)
    }

    func testOneShortCannotBeBuiltAndSaysByHowMuch() async throws {
        let session = try session(cash: 4_999)
        var state = drawn(in: session)
        let check = try await check(&state, in: session)
        let budget = BlueprintBudget(check.estimate, economy: session.world.economy)
        XCTAssertFalse(budget.isAffordable)
        XCTAssertEqual(budget.shortfall, 1)
        XCTAssertEqual(budget.fundsText(in: .english), "Short by " + Money(1).wholeText)
        XCTAssertFalse(check.isBlocked, "nothing but the cash stops it")
        XCTAssertFalse(state.canBuild(in: session))
        let before = session.world
        XCTAssertFalse(state.build(in: session))
        XCTAssertFalse(session.buildBlueprint(state.plan), "nor by the command itself")
        XCTAssertEqual(session.world, before)
        XCTAssertEqual(session.message?.kind, .failure)
        XCTAssertFalse(state.plan.isEmpty)
    }

    // MARK: - Building

    func testAllIsBuiltAsOneCommandAndOneUndo() async throws {
        let session = try session()
        let before = session.world
        var state = drawn(in: session)
        let estimate = try await check(&state, in: session).estimate
        XCTAssertTrue(state.canBuild(in: session))
        let names = state.plan.stations.map(\.name)
        XCTAssertTrue(state.build(in: session))
        XCTAssertFalse(state.isOn)
        XCTAssertTrue(state.plan.isEmpty)
        XCTAssertEqual(session.world.stations.map(\.name), names)
        XCTAssertEqual(session.world.lines.map(\.name), ["Line 1"])
        XCTAssertEqual(before.economy.balance - session.world.economy.balance, estimate.total)
        XCTAssertEqual(session.message?.kind, .success)
        XCTAssertEqual(session.commandLog.entries.count, 1)
        session.undo()
        XCTAssertEqual(session.world.stations.count, 0)
        XCTAssertEqual(session.world.economy.balance, before.economy.balance)
    }

    func testARefusedPlanChangesNothingAtAll() async throws {
        let session = try session()
        var state = drawn(in: session)
        var plan = state.plan
        plan.addLine(named: "Lost", stops: [.planned(plan.stations[0].id), .built(StationID(rawValue: 99))])
        let before = session.world
        XCTAssertFalse(session.buildBlueprint(plan))
        XCTAssertEqual(session.world, before)
        XCTAssertEqual(session.message?.kind, .failure)
        _ = try await check(&state, in: session)
        XCTAssertTrue(state.canBuild(in: session), "the plan drawn is as it was")
    }

    func testTheCommandReadsBackAndReplaysTheSame() throws {
        let session = try session()
        let state = drawn(in: session)
        let command = PlayerCommand.buildBlueprint(BlueprintExecutionOrder(state.plan))
        let read = try JSONDecoder().decode(PlayerCommand.self, from: JSONEncoder().encode(command))
        XCTAssertEqual(read, command)
        XCTAssertEqual(command.name, "buildBlueprint")
        XCTAssertNotNil(command.actionText(in: .english))
        var once = session.world, again = session.world
        _ = try session.apply(command, to: &once)
        _ = try session.apply(read, to: &again)
        XCTAssertEqual(once, again)
        XCTAssertEqual(once.stations.count, 2)
    }

    // MARK: - Kept plans

    func testAPlanIsKeptByNameOpenedAndDeleted() throws {
        let session = try session()
        var state = drawn(in: session)
        XCTAssertTrue(state.hasUnsavedChanges)
        XCTAssertEqual(state.suggestedName(among: [], in: .english), "Blueprint 1")
        XCTAssertFalse(state.save(as: "  ", in: session, defaults: defaults))
        XCTAssertTrue(state.save(as: " North line ", in: session, defaults: defaults))
        XCTAssertFalse(state.hasUnsavedChanges)
        XCTAssertEqual(state.suggestedName(among: [], in: .english), "North line")
        let whole = state.plan
        state.clear()
        XCTAssertTrue(state.save(as: "Empty", in: session, defaults: defaults) == false, "nothing to keep")

        let kept = try XCTUnwrap(BlueprintStore.plans(for: session.world, in: defaults).first)
        XCTAssertEqual(kept.name, "North line")
        XCTAssertTrue(kept.plan.drawsTheSame(as: whole))
        XCTAssertEqual(kept.summary(in: .english), "Stations: 2 · Track: 1 · Lines: 1")
        var other = entered(session)
        other.open(kept)
        XCTAssertTrue(other.plan.drawsTheSame(as: whole))
        XCTAssertFalse(other.hasUnsavedChanges)
        XCTAssertEqual(other.strokes.count, 1)
        // Kept again, it takes its own place.
        XCTAssertTrue(other.save(as: "South line", in: session, defaults: defaults))
        XCTAssertEqual(BlueprintStore.plans(for: session.world, in: defaults).map(\.name), ["South line"])
        other.delete(kept, in: session, defaults: defaults)
        XCTAssertEqual(BlueprintStore.plans(for: session.world, in: defaults), [])
        XCTAssertTrue(other.hasUnsavedChanges)
        XCTAssertNil(other.saved)
    }

    func testNoMoreThanTheMostAreKept() throws {
        let session = try session()
        for number in 1...BlueprintStore.maximumPlans {
            var state = drawn(in: session)
            XCTAssertTrue(state.save(as: "\(number)", in: session, defaults: defaults))
        }
        var state = drawn(in: session)
        XCTAssertFalse(state.save(as: "one more", in: session, defaults: defaults))
        XCTAssertEqual(session.message?.kind, .failure)
        XCTAssertEqual(BlueprintStore.plans(for: session.world, in: defaults).count, BlueprintStore.maximumPlans)
    }

    // MARK: - Words and colours

    func testEveryWordIsInThreeLanguages() {
        for tool in BlueprintTool.allCases {
            // 「路線」 is a line in both Chinese and Japanese.
            XCTAssertEqual(Set(DisplayLanguage.allCases.map { tool.title(in: $0) }).count, tool == .line ? 2 : 3, "\(tool)")
            for isUnderWay in [false, true] {
                XCTAssertEqual(Set(DisplayLanguage.allCases.map { tool.hint(isUnderWay: isUnderWay, in: $0) }).count, DisplayLanguage.allCases.count)
            }
        }
        for part in BlueprintBudget.Part.allCases {
            XCTAssertEqual(Set(DisplayLanguage.allCases.map { part.title(in: $0) }).count, DisplayLanguage.allCases.count, "\(part)")
        }
    }

    func testTheInkReadsOnItsPaper() {
        for color in [BlueprintInk.ink, BlueprintInk.line, BlueprintInk.blocked] {
            XCTAssertGreaterThanOrEqual(LineBadge.contrastRatio(color, BlueprintInk.paper), 4.5)
        }
    }
}
