import Foundation

// MARK: - Decision 1562: the tonnage-rating and siding-gate engine

/// Decision 1562: pure integer arithmetic over ``FreightTonnageRegistry``.
///
/// Order of a judgement (``evaluate(_:catalog:)``):
///
/// 1. Look up and validate every id; gauges and regions must agree.
/// 2. Equivalent ruling grade = steepest grade + curve factor / radius
///    (rounded up), permille.
/// 3. Rated trailing tons = floor(tractive effort / resistance of one tonne)
///    minus the locomotive's own mass; the resistance of one tonne is the
///    Davis-style basic term plus 9 806 650 micronewton per permille.
/// 4. Adhesion: floor(rated * permille / 1000); a helper adds its own.
/// 5. Axle load (lead, helper, wagon), then the rating: single, helper,
///    split at a yard, or refuse.
/// 6. The siding gate: axle load, length, buffer margin, propelling speed,
///    yard-entry speed, then the level-crossing closure.
enum RailFreightShuntingEngine {
    private typealias Registry = FreightTonnageRegistry

    // MARK: - Physics

    /// Curve factor of a gauge (game default).
    static func curveFactor(_ gauge: FreightTonnageGauge) -> Int {
        switch gauge {
        case .narrow762: Registry.curveFactorNarrow762
        case .cape1067: Registry.curveFactorCape1067
        case .standard1435: Registry.curveFactorStandard1435
        case .broad1524: Registry.curveFactorBroad1524
        }
    }

    /// Equivalent grade of the sharpest curve, permille, rounded up.
    static func curveEquivalentPermille(gauge: FreightTonnageGauge, radiusM: Int) throws -> Int {
        guard radiusM >= Registry.curveRadiusFloorM else {
            throw RailFreightShuntingError.invalidCorridor("radius \(radiusM) below floor")
        }
        let factor = curveFactor(gauge)
        return (factor + radiusM - 1) / radiusM
    }

    /// Steepest grade plus the equivalent grade of the sharpest curve.
    static func equivalentGradePermille(_ corridor: FreightTonnageCorridor) throws -> Int {
        guard corridor.maxGradePermille >= 0, corridor.maxGradePermille <= Registry.gradeCeilingPermille else {
            throw RailFreightShuntingError.invalidCorridor(corridor.id)
        }
        return corridor.maxGradePermille + (try curveEquivalentPermille(gauge: corridor.gauge, radiusM: corridor.minCurveRadiusM))
    }

    /// Davis-style basic resistance of one tonne at a speed, millinewton.
    static func basicResistanceMilliNewtonPerTonne(speedKmh: Int) -> Int {
        Registry.davisAMilliNewtonPerTonne
            + Registry.davisBMilliNewtonPerTonnePerKmh * speedKmh
            + Registry.davisCMilliNewtonPerTonnePerKmhSquared * speedKmh * speedKmh
    }

    /// Resistance of one tonne on the equivalent grade at a speed, micronewton.
    static func resistanceMicroNewtonPerTonne(equivalentGradePermille: Int, speedKmh: Int) -> Int {
        basicResistanceMilliNewtonPerTonne(speedKmh: speedKmh) * Registry.microNewtonPerMilliNewton
            + equivalentGradePermille * Registry.gravityMicroNewtonPerTonnePerPermille
    }

    /// Heaviest whole train (locomotive + wagons) the effort can hold, tons.
    static func maxTrainTons(tractiveEffortKN: Int, equivalentGradePermille: Int, speedKmh: Int) -> Int {
        let effort = tractiveEffortKN * Registry.microNewtonPerKiloNewton
        return effort / resistanceMicroNewtonPerTonne(equivalentGradePermille: equivalentGradePermille, speedKmh: speedKmh)
    }

    /// Trailing tons one locomotive may take on dry rail: train minus itself.
    static func ratedTrailingTons(_ locomotive: FreightTonnageLocomotive, equivalentGradePermille: Int, speedKmh: Int) -> Int {
        let train = maxTrainTons(
            tractiveEffortKN: locomotive.tractiveEffortKN, equivalentGradePermille: equivalentGradePermille, speedKmh: speedKmh
        )
        return max(0, train - locomotive.massTons)
    }

    /// The rating on a reduced-adhesion rail, floored.
    static func adhesionAdjusted(_ tons: Int, adhesionPermille: Int) -> Int {
        tons * adhesionPermille / Registry.permilleWhole
    }

    static func adhesionPermille(_ weather: FreightTonnageWeather) -> Int {
        switch weather {
        case .dry: Registry.adhesionDryPermille
        case .typhoonRain: Registry.adhesionTyphoonRainPermille
        case .arcticSnowIce: Registry.adhesionArcticSnowIcePermille
        }
    }

    static func bufferMarginM(_ cargo: FreightTonnageCargoClass) -> Int {
        switch cargo {
        case .hazardous: Registry.bufferMarginHazardousM
        case .cementBulk, .aggregate, .timber, .ore: Registry.bufferMarginBulkM
        case .container: Registry.bufferMarginContainerM
        }
    }

    /// Gross tons spread over the axles stay within the limit (kilograms).
    static func axleWithinLimit(grossTons: Int, axles: Int, limitKg: Int) -> Bool {
        grossTons * Registry.kilogramsPerTonne <= axles * limitKg
    }

    /// Seconds a movement of `lengthM` at `speedKmh` keeps a crossing of
    /// `widthM` closed, rounded up; 0 when there is no crossing.
    static func crossingOccupancySeconds(lengthM: Int, widthM: Int, speedKmh: Int) -> Int {
        guard widthM > 0 else { return 0 }
        let numerator = (lengthM + widthM) * Registry.secondsPerHour
        let denominator = speedKmh * Registry.metresPerKilometre
        return (numerator + denominator - 1) / denominator
    }

    // MARK: - Validation

    private static func validate(_ locomotive: FreightTonnageLocomotive) throws {
        guard locomotive.massTons > 0, locomotive.axles > 0, locomotive.lengthM > 0,
              locomotive.tractiveEffortKN > 0, locomotive.tractiveEffortKN <= Registry.tractiveEffortCeilingKN
        else { throw RailFreightShuntingError.invalidLocomotive(locomotive.id) }
    }

    private static func validate(_ wagon: FreightTonnageWagon) throws {
        guard wagon.axles > 0, wagon.tareTons > 0, wagon.payloadCapacityTons >= 0, wagon.lengthM > 0 else {
            throw RailFreightShuntingError.invalidWagon(wagon.id)
        }
    }

    private static func validate(_ corridor: FreightTonnageCorridor) throws {
        guard corridor.rulingSpeedKmh > 0, corridor.rulingSpeedKmh <= Registry.speedCeilingKmh, corridor.axleLoadLimitKg > 0 else {
            throw RailFreightShuntingError.invalidCorridor(corridor.id)
        }
    }

    private static func validate(_ siding: RailFreightShuntingSiding) throws {
        guard siding.effectiveLengthM > 0, siding.axleLoadLimitKg > 0, siding.levelCrossingWidthM >= 0 else {
            throw RailFreightShuntingError.invalidSiding(siding.id)
        }
    }

    private static func validate(_ request: FreightTonnageRequest, wagon: FreightTonnageWagon) throws {
        guard request.wagonCount > 0, request.wagonCount <= Registry.wagonCountCeiling else {
            throw RailFreightShuntingError.invalidRequest("wagonCount \(request.wagonCount)")
        }
        guard request.payloadTonsPerWagon >= 0, request.payloadTonsPerWagon <= wagon.payloadCapacityTons else {
            throw RailFreightShuntingError.invalidRequest("payload \(request.payloadTonsPerWagon)")
        }
        guard request.pushSpeedKmh > 0, request.pushSpeedKmh <= Registry.speedCeilingKmh,
              request.yardEntrySpeedKmh > 0, request.yardEntrySpeedKmh <= Registry.speedCeilingKmh
        else { throw RailFreightShuntingError.invalidRequest("speed") }
    }

    // MARK: - Judgement

    /// The whole judgement of one request.
    static func evaluate(_ request: FreightTonnageRequest, catalog: FreightTonnageCatalog = .standard) throws -> FreightTonnageResult {
        guard let corridor = catalog.corridors.first(where: { item in item.id == request.corridorId }) else {
            throw RailFreightShuntingError.unknownCorridor(request.corridorId)
        }
        guard let lead = catalog.locomotives.first(where: { item in item.id == request.leadLocomotiveId }) else {
            throw RailFreightShuntingError.unknownLocomotive(request.leadLocomotiveId)
        }
        guard let wagon = catalog.wagons.first(where: { item in item.id == request.wagonId }) else {
            throw RailFreightShuntingError.unknownWagon(request.wagonId)
        }
        guard let siding = catalog.sidings.first(where: { item in item.id == request.sidingId }) else {
            throw RailFreightShuntingError.unknownSiding(request.sidingId)
        }
        var helper: FreightTonnageLocomotive?
        if let helperId = corridor.helperLocomotiveId {
            guard let found = catalog.locomotives.first(where: { item in item.id == helperId }) else {
                throw RailFreightShuntingError.unknownLocomotive(helperId)
            }
            helper = found
        }
        try validate(corridor)
        try validate(lead)
        if let helper { try validate(helper) }
        try validate(wagon)
        try validate(siding)
        try validate(request, wagon: wagon)
        for gauge in [lead.gauge, wagon.gauge, siding.gauge, helper?.gauge ?? corridor.gauge] where gauge != corridor.gauge {
            throw RailFreightShuntingError.gaugeMismatch(corridor.id)
        }
        guard siding.region == corridor.region else {
            throw RailFreightShuntingError.regionMismatch(siding.id)
        }

        let grade = try equivalentGradePermille(corridor)
        let speed = corridor.rulingSpeedKmh
        let adhesion = adhesionPermille(request.weather)
        let ratedSingle = ratedTrailingTons(lead, equivalentGradePermille: grade, speedKmh: speed)
        let effectiveSingle = adhesionAdjusted(ratedSingle, adhesionPermille: adhesion)
        var combined = effectiveSingle
        if let helper {
            combined += adhesionAdjusted(ratedTrailingTons(helper, equivalentGradePermille: grade, speedKmh: speed), adhesionPermille: adhesion)
        }
        let wagonGross = wagon.tareTons + request.payloadTonsPerWagon
        let trailing = wagonGross * request.wagonCount

        let limit = corridor.axleLoadLimitKg
        var axle = FreightTonnageAxleCheck.ok
        if !axleWithinLimit(grossTons: lead.massTons, axles: lead.axles, limitKg: limit) {
            axle = .lead
        } else if let helper, !axleWithinLimit(grossTons: helper.massTons, axles: helper.axles, limitKg: limit) {
            axle = .helper
        } else if !axleWithinLimit(grossTons: wagonGross, axles: wagon.axles, limitKg: limit) {
            axle = .wagon
        }

        let verdict: FreightTonnageVerdict
        var usedHelper: String?
        var parts = 1
        if axle != .ok {
            verdict = .axleLoadExceeded
            parts = 0
        } else if trailing <= effectiveSingle {
            verdict = .singleLocoWithinRating
        } else if let helper, trailing <= combined {
            verdict = .requireBankingHelper
            usedHelper = helper.id
        } else if corridor.splitAllowed {
            let partRating = helper == nil ? effectiveSingle : combined
            let wagonsPerPart = partRating / wagonGross
            if wagonsPerPart == 0 {
                verdict = .overRatingRejected
                parts = 0
            } else {
                verdict = .splitConsistRequired
                usedHelper = helper?.id
                parts = (request.wagonCount + wagonsPerPart - 1) / wagonsPerPart
            }
        } else {
            verdict = .overRatingRejected
            parts = 0
        }

        var lengthM = 0
        var shunting = RailFreightShuntingVerdict.notReached
        var crossingSeconds = 0
        var cuts = 0
        var work = 0
        if parts > 0 {
            let partWagons = (request.wagonCount + parts - 1) / parts
            lengthM = lead.lengthM + partWagons * wagon.lengthM
            crossingSeconds = crossingOccupancySeconds(lengthM: lengthM, widthM: siding.levelCrossingWidthM, speedKmh: request.pushSpeedKmh)
            cuts = 1
            if usedHelper != nil {
                work += Registry.helperAttachSeconds + Registry.helperDetachSeconds
            }
            work += (parts - 1) * Registry.splitPartExtraSeconds
            if !axleWithinLimit(grossTons: lead.massTons, axles: lead.axles, limitKg: siding.axleLoadLimitKg)
                || !axleWithinLimit(grossTons: wagonGross, axles: wagon.axles, limitKg: siding.axleLoadLimitKg) {
                shunting = .sidingAxleLoadExceeded
            } else if lengthM > siding.effectiveLengthM {
                shunting = .consistTooLongForSiding
            } else if lengthM + bufferMarginM(wagon.cargo) > siding.effectiveLengthM {
                shunting = .bufferStopMarginShort
            } else if request.pushSpeedKmh > Registry.maxPushShuntSpeedKmh {
                shunting = .pushSpeedTooHigh
            } else if request.yardEntrySpeedKmh > Registry.maxYardEntrySpeedKmh {
                shunting = .yardEntrySpeedTooHigh
            } else if crossingSeconds > Registry.crossingOccupancyLimitSeconds {
                shunting = .crossingCutRequired
                cuts = (crossingSeconds + Registry.crossingOccupancyLimitSeconds - 1) / Registry.crossingOccupancyLimitSeconds
            } else {
                shunting = .clear
            }
            if shunting == .clear || shunting == .crossingCutRequired {
                work += Registry.sidingSpotSeconds + (cuts - 1) * Registry.crossingCutExtraSeconds
            }
        }

        return FreightTonnageResult(
            region: corridor.region, corridorId: corridor.id, leadLocomotiveId: lead.id, weather: request.weather,
            equivalentGradePermille: grade, ratedSingleTons: ratedSingle, adhesionPermille: adhesion,
            effectiveSingleTons: effectiveSingle, combinedTons: combined, trailingTons: trailing, axleCheck: axle,
            verdict: verdict, helperLocomotiveId: usedHelper, parts: parts, sidingId: siding.id, consistLengthM: lengthM,
            shunting: shunting, crossingOccupancySeconds: crossingSeconds, crossingCuts: cuts, shuntingWorkSeconds: work
        )
    }

    // MARK: - Reference lines

    /// The canonical one-line form of a result.
    static func canonicalLine(id: String, result: FreightTonnageResult) -> String {
        [
            id,
            "region=\(result.region.rawValue)",
            "corridor=\(result.corridorId)",
            "lead=\(result.leadLocomotiveId)",
            "weather=\(result.weather.rawValue)",
            "equivGrade=\(result.equivalentGradePermille)",
            "ratedSingle=\(result.ratedSingleTons)",
            "adhesion=\(result.adhesionPermille)",
            "effectiveSingle=\(result.effectiveSingleTons)",
            "combined=\(result.combinedTons)",
            "trailing=\(result.trailingTons)",
            "axle=\(result.axleCheck.rawValue)",
            "verdict=\(result.verdict.rawValue)",
            "helper=\(result.helperLocomotiveId ?? "none")",
            "parts=\(result.parts)",
            "siding=\(result.sidingId)",
            "lengthM=\(result.consistLengthM)",
            "shunt=\(result.shunting.rawValue)",
            "crossingSec=\(result.crossingOccupancySeconds)",
            "cuts=\(result.crossingCuts)",
            "workSec=\(result.shuntingWorkSeconds)",
        ].joined(separator: " ")
    }

    /// The 16 reference cases computed now, in registry order.
    static func referenceLines() throws -> [String] {
        try Registry.standardAuditCases.map { item in
            canonicalLine(id: item.id, result: try evaluate(item.request))
        }
    }

    /// The 16 lines the registry pins.
    static func expectedReferenceLines() -> [String] {
        Registry.standardAuditCases.map(\.expectedLine)
    }

    /// One audited case: what the registry pins and what the engine computes.
    struct AuditOutcome: Sendable, Equatable, Hashable {
        let id: String
        let expected: String
        let actual: String
        var passed: Bool { expected == actual }
    }

    /// Every reference case recomputed; an evaluation error becomes the
    /// actual line `error <description>`.
    static func auditStandardCases() -> [AuditOutcome] {
        Registry.standardAuditCases.map { item in
            let actual: String
            do {
                actual = canonicalLine(id: item.id, result: try evaluate(item.request))
            } catch {
                actual = "error \(error)"
            }
            return AuditOutcome(id: item.id, expected: item.expectedLine, actual: actual)
        }
    }
}
