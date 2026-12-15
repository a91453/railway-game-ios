import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1562: ``FreightTonnageRegistry`` and ``RailFreightShuntingEngine``:
/// the registry and its tables, the 12 situations and 16 reference cases
/// line for line against the decision's text and the Python audit, the
/// exact total-mass and gravity arithmetic, the equivalent grade falling as
/// curves open out, the helper adding exactly its own rating, the rain and
/// snow adhesion boundaries, the siding length, buffer, axle, speed and
/// crossing gates, and the refused inputs.
final class RailFreightTonnageShuntingTests: XCTestCase {
    private typealias Registry = FreightTonnageRegistry
    private typealias Engine = RailFreightShuntingEngine

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let decisionPath = "docs/decisions/1562.md"
    private static let auditPath = "tools/freight-study/rail_freight_tonnage_shunting_audit.py"
    private static let sourcePaths = [
        "Sources/GamePresentation/RailFreightTonnageShuntingSpec.swift",
        "Sources/GamePresentation/RailFreightTonnageShuntingEngine.swift",
    ]

    // MARK: - Helpers

    private func request(
        corridor: String = "twNorthLinkHeping", lead: String = "traR200", wagon: String = "twCementHopper",
        count: Int = 30, payload: Int = 40, weather: FreightTonnageWeather = .dry, siding: String = "twHepingCementSilo",
        push: Int = 20, entry: Int = 12
    ) -> FreightTonnageRequest {
        FreightTonnageRequest(
            corridorId: corridor, leadLocomotiveId: lead, wagonId: wagon, wagonCount: count, payloadTonsPerWagon: payload,
            weather: weather, sidingId: siding, pushSpeedKmh: push, yardEntrySpeedKmh: entry
        )
    }

    private func corridor(_ id: String) throws -> FreightTonnageCorridor {
        try XCTUnwrap(Registry.corridors.first { item in item.id == id })
    }

    private func locomotive(_ id: String) throws -> FreightTonnageLocomotive {
        try XCTUnwrap(Registry.locomotives.first { item in item.id == id })
    }

    private func catalog(
        locomotives: [FreightTonnageLocomotive] = Registry.locomotives, wagons: [FreightTonnageWagon] = Registry.wagons,
        corridors: [FreightTonnageCorridor] = Registry.corridors, sidings: [RailFreightShuntingSiding] = Registry.sidings
    ) -> FreightTonnageCatalog {
        FreightTonnageCatalog(locomotives: locomotives, wagons: wagons, corridors: corridors, sidings: sidings)
    }

    private func assertRefused(
        _ request: FreightTonnageRequest, catalog: FreightTonnageCatalog = .standard, _ expected: RailFreightShuntingError,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertThrowsError(try Engine.evaluate(request, catalog: catalog), file: file, line: line) { error in
            XCTAssertEqual(error as? RailFreightShuntingError, expected, file: file, line: line)
        }
    }

    // MARK: - The registry

    func testConstantsMatchStaticLetsAndSources() {
        let byId = Dictionary(uniqueKeysWithValues: Registry.constants.map { item in (item.id, item) })
        XCTAssertEqual(byId.count, Registry.constants.count)
        let pinned: [(String, Int, FreightTonnageSourceLevel)] = [
            ("gravityMicroNewtonPerTonnePerPermille", Registry.gravityMicroNewtonPerTonnePerPermille, .exactMath),
            ("microNewtonPerKiloNewton", Registry.microNewtonPerKiloNewton, .exactMath),
            ("microNewtonPerMilliNewton", Registry.microNewtonPerMilliNewton, .exactMath),
            ("kilogramsPerTonne", Registry.kilogramsPerTonne, .exactMath),
            ("permilleWhole", Registry.permilleWhole, .exactMath),
            ("metresPerKilometre", Registry.metresPerKilometre, .exactMath),
            ("secondsPerHour", Registry.secondsPerHour, .exactMath),
            ("adhesionDryPermille", Registry.adhesionDryPermille, .exactMath),
            ("davisAMilliNewtonPerTonne", Registry.davisAMilliNewtonPerTonne, .gameDefault),
            ("davisBMilliNewtonPerTonnePerKmh", Registry.davisBMilliNewtonPerTonnePerKmh, .gameDefault),
            ("davisCMilliNewtonPerTonnePerKmhSquared", Registry.davisCMilliNewtonPerTonnePerKmhSquared, .gameDefault),
            ("curveFactorNarrow762", Registry.curveFactorNarrow762, .gameDefault),
            ("curveFactorCape1067", Registry.curveFactorCape1067, .gameDefault),
            ("curveFactorStandard1435", Registry.curveFactorStandard1435, .gameDefault),
            ("curveFactorBroad1524", Registry.curveFactorBroad1524, .gameDefault),
            ("adhesionTyphoonRainPermille", Registry.adhesionTyphoonRainPermille, .gameDefault),
            ("adhesionArcticSnowIcePermille", Registry.adhesionArcticSnowIcePermille, .gameDefault),
            ("maxPushShuntSpeedKmh", Registry.maxPushShuntSpeedKmh, .gameDefault),
            ("maxYardEntrySpeedKmh", Registry.maxYardEntrySpeedKmh, .gameDefault),
            ("crossingOccupancyLimitSeconds", Registry.crossingOccupancyLimitSeconds, .gameDefault),
            ("bufferMarginHazardousM", Registry.bufferMarginHazardousM, .gameDefault),
            ("bufferMarginBulkM", Registry.bufferMarginBulkM, .gameDefault),
            ("bufferMarginContainerM", Registry.bufferMarginContainerM, .gameDefault),
            ("helperAttachSeconds", Registry.helperAttachSeconds, .gameDefault),
            ("helperDetachSeconds", Registry.helperDetachSeconds, .gameDefault),
            ("splitPartExtraSeconds", Registry.splitPartExtraSeconds, .gameDefault),
            ("sidingSpotSeconds", Registry.sidingSpotSeconds, .gameDefault),
            ("crossingCutExtraSeconds", Registry.crossingCutExtraSeconds, .gameDefault),
            ("gradeCeilingPermille", Registry.gradeCeilingPermille, .gameDefault),
            ("curveRadiusFloorM", Registry.curveRadiusFloorM, .gameDefault),
            ("tractiveEffortCeilingKN", Registry.tractiveEffortCeilingKN, .gameDefault),
            ("wagonCountCeiling", Registry.wagonCountCeiling, .gameDefault),
            ("speedCeilingKmh", Registry.speedCeilingKmh, .gameDefault),
        ]
        XCTAssertEqual(pinned.count, Registry.constants.count)
        for (id, value, source) in pinned {
            XCTAssertEqual(byId[id]?.value, value, id)
            XCTAssertEqual(byId[id]?.source, source, id)
        }
        XCTAssertEqual(Registry.maxPushShuntSpeedKmh, 25)
        XCTAssertEqual(Registry.maxYardEntrySpeedKmh, 15)
        XCTAssertEqual(Registry.adhesionTyphoonRainPermille, 850)
    }

    func testTablesAreConsistent() {
        for table in [Registry.locomotives.map(\.id), Registry.wagons.map(\.id), Registry.corridors.map(\.id), Registry.sidings.map(\.id)] {
            XCTAssertEqual(Set(table).count, table.count)
        }
        XCTAssertEqual(Registry.locomotives.count, 10)
        XCTAssertEqual(Registry.wagons.count, 6)
        XCTAssertEqual(Registry.corridors.count, 10)
        XCTAssertEqual(Registry.sidings.count, 10)
        for corridor in Registry.corridors {
            if let helperId = corridor.helperLocomotiveId {
                let helper = Registry.locomotives.first { item in item.id == helperId }
                XCTAssertEqual(helper?.gauge, corridor.gauge, corridor.id)
            }
            XCTAssertEqual(corridor.source, .gameDefault)
        }
        let all = Registry.locomotives.map(\.source) + Registry.wagons.map(\.source) + Registry.sidings.map(\.source)
        XCTAssertTrue(all.allSatisfy { item in item == .gameDefault })
        XCTAssertEqual(Set(Registry.corridors.map(\.region)), Set(FreightTonnageRegion.allCases))
    }

    func testTwelveScenariosSixteenCasesEachUsedOnce() throws {
        XCTAssertEqual(Registry.standardScenarios.count, 12)
        XCTAssertEqual(Registry.standardAuditCases.count, 16)
        let caseIds = Registry.standardAuditCases.map(\.id)
        XCTAssertEqual(Set(caseIds).count, 16)
        XCTAssertEqual(Registry.standardScenarios.flatMap(\.caseIds), caseIds)
        XCTAssertEqual(Set(Registry.standardScenarios.map(\.region)), Set(FreightTonnageRegion.allCases))
        for scenario in Registry.standardScenarios {
            for id in scenario.caseIds {
                let item = try XCTUnwrap(Registry.standardAuditCases.first { entry in entry.id == id })
                XCTAssertEqual(item.scenarioId, scenario.id)
                XCTAssertEqual(try corridor(item.request.corridorId).region, scenario.region, id)
                XCTAssertTrue(item.expectedLine.hasPrefix(id + " "), id)
            }
        }
    }

    func testEveryVerdictIsCovered() throws {
        let results = try Registry.standardAuditCases.map { item in try Engine.evaluate(item.request) }
        XCTAssertEqual(Set(results.map(\.verdict)), Set(FreightTonnageVerdict.allCases))
        let shunting = Set(results.map(\.shunting))
        XCTAssertEqual(shunting, Set(RailFreightShuntingVerdict.allCases).subtracting([.sidingAxleLoadExceeded]))
        XCTAssertEqual(Set(results.map(\.weather)), Set(FreightTonnageWeather.allCases))
    }

    func testPendingAssumptionsCoverBothLevelsAndTheDecision() throws {
        let decision = try String(contentsOf: Self.root.appendingPathComponent(Self.decisionPath), encoding: .utf8)
        XCTAssertEqual(Set(Registry.pendingAssumptions.map(\.source)), Set(FreightTonnageSourceLevel.allCases))
        XCTAssertEqual(Set(Registry.pendingAssumptions.map(\.id)).count, Registry.pendingAssumptions.count)
        for item in Registry.pendingAssumptions {
            XCTAssertTrue(decision.contains("`\(item.id)`"), item.id)
        }
    }

    // MARK: - Exact arithmetic

    func testTotalMassIsLocomotivePlusTrailing() throws {
        for corridor in Registry.corridors {
            let grade = try Engine.equivalentGradePermille(corridor)
            for loco in Registry.locomotives {
                let train = Engine.maxTrainTons(
                    tractiveEffortKN: loco.tractiveEffortKN, equivalentGradePermille: grade, speedKmh: corridor.rulingSpeedKmh
                )
                let rated = Engine.ratedTrailingTons(loco, equivalentGradePermille: grade, speedKmh: corridor.rulingSpeedKmh)
                XCTAssertEqual(rated, max(0, train - loco.massTons))
            }
        }
    }

    func testGravityTermIsExactPerPermille() {
        for speed in [10, 40, 80] {
            for grade in 0..<Registry.gradeCeilingPermille {
                let step = Engine.resistanceMicroNewtonPerTonne(equivalentGradePermille: grade + 1, speedKmh: speed)
                    - Engine.resistanceMicroNewtonPerTonne(equivalentGradePermille: grade, speedKmh: speed)
                XCTAssertEqual(step, 9_806_650)
            }
        }
        XCTAssertEqual(Engine.basicResistanceMilliNewtonPerTonne(speedKmh: 40), 12_000 + 4000 + 3200)
    }

    func testEquivalentGradeFallsAsCurvesOpenOut() throws {
        for gauge in FreightTonnageGauge.allCases {
            var previous = Int.max
            for radius in Registry.curveRadiusFloorM...2000 {
                let value = try Engine.curveEquivalentPermille(gauge: gauge, radiusM: radius)
                XCTAssertLessThanOrEqual(value, previous, "\(gauge) \(radius)")
                XCTAssertGreaterThanOrEqual(value * radius, Engine.curveFactor(gauge))
                previous = value
            }
        }
        XCTAssertEqual(try Engine.curveEquivalentPermille(gauge: .cape1067, radiusM: 400), 2)
        XCTAssertEqual(try Engine.curveEquivalentPermille(gauge: .cape1067, radiusM: 300), 3)
        XCTAssertEqual(try Engine.curveEquivalentPermille(gauge: .narrow762, radiusM: 40), 15)
        XCTAssertThrowsError(try Engine.curveEquivalentPermille(gauge: .cape1067, radiusM: Registry.curveRadiusFloorM - 1))
    }

    func testRatingFallsAsTheGradeSteepens() throws {
        let loco = try locomotive("traE500")
        var previous = Int.max
        for grade in 0...Registry.gradeCeilingPermille {
            let rated = Engine.ratedTrailingTons(loco, equivalentGradePermille: grade, speedKmh: 40)
            XCTAssertLessThanOrEqual(rated, previous)
            previous = rated
        }
        let flat = Engine.ratedTrailingTons(loco, equivalentGradePermille: 5, speedKmh: 40)
        let hill = Engine.ratedTrailingTons(loco, equivalentGradePermille: 15, speedKmh: 40)
        let mountain = Engine.ratedTrailingTons(loco, equivalentGradePermille: 25, speedKmh: 40)
        XCTAssertGreaterThan(flat, hill)
        XCTAssertGreaterThan(hill, mountain)
    }

    func testHelperOfTheSameClassMakesExactlyTwice() throws {
        for id in ["ft-02-northlink-e500-helper", "ft-07-alishan-62-permille-helper", "ft-10-rovaniemi-sr3-double-timber", "ft-15-senohachi-ef210-banker"] {
            let item = try XCTUnwrap(Registry.standardAuditCases.first { entry in entry.id == id })
            let result = try Engine.evaluate(item.request)
            XCTAssertEqual(result.verdict, .requireBankingHelper, id)
            XCTAssertEqual(result.combinedTons, 2 * result.effectiveSingleTons, id)
            XCTAssertGreaterThan(result.trailingTons, result.effectiveSingleTons, id)
            XCTAssertLessThanOrEqual(result.trailingTons, result.combinedTons, id)
        }
        let mixed = try Engine.evaluate(request())
        let helper = Engine.ratedTrailingTons(try locomotive("traE500"), equivalentGradePermille: 12, speedKmh: 40)
        XCTAssertEqual(mixed.combinedTons, mixed.effectiveSingleTons + helper)
    }

    // MARK: - Adhesion

    func testAdhesionFloorsAndNeverRaises() {
        XCTAssertEqual(Engine.adhesionAdjusted(1949, adhesionPermille: 850), 1656)
        XCTAssertEqual(Engine.adhesionAdjusted(2057, adhesionPermille: 800), 1645)
        for tons in [0, 1, 63, 999, 1949, 4190] {
            XCTAssertEqual(Engine.adhesionAdjusted(tons, adhesionPermille: Registry.adhesionDryPermille), tons)
            for weather in FreightTonnageWeather.allCases {
                let reduced = Engine.adhesionAdjusted(tons, adhesionPermille: Engine.adhesionPermille(weather))
                XCTAssertLessThanOrEqual(reduced, tons)
                XCTAssertLessThanOrEqual(reduced * 1000, tons * Engine.adhesionPermille(weather))
            }
        }
    }

    func testRainBoundaryTriggersTheHelper() throws {
        // Dry: 31 wagons (1922 t) within 1949 t, 32 (1984 t) needs the helper.
        XCTAssertEqual(try Engine.evaluate(request(count: 31)).verdict, .singleLocoWithinRating)
        XCTAssertEqual(try Engine.evaluate(request(count: 32)).verdict, .requireBankingHelper)
        // Typhoon rain: 1656 t; 26 wagons (1612 t) within, 27 (1674 t) needs the helper.
        XCTAssertEqual(try Engine.evaluate(request(count: 26, weather: .typhoonRain)).verdict, .singleLocoWithinRating)
        let wet = try Engine.evaluate(request(count: 27, weather: .typhoonRain))
        XCTAssertEqual(wet.verdict, .requireBankingHelper)
        XCTAssertEqual(wet.helperLocomotiveId, "traE500")
        XCTAssertEqual(wet.shuntingWorkSeconds, Registry.helperAttachSeconds + Registry.helperDetachSeconds + Registry.sidingSpotSeconds)
    }

    func testSnowAndIceSplitIntoBalancedParts() throws {
        let dry = try Engine.evaluate(request(corridor: "fiRovaniemiTimber", lead: "vrSr3", wagon: "fiTimberWagon", count: 40, payload: 66, siding: "fiRovaniemiTimberYard"))
        XCTAssertEqual(dry.verdict, .requireBankingHelper)
        let ice = try Engine.evaluate(request(corridor: "fiRovaniemiTimber", lead: "vrSr3", wagon: "fiTimberWagon", count: 40, payload: 66, weather: .arcticSnowIce, siding: "fiRovaniemiTimberYard"))
        XCTAssertEqual(ice.verdict, .splitConsistRequired)
        XCTAssertEqual(ice.parts, 2)
        XCTAssertEqual(ice.consistLengthM, 19 + 20 * 20)
        XCTAssertEqual(ice.shuntingWorkSeconds, 420 + 300 + 1800 + 900)
    }

    // MARK: - Axle load and refusal

    func testAxleLoadBoundaryIsInclusive() throws {
        // R100: 60 t on 4 axles is exactly 15 t, allowed; a 62 t wagon is 15.5 t, refused.
        XCTAssertTrue(Engine.axleWithinLimit(grossTons: 60, axles: 4, limitKg: 15_000))
        XCTAssertFalse(Engine.axleWithinLimit(grossTons: 61, axles: 4, limitKg: 15_000))
        let heavy = try Engine.evaluate(request(corridor: "twLegacyBranch", lead: "traR100", count: 10, siding: "twLegacyBranchYard", push: 15, entry: 10))
        XCTAssertEqual(heavy.axleCheck, .wagon)
        XCTAssertEqual(heavy.verdict, .axleLoadExceeded)
        XCTAssertEqual(heavy.shunting, .notReached)
        let light = try Engine.evaluate(request(corridor: "twLegacyBranch", lead: "traR100", count: 10, payload: 38, siding: "twLegacyBranchYard", push: 15, entry: 10))
        XCTAssertEqual(light.axleCheck, .ok)
        XCTAssertEqual(light.verdict, .singleLocoWithinRating)
        XCTAssertEqual(light.shunting, .clear)
        let lead = try Engine.evaluate(request(corridor: "twLegacyBranch", lead: "traR200", count: 10, payload: 38, siding: "twLegacyBranchYard", push: 15, entry: 10))
        XCTAssertEqual(lead.axleCheck, .lead)
    }

    func testFlatSingleOverRatingIsRefused() throws {
        let result = try Engine.evaluate(request(corridor: "twWestFlat", lead: "traR100", count: 30, siding: "twWestFlatYard", push: 15, entry: 10))
        XCTAssertEqual(result.verdict, .overRatingRejected)
        XCTAssertEqual(result.parts, 0)
        XCTAssertEqual(result.shuntingWorkSeconds, 0)
        XCTAssertEqual(try Engine.evaluate(request(corridor: "twWestFlat", lead: "traR100", count: 27, siding: "twWestFlatYard", push: 15, entry: 10)).verdict, .singleLocoWithinRating)
    }

    func testSplitRefusedWhenOneWagonOutweighsTheRating() throws {
        let weak = FreightTonnageLocomotive(id: "weak", region: .taiwan, gauge: .cape1067, nameZh: "weak", massTons: 40, axles: 4, tractiveEffortKN: 12, lengthM: 12, source: .gameDefault)
        let yard = FreightTonnageCorridor(id: "yardOnly", region: .taiwan, gauge: .cape1067, nameZh: "yard", maxGradePermille: 20, minCurveRadiusM: 400, rulingSpeedKmh: 30, axleLoadLimitKg: 18_000, helperLocomotiveId: nil, splitAllowed: true, source: .gameDefault)
        let custom = catalog(locomotives: Registry.locomotives + [weak], corridors: Registry.corridors + [yard])
        let result = try Engine.evaluate(request(corridor: "yardOnly", lead: "weak", count: 3), catalog: custom)
        XCTAssertLessThan(result.effectiveSingleTons, 62)
        XCTAssertEqual(result.verdict, .overRatingRejected)
    }

    // MARK: - The siding gate

    func testSidingLengthAndBufferBoundaries() throws {
        let fits = try Engine.evaluate(request(corridor: "jpTokaidoFreight", lead: "jrfEF210", wagon: "jpKoki", count: 26, payload: 21, siding: "jpNagoyaFreightTerminal", push: 15, entry: 10))
        XCTAssertEqual(fits.consistLengthM, 538)
        XCTAssertEqual(fits.shunting, .clear)
        let longer = try Engine.evaluate(request(corridor: "jpTokaidoFreight", lead: "jrfEF210", wagon: "jpKoki", count: 27, payload: 21, siding: "jpNagoyaFreightTerminal", push: 15, entry: 10))
        XCTAssertEqual(longer.shunting, .consistTooLongForSiding)
        let ore = try Engine.evaluate(request(corridor: "fiRovaniemiOre", lead: "vrSr2", wagon: "fiOreHopper", count: 20, payload: 75, siding: "fiOreLoadingSiding", push: 15, entry: 10))
        XCTAssertLessThanOrEqual(ore.consistLengthM, 300)
        XCTAssertEqual(ore.shunting, .bufferStopMarginShort)
        let shorter = try Engine.evaluate(request(corridor: "fiRovaniemiOre", lead: "vrSr2", wagon: "fiOreHopper", count: 19, payload: 75, siding: "fiOreLoadingSiding", push: 15, entry: 10))
        XCTAssertEqual(shorter.shunting, .clear)
        XCTAssertEqual(Engine.bufferMarginM(.hazardous), 20)
        XCTAssertEqual(Engine.bufferMarginM(.container), 0)
    }

    func testPropellingAndYardEntrySpeedCaps() throws {
        let base = (corridor: "twSuaoPortBranch", wagons: 24, siding: "twSuaoPortQuay")
        XCTAssertEqual(try Engine.evaluate(request(corridor: base.corridor, count: base.wagons, siding: base.siding, push: 25, entry: 15)).shunting, .clear)
        XCTAssertEqual(try Engine.evaluate(request(corridor: base.corridor, count: base.wagons, siding: base.siding, push: 26, entry: 15)).shunting, .pushSpeedTooHigh)
        XCTAssertEqual(try Engine.evaluate(request(corridor: base.corridor, count: base.wagons, siding: base.siding, push: 25, entry: 16)).shunting, .yardEntrySpeedTooHigh)
    }

    func testLevelCrossingClosureAndCuts() throws {
        XCTAssertEqual(Engine.crossingOccupancySeconds(lengthM: 308, widthM: 0, speedKmh: 10), 0)
        XCTAssertEqual(Engine.crossingOccupancySeconds(lengthM: 308, widthM: 12, speedKmh: 10), 116)
        let ten = try Engine.evaluate(request(corridor: "twSuaoPortBranch", count: 24, siding: "twSuaoPortQuay", push: 10, entry: 10))
        XCTAssertEqual(ten.shunting, .clear)
        XCTAssertEqual(ten.crossingCuts, 1)
        let nine = try Engine.evaluate(request(corridor: "twSuaoPortBranch", count: 24, siding: "twSuaoPortQuay", push: 9, entry: 9))
        XCTAssertEqual(nine.crossingOccupancySeconds, 128)
        XCTAssertEqual(nine.shunting, .crossingCutRequired)
        XCTAssertEqual(nine.crossingCuts, 2)
        XCTAssertEqual(nine.shuntingWorkSeconds, 900 + 300)
    }

    func testSidingAxleLimitIsCheckedOnItsOwn() throws {
        let weakSiding = RailFreightShuntingSiding(id: "lightQuay", region: .taiwan, gauge: .cape1067, nameZh: "light", effectiveLengthM: 600, axleLoadLimitKg: 15_000, levelCrossingWidthM: 0, source: .gameDefault)
        let custom = catalog(sidings: Registry.sidings + [weakSiding])
        let result = try Engine.evaluate(request(siding: "lightQuay"), catalog: custom)
        XCTAssertEqual(result.verdict, .singleLocoWithinRating)
        XCTAssertEqual(result.shunting, .sidingAxleLoadExceeded)
        XCTAssertEqual(result.shuntingWorkSeconds, 0)
    }

    // MARK: - Refused inputs

    func testInvalidInputsAreRefused() throws {
        assertRefused(request(corridor: "nowhere"), .unknownCorridor("nowhere"))
        assertRefused(request(lead: "ghost"), .unknownLocomotive("ghost"))
        assertRefused(request(wagon: "ghost"), .unknownWagon("ghost"))
        assertRefused(request(siding: "ghost"), .unknownSiding("ghost"))
        assertRefused(request(corridor: "twAlishanMaterials"), .gaugeMismatch("twAlishanMaterials"))
        assertRefused(request(siding: "jpNagoyaFreightTerminal"), .regionMismatch("jpNagoyaFreightTerminal"))
        assertRefused(request(count: 0), .invalidRequest("wagonCount 0"))
        assertRefused(request(count: Registry.wagonCountCeiling + 1), .invalidRequest("wagonCount 121"))
        assertRefused(request(payload: 41), .invalidRequest("payload 41"))
        assertRefused(request(payload: -1), .invalidRequest("payload -1"))
        assertRefused(request(push: 0), .invalidRequest("speed"))
        assertRefused(request(entry: Registry.speedCeilingKmh + 1), .invalidRequest("speed"))

        let base = try corridor("twNorthLinkHeping")
        let steep = FreightTonnageCorridor(id: "steep", region: .taiwan, gauge: .cape1067, nameZh: "steep", maxGradePermille: Registry.gradeCeilingPermille + 1, minCurveRadiusM: 400, rulingSpeedKmh: 30, axleLoadLimitKg: 18_000, helperLocomotiveId: nil, splitAllowed: false, source: .gameDefault)
        let tight = FreightTonnageCorridor(id: "tight", region: .taiwan, gauge: .cape1067, nameZh: "tight", maxGradePermille: 10, minCurveRadiusM: Registry.curveRadiusFloorM - 1, rulingSpeedKmh: 30, axleLoadLimitKg: 18_000, helperLocomotiveId: nil, splitAllowed: false, source: .gameDefault)
        let orphan = FreightTonnageCorridor(id: "orphan", region: .taiwan, gauge: .cape1067, nameZh: "orphan", maxGradePermille: 10, minCurveRadiusM: 400, rulingSpeedKmh: 30, axleLoadLimitKg: 18_000, helperLocomotiveId: "missing", splitAllowed: false, source: .gameDefault)
        let custom = catalog(corridors: [base, steep, tight, orphan])
        assertRefused(request(corridor: "steep"), catalog: custom, .invalidCorridor("steep"))
        assertRefused(request(corridor: "tight"), catalog: custom, .invalidCorridor("radius 29 below floor"))
        assertRefused(request(corridor: "orphan"), catalog: custom, .unknownLocomotive("missing"))

        let strong = FreightTonnageLocomotive(id: "strong", region: .taiwan, gauge: .cape1067, nameZh: "strong", massTons: 90, axles: 6, tractiveEffortKN: Registry.tractiveEffortCeilingKN + 1, lengthM: 20, source: .gameDefault)
        assertRefused(request(lead: "strong"), catalog: catalog(locomotives: Registry.locomotives + [strong]), .invalidLocomotive("strong"))
    }

    // MARK: - The 16 reference cases

    func testReferenceCasesMatchTheRegistry() throws {
        XCTAssertEqual(try Engine.referenceLines(), Engine.expectedReferenceLines())
        XCTAssertEqual(try Engine.referenceLines().count, 16)
        let outcomes = Engine.auditStandardCases()
        XCTAssertEqual(outcomes.count, 16)
        XCTAssertTrue(outcomes.allSatisfy(\.passed), outcomes.filter { item in !item.passed }.map(\.actual).joined(separator: "\n"))
    }

    func testReferenceCasesMatchTheDecisionTextVerbatim() throws {
        let decision = try String(contentsOf: Self.root.appendingPathComponent(Self.decisionPath), encoding: .utf8)
        XCTAssertTrue(decision.hasPrefix("### 1562. "))
        let block = try XCTUnwrap(decision.components(separatedBy: "```text\n").dropFirst().first?.components(separatedBy: "```").first)
        XCTAssertEqual(block.split(separator: "\n").map(String.init), try Engine.referenceLines())
    }

    /// The Python audit recomputes the same 16 lines on its own; it runs
    /// when a `python3` is installed.
    func testPythonAuditRecomputesTheSameLines() throws {
        #if os(macOS) || os(Linux)
        let candidates = ["/usr/bin/python3", "/usr/local/bin/python3", "/opt/homebrew/bin/python3"]
        guard let python = candidates.first(where: { path in FileManager.default.isExecutableFile(atPath: path) }) else {
            throw XCTSkip("python3 is not installed")
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: python)
        process.arguments = ["-I", Self.root.appendingPathComponent(Self.auditPath).path, "--lines"]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        let output = String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
        XCTAssertEqual(output, try Engine.referenceLines())
        #else
        throw XCTSkip("no subprocess on this platform")
        #endif
    }

    // MARK: - Sources and values

    func testSourcesUseFoundationAndIntegersOnly() throws {
        for path in Self.sourcePaths {
            let text = try String(contentsOf: Self.root.appendingPathComponent(path), encoding: .utf8)
            let imports = text.split(separator: "\n").filter { line in line.hasPrefix("import ") }
            XCTAssertEqual(imports, ["import Foundation"], path)
            for word in ["Double", "Float", "CGFloat", "Decimal", "random", "Date()"] {
                XCTAssertFalse(text.contains(word), "\(path) \(word)")
            }
        }
    }

    func testDeterministicAndCodable() throws {
        XCTAssertEqual(try Engine.referenceLines(), try Engine.referenceLines())
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let cases = try encoder.encode(Registry.standardAuditCases)
        XCTAssertEqual(try JSONDecoder().decode([FreightTonnageAuditCase].self, from: cases), Registry.standardAuditCases)
        let scenarios = try encoder.encode(Registry.standardScenarios)
        XCTAssertEqual(try JSONDecoder().decode([FreightTonnageScenario].self, from: scenarios), Registry.standardScenarios)
        let standard = try encoder.encode(FreightTonnageCatalog.standard)
        XCTAssertEqual(try JSONDecoder().decode(FreightTonnageCatalog.self, from: standard), FreightTonnageCatalog.standard)
        let result = try Engine.evaluate(request())
        XCTAssertEqual(try JSONDecoder().decode(FreightTonnageResult.self, from: encoder.encode(result)), result)
        XCTAssertEqual(Set(Registry.standardAuditCases).count, 16)
    }
}
