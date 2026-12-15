// The engine of decision 1527 (MULTI-REGION-HOLIDAY-TIMETABLE-MULTIPLIER-SPEC):
// whole-number rules over MultiRegionHolidayMultiplierRegistry. Every
// division rounds as written (`ceilDiv` up, `/` down), so every device and
// tools/holiday-calendar/multi_region_holiday_multiplier_audit.py get the
// same digits.

import Foundation

/// Which cap ends the relief trains, in the order a tie is reported.
enum MultiRegionHolidayBottleneck: String, Sendable, Equatable, Codable, CaseIterable {
    /// Every relief train asked for runs.
    case demandMet
    /// The block headway of the double or single track (checked first: no
    /// spare consist can add a path the signals do not have).
    case blockHeadway
    /// The terminal's turnback and stabling slots.
    case turnbackSlots
    /// The spare consists, the neighbour's loan included.
    case spareConsists
}

/// The service a mode leaves on a line before relief trains.
struct MultiRegionHolidayServicePlan: Sendable, Equatable, Codable {
    let ridershipPermille: Int
    /// Trains the holiday's ridership fills, at the weekday's load.
    let demandTrains: Int
    /// Weekday trains kept (never more than the weekday's, never fewer than
    /// the service floor).
    let plannedTrains: Int
    /// Relief trains asked for: the surplus over the weekday's trains times
    /// the mode's quota.
    let requestedReliefTrains: Int
}

/// What the three caps allow.
struct MultiRegionHolidayReliefDecision: Sendable, Equatable, Codable {
    let effectiveHeadwaySec: Int
    let headwayCap: Int
    let turnbackCap: Int
    let spareCap: Int
    let granted: Int
    let borrowed: Int
    let unmet: Int
    let bottleneck: MultiRegionHolidayBottleneck
}

/// How the service day ends.
struct MultiRegionHolidayCloseVerdict: Sendable, Equatable, Codable {
    /// Service-day minute the last train arrives (1440 and on are after
    /// midnight).
    let closeMinute: Int
    /// Minutes left for track work before the first train.
    let maintenanceWindowMinutes: Int
    /// `regularClose@…`, `lateClose@…(+N)`, `lateCloseCapped@…(+N/W)` or
    /// `overnightLoop@…`.
    let text: String
}

/// The decision 1527 engine.
enum MultiRegionHolidayMultiplierEngine {
    static let formulaVersion = "multi-region-holiday-multiplier-v1"

    private typealias Registry = MultiRegionHolidayMultiplierRegistry

    static func ceilDiv(_ numerator: Int, _ denominator: Int) -> Int {
        (numerator + denominator - 1) / denominator
    }

    // MARK: - 1. Multipliers

    /// Whether the mode can be used in the region.
    static func modeApplies(_ mode: MultiRegionHolidayMode, in region: MultiRegionHolidayRegion) -> Bool {
        guard let rule = Registry.modeRule(mode) else { return false }
        return rule.region == nil || rule.region == region
    }

    /// The service a mode leaves before relief trains.
    static func servicePlan(baseTrains: Int, cell: MultiRegionHolidayCell, quotaPermille: Int) -> MultiRegionHolidayServicePlan {
        let denominator = Registry.constant("permilleDenominator")
        let demand = ceilDiv(baseTrains * cell.ridershipPermille, denominator)
        let floor = ceilDiv(baseTrains * cell.serviceFloorPermille, denominator)
        let planned = min(baseTrains, max(demand, floor))
        let surplus = max(0, demand - baseTrains)
        let requested = ceilDiv(surplus * quotaPermille, denominator)
        return MultiRegionHolidayServicePlan(
            ridershipPermille: cell.ridershipPermille, demandTrains: demand,
            plannedTrains: planned, requestedReliefTrains: requested
        )
    }

    // MARK: - 2. Relief trains and the three caps

    /// The shortest safe headway one way: the signalling's on double track,
    /// never below 120 s; on single track a train each way through the
    /// longest single section and its crossing clearance, never below
    /// 600 s.
    static func effectiveHeadwaySec(_ input: MultiRegionHolidayCaseInput) -> Int {
        switch input.trackKind {
        case .doubleTrack:
            return max(Registry.constant("doubleTrackMinHeadwaySec"), input.signalledHeadwaySec)
        case .singleTrack:
            let critical = input.singleTrackSectionRunSec.max() ?? 0
            let clearance = Registry.constant("singleTrackCrossingClearanceSec")
            return max(Registry.constant("singleTrackMinHeadwaySec"), 2 * (critical + clearance))
        }
    }

    /// Relief trains granted: the least of the request and the three caps.
    static func reliefDecision(_ input: MultiRegionHolidayCaseInput, plannedTrains: Int, requested: Int) -> MultiRegionHolidayReliefDecision {
        let headway = effectiveHeadwaySec(input)
        let headwayCap = max(0, input.windowSec / headway - plannedTrains)
        let turnbackCap = input.terminalTurnbackSlots
        let spareCap = input.spareConsistsAvailable + input.neighborLoanConsists
        let granted = min(requested, headwayCap, turnbackCap, spareCap)
        let bottleneck: MultiRegionHolidayBottleneck
        if granted == requested {
            bottleneck = .demandMet
        } else if granted == headwayCap {
            bottleneck = .blockHeadway
        } else if granted == turnbackCap {
            bottleneck = .turnbackSlots
        } else {
            bottleneck = .spareConsists
        }
        return MultiRegionHolidayReliefDecision(
            effectiveHeadwaySec: headway, headwayCap: headwayCap, turnbackCap: turnbackCap,
            spareCap: spareCap, granted: granted,
            borrowed: max(0, granted - input.spareConsistsAvailable),
            unmet: requested - granted, bottleneck: bottleneck
        )
    }

    // MARK: - 3. Dwell bloat and recovery buffer

    /// Average load of the trains that run, in permille of capacity.
    static func loadPermille(baseTrains: Int, baseLoadPermille: Int, ridershipPermille: Int, trainsRunning: Int) -> Int {
        guard trainsRunning > 0 else { return 0 }
        let denominator = Registry.constant("permilleDenominator")
        return ceilDiv(baseTrains * baseLoadPermille * ridershipPermille, trainsRunning * denominator)
    }

    /// Extra dwell at each station: 0 up to a full train, then 15 s rising
    /// in a straight line to 90 s at 2,200‰ and staying there.
    static func extraDwellSeconds(loadPermille: Int) -> Int {
        let start = Registry.constant("dwellBloatStartPermille")
        guard loadPermille > start else { return 0 }
        let saturation = Registry.constant("dwellBloatSaturationPermille")
        let low = Registry.constant("dwellBloatMinSec")
        let high = Registry.constant("dwellBloatMaxSec")
        return min(high, low + (loadPermille - start) * (high - low) / (saturation - start))
    }

    /// Minutes of recovery buffer the extra dwell needs over the stations
    /// the surge reaches.
    static func recoveryBufferMinutes(extraDwellSec: Int, affectedStops: Int, serviceClass: MultiRegionHolidayServiceClass) -> Int {
        let factor = Registry.classRule(serviceClass)?.recoveryFactorPermille ?? 0
        let perMinute = Registry.constant("secondsPerMinute") * Registry.constant("permilleDenominator")
        return ceilDiv(extraDwellSec * affectedStops * factor, perMinute)
    }

    // MARK: - 4. Close of the service day

    /// `HH:MM` of a service-day minute, hours past 24 kept (25:30).
    static func clock(_ minute: Int) -> String {
        let hours = minute / 60
        let minutes = minute % 60
        return (hours < 10 ? "0" : "") + String(hours) + ":" + (minutes < 10 ? "0" : "") + String(minutes)
    }

    /// When the last train arrives and how much of the night is left for
    /// track work. An overnight loop runs to the first train and leaves
    /// none; otherwise the extension and the recovery buffer delay the last
    /// train, but never into the minimum maintenance window.
    static func closeVerdict(_ input: MultiRegionHolidayCaseInput, rule: MultiRegionHolidayModeRule, bufferMinutes: Int) -> MultiRegionHolidayCloseVerdict {
        let nextFirst = Registry.constant("minutesPerDay") + input.firstTrainMinute
        if rule.overnightPolicy == .overnightLoop {
            return MultiRegionHolidayCloseVerdict(
                closeMinute: nextFirst, maintenanceWindowMinutes: 0,
                text: "overnightLoop@" + clock(nextFirst)
            )
        }
        let extensionMinutes = rule.overnightPolicy == .extendLastTrain ? rule.lastTrainExtensionMinutes : 0
        let wanted = extensionMinutes + bufferMinutes
        let latest = nextFirst - Registry.constant("minimumMaintenanceWindowMinutes")
        let close = min(input.lastTrainMinute + wanted, max(input.lastTrainMinute, latest))
        let applied = close - input.lastTrainMinute
        let text: String
        if wanted == 0 {
            text = "regularClose@" + clock(close)
        } else if applied == wanted {
            text = "lateClose@" + clock(close) + "(+" + String(applied) + ")"
        } else {
            text = "lateCloseCapped@" + clock(close) + "(+" + String(applied) + "/" + String(wanted) + ")"
        }
        return MultiRegionHolidayCloseVerdict(closeMinute: close, maintenanceWindowMinutes: nextFirst - close, text: text)
    }

    // MARK: - Evaluation

    /// The first thing wrong with an input, nil when it can be evaluated.
    static func inputIssue(_ input: MultiRegionHolidayCaseInput) -> String? {
        if input.baseTrains <= 0 { return "baseTrains" }
        if input.windowSec <= 0 { return "windowSec" }
        if input.baseLoadPermille < 0 { return "baseLoadPermille" }
        if input.spareConsistsAvailable < 0 || input.neighborLoanConsists < 0 { return "spareConsists" }
        if input.terminalTurnbackSlots < 0 { return "terminalTurnbackSlots" }
        if input.affectedStops < 0 { return "affectedStops" }
        switch input.trackKind {
        case .doubleTrack:
            if input.signalledHeadwaySec <= 0 || !input.singleTrackSectionRunSec.isEmpty { return "trackKind" }
        case .singleTrack:
            if input.singleTrackSectionRunSec.isEmpty || input.singleTrackSectionRunSec.contains(where: { $0 <= 0 }) {
                return "trackKind"
            }
        }
        let day = Registry.constant("minutesPerDay")
        if input.lastTrainMinute < 0 || input.lastTrainMinute >= 2 * day { return "lastTrainMinute" }
        if input.firstTrainMinute < 0 || input.firstTrainMinute >= day { return "firstTrainMinute" }
        return nil
    }

    /// One evaluation as the standard cases print it.
    static func evaluate(_ input: MultiRegionHolidayCaseInput) -> String {
        let head = input.mode.rawValue + "/" + input.serviceClass.rawValue
        if let issue = inputIssue(input) {
            return "invalidInput(" + issue + ")"
        }
        guard modeApplies(input.mode, in: input.region),
              let rule = Registry.modeRule(input.mode),
              let cell = Registry.cell(input.mode, input.serviceClass)
        else {
            return "regionMismatch(" + input.mode.rawValue + "@" + input.region.rawValue + ")"
        }
        if cell.ridershipPermille == 0 {
            return head + " suspended ridership=0 planned=0 granted=0 close=suspended"
        }
        let plan = servicePlan(baseTrains: input.baseTrains, cell: cell, quotaPermille: rule.reliefQuotaPermille)
        let relief = reliefDecision(input, plannedTrains: plan.plannedTrains, requested: plan.requestedReliefTrains)
        let load = loadPermille(
            baseTrains: input.baseTrains, baseLoadPermille: input.baseLoadPermille,
            ridershipPermille: plan.ridershipPermille, trainsRunning: plan.plannedTrains + relief.granted
        )
        let dwell = extraDwellSeconds(loadPermille: load)
        let buffer = recoveryBufferMinutes(extraDwellSec: dwell, affectedStops: input.affectedStops, serviceClass: input.serviceClass)
        let close = closeVerdict(input, rule: rule, bufferMinutes: buffer)
        let fields: [String] = [
            head,
            "ridership=" + String(plan.ridershipPermille),
            "planned=" + String(plan.plannedTrains),
            "requested=" + String(plan.requestedReliefTrains),
            "granted=" + String(relief.granted),
            "bottleneck=" + relief.bottleneck.rawValue,
            "headwayCap=" + String(relief.headwayCap) + "@" + String(relief.effectiveHeadwaySec) + "s",
            "turnback=" + String(relief.turnbackCap),
            "spare=" + String(input.spareConsistsAvailable) + "+" + String(input.neighborLoanConsists),
            "borrowed=" + String(relief.borrowed),
            "unmet=" + String(relief.unmet),
            "load=" + String(load),
            "dwell=+" + String(dwell) + "s",
            "buffer=" + String(buffer) + "min",
            "close=" + close.text,
            "window=" + String(close.maintenanceWindowMinutes),
        ]
        return fields.joined(separator: " ")
    }

    /// The standard cases whose output differs from the registry, with
    /// what the engine prints.
    static func selfCheck() -> [String] {
        Registry.standardCases.compactMap { standard in
            let actual = evaluate(standard.input)
            return actual == standard.expected ? nil : standard.id + ": " + actual
        }
    }
}
