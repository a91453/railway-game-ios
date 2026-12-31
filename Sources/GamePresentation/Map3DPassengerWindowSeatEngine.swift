import Foundation

// Decision 2064: pure-presentation integer and fixed-point passenger window-seat
// engine. All core rules operate solely on 64-bit integers (`Int` / `UInt64`)
// with truncation toward zero, matching the Kotlin twin bit for bit on every
// input. Boundary sanitizers at the bottom guard floating-point (`NaN` / `±Inf`
// / out-of-range) values before converting into the integer domain and expose
// finite parameters ready for `Map3DFollow.Pose.Window`.

/// Derived car-body seating profile for a train consist.
public struct Map3DSeatLayoutProfile: Sendable, Equatable, Codable {
    public let layout: Map3DPassengerSeatLayout
    public let rowFormat: Map3DSeatRowFormat
    public let clampedCarCount: Int
    public let clampedCarLengthMm: Int
    public let clampedCarWidthMm: Int
    public let clampedCarGapMm: Int
    public let baysPerSide: Int
    public let seatsPerCar: Int
    public let totalWindowSeats: Int
    public let leftColumnLabel: String
    public let rightColumnLabel: String
    public let trainLengthMm: Int
    public let windowAcrossMm: Int
    public let seatLateralOffsetMm: Int
    public let wasInputClamped: Bool
}

/// Scenic hints in both travel-relative and physical car-side frames.
public struct Map3DScenicHintsResult: Sendable, Equatable, Codable {
    public let travelLeft: Map3DScenicWindowHint
    public let travelRight: Map3DScenicWindowHint
    public let carLeft: Map3DScenicWindowHint
    public let carRight: Map3DScenicWindowHint
}

/// One legal window seat slot inside a car.
public struct Map3DWindowSeatSlot: Sendable, Equatable, Codable {
    public let carIndex: Int
    public let bayIndex: Int
    public let side: Map3DWindowSide
    public let effectiveWindowSide: Map3DWindowSide
    public let seatCode: String
    public let isOccupied: Bool
    public let facing: Map3DSeatFacing
    public let scenicHint: Map3DScenicWindowHint
    public let recommendationScore: Int
    public let localSeatMm: Map3DCarLocalPointMm
    public let localEyeMm: Map3DCarLocalPointMm
}

/// All window seats of one car with deterministic occupancy and best vacant pick.
public struct Map3DCarSeatMap: Sendable, Equatable, Codable {
    public let carIndex: Int
    public let travelCarIndex: Int
    public let baysPerSide: Int
    public let effectiveLoadPermille: Int
    public let leftOccupiedCount: Int
    public let rightOccupiedCount: Int
    public let leftVacantCount: Int
    public let rightVacantCount: Int
    public let leftOccupiedMaskHex: String
    public let rightOccupiedMaskHex: String
    public let leftScenicHint: Map3DScenicWindowHint
    public let rightScenicHint: Map3DScenicWindowHint
    public let seats: [Map3DWindowSeatSlot]
    public let recommendedVacant: Map3DWindowSeatSlot
}

/// Resolved window-seat camera eye pose in car-local, train-relative and 3D world frames.
public struct Map3DWindowEyePoseOutput: Sendable, Equatable, Codable {
    public let clampedSelection: Map3DPassengerWindowSeatSelection
    public let travelCarIndex: Int
    public let effectiveWindowSide: Map3DWindowSide
    public let seatCode: String
    public let facing: Map3DSeatFacing
    public let scenicHint: Map3DScenicWindowHint
    public let isSelectedOccupied: Bool
    public let fallbackVacantSelection: Map3DPassengerWindowSeatSelection
    public let poseSource: Map3DSeatPoseSource
    public let inTunnel: Bool
    public let aheadOfTrainMiddleMm: Int
    public let aheadOfCarCenterMm: Int
    public let acrossMm: Int
    public let eyeHeightMm: Int
    public let lookDownDecideg: Int
    public let carHeadingDecideg: Int
    public let lookHeadingDecideg: Int
    public let localSeatMm: Map3DCarLocalPointMm
    public let localEyeMm: Map3DCarLocalPointMm
    public let worldSeatMm: Map3DPointMm
    public let worldEyeMm: Map3DPointMm
    public let wasSelectionClamped: Bool
}

/// Combined output of a full window-seat query.
public struct Map3DPassengerWindowSeatResult: Sendable, Equatable, Codable {
    public let profile: Map3DSeatLayoutProfile
    public let scenicHints: Map3DScenicHintsResult
    public let carMap: Map3DCarSeatMap
    public let pose: Map3DWindowEyePoseOutput
}

/// Finite metre/radian parameters ready to construct `Map3DFollow.Pose.Window`.
public struct Map3DWindowPoseFloatParams: Sendable, Equatable {
    public let acrossMetres: Double
    public let heightMetres: Double
    public let lookDownRadians: Double
    public let aheadOfTrainMiddleMetres: Double
    public let aheadOfCarCenterMetres: Double
    public let isLeftWindow: Bool
}

/// Decision 2064's engine.
public enum Map3DPassengerWindowSeatEngine {
    private typealias Spec = Map3DPassengerWindowSeatRegistry

    private static let fnv1a64OffsetBasis: UInt64 = 0xcbf2_9ce4_8422_2325
    private static let fnv1a64Prime: UInt64 = 0x0000_0100_0000_01b3
    private static let splitMixMul1: UInt64 = 0xbf58_476d_1ce4_e5b9
    private static let splitMixMul2: UInt64 = 0x94d0_49bb_1331_11eb

    // MARK: Deterministic hashing & pure integer math

    public static func fnv1a64(_ text: String) -> UInt64 {
        var hash = fnv1a64OffsetBasis
        for byte in text.utf8 {
            hash = (hash ^ UInt64(byte)) &* fnv1a64Prime
        }
        return hash
    }

    private static func mixUInt64(_ seed: UInt64, _ value: UInt64) -> UInt64 {
        var hash = seed
        var shift: UInt64 = 0
        while shift < 64 {
            let byte = (value >> shift) & 0xff
            hash = (hash ^ byte) &* fnv1a64Prime
            shift += 8
        }
        return hash
    }

    /// Deterministic 64-bit hash for one window seat slot at a given stop sequence.
    public static func seatOccupancyHash(
        trainSeed: UInt64,
        stopSequenceIndex: Int,
        carIndex: Int,
        bayIndex: Int,
        side: Map3DWindowSide
    ) -> UInt64 {
        var h = fnv1a64OffsetBasis
        h = mixUInt64(h, trainSeed)
        h = mixUInt64(h, UInt64(max(0, stopSequenceIndex)))
        h = mixUInt64(h, UInt64(max(0, carIndex)))
        h = mixUInt64(h, UInt64(max(0, bayIndex)))
        h = mixUInt64(h, side == .left ? 0 : 1)
        h ^= h >> 30
        h = h &* splitMixMul1
        h ^= h >> 27
        h = h &* splitMixMul2
        h ^= h >> 31
        return h
    }

    /// Exact integer square root `floor(sqrt(value))` for `value >= 0`; `0` for `value <= 0`.
    public static func isqrt64(_ value: Int) -> Int {
        guard value > 0 else { return 0 }
        let shift = (64 - value.leadingZeroBitCount + 1) / 2
        var x = 1 << shift
        while true {
            let next = (x + value / x) >> 1
            if next >= x { return x }
            x = next
        }
    }

    /// Heading normalized into `0 ..< 3_600` decidegrees, safe for all `Int` values.
    public static func normalizeHeading(_ decideg: Int) -> Int {
        let rest = decideg % Spec.fullCircleDecideg
        return rest < 0 ? rest + Spec.fullCircleDecideg : rest
    }

    /// Relative bearing normalized into `-1_799 ... 1_800` decidegrees, safe for all `Int` values.
    public static func normalizeSignedBearing(_ decideg: Int) -> Int {
        let normalized = normalizeHeading(decideg)
        return normalized > Spec.halfCircleDecideg ? normalized - Spec.fullCircleDecideg : normalized
    }

    private static func sinQuarterMillionths(_ decideg: Int) -> Int {
        let clamped = min(max(decideg, 0), Spec.quarterCircleDecideg)
        let deg = clamped / 10
        if deg >= 90 { return Spec.fixedUnitScale }
        let rem = clamped % 10
        let s0 = Spec.sinMillionths[deg]
        let s1 = Spec.sinMillionths[deg + 1]
        return s0 + (s1 - s0) * rem / 10
    }

    /// Pure-integer `(sin, cos)` scaled by `1_000_000` for any heading in decidegrees.
    public static func sinCosMillionths(_ headingDecideg: Int) -> (sin: Int, cos: Int) {
        let h = normalizeHeading(headingDecideg)
        if h < Spec.quarterCircleDecideg {
            return (sinQuarterMillionths(h), sinQuarterMillionths(Spec.quarterCircleDecideg - h))
        }
        if h < Spec.halfCircleDecideg {
            return (sinQuarterMillionths(Spec.halfCircleDecideg - h), -sinQuarterMillionths(h - Spec.quarterCircleDecideg))
        }
        if h < 3 * Spec.quarterCircleDecideg {
            return (-sinQuarterMillionths(h - Spec.halfCircleDecideg), -sinQuarterMillionths(3 * Spec.quarterCircleDecideg - h))
        }
        return (-sinQuarterMillionths(Spec.fullCircleDecideg - h), sinQuarterMillionths(h - 3 * Spec.quarterCircleDecideg))
    }

    private static func atanOctantDecideg(minor: Int, major: Int) -> Int {
        let ratio = minor * Spec.fixedUnitScale / major
        var lo = 0
        var hi = 45
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if Spec.tanMillionths[mid] <= ratio {
                lo = mid
            } else {
                hi = mid - 1
            }
        }
        if lo >= 45 { return 450 }
        let t0 = Spec.tanMillionths[lo]
        let t1 = Spec.tanMillionths[lo + 1]
        let span = t1 - t0
        let tenths = ((ratio - t0) * 10 + span / 2) / span
        return min(450, lo * 10 + tenths)
    }

    /// Clockwise heading from north `(0, -1)` in `0 ..< 3_600` decidegrees for vector `(dx, dz)`.
    public static func atan2HeadingDecideg(dx: Int, dz: Int) -> Int {
        if dx == 0 && dz == 0 { return 0 }
        var sx = dx
        var sz = dz
        let safeLimit = 1_000_000_000
        while sx < -safeLimit || sx > safeLimit || sz < -safeLimit || sz > safeLimit {
            sx /= 2
            sz /= 2
        }
        let ax = sx < 0 ? -sx : sx
        let az = sz < 0 ? -sz : sz
        if ax == 0 && az == 0 { return 0 }
        let octant = ax <= az ? atanOctantDecideg(minor: ax, major: az) : Spec.quarterCircleDecideg - atanOctantDecideg(minor: az, major: ax)
        if sx >= 0 && sz <= 0 {
            return octant % Spec.fullCircleDecideg
        }
        if sx >= 0 && sz > 0 {
            return (Spec.halfCircleDecideg - octant) % Spec.fullCircleDecideg
        }
        if sx < 0 && sz > 0 {
            return (Spec.halfCircleDecideg + octant) % Spec.fullCircleDecideg
        }
        return (Spec.fullCircleDecideg - octant) % Spec.fullCircleDecideg
    }

    // MARK: Rule 1, layout & seat derivation

    public static func rowFormat(for layout: Map3DPassengerSeatLayout, carWidthMm: Int) -> Map3DSeatRowFormat {
        switch layout {
        case .commuterLongitudinal:
            return .longitudinalBench
        case .regionalTransverse:
            return .transverse2x2
        case .expressReserved:
            return carWidthMm >= Spec.wideBodyWidthThresholdMm ? .reserved3x2 : .reserved2x2
        }
    }

    public static func columnLabels(for format: Map3DSeatRowFormat) -> (left: String, right: String) {
        switch format {
        case .longitudinalBench: ("L", "R")
        case .transverse2x2, .reserved2x2: ("A", "D")
        case .reserved3x2: ("A", "E")
        }
    }

    public static func seatCode(rowFormat: Map3DSeatRowFormat, bayIndex: Int, side: Map3DWindowSide) -> String {
        let clampedBay = max(0, bayIndex)
        let labels = columnLabels(for: rowFormat)
        let column = side == .left ? labels.left : labels.right
        if rowFormat == .longitudinalBench {
            return "\(column)\(clampedBay + 1)"
        }
        return "\(clampedBay + 1)\(column)"
    }

    public static func baysPerSide(layout: Map3DPassengerSeatLayout, carLengthMm: Int) -> Int {
        let clampedLength = min(max(carLengthMm, Spec.minCarLengthMm), Spec.maxCarLengthMm)
        let usable = max(0, clampedLength - 2 * Spec.endVestibuleMm(for: layout))
        let raw = usable / Spec.bayPitchMm(for: layout)
        return min(max(raw, Spec.minBaysPerSide(for: layout)), Spec.maxBaysPerSide(for: layout))
    }

    /// Physical longitudinal offset from the car's own midpoint (`+` toward car #1 end, mm).
    public static func bayLocalLongitudinalMm(
        layout: Map3DPassengerSeatLayout,
        carLengthMm: Int,
        bayCount: Int,
        bayIndex: Int
    ) -> Int {
        let clampedLength = min(max(carLengthMm, Spec.minCarLengthMm), Spec.maxCarLengthMm)
        let count = max(1, bayCount)
        if count <= 1 { return 0 }
        let clampedBay = min(max(bayIndex, 0), count - 1)
        let usableHalf = max(0, clampedLength / 2 - Spec.endClearanceGuardMm)
        let pitch = Spec.bayPitchMm(for: layout)
        let naturalHalfSpan = (count - 1) * pitch / 2
        let numerator = (count - 1) - 2 * clampedBay
        if naturalHalfSpan <= usableHalf {
            return numerator * pitch / 2
        }
        return numerator * usableHalf / (count - 1)
    }

    public static func seatFacing(
        layout: Map3DPassengerSeatLayout,
        bayIndex: Int,
        isReversed: Bool,
        seatsAlignedToTravel: Bool
    ) -> Map3DSeatFacing {
        switch layout {
        case .commuterLongitudinal:
            return .sideFacing
        case .regionalTransverse:
            if seatsAlignedToTravel { return .forwardFacing }
            let facesCarFront = (max(0, bayIndex) % 2) == 0
            return facesCarFront != isReversed ? .forwardFacing : .backwardFacing
        case .expressReserved:
            if seatsAlignedToTravel { return .forwardFacing }
            return isReversed ? .backwardFacing : .forwardFacing
        }
    }

    public static func layoutProfile(_ input: Map3DSeatLayoutInput) -> Map3DSeatLayoutProfile {
        let clampedCars = min(max(input.carCount, Spec.minCarCount), Spec.maxCarCount)
        let clampedLength = min(max(input.carLengthMm, Spec.minCarLengthMm), Spec.maxCarLengthMm)
        let clampedWidth = min(max(input.carWidthMm, Spec.minCarWidthMm), Spec.maxCarWidthMm)
        let clampedGap = min(max(input.carGapMm, Spec.minCarGapMm), Spec.maxCarGapMm)
        let wasClamped = clampedCars != input.carCount
            || clampedLength != input.carLengthMm
            || clampedWidth != input.carWidthMm
            || clampedGap != input.carGapMm
        let format = rowFormat(for: input.layout, carWidthMm: clampedWidth)
        let labels = columnLabels(for: format)
        let bays = baysPerSide(layout: input.layout, carLengthMm: clampedLength)
        let seatsPerCar = bays * 2
        let trainLength = clampedCars * clampedLength + (clampedCars - 1) * clampedGap
        let across = clampedWidth / 2 + Spec.windowBodyClearanceMm
        let seatLat = max(0, clampedWidth / 2 - Spec.seatWallInsetMm)
        return Map3DSeatLayoutProfile(
            layout: input.layout,
            rowFormat: format,
            clampedCarCount: clampedCars,
            clampedCarLengthMm: clampedLength,
            clampedCarWidthMm: clampedWidth,
            clampedCarGapMm: clampedGap,
            baysPerSide: bays,
            seatsPerCar: seatsPerCar,
            totalWindowSeats: seatsPerCar * clampedCars,
            leftColumnLabel: labels.left,
            rightColumnLabel: labels.right,
            trainLengthMm: trainLength,
            windowAcrossMm: across,
            seatLateralOffsetMm: seatLat,
            wasInputClamped: wasClamped
        )
    }

    // MARK: Rule 2, deterministic occupancy with 90% cap & >= 1 vacant seat per side

    public static func clampLoadPermille(_ rawPermille: Int) -> Int {
        min(max(rawPermille, 0), Spec.permilleScale)
    }

    public static func effectiveLoadPermille(_ rawPermille: Int) -> Int {
        min(Spec.maxOccupancyPermille, clampLoadPermille(rawPermille))
    }

    /// Overflow-safe conversion from onboard passengers & rated capacity into capped occupancy permille.
    public static func effectiveLoadPermille(onboardPassengers: Int, ratedCapacity: Int) -> Int {
        if onboardPassengers <= 0 { return 0 }
        if ratedCapacity <= 0 || onboardPassengers >= ratedCapacity { return Spec.maxOccupancyPermille }
        let safeThreshold = Int.max / Spec.permilleScale
        let raw: Int
        if onboardPassengers <= safeThreshold {
            raw = onboardPassengers * Spec.permilleScale / ratedCapacity
        } else {
            let scaledOnboard = onboardPassengers / Spec.permilleScale
            let scaledCapacity = max(1, ratedCapacity / Spec.permilleScale)
            raw = scaledOnboard * Spec.permilleScale / scaledCapacity
        }
        return min(Spec.maxOccupancyPermille, raw)
    }

    /// Computes occupied flags for one side of one car. Guarantees `occupiedCount <= floor(bayCount * 900 / 1000)`
    /// and `bayCount - occupiedCount >= 1` for every `bayCount >= 1`.
    public static func sideOccupancyFlags(
        trainSeed: UInt64,
        stopSequenceIndex: Int,
        carIndex: Int,
        bayCount: Int,
        side: Map3DWindowSide,
        loadPermille: Int
    ) -> [Bool] {
        let count = max(1, bayCount)
        let effLoad = effectiveLoadPermille(loadPermille)
        if effLoad <= 0 { return Array(repeating: false, count: count) }
        let maxOccupiedByCap = count * Spec.maxOccupancyPermille / Spec.permilleScale
        let maxOccupied = max(0, min(count - Spec.minVacantSeatsPerSide, maxOccupiedByCap))
        if maxOccupied <= 0 { return Array(repeating: false, count: count) }

        var hashes: [UInt64] = []
        var rolls: [Int] = []
        hashes.reserveCapacity(count)
        rolls.reserveCapacity(count)
        for bay in 0 ..< count {
            let h = seatOccupancyHash(
                trainSeed: trainSeed,
                stopSequenceIndex: stopSequenceIndex,
                carIndex: carIndex,
                bayIndex: bay,
                side: side
            )
            hashes.append(h)
            rolls.append(Int(h % UInt64(Spec.permilleScale)))
        }

        // Order all bays deterministically by (roll, hash, bayIndex) ascending so occupancy
        // is strictly monotonic with loadPermille and never exceeds maxOccupied.
        let ranked = (0 ..< count).sorted { a, b in
            if rolls[a] != rolls[b] { return rolls[a] < rolls[b] }
            if hashes[a] != hashes[b] { return hashes[a] < hashes[b] }
            return a < b
        }
        var flags = Array(repeating: false, count: count)
        for (rank, bay) in ranked.enumerated() where rank < maxOccupied {
            if rolls[bay] < effLoad {
                flags[bay] = true
            }
        }
        return flags
    }

    public static func occupancyBitmask(_ flags: [Bool]) -> Int {
        var mask = 0
        for (index, occupied) in flags.enumerated() where occupied && index < 62 {
            mask |= (1 << index)
        }
        return mask
    }

    // MARK: Rule 3, scenic window hints & seat recommendation scoring

    private static func singleSideScenicHint(
        waterPermille: Int,
        oppositeWaterPermille: Int,
        hasSunset: Bool
    ) -> Map3DScenicWindowHint {
        let isOcean = waterPermille >= Spec.oceanMinWaterSharePermille
            && oppositeWaterPermille <= Spec.oceanMaxOppositeWaterSharePermille
            && (waterPermille - oppositeWaterPermille) >= Spec.oceanMinLeadPermille
        switch (isOcean, hasSunset) {
        case (true, true): return .oceanAndSunset
        case (true, false): return .ocean
        case (false, true): return .sunset
        case (false, false): return .none
        }
    }

    public static func evaluateScenicHints(_ input: Map3DScenicHintInput) -> Map3DScenicHintsResult {
        let leftWater = clampLoadPermille(input.leftWaterSharePermille)
        let rightWater = clampLoadPermille(input.rightWaterSharePermille)

        var leftSunset = false
        var rightSunset = false
        if let elevation = input.sunElevationDecideg,
           let bearingRaw = input.sunRelativeBearingDecideg,
           elevation >= Spec.sunsetMinElevationDecideg,
           elevation <= Spec.sunsetMaxElevationDecideg {
            let bearing = normalizeSignedBearing(bearingRaw)
            let absBearing = bearing < 0 ? -bearing : bearing
            if absBearing >= Spec.sunsetMinAbsBearingDecideg && absBearing <= Spec.sunsetMaxAbsBearingDecideg {
                if bearing < 0 {
                    leftSunset = true
                } else {
                    rightSunset = true
                }
            }
        }

        let travelLeft = singleSideScenicHint(
            waterPermille: leftWater,
            oppositeWaterPermille: rightWater,
            hasSunset: leftSunset
        )
        let travelRight = singleSideScenicHint(
            waterPermille: rightWater,
            oppositeWaterPermille: leftWater,
            hasSunset: rightSunset
        )
        return Map3DScenicHintsResult(
            travelLeft: travelLeft,
            travelRight: travelRight,
            carLeft: input.isReversed ? travelRight : travelLeft,
            carRight: input.isReversed ? travelLeft : travelRight
        )
    }

    public static func recommendationScore(
        scenicHint: Map3DScenicWindowHint,
        facing: Map3DSeatFacing,
        bayIndex: Int,
        bayCount: Int
    ) -> Int {
        var score = 0
        switch scenicHint {
        case .none: break
        case .ocean: score += Spec.oceanBonusScore
        case .sunset: score += Spec.sunsetBonusScore
        case .oceanAndSunset: score += Spec.oceanBonusScore + Spec.sunsetBonusScore
        }
        switch facing {
        case .forwardFacing: score += Spec.forwardFacingBonusScore
        case .sideFacing: score += Spec.sideFacingBonusScore
        case .backwardFacing: score += Spec.backwardFacingBonusScore
        }
        let count = max(1, bayCount)
        let clampedBay = min(max(bayIndex, 0), count - 1)
        let distFromMid = 2 * clampedBay - (count - 1)
        let absDist = distFromMid < 0 ? -distFromMid : distFromMid
        let midBonus = max(0, Spec.midCarMaxBonusScore - absDist * Spec.midCarDecayStepScore)
        return score + midBonus
    }

    public static func buildCarSeatMap(
        trainSeed: UInt64,
        stopSequenceIndex: Int,
        profile: Map3DSeatLayoutProfile,
        carIndex: Int,
        loadPermille: Int,
        isReversed: Bool,
        seatsAlignedToTravel: Bool,
        scenicHints: Map3DScenicHintsResult
    ) -> Map3DCarSeatMap {
        let clampedCar = min(max(carIndex, 0), profile.clampedCarCount - 1)
        let travelCar = isReversed ? (profile.clampedCarCount - 1 - clampedCar) : clampedCar
        let bays = profile.baysPerSide
        let effLoad = effectiveLoadPermille(loadPermille)

        let leftFlags = sideOccupancyFlags(
            trainSeed: trainSeed,
            stopSequenceIndex: stopSequenceIndex,
            carIndex: clampedCar,
            bayCount: bays,
            side: .left,
            loadPermille: loadPermille
        )
        let rightFlags = sideOccupancyFlags(
            trainSeed: trainSeed,
            stopSequenceIndex: stopSequenceIndex,
            carIndex: clampedCar,
            bayCount: bays,
            side: .right,
            loadPermille: loadPermille
        )

        var seats: [Map3DWindowSeatSlot] = []
        seats.reserveCapacity(bays * 2)
        for bay in 0 ..< bays {
            let localLong = bayLocalLongitudinalMm(
                layout: profile.layout,
                carLengthMm: profile.clampedCarLengthMm,
                bayCount: bays,
                bayIndex: bay
            )
            let facing = seatFacing(
                layout: profile.layout,
                bayIndex: bay,
                isReversed: isReversed,
                seatsAlignedToTravel: seatsAlignedToTravel
            )
            for side in Map3DWindowSide.allCases {
                let occupied = side == .left ? leftFlags[bay] : rightFlags[bay]
                let effSide = isReversed ? side.opposite : side
                let hint = side == .left ? scenicHints.carLeft : scenicHints.carRight
                let code = seatCode(rowFormat: profile.rowFormat, bayIndex: bay, side: side)
                let score = recommendationScore(scenicHint: hint, facing: facing, bayIndex: bay, bayCount: bays)
                let sideSign = side == .left ? 1 : -1
                let localSeat = Map3DCarLocalPointMm(
                    longitudinalMm: localLong,
                    lateralMm: sideSign * profile.seatLateralOffsetMm,
                    verticalMm: Spec.seatInteriorHeightMm
                )
                let localEye = Map3DCarLocalPointMm(
                    longitudinalMm: localLong,
                    lateralMm: sideSign * profile.windowAcrossMm,
                    verticalMm: Spec.defaultWindowEyeHeightMm
                )
                seats.append(Map3DWindowSeatSlot(
                    carIndex: clampedCar,
                    bayIndex: bay,
                    side: side,
                    effectiveWindowSide: effSide,
                    seatCode: code,
                    isOccupied: occupied,
                    facing: facing,
                    scenicHint: hint,
                    recommendationScore: score,
                    localSeatMm: localSeat,
                    localEyeMm: localEye
                ))
            }
        }

        // Guaranteed non-empty because every car has >= 1 vacant seat on each side.
        var best = seats[0]
        var foundVacant = false
        for slot in seats where !slot.isOccupied {
            if !foundVacant {
                best = slot
                foundVacant = true
                continue
            }
            if slot.recommendationScore != best.recommendationScore {
                if slot.recommendationScore > best.recommendationScore { best = slot }
            } else if slot.effectiveWindowSide != best.effectiveWindowSide {
                if slot.effectiveWindowSide == .left { best = slot }
            } else if slot.bayIndex < best.bayIndex {
                best = slot
            }
        }

        let leftOcc = leftFlags.filter { $0 }.count
        let rightOcc = rightFlags.filter { $0 }.count
        return Map3DCarSeatMap(
            carIndex: clampedCar,
            travelCarIndex: travelCar,
            baysPerSide: bays,
            effectiveLoadPermille: effLoad,
            leftOccupiedCount: leftOcc,
            rightOccupiedCount: rightOcc,
            leftVacantCount: bays - leftOcc,
            rightVacantCount: bays - rightOcc,
            leftOccupiedMaskHex: String(occupancyBitmask(leftFlags), radix: 16),
            rightOccupiedMaskHex: String(occupancyBitmask(rightFlags), radix: 16),
            leftScenicHint: scenicHints.carLeft,
            rightScenicHint: scenicHints.carRight,
            seats: seats,
            recommendedVacant: best
        )
    }

    public static func evaluateOccupancy(_ input: Map3DSeatOccupancyInput) -> Map3DCarSeatMap {
        let profile = layoutProfile(.init(
            layout: input.layout,
            carCount: input.carCount,
            carLengthMm: input.carLengthMm,
            carWidthMm: input.carWidthMm,
            carGapMm: Spec.defaultCarGapMm,
            isReversed: input.isReversed,
            seatsAlignedToTravel: input.seatsAlignedToTravel
        ))
        let neutralHints = Map3DScenicHintsResult(travelLeft: .none, travelRight: .none, carLeft: .none, carRight: .none)
        return buildCarSeatMap(
            trainSeed: input.trainSeed,
            stopSequenceIndex: input.stopSequenceIndex,
            profile: profile,
            carIndex: input.carIndex,
            loadPermille: input.loadPermille,
            isReversed: input.isReversed,
            seatsAlignedToTravel: input.seatsAlignedToTravel,
            scenicHints: neutralHints
        )
    }

    // MARK: Rule 4, local + world coordinate resolution & pose output

    private static func isCoordInRange(_ value: Int) -> Bool {
        value >= -Spec.maxWorldCoordMm && value <= Spec.maxWorldCoordMm
    }

    private static func clampWorldCoord(_ value: Int) -> Int {
        min(max(value, -Spec.maxWorldCoordMm), Spec.maxWorldCoordMm)
    }

    private static func isValidSegment(_ seg: Map3DCarSegmentMm) -> Bool {
        guard isCoordInRange(seg.frontXMm), isCoordInRange(seg.frontYMm), isCoordInRange(seg.frontZMm),
              isCoordInRange(seg.backXMm), isCoordInRange(seg.backYMm), isCoordInRange(seg.backZMm) else {
            return false
        }
        let dx = seg.frontXMm - seg.backXMm
        let dy = seg.frontYMm - seg.backYMm
        let dz = seg.frontZMm - seg.backZMm
        let absDx = dx < 0 ? -dx : dx
        let absDy = dy < 0 ? -dy : dy
        let absDz = dz < 0 ? -dz : dz
        if absDx > Spec.maxValidSegmentLengthMm || absDy > Spec.maxValidSegmentLengthMm || absDz > Spec.maxValidSegmentLengthMm {
            return false
        }
        let horizSq = dx * dx + dz * dz
        let minSq = Spec.minValidSegmentLengthMm * Spec.minValidSegmentLengthMm
        return horizSq >= minSq
    }

    private static func nearestVacantOnSameSide(
        in carMap: Map3DCarSeatMap,
        targetBay: Int,
        side: Map3DWindowSide
    ) -> Map3DPassengerWindowSeatSelection {
        var bestBay = targetBay
        var bestDist = Int.max
        for slot in carMap.seats where slot.side == side && !slot.isOccupied {
            let diff = slot.bayIndex - targetBay
            let dist = diff < 0 ? -diff : diff
            if dist < bestDist || (dist == bestDist && slot.bayIndex < bestBay) {
                bestDist = dist
                bestBay = slot.bayIndex
            }
        }
        return Map3DPassengerWindowSeatSelection(carIndex: carMap.carIndex, bayIndex: bestBay, side: side)
    }

    public static func resolve(_ input: Map3DPassengerWindowSeatInput) -> Map3DPassengerWindowSeatResult {
        let profile = layoutProfile(.init(
            layout: input.layout,
            carCount: input.carCount,
            carLengthMm: input.carLengthMm,
            carWidthMm: input.carWidthMm,
            carGapMm: input.carGapMm,
            isReversed: input.isReversed,
            seatsAlignedToTravel: input.seatsAlignedToTravel
        ))
        let scenicHints = evaluateScenicHints(.init(
            leftWaterSharePermille: input.leftWaterSharePermille,
            rightWaterSharePermille: input.rightWaterSharePermille,
            sunElevationDecideg: input.sunElevationDecideg,
            sunRelativeBearingDecideg: input.sunRelativeBearingDecideg,
            isReversed: input.isReversed
        ))
        let clampedCar = min(max(input.selection.carIndex, 0), profile.clampedCarCount - 1)
        let clampedBay = min(max(input.selection.bayIndex, 0), profile.baysPerSide - 1)
        let wasSelectionClamped = clampedCar != input.selection.carIndex || clampedBay != input.selection.bayIndex
        let clampedSelection = Map3DPassengerWindowSeatSelection(
            carIndex: clampedCar,
            bayIndex: clampedBay,
            side: input.selection.side
        )

        let carMap = buildCarSeatMap(
            trainSeed: input.trainSeed,
            stopSequenceIndex: input.stopSequenceIndex,
            profile: profile,
            carIndex: clampedCar,
            loadPermille: input.loadPermille,
            isReversed: input.isReversed,
            seatsAlignedToTravel: input.seatsAlignedToTravel,
            scenicHints: scenicHints
        )

        let slotIndex = clampedBay * 2 + (clampedSelection.side == .left ? 0 : 1)
        let slot = carMap.seats[slotIndex]
        let fallbackVacant = slot.isOccupied
            ? nearestVacantOnSameSide(in: carMap, targetBay: clampedBay, side: clampedSelection.side)
            : clampedSelection

        let aheadOfCarCenter = input.isReversed ? -slot.localSeatMm.longitudinalMm : slot.localSeatMm.longitudinalMm
        let carPitch = profile.clampedCarLengthMm + profile.clampedCarGapMm
        let carCenterAheadOfTrainMiddle = ((profile.clampedCarCount - 1) - 2 * carMap.travelCarIndex) * carPitch / 2
        let rawAheadOfTrainMiddle = carCenterAheadOfTrainMiddle + aheadOfCarCenter
        let maxTrainAhead = max(0, profile.trainLengthMm / 2 - Spec.endClearanceGuardMm)
        let aheadOfTrainMiddle = min(max(rawAheadOfTrainMiddle, -maxTrainAhead), maxTrainAhead)

        let poseSource: Map3DSeatPoseSource
        let inTunnel: Bool
        let anchorX: Int
        let anchorY: Int
        let anchorZ: Int
        let fwdX: Int
        let fwdY: Int
        let fwdZ: Int
        let leftX: Int
        let leftZ: Int
        let alongMm: Int
        let carHeadingDecideg: Int

        if carMap.travelCarIndex < input.carSegments.count && isValidSegment(input.carSegments[carMap.travelCarIndex]) {
            let seg = input.carSegments[carMap.travelCarIndex]
            poseSource = .carSegment
            inTunnel = seg.inTunnel
            let dx = seg.frontXMm - seg.backXMm
            let dy = seg.frontYMm - seg.backYMm
            let dz = seg.frontZMm - seg.backZMm
            anchorX = seg.backXMm + dx / 2
            anchorY = seg.backYMm + dy / 2
            anchorZ = seg.backZMm + dz / 2
            let hLen = isqrt64(dx * dx + dz * dz)
            let segLen = isqrt64(dx * dx + dy * dy + dz * dz)
            fwdX = dx * Spec.fixedUnitScale / segLen
            fwdY = dy * Spec.fixedUnitScale / segLen
            fwdZ = dz * Spec.fixedUnitScale / segLen
            leftX = dz * Spec.fixedUnitScale / hLen
            leftZ = -dx * Spec.fixedUnitScale / hLen
            alongMm = aheadOfCarCenter
            carHeadingDecideg = atan2HeadingDecideg(dx: dx, dz: dz)
        } else {
            poseSource = .trainMiddleFallback
            inTunnel = input.fallbackInTunnel
            anchorX = clampWorldCoord(input.fallbackTrainMiddleMm.xMm)
            anchorY = clampWorldCoord(input.fallbackTrainMiddleMm.yMm)
            anchorZ = clampWorldCoord(input.fallbackTrainMiddleMm.zMm)
            carHeadingDecideg = normalizeHeading(input.fallbackHeadingDecideg)
            let trig = sinCosMillionths(carHeadingDecideg)
            fwdX = trig.sin
            fwdY = 0
            fwdZ = -trig.cos
            leftX = -trig.cos
            leftZ = -trig.sin
            alongMm = aheadOfTrainMiddle
        }

        let lateralSign = slot.effectiveWindowSide == .left ? 1 : -1
        let outX = leftX * lateralSign
        let outZ = leftZ * lateralSign
        let lookHeadingDecideg = normalizeHeading(
            carHeadingDecideg + (slot.effectiveWindowSide == .left ? 3 * Spec.quarterCircleDecideg : Spec.quarterCircleDecideg)
        )

        let worldSeat = Map3DPointMm(
            xMm: anchorX + (fwdX * alongMm + outX * profile.seatLateralOffsetMm) / Spec.fixedUnitScale,
            yMm: anchorY + (fwdY * alongMm) / Spec.fixedUnitScale + Spec.seatInteriorHeightMm,
            zMm: anchorZ + (fwdZ * alongMm + outZ * profile.seatLateralOffsetMm) / Spec.fixedUnitScale
        )
        let worldEye = Map3DPointMm(
            xMm: anchorX + (fwdX * alongMm + outX * profile.windowAcrossMm) / Spec.fixedUnitScale,
            yMm: anchorY + (fwdY * alongMm) / Spec.fixedUnitScale + Spec.defaultWindowEyeHeightMm,
            zMm: anchorZ + (fwdZ * alongMm + outZ * profile.windowAcrossMm) / Spec.fixedUnitScale
        )

        let pose = Map3DWindowEyePoseOutput(
            clampedSelection: clampedSelection,
            travelCarIndex: carMap.travelCarIndex,
            effectiveWindowSide: slot.effectiveWindowSide,
            seatCode: slot.seatCode,
            facing: slot.facing,
            scenicHint: slot.scenicHint,
            isSelectedOccupied: slot.isOccupied,
            fallbackVacantSelection: fallbackVacant,
            poseSource: poseSource,
            inTunnel: inTunnel,
            aheadOfTrainMiddleMm: aheadOfTrainMiddle,
            aheadOfCarCenterMm: aheadOfCarCenter,
            acrossMm: profile.windowAcrossMm,
            eyeHeightMm: Spec.defaultWindowEyeHeightMm,
            lookDownDecideg: Spec.defaultWindowLookDownDecideg,
            carHeadingDecideg: carHeadingDecideg,
            lookHeadingDecideg: lookHeadingDecideg,
            localSeatMm: slot.localSeatMm,
            localEyeMm: slot.localEyeMm,
            worldSeatMm: worldSeat,
            worldEyeMm: worldEye,
            wasSelectionClamped: wasSelectionClamped
        )

        return Map3DPassengerWindowSeatResult(
            profile: profile,
            scenicHints: scenicHints,
            carMap: carMap,
            pose: pose
        )
    }

    // MARK: Accessibility & player-facing summary text

    public static func accessibilitySummary(slot: Map3DWindowSeatSlot, locale: Map3DSeatTextLocale) -> String {
        let carNumber = slot.carIndex + 1
        switch locale {
        case .zhHant:
            let sideText = slot.effectiveWindowSide == .left ? "左窗" : "右窗"
            let faceText: String = switch slot.facing {
            case .forwardFacing: "順向"
            case .backwardFacing: "逆向"
            case .sideFacing: "長條椅"
            }
            let statusText = slot.isOccupied ? "已入座" : "空位"
            let hintText: String? = switch slot.scenicHint {
            case .none: nil
            case .ocean: "靠海"
            case .sunset: "夕陽"
            case .oceanAndSunset: "靠海夕陽"
            }
            var parts = ["第 \(carNumber) 節", sideText, slot.seatCode, faceText]
            if let hintText { parts.append(hintText) }
            parts.append(statusText)
            return parts.joined(separator: "・")
        case .en:
            let sideText = slot.effectiveWindowSide == .left ? "Left Window" : "Right Window"
            let faceText: String = switch slot.facing {
            case .forwardFacing: "Forward"
            case .backwardFacing: "Backward"
            case .sideFacing: "Bench"
            }
            let statusText = slot.isOccupied ? "Occupied" : "Available"
            let hintText: String? = switch slot.scenicHint {
            case .none: nil
            case .ocean: "Ocean"
            case .sunset: "Sunset"
            case .oceanAndSunset: "Ocean & Sunset"
            }
            var parts = ["Car \(carNumber)", sideText, slot.seatCode, faceText]
            if let hintText { parts.append(hintText) }
            parts.append(statusText)
            return parts.joined(separator: " · ")
        case .ja:
            let sideText = slot.effectiveWindowSide == .left ? "左窓" : "右窓"
            let faceText: String = switch slot.facing {
            case .forwardFacing: "進行方向"
            case .backwardFacing: "逆向き"
            case .sideFacing: "ロングシート"
            }
            let statusText = slot.isOccupied ? "着席中" : "空席"
            let hintText: String? = switch slot.scenicHint {
            case .none: nil
            case .ocean: "海側"
            case .sunset: "夕日"
            case .oceanAndSunset: "海と夕日"
            }
            var parts = ["\(carNumber)号車", sideText, slot.seatCode, faceText]
            if let hintText { parts.append(hintText) }
            parts.append(statusText)
            return parts.joined(separator: "・")
        }
    }

    // MARK: Worked cases & parity lines

    public static func line(for item: Map3DPassengerWindowSeatCase) -> String {
        switch item.input {
        case .layout(let input):
            let r = layoutProfile(input)
            return "\(item.id) layout kind=\(r.layout.rawValue) fmt=\(r.rowFormat.rawValue) "
                + "cars=\(r.clampedCarCount) len=\(r.clampedCarLengthMm) wid=\(r.clampedCarWidthMm) "
                + "gap=\(r.clampedCarGapMm) bays=\(r.baysPerSide) seats=\(r.seatsPerCar) "
                + "total=\(r.totalWindowSeats) cols=\(r.leftColumnLabel)/\(r.rightColumnLabel) "
                + "trainLen=\(r.trainLengthMm) across=\(r.windowAcrossMm) seatLat=\(r.seatLateralOffsetMm) "
                + "clamped=\(r.wasInputClamped)"
        case .occupancy(let input):
            let m = evaluateOccupancy(input)
            return "\(item.id) occupancy car=\(m.carIndex) travelCar=\(m.travelCarIndex) bays=\(m.baysPerSide) "
                + "effLoad=\(m.effectiveLoadPermille) occ=\(m.leftOccupiedCount),\(m.rightOccupiedCount) "
                + "vac=\(m.leftVacantCount),\(m.rightVacantCount) mask=\(m.leftOccupiedMaskHex),\(m.rightOccupiedMaskHex) "
                + "rec=\(m.recommendedVacant.seatCode)"
        case .scenic(let input):
            let r = evaluateScenicHints(input)
            return "\(item.id) scenic travel=\(r.travelLeft.rawValue),\(r.travelRight.rawValue) "
                + "car=\(r.carLeft.rawValue),\(r.carRight.rawValue) rev=\(input.isReversed)"
        case .pose(let input):
            let r = resolve(input)
            let p = r.pose
            return "\(item.id) pose sel=\(p.clampedSelection.carIndex):\(p.clampedSelection.bayIndex):\(p.clampedSelection.side.rawValue) "
                + "travelCar=\(p.travelCarIndex) winSide=\(p.effectiveWindowSide.rawValue) code=\(p.seatCode) "
                + "face=\(p.facing.rawValue) hint=\(p.scenicHint.rawValue) occ=\(p.isSelectedOccupied) "
                + "fb=\(p.fallbackVacantSelection.bayIndex):\(p.fallbackVacantSelection.side.rawValue) "
                + "rec=\(r.carMap.recommendedVacant.seatCode) src=\(p.poseSource.rawValue) tun=\(p.inTunnel) "
                + "aheadTrain=\(p.aheadOfTrainMiddleMm) aheadCar=\(p.aheadOfCarCenterMm) across=\(p.acrossMm) "
                + "eyeH=\(p.eyeHeightMm) lookDown=\(p.lookDownDecideg) carHdg=\(p.carHeadingDecideg) "
                + "lookHdg=\(p.lookHeadingDecideg) locSeat=\(p.localSeatMm.longitudinalMm),\(p.localSeatMm.lateralMm),\(p.localSeatMm.verticalMm) "
                + "wSeat=\(p.worldSeatMm.xMm),\(p.worldSeatMm.yMm),\(p.worldSeatMm.zMm) "
                + "wEye=\(p.worldEyeMm.xMm),\(p.worldEyeMm.yMm),\(p.worldEyeMm.zMm) clamped=\(p.wasSelectionClamped)"
        }
    }

    public static func allLines() -> [String] {
        Spec.cases.map(line(for:))
    }

    public static func mismatches() -> [String] {
        Spec.cases.compactMap { item in
            let computed = line(for: item)
            return computed == item.expectedLine ? nil : "\(item.expectedLine) / \(computed)"
        }
    }

    // MARK: Floating-point boundary sanitizers (NaN / ±Infinity / extreme guard)

    private static func roundHalfAwayFromZero(_ value: Double) -> Int {
        value >= 0 ? Int(floor(value + 0.5)) : Int(ceil(value - 0.5))
    }

    /// Converts finite metres into clamped integer millimetres; non-finite (`NaN`, `±Inf`) returns `fallbackMm`.
    public static func sanitizeMetresToMm(
        _ metres: Double,
        fallbackMm: Int,
        minMm: Int = -Map3DPassengerWindowSeatRegistry.maxWorldCoordMm,
        maxMm: Int = Map3DPassengerWindowSeatRegistry.maxWorldCoordMm
    ) -> Int {
        let lo = min(minMm, maxMm)
        let hi = max(minMm, maxMm)
        let safeFallback = min(max(fallbackMm, lo), hi)
        guard metres.isFinite else { return safeFallback }
        let safeMetreLimit = 9_000_000_000_000.0
        if metres <= -safeMetreLimit { return lo }
        if metres >= safeMetreLimit { return hi }
        let scaled = metres * Double(Spec.mmPerMetre)
        let loBound = Double(max(lo, -9_000_000_000_000_000))
        let hiBound = Double(min(hi, 9_000_000_000_000_000))
        if scaled <= loBound { return lo }
        if scaled >= hiBound { return hi }
        return min(max(roundHalfAwayFromZero(scaled), lo), hi)
    }

    /// Converts finite degrees into decidegrees; non-finite (`NaN`, `±Inf`) returns `fallbackDecideg`.
    public static func sanitizeDegreesToDecideg(_ degrees: Double, fallbackDecideg: Int = 0) -> Int {
        guard degrees.isFinite else { return fallbackDecideg }
        let wrapped = degrees.truncatingRemainder(dividingBy: 360.0)
        let scaled = wrapped * 10.0
        guard scaled.isFinite else { return fallbackDecideg }
        return roundHalfAwayFromZero(scaled)
    }

    /// Converts finite ratio in `0...1` into integer permille `0...1_000`; non-finite returns `0`.
    public static func sanitizeRatioToPermille(_ ratio: Double) -> Int {
        guard ratio.isFinite else { return 0 }
        let clamped = min(max(ratio, 0.0), 1.0)
        return min(max(roundHalfAwayFromZero(clamped * Double(Spec.permilleScale)), 0), Spec.permilleScale)
    }

    /// Sanitizes a 3D car segment given in metres; returns `nil` if any coordinate is non-finite or out of world bounds.
    public static func sanitizeSegment(
        frontXMetres: Double,
        frontYMetres: Double,
        frontZMetres: Double,
        backXMetres: Double,
        backYMetres: Double,
        backZMetres: Double,
        inTunnel: Bool
    ) -> Map3DCarSegmentMm? {
        let coords = [frontXMetres, frontYMetres, frontZMetres, backXMetres, backYMetres, backZMetres]
        let limitMetres = Double(Spec.maxWorldCoordMm / Spec.mmPerMetre)
        for value in coords {
            if !value.isFinite || value < -limitMetres || value > limitMetres { return nil }
        }
        let seg = Map3DCarSegmentMm(
            frontXMm: roundHalfAwayFromZero(frontXMetres * Double(Spec.mmPerMetre)),
            frontYMm: roundHalfAwayFromZero(frontYMetres * Double(Spec.mmPerMetre)),
            frontZMm: roundHalfAwayFromZero(frontZMetres * Double(Spec.mmPerMetre)),
            backXMm: roundHalfAwayFromZero(backXMetres * Double(Spec.mmPerMetre)),
            backYMm: roundHalfAwayFromZero(backYMetres * Double(Spec.mmPerMetre)),
            backZMm: roundHalfAwayFromZero(backZMetres * Double(Spec.mmPerMetre)),
            inTunnel: inTunnel
        )
        return isValidSegment(seg) ? seg : nil
    }

    /// Converts integer pose output into finite parameters ready for `Map3DFollow.Pose.Window`.
    public static func windowPoseFloatParams(from pose: Map3DWindowEyePoseOutput) -> Map3DWindowPoseFloatParams {
        Map3DWindowPoseFloatParams(
            acrossMetres: Double(pose.acrossMm) / Double(Spec.mmPerMetre),
            heightMetres: Double(pose.eyeHeightMm) / Double(Spec.mmPerMetre),
            lookDownRadians: Double(pose.lookDownDecideg) * Double.pi / Double(Spec.halfCircleDecideg),
            aheadOfTrainMiddleMetres: Double(pose.aheadOfTrainMiddleMm) / Double(Spec.mmPerMetre),
            aheadOfCarCenterMetres: Double(pose.aheadOfCarCenterMm) / Double(Spec.mmPerMetre),
            isLeftWindow: pose.effectiveWindowSide == .left
        )
    }
}
