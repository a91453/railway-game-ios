// Decision 1501 (TRACTION-POWER-NEUTRAL-SECTION-SPEC): the stateless rules
// of ``TractionPowerNeutralSectionSpec``: whether a family of trains can
// draw power from a system and cross a boundary (and if not, exactly what it
// lacks), and whether a train coasting through a neutral section with its
// power off leaves it fast enough not to stall under the dead wire.
//
// Whole-number arithmetic only, in the same steps as
// `tools/japan-corridor/traction_power_neutral_section_audit.py`, so Swift
// and Python give the same answer to every reference case.

/// What keeps a train off a system or a boundary.
public enum TractionBlocker: Hashable, Sendable {
    /// The system's wire is overhead and the train has no pantograph.
    case missingPantograph
    /// The system is a third rail and the train has no collector shoe.
    case missingThirdRailShoe
    /// The system is alternating current and the train has no transformer
    /// (it draws from no alternating supply at all).
    case missingACTransformer
    /// The train takes this voltage of alternating current at the other
    /// frequency only.
    case unsupportedFrequency(hertz: Int)
    /// The train cannot take this voltage.
    case unsupportedVoltage(volts: Int)
    /// There is no wire and the train has no engine of its own.
    case needsSelfPower
    /// No track goes through, whatever the train.
    case boundaryClosed

    /// Its short code, as Python writes it.
    public var code: String {
        switch self {
        case .missingPantograph: "missingPantograph"
        case .missingThirdRailShoe: "missingThirdRailShoe"
        case .missingACTransformer: "missingACTransformer"
        case let .unsupportedFrequency(hertz): "unsupportedFrequency-\(hertz)"
        case let .unsupportedVoltage(volts): "unsupportedVoltage-\(volts)"
        case .needsSelfPower: "needsSelfPower"
        case .boundaryClosed: "boundaryClosed"
        }
    }
}

/// How a train coasting through a section comes out of it.
public struct CoastingResult: Hashable, Sendable {
    /// Its speed as it leaves, in whole km/h (rounded down); 0 if it stalled.
    public let exitKmh: Int
    /// The metre it stopped at, `nil` if it did not.
    public let stalledAtMetre: Int?
}

/// What a train may do at a boundary.
public enum PassageVerdict: Hashable, Sendable {
    /// It cannot run on one side, or no track goes through.
    case blocked([TractionBlocker])
    /// It would enter faster than the line or the train allows.
    case overSpeed(limitKmh: Int)
    /// The ground switches the feed; it keeps power and does not coast.
    case groundSwitched
    /// It runs on its own engine; nothing to switch.
    case selfPowered
    /// It asked for power inside the neutral section: forbidden, the
    /// pantograph would draw an arc across the insulators.
    case poweredInsideNeutralSection
    /// It coasts through and leaves at this speed.
    case clear(exitKmh: Int)
    /// It would stall or leave too slowly; at this entry speed or more it
    /// gets through, so it must speed up before the section.
    case accelerateFirst(requiredEntryKmh: Int)
    /// Even at the fastest it may enter it would not get through: it must
    /// not enter (no low-speed creeping into a dead section).
    case prohibitedLowSpeedEntry(requiredEntryKmh: Int?)
}

/// Decision 1501's stateless rules.
public enum TractionPowerNeutralSectionEngine {
    /// Standard gravity in µm/s², the factor of the per-metre step.
    static let stepFactor: Int64 = 196_133
    /// The fastest entry the search for a required speed tries.
    public static let searchCeilingKmh = 400

    // MARK: Compatibility

    /// What keeps `profile` from drawing power from `system`, in a fixed
    /// order (collector first); empty if it can run there.
    public static func blockers(_ profile: TractionPowerNeutralSectionSpec.TractionProfile,
                                on system: ElectrificationSystem) -> [TractionBlocker] {
        if profile.selfPowered { return [] }
        guard let collector = system.collector else { return [.needsSelfPower] }
        var found: [TractionBlocker] = []
        if !profile.collectors.contains(collector) {
            found.append(collector == .pantograph ? .missingPantograph : .missingThirdRailShoe)
        }
        if !profile.systems.contains(system) {
            if system.current == .ac {
                let ac = profile.systems.filter { $0.current == .ac }
                if ac.isEmpty {
                    found.append(.missingACTransformer)
                } else if ac.contains(where: { $0.volts == system.volts }) {
                    found.append(.unsupportedFrequency(hertz: system.hertz))
                } else {
                    found.append(.unsupportedVoltage(volts: system.volts))
                }
            } else {
                found.append(.unsupportedVoltage(volts: system.volts))
            }
        }
        return found
    }

    /// Whether `profile` can run on `system`.
    public static func canRun(_ profile: TractionPowerNeutralSectionSpec.TractionProfile,
                              on system: ElectrificationSystem) -> Bool {
        blockers(profile, on: system).isEmpty
    }

    /// What keeps `profile` from crossing `boundary` either way: side A's
    /// blockers, then side B's not already listed, then
    /// ``TractionBlocker/boundaryClosed`` where no track goes through.
    public static func crossingBlockers(_ profile: TractionPowerNeutralSectionSpec.TractionProfile,
                                        _ boundary: TractionPowerNeutralSectionSpec.BoundarySection) -> [TractionBlocker] {
        var found = blockers(profile, on: boundary.sideA)
        for blocker in blockers(profile, on: boundary.sideB) where !found.contains(blocker) {
            found.append(blocker)
        }
        if boundary.passage == .notPassable { found.append(.boundaryClosed) }
        return found
    }

    // MARK: Coasting

    /// The floor of the square root of a non-negative number.
    public static func isqrt(_ value: Int64) -> Int64 {
        precondition(value >= 0, "isqrt of a negative number")
        if value < 2 { return value }
        var x = value
        // Decision 1596 (REVIEW-L55 P3-9): half of `x` rounded up, as
        // `(x + 1) / 2` but without overflowing at `Int64.max`.
        var y = x / 2 + x % 2
        while y < x {
            x = y
            y = (x + value / x) / 2
        }
        return x
    }

    /// The square of `kmh` in (mm/s)², rounded down.
    static func speedSquared(kmh: Int) -> Int64 {
        Int64(kmh) * Int64(kmh) * 25_000_000 / 324
    }

    /// `speedSquared` back to whole km/h, rounded down.
    static func kmh(speedSquared: Int64) -> Int {
        Int(isqrt(speedSquared * 324 / 25_000_000))
    }

    /// Coasts `metres` metres from `entryKmh` up a grade of
    /// `gradeTenthsPermille` (negative downhill), a metre at a time: each
    /// metre takes away `2·g·(grade + resistance)` of the speed's square,
    /// divided by the rotating-mass factor.
    public static func coast(entryKmh: Int, metres: Int, gradeTenthsPermille: Int,
                             resistance: TractionPowerNeutralSectionSpec.RunningResistance,
                             rotatingMassPercent: Int) -> CoastingResult {
        var v2 = speedSquared(kmh: max(0, entryKmh))
        if metres <= 0 { return CoastingResult(exitKmh: max(0, entryKmh), stalledAtMetre: nil) }
        let divisor = Int64(100 * rotatingMassPercent)
        for metre in 1...metres {
            let v = Int64(kmh(speedSquared: v2))
            let resistanceMilli = Int64(resistance.a) + Int64(resistance.b) * v + Int64(resistance.c) * v * v / 100
            let total = Int64(gradeTenthsPermille) * 100 + resistanceMilli
            v2 -= total * stepFactor / divisor
            if v2 <= 0 { return CoastingResult(exitKmh: 0, stalledAtMetre: metre) }
        }
        return CoastingResult(exitKmh: kmh(speedSquared: v2), stalledAtMetre: nil)
    }

    /// The coasting distance at `boundary`: its dead wire and the train's
    /// own length, since its last pantograph must clear it too.
    public static func coastingMetres(_ profile: TractionPowerNeutralSectionSpec.TractionProfile,
                                      _ boundary: TractionPowerNeutralSectionSpec.BoundarySection) -> Int {
        boundary.neutralSectionMetres + profile.lengthMetres
    }

    /// The grade the train meets going from side A, or from side B.
    public static func grade(_ boundary: TractionPowerNeutralSectionSpec.BoundarySection, fromSideA: Bool) -> Int {
        fromSideA ? boundary.gradeTenthsPermille : -boundary.gradeTenthsPermille
    }

    /// Whether coasting from `entryKmh` up `grade` gets through and leaves
    /// at least at the boundary's minimum exit speed.
    public static func passes(_ profile: TractionPowerNeutralSectionSpec.TractionProfile,
                              _ boundary: TractionPowerNeutralSectionSpec.BoundarySection,
                              grade: Int, entryKmh: Int) -> Bool {
        let result = coast(entryKmh: entryKmh, metres: coastingMetres(profile, boundary), gradeTenthsPermille: grade,
                           resistance: profile.resistance, rotatingMassPercent: profile.rotatingMassPercent)
        return result.stalledAtMetre == nil && result.exitKmh >= boundary.minimumExitKmh
    }

    /// The slowest whole km/h a coasting train may enter at up `grade` and
    /// still get through, `nil` if not even ``searchCeilingKmh`` does.
    public static func minimumEntryKmh(_ profile: TractionPowerNeutralSectionSpec.TractionProfile,
                                       _ boundary: TractionPowerNeutralSectionSpec.BoundarySection,
                                       grade: Int) -> Int? {
        if !passes(profile, boundary, grade: grade, entryKmh: searchCeilingKmh) { return nil }
        var low = 0
        var high = searchCeilingKmh
        while low < high {
            let middle = (low + high) / 2
            if passes(profile, boundary, grade: grade, entryKmh: middle) {
                high = middle
            } else {
                low = middle + 1
            }
        }
        return low
    }

    /// ``minimumEntryKmh(_:_:grade:)`` at the boundary's own grade, entering
    /// from side A or B.
    public static func minimumEntryKmh(_ profile: TractionPowerNeutralSectionSpec.TractionProfile,
                                       _ boundary: TractionPowerNeutralSectionSpec.BoundarySection,
                                       fromSideA: Bool) -> Int? {
        minimumEntryKmh(profile, boundary, grade: grade(boundary, fromSideA: fromSideA))
    }

    /// The fastest the train may enter: the line's limit or its own.
    public static func entryLimitKmh(_ profile: TractionPowerNeutralSectionSpec.TractionProfile,
                                     _ boundary: TractionPowerNeutralSectionSpec.BoundarySection) -> Int {
        min(boundary.lineSpeedKmh, profile.maxKmh)
    }

    // MARK: The verdict

    /// What `profile` may do at `boundary`, entering from side A or B at
    /// `entryKmh`, with power asked for inside the section or not.
    /// `gradeOverride` replaces the grade the train meets (tenths of a per
    /// mille, positive uphill) for a what-if; `nil` uses the boundary's.
    public static func assess(_ profile: TractionPowerNeutralSectionSpec.TractionProfile,
                              _ boundary: TractionPowerNeutralSectionSpec.BoundarySection,
                              fromSideA: Bool, entryKmh: Int, poweredInside: Bool,
                              gradeOverride: Int? = nil) -> PassageVerdict {
        let blockers = crossingBlockers(profile, boundary)
        if !blockers.isEmpty { return .blocked(blockers) }
        switch boundary.passage {
        case .notPassable:
            return .blocked([.boundaryClosed])
        case .selfPoweredOnly:
            return .selfPowered
        case .groundSwitchedChangeover, .driverNotchOff, .automaticOnboard:
            if profile.selfPowered { return .selfPowered }
            let limit = entryLimitKmh(profile, boundary)
            if entryKmh > limit { return .overSpeed(limitKmh: limit) }
            if boundary.passage == .groundSwitchedChangeover { return .groundSwitched }
            if poweredInside { return .poweredInsideNeutralSection }
            let metGrade = gradeOverride ?? grade(boundary, fromSideA: fromSideA)
            let result = coast(entryKmh: entryKmh, metres: coastingMetres(profile, boundary), gradeTenthsPermille: metGrade,
                               resistance: profile.resistance, rotatingMassPercent: profile.rotatingMassPercent)
            if result.stalledAtMetre == nil, result.exitKmh >= boundary.minimumExitKmh {
                return .clear(exitKmh: result.exitKmh)
            }
            let required = minimumEntryKmh(profile, boundary, grade: metGrade)
            if let required, required <= limit { return .accelerateFirst(requiredEntryKmh: required) }
            return .prohibitedLowSpeedEntry(requiredEntryKmh: required)
        }
    }

    /// A verdict's short code, as Python writes it and the reference cases
    /// hold it.
    public static func verdictCode(_ verdict: PassageVerdict) -> String {
        switch verdict {
        case let .blocked(blockers): "blocked:" + blockers.map(\.code).joined(separator: ",")
        case let .overSpeed(limit): "overspeed:\(limit)"
        case .groundSwitched: "groundSwitched"
        case .selfPowered: "selfPowered"
        case .poweredInsideNeutralSection: "powered"
        case let .clear(exit): "clear:\(exit)"
        case let .accelerateFirst(required): "accelerate:\(required)"
        case let .prohibitedLowSpeedEntry(required): "prohibited:" + (required.map(String.init) ?? "none")
        }
    }
}
