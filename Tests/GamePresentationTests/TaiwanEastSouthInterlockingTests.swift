import Foundation
import XCTest
@testable import GamePresentation

/// Decision 1510: the east coast corridor's interlocking, siding, priority
/// and meet-shift rules (TaiwanEastSouthInterlockingSpec.swift and
/// TaiwanEastSouthInterlockingEngine.swift).
final class TaiwanEastSouthInterlockingTests: XCTestCase {
    private typealias Registry = TaiwanEastSouthInterlockingRegistry

    /// The sixteen outputs exactly as decision 1510's table and the audit
    /// tool (tools/taiwan-rail/east_south_interlocking_audit.py) hold them.
    private static let pythonOutputs: [String: String] = [
        "C01": "OK",
        "C02": "sidingLengthExceeded(東竹,EMU3000北上,need=250000,have=220000)",
        "C03": "OK",
        "C04": "singleTrackOpposingOverlap(知本-太麻里,區間車往枋寮,莒光往臺東,overlap=280)",
        "C05": "sameDirectionHeadwayViolation(光復-瑞穗,區間車南下,太魯閣南下,gap=-144)",
        "C06": "overtakeAt station=瑞穗 hold=396",
        "C07": "shiftMeetNorth meet=池上 score=2160 keep=2400 north=2160 south=5358",
        "C08": "keepOriginalMeet meet=關山 score=300 keep=300 north=1320 south=3258",
        "C09": "terminalThroatOccupiedByIdleTrain(臺東,idle=區間車終到臺東,blocked=自強往枋寮,clearTo=depotSection@臺東)",
        "C10": "OK",
        "C11": "stationCapacityExceeded(富里,at=46348,trains=3,tracks=2)",
        "C12": "blockedNoPassingSiding meet=none score=none keep=blocked north=blocked south=blocked",
        "C13": "keepOriginalMeet meet=關山 score=1320 keep=1320 north=1320 south=4278",
        "C14": "shiftMeetNorth meet=池上 score=1320 keep=1325 north=1320 south=4283",
        "C15": "OK",
        "C16": "OK",
    ]

    // MARK: - Topology

    func testCorridorTopologyIsComplete() {
        let nodes = Registry.nodes
        XCTAssertGreaterThanOrEqual(nodes.count, 14)
        XCTAssertEqual(nodes.map(\.index), Array(0..<nodes.count))
        XCTAssertEqual(Set(nodes.map(\.name)).count, nodes.count)
        let required = [
            "花蓮", "吉安", "壽豐", "鳳林", "光復", "瑞穗", "玉里", "東竹", "富里", "池上", "關山", "鹿野",
            "臺東", "康樂", "知本", "太麻里", "金崙", "大武", "古莊號誌", "中央號誌", "枋山", "枋寮",
        ]
        XCTAssertEqual(nodes.map(\.name).filter { required.contains($0) }, required)
        XCTAssertEqual(Registry.segments.count, nodes.count - 1)
        for (index, segment) in Registry.segments.enumerated() {
            XCTAssertEqual(segment.from, nodes[index].name)
            XCTAssertEqual(segment.to, nodes[index + 1].name)
            XCTAssertGreaterThan(segment.localRunSec, 0)
        }
        let doubles = Registry.segments.filter { $0.kind == .doubleTrack }.map { "\($0.from)-\($0.to)" }
        XCTAssertEqual(doubles, ["花蓮-吉安", "古莊號誌-中央號誌"])
        XCTAssertEqual(nodes.filter(\.isTerminalClearanceStation).map(\.name), ["花蓮", "玉里", "臺東", "枋寮"])
        for node in nodes {
            XCTAssertEqual(node.isTerminalClearanceStation, node.clearanceTarget != .none, node.name)
            if node.sidingTracks == 0 {
                XCTAssertEqual(node.sidingEffectiveLengthMM, 0, node.name)
            } else {
                XCTAssertTrue((200_000...360_000).contains(node.sidingEffectiveLengthMM), node.name)
            }
        }
        XCTAssertEqual(Registry.scenarios.count, 12)
        XCTAssertEqual(Registry.standardCases.map(\.id), (1...16).map { String(format: "C%02d", $0) })
    }

    func testConstantsCarryTheirSources() {
        XCTAssertEqual(Registry.headwayBufferSec, 180)
        XCTAssertEqual(Registry.opposingClearanceSec, 60)
        XCTAssertEqual(Registry.berthSafetyMarginMM, 10_000)
        XCTAssertEqual(Registry.minimumMeetTracks, 2)
        XCTAssertEqual(Registry.percentDenominator, 100)
        let exact = Registry.constants.filter { $0.source == .exactMath }.map(\.name)
        XCTAssertEqual(exact, ["minimumMeetTracks", "percentDenominator"])
        XCTAssertEqual(Registry.tiers.map(\.weight), [4, 3, 2, 1])
        XCTAssertEqual(Registry.tiers.map(\.tier), EastSouthTier.allCases)
        for consist in Registry.consists {
            XCTAssertEqual(consist.lengthMM, consist.cars * Registry.nominalCarLengthMM, consist.id)
        }
        XCTAssertEqual(Registry.consist(id: "emu3000x12")?.lengthMM, 240_000)
        XCTAssertEqual(Registry.consist(id: "temu2000x8")?.lengthMM, 160_000)
        XCTAssertEqual(Registry.consist(id: "localx5")?.lengthMM, 100_000)
    }

    func testRunPercentRoundsUp() {
        XCTAssertEqual(EastSouthInterlockingMath.runSec(localRunSec: 600, tier: .expressTilt), 480)
        XCTAssertEqual(EastSouthInterlockingMath.runSec(localRunSec: 601, tier: .expressTilt), 481)
        XCTAssertEqual(EastSouthInterlockingMath.runSec(localRunSec: 720, tier: .semiExpress), 648)
        XCTAssertEqual(EastSouthInterlockingMath.runSec(localRunSec: 721, tier: .local), 721)
    }

    // MARK: - Interlocking

    private func run(
        _ train: String, _ consist: String, _ stops: [(String, Int, Int)], siding: Set<String> = [],
        ended: Bool = false, cleared: Bool = false
    ) -> EastSouthRun {
        EastSouthRun(
            train: train, consist: consist,
            stops: stops.map {
                EastSouthStop(node: $0.0, arrSec: $0.1, depSec: $0.2, track: siding.contains($0.0) ? .siding : .main)
            },
            isServiceEnded: ended, clearedToStabling: cleared)
    }

    private func rendered(_ runs: [EastSouthRun], topology: EastSouthTopology = .registry) -> String {
        EastSouthInterlockingMath.render(EastSouthInterlockingValidator.validate(runs: runs, topology: topology))
    }

    func testSingleTrackOverlapIsBlockedWhereDoubleTrackIsNot() {
        let single = [
            run("A", "localx5", [("知本", 40_000, 40_000), ("太麻里", 40_720, 40_720)]),
            run("B", "chukuangx9", [("太麻里", 40_500, 40_500), ("知本", 41_148, 41_148)]),
        ]
        XCTAssertEqual(rendered(single), "singleTrackOpposingOverlap(知本-太麻里,A,B,overlap=280)")
        let hualien = [
            run("A", "localx5", [("花蓮", 40_000, 40_000), ("吉安", 40_720, 40_720)]),
            run("B", "chukuangx9", [("吉安", 40_500, 40_500), ("花蓮", 41_148, 41_148)]),
        ]
        XCTAssertEqual(rendered(hualien), "OK")
        let signalPosts = [
            run("A", "localx5", [("古莊號誌", 40_000, 40_000), ("中央號誌", 40_720, 40_720)]),
            run("B", "chukuangx9", [("中央號誌", 40_500, 40_500), ("古莊號誌", 41_148, 41_148)]),
        ]
        XCTAssertEqual(rendered(signalPosts), "OK")
    }

    func testOpposingClearanceIsHalfOpen() {
        func pair(_ entry: Int) -> [EastSouthRun] {
            [
                run("A", "localx5", [("知本", 40_000, 40_000), ("太麻里", 40_720, 40_720)]),
                run("B", "chukuangx9", [("太麻里", entry, entry), ("知本", entry + 648, entry + 648)]),
            ]
        }
        XCTAssertEqual(rendered(pair(40_779)), "singleTrackOpposingOverlap(知本-太麻里,A,B,overlap=1)")
        XCTAssertEqual(rendered(pair(40_780)), "OK")
    }

    func testSameDirectionHeadwayBoundary() {
        func pair(_ gap: Int) -> [EastSouthRun] {
            [
                run("L", "localx5", [("光復", 32_400, 32_400), ("瑞穗", 33_720, 33_720)]),
                run("F", "localx5", [("光復", 32_400 + gap, 32_400 + gap), ("瑞穗", 33_720 + gap, 33_720 + gap)]),
            ]
        }
        XCTAssertEqual(rendered(pair(179)), "sameDirectionHeadwayViolation(光復-瑞穗,L,F,gap=179)")
        XCTAssertEqual(rendered(pair(180)), "OK")
    }

    func testEMU3000SidingLengthBoundaryKeepsTheTenMetreMargin() {
        func topology(sidingMM: Int) -> EastSouthTopology {
            let nodes = Registry.nodes.map { node in
                node.name != "東竹" ? node : EastSouthNode(
                    index: node.index, name: node.name, line: node.line, isSignalPost: node.isSignalPost,
                    mainTracks: node.mainTracks, sidingTracks: node.sidingTracks, sidingEffectiveLengthMM: sidingMM,
                    isTerminalClearanceStation: node.isTerminalClearanceStation,
                    clearanceTarget: node.clearanceTarget, source: node.source)
            }
            return EastSouthTopology(nodes: nodes, segments: Registry.segments)
        }
        let runs = [run("E", "emu3000x12", [("富里", 30_600, 30_600), ("東竹", 31_032, 31_300)], siding: ["東竹"])]
        XCTAssertEqual(rendered(runs, topology: topology(sidingMM: 250_000)), "OK")
        XCTAssertEqual(
            rendered(runs, topology: topology(sidingMM: 249_999)),
            "sidingLengthExceeded(東竹,E,need=250000,have=249999)")
        XCTAssertEqual(
            rendered(runs), "sidingLengthExceeded(東竹,E,need=250000,have=220000)")
        let eightCar = [run("P", "temu2000x8", [("富里", 30_600, 30_600), ("東竹", 31_032, 31_300)], siding: ["東竹"])]
        XCTAssertEqual(rendered(eightCar), "OK")
    }

    func testIdleTrainMustClearTheTerminalThroat() {
        let idle = run("收班", "localx5", [("鹿野", 60_000, 60_000), ("臺東", 61_080, 61_380)], ended: true)
        let next = run("下一班", "emu3000x12", [("鹿野", 61_500, 61_500), ("臺東", 62_364, 62_424)])
        XCTAssertEqual(
            rendered([idle, next]),
            "terminalThroatOccupiedByIdleTrain(臺東,idle=收班,blocked=下一班,clearTo=depotSection@臺東)")
        let cleared = run("收班", "localx5", [("鹿野", 60_000, 60_000), ("臺東", 61_080, 61_380)], ended: true, cleared: true)
        XCTAssertEqual(rendered([cleared, next]), "OK")
        // At a two-track station the ended consist takes the only meet track.
        let stuck = run("收班", "localx5", [("玉里", 50_000, 50_000), ("東竹", 50_900, 50_900)], ended: true)
        let later = run("後車", "localx5", [("玉里", 52_000, 52_000), ("東竹", 52_900, 52_930), ("富里", 53_470, 53_470)])
        XCTAssertEqual(
            rendered([stuck, later]),
            "terminalThroatOccupiedByIdleTrain(東竹,idle=收班,blocked=後車,clearTo=depotSection@玉里)")
        // A train that left before the consist ended its service is not blocked.
        let earlier = run("先行", "localx5", [("玉里", 48_000, 48_000), ("東竹", 48_900, 48_930), ("富里", 49_470, 49_470)])
        XCTAssertEqual(rendered([stuck, earlier]), "OK")
    }

    func testStationCapacityCountsEveryStandingTrain() {
        let a = run("A", "localx5", [("池上", 40_000, 40_000), ("富里", 40_720, 41_500)], siding: ["富里"])
        let b = run("B", "localx5", [("池上", 40_400, 40_400), ("富里", 41_120, 41_400)])
        XCTAssertEqual(rendered([a, b]), "OK")
        let c = run("C", "localx5", [("東竹", 40_000, 40_000), ("富里", 40_540, 41_200)])
        XCTAssertEqual(
            rendered([a, b, c]).components(separatedBy: "; ").last,
            "stationCapacityExceeded(富里,at=41120,trains=3,tracks=2)")
    }

    func testMalformedRunsAreReportedAndSkipped() {
        XCTAssertEqual(rendered([run("X", "nope", [("花蓮", 0, 0), ("吉安", 300, 300)])]), "unknownConsist(X,nope)")
        XCTAssertEqual(rendered([run("X", "localx5", [("花蓮", 0, 0)])]), "tooFewStops(X)")
        XCTAssertEqual(rendered([run("X", "localx5", [("花蓮", 0, 0), ("台北", 300, 300)])]), "unknownNode(X,台北)")
        XCTAssertEqual(
            rendered([run("X", "localx5", [("花蓮", 0, 0), ("壽豐", 300, 300)])]), "nonAdjacentStops(X,花蓮-壽豐)")
        XCTAssertEqual(
            rendered([run("X", "localx5", [("花蓮", 500, 500), ("吉安", 300, 300)])]), "timeRunsBackwards(X,吉安)")
    }

    // MARK: - Priority and meet shift

    func testOvertakeAtRuisuiAndFollowWhenNotHigherPriority() throws {
        let scenario = try XCTUnwrap(Registry.overtakeScenarios.first)
        XCTAssertEqual(EastSouthPriorityJudge.judge(scenario).rendered, "overtakeAt station=瑞穗 hold=396")
        let sameClass = EastSouthOvertakeScenario(
            id: "T", title: "T", path: scenario.path, leader: scenario.leader,
            follower: EastSouthOvertakeTrain(train: "區間車", consist: "localx5", departureSec: 32_580))
        XCTAssertEqual(EastSouthPriorityJudge.judge(sameClass).rendered, "noConflict")
        let lowerFollower = EastSouthOvertakeScenario(
            id: "T", title: "T", path: scenario.path,
            leader: EastSouthOvertakeTrain(train: "莒光", consist: "chukuangx9", departureSec: 32_400),
            follower: EastSouthOvertakeTrain(train: "區間車", consist: "localx5", departureSec: 32_580))
        XCTAssertEqual(EastSouthPriorityJudge.judge(lowerFollower).rendered, "noConflict")
        let tooClose = EastSouthOvertakeScenario(
            id: "T", title: "T", path: scenario.path, leader: scenario.leader,
            follower: EastSouthOvertakeTrain(train: "太魯閣", consist: "temu1000x8", departureSec: 32_500))
        XCTAssertEqual(EastSouthPriorityJudge.judge(tooClose).rendered, "invalidStartHeadway")
        let blockedBySlow = EastSouthOvertakeScenario(
            id: "T", title: "T", path: scenario.path,
            leader: EastSouthOvertakeTrain(train: "太魯閣", consist: "temu1000x8", departureSec: 32_400),
            follower: EastSouthOvertakeTrain(train: "普悠瑪", consist: "temu2000x8", departureSec: 32_580))
        XCTAssertEqual(EastSouthPriorityJudge.judge(blockedBySlow).rendered, "noConflict")
        let slowLeader = EastSouthOvertakeScenario(
            id: "T", title: "T", path: ["光復", "瑞穗", "玉里"],
            leader: EastSouthOvertakeTrain(train: "區間車", consist: "localx5", departureSec: 32_400),
            follower: EastSouthOvertakeTrain(train: "莒光", consist: "chukuangx9", departureSec: 32_720))
        XCTAssertEqual(EastSouthPriorityJudge.judge(slowLeader).rendered, "overtakeAt station=瑞穗 hold=368")
        let equalWeight = EastSouthOvertakeScenario(
            id: "T", title: "T", path: ["光復", "瑞穗", "玉里"],
            leader: EastSouthOvertakeTrain(train: "莒光", consist: "chukuangx9", departureSec: 32_400),
            follower: EastSouthOvertakeTrain(train: "莒光二", consist: "chukuangx9", departureSec: 32_400 + 179))
        XCTAssertEqual(EastSouthPriorityJudge.judge(equalWeight).rendered, "invalidStartHeadway")
        let invalid = EastSouthOvertakeScenario(
            id: "T", title: "T", path: ["光復", "玉里"], leader: scenario.leader, follower: scenario.follower)
        XCTAssertEqual(EastSouthPriorityJudge.judge(invalid).rendered, "invalidPath")
    }

    func testMeetShiftThresholdIsExactly265Seconds() throws {
        let scenario = try XCTUnwrap(Registry.meetShiftScenarios.first { $0.id == "S07" })
        for delay in stride(from: 0, through: 900, by: 1) {
            let result = EastSouthMeetShiftEvaluator.evaluate(scenario, delaySec: delay)
            let expected: EastSouthMeetDecision = delay >= 265 ? .shiftMeetNorth : .keepOriginalMeet
            XCTAssertEqual(result.decision, expected, "delay \(delay)")
            XCTAssertEqual(result.keep.value, 5 * delay, "delay \(delay)")
        }
        XCTAssertEqual(EastSouthMeetShiftEvaluator.evaluate(scenario, delaySec: 480).meetStation, "池上")
        XCTAssertEqual(EastSouthMeetShiftEvaluator.evaluate(scenario, delaySec: 60).meetStation, "關山")
    }

    func testMeetShiftScoresAreMonotonicInDelayAndWeight() throws {
        let scenario = try XCTUnwrap(Registry.meetShiftScenarios.first { $0.id == "S07" })
        var previous: [Int?] = [nil, nil, nil]
        for delay in stride(from: 0, through: 1_800, by: 15) {
            let result = EastSouthMeetShiftEvaluator.evaluate(scenario, delaySec: delay)
            let scores = [result.keep.value, result.north.value, result.south.value]
            for (now, before) in zip(scores, previous) {
                if let now, let before { XCTAssertGreaterThanOrEqual(now, before, "delay \(delay)") }
            }
            previous = scores
        }
        let lighter = EastSouthMeetShiftScenario(
            id: "W", title: "W", originalMeet: "關山",
            towardFangliao: EastSouthMeetTrain(
                train: "莒光南下", consist: "chukuangx9", plannedArrivalSec: 36_000, plannedDepartureSec: 36_030),
            towardHualien: scenario.towardHualien, delayedTrain: .towardFangliao, delaySec: 480)
        let heavy = EastSouthMeetShiftEvaluator.evaluate(scenario, delaySec: 480)
        let light = EastSouthMeetShiftEvaluator.evaluate(lighter, delaySec: 480)
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(heavy.keep.value), try XCTUnwrap(light.keep.value))
    }

    func testMeetShiftSouthMirrorsNorth() {
        let mirrored = EastSouthMeetShiftScenario(
            id: "M", title: "M", originalMeet: "池上",
            towardFangliao: EastSouthMeetTrain(
                train: "區間車南下", consist: "localx5", plannedArrivalSec: 35_100, plannedDepartureSec: 36_060),
            towardHualien: EastSouthMeetTrain(
                train: "普悠瑪北上", consist: "temu2000x8", plannedArrivalSec: 36_000, plannedDepartureSec: 36_030),
            delayedTrain: .towardHualien, delaySec: 480)
        let result = EastSouthMeetShiftEvaluator.evaluate(mirrored)
        XCTAssertEqual(result.decision, .shiftMeetSouth)
        XCTAssertEqual(result.meetStation, "關山")
        XCTAssertEqual(result.bestScore, 2_160)
        XCTAssertEqual(result.keep.value, 2_400)
        XCTAssertEqual(EastSouthMeetShiftEvaluator.evaluate(mirrored, delaySec: 60).decision, .keepOriginalMeet)
    }

    func testMeetWithNoRoomIsBlocked() throws {
        let scenario = try XCTUnwrap(Registry.meetShiftScenarios.first { $0.id == "S12" })
        let result = EastSouthMeetShiftEvaluator.evaluate(scenario)
        XCTAssertEqual(result.decision, .blockedNoPassingSiding)
        XCTAssertNil(result.meetStation)
        let corridorEnd = EastSouthMeetShiftScenario(
            id: "E", title: "E", originalMeet: "花蓮", towardFangliao: scenario.towardFangliao,
            towardHualien: EastSouthMeetTrain(
                train: "區間車", consist: "localx5", plannedArrivalSec: 69_800, plannedDepartureSec: 70_090),
            delayedTrain: .towardFangliao, delaySec: 0)
        let end = EastSouthMeetShiftEvaluator.evaluate(corridorEnd)
        XCTAssertEqual(end.north, .absent)
        XCTAssertEqual(end.decision, .keepOriginalMeet)
    }

    // MARK: - Standard cases

    func testSixteenStandardCasesMatchTheRegistryAndThePythonAudit() {
        let results = EastSouthStandardCaseRunner.results()
        XCTAssertEqual(results.count, 16)
        for result in results {
            XCTAssertEqual(result.actual, result.expected, result.id)
            XCTAssertEqual(result.actual, Self.pythonOutputs[result.id], result.id)
        }
        XCTAssertEqual(Set(results.map(\.id)), Set(Self.pythonOutputs.keys))
    }

    func testEveryScenarioIsHeldOnceWithItsKind() {
        var held: [String: EastSouthScenarioKind] = [:]
        for scenario in Registry.timetableScenarios { held[scenario.id] = .timetable }
        for scenario in Registry.meetShiftScenarios { held[scenario.id] = .meetShift }
        for scenario in Registry.overtakeScenarios { held[scenario.id] = .overtake }
        XCTAssertEqual(held.count, 12)
        for entry in Registry.scenarios {
            XCTAssertEqual(held[entry.id], entry.kind, entry.id)
        }
        for standard in Registry.standardCases {
            XCTAssertNotNil(held[standard.scenario], standard.id)
        }
    }

    func testRegistryRoundTripsThroughCodable() throws {
        let topology = EastSouthTopology.registry
        let decoded = try JSONDecoder().decode(EastSouthTopology.self, from: JSONEncoder().encode(topology))
        XCTAssertEqual(decoded, topology)
        let cases = try JSONDecoder().decode(
            [EastSouthStandardCase].self, from: JSONEncoder().encode(Registry.standardCases))
        XCTAssertEqual(cases, Registry.standardCases)
        let result = EastSouthMeetShiftEvaluator.evaluate(Registry.meetShiftScenarios[0])
        XCTAssertEqual(
            try JSONDecoder().decode(EastSouthMeetShiftResult.self, from: JSONEncoder().encode(result)), result)
    }
}
