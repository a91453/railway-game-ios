@testable import GamePresentation
import Foundation
import XCTest

/// Decision 1523: ``AppStoreTutorialOnboardingRegistry`` and
/// ``AppStoreTutorialOnboardingEngine``: the eight steps and their budget,
/// skip and the sandbox replay that never writes the career save, the
/// rescue's boundaries, the card length and one-card gate, the card pace,
/// the twelve scenarios and the sixteen reference cases the Python audit
/// computes too.
final class AppStoreTutorialOnboardingTests: XCTestCase {
    private typealias Spec = AppStoreTutorialOnboardingSpec
    private typealias Registry = AppStoreTutorialOnboardingRegistry
    private typealias Engine = AppStoreTutorialOnboardingEngine

    private let zh36 = "先點建造再選車站，把第一座車站放在發光的圓圈裡，接著往右拉出一段鐵軌吧。"
    private let ja42 = "建設をタップして駅を選び、光る輪の中に置いたら、右へ線路を引いて車両基地も建てよう。"
    private let en120 = "Tap Build, choose Station and place it on the glowing ring, then drag a track to the right and build a depot by it soon."

    private func run(_ tokens: [String], file: StaticString = #filePath, line: UInt = #line) throws -> Engine.State {
        try XCTUnwrap(Engine.run(tokens), "a token does not parse", file: file, line: line)
    }

    private let fullRun = ["do:cameraPannedAndZoomed@20", "do:stationBuilt@40", "do:trackLaid@50", "do:depotPlaced@35", "do:trainBought@30", "do:trainDeparted@45", "do:fareCollected@40", "do:timetableAndRealMapOpened@30"]

    // MARK: - Registry

    func testRegistryHoldsAndEightStepsFitFiveMinutes() {
        XCTAssertEqual(Engine.problems(), [])
        XCTAssertEqual(Registry.steps.map(\.id), Spec.StepID.allCases)
        XCTAssertEqual(Registry.steps.map(\.order), Array(1...8))
        XCTAssertEqual(Engine.totalBudgetSec(), 290)
        XCTAssertLessThanOrEqual(Engine.totalBudgetSec(), Registry.tutorialBudgetLimitSec)
        XCTAssertEqual(Registry.tutorialBudgetLimitSec, 300)
        XCTAssertEqual(Registry.steps.map(\.costYuan).reduce(0, +), 110_000)
        XCTAssertLessThanOrEqual(110_000, Registry.startingBalanceYuan)
        XCTAssertNil(Registry.steps[0].prerequisite)
        for index in 1..<Registry.steps.count {
            XCTAssertEqual(Registry.steps[index].prerequisite, Registry.steps[index - 1].id)
        }
        XCTAssertEqual(Registry.cards.count, Spec.CardOwner.allCases.count * Spec.Language.allCases.count)
        XCTAssertEqual(Registry.scenarios.count, 12)
        XCTAssertEqual(Registry.standardCases.count, 16)
        XCTAssertEqual(Set(Registry.scenarios.map(\.device)), Set(Spec.Device.allCases))
    }

    func testEveryAssetHasAnEarlierProducer() {
        for step in Registry.steps {
            for asset in step.requiresAssets {
                guard let producer = Engine.producer(of: asset) else {
                    XCTFail("nothing builds \(asset)")
                    continue
                }
                XCTAssertLessThan(Engine.step(producer).order, step.order, "\(step.id) needs \(asset)")
            }
        }
    }

    // MARK: - Skip and replay

    func testSkipWorksFromEveryStep() throws {
        for count in 0..<8 {
            let state = try run(["start"] + Array(fullRun.prefix(count)) + ["skip"])
            XCTAssertEqual(state.mode, .skipped, "after \(count) steps")
            XCTAssertNil(state.step)
            XCTAssertEqual(state.last, "skipped:\(Spec.StepID.allCases[count].rawValue)")
            XCTAssertEqual(state.career.saveRevision, count)
            // Free play: no hints, no rescue.
            XCTAssertEqual(Engine.apply(.wait(600), to: state).last, "ignored:wait")
        }
        XCTAssertEqual(try run(["skip"]).last, "ignored:skip")
    }

    func testReplayOnlyAfterCompletingOrSkipping() throws {
        XCTAssertEqual(try run(["replay"]).last, "ignored:replay")
        XCTAssertEqual(try run(["start", "replay"]).last, "ignored:replay")
        XCTAssertEqual(try run(["start", "skip", "replay"]).last, "replay:sandbox")
        XCTAssertEqual(try run(["start"] + fullRun + ["replay"]).last, "replay:sandbox")
        XCTAssertEqual(try run(["start", "skip", "replay", "replay"]).last, "ignored:replay")
    }

    func testSandboxReplayNeverWritesTheCareerSave() throws {
        let career = try run(["start"] + fullRun)
        XCTAssertEqual(career.mode, .completed)
        XCTAssertEqual(career.career, Engine.World(balanceYuan: 40_000, assets: Spec.AssetKind.allCases, cameraX: 1_200, cameraY: 900, saveRevision: 8))

        // A whole replay: eight sandbox writes, none to the career.
        var state = Engine.apply(.replay, to: career)
        XCTAssertEqual(state.slot, .sandbox)
        XCTAssertEqual(state.world, .fresh)
        for token in fullRun {
            state = Engine.apply(try XCTUnwrap(Engine.Action(token: token)), to: state)
            XCTAssertEqual(state.career, career.career, "career save touched by \(token)")
        }
        XCTAssertEqual(state.slot, .career)
        XCTAssertEqual(state.mode, .completed)
        XCTAssertEqual(state.last, "sandbox:closed:completed")
        XCTAssertEqual(state.sandboxWrites, 8)

        // Spending everything and deleting the station in the sandbox, then
        // skipping out: the career world is the same as before.
        state = Engine.apply(.replay, to: career)
        for token in Array(fullRun.prefix(5)) + ["spend:150000", "delete:station", "skip"] {
            state = Engine.apply(try XCTUnwrap(Engine.Action(token: token)), to: state)
            XCTAssertEqual(state.career, career.career, "career save touched by \(token)")
        }
        XCTAssertEqual(state.last, "sandbox:closed:skipped")
        XCTAssertEqual(state.mode, .completed)
        XCTAssertEqual(state.sandboxWrites, 5)
        XCTAssertEqual(state.rewinds, 1)
        XCTAssertNil(state.sandbox)
    }

    func testWrongEventDoesNotAdvance() throws {
        let state = try run(["start", "do:stationBuilt@5"])
        XCTAssertEqual(state.step, .step01CameraPanZoom)
        XCTAssertEqual(state.last, "ignored:stationBuilt")
        XCTAssertEqual(state.idleSec, 5)
    }

    func testStateRoundTripsThroughCodable() throws {
        let state = try run(["start", "do:cameraPannedAndZoomed@20", "do:stationBuilt@40", "spend:110000"])
        let data = try JSONEncoder().encode(state)
        XCTAssertEqual(try JSONDecoder().decode(Engine.State.self, from: data), state)
    }

    // MARK: - Money rescue

    func testGrantBoundaries() {
        let step = Spec.StepID.step03LayFirstTrack
        XCTAssertEqual(Engine.evaluate(.init(step: step, balanceYuan: 24_000)), .none)
        XCTAssertEqual(Engine.evaluate(.init(step: step, balanceYuan: 23_999)), .rescueGrantIssued(amountYuan: 12_001, newBalanceYuan: 36_000))
        XCTAssertEqual(Engine.evaluate(.init(step: step, balanceYuan: 0)), .rescueGrantIssued(amountYuan: 36_000, newBalanceYuan: 36_000))
        XCTAssertEqual(Engine.evaluate(.init(step: step, balanceYuan: 10_000, grantIssuedThisStep: true)), .offerAutoCompleteOrSkip)
        XCTAssertEqual(Engine.grantTarget(costYuan: 24_000), 36_000)
        XCTAssertEqual(Engine.grantTarget(costYuan: 36_000), 54_000)
        // A free step never grants.
        XCTAssertEqual(Engine.evaluate(.init(step: .step06AssignRouteAndDepart, balanceYuan: 0)), .none)
    }

    func testGrantOncePerStepThenOffer() throws {
        var state = try run(["start", "do:cameraPannedAndZoomed@20", "do:stationBuilt@40", "spend:110000"])
        XCTAssertEqual(state.last, "grant:26000->36000")
        XCTAssertEqual(state.grantedSteps, [.step03LayFirstTrack])
        state = Engine.apply(.spend(30_000), to: state)
        XCTAssertEqual(state.last, "hint:offerAutoCompleteOrSkip")
        XCTAssertEqual(state.world.balanceYuan, 6_000)
        state = Engine.apply(.autoComplete, to: state)
        XCTAssertEqual(state.step, .step04PlaceDepot)
        // Step 4 costs 20,000: its own grant.
        XCTAssertEqual(state.last, "grant:24000->30000")
        XCTAssertEqual(state.grants, 2)
    }

    // MARK: - Deleted assets

    func testRewindChain() {
        XCTAssertEqual(Engine.evaluate(.init(step: .step05BuyFirstTrain, assets: [.station, .track])), .rewindToPrerequisiteStep(.step04PlaceDepot))
        XCTAssertEqual(Engine.evaluate(.init(step: .step05BuyFirstTrain, assets: [.station, .depot])), .rewindToPrerequisiteStep(.step03LayFirstTrack))
        XCTAssertEqual(Engine.evaluate(.init(step: .step07WatchFirstFareIncome, assets: [.depot, .train, .route])), .rewindToPrerequisiteStep(.step02BuildFirstStation))
        XCTAssertEqual(Engine.evaluate(.init(step: .step08OpenTimetableAndRealMap, assets: [.station, .track, .depot, .train])), .rewindToPrerequisiteStep(.step06AssignRouteAndDepart))
        // A deletion outranks being short of money.
        XCTAssertEqual(Engine.evaluate(.init(step: .step05BuyFirstTrain, balanceYuan: 0, assets: [.station, .track])), .rewindToPrerequisiteStep(.step04PlaceDepot))
        // Nothing needed is missing: no rewind.
        for step in Registry.steps {
            XCTAssertNil(Engine.rewindTarget(step: step.id, assets: step.requiresAssets))
        }
    }

    func testDepotDeletedAtStep5RewindsAndRebuildingMovesOn() throws {
        var state = try run(["start", "do:cameraPannedAndZoomed@20", "do:stationBuilt@40", "do:trackLaid@50", "do:depotPlaced@35", "delete:depot"])
        XCTAssertEqual(state.step, .step04PlaceDepot)
        XCTAssertEqual(state.rewinds, 1)
        state = Engine.apply(.perform(.depotPlaced, afterSec: 30), to: state)
        XCTAssertEqual(state.step, .step05BuyFirstTrain)
        XCTAssertEqual(state.world.balanceYuan, 56_000)
    }

    func testRelayingTrackSkipsStepsWhoseAssetsStillStand() throws {
        let state = try run(["start", "do:cameraPannedAndZoomed@1", "do:stationBuilt@1", "do:trackLaid@1", "do:depotPlaced@1", "do:trainBought@1", "delete:track", "do:trackLaid@1"])
        XCTAssertEqual(state.step, .step06AssignRouteAndDepart)
        XCTAssertEqual(state.last, "advanced:step06AssignRouteAndDepart")
        XCTAssertEqual(state.career.saveRevision, 6)
    }

    // MARK: - Idle and camera

    func testIdleLadderBoundaries() {
        let expected: [(Int, Engine.RescueVerdict)] = [
            (0, .none), (19, .none), (20, .highlightArrow), (44, .highlightArrow),
            (45, .interactiveDemo), (89, .interactiveDemo), (90, .offerAutoCompleteOrSkip), (600, .offerAutoCompleteOrSkip),
        ]
        for (idle, verdict) in expected {
            XCTAssertEqual(Engine.idleTier(idleSec: idle), verdict, "\(idle) s")
            XCTAssertEqual(Engine.evaluate(.init(step: .step01CameraPanZoom, idleSec: idle)), verdict, "\(idle) s")
        }
    }

    func testCameraOffTheMap() throws {
        XCTAssertTrue(Engine.isOnMap(x: 0, y: 0))
        XCTAssertTrue(Engine.isOnMap(x: 4_000, y: 3_000))
        XCTAssertFalse(Engine.isOnMap(x: 4_001, y: 900))
        XCTAssertFalse(Engine.isOnMap(x: 1_200, y: -1))
        XCTAssertEqual(Engine.evaluate(.init(step: .step02BuildFirstStation, cameraX: 5_200, idleSec: 19)), .none)
        XCTAssertEqual(Engine.evaluate(.init(step: .step02BuildFirstStation, cameraX: 5_200, idleSec: 20)), .showReturnHomePulse)
        XCTAssertEqual(Engine.evaluate(.init(step: .step02BuildFirstStation, cameraX: 5_200, idleSec: 45)), .showReturnHomePulse)
        XCTAssertEqual(Engine.evaluate(.init(step: .step02BuildFirstStation, cameraX: 5_200, idleSec: 90)), .offerAutoCompleteOrSkip)
        // Tapping home only works once the pulse is shown.
        XCTAssertEqual(try run(["start", "pan:5200,900", "tapHome"]).last, "ignored:tapHome")
        let home = try run(["start", "pan:5200,900", "wait:20", "tapHome"])
        XCTAssertEqual(home.last, "recentered:1200,900")
        XCTAssertEqual(home.world.cameraX, Registry.homeX)
        XCTAssertFalse(home.pulseShown)
    }

    // MARK: - Cards

    func testLengthLimitBoundaries() {
        XCTAssertEqual(Engine.units(of: zh36), 36)
        XCTAssertEqual(Engine.units(of: ja42), 42)
        XCTAssertEqual(Engine.units(of: en120), 120)
        let cases: [(Spec.Language, String, String)] = [
            (.zhHant, zh36, "show:zhHant:36/36"),
            (.zhHant, zh36 + "！", "reject:overLength:zhHant:37/36"),
            (.ja, ja42, "show:ja:42/42"),
            (.ja, ja42 + "！", "reject:overLength:ja:43/42"),
            (.en, en120, "show:en:120/120"),
            (.en, en120 + "!", "reject:overLength:en:121/120"),
            (.en, "", "reject:empty"),
        ]
        for (language, text, code) in cases {
            XCTAssertEqual(Engine.decideCallout(language: language, kind: .step, text: text, visible: nil).code, code)
        }
    }

    func testOneCardAtATime() {
        XCTAssertEqual(Registry.maxConcurrentCallouts, 1)
        XCTAssertEqual(Engine.decideCallout(language: .ja, kind: .step, text: "駅", visible: .step).code, "reject:concurrent:step")
        XCTAssertEqual(Engine.decideCallout(language: .ja, kind: .hint, text: "駅", visible: .hint).code, "reject:concurrent:hint")
        XCTAssertEqual(Engine.decideCallout(language: .ja, kind: .step, text: "駅", visible: .rescue).code, "reject:concurrent:rescue")
        XCTAssertEqual(Engine.decideCallout(language: .en, kind: .rescue, text: "Go", visible: .step).code, "replace:step:en:2/120")
        XCTAssertEqual(Engine.decideCallout(language: .en, kind: .hint, text: "Go", visible: .step).code, "replace:step:en:2/120")
        // Over length is refused before the screen is even looked at.
        XCTAssertEqual(Engine.decideCallout(language: .en, kind: .rescue, text: en120 + "!", visible: .step).code, "reject:overLength:en:121/120")
    }

    func testCardPaceAndHeight() {
        XCTAssertEqual(Engine.cardTextWidthPt, 311)
        XCTAssertEqual(Engine.charsPerLine(.zhHant), 18)
        XCTAssertEqual(Engine.charsPerLine(.en), 34)
        XCTAssertEqual(Engine.maxCardHeightPt, 207)
        XCTAssertEqual(Engine.pacing(language: .zhHant, text: zh36).code, "units=36 lines=2 height=142pt dwell=6s collapse=12s fits")
        XCTAssertEqual(Engine.pacing(language: .ja, text: ja42).code, "units=42 lines=3 height=164pt dwell=6s collapse=12s fits")
        XCTAssertEqual(Engine.pacing(language: .en, text: en120).code, "units=120 lines=4 height=186pt dwell=8s collapse=14s fits")
        XCTAssertEqual(Engine.pacing(language: .en, text: "Go").dwellSec, Registry.minDwellSec)
        for card in Registry.cards {
            let pace = Engine.pacing(language: card.language, text: card.text)
            XCTAssertTrue(pace.fits, "\(card.owner) \(card.language)")
            XCTAssertLessThan(pace.collapseSec, Registry.idleArrowSec)
            XCTAssertLessThanOrEqual(pace.units, Engine.softLimit(card.language))
        }
    }

    // MARK: - Scenarios and reference cases

    func testScenarios() throws {
        for scenario in Registry.scenarios {
            let state = try run(scenario.actions)
            XCTAssertEqual(Engine.outcome(state), scenario.expected, scenario.id)
        }
    }

    func testStandardCasesAndDigestMatchPython() {
        for item in Registry.standardCases {
            XCTAssertEqual(Engine.runCase(item.input), item.expected, item.id)
        }
        // The Python audit recomputes the same FNV-1a 64 over the same
        // sixteen lines; both sides hold it to this constant.
        XCTAssertEqual(Engine.standardCasesDigest(), Registry.standardCasesDigest)
        XCTAssertEqual(Engine.fnv1a64(""), 0xcbf2_9ce4_8422_2325)
        XCTAssertEqual(Engine.fnv1a64("a"), 0xaf63_dc4c_8601_ec8c)
        XCTAssertEqual(Engine.runCase("nonsense"), "error:kind:nonsense")
        XCTAssertEqual(Engine.runCase("rescue step=stepX"), "error:step")
    }

    func testBadTokensDoNotParse() {
        for token in ["start:", "wait:-1", "wait:x", "do:stationBuilt", "do:flying@3", "delete:tunnel", "pan:1", "card:fr:step:x", "card:en:popup:x", "jump"] {
            XCTAssertNil(Engine.Action(token: token), token)
        }
        XCTAssertEqual(Engine.Action(token: "card:en:step:a:b"), .callout(.en, .step, "a:b"))
    }

    func testPendingItems() {
        let pending = Registry.pendingItems
        XCTAssertEqual(pending.count, Registry.tunables.filter { $0.certainty == .gameDefault }.count + 8 + 4)
        XCTAssertTrue(pending.contains("idleArrowSec = 20 s"))
        XCTAssertTrue(pending.contains("zhHantHardLimit = 36 chars"))
        XCTAssertTrue(pending.contains("rescueGrantPermille = 1500 permille"))
        XCTAssertTrue(pending.contains("cost.step03LayFirstTrack = 24000 yuan"))
        XCTAssertFalse(pending.contains { $0.hasPrefix("screenWidthPt") })
        XCTAssertTrue(Registry.formulas.allSatisfy { $0.certainty == .exactMath })
    }

    // MARK: - Checker

    func testCheckerCatchesBrokenRows() {
        var steps = Registry.steps
        steps[0].budgetSec = 40
        XCTAssertTrue(Engine.problems(steps: steps).contains { $0.contains("over 300 s") })

        steps = Registry.steps
        steps[4].requiresAssets = [.station, .track]
        XCTAssertTrue(Engine.problems(steps: steps).contains { $0.hasPrefix("step05BuyFirstTrain: requires") })

        steps = Registry.steps
        steps[2].prerequisite = nil
        XCTAssertTrue(Engine.problems(steps: steps).contains { $0.contains("prerequisite") })

        var cards = Registry.cards
        cards[0].text = zh36
        XCTAssertTrue(Engine.problems(cards: cards).contains { $0.contains("over soft limit") })
        cards = Registry.cards
        cards.removeLast()
        XCTAssertTrue(Engine.problems(cards: cards).contains { $0.hasSuffix("missing") })

        var scenarios = Registry.scenarios
        scenarios[0].expected += "x"
        XCTAssertTrue(Engine.problems(scenarios: scenarios).contains { $0.hasPrefix("S01: got") })
        scenarios = Registry.scenarios
        scenarios[1].actions.append("fly")
        XCTAssertTrue(Engine.problems(scenarios: scenarios).contains { $0.contains("does not parse") })

        var cases = Registry.standardCases
        cases[2].expected = "grant:26000->36001"
        let found = Engine.problems(cases: cases)
        XCTAssertTrue(found.contains { $0.hasPrefix("C03: got") })
        XCTAssertTrue(found.contains("cases: digest changed"))
        XCTAssertTrue(Engine.problems(digest: 0).contains("cases: digest changed"))
    }
}
