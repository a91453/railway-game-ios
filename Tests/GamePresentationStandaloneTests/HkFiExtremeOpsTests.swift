import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1544: ``HkFiExtremeOpsSpec`` and ``HkFiExtremeOpsEngine``: the
/// registry, Hong Kong's tropical cyclone signals with open-air withdrawal,
/// the black rainstorm floodgate interlock, Finland's point heaters and
/// snowplow guard, the sensor guard, and the sixteen worked cases against
/// the registry and the decision, word for word.
final class HkFiExtremeOpsTests: XCTestCase {
    private typealias Spec = HkFiExtremeOpsSpec
    private typealias Engine = HkFiExtremeOpsEngine

    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func hk(_ exposure: HkFiSegmentExposure = .atGrade, signal: Int = 0, rain: Int = 0, lowLying: Bool = false,
                    water: Int = 0, temp: Int = 26, snow: Int = 0, speed: Int = 120, underground: Int = 4_000,
                    openAir: Int = 36_000) -> HkFiExtremeDecisionResult {
        Engine.evaluate(.init(region: .hongKong, exposure: exposure, signalCode: signal, rainfallMmPerHour: rain,
                              lowLyingStation: lowLying, stationWaterDepthMm: water, tempC: temp, snowDepthCm: snow,
                              snowCleared: true, pointHeaterOperational: true, divergingRouteRequested: false,
                              lineSpeedKmh: speed, undergroundLengthM: underground, openAirLengthM: openAir))
    }

    private func fi(_ exposure: HkFiSegmentExposure = .atGrade, temp: Int = -10, snow: Int = 0, cleared: Bool = false,
                    heater: Bool = true, diverging: Bool = false, signal: Int = 0, speed: Int = 160)
        -> HkFiExtremeDecisionResult {
        Engine.evaluate(.init(region: .finland, exposure: exposure, signalCode: signal, rainfallMmPerHour: 0,
                              lowLyingStation: false, stationWaterDepthMm: 0, tempC: temp, snowDepthCm: snow,
                              snowCleared: cleared, pointHeaterOperational: heater, divergingRouteRequested: diverging,
                              lineSpeedKmh: speed, undergroundLengthM: 0, openAirLengthM: 200_000))
    }

    // MARK: - The registry

    func testRegistryHoldsTogether() {
        XCTAssertEqual(Spec.problems(), [])
        XCTAssertEqual(Spec.standardScenarios.count, 12)
        XCTAssertEqual(Spec.standardAuditCases.count, 16)
        XCTAssertEqual(Spec.standardScenarios.map(\.id), (1 ... 12).map { "S" + ($0 < 10 ? "0" : "") + String($0) })
        XCTAssertEqual(Spec.standardAuditCases.map(\.id), (1 ... 16).map { "C" + ($0 < 10 ? "0" : "") + String($0) })
        XCTAssertEqual(Set(Spec.standardScenarios.map(\.region)), Set(HkFiExtremeRegion.allCases))
        XCTAssertEqual(Set(Spec.standardScenarios.map(\.rule)), Set(HkFiExtremeRule.allCases))
        XCTAssertEqual(Set(Spec.standardScenarios.flatMap(\.caseIDs)), Set(Spec.standardAuditCases.map(\.id)))
        XCTAssertEqual(Spec.validSignalCodes, [0, 1, 3, 8, 9, 10])
    }

    func testConstantsAndPendingAssumptions() {
        let names = Spec.constants.map(\.name)
        XCTAssertEqual(names.count, 26)
        XCTAssertEqual(names.count, Set(names).count)
        XCTAssertEqual(Set(Spec.constants.filter { $0.provenance == .exactMath }.map(\.name)),
                       ["permilleScale", "normalHeadwayMultiplierPermille"])
        XCTAssertEqual(Spec.pendingConstants.count, 24)
        XCTAssertEqual(Spec.pendingAssumptions.map(\.id), (1 ... 9).map { "A0" + String($0) })
        XCTAssertEqual(Spec.pendingAssumptions.filter { $0.provenance == .exactMath }.map(\.id), ["A01", "A02"])
        let byID = Dictionary(uniqueKeysWithValues: Spec.pendingAssumptions.map { ($0.id, $0) })
        // The tunnel / open-air capacity ratio is exact arithmetic; the
        // withdrawal, floodgate and -25 °C freeze limit are game defaults.
        XCTAssertTrue(byID["A01"]?.titleZh.contains("隧道／露天比例運能") == true)
        XCTAssertEqual(byID["A04"]?.provenance, .gameDefault)
        XCTAssertEqual(byID["A05"]?.provenance, .gameDefault)
        XCTAssertEqual(byID["A07"]?.provenance, .gameDefault)
        XCTAssertTrue(byID["A07"]?.constantNames.contains("pointFreezeLimitTempC") == true)
        let pendingNames = Set(Spec.pendingAssumptions.filter { $0.provenance == .gameDefault }.flatMap(\.constantNames))
        XCTAssertEqual(pendingNames, Set(Spec.pendingConstants.map(\.name)))
        XCTAssertEqual(Spec.pointFreezeLimitTempC, -25)
        XCTAssertEqual(Spec.pointLockTempC, -15)
        XCTAssertEqual(Spec.blackRainstormMmPerHour, 70)
        XCTAssertEqual(Spec.snowSafetyLimitCm, 25)
        XCTAssertEqual(Spec.snowUnclearedSpeedCapKmh, 30)
        XCTAssertEqual(Spec.lowLyingTunnelSpeedCapKmh, 40)
    }

    // MARK: - The sixteen worked cases

    func testWorkedCasesMatchTheirLines() {
        XCTAssertEqual(Engine.auditStandardCases(), [])
        for item in Spec.standardAuditCases {
            XCTAssertEqual(Engine.line(for: item), item.expectedLine)
            XCTAssertEqual(item.input.region,
                           Spec.standardScenarios.first { $0.id == item.scenarioID }?.region)
        }
    }

    func testDecisionListsTheSameSixteenLines() throws {
        let url = Self.root.appendingPathComponent("docs/decisions/1544.md")
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(text.hasPrefix(
            "### 1544. 香港八號風球退避縮段運行與芬蘭嚴寒轉轍器加熱／除雪降級運轉契約（HK-FI-EXTREME-OPS-SPEC）"))
        let lines = text.split(separator: "\n").map(String.init).filter { line in
            line.count > 4 && line.hasPrefix("C") && line.dropFirst().prefix(2).allSatisfy(\.isNumber)
                && line.dropFirst(3).hasPrefix(" status=")
        }
        XCTAssertEqual(lines, Spec.standardAuditCases.map(\.expectedLine))
        XCTAssertTrue(text.contains("舊版功能與外部專案查核"))
        for scenario in Spec.standardScenarios { XCTAssertTrue(text.contains("| \(scenario.id) |"), scenario.id) }
        for constant in Spec.pendingConstants { XCTAssertTrue(text.contains("`\(constant.name)`"), constant.name) }
    }

    // MARK: - Rule 1: tropical cyclone signals

    func testT9WithdrawsOpenAirButKeepsPureUnderground() {
        for exposure in [HkFiSegmentExposure.atGrade, .elevatedViaduct, .seaCrossingBridge] {
            let result = hk(exposure, signal: 9)
            XCTAssertEqual(result.statusCode, .shelterWithdrawal, exposure.rawValue)
            XCTAssertEqual(result.serviceScope, .withdrawToShelter)
            XCTAssertEqual(result.headwayMultiplierPermille, 0)
            XCTAssertEqual(result.maxAllowedSpeedKmh, Spec.shelterRunSpeedCapKmh)
            XCTAssertEqual(result.flags, [.openAirWithdrawal, .dischargeAtCurrentStation, .proceedToShelter])
        }
        for exposure in [HkFiSegmentExposure.undergroundTunnel, .crossHarbourTunnel] {
            let result = hk(exposure, signal: 9)
            XCTAssertEqual(result.statusCode, .undergroundCoreOnly, exposure.rawValue)
            XCTAssertEqual(result.serviceScope, .undergroundShuttleOnly)
            XCTAssertEqual(result.headwayMultiplierPermille, 2_000)
            XCTAssertEqual(result.maxAllowedSpeedKmh, 120)
            XCTAssertEqual(result.flags, [.undergroundCoreRetained, .shortFormationShuttle])
        }
        // Both sides of the same line keep the same retained capacity: the tunnel share over the T9 headway.
        XCTAssertEqual(hk(.atGrade, signal: 9).retainedCapacityPermille, 100 * 1_000 / 2_000)
        XCTAssertEqual(hk(.undergroundTunnel, signal: 9).retainedCapacityPermille, 50)
    }

    func testT10IsSparserThanT9AndT8NeverWithdraws() {
        XCTAssertEqual(hk(.undergroundTunnel, signal: 10).headwayMultiplierPermille, 2_500)
        XCTAssertEqual(hk(.undergroundTunnel, signal: 10, underground: 16_000, openAir: 0).retainedCapacityPermille, 400)
        let t8 = hk(.atGrade, signal: 8)
        XCTAssertEqual(t8.statusCode, .reducedService)
        XCTAssertEqual(t8.maxAllowedSpeedKmh, 60)
        XCTAssertEqual(t8.headwayMultiplierPermille, 1_500)
        XCTAssertEqual(hk(.seaCrossingBridge, signal: 8).maxAllowedSpeedKmh, 40)
        XCTAssertEqual(hk(.undergroundTunnel, signal: 8).maxAllowedSpeedKmh, 120)
        XCTAssertEqual(hk(.atGrade, signal: 8, speed: 50).maxAllowedSpeedKmh, 50)
        let t3 = hk(.elevatedViaduct, signal: 3)
        XCTAssertEqual(t3.statusCode, .normal)
        XCTAssertEqual(t3.flags, [.t3Standby])
        XCTAssertEqual(hk(signal: 1).flags, [])
    }

    func testUndergroundShareIsExactArithmetic() {
        XCTAssertEqual(hk(underground: 9_000, openAir: 26_300).undergroundSharePermille, 254)
        XCTAssertEqual(hk(underground: 1, openAir: 2).undergroundSharePermille, 333)
        XCTAssertEqual(hk(underground: 0, openAir: 5).undergroundSharePermille, 0)
        XCTAssertEqual(hk(.undergroundTunnel, signal: 9, underground: 0, openAir: 5).retainedCapacityPermille, 0)
    }

    // MARK: - Rule 2: black rainstorm

    func testBlackRainstormFloodgateAndTunnelSpeed() {
        let black = hk(.crossHarbourTunnel, rain: 70, lowLying: true, water: 50, speed: 80)
        XCTAssertEqual(black.statusCode, .reducedService)
        XCTAssertEqual(black.maxAllowedSpeedKmh, 40)
        XCTAssertEqual(black.headwayMultiplierPermille, 1_250)
        XCTAssertEqual(black.flags, [.blackRainstorm, .floodgateClosureAdvised, .lowLyingTunnelSpeedCap])
        // Boundaries: 69 mm/h is not black; 49 mm of water closes no gate.
        XCTAssertEqual(hk(.crossHarbourTunnel, rain: 69, lowLying: true, water: 80, speed: 80).statusCode, .normal)
        XCTAssertEqual(hk(.crossHarbourTunnel, rain: 90, lowLying: true, water: 49, speed: 80).flags,
                       [.blackRainstorm, .lowLyingTunnelSpeedCap])
        // A station that is not low-lying closes no gate however deep the water.
        XCTAssertEqual(hk(.atGrade, rain: 90, lowLying: false, water: 300).flags, [.blackRainstorm])
        // An ordinary tunnel under a high station keeps its speed; under a low station it slows.
        XCTAssertEqual(hk(.undergroundTunnel, rain: 90, speed: 80).maxAllowedSpeedKmh, 80)
        XCTAssertEqual(hk(.undergroundTunnel, rain: 90, lowLying: true, speed: 80).maxAllowedSpeedKmh, 40)
        XCTAssertEqual(hk(.elevatedViaduct, rain: 90).maxAllowedSpeedKmh, 60)
    }

    func testBlackRainstormStacksWithSignals() {
        let both = hk(.elevatedViaduct, signal: 8, rain: 72, lowLying: true, water: 49, speed: 100)
        XCTAssertEqual(both.maxAllowedSpeedKmh, 60)
        XCTAssertEqual(both.headwayMultiplierPermille, 1_500)
        XCTAssertEqual(both.flags, [.t8ReducedService, .blackRainstorm])
        let withdrawal = hk(.atGrade, signal: 10, rain: 90, lowLying: true, water: 60)
        XCTAssertEqual(withdrawal.statusCode, .shelterWithdrawal)
        XCTAssertEqual(withdrawal.maxAllowedSpeedKmh, 40)
        XCTAssertTrue(withdrawal.flags.contains(.floodgateClosureAdvised))
        XCTAssertFalse(withdrawal.flags.contains(.lowLyingTunnelSpeedCap))
        let core = hk(.crossHarbourTunnel, signal: 9, rain: 90, speed: 120)
        XCTAssertEqual(core.statusCode, .undergroundCoreOnly)
        XCTAssertEqual(core.maxAllowedSpeedKmh, 40)
        XCTAssertEqual(core.headwayMultiplierPermille, 2_000)
    }

    // MARK: - Rule 3: Finland

    func testFailedHeaterLocksPointsBelowMinus15() {
        let locked = fi(temp: -16, heater: false, diverging: true)
        XCTAssertEqual(locked.serviceScope, .mainLineThroughOnly)
        XCTAssertEqual(locked.flags, [.pointHeaterFailed, .pointsLockedMainLine, .divergingRouteRefused])
        XCTAssertEqual(locked.maxAllowedSpeedKmh, 160)
        let boundary = fi(temp: -15, heater: false, diverging: true)
        XCTAssertEqual(boundary.serviceScope, .fullNetwork)
        XCTAssertEqual(boundary.flags, [.pointHeaterFailed])
        XCTAssertEqual(boundary.statusCode, .winterDegraded)
        XCTAssertEqual(fi(temp: -16, heater: false, diverging: false).flags, [.pointHeaterFailed, .pointsLockedMainLine])
        XCTAssertEqual(fi(temp: -28, heater: true, diverging: true).flags, [.extremeCold])
    }

    func testFreezeLimitAndOverwhelmedHeaters() {
        XCTAssertFalse(fi(temp: -24, heater: false).flags.contains(.pointsFrozenLimit))
        let frozen = fi(temp: -25, heater: false)
        XCTAssertTrue(frozen.flags.contains(.pointsFrozenLimit))
        XCTAssertEqual(frozen.maxAllowedSpeedKmh, 40)
        XCTAssertEqual(frozen.headwayMultiplierPermille, 1_200)
        // A working heater gives way at -30 °C only under uncleared snow over the limit.
        XCTAssertFalse(fi(temp: -30, snow: 30, cleared: true).flags.contains(.heaterOverwhelmed))
        XCTAssertFalse(fi(temp: -29, snow: 30).flags.contains(.heaterOverwhelmed))
        let overwhelmed = fi(temp: -30, snow: 30)
        XCTAssertEqual(overwhelmed.flags, [.extremeCold, .heaterOverwhelmed, .pointsLockedMainLine, .pointsFrozenLimit,
                                           .snowOverSafetyLimit, .snowplowLeads])
        XCTAssertEqual(overwhelmed.maxAllowedSpeedKmh, 30)
        // Points in a tunnel stay warm and dry.
        let tunnel = fi(.undergroundTunnel, temp: -28, snow: 50, heater: false, diverging: true)
        XCTAssertEqual(tunnel.flags, [.extremeCold])
        XCTAssertEqual(tunnel.serviceScope, .fullNetwork)
    }

    func testSnowplowGuard() {
        XCTAssertEqual(fi(snow: 25).flags, [])
        XCTAssertEqual(fi(snow: 25).statusCode, .normal)
        let plow = fi(snow: 26)
        XCTAssertEqual(plow.maxAllowedSpeedKmh, 30)
        XCTAssertEqual(plow.flags, [.snowOverSafetyLimit, .snowplowLeads])
        XCTAssertEqual(fi(snow: 39).statusCode, .winterDegraded)
        let standby = fi(snow: 40)
        XCTAssertEqual(standby.statusCode, .snowStandby)
        XCTAssertEqual(standby.maxAllowedSpeedKmh, 0)
        XCTAssertEqual(standby.headwayMultiplierPermille, 0)
        XCTAssertEqual(standby.retainedCapacityPermille, 0)
        XCTAssertEqual(fi(snow: 60, cleared: true).flags, [])
        XCTAssertEqual(fi(snow: 26, speed: 20).maxAllowedSpeedKmh, 20)
        XCTAssertEqual(fi(temp: -20).flags, [.extremeCold])
        XCTAssertEqual(fi(temp: -19).flags, [])
    }

    // MARK: - Sensor guard

    func testContradictoryReadingsAreRefused() {
        let cases: [(HkFiExtremeDecisionResult, [HkFiExtremeFlag])] = [
            (hk(signal: 2), [.rejectInvalidSignalCode]),
            (hk(signal: 11), [.rejectInvalidSignalCode]),
            (hk(rain: -1), [.rejectNegativeReading]),
            (hk(temp: 51), [.rejectTemperatureOutOfRange]),
            (hk(temp: 5, snow: 1), [.rejectSnowInHongKong]),
            (fi(signal: 8), [.rejectSignalOutsideHongKong]),
            (fi(temp: 10, snow: 2), [.rejectSnowAboveMeltPoint]),
            (fi(temp: -61), [.rejectTemperatureOutOfRange]),
            (hk(speed: 0), [.rejectInvalidLineSpeed]),
            (hk(speed: 351), [.rejectInvalidLineSpeed]),
            (hk(underground: 0, openAir: 0), [.rejectEmptyLineLength]),
        ]
        for (result, reasons) in cases {
            XCTAssertEqual(result.statusCode, .rejectedSensorConflict)
            XCTAssertEqual(result.serviceScope, .heldPendingVerification)
            XCTAssertEqual(result.maxAllowedSpeedKmh, 0)
            XCTAssertEqual(result.headwayMultiplierPermille, 0)
            XCTAssertEqual(result.retainedCapacityPermille, 0)
            XCTAssertEqual(result.flags, reasons)
            XCTAssertTrue(result.flags.allSatisfy(\.isRejection))
        }
        XCTAssertEqual(fi(temp: 9, snow: 2).statusCode, .normal)
        XCTAssertEqual(hk(speed: 350).statusCode, .normal)
    }

    // MARK: - Over a grid

    func testInvariantsOverAGrid() {
        for exposure in HkFiSegmentExposure.allCases {
            for signal in Spec.validSignalCodes {
                for rain in [0, 69, 70, 150] {
                    let result = hk(exposure, signal: signal, rain: rain, lowLying: true, water: 60, speed: 130)
                    XCTAssertLessThanOrEqual(result.maxAllowedSpeedKmh, 130)
                    XCTAssertEqual(result.flags, HkFiExtremeFlag.allCases.filter { result.flags.contains($0) })
                    XCTAssertFalse(result.flags.contains(.extremeCold))
                    if signal >= 9 {
                        XCTAssertEqual(result.statusCode,
                                       exposure.isUnderground ? .undergroundCoreOnly : .shelterWithdrawal)
                    }
                }
            }
            for temp in [-31, -30, -25, -20, -16, -15, 0] {
                for snow in [0, 25, 26, 40] {
                    for heater in [false, true] {
                        let result = fi(exposure, temp: temp, snow: snow, heater: heater, diverging: true)
                        XCTAssertLessThanOrEqual(result.maxAllowedSpeedKmh, 160)
                        XCTAssertFalse(result.flags.contains(.blackRainstorm))
                        if result.flags.contains(.pointsLockedMainLine) {
                            XCTAssertLessThan(temp, Spec.pointLockTempC)
                            XCTAssertTrue(result.flags.contains(.divergingRouteRefused))
                        }
                        if exposure.isUnderground { XCTAssertFalse(result.flags.contains(.pointsLockedMainLine)) }
                    }
                }
            }
        }
    }

    // MARK: - Determinism

    func testDeterministicAndCodable() throws {
        for item in Spec.standardAuditCases {
            XCTAssertEqual(Engine.evaluate(item.input), Engine.evaluate(item.input))
            let data = try JSONEncoder().encode(item)
            XCTAssertEqual(try JSONDecoder().decode(HkFiExtremeAuditCase.self, from: data), item)
            let result = Engine.evaluate(item.input)
            let resultData = try JSONEncoder().encode(result)
            XCTAssertEqual(try JSONDecoder().decode(HkFiExtremeDecisionResult.self, from: resultData), result)
            XCTAssertEqual(Engine.canonicalSummary(for: item.input), Engine.canonicalSummary(for: result))
        }
    }
}
