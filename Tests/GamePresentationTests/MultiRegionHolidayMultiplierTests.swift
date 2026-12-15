import Foundation
import XCTest
@testable import GamePresentation

/// Decision 1527: holiday multipliers, relief trains and their caps, dwell
/// bloat and the close of the service day in four regions
/// (MultiRegionHolidayMultiplierSpec.swift and
/// MultiRegionHolidayMultiplierEngine.swift).
final class MultiRegionHolidayMultiplierTests: XCTestCase {
    private typealias Registry = MultiRegionHolidayMultiplierRegistry
    private typealias Engine = MultiRegionHolidayMultiplierEngine

    /// The sixteen outputs exactly as decision 1527's table and the audit
    /// tool (tools/holiday-calendar/multi_region_holiday_multiplier_audit.py)
    /// print them.
    private static let pythonOutputs: [String: String] = [
        "C01": "weekdayNormal/commuterLocal ridership=1000 planned=12 requested=0 granted=0 bottleneck=demandMet headwayCap=8@180s turnback=2 spare=2+0 borrowed=0 unmet=0 load=900 dwell=+0s buffer=0min close=regularClose@24:00 window=330",
        "C02": "weekendRegular/commuterLocal ridership=700 planned=7 requested=0 granted=0 bottleneck=demandMet headwayCap=17@150s turnback=2 spare=2+0 borrowed=0 unmet=0 load=950 dwell=+0s buffer=0min close=regularClose@24:30 window=270",
        "C03": "twLunarNewYear/conventionalLimitedExpress ridership=1650 planned=5 requested=4 granted=2 bottleneck=blockHeadway headwayCap=2@3000s turnback=4 spare=6+0 borrowed=0 unmet=2 load=1120 dwell=+22s buffer=3min close=lateClose@23:33(+33) window=327",
        "C04": "twLunarNewYear/conventionalLimitedExpress ridership=1650 planned=5 requested=4 granted=1 bottleneck=spareConsists headwayCap=2@3000s turnback=4 spare=1+0 borrowed=0 unmet=3 load=1307 dwell=+34s buffer=5min close=lateClose@23:35(+35) window=325",
        "C05": "twThreeDayHoliday/highSpeedRail ridership=1400 planned=8 requested=4 granted=3 bottleneck=spareConsists headwayCap=7@240s turnback=6 spare=3+0 borrowed=0 unmet=1 load=917 dwell=+0s buffer=0min close=regularClose@24:00 window=360",
        "C06": "twLunarNewYear/highSpeedRail ridership=1650 planned=8 requested=6 granted=6 bottleneck=demandMet headwayCap=7@240s turnback=6 spare=8+0 borrowed=0 unmet=0 load=849 dwell=+0s buffer=0min close=lateClose@24:30(+30) window=330",
        "C07": "twLunarNewYear/commuterLocal ridership=820 planned=10 requested=0 granted=0 bottleneck=demandMet headwayCap=10@180s turnback=2 spare=2+0 borrowed=0 unmet=0 load=886 dwell=+0s buffer=0min close=lateClose@24:30(+30) window=300",
        "C08": "hkTyphoonSignal8/openAirLightRail suspended ridership=0 planned=0 granted=0 close=suspended",
        "C09": "hkTyphoonSignal8/ferry suspended ridership=0 planned=0 granted=0 close=suspended",
        "C10": "hkTyphoonSignal8/urbanMetro ridership=450 planned=12 requested=0 granted=0 bottleneck=demandMet headwayCap=18@120s turnback=8 spare=4+0 borrowed=0 unmet=0 load=600 dwell=+0s buffer=0min close=regularClose@25:00 window=300",
        "C11": "hkLunarNewYearOvernight/urbanMetro ridership=1450 planned=24 requested=9 granted=4 bottleneck=spareConsists headwayCap=6@120s turnback=8 spare=4+0 borrowed=0 unmet=5 load=1057 dwell=+18s buffer=3min close=overnightLoop@30:00 window=0",
        "C12": "tokyoMajorEventSurge/urbanMetro ridership=2200 planned=12 requested=15 granted=3 bottleneck=turnbackSlots headwayCap=8@180s turnback=3 spare=10+0 borrowed=0 unmet=12 load=1584 dwell=+51s buffer=4min close=lateCloseCapped@25:00(+30/49) window=240",
        "C13": "tokyoObonGoldenWeek/highSpeedRail ridership=1550 planned=15 requested=9 granted=2 bottleneck=blockHeadway headwayCap=2@210s turnback=4 spare=6+0 borrowed=0 unmet=7 load=1231 dwell=+29s buffer=3min close=lateClose@24:03(+3) window=357",
        "C14": "kansaiShogatsuFestival/commuterLocal ridership=1150 planned=14 requested=3 granted=3 bottleneck=demandMet headwayCap=10@150s turnback=4 spare=1+2 borrowed=2 unmet=0 load=900 dwell=+0s buffer=0min close=overnightLoop@29:00 window=0",
        "C15": "kansaiShogatsuFestival/urbanMetro ridership=1200 planned=16 requested=4 granted=2 bottleneck=spareConsists headwayCap=8@150s turnback=4 spare=1+1 borrowed=1 unmet=2 load=1014 dwell=+15s buffer=2min close=overnightLoop@29:00 window=0",
        "C16": "twLunarNewYear/conventionalLimitedExpress ridership=1650 planned=5 requested=4 granted=2 bottleneck=blockHeadway headwayCap=2@3000s turnback=4 spare=2+0 borrowed=0 unmet=2 load=1120 dwell=+22s buffer=3min close=lateClose@23:33(+33) window=327",
    ]

    private func input(
        region: MultiRegionHolidayRegion = .taiwan,
        mode: MultiRegionHolidayMode = .twLunarNewYear,
        serviceClass: MultiRegionHolidayServiceClass = .conventionalLimitedExpress,
        trackKind: MultiRegionHolidayTrackKind = .singleTrack,
        signalledHeadwaySec: Int = 0,
        sections: [Int] = Registry.eastCorridorSingleSectionsSec,
        windowSec: Int = 21_600,
        baseTrains: Int = 5,
        baseLoadPermille: Int = 950,
        spare: Int = 6,
        loan: Int = 0,
        turnback: Int = 4,
        affectedStops: Int = 8,
        lastTrainMinute: Int = 1_380,
        firstTrainMinute: Int = 300
    ) -> MultiRegionHolidayCaseInput {
        MultiRegionHolidayCaseInput(
            region: region, mode: mode, serviceClass: serviceClass, trackKind: trackKind,
            signalledHeadwaySec: signalledHeadwaySec, singleTrackSectionRunSec: sections, windowSec: windowSec,
            baseTrains: baseTrains, baseLoadPermille: baseLoadPermille, spareConsistsAvailable: spare,
            neighborLoanConsists: loan, terminalTurnbackSlots: turnback, affectedStops: affectedStops,
            lastTrainMinute: lastTrainMinute, firstTrainMinute: firstTrainMinute
        )
    }

    private func doubleTrack(_ base: MultiRegionHolidayCaseInput, headway: Int, window: Int = 3_600) -> MultiRegionHolidayCaseInput {
        MultiRegionHolidayCaseInput(
            region: base.region, mode: base.mode, serviceClass: base.serviceClass, trackKind: .doubleTrack,
            signalledHeadwaySec: headway, singleTrackSectionRunSec: [], windowSec: window,
            baseTrains: base.baseTrains, baseLoadPermille: base.baseLoadPermille,
            spareConsistsAvailable: base.spareConsistsAvailable, neighborLoanConsists: base.neighborLoanConsists,
            terminalTurnbackSlots: base.terminalTurnbackSlots, affectedStops: base.affectedStops,
            lastTrainMinute: base.lastTrainMinute, firstTrainMinute: base.firstTrainMinute
        )
    }

    // MARK: - 1. Regions, modes and the matrix

    func testFourRegionsAndEveryModeAreCovered() {
        XCTAssertEqual(Registry.modes.map(\.mode), MultiRegionHolidayMode.allCases)
        XCTAssertGreaterThanOrEqual(Registry.modes.filter { $0.region != nil }.count, 7)
        for region in MultiRegionHolidayRegion.allCases {
            XCTAssertTrue(Registry.modes.contains { $0.region == region }, region.rawValue)
            XCTAssertTrue(Engine.modeApplies(.weekdayNormal, in: region))
            XCTAssertTrue(Engine.modeApplies(.weekendRegular, in: region))
            XCTAssertTrue(Registry.scenarios.contains { $0.region == region }, region.rawValue)
        }
        XCTAssertTrue(Engine.modeApplies(.hkTyphoonSignal8, in: .hongKong))
        XCTAssertFalse(Engine.modeApplies(.hkTyphoonSignal8, in: .taiwan))
        XCTAssertFalse(Engine.modeApplies(.kansaiShogatsuFestival, in: .tokyo))
        XCTAssertEqual(Registry.scenarios.count, 12)
        XCTAssertEqual(Registry.standardCases.map(\.id), (1...16).map { $0 < 10 ? "C0\($0)" : "C\($0)" })
        XCTAssertEqual(Set(Registry.standardCases.map(\.input.mode)), Set(MultiRegionHolidayMode.allCases))
        XCTAssertEqual(Set(Registry.standardCases.map(\.input.region)), Set(MultiRegionHolidayRegion.allCases))
        XCTAssertEqual(Set(Registry.standardCases.map(\.scenario)), Set(Registry.scenarios.map(\.id)))
    }

    func testMatrixIsCompleteAndPinned() {
        XCTAssertEqual(Registry.cells.count, MultiRegionHolidayMode.allCases.count * MultiRegionHolidayServiceClass.allCases.count)
        for mode in MultiRegionHolidayMode.allCases {
            for serviceClass in MultiRegionHolidayServiceClass.allCases {
                guard let cell = Registry.cell(mode, serviceClass) else {
                    XCTFail("\(mode)/\(serviceClass) missing")
                    continue
                }
                XCTAssertEqual(cell.ridershipPermille == 0, cell.serviceFloorPermille == 0, "\(mode)/\(serviceClass)")
                XCTAssertLessThanOrEqual(cell.serviceFloorPermille, 1_000)
                if mode == .weekdayNormal {
                    XCTAssertEqual(cell.ridershipPermille, 1_000)
                    XCTAssertEqual(cell.source, .exactMath)
                } else {
                    XCTAssertEqual(cell.source, .gameDefault)
                }
            }
        }
        XCTAssertEqual(Registry.cell(.twLunarNewYear, .highSpeedRail)?.ridershipPermille, 1_650)
        XCTAssertEqual(Registry.cell(.twLunarNewYear, .conventionalLimitedExpress)?.ridershipPermille, 1_650)
        XCTAssertEqual(Registry.cell(.twLunarNewYear, .commuterLocal)?.ridershipPermille, 820)
        XCTAssertEqual(Registry.cell(.tokyoMajorEventSurge, .urbanMetro)?.ridershipPermille, 2_200)
        XCTAssertEqual(Registry.cell(.hkTyphoonSignal8, .openAirLightRail)?.ridershipPermille, 0)
        XCTAssertEqual(Registry.cell(.hkTyphoonSignal8, .ferry)?.ridershipPermille, 0)
        let suspended = Registry.cells.filter { $0.ridershipPermille == 0 }.map { "\($0.mode)/\($0.serviceClass)" }
        XCTAssertEqual(suspended, ["hkTyphoonSignal8/openAirLightRail", "hkTyphoonSignal8/ferry"])
        XCTAssertEqual(
            Registry.modes.filter { $0.overnightPolicy == .overnightLoop }.map(\.mode),
            [.hkLunarNewYearOvernight, .kansaiShogatsuFestival]
        )
    }

    func testConstantsCarryTheirSources() {
        XCTAssertEqual(Registry.constant("doubleTrackMinHeadwaySec"), 120)
        XCTAssertEqual(Registry.constant("singleTrackMinHeadwaySec"), 600)
        XCTAssertEqual(Registry.constant("permilleDenominator"), 1_000)
        let exact = Registry.constants.filter { $0.source == .exactMath }.map(\.name)
        XCTAssertEqual(exact, [
            "permilleDenominator", "doubleTrackMinHeadwaySec", "singleTrackMinHeadwaySec",
            "dwellBloatStartPermille", "secondsPerMinute", "minutesPerDay",
        ])
        XCTAssertEqual(Engine.formulaVersion, Registry.formulaVersion)
    }

    func testLunarNewYearSplitsLongDistanceFromCommuting() throws {
        let trunk = try XCTUnwrap(Registry.cell(.twLunarNewYear, .conventionalLimitedExpress))
        let plan = Engine.servicePlan(baseTrains: 10, cell: trunk, quotaPermille: 1_000)
        XCTAssertEqual(plan.demandTrains, 17)
        XCTAssertEqual(plan.plannedTrains, 10)
        XCTAssertEqual(plan.requestedReliefTrains, 7)
        let commuter = try XCTUnwrap(Registry.cell(.twLunarNewYear, .commuterLocal))
        let reduced = Engine.servicePlan(baseTrains: 50, cell: commuter, quotaPermille: 1_000)
        XCTAssertEqual(reduced.demandTrains, 41)
        XCTAssertEqual(reduced.plannedTrains, 41)
        XCTAssertEqual(reduced.requestedReliefTrains, 0)
        let quota = Engine.servicePlan(baseTrains: 10, cell: trunk, quotaPermille: 500)
        XCTAssertEqual(quota.requestedReliefTrains, 4)
    }

    // MARK: - 2. Relief trains and the caps

    func testEffectiveHeadwayHardLimits() {
        XCTAssertEqual(Engine.effectiveHeadwaySec(input()), 3_000)
        XCTAssertEqual(Engine.effectiveHeadwaySec(input(sections: [100, 120])), 600)
        XCTAssertEqual(Engine.effectiveHeadwaySec(input(sections: [239])), 600)
        XCTAssertEqual(Engine.effectiveHeadwaySec(input(sections: [241])), 602)
        XCTAssertEqual(Engine.effectiveHeadwaySec(doubleTrack(input(), headway: 90)), 120)
        XCTAssertEqual(Engine.effectiveHeadwaySec(doubleTrack(input(), headway: 121)), 121)
    }

    func testSpareShortageVersusSingleTrackBottleneckBoundary() {
        let short = Engine.reliefDecision(input(spare: 1), plannedTrains: 5, requested: 4)
        XCTAssertEqual(short.headwayCap, 2)
        XCTAssertEqual(short.granted, 1)
        XCTAssertEqual(short.bottleneck, .spareConsists)
        let tie = Engine.reliefDecision(input(spare: 2), plannedTrains: 5, requested: 4)
        XCTAssertEqual(tie.granted, 2)
        XCTAssertEqual(tie.bottleneck, .blockHeadway)
        let plenty = Engine.reliefDecision(input(spare: 6), plannedTrains: 5, requested: 4)
        XCTAssertEqual(plenty.granted, 2)
        XCTAssertEqual(plenty.bottleneck, .blockHeadway)
        XCTAssertEqual(plenty.unmet, 2)
        let met = Engine.reliefDecision(input(spare: 6), plannedTrains: 5, requested: 2)
        XCTAssertEqual(met.bottleneck, .demandMet)
        let turnback = Engine.reliefDecision(input(spare: 6, turnback: 1), plannedTrains: 5, requested: 4)
        XCTAssertEqual(turnback.bottleneck, .turnbackSlots)
        let borrowed = Engine.reliefDecision(input(spare: 0, loan: 3), plannedTrains: 5, requested: 2)
        XCTAssertEqual(borrowed.granted, 2)
        XCTAssertEqual(borrowed.borrowed, 2)
        XCTAssertEqual(borrowed.bottleneck, .demandMet)
    }

    func testReliefNeverOverfillsTheBlockSections() {
        for sections in [[300], [1_440], Registry.eastCorridorSingleSectionsSec, [2_000, 500]] {
            for planned in 0...8 {
                for requested in 0...12 {
                    for spare in [0, 1, 3, 20] {
                        let probe = input(sections: sections, spare: spare, turnback: 20)
                        let decision = Engine.reliefDecision(probe, plannedTrains: planned, requested: requested)
                        let paths = probe.windowSec / Engine.effectiveHeadwaySec(probe)
                        XCTAssertLessThanOrEqual(planned + decision.granted, max(planned, paths))
                        XCTAssertLessThanOrEqual(decision.granted, requested)
                        XCTAssertLessThanOrEqual(decision.granted, spare)
                        XCTAssertEqual(decision.granted + decision.unmet, requested)
                    }
                }
            }
        }
    }

    func testTyphoonOpenAirServicesAreSuspendedWhateverTheInput() {
        for serviceClass in [MultiRegionHolidayServiceClass.openAirLightRail, .ferry] {
            for spare in [0, 5, 100] {
                for load in [0, 1_000, 5_000] {
                    let probe = doubleTrack(
                        input(region: .hongKong, mode: .hkTyphoonSignal8, serviceClass: serviceClass,
                              baseTrains: 30, baseLoadPermille: load, spare: spare, loan: spare, turnback: spare),
                        headway: 120
                    )
                    XCTAssertEqual(
                        Engine.evaluate(probe),
                        "hkTyphoonSignal8/\(serviceClass.rawValue) suspended ridership=0 planned=0 granted=0 close=suspended"
                    )
                }
            }
        }
        XCTAssertEqual(Registry.modeRule(.hkTyphoonSignal8)?.reliefQuotaPermille, 0)
    }

    func testTyphoonMetroKeepsItsFloor() throws {
        let cell = try XCTUnwrap(Registry.cell(.hkTyphoonSignal8, .urbanMetro))
        XCTAssertGreaterThan(cell.serviceFloorPermille, cell.ridershipPermille)
        for base in 1...40 {
            let plan = Engine.servicePlan(baseTrains: base, cell: cell, quotaPermille: 0)
            XCTAssertEqual(plan.plannedTrains, (base * 600 + 999) / 1_000)
            XCTAssertGreaterThan(plan.plannedTrains, 0)
            XCTAssertEqual(plan.requestedReliefTrains, 0)
        }
    }

    // MARK: - 3. Dwell bloat and recovery

    func testExtraDwellIsMonotoneAndBounded() {
        var previous = 0
        for load in 0...3_000 {
            let dwell = Engine.extraDwellSeconds(loadPermille: load)
            XCTAssertGreaterThanOrEqual(dwell, previous, "load \(load)")
            if load <= 1_000 {
                XCTAssertEqual(dwell, 0)
            } else {
                XCTAssertTrue((15...90).contains(dwell), "load \(load)")
            }
            previous = dwell
        }
        XCTAssertEqual(Engine.extraDwellSeconds(loadPermille: 1_001), 15)
        XCTAssertEqual(Engine.extraDwellSeconds(loadPermille: 1_584), 51)
        XCTAssertEqual(Engine.extraDwellSeconds(loadPermille: 2_199), 89)
        XCTAssertEqual(Engine.extraDwellSeconds(loadPermille: 2_200), 90)
        XCTAssertEqual(Engine.extraDwellSeconds(loadPermille: 9_000), 90)
    }

    func testRecoveryBufferGrowsWithDwellAndStops() {
        XCTAssertEqual(Engine.recoveryBufferMinutes(extraDwellSec: 0, affectedStops: 20, serviceClass: .highSpeedRail), 0)
        XCTAssertEqual(Engine.recoveryBufferMinutes(extraDwellSec: 51, affectedStops: 6, serviceClass: .urbanMetro), 4)
        XCTAssertEqual(Engine.recoveryBufferMinutes(extraDwellSec: 29, affectedStops: 4, serviceClass: .highSpeedRail), 3)
        for serviceClass in MultiRegionHolidayServiceClass.allCases {
            var previous = 0
            for dwell in stride(from: 0, through: 90, by: 5) {
                let buffer = Engine.recoveryBufferMinutes(extraDwellSec: dwell, affectedStops: 10, serviceClass: serviceClass)
                XCTAssertGreaterThanOrEqual(buffer, previous)
                previous = buffer
            }
        }
    }

    func testLoadFallsAsReliefTrainsRun() {
        var previous = Int.max
        for running in 12...27 {
            let load = Engine.loadPermille(baseTrains: 12, baseLoadPermille: 900, ridershipPermille: 2_200, trainsRunning: running)
            XCTAssertLessThanOrEqual(load, previous)
            previous = load
        }
        XCTAssertEqual(Engine.loadPermille(baseTrains: 12, baseLoadPermille: 900, ridershipPermille: 2_200, trainsRunning: 0), 0)
    }

    // MARK: - 4. Close of the service day

    func testOvernightLoopSwitchesOnForNewYearsEveOnly() throws {
        let metro = doubleTrack(
            input(region: .hongKong, mode: .hkLunarNewYearOvernight, serviceClass: .urbanMetro, baseTrains: 24,
                  spare: 4, turnback: 8, lastTrainMinute: 1_500, firstTrainMinute: 360),
            headway: 120
        )
        let overnight = Engine.closeVerdict(metro, rule: try XCTUnwrap(Registry.modeRule(.hkLunarNewYearOvernight)), bufferMinutes: 3)
        XCTAssertEqual(overnight.text, "overnightLoop@30:00")
        XCTAssertEqual(overnight.maintenanceWindowMinutes, 0)
        let ordinary = Engine.closeVerdict(metro, rule: try XCTUnwrap(Registry.modeRule(.weekdayNormal)), bufferMinutes: 0)
        XCTAssertEqual(ordinary.text, "regularClose@25:00")
        XCTAssertEqual(ordinary.maintenanceWindowMinutes, 300)
        let shogatsu = try XCTUnwrap(Registry.modeRule(.kansaiShogatsuFestival))
        XCTAssertEqual(Engine.closeVerdict(metro, rule: shogatsu, bufferMinutes: 0).text, "overnightLoop@30:00")
    }

    func testLateCloseNeverEatsTheMaintenanceWindow() throws {
        let rule = try XCTUnwrap(Registry.modeRule(.tokyoMajorEventSurge))
        let line = doubleTrack(input(region: .tokyo, mode: .tokyoMajorEventSurge, serviceClass: .urbanMetro,
                                     lastTrainMinute: 1_470, firstTrainMinute: 300), headway: 180)
        for buffer in 0...200 {
            let verdict = Engine.closeVerdict(line, rule: rule, bufferMinutes: buffer)
            XCTAssertGreaterThanOrEqual(verdict.maintenanceWindowMinutes, 240)
            XCTAssertGreaterThanOrEqual(verdict.closeMinute, 1_470)
        }
        XCTAssertEqual(Engine.closeVerdict(line, rule: rule, bufferMinutes: 0).text, "lateCloseCapped@25:00(+30/45)")
        XCTAssertEqual(Engine.closeVerdict(line, rule: rule, bufferMinutes: 4).text, "lateCloseCapped@25:00(+30/49)")
        XCTAssertEqual(Engine.clock(1_413), "23:33")
        XCTAssertEqual(Engine.clock(65), "01:05")
    }

    // MARK: - Guards

    func testRegionMismatchAndInvalidInput() {
        XCTAssertEqual(
            Engine.evaluate(input(region: .taiwan, mode: .tokyoMajorEventSurge)),
            "regionMismatch(tokyoMajorEventSurge@taiwan)"
        )
        XCTAssertEqual(Engine.evaluate(input(baseTrains: 0)), "invalidInput(baseTrains)")
        XCTAssertEqual(Engine.evaluate(input(sections: [])), "invalidInput(trackKind)")
        XCTAssertEqual(Engine.evaluate(input(spare: -1)), "invalidInput(spareConsists)")
        XCTAssertEqual(Engine.evaluate(input(firstTrainMinute: 1_440)), "invalidInput(firstTrainMinute)")
    }

    // MARK: - Standard cases

    func testStandardCasesMatchPythonVerbatim() {
        XCTAssertEqual(Self.pythonOutputs.count, 16)
        for standard in Registry.standardCases {
            XCTAssertEqual(Engine.evaluate(standard.input), standard.expected, standard.id)
            XCTAssertEqual(Self.pythonOutputs[standard.id], standard.expected, standard.id)
        }
        XCTAssertEqual(Engine.selfCheck(), [])
        for standard in Registry.standardCases where standard.input.trackKind == .singleTrack {
            XCTAssertEqual(standard.input.singleTrackSectionRunSec, Registry.eastCorridorSingleSectionsSec, standard.id)
        }
        for scenario in Registry.scenarios {
            for standard in Registry.standardCases where standard.scenario == scenario.id {
                if let mode = scenario.mode {
                    XCTAssertEqual(standard.input.mode, mode, standard.id)
                    XCTAssertEqual(standard.input.region, scenario.region, standard.id)
                } else {
                    XCTAssertNil(Registry.modeRule(standard.input.mode)?.region, standard.id)
                }
            }
        }
    }

    func testEvaluationIsDeterministicAndCodable() throws {
        for standard in Registry.standardCases {
            XCTAssertEqual(Engine.evaluate(standard.input), Engine.evaluate(standard.input))
        }
        let encoded = try JSONEncoder().encode(Registry.standardCases)
        let decoded = try JSONDecoder().decode([MultiRegionHolidayStandardCase].self, from: encoded)
        XCTAssertEqual(decoded, Registry.standardCases)
        let cells = try JSONDecoder().decode([MultiRegionHolidayCell].self, from: JSONEncoder().encode(Registry.cells))
        XCTAssertEqual(cells, Registry.cells)
        let modes = try JSONDecoder().decode([MultiRegionHolidayModeRule].self, from: JSONEncoder().encode(Registry.modes))
        XCTAssertEqual(modes, Registry.modes)
    }
}
