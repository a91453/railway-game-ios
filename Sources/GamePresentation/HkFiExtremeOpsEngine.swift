import Foundation

// Decision 1544: the rules of the Hong Kong typhoon and black rainstorm
// operations and of Finland's extreme cold point-heater and snowplow guard.
// Every function is pure and works on `Int` alone, so two runs on any
// machine give the same answer. Division truncates toward zero, as Swift's
// `/` does; the audit script (`tools/hk-map/hk_fi_extreme_ops_audit.py`)
// recomputes the sixteen worked cases with the same rules, word for word.

/// The overall state of a segment's service.
public enum HkFiExtremeStatusCode: String, CaseIterable, Sendable, Equatable, Hashable, Codable {
    case normal
    /// Slower or sparser, but running (T8, black rainstorm).
    case reducedService
    /// T9 or T10: only the tunnels keep a short-formation shuttle.
    case undergroundCoreOnly
    /// T9 or T10 on open track: clear the train at this station and run to shelter.
    case shelterWithdrawal
    /// Finland: cold, points or snow degrade the service.
    case winterDegraded
    /// Finland: snow too deep to run; wait for the plow.
    case snowStandby
    /// The readings contradict each other; nothing is decided.
    case rejectedSensorConflict
}

/// Which part of the network the segment's trains may serve.
public enum HkFiServiceScope: String, CaseIterable, Sendable, Equatable, Hashable, Codable {
    case fullNetwork
    case limitedService
    case undergroundShuttleOnly
    case withdrawToShelter
    /// Points locked: trains keep to the through road, no change of track.
    case mainLineThroughOnly
    case standbyForSnowplow
    case heldPendingVerification
}

/// Everything the rules noticed, in this order.
public enum HkFiExtremeFlag: String, CaseIterable, Sendable, Equatable, Hashable, Codable {
    case t3Standby
    case t8ReducedService
    case openAirWithdrawal
    case dischargeAtCurrentStation
    case proceedToShelter
    case undergroundCoreRetained
    case shortFormationShuttle
    case blackRainstorm
    case floodgateClosureAdvised
    case lowLyingTunnelSpeedCap
    case extremeCold
    case pointHeaterFailed
    case heaterOverwhelmed
    case pointsLockedMainLine
    case divergingRouteRefused
    case pointsFrozenLimit
    case snowOverSafetyLimit
    case snowplowLeads
    case standbyForSnowplow
    case rejectInvalidSignalCode
    case rejectNegativeReading
    case rejectTemperatureOutOfRange
    case rejectSnowInHongKong
    case rejectSignalOutsideHongKong
    case rejectSnowAboveMeltPoint
    case rejectInvalidLineSpeed
    case rejectEmptyLineLength

    /// A reason to refuse the readings.
    public var isRejection: Bool { rawValue.hasPrefix("reject") }
}

/// The engine's answer for one segment.
public struct HkFiExtremeDecisionResult: Sendable, Equatable, Hashable, Codable {
    public let statusCode: HkFiExtremeStatusCode
    /// The highest speed allowed on the segment, km/h; 0 when nothing runs.
    public let maxAllowedSpeedKmh: Int
    public let serviceScope: HkFiServiceScope
    /// The service headway against normal, ‰; 0 when the segment carries no passengers.
    public let headwayMultiplierPermille: Int
    /// The line's tunnel length as a share of its length, ‰.
    public let undergroundSharePermille: Int
    /// The line's retained capacity against normal, ‰: retained share × 1000 / headway.
    public let retainedCapacityPermille: Int
    /// In `HkFiExtremeFlag.allCases` order, each once.
    public let flags: [HkFiExtremeFlag]
}

public enum HkFiExtremeOpsEngine {
    private typealias Spec = HkFiExtremeOpsSpec

    /// The reasons to refuse the readings; empty when they hang together.
    public static func rejectionReasons(_ input: HkFiExtremeOpsInput) -> [HkFiExtremeFlag] {
        var reasons: [HkFiExtremeFlag] = []
        if !Spec.validSignalCodes.contains(input.signalCode) { reasons.append(.rejectInvalidSignalCode) }
        if min(input.rainfallMmPerHour, input.stationWaterDepthMm, input.snowDepthCm, input.undergroundLengthM,
               input.openAirLengthM) < 0 {
            reasons.append(.rejectNegativeReading)
        }
        if !(Spec.minPlausibleTempC ... Spec.maxPlausibleTempC).contains(input.tempC) {
            reasons.append(.rejectTemperatureOutOfRange)
        }
        if input.region == .hongKong && input.snowDepthCm > 0 { reasons.append(.rejectSnowInHongKong) }
        if input.region == .finland && input.signalCode != 0 { reasons.append(.rejectSignalOutsideHongKong) }
        if input.snowDepthCm > 0 && input.tempC >= Spec.snowMeltContradictionTempC {
            reasons.append(.rejectSnowAboveMeltPoint)
        }
        if !(1 ... Spec.maxLineSpeedKmh).contains(input.lineSpeedKmh) { reasons.append(.rejectInvalidLineSpeed) }
        if input.undergroundLengthM + input.openAirLengthM <= 0 { reasons.append(.rejectEmptyLineLength) }
        return reasons
    }

    /// The decision for one segment.
    public static func evaluate(_ input: HkFiExtremeOpsInput) -> HkFiExtremeDecisionResult {
        let reasons = rejectionReasons(input)
        if !reasons.isEmpty {
            return HkFiExtremeDecisionResult(statusCode: .rejectedSensorConflict, maxAllowedSpeedKmh: 0,
                                             serviceScope: .heldPendingVerification, headwayMultiplierPermille: 0,
                                             undergroundSharePermille: 0, retainedCapacityPermille: 0, flags: reasons)
        }

        let total = input.undergroundLengthM + input.openAirLengthM
        let undergroundShare = input.undergroundLengthM * Spec.permilleScale / total
        var speed = input.lineSpeedKmh
        var serviceHeadway = Spec.normalHeadwayMultiplierPermille
        var routeSharePermille = Spec.permilleScale
        var status = HkFiExtremeStatusCode.normal
        var scope = HkFiServiceScope.fullNetwork
        var carriesPassengers = true
        var flags = Set<HkFiExtremeFlag>()
        let openAir = !input.exposure.isUnderground

        switch input.region {
        case .hongKong:
            // Rule 1: tropical cyclone signals.
            if input.signalCode == 3 { flags.insert(.t3Standby) }
            if input.signalCode == 8 {
                flags.insert(.t8ReducedService)
                serviceHeadway = max(serviceHeadway, Spec.t8HeadwayMultiplierPermille)
                if input.exposure == .seaCrossingBridge {
                    speed = min(speed, Spec.t8SeaCrossingSpeedCapKmh)
                } else if openAir {
                    speed = min(speed, Spec.t8OpenAirSpeedCapKmh)
                }
                status = .reducedService
                scope = .limitedService
            }
            if input.signalCode >= 9 {
                routeSharePermille = undergroundShare
                let multiplier = input.signalCode == 10
                    ? Spec.t10UndergroundHeadwayMultiplierPermille : Spec.t9UndergroundHeadwayMultiplierPermille
                serviceHeadway = max(serviceHeadway, multiplier)
                if openAir {
                    flags.formUnion([.openAirWithdrawal, .dischargeAtCurrentStation, .proceedToShelter])
                    status = .shelterWithdrawal
                    scope = .withdrawToShelter
                    speed = min(speed, Spec.shelterRunSpeedCapKmh)
                    carriesPassengers = false
                } else {
                    flags.formUnion([.undergroundCoreRetained, .shortFormationShuttle])
                    status = .undergroundCoreOnly
                    scope = .undergroundShuttleOnly
                }
            }
            // Rule 2: black rainstorm and floodgates.
            if input.rainfallMmPerHour >= Spec.blackRainstormMmPerHour {
                flags.insert(.blackRainstorm)
                if input.lowLyingStation && input.stationWaterDepthMm >= Spec.floodAlertDepthMm {
                    flags.insert(.floodgateClosureAdvised)
                }
                serviceHeadway = max(serviceHeadway, Spec.blackRainHeadwayMultiplierPermille)
                if status != .shelterWithdrawal {
                    if input.exposure == .crossHarbourTunnel || (input.exposure == .undergroundTunnel && input.lowLyingStation) {
                        speed = min(speed, Spec.lowLyingTunnelSpeedCapKmh)
                        flags.insert(.lowLyingTunnelSpeedCap)
                    } else if openAir {
                        speed = min(speed, Spec.blackRainOpenAirSpeedCapKmh)
                    }
                    if status == .normal {
                        status = .reducedService
                        scope = .limitedService
                    }
                }
            }
        case .finland:
            // Rule 3: extreme cold, point heaters and snow.
            if input.tempC <= Spec.extremeColdTempC {
                flags.insert(.extremeCold)
                serviceHeadway = max(serviceHeadway, Spec.extremeColdHeadwayMultiplierPermille)
            }
            if openAir {
                let snowOver = input.snowDepthCm > Spec.snowSafetyLimitCm && !input.snowCleared
                let heaterFailed = !input.pointHeaterOperational
                let overwhelmed = input.pointHeaterOperational && input.tempC <= Spec.heaterOverwhelmedTempC && snowOver
                if heaterFailed { flags.insert(.pointHeaterFailed) }
                if overwhelmed { flags.insert(.heaterOverwhelmed) }
                let heaterEffectivelyFailed = heaterFailed || overwhelmed
                if heaterEffectivelyFailed && input.tempC < Spec.pointLockTempC {
                    flags.insert(.pointsLockedMainLine)
                    scope = .mainLineThroughOnly
                    if input.divergingRouteRequested { flags.insert(.divergingRouteRefused) }
                    if input.tempC <= Spec.pointFreezeLimitTempC {
                        flags.insert(.pointsFrozenLimit)
                        speed = min(speed, Spec.frozenPointsSpeedCapKmh)
                    }
                }
                if snowOver {
                    flags.insert(.snowOverSafetyLimit)
                    if input.snowDepthCm >= Spec.snowStandbyLimitCm {
                        flags.insert(.standbyForSnowplow)
                        status = .snowStandby
                        scope = .standbyForSnowplow
                        speed = 0
                        routeSharePermille = 0
                        carriesPassengers = false
                    } else {
                        flags.insert(.snowplowLeads)
                        speed = min(speed, Spec.snowUnclearedSpeedCapKmh)
                    }
                }
            }
            if status == .normal && !flags.isEmpty { status = .winterDegraded }
        }

        let capacity = routeSharePermille * Spec.permilleScale / serviceHeadway
        return HkFiExtremeDecisionResult(
            statusCode: status,
            maxAllowedSpeedKmh: speed,
            serviceScope: scope,
            headwayMultiplierPermille: carriesPassengers ? serviceHeadway : 0,
            undergroundSharePermille: undergroundShare,
            retainedCapacityPermille: capacity,
            flags: HkFiExtremeFlag.allCases.filter { flags.contains($0) }
        )
    }

    /// The result as one line of `key=value` words, without the case id.
    public static func canonicalSummary(for result: HkFiExtremeDecisionResult) -> String {
        let flagText = result.flags.isEmpty ? "-" : result.flags.map(\.rawValue).joined(separator: ",")
        return "status=\(result.statusCode.rawValue) speed=\(result.maxAllowedSpeedKmh) "
            + "scope=\(result.serviceScope.rawValue) headway=\(result.headwayMultiplierPermille) "
            + "underground=\(result.undergroundSharePermille) capacity=\(result.retainedCapacityPermille) flags=\(flagText)"
    }

    /// The input's decision as one line.
    public static func canonicalSummary(for input: HkFiExtremeOpsInput) -> String {
        canonicalSummary(for: evaluate(input))
    }

    /// A worked case's line: its id, then the summary.
    public static func line(for item: HkFiExtremeAuditCase) -> String {
        item.id + " " + canonicalSummary(for: item.input)
    }

    /// The worked cases whose line differs from the registry; empty when all agree.
    public static func auditStandardCases() -> [String] {
        HkFiExtremeOpsSpec.standardAuditCases.compactMap { item in
            let got = line(for: item)
            return got == item.expectedLine ? nil : "\(item.id): expected \(item.expectedLine), got \(got)"
        }
    }
}
