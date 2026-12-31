import Foundation

// Decision 2085: pure-presentation integer and deterministic enum engine for
// Japanese famous train scenic window-side recommendations.
//
// Operates exclusively on 64-bit integers (`Int` / `UInt64`) and deterministic
// enums, with zero floating-point values, zero mutable state, and 1:1 bit-exact
// parity with `Map3DScenicWindowCatalogEngine.kt`.

/// Deterministic scenic window-side recommendation resolved for one car query.
public struct Map3DScenicWindowRecommendation: Sendable, Equatable, Codable {
    public let matchStatus: Map3DScenicRecommendationMatchStatus
    public let trainKey: String
    public let region: Map3DScenicTrainRegion?
    public let routeGroup: Map3DScenicRouteGroup?
    public let realCarCount: Int
    public let clampedCarIndex: Int
    public let wasCarIndexClamped: Bool
    public let scenicSidePattern: Map3DScenicSidePattern?
    public let recommendedWindowSide: Map3DWindowSide
    public let physicalCarSide: Map3DWindowSide
    public let isBothSidesPanoramic: Bool
    public let junctionReversalApplied: Bool
    public let junctionKey: String?
    public let scenicFocus: Map3DScenicFocus?
    public let suggestedSeatColumn: String
    public let isRecommendedCar: Bool
    public let nearestRecommendedCarIndex: Int
    public let recommendedCarIndices: [Int]
    public let recommendedSeatBand: Map3DScenicSeatBand?
    public let scenicPriorityScore: Int
    public let labelKey: String
    public let focusLabelKey: String
    public let sideLabelKey: String
    public let seatBandLabelKey: String

    public init(
        matchStatus: Map3DScenicRecommendationMatchStatus,
        trainKey: String,
        region: Map3DScenicTrainRegion?,
        routeGroup: Map3DScenicRouteGroup?,
        realCarCount: Int,
        clampedCarIndex: Int,
        wasCarIndexClamped: Bool,
        scenicSidePattern: Map3DScenicSidePattern?,
        recommendedWindowSide: Map3DWindowSide,
        physicalCarSide: Map3DWindowSide,
        isBothSidesPanoramic: Bool,
        junctionReversalApplied: Bool,
        junctionKey: String?,
        scenicFocus: Map3DScenicFocus?,
        suggestedSeatColumn: String,
        isRecommendedCar: Bool,
        nearestRecommendedCarIndex: Int,
        recommendedCarIndices: [Int],
        recommendedSeatBand: Map3DScenicSeatBand?,
        scenicPriorityScore: Int,
        labelKey: String,
        focusLabelKey: String,
        sideLabelKey: String,
        seatBandLabelKey: String
    ) {
        self.matchStatus = matchStatus
        self.trainKey = trainKey
        self.region = region
        self.routeGroup = routeGroup
        self.realCarCount = realCarCount
        self.clampedCarIndex = clampedCarIndex
        self.wasCarIndexClamped = wasCarIndexClamped
        self.scenicSidePattern = scenicSidePattern
        self.recommendedWindowSide = recommendedWindowSide
        self.physicalCarSide = physicalCarSide
        self.isBothSidesPanoramic = isBothSidesPanoramic
        self.junctionReversalApplied = junctionReversalApplied
        self.junctionKey = junctionKey
        self.scenicFocus = scenicFocus
        self.suggestedSeatColumn = suggestedSeatColumn
        self.isRecommendedCar = isRecommendedCar
        self.nearestRecommendedCarIndex = nearestRecommendedCarIndex
        self.recommendedCarIndices = recommendedCarIndices
        self.recommendedSeatBand = recommendedSeatBand
        self.scenicPriorityScore = scenicPriorityScore
        self.labelKey = labelKey
        self.focusLabelKey = focusLabelKey
        self.sideLabelKey = sideLabelKey
        self.seatBandLabelKey = seatBandLabelKey
    }
}

/// Decision 2085's pure scenic window catalog query and recommendation engine.
public enum Map3DScenicWindowCatalogEngine {
    private typealias Spec = Map3DScenicWindowCatalogRegistry
    private typealias SeatEngine = Map3DPassengerWindowSeatEngine

    private static let entriesByKey: [String: Map3DScenicTrainEntry] = Dictionary(
        uniqueKeysWithValues: Spec.entries.map { ($0.trainKey, $0) }
    )

    // MARK: Catalog lookup helpers

    public static func lookup(trainKey: String) -> Map3DScenicTrainEntry? {
        entriesByKey[trainKey]
    }

    public static func entries(in region: Map3DScenicTrainRegion) -> [Map3DScenicTrainEntry] {
        Spec.entries.filter { $0.region == region }
    }

    public static func entries(for focus: Map3DScenicFocus) -> [Map3DScenicTrainEntry] {
        Spec.entries.filter { $0.scenicFocus == focus }
    }

    public static func entries(in routeGroup: Map3DScenicRouteGroup) -> [Map3DScenicTrainEntry] {
        Spec.entries.filter { $0.routeGroup == routeGroup }
    }

    // MARK: Core pure-integer recommendation rule

    /// Returns the index in `recommendedCars` closest to `carIndex`, breaking ties toward lower index.
    public static func nearestRecommendedCar(carIndex: Int, recommendedCars: [Int]) -> Int {
        guard let first = recommendedCars.first else { return max(0, carIndex) }
        var bestCar = first
        let firstDiff = first - carIndex
        var bestDist = firstDiff < 0 ? -firstDiff : firstDiff
        for candidate in recommendedCars.dropFirst() {
            let diff = candidate - carIndex
            let dist = diff < 0 ? -diff : diff
            if dist < bestDist || (dist == bestDist && candidate < bestCar) {
                bestDist = dist
                bestCar = candidate
            }
        }
        return bestCar
    }

    /// Resolves the optimal travel-relative window side, physical car wall, Decision 2064 column label,
    /// nearest scenic car, priority score, and trilingual label keys for `(trainKey, travelDirection, carIndex, isReversedAfterJunction)`.
    public static func recommend(_ query: Map3DScenicWindowQuery) -> Map3DScenicWindowRecommendation {
        guard let entry = lookup(trainKey: query.trainKey) else {
            let fallbackSide: Map3DWindowSide = query.travelDirection == .outbound ? .left : .right
            return Map3DScenicWindowRecommendation(
                matchStatus: .unknownTrainFallback,
                trainKey: query.trainKey,
                region: nil,
                routeGroup: nil,
                realCarCount: 1,
                clampedCarIndex: 0,
                wasCarIndexClamped: query.carIndex != 0,
                scenicSidePattern: nil,
                recommendedWindowSide: fallbackSide,
                physicalCarSide: .left,
                isBothSidesPanoramic: false,
                junctionReversalApplied: false,
                junctionKey: nil,
                scenicFocus: nil,
                suggestedSeatColumn: "A",
                isRecommendedCar: false,
                nearestRecommendedCarIndex: 0,
                recommendedCarIndices: [],
                recommendedSeatBand: nil,
                scenicPriorityScore: 0,
                labelKey: Spec.fallbackLabelKey,
                focusLabelKey: Spec.focusNoneLabelKey,
                sideLabelKey: Spec.sideLabelKey(side: fallbackSide, isBothPanoramic: false, junctionReversalApplied: false),
                seatBandLabelKey: Spec.seatBandDefaultLabelKey
            )
        }

        let clampedCar = min(max(query.carIndex, 0), entry.realCarCount - 1)
        let wasClamped = clampedCar != query.carIndex
        let junctionReversalApplied = entry.scenicSidePattern == .reversesAtJunction && query.isReversedAfterJunction
        let baseTravelSide = query.travelDirection == .outbound ? entry.outboundScenicSide : entry.inboundScenicSide
        let recommendedSide = junctionReversalApplied ? baseTravelSide.opposite : baseTravelSide
        let isCarBodyReversed = entry.scenicSidePattern == .reversesAtJunction
            ? query.isReversedAfterJunction
            : query.travelDirection == .inbound
        let physicalSide = isCarBodyReversed ? recommendedSide.opposite : recommendedSide
        let isPanoramic = entry.scenicSidePattern == .bothPanoramic

        let rowFormat = SeatEngine.rowFormat(for: entry.seatLayout, carWidthMm: entry.carWidthMm)
        let columns = SeatEngine.columnLabels(for: rowFormat)
        let seatColumn = physicalSide == .left ? columns.left : columns.right

        let isRecCar = entry.recommendedCarIndices.contains(clampedCar)
        let nearestRecCar = nearestRecommendedCar(carIndex: clampedCar, recommendedCars: entry.recommendedCarIndices)
        let status: Map3DScenicRecommendationMatchStatus = isRecCar ? .matchedRecommendedCar : .matchedStandardCar

        let sideScore = isPanoramic
            ? Spec.panoramicSideBonusScore + Spec.primaryPanoramicTieBonusScore
            : Spec.scenicSideMatchBonusScore
        let focusScore = Spec.focusBonusScore(for: entry.scenicFocus)
        let carScore = isRecCar ? Spec.recommendedCarBonusScore : 0
        let totalScore = sideScore + focusScore + carScore

        return Map3DScenicWindowRecommendation(
            matchStatus: status,
            trainKey: entry.trainKey,
            region: entry.region,
            routeGroup: entry.routeGroup,
            realCarCount: entry.realCarCount,
            clampedCarIndex: clampedCar,
            wasCarIndexClamped: wasClamped,
            scenicSidePattern: entry.scenicSidePattern,
            recommendedWindowSide: recommendedSide,
            physicalCarSide: physicalSide,
            isBothSidesPanoramic: isPanoramic,
            junctionReversalApplied: junctionReversalApplied,
            junctionKey: entry.junctionKey,
            scenicFocus: entry.scenicFocus,
            suggestedSeatColumn: seatColumn,
            isRecommendedCar: isRecCar,
            nearestRecommendedCarIndex: nearestRecCar,
            recommendedCarIndices: entry.recommendedCarIndices,
            recommendedSeatBand: entry.recommendedSeatBand,
            scenicPriorityScore: totalScore,
            labelKey: entry.labelKey,
            focusLabelKey: Spec.focusLabelKey(for: entry.scenicFocus),
            sideLabelKey: Spec.sideLabelKey(
                side: recommendedSide,
                isBothPanoramic: isPanoramic,
                junctionReversalApplied: junctionReversalApplied
            ),
            seatBandLabelKey: Spec.seatBandLabelKey(for: entry.recommendedSeatBand)
        )
    }

    /// Convenience wrapper accepting the four scalar query arguments directly.
    public static func recommend(
        trainKey: String,
        travelDirection: Map3DScenicTravelDirection,
        carIndex: Int,
        isReversedAfterJunction: Bool = false
    ) -> Map3DScenicWindowRecommendation {
        recommend(Map3DScenicWindowQuery(
            trainKey: trainKey,
            travelDirection: travelDirection,
            carIndex: carIndex,
            isReversedAfterJunction: isReversedAfterJunction
        ))
    }

    // MARK: Decision 2064 scoring & scenic hint bridge

    /// Pure-integer bonus score for a candidate `(windowSide, carIndex)` ready to add to
    /// `Map3DPassengerWindowSeatEngine.recommendationScore(...)`.
    public static func combinedSeatBonusScore(
        recommendation: Map3DScenicWindowRecommendation,
        candidateWindowSide: Map3DWindowSide,
        candidateCarIndex: Int
    ) -> Int {
        guard recommendation.matchStatus != .unknownTrainFallback,
              let focus = recommendation.scenicFocus else {
            return 0
        }
        let sideMatched = recommendation.isBothSidesPanoramic
            || candidateWindowSide == recommendation.recommendedWindowSide
        let sideScore: Int
        if recommendation.isBothSidesPanoramic {
            sideScore = Spec.panoramicSideBonusScore
                + (candidateWindowSide == recommendation.recommendedWindowSide ? Spec.primaryPanoramicTieBonusScore : 0)
        } else {
            sideScore = sideMatched ? Spec.scenicSideMatchBonusScore : 0
        }
        let focusScore = sideMatched ? Spec.focusBonusScore(for: focus) : 0
        let carScore = recommendation.recommendedCarIndices.contains(candidateCarIndex) ? Spec.recommendedCarBonusScore : 0
        return sideScore + focusScore + carScore
    }

    /// Projects a catalog scenic focus onto Decision 2064's `Map3DScenicWindowHint`.
    public static func scenicHintBridge(for focus: Map3DScenicFocus?) -> Map3DScenicWindowHint {
        focus == .ocean ? .ocean : .none
    }

    // MARK: Pure-spec trilingual badge formatting (zero localization table edits)

    public static func trilingualBadge(
        for recommendation: Map3DScenicWindowRecommendation,
        locale: Map3DSeatTextLocale
    ) -> String {
        guard let entry = lookup(trainKey: recommendation.trainKey) else {
            switch locale {
            case .zhHant:
                return recommendation.recommendedWindowSide == .left ? "標準靠窗・左窗" : "標準靠窗・右窗"
            case .en:
                return recommendation.recommendedWindowSide == .left ? "Standard Window · Left" : "Standard Window · Right"
            case .ja:
                return recommendation.recommendedWindowSide == .left ? "標準窓側・左窓" : "標準窓側・右窓"
            }
        }
        let carNumber = recommendation.clampedCarIndex + 1
        switch locale {
        case .zhHant:
            let sideText = recommendation.isBothSidesPanoramic
                ? "雙側全景"
                : (recommendation.recommendedWindowSide == .left ? "左窗" : "右窗")
            return "\(entry.titleZh)・第 \(carNumber) 節・\(sideText)（\(recommendation.suggestedSeatColumn) 席）・\(entry.scenicTagZh)"
        case .en:
            let sideText = recommendation.isBothSidesPanoramic
                ? "Panoramic Both Sides"
                : (recommendation.recommendedWindowSide == .left ? "Left Window" : "Right Window")
            return "\(entry.titleEn) · Car \(carNumber) · \(sideText) (Seat \(recommendation.suggestedSeatColumn)) · \(entry.scenicTagEn)"
        case .ja:
            let sideText = recommendation.isBothSidesPanoramic
                ? "両側パノラマ"
                : (recommendation.recommendedWindowSide == .left ? "左窓" : "右窓")
            return "\(entry.titleJa)・\(carNumber)号車・\(sideText)（\(recommendation.suggestedSeatColumn)席）・\(entry.scenicTagJa)"
        }
    }

    // MARK: Worked cases & parity lines

    public static func line(for item: Map3DScenicCatalogCase) -> String {
        let r = recommend(item.query)
        let reg = r.region?.rawValue ?? "none"
        let grp = r.routeGroup?.rawValue ?? "none"
        let pat = r.scenicSidePattern?.rawValue ?? "none"
        let junc = r.junctionKey ?? "none"
        let foc = r.scenicFocus?.rawValue ?? "none"
        let band = r.recommendedSeatBand?.rawValue ?? "none"
        return "\(item.id) status=\(r.matchStatus.rawValue) key=\(r.trainKey) reg=\(reg) grp=\(grp) "
            + "cars=\(r.realCarCount) car=\(r.clampedCarIndex) clamped=\(r.wasCarIndexClamped) "
            + "pat=\(pat) side=\(r.recommendedWindowSide.rawValue) phys=\(r.physicalCarSide.rawValue) "
            + "col=\(r.suggestedSeatColumn) pano=\(r.isBothSidesPanoramic) rev=\(r.junctionReversalApplied) "
            + "junc=\(junc) foc=\(foc) recCar=\(r.isRecommendedCar) nearCar=\(r.nearestRecommendedCarIndex) "
            + "band=\(band) score=\(r.scenicPriorityScore) lbl=\(r.labelKey)"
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

    public static func fnv1a64(_ text: String) -> UInt64 {
        SeatEngine.fnv1a64(text)
    }
}
