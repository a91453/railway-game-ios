import Foundation

// Decision 1509 (MAP3D-COAST-UNDERPASS-ELEVATION-CONTRACT): one integer
// datum for the 3D map's coast water and road underpasses, the graded way a
// road pier keeps off a carriageway, and the bidirectional terminal handoff
// index. Lengths and heights are whole millimetres (`mm`), grades whole
// permille (`‰`); nothing here is a float, so every answer is the same on
// every platform. The rules sit beside, and do not change, decisions 611
// (road tunnels), 1052 (piers off the carriageway), 1057 (level water) and
// 1417 (side-by-side decks share a pier). The checker is
// `tools/map3d-preview/coast_underpass_elevation_audit.py`.

// MARK: - Constants

/// Where a constant's value comes from.
enum Map3DCoastUnderpassBasis: String, Sendable, Equatable, Codable, CaseIterable {
    /// Taken unchanged from an existing decision's code (named in `source`).
    case inheritedDecision
    /// Follows from other constants by exact integer arithmetic.
    case exactMath
    /// The game's own planning value, not measured on a real structure yet;
    /// every one is listed by the checker's `--pending`.
    case gameDefault
}

/// The unit of a constant.
enum Map3DCoastUnderpassUnit: String, Sendable, Equatable, Codable, CaseIterable {
    case millimetre
    case permille
    case count
}

/// One named constant of the contract, with its unit, basis and source.
struct Map3DCoastUnderpassConstant: Sendable, Equatable, Codable {
    let key: String
    let value: Int
    let unit: Map3DCoastUnderpassUnit
    let basis: Map3DCoastUnderpassBasis
    let source: String
}

// MARK: - Coast water

/// What kind of water a sample is (decision 1057's open and closed water).
enum Map3DCoastWaterKind: String, Sendable, Equatable, Codable, CaseIterable {
    case openSea
    case tidalEstuary
    case river
    case closedLake
}

/// One body of water to put on the datum. Open water gives `rawLevelMM`
/// (the lowest corner within reach, decision 1057); a closed lake gives its
/// shore corners, the land corners it shares.
struct Map3DCoastWaterSample: Sendable, Equatable, Codable {
    let kind: Map3DCoastWaterKind
    let rawLevelMM: Int
    let shoreCornersMM: [Int]
}

// MARK: - Road underpasses

/// The road class an underpass carries, which sets its vertical clearance.
enum Map3DUnderpassRoadClass: String, Sendable, Equatable, Codable, CaseIterable {
    /// 幹道快車道.
    case arterial
    /// 一般市區車道.
    case urban
    /// 機車／人行地下道.
    case light
}

/// One approach ramp, falling `dropMM` over a horizontal `runMM`.
struct Map3DUnderpassRamp: Sendable, Equatable, Codable {
    let runMM: Int
    let dropMM: Int
}

/// One road underpass, its heights on the sea datum.
struct Map3DUnderpassInput: Sendable, Equatable, Codable {
    let roadClass: Map3DUnderpassRoadClass
    /// The lowest point of the floor slab's top (底版最低點).
    let floorMM: Int
    /// The top of what crosses over it (rail top or the road above).
    let overheadTopMM: Int
    let ramps: [Map3DUnderpassRamp]
    /// The local water level on the datum, `nil` when no sea, river or lake
    /// is near enough to flood it.
    let localWaterLevelMM: Int?
    let hasFloodGateAndPump: Bool
    /// The crest of its flood gate or entrance hump, on the datum.
    let floodGateCrestMM: Int
}

// MARK: - Piers

/// Who a pier holds up. A railway's and a road's piers are never one pier.
enum Map3DPierOwner: String, Sendable, Equatable, Codable, CaseIterable {
    case railway
    case road
}

/// One pier over a road, measured across its own line (the line's middle
/// at 0, positive to the right): the road's carriageway between `roadLeftMM`
/// and `roadRightMM`, the pier's foot `footHalfAcrossMM` either side.
/// `alongClearSlideMM` is how far along the line the pier must move for the
/// road to be clear of it (`nil` when the road runs along the line and no
/// slide clears it).
struct Map3DPierAvoidanceInput: Sendable, Equatable, Codable {
    let footHalfAcrossMM: Int
    let roadLeftMM: Int
    let roadRightMM: Int
    let spanMM: Int
    let alongClearSlideMM: Int?
}

/// Two piers that might stand as one: who each holds up, how far apart
/// across they stand and how parallel their decks run (cosine, ‰).
struct Map3DPierMergeInput: Sendable, Equatable, Codable {
    let firstOwner: Map3DPierOwner
    let secondOwner: Map3DPierOwner
    let lateralSpacingMM: Int
    let parallelPermille: Int
}

// MARK: - Terminal handoff index

/// Which way a train comes into the station on the track.
enum Map3DTerminalEntryDirection: String, Sendable, Equatable, Codable, CaseIterable, Comparable {
    case upbound
    case downbound

    static func < (a: Self, b: Self) -> Bool {
        allCases.firstIndex(of: a)! < allCases.firstIndex(of: b)!
    }
}

/// Whether the track ends at a buffer stop or runs on through.
enum Map3DTerminalTrackKind: String, Sendable, Equatable, Codable, CaseIterable {
    case deadEndTerminus
    case throughTerminal
}

/// The composite key of the handoff index.
struct Map3DTerminalHandoffKey: Sendable, Hashable, Codable, Comparable {
    let stationID: String
    let entryDirection: Map3DTerminalEntryDirection
    let trackEdgeID: Int

    static func < (a: Self, b: Self) -> Bool {
        if a.stationID != b.stationID { return a.stationID < b.stationID }
        if a.entryDirection != b.entryDirection { return a.entryDirection < b.entryDirection }
        return a.trackEdgeID < b.trackEdgeID
    }

    /// `station/direction/edge`, the key as the checker writes it.
    var label: String { "\(stationID)/\(entryDirection.rawValue)/\(trackEdgeID)" }
}

/// One row of the handoff index.
struct Map3DTerminalHandoffEntry: Sendable, Equatable, Codable {
    let key: Map3DTerminalHandoffKey
    let trackKind: Map3DTerminalTrackKind
    /// Whether the track is signalled both ways.
    let isBidirectionalTrack: Bool
    let supportsBidirectionalTurnback: Bool
    let throatLockGroupID: Int
    let effectiveLengthMM: Int
    let overrunMarginMM: Int
    /// The longest consist planned onto the track.
    let plannedConsistLengthMM: Int
}

/// A terminal case: the rows to index and one lookup.
struct Map3DTerminalIndexInput: Sendable, Equatable, Codable {
    let entries: [Map3DTerminalHandoffEntry]
    let lookupKey: Map3DTerminalHandoffKey
    let lookupTrainLengthMM: Int
}

// MARK: - Scenarios and cases

/// The region a scenario stands in.
enum Map3DCoastUnderpassRegion: String, Sendable, Equatable, Codable, CaseIterable {
    case taiwan
    case japan
    case hongKong
}

/// One of the twelve representative situations. Their inputs are planning
/// values that show the rules, not surveys of the real places.
struct Map3DCoastUnderpassScenario: Sendable, Equatable, Codable {
    let id: String
    let region: Map3DCoastUnderpassRegion
    let city: String
    let title: String
    let caseIDs: [String]
}

/// What a standard case feeds the engine.
enum Map3DCoastUnderpassCaseInput: Sendable, Equatable, Codable {
    case coastDatum(Map3DCoastWaterSample)
    case underpass(Map3DUnderpassInput)
    case pierAvoidance(Map3DPierAvoidanceInput)
    case pierMerge(Map3DPierMergeInput)
    case terminalIndex(Map3DTerminalIndexInput)
}

/// One standard case: its input and the digest line the engine (and the
/// Python checker, by the same integer formulas) must write for it.
struct Map3DCoastUnderpassCase: Sendable, Equatable, Codable {
    let id: String
    let scenarioID: String
    let input: Map3DCoastUnderpassCaseInput
    let expected: String
}

// MARK: - Registry

/// Decision 1509's constants, scenarios and standard cases.
enum Map3DCoastUnderpassRegistry {
    // Coast datum (decision 1057).
    static let seaDatumMM = 0
    static let tideBandMM = 1_000
    static let coastalFreeboardMM = 1_200
    static let shoreFaultThresholdMM = 30_000
    static let closedWaterMaxCells = 4_096

    // Underpass vertical clearance and grades.
    static let arterialClearanceMM = 4_700
    static let urbanClearanceMM = 4_500
    static let lightClearanceMM = 3_000
    static let deckSlabMM = 800
    static let pavementMM = 200
    static let maxMotorRampPermille = 80
    static let maxLightRampPermille = 120

    // Piers off the carriageway (decision 1052) and shared piers (1417).
    static let carriagewayClearanceMM = 100
    static let maxSlidePermille = 300
    static let slideStepMM = 1_000
    static let hammerheadReachMM = 3_000
    static let portalHalfReachMM = 16_000
    static let portalLegHalfMM = 800
    static let mergeWindowMinMM = 1_500
    static let mergeWindowMaxMM = 8_600
    static let mergeParallelPermille = 900

    // Terminal handoff.
    static let deadEndOverrunMarginMM = 10_000
    static let throughOverrunMarginMM = 5_000

    // Exact sums of the above.
    static let arterialStackMM = 5_700
    static let urbanStackMM = 5_500
    static let lightStackMM = 4_000
    static let portalMaxSpanMM = 32_000
    static let floodSafetyLineAboveWaterMM = 2_200

    static let constants: [Map3DCoastUnderpassConstant] = [
        Map3DCoastUnderpassConstant(key: "seaDatumMM", value: 0, unit: .millimetre, basis: .inheritedDecision, source: "決策 1057：海面 0 m"),
        Map3DCoastUnderpassConstant(key: "tideBandMM", value: 1_000, unit: .millimetre, basis: .inheritedDecision, source: "決策 1057：Map3DWaterLevels.tide 1 m"),
        Map3DCoastUnderpassConstant(key: "coastalFreeboardMM", value: 1_200, unit: .millimetre, basis: .gameDefault, source: "本決策：護岸與防洪閘最小乾舷"),
        Map3DCoastUnderpassConstant(key: "shoreFaultThresholdMM", value: 30_000, unit: .millimetre, basis: .inheritedDecision, source: "決策 1057：Map3DWaterLevels.fault 30 m"),
        Map3DCoastUnderpassConstant(key: "closedWaterMaxCells", value: 4_096, unit: .count, basis: .inheritedDecision, source: "決策 1057：Map3DWaterLevels.most"),
        Map3DCoastUnderpassConstant(key: "arterialClearanceMM", value: 4_700, unit: .millimetre, basis: .gameDefault, source: "本決策：幹道快車道淨空"),
        Map3DCoastUnderpassConstant(key: "urbanClearanceMM", value: 4_500, unit: .millimetre, basis: .gameDefault, source: "本決策：一般市區車道淨空"),
        Map3DCoastUnderpassConstant(key: "lightClearanceMM", value: 3_000, unit: .millimetre, basis: .gameDefault, source: "本決策：機車／人行地下道淨空"),
        Map3DCoastUnderpassConstant(key: "deckSlabMM", value: 800, unit: .millimetre, basis: .gameDefault, source: "本決策：頂版結構厚度"),
        Map3DCoastUnderpassConstant(key: "pavementMM", value: 200, unit: .millimetre, basis: .gameDefault, source: "本決策：路面鋪裝"),
        Map3DCoastUnderpassConstant(key: "maxMotorRampPermille", value: 80, unit: .permille, basis: .gameDefault, source: "本決策：機動車道引道最大坡度"),
        Map3DCoastUnderpassConstant(key: "maxLightRampPermille", value: 120, unit: .permille, basis: .gameDefault, source: "本決策：機車／人行引道最大坡度"),
        Map3DCoastUnderpassConstant(key: "carriagewayClearanceMM", value: 100, unit: .millimetre, basis: .inheritedDecision, source: "決策 1052：Map3DPierRoads.clear 0.1 m"),
        Map3DCoastUnderpassConstant(key: "maxSlidePermille", value: 300, unit: .permille, basis: .inheritedDecision, source: "決策 1052：Map3DPierRoads.slide 0.3 跨"),
        Map3DCoastUnderpassConstant(key: "slideStepMM", value: 1_000, unit: .millimetre, basis: .inheritedDecision, source: "決策 1052：Map3DPierRoads.slideStep 1 m"),
        Map3DCoastUnderpassConstant(key: "hammerheadReachMM", value: 3_000, unit: .millimetre, basis: .inheritedDecision, source: "決策 1052：離線中心 3 m 內靠邊加寬帽梁"),
        Map3DCoastUnderpassConstant(key: "portalHalfReachMM", value: 16_000, unit: .millimetre, basis: .inheritedDecision, source: "決策 1052：Map3DPierRoads.portalReach 16 m"),
        Map3DCoastUnderpassConstant(key: "portalLegHalfMM", value: 800, unit: .millimetre, basis: .inheritedDecision, source: "決策 1052：Map3DPierRoads.leg 0.8 m"),
        Map3DCoastUnderpassConstant(key: "mergeWindowMinMM", value: 1_500, unit: .millimetre, basis: .inheritedDecision, source: "決策 1417：Map3DRoadBridgePiers.nearest 1.5 m"),
        Map3DCoastUnderpassConstant(key: "mergeWindowMaxMM", value: 8_600, unit: .millimetre, basis: .gameDefault, source: "本決策：共墩上限（決策 1417 的四股牆半寬 8.6 m；公路共墩現行 7 m）"),
        Map3DCoastUnderpassConstant(key: "mergeParallelPermille", value: 900, unit: .permille, basis: .inheritedDecision, source: "決策 1417：Map3DRoadBridgePiers.parallel 0.9"),
        Map3DCoastUnderpassConstant(key: "deadEndOverrunMarginMM", value: 10_000, unit: .millimetre, basis: .gameDefault, source: "本決策：死胡同末站止衝擋緩衝"),
        Map3DCoastUnderpassConstant(key: "throughOverrunMarginMM", value: 5_000, unit: .millimetre, basis: .gameDefault, source: "本決策：直通股道進路切換安全距離"),
        Map3DCoastUnderpassConstant(key: "arterialStackMM", value: 5_700, unit: .millimetre, basis: .exactMath, source: "pavementMM + arterialClearanceMM + deckSlabMM"),
        Map3DCoastUnderpassConstant(key: "urbanStackMM", value: 5_500, unit: .millimetre, basis: .exactMath, source: "pavementMM + urbanClearanceMM + deckSlabMM"),
        Map3DCoastUnderpassConstant(key: "lightStackMM", value: 4_000, unit: .millimetre, basis: .exactMath, source: "pavementMM + lightClearanceMM + deckSlabMM"),
        Map3DCoastUnderpassConstant(key: "portalMaxSpanMM", value: 32_000, unit: .millimetre, basis: .exactMath, source: "2 × portalHalfReachMM"),
        Map3DCoastUnderpassConstant(key: "floodSafetyLineAboveWaterMM", value: 2_200, unit: .millimetre, basis: .exactMath, source: "tideBandMM + coastalFreeboardMM"),
    ]

    static let scenarios: [Map3DCoastUnderpassScenario] = [
        Map3DCoastUnderpassScenario(id: "tw-taipei-underpass-metro-pier", region: .taiwan, city: "台北", title: "台北地下道與高架捷運共構橋墩避讓", caseIDs: ["CU04", "CU09"]),
        Map3DCoastUnderpassScenario(id: "tw-kaohsiung-harbour-underpass-floodgate", region: .taiwan, city: "高雄", title: "高雄港濱海地下道防洪門檻", caseIDs: ["CU05", "CU06"]),
        Map3DCoastUnderpassScenario(id: "tw-tainan-coast-viaduct-datum", region: .taiwan, city: "台南", title: "台南海岸高架與水域基準", caseIDs: ["CU01"]),
        Map3DCoastUnderpassScenario(id: "tw-taitung-coast-viaduct-datum", region: .taiwan, city: "台東", title: "台東海岸高架與河口水域基準", caseIDs: ["CU02"]),
        Map3DCoastUnderpassScenario(id: "tw-nantou-closed-lake-datum", region: .taiwan, city: "南投", title: "內陸封閉湖泊岸線最低高程與異常深坑門檻", caseIDs: ["CU03"]),
        Map3DCoastUnderpassScenario(id: "tw-taichung-portal-frame-limit", region: .taiwan, city: "台中", title: "門型橫樑跨距 32 m 限界", caseIDs: ["CU11", "CU12"]),
        Map3DCoastUnderpassScenario(id: "tw-new-taipei-rail-road-merge-forbidden", region: .taiwan, city: "新北", title: "鐵道與道路橋墩非法共墩攔截", caseIDs: ["CU14"]),
        Map3DCoastUnderpassScenario(id: "jp-osaka-umeda-underpass", region: .japan, city: "大阪", title: "大阪梅田地下道淨空與引道坡度", caseIDs: ["CU07"]),
        Map3DCoastUnderpassScenario(id: "jp-osaka-hanshin-shared-pier", region: .japan, city: "大阪", title: "阪神高速雙幅共墩與靠邊帽梁", caseIDs: ["CU10", "CU13"]),
        Map3DCoastUnderpassScenario(id: "jp-osaka-namba-terminal-index", region: .japan, city: "大阪", title: "雙向末站索引重複鍵與編組過長攔截", caseIDs: ["CU16"]),
        Map3DCoastUnderpassScenario(id: "hk-hung-hom-waterfront-underpass", region: .hongKong, city: "香港", title: "紅磡海濱地下道防洪乾舷", caseIDs: ["CU08"]),
        Map3DCoastUnderpassScenario(id: "hk-central-terminal-turnback", region: .hongKong, city: "香港", title: "中環海濱雙向末站折返", caseIDs: ["CU15"]),
    ]

    static let cases: [Map3DCoastUnderpassCase] = [
        Map3DCoastUnderpassCase(id: "CU01", scenarioID: "tw-tainan-coast-viaduct-datum", input: .coastDatum(Map3DCoastWaterSample(kind: .openSea, rawLevelMM: 800, shoreCornersMM: [])), expected: "CU01|coastDatum|levelMM=0|faultCornersDropped=0|clampedToSea=false|tideSnapped=true|issues=none"),
        Map3DCoastUnderpassCase(id: "CU02", scenarioID: "tw-taitung-coast-viaduct-datum", input: .coastDatum(Map3DCoastWaterSample(kind: .river, rawLevelMM: 1_001, shoreCornersMM: [])), expected: "CU02|coastDatum|levelMM=1001|faultCornersDropped=0|clampedToSea=false|tideSnapped=false|issues=none"),
        Map3DCoastUnderpassCase(id: "CU03", scenarioID: "tw-nantou-closed-lake-datum", input: .coastDatum(Map3DCoastWaterSample(kind: .closedLake, rawLevelMM: 0, shoreCornersMM: [748_000, 747_000, 749_000, 750_000, 751_000, 717_000, 716_999, 0])), expected: "CU03|coastDatum|levelMM=717000|faultCornersDropped=2|clampedToSea=false|tideSnapped=false|issues=none"),
        Map3DCoastUnderpassCase(id: "CU04", scenarioID: "tw-taipei-underpass-metro-pier", input: .underpass(Map3DUnderpassInput(roadClass: .urban, floorMM: -6_000, overheadTopMM: -500, ramps: [Map3DUnderpassRamp(runMM: 60_000, dropMM: 4_800), Map3DUnderpassRamp(runMM: 50_000, dropMM: 3_000)], localWaterLevelMM: nil, hasFloodGateAndPump: false, floodGateCrestMM: 0)), expected: "CU04|underpass|headroomMM=4500|requiredStackMM=5500|floodLineMM=none|steepestRampPermille=80|issues=none"),
        Map3DCoastUnderpassCase(id: "CU05", scenarioID: "tw-kaohsiung-harbour-underpass-floodgate", input: .underpass(Map3DUnderpassInput(roadClass: .arterial, floorMM: -4_500, overheadTopMM: 1_200, ramps: [Map3DUnderpassRamp(runMM: 70_000, dropMM: 5_600)], localWaterLevelMM: 0, hasFloodGateAndPump: true, floodGateCrestMM: 2_200)), expected: "CU05|underpass|headroomMM=4700|requiredStackMM=5700|floodLineMM=1000|steepestRampPermille=80|issues=none"),
        Map3DCoastUnderpassCase(id: "CU06", scenarioID: "tw-kaohsiung-harbour-underpass-floodgate", input: .underpass(Map3DUnderpassInput(roadClass: .arterial, floorMM: -3_000, overheadTopMM: 2_700, ramps: [Map3DUnderpassRamp(runMM: 60_000, dropMM: 4_200)], localWaterLevelMM: 0, hasFloodGateAndPump: false, floodGateCrestMM: 0)), expected: "CU06|underpass|headroomMM=4700|requiredStackMM=5700|floodLineMM=1000|steepestRampPermille=70|issues=floodRiskUnprotected"),
        Map3DCoastUnderpassCase(id: "CU07", scenarioID: "jp-osaka-umeda-underpass", input: .underpass(Map3DUnderpassInput(roadClass: .arterial, floorMM: -8_000, overheadTopMM: -2_301, ramps: [Map3DUnderpassRamp(runMM: 60_000, dropMM: 4_860)], localWaterLevelMM: nil, hasFloodGateAndPump: false, floodGateCrestMM: 0)), expected: "CU07|underpass|headroomMM=4699|requiredStackMM=5700|floodLineMM=none|steepestRampPermille=81|issues=clearanceConflict+rampTooSteep"),
        Map3DCoastUnderpassCase(id: "CU08", scenarioID: "hk-hung-hom-waterfront-underpass", input: .underpass(Map3DUnderpassInput(roadClass: .light, floorMM: -3_500, overheadTopMM: 500, ramps: [Map3DUnderpassRamp(runMM: 30_000, dropMM: 3_600)], localWaterLevelMM: 0, hasFloodGateAndPump: true, floodGateCrestMM: 2_199)), expected: "CU08|underpass|headroomMM=3000|requiredStackMM=4000|floodLineMM=1000|steepestRampPermille=120|issues=freeboardViolation"),
        Map3DCoastUnderpassCase(id: "CU09", scenarioID: "tw-taipei-underpass-metro-pier", input: .pierAvoidance(Map3DPierAvoidanceInput(footHalfAcrossMM: 1_000, roadLeftMM: -50_000, roadRightMM: 50_000, spanMM: 30_000, alongClearSlideMM: 5_400)), expected: "CU09|pierAvoidance|intrusionMM=2200|strategy=slideAlongSpan|slideMM=6000|offsetMM=0|portalSpanMM=0"),
        Map3DCoastUnderpassCase(id: "CU10", scenarioID: "jp-osaka-hanshin-shared-pier", input: .pierAvoidance(Map3DPierAvoidanceInput(footHalfAcrossMM: 1_000, roadLeftMM: -1_800, roadRightMM: 5_000, spanMM: 30_000, alongClearSlideMM: nil)), expected: "CU10|pierAvoidance|intrusionMM=2200|strategy=hammerheadAside|slideMM=0|offsetMM=2900|portalSpanMM=0"),
        Map3DCoastUnderpassCase(id: "CU11", scenarioID: "tw-taichung-portal-frame-limit", input: .pierAvoidance(Map3DPierAvoidanceInput(footHalfAcrossMM: 1_000, roadLeftMM: -15_100, roadRightMM: 15_100, spanMM: 30_000, alongClearSlideMM: nil)), expected: "CU11|pierAvoidance|intrusionMM=2200|strategy=portalFrame|slideMM=0|offsetMM=0|portalSpanMM=32000"),
        Map3DCoastUnderpassCase(id: "CU12", scenarioID: "tw-taichung-portal-frame-limit", input: .pierAvoidance(Map3DPierAvoidanceInput(footHalfAcrossMM: 1_000, roadLeftMM: -15_101, roadRightMM: 15_100, spanMM: 30_000, alongClearSlideMM: nil)), expected: "CU12|pierAvoidance|intrusionMM=2200|strategy=collisionBlocked|slideMM=0|offsetMM=0|portalSpanMM=0"),
        Map3DCoastUnderpassCase(id: "CU13", scenarioID: "jp-osaka-hanshin-shared-pier", input: .pierMerge(Map3DPierMergeInput(firstOwner: .road, secondOwner: .road, lateralSpacingMM: 8_600, parallelPermille: 950)), expected: "CU13|pierMerge|verdict=merge|spacingMM=8600|parallelPermille=950"),
        Map3DCoastUnderpassCase(id: "CU14", scenarioID: "tw-new-taipei-rail-road-merge-forbidden", input: .pierMerge(Map3DPierMergeInput(firstOwner: .railway, secondOwner: .road, lateralSpacingMM: 3_000, parallelPermille: 1_000)), expected: "CU14|pierMerge|verdict=railwayAndRoadMergeForbidden|spacingMM=3000|parallelPermille=1000"),
        Map3DCoastUnderpassCase(id: "CU15", scenarioID: "hk-central-terminal-turnback", input: .terminalIndex(Map3DTerminalIndexInput(entries: [Map3DTerminalHandoffEntry(key: Map3DTerminalHandoffKey(stationID: "hk-central", entryDirection: .downbound, trackEdgeID: 1), trackKind: .deadEndTerminus, isBidirectionalTrack: true, supportsBidirectionalTurnback: true, throatLockGroupID: 1, effectiveLengthMM: 190_000, overrunMarginMM: 12_000, plannedConsistLengthMM: 182_000), Map3DTerminalHandoffEntry(key: Map3DTerminalHandoffKey(stationID: "hk-central", entryDirection: .downbound, trackEdgeID: 2), trackKind: .deadEndTerminus, isBidirectionalTrack: true, supportsBidirectionalTurnback: true, throatLockGroupID: 1, effectiveLengthMM: 190_000, overrunMarginMM: 10_000, plannedConsistLengthMM: 182_000), Map3DTerminalHandoffEntry(key: Map3DTerminalHandoffKey(stationID: "hk-central", entryDirection: .upbound, trackEdgeID: 1), trackKind: .throughTerminal, isBidirectionalTrack: true, supportsBidirectionalTurnback: true, throatLockGroupID: 2, effectiveLengthMM: 190_000, overrunMarginMM: 5_000, plannedConsistLengthMM: 182_000)], lookupKey: Map3DTerminalHandoffKey(stationID: "hk-central", entryDirection: .downbound, trackEdgeID: 2), lookupTrainLengthMM: 182_000)), expected: "CU15|terminalIndex|entries=3|issues=none|lookup=deadEndTerminus/turnback=true/lock=1/effectiveMM=190000/overrunMM=10000"),
        Map3DCoastUnderpassCase(id: "CU16", scenarioID: "jp-osaka-namba-terminal-index", input: .terminalIndex(Map3DTerminalIndexInput(entries: [Map3DTerminalHandoffEntry(key: Map3DTerminalHandoffKey(stationID: "jp-namba", entryDirection: .downbound, trackEdgeID: 1), trackKind: .deadEndTerminus, isBidirectionalTrack: true, supportsBidirectionalTurnback: true, throatLockGroupID: 1, effectiveLengthMM: 160_000, overrunMarginMM: 10_000, plannedConsistLengthMM: 160_000), Map3DTerminalHandoffEntry(key: Map3DTerminalHandoffKey(stationID: "jp-namba", entryDirection: .downbound, trackEdgeID: 1), trackKind: .deadEndTerminus, isBidirectionalTrack: true, supportsBidirectionalTurnback: true, throatLockGroupID: 1, effectiveLengthMM: 160_000, overrunMarginMM: 10_000, plannedConsistLengthMM: 120_000), Map3DTerminalHandoffEntry(key: Map3DTerminalHandoffKey(stationID: "jp-namba", entryDirection: .downbound, trackEdgeID: 2), trackKind: .deadEndTerminus, isBidirectionalTrack: false, supportsBidirectionalTurnback: true, throatLockGroupID: 1, effectiveLengthMM: 160_000, overrunMarginMM: 9_999, plannedConsistLengthMM: 120_000), Map3DTerminalHandoffEntry(key: Map3DTerminalHandoffKey(stationID: "jp-namba", entryDirection: .downbound, trackEdgeID: 3), trackKind: .deadEndTerminus, isBidirectionalTrack: true, supportsBidirectionalTurnback: true, throatLockGroupID: 2, effectiveLengthMM: 140_000, overrunMarginMM: 10_000, plannedConsistLengthMM: 160_000)], lookupKey: Map3DTerminalHandoffKey(stationID: "jp-namba", entryDirection: .downbound, trackEdgeID: 3), lookupTrainLengthMM: 160_000)), expected: "CU16|terminalIndex|entries=3|issues=duplicateHandoffKey@jp-namba/downbound/1+turnbackOnUnidirectionalTrack@jp-namba/downbound/2+insufficientOverrunMargin@jp-namba/downbound/2+trainTooLongForPlatform@jp-namba/downbound/3|lookup=rejected/trainTooLongForPlatform"),
    ]

    /// The constant of `key`, or `nil`.
    static func constant(_ key: String) -> Map3DCoastUnderpassConstant? {
        constants.first { $0.key == key }
    }
}
