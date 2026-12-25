import Foundation

// Decision 2085: pure-presentation Japanese famous trains scenic window-side
// catalog and route-direction recommendation contract
// (SCENIC-WINDOW-SEAT-CATALOG), layered on top of Decision 2064
// (`Map3DPassengerWindowSeatSpec` / `Map3DPassengerWindowSeatEngine`) with zero
// edits to any existing file.
//
// Only values live here: the named integer constants, the 24 real-world
// Japanese famous trains (11 Kyushu, 7 Tokyo, 6 Keihanshin), the 12 real-world
// scenarios, and the 24 worked cases with their exact output lines. The pure
// integer rule evaluation lives in `Map3DScenicWindowCatalogEngine`.
//
// Every numeric quantity is a 64-bit integer (`Int`), with zero floating-point
// values or arithmetic anywhere in the spec or engine.

/// Regional corridor group represented in the Japanese scenic train catalog.
public enum Map3DScenicTrainRegion: String, CaseIterable, Sendable, Equatable, Codable {
    case kyushu
    case tokyo
    case keihanshin
}

/// Real-world railway corridor family served by each cataloged train.
public enum Map3DScenicRouteGroup: String, CaseIterable, Sendable, Equatable, Codable {
    case kyushuKyudaiMain
    case kyushuHohiMain
    case kyushuIbusukiMakurazaki
    case kyushuNippoMain
    case kyushuNippoSouth
    case kyushuSaseboOmura
    case kyushuShinkansen
    case kyushuNishiShinkansen
    case tokyoTokaidoShinkansen
    case tokyoNaritaCorridor
    case tokyoIzuCoast
    case tokyoHakoneCorridor
    case tokyoBayMiura
    case kansaiKinokuniCoast
    case kansaiKoseiBiwa
    case kansaiHankyuKyoto
    case kansaiAirportBay
    case kansaiKeihanKyoto
    case kansaiKintetsuMeihan
}

/// How a train's best scenic window side behaves across bidirectional running.
public enum Map3DScenicSidePattern: String, CaseIterable, Sendable, Equatable, Codable {
    /// Outbound travel places the primary scenery on the left wall; inbound flips to right.
    case left
    /// Outbound travel places the primary scenery on the right wall; inbound flips to left.
    case right
    /// Panoramic lounge or dual-wall counter design offers prime views from both sides.
    case bothPanoramic
    /// Train reverses direction at an intermediate junction (e.g. Kokura or Haiki),
    /// flipping the travel-relative window side while preserving the physical car wall.
    case reversesAtJunction
}

/// Primary scenic highlight visible from the recommended window side.
public enum Map3DScenicFocus: String, CaseIterable, Sendable, Equatable, Codable {
    case ocean
    case mountFuji
    case waterfall
    case lake
    case citySkyline
    case ancientGarden
    case mountainValley
}

/// Direction of operation along the cataloged railway corridor.
public enum Map3DScenicTravelDirection: String, CaseIterable, Sendable, Equatable, Codable {
    /// Down / outbound from the major origin terminal (e.g. Tokyo, Hakata, Osaka, Kagoshima-Chuo).
    case outbound
    /// Up / inbound returning toward the major origin terminal.
    case inbound
}

/// Real-world recommended seating zone or special car band for a scenic train.
public enum Map3DScenicSeatBand: String, CaseIterable, Sendable, Equatable, Codable {
    case fujiSeatE
    case frontRearPanorama
    case seaFacingCounter
    case highDeckObservation
    case doubleDeckerUpper
    case kyotoGardenSalon
    case junctionReversalScenic
    case coupledSplitPanorama
    case greenSalonWindow
    case lakeViewWindow
    case oceanScenicWindow
    case skylineWindow
    case shinkansen2x2Window
    case standardScenicWindow
}

/// Whether a catalog query matched a known train and whether the queried car is recommended.
public enum Map3DScenicRecommendationMatchStatus: String, CaseIterable, Sendable, Equatable, Codable {
    case matchedRecommendedCar
    case matchedStandardCar
    case unknownTrainFallback
}

/// Provenance of a named integer constant in the catalog registry.
public enum Map3DScenicCatalogConstantProvenance: String, CaseIterable, Sendable, Equatable, Codable {
    /// Fixed by counting or arithmetic definitions.
    case exactMath
    /// Verified against real Japanese railway consists and routes.
    case realRailwayFact
    /// Project default score weight or geometry baseline aligned with Decision 2064.
    case gameDefault
}

/// Unit of a named registry constant.
public enum Map3DScenicCatalogConstantUnit: String, CaseIterable, Sendable, Equatable, Codable {
    case count
    case mm
    case score
}

/// Rule family pinned by a scenario and its worked cases.
public enum Map3DScenicCatalogCaseFocus: String, CaseIterable, Sendable, Equatable, Codable {
    case catalogLookup
    case directionSide
    case junctionReversal
    case carRecommendation
}

/// One named integer constant of Decision 2085's catalog contract.
public struct Map3DScenicCatalogConstant: Sendable, Equatable, Codable {
    public let name: String
    public let value: Int
    public let unit: Map3DScenicCatalogConstantUnit
    public let provenance: Map3DScenicCatalogConstantProvenance

    public init(name: String, value: Int, unit: Map3DScenicCatalogConstantUnit, provenance: Map3DScenicCatalogConstantProvenance) {
        self.name = name
        self.value = value
        self.unit = unit
        self.provenance = provenance
    }
}

/// One verified real-world Japanese famous train entry in the scenic window catalog.
public struct Map3DScenicTrainEntry: Sendable, Equatable, Codable {
    public let trainKey: String
    public let region: Map3DScenicTrainRegion
    public let routeGroup: Map3DScenicRouteGroup
    public let realCarCount: Int
    public let seatLayout: Map3DPassengerSeatLayout
    public let carWidthMm: Int
    public let scenicSidePattern: Map3DScenicSidePattern
    public let outboundScenicSide: Map3DWindowSide
    public let inboundScenicSide: Map3DWindowSide
    public let scenicFocus: Map3DScenicFocus
    public let recommendedCarIndices: [Int]
    public let recommendedSeatBand: Map3DScenicSeatBand
    public let junctionKey: String?
    public let labelKey: String
    public let titleZh: String
    public let titleEn: String
    public let titleJa: String
    public let scenicTagZh: String
    public let scenicTagEn: String
    public let scenicTagJa: String

    public init(
        trainKey: String,
        region: Map3DScenicTrainRegion,
        routeGroup: Map3DScenicRouteGroup,
        realCarCount: Int,
        seatLayout: Map3DPassengerSeatLayout,
        carWidthMm: Int,
        scenicSidePattern: Map3DScenicSidePattern,
        outboundScenicSide: Map3DWindowSide,
        inboundScenicSide: Map3DWindowSide,
        scenicFocus: Map3DScenicFocus,
        recommendedCarIndices: [Int],
        recommendedSeatBand: Map3DScenicSeatBand,
        junctionKey: String?,
        labelKey: String,
        titleZh: String,
        titleEn: String,
        titleJa: String,
        scenicTagZh: String,
        scenicTagEn: String,
        scenicTagJa: String
    ) {
        self.trainKey = trainKey
        self.region = region
        self.routeGroup = routeGroup
        self.realCarCount = realCarCount
        self.seatLayout = seatLayout
        self.carWidthMm = carWidthMm
        self.scenicSidePattern = scenicSidePattern
        self.outboundScenicSide = outboundScenicSide
        self.inboundScenicSide = inboundScenicSide
        self.scenicFocus = scenicFocus
        self.recommendedCarIndices = recommendedCarIndices
        self.recommendedSeatBand = recommendedSeatBand
        self.junctionKey = junctionKey
        self.labelKey = labelKey
        self.titleZh = titleZh
        self.titleEn = titleEn
        self.titleJa = titleJa
        self.scenicTagZh = scenicTagZh
        self.scenicTagEn = scenicTagEn
        self.scenicTagJa = scenicTagJa
    }
}

/// Pure query input for scenic window-side recommendation.
public struct Map3DScenicWindowQuery: Sendable, Equatable, Codable {
    public let trainKey: String
    public let travelDirection: Map3DScenicTravelDirection
    public let carIndex: Int
    public let isReversedAfterJunction: Bool

    public init(
        trainKey: String,
        travelDirection: Map3DScenicTravelDirection,
        carIndex: Int,
        isReversedAfterJunction: Bool
    ) {
        self.trainKey = trainKey
        self.travelDirection = travelDirection
        self.carIndex = carIndex
        self.isReversedAfterJunction = isReversedAfterJunction
    }
}

/// One real-world railway scenario pinned by worked cases.
public struct Map3DScenicCatalogScenario: Sendable, Equatable, Codable {
    public let id: String
    public let region: Map3DScenicTrainRegion
    public let titleZh: String
    public let titleEn: String
    public let focus: Map3DScenicCatalogCaseFocus
    public let caseIDs: [String]

    public init(
        id: String,
        region: Map3DScenicTrainRegion,
        titleZh: String,
        titleEn: String,
        focus: Map3DScenicCatalogCaseFocus,
        caseIDs: [String]
    ) {
        self.id = id
        self.region = region
        self.titleZh = titleZh
        self.titleEn = titleEn
        self.focus = focus
        self.caseIDs = caseIDs
    }
}

/// One worked case and its exact canonical parity output line.
public struct Map3DScenicCatalogCase: Sendable, Equatable, Codable {
    public let id: String
    public let scenarioID: String
    public let focus: Map3DScenicCatalogCaseFocus
    public let query: Map3DScenicWindowQuery
    public let expectedLine: String

    public init(
        id: String,
        scenarioID: String,
        focus: Map3DScenicCatalogCaseFocus,
        query: Map3DScenicWindowQuery,
        expectedLine: String
    ) {
        self.id = id
        self.scenarioID = scenarioID
        self.focus = focus
        self.query = query
        self.expectedLine = expectedLine
    }
}

/// Decision 2085's registry: constants, 24 real Japanese famous trains, 12 scenarios, and 24 worked cases.
public enum Map3DScenicWindowCatalogRegistry {
    // MARK: Catalog counts & consist geometry bounds

    public static let catalogTrainCount = 24
    public static let kyushuTrainCount = 11
    public static let tokyoTrainCount = 7
    public static let keihanshinTrainCount = 6
    public static let minRealCarCount = 2
    public static let maxRealCarCount = 16
    public static let standardCarWidthMm = 2_900
    public static let shinkansenCarWidthMm = 3_380

    // MARK: Pure-integer scenic priority score weights (composable with Decision 2064)

    public static let scenicSideMatchBonusScore = 350
    public static let panoramicSideBonusScore = 330
    public static let primaryPanoramicTieBonusScore = 20
    public static let recommendedCarBonusScore = 100
    public static let fujiFocusBonusScore = 150
    public static let waterfallFocusBonusScore = 130
    public static let oceanFocusBonusScore = 120
    public static let lakeFocusBonusScore = 120
    public static let ancientGardenFocusBonusScore = 110
    public static let mountainValleyFocusBonusScore = 110
    public static let citySkylineFocusBonusScore = 100

    // MARK: Verification table sizes

    public static let scenarioCount = 12
    public static let workedCaseCount = 24

    // MARK: Pure label key constants (zero edits to Localizable.xcstrings)

    public static let fallbackLabelKey = "scenic.fallback.standard_window"
    public static let focusNoneLabelKey = "scenic.focus.none"
    public static let seatBandDefaultLabelKey = "scenic.band.default_window"

    public static func focusBonusScore(for focus: Map3DScenicFocus) -> Int {
        switch focus {
        case .mountFuji: fujiFocusBonusScore
        case .waterfall: waterfallFocusBonusScore
        case .ocean: oceanFocusBonusScore
        case .lake: lakeFocusBonusScore
        case .ancientGarden: ancientGardenFocusBonusScore
        case .mountainValley: mountainValleyFocusBonusScore
        case .citySkyline: citySkylineFocusBonusScore
        }
    }

    public static func focusLabelKey(for focus: Map3DScenicFocus?) -> String {
        guard let focus else { return focusNoneLabelKey }
        switch focus {
        case .ocean: return "scenic.focus.ocean"
        case .mountFuji: return "scenic.focus.mount_fuji"
        case .waterfall: return "scenic.focus.waterfall"
        case .lake: return "scenic.focus.lake"
        case .citySkyline: return "scenic.focus.city_skyline"
        case .ancientGarden: return "scenic.focus.ancient_garden"
        case .mountainValley: return "scenic.focus.mountain_valley"
        }
    }

    public static func seatBandLabelKey(for band: Map3DScenicSeatBand?) -> String {
        guard let band else { return seatBandDefaultLabelKey }
        switch band {
        case .fujiSeatE: return "scenic.band.fuji_seat_e"
        case .frontRearPanorama: return "scenic.band.front_rear_panorama"
        case .seaFacingCounter: return "scenic.band.sea_facing_counter"
        case .highDeckObservation: return "scenic.band.high_deck_observation"
        case .doubleDeckerUpper: return "scenic.band.double_decker_upper"
        case .kyotoGardenSalon: return "scenic.band.kyoto_garden_salon"
        case .junctionReversalScenic: return "scenic.band.junction_reversal_scenic"
        case .coupledSplitPanorama: return "scenic.band.coupled_split_panorama"
        case .greenSalonWindow: return "scenic.band.green_salon_window"
        case .lakeViewWindow: return "scenic.band.lake_view_window"
        case .oceanScenicWindow: return "scenic.band.ocean_scenic_window"
        case .skylineWindow: return "scenic.band.skyline_window"
        case .shinkansen2x2Window: return "scenic.band.shinkansen_2x2_window"
        case .standardScenicWindow: return "scenic.band.standard_scenic_window"
        }
    }

    public static func sideLabelKey(
        side: Map3DWindowSide,
        isBothPanoramic: Bool,
        junctionReversalApplied: Bool
    ) -> String {
        if isBothPanoramic {
            return side == .left ? "scenic.side.both_panoramic_left" : "scenic.side.both_panoramic_right"
        }
        if junctionReversalApplied {
            return side == .left ? "scenic.side.reversed_left" : "scenic.side.reversed_right"
        }
        return side == .left ? "scenic.side.left" : "scenic.side.right"
    }

    public static func region(for routeGroup: Map3DScenicRouteGroup) -> Map3DScenicTrainRegion {
        switch routeGroup {
        case .kyushuKyudaiMain, .kyushuHohiMain, .kyushuIbusukiMakurazaki,
             .kyushuNippoMain, .kyushuNippoSouth, .kyushuSaseboOmura,
             .kyushuShinkansen, .kyushuNishiShinkansen:
            return .kyushu
        case .tokyoTokaidoShinkansen, .tokyoNaritaCorridor, .tokyoIzuCoast,
             .tokyoHakoneCorridor, .tokyoBayMiura:
            return .tokyo
        case .kansaiKinokuniCoast, .kansaiKoseiBiwa, .kansaiHankyuKyoto,
             .kansaiAirportBay, .kansaiKeihanKyoto, .kansaiKintetsuMeihan:
            return .keihanshin
        }
    }

    /// Every named integer constant with its unit and provenance.
    public static let constants: [Map3DScenicCatalogConstant] = [
        .init(name: "catalogTrainCount", value: catalogTrainCount, unit: .count, provenance: .realRailwayFact),
        .init(name: "kyushuTrainCount", value: kyushuTrainCount, unit: .count, provenance: .realRailwayFact),
        .init(name: "tokyoTrainCount", value: tokyoTrainCount, unit: .count, provenance: .realRailwayFact),
        .init(name: "keihanshinTrainCount", value: keihanshinTrainCount, unit: .count, provenance: .realRailwayFact),
        .init(name: "minRealCarCount", value: minRealCarCount, unit: .count, provenance: .realRailwayFact),
        .init(name: "maxRealCarCount", value: maxRealCarCount, unit: .count, provenance: .realRailwayFact),
        .init(name: "standardCarWidthMm", value: standardCarWidthMm, unit: .mm, provenance: .gameDefault),
        .init(name: "shinkansenCarWidthMm", value: shinkansenCarWidthMm, unit: .mm, provenance: .realRailwayFact),
        .init(name: "scenicSideMatchBonusScore", value: scenicSideMatchBonusScore, unit: .score, provenance: .gameDefault),
        .init(name: "panoramicSideBonusScore", value: panoramicSideBonusScore, unit: .score, provenance: .gameDefault),
        .init(name: "primaryPanoramicTieBonusScore", value: primaryPanoramicTieBonusScore, unit: .score, provenance: .gameDefault),
        .init(name: "recommendedCarBonusScore", value: recommendedCarBonusScore, unit: .score, provenance: .gameDefault),
        .init(name: "fujiFocusBonusScore", value: fujiFocusBonusScore, unit: .score, provenance: .gameDefault),
        .init(name: "waterfallFocusBonusScore", value: waterfallFocusBonusScore, unit: .score, provenance: .gameDefault),
        .init(name: "oceanFocusBonusScore", value: oceanFocusBonusScore, unit: .score, provenance: .gameDefault),
        .init(name: "lakeFocusBonusScore", value: lakeFocusBonusScore, unit: .score, provenance: .gameDefault),
        .init(name: "ancientGardenFocusBonusScore", value: ancientGardenFocusBonusScore, unit: .score, provenance: .gameDefault),
        .init(name: "mountainValleyFocusBonusScore", value: mountainValleyFocusBonusScore, unit: .score, provenance: .gameDefault),
        .init(name: "citySkylineFocusBonusScore", value: citySkylineFocusBonusScore, unit: .score, provenance: .gameDefault),
        .init(name: "scenarioCount", value: scenarioCount, unit: .count, provenance: .exactMath),
        .init(name: "workedCaseCount", value: workedCaseCount, unit: .count, provenance: .exactMath),
    ]

    /// The tuning constants still subject to future UI / gameplay balance review.
    public static var pendingConstants: [Map3DScenicCatalogConstant] {
        constants.filter { $0.provenance == .gameDefault }
    }

    // MARK: 24 real-world Japanese famous trains (11 Kyushu, 7 Tokyo, 6 Keihanshin)

    public static let entries: [Map3DScenicTrainEntry] = [
        // --- Kyushu (11 trains) ---
        .init(
            trainKey: "kyushuYufuinNoMori",
            region: .kyushu,
            routeGroup: .kyushuKyudaiMain,
            realCarCount: 5,
            seatLayout: .expressReserved,
            carWidthMm: 2_900,
            scenicSidePattern: .right,
            outboundScenicSide: .right,
            inboundScenicSide: .left,
            scenicFocus: .waterfall,
            recommendedCarIndices: [0, 2, 4],
            recommendedSeatBand: .highDeckObservation,
            junctionKey: nil,
            labelKey: "scenic.kyushu.yufuin_no_mori.jion_falls",
            titleZh: "由布院之森",
            titleEn: "Yufuin no Mori",
            titleJa: "ゆふいんの森",
            scenicTagZh: "右側慈恩瀑布・高地板景觀",
            scenicTagEn: "Jion Falls & High-Deck Forest View",
            scenicTagJa: "慈恩の滝・ハイデッカー眺望"
        ),
        .init(
            trainKey: "kyushuAsoboy",
            region: .kyushu,
            routeGroup: .kyushuHohiMain,
            realCarCount: 4,
            seatLayout: .expressReserved,
            carWidthMm: 2_900,
            scenicSidePattern: .bothPanoramic,
            outboundScenicSide: .right,
            inboundScenicSide: .left,
            scenicFocus: .mountainValley,
            recommendedCarIndices: [0, 3],
            recommendedSeatBand: .frontRearPanorama,
            junctionKey: nil,
            labelKey: "scenic.kyushu.asoboy.panorama_caldera",
            titleZh: "阿蘇男孩！",
            titleEn: "ASO BOY!",
            titleJa: "あそぼーい！",
            scenicTagZh: "1／4 號車全景展望席・阿蘇外輪山",
            scenicTagEn: "Cars 1 & 4 Panorama Seats · Aso Caldera",
            scenicTagJa: "1・4号車パノラマシート・阿蘇外輪山"
        ),
        .init(
            trainKey: "kyushuTamatebako",
            region: .kyushu,
            routeGroup: .kyushuIbusukiMakurazaki,
            realCarCount: 2,
            seatLayout: .regionalTransverse,
            carWidthMm: 2_900,
            scenicSidePattern: .left,
            outboundScenicSide: .left,
            inboundScenicSide: .right,
            scenicFocus: .ocean,
            recommendedCarIndices: [0, 1],
            recommendedSeatBand: .seaFacingCounter,
            junctionKey: nil,
            labelKey: "scenic.kyushu.tamatebako.kinko_bay_bar",
            titleZh: "指宿之玉手箱",
            titleEn: "Ibusuki no Tamatebako",
            titleJa: "指宿のたまて箱",
            scenicTagZh: "面海吧台窗席・錦江灣與櫻島",
            scenicTagEn: "Sea-Facing Counter · Kinko Bay & Sakurajima",
            scenicTagJa: "海向きカウンター席・錦江湾と桜島"
        ),
        .init(
            trainKey: "kyushu883",
            region: .kyushu,
            routeGroup: .kyushuNippoMain,
            realCarCount: 7,
            seatLayout: .expressReserved,
            carWidthMm: 2_900,
            scenicSidePattern: .reversesAtJunction,
            outboundScenicSide: .right,
            inboundScenicSide: .right,
            scenicFocus: .ocean,
            recommendedCarIndices: [0, 6],
            recommendedSeatBand: .junctionReversalScenic,
            junctionKey: "kokura",
            labelKey: "scenic.kyushu.sonic883.kokura_beppu_bay",
            titleZh: "音速號 883 系",
            titleEn: "Sonic 883 Series",
            titleJa: "ソニック 883系",
            scenicTagZh: "小倉反轉後別府灣海景側",
            scenicTagEn: "Beppu Bay Ocean Side (Reverses at Kokura)",
            scenicTagJa: "小倉方向転換後の別府湾海側"
        ),
        .init(
            trainKey: "kyushu885",
            region: .kyushu,
            routeGroup: .kyushuNippoMain,
            realCarCount: 6,
            seatLayout: .expressReserved,
            carWidthMm: 2_900,
            scenicSidePattern: .reversesAtJunction,
            outboundScenicSide: .right,
            inboundScenicSide: .right,
            scenicFocus: .ocean,
            recommendedCarIndices: [0, 5],
            recommendedSeatBand: .junctionReversalScenic,
            junctionKey: "kokura",
            labelKey: "scenic.kyushu.sonic885.kokura_beppu_bay",
            titleZh: "白色音速號 885 系",
            titleEn: "White Sonic 885 Series",
            titleJa: "白いソニック 885系",
            scenicTagZh: "小倉反轉別府灣海景・1 號展望沙龍",
            scenicTagEn: "Beppu Bay Side (Reverses at Kokura) · Car 1 Lounge",
            scenicTagJa: "小倉方向転換別府湾側・1号車パノラマ"
        ),
        .init(
            trainKey: "kyushu783",
            region: .kyushu,
            routeGroup: .kyushuSaseboOmura,
            realCarCount: 8,
            seatLayout: .expressReserved,
            carWidthMm: 2_900,
            scenicSidePattern: .reversesAtJunction,
            outboundScenicSide: .right,
            inboundScenicSide: .right,
            scenicFocus: .ocean,
            recommendedCarIndices: [0, 3, 4, 7],
            recommendedSeatBand: .coupledSplitPanorama,
            junctionKey: "haiki",
            labelKey: "scenic.kyushu.midori_htb783.haiki_sasebo_bay",
            titleZh: "綠號／豪斯登堡 783 系",
            titleEn: "Midori / Huis Ten Bosch 783 Series",
            titleJa: "みどり・ハウステンボス 783系",
            scenicTagZh: "早岐併解結反轉・佐世保灣與運河展望",
            scenicTagEn: "Haiki Split & Reversal · Sasebo Bay Panorama",
            scenicTagJa: "早岐併解結・佐世保湾パノラマ展望"
        ),
        .init(
            trainKey: "kyushu787",
            region: .kyushu,
            routeGroup: .kyushuNippoSouth,
            realCarCount: 6,
            seatLayout: .expressReserved,
            carWidthMm: 2_900,
            scenicSidePattern: .left,
            outboundScenicSide: .left,
            inboundScenicSide: .right,
            scenicFocus: .ocean,
            recommendedCarIndices: [0, 3],
            recommendedSeatBand: .greenSalonWindow,
            junctionKey: nil,
            labelKey: "scenic.kyushu.nichirin787.hyuga_nada_coast",
            titleZh: "日輪號 787 系",
            titleEn: "Nichirin 787 Series",
            titleJa: "にちりん 787系",
            scenicTagZh: "日向灘太平洋海景・DX 綠車廂",
            scenicTagEn: "Hyuga-Nada Pacific Coast · DX Green Salon",
            scenicTagJa: "日向灘太平洋海側・DXグリーン"
        ),
        .init(
            trainKey: "kyushuKawasemiYamasemi",
            region: .kyushu,
            routeGroup: .kyushuHohiMain,
            realCarCount: 2,
            seatLayout: .regionalTransverse,
            carWidthMm: 2_900,
            scenicSidePattern: .bothPanoramic,
            outboundScenicSide: .left,
            inboundScenicSide: .right,
            scenicFocus: .mountainValley,
            recommendedCarIndices: [0, 1],
            recommendedSeatBand: .frontRearPanorama,
            junctionKey: nil,
            labelKey: "scenic.kyushu.kawasemi_yamasemi.aso_gorge",
            titleZh: "翡翠 山翡翠",
            titleEn: "Kawasemi Yamasemi",
            titleJa: "かわせみ やませみ",
            scenicTagZh: "雙側全景溪谷窗・阿蘇與球磨山林",
            scenicTagEn: "Dual-Side Gorge Windows · Aso & Kuma Valley",
            scenicTagJa: "両側パノラマ渓谷窓・阿蘇と山林"
        ),
        .init(
            trainKey: "kyushuKiha185",
            region: .kyushu,
            routeGroup: .kyushuHohiMain,
            realCarCount: 2,
            seatLayout: .expressReserved,
            carWidthMm: 2_900,
            scenicSidePattern: .right,
            outboundScenicSide: .right,
            inboundScenicSide: .left,
            scenicFocus: .mountainValley,
            recommendedCarIndices: [0, 1],
            recommendedSeatBand: .standardScenicWindow,
            junctionKey: nil,
            labelKey: "scenic.kyushu.kiha185.aso_five_peaks",
            titleZh: "九州橫斷特急 キハ185",
            titleEn: "Kyushu Odan Limited Express KiHa 185",
            titleJa: "九州横断特急 キハ185系",
            scenicTagZh: "阿蘇五岳火山群景觀側",
            scenicTagEn: "Mount Aso Five Peaks Scenic Side",
            scenicTagJa: "阿蘇五岳・外輪山眺望側"
        ),
        .init(
            trainKey: "kyushu800",
            region: .kyushu,
            routeGroup: .kyushuShinkansen,
            realCarCount: 6,
            seatLayout: .expressReserved,
            carWidthMm: 2_900,
            scenicSidePattern: .right,
            outboundScenicSide: .right,
            inboundScenicSide: .left,
            scenicFocus: .ocean,
            recommendedCarIndices: [0, 5],
            recommendedSeatBand: .shinkansen2x2Window,
            junctionKey: nil,
            labelKey: "scenic.kyushu.tsubame800.yatsushiro_sea",
            titleZh: "九州新幹線 800 系燕號",
            titleEn: "Kyushu Shinkansen 800 Tsubame",
            titleJa: "九州新幹線 800系 つばめ",
            scenicTagZh: "全車 2+2 木紋窗席・八代海景",
            scenicTagEn: "All-2+2 Wood Cabin · Yatsushiro Sea View",
            scenicTagJa: "全車2+2木目シート・八代海眺望"
        ),
        .init(
            trainKey: "n700sKamome",
            region: .kyushu,
            routeGroup: .kyushuNishiShinkansen,
            realCarCount: 6,
            seatLayout: .expressReserved,
            carWidthMm: 2_900,
            scenicSidePattern: .right,
            outboundScenicSide: .right,
            inboundScenicSide: .left,
            scenicFocus: .ocean,
            recommendedCarIndices: [0, 1, 2],
            recommendedSeatBand: .shinkansen2x2Window,
            junctionKey: nil,
            labelKey: "scenic.kyushu.kamome_n700s.omura_bay",
            titleZh: "西九州新幹線 N700S 海鷗號",
            titleEn: "Nishi-Kyushu Shinkansen N700S Kamome",
            titleJa: "西九州新幹線 N700S かもめ",
            scenicTagZh: "1–3 號車 2+2 指定席・大村灣海景",
            scenicTagEn: "Cars 1–3 Reserved 2+2 · Omura Bay View",
            scenicTagJa: "1〜3号車2+2指定席・大村湾海側"
        ),

        // --- Tokyo Metropolitan & Kanto (7 trains) ---
        .init(
            trainKey: "n700s",
            region: .tokyo,
            routeGroup: .tokyoTokaidoShinkansen,
            realCarCount: 16,
            seatLayout: .expressReserved,
            carWidthMm: 3_380,
            scenicSidePattern: .right,
            outboundScenicSide: .right,
            inboundScenicSide: .left,
            scenicFocus: .mountFuji,
            recommendedCarIndices: [6, 10],
            recommendedSeatBand: .fujiSeatE,
            junctionKey: nil,
            labelKey: "scenic.tokyo.tokaido_n700s.mount_fuji_e_seat",
            titleZh: "東海道新幹線 N700S",
            titleEn: "Tokaido Shinkansen N700S",
            titleJa: "東海道新幹線 N700S",
            scenicTagZh: "E 席富士山側・新富士〜三島絕景",
            scenicTagEn: "Seat E Mount Fuji Side · Shin-Fuji View",
            scenicTagJa: "E席富士山側・新富士〜三島絶景"
        ),
        .init(
            trainKey: "jreastE259",
            region: .tokyo,
            routeGroup: .tokyoNaritaCorridor,
            realCarCount: 6,
            seatLayout: .expressReserved,
            carWidthMm: 2_900,
            scenicSidePattern: .left,
            outboundScenicSide: .left,
            inboundScenicSide: .right,
            scenicFocus: .citySkyline,
            recommendedCarIndices: [0, 5],
            recommendedSeatBand: .skylineWindow,
            junctionKey: nil,
            labelKey: "scenic.tokyo.narita_express.tokyo_skyline",
            titleZh: "成田特快 E259 系",
            titleEn: "Narita Express E259 Series",
            titleJa: "成田エクスプレス E259系",
            scenicTagZh: "晴空塔與東京灣東岸天際線",
            scenicTagEn: "Tokyo Skytree & Eastern Tokyo Skyline",
            scenicTagJa: "東京スカイツリー・都会スカイライン"
        ),
        .init(
            trainKey: "jreastE261Saphir",
            region: .tokyo,
            routeGroup: .tokyoIzuCoast,
            realCarCount: 8,
            seatLayout: .expressReserved,
            carWidthMm: 2_900,
            scenicSidePattern: .left,
            outboundScenicSide: .left,
            inboundScenicSide: .right,
            scenicFocus: .ocean,
            recommendedCarIndices: [0, 3, 7],
            recommendedSeatBand: .seaFacingCounter,
            junctionKey: nil,
            labelKey: "scenic.tokyo.saphir_odoriko.sagami_izu_coast",
            titleZh: "藍寶石踴子號 E261 系",
            titleEn: "Saphir Odoriko E261 Series",
            titleJa: "サフィール踊り子 E261系",
            scenicTagZh: "全綠車相模灣海景・4 號餐車面海吧台",
            scenicTagEn: "All-Green Sagami Bay Coast · Car 4 Dining Bar",
            scenicTagJa: "相模湾オーシャンビュー・4号車ヌードルバー"
        ),
        .init(
            trainKey: "odakyuRomancecarGse",
            region: .tokyo,
            routeGroup: .tokyoHakoneCorridor,
            realCarCount: 7,
            seatLayout: .expressReserved,
            carWidthMm: 2_900,
            scenicSidePattern: .bothPanoramic,
            outboundScenicSide: .right,
            inboundScenicSide: .left,
            scenicFocus: .mountFuji,
            recommendedCarIndices: [0, 6],
            recommendedSeatBand: .frontRearPanorama,
            junctionKey: nil,
            labelKey: "scenic.tokyo.romancecar_gse.hakone_fuji_panorama",
            titleZh: "小田急浪漫特快 70000 形 GSE",
            titleEn: "Odakyu Romancecar 70000 GSE",
            titleJa: "小田急ロマンスカー 70000形 GSE",
            scenicTagZh: "1／7 號車全落地展望席・箱根富士山",
            scenicTagEn: "Cars 1 & 7 Glass Observation Decks · Mt. Fuji",
            scenicTagJa: "1・7号車全面展望席・箱根と富士山"
        ),
        .init(
            trainKey: "jreastE233_3000",
            region: .tokyo,
            routeGroup: .tokyoIzuCoast,
            realCarCount: 15,
            seatLayout: .regionalTransverse,
            carWidthMm: 2_900,
            scenicSidePattern: .left,
            outboundScenicSide: .left,
            inboundScenicSide: .right,
            scenicFocus: .ocean,
            recommendedCarIndices: [3, 4],
            recommendedSeatBand: .doubleDeckerUpper,
            junctionKey: nil,
            labelKey: "scenic.tokyo.tokaido_e233.double_deck_sagami_bay",
            titleZh: "東海道線 E233-3000 雙層綠車",
            titleEn: "Tokaido Line E233-3000 Double-Decker Green",
            titleJa: "東海道線 E233系3000番台 グリーン車",
            scenicTagZh: "4／5 號車二樓高視角相模灣海景",
            scenicTagEn: "Cars 4 & 5 Upper Deck · Sagami Bay Coast",
            scenicTagJa: "4・5号車2階席・相模湾オーシャンビュー"
        ),
        .init(
            trainKey: "keikyu2100",
            region: .tokyo,
            routeGroup: .tokyoBayMiura,
            realCarCount: 8,
            seatLayout: .regionalTransverse,
            carWidthMm: 2_900,
            scenicSidePattern: .left,
            outboundScenicSide: .left,
            inboundScenicSide: .right,
            scenicFocus: .ocean,
            recommendedCarIndices: [0, 7],
            recommendedSeatBand: .frontRearPanorama,
            junctionKey: nil,
            labelKey: "scenic.tokyo.keikyu2100.tokyo_bay_front_cross",
            titleZh: "京急 2100 形快特",
            titleEn: "Keikyu 2100 Series Rapid",
            titleJa: "京急 2100形 快特",
            scenicTagZh: "1／8 號車最前排展望交叉席・東京灣",
            scenicTagEn: "Cars 1 & 8 Front-Row Cross Seats · Tokyo Bay",
            scenicTagJa: "1・8号車前面展望クロスシート・東京湾"
        ),
        .init(
            trainKey: "yurikamome7300",
            region: .tokyo,
            routeGroup: .tokyoBayMiura,
            realCarCount: 6,
            seatLayout: .commuterLongitudinal,
            carWidthMm: 2_900,
            scenicSidePattern: .bothPanoramic,
            outboundScenicSide: .left,
            inboundScenicSide: .right,
            scenicFocus: .citySkyline,
            recommendedCarIndices: [0, 5],
            recommendedSeatBand: .frontRearPanorama,
            junctionKey: nil,
            labelKey: "scenic.tokyo.yurikamome7300.rainbow_bridge_skyline",
            titleZh: "百合海鷗號 7300 系",
            titleEn: "Yurikamome 7300 Series",
            titleJa: "ゆりかもめ 7300系",
            scenicTagZh: "無人駕駛首尾景觀窗・彩虹大橋天際線",
            scenicTagEn: "Driverless End Windows · Rainbow Bridge Skyline",
            scenicTagJa: "無人先頭展望席・レインボーブリッジ夜景"
        ),

        // --- Keihanshin / Kansai (6 trains) ---
        .init(
            trainKey: "jrWest287Kuroshio",
            region: .keihanshin,
            routeGroup: .kansaiKinokuniCoast,
            realCarCount: 6,
            seatLayout: .expressReserved,
            carWidthMm: 2_900,
            scenicSidePattern: .right,
            outboundScenicSide: .right,
            inboundScenicSide: .left,
            scenicFocus: .ocean,
            recommendedCarIndices: [0, 5],
            recommendedSeatBand: .oceanScenicWindow,
            junctionKey: nil,
            labelKey: "scenic.keihanshin.kuroshio287.pacific_kii_coast",
            titleZh: "特急黑潮號 287 系",
            titleEn: "Limited Express Kuroshio 287 Series",
            titleJa: "特急くろしお 287系",
            scenicTagZh: "紀伊水道與熊野灘太平洋海景側",
            scenicTagEn: "Kii Channel & Pacific Ocean Coast Side",
            scenicTagJa: "紀伊水道・太平洋オーシャンビュー側"
        ),
        .init(
            trainKey: "jrWest683Thunderbird",
            region: .keihanshin,
            routeGroup: .kansaiKoseiBiwa,
            realCarCount: 9,
            seatLayout: .expressReserved,
            carWidthMm: 2_900,
            scenicSidePattern: .right,
            outboundScenicSide: .right,
            inboundScenicSide: .left,
            scenicFocus: .lake,
            recommendedCarIndices: [0, 8],
            recommendedSeatBand: .lakeViewWindow,
            junctionKey: nil,
            labelKey: "scenic.keihanshin.thunderbird683.lake_biwa_kosei",
            titleZh: "特急雷鳥號 683 系",
            titleEn: "Limited Express Thunderbird 683 Series",
            titleJa: "特急サンダーバード 683系",
            scenicTagZh: "湖西線琵琶湖側全景窗席",
            scenicTagEn: "Kosei Line Lake Biwa Scenic Side",
            scenicTagJa: "湖西線・琵琶湖眺望側"
        ),
        .init(
            trainKey: "hankyu7000Garaku",
            region: .keihanshin,
            routeGroup: .kansaiHankyuKyoto,
            realCarCount: 6,
            seatLayout: .regionalTransverse,
            carWidthMm: 2_900,
            scenicSidePattern: .bothPanoramic,
            outboundScenicSide: .left,
            inboundScenicSide: .right,
            scenicFocus: .ancientGarden,
            recommendedCarIndices: [1, 2, 3, 4],
            recommendedSeatBand: .kyotoGardenSalon,
            junctionKey: nil,
            labelKey: "scenic.keihanshin.kyo_train_garaku.kyoto_garden_salon",
            titleZh: "阪急京とれいん 雅洛",
            titleEn: "Hankyu Kyo-Train Garaku",
            titleJa: "阪急 京とれいん 雅洛",
            scenicTagZh: "2／5 號車京町家坪庭・3／4 號車面窗座席",
            scenicTagEn: "Cars 2 & 5 Kyoto Gardens · Cars 3 & 4 Window Seats",
            scenicTagJa: "2・5号車坪庭・3・4号車窓向き座席"
        ),
        .init(
            trainKey: "jrWest281",
            region: .keihanshin,
            routeGroup: .kansaiAirportBay,
            realCarCount: 6,
            seatLayout: .expressReserved,
            carWidthMm: 2_900,
            scenicSidePattern: .right,
            outboundScenicSide: .right,
            inboundScenicSide: .left,
            scenicFocus: .ocean,
            recommendedCarIndices: [0, 5],
            recommendedSeatBand: .oceanScenicWindow,
            junctionKey: nil,
            labelKey: "scenic.keihanshin.haruka281.osaka_bay_sky_bridge",
            titleZh: "特急遙號 281 系",
            titleEn: "Limited Express Haruka 281 Series",
            titleJa: "特急はるか 281系",
            scenicTagZh: "大阪灣與關西機場聯絡橋海景側",
            scenicTagEn: "Osaka Bay & Sky Gate Bridge View Side",
            scenicTagJa: "大阪湾・関西空港連絡橋海側"
        ),
        .init(
            trainKey: "keihan8000",
            region: .keihanshin,
            routeGroup: .kansaiKeihanKyoto,
            realCarCount: 8,
            seatLayout: .regionalTransverse,
            carWidthMm: 2_900,
            scenicSidePattern: .right,
            outboundScenicSide: .right,
            inboundScenicSide: .left,
            scenicFocus: .ancientGarden,
            recommendedCarIndices: [3, 5],
            recommendedSeatBand: .doubleDeckerUpper,
            junctionKey: nil,
            labelKey: "scenic.keihanshin.keihan8000.double_deck_higashiyama",
            titleZh: "京阪 8000 系雙層特急",
            titleEn: "Keihan 8000 Series Double-Decker",
            titleJa: "京阪 8000系 ダブルデッカー特急",
            scenicTagZh: "4 號雙層車廂二樓・伏見東山古都景觀",
            scenicTagEn: "Car 4 Double-Decker Upper · Fushimi & Higashiyama",
            scenicTagJa: "4号車ダブルデッカー2階・伏見東山眺望"
        ),
        .init(
            trainKey: "kintetsu80000",
            region: .keihanshin,
            routeGroup: .kansaiKintetsuMeihan,
            realCarCount: 6,
            seatLayout: .expressReserved,
            carWidthMm: 2_900,
            scenicSidePattern: .bothPanoramic,
            outboundScenicSide: .right,
            inboundScenicSide: .left,
            scenicFocus: .citySkyline,
            recommendedCarIndices: [0, 5],
            recommendedSeatBand: .highDeckObservation,
            junctionKey: nil,
            labelKey: "scenic.keihanshin.hinotori80000.high_deck_meihan_skyline",
            titleZh: "近鐵 80000 系火之鳥",
            titleEn: "Kintetsu 80000 Series Hinotori",
            titleJa: "近鉄 80000系 ひのとり",
            scenicTagZh: "1／6 號高地板尊榮展望車・名阪天際線",
            scenicTagEn: "Cars 1 & 6 High-Deck Premium · Meihan Skyline",
            scenicTagJa: "1・6号車ハイデッカープレミアム展望"
        ),
    ]

    // MARK: Twelve real-world scenarios

    public static let scenarios: [Map3DScenicCatalogScenario] = [
        .init(
            id: "S01", region: .kyushu,
            titleZh: "由布院之森雙向慈恩瀑布景觀側切換",
            titleEn: "Yufuin no Mori bidirectional Jion Falls window side flip",
            focus: .directionSide, caseIDs: ["V01", "V02"]
        ),
        .init(
            id: "S02", region: .kyushu,
            titleZh: "阿蘇男孩 1／4 號車全景展望席與中間車廂導引",
            titleEn: "ASO BOY! Cars 1 & 4 panorama lounges and mid-car guidance",
            focus: .carRecommendation, caseIDs: ["V03", "V04"]
        ),
        .init(
            id: "S03", region: .kyushu,
            titleZh: "指宿之玉手箱雙向錦江灣面海吧台側",
            titleEn: "Ibusuki no Tamatebako bidirectional Kinko Bay counter side",
            focus: .directionSide, caseIDs: ["V05", "V06"]
        ),
        .init(
            id: "S04", region: .kyushu,
            titleZh: "883／885 音速號小倉方向反轉前後別府灣側",
            titleEn: "Sonic 883 & 885 pre/post-Kokura junction reversal for Beppu Bay",
            focus: .junctionReversal, caseIDs: ["V07", "V08", "V09", "V10"]
        ),
        .init(
            id: "S05", region: .kyushu,
            titleZh: "783 綠號／豪斯登堡早岐併解結與方向反轉",
            titleEn: "Midori / Huis Ten Bosch 783 Haiki split and reversal",
            focus: .junctionReversal, caseIDs: ["V11", "V12"]
        ),
        .init(
            id: "S06", region: .tokyo,
            titleZh: "東海道新幹線 N700S 雙向 E 席富士山鎖定",
            titleEn: "Tokaido Shinkansen N700S bidirectional Seat E Mount Fuji lock",
            focus: .directionSide, caseIDs: ["V13", "V14"]
        ),
        .init(
            id: "S07", region: .tokyo,
            titleZh: "成田特快天際線查詢與未知列車安全退路",
            titleEn: "Narita Express skyline lookup and unknown train fallback",
            focus: .catalogLookup, caseIDs: ["V15", "V16"]
        ),
        .init(
            id: "S08", region: .tokyo,
            titleZh: "小田急 GSE 與百合海鷗號越界車廂夾緊與展望推薦",
            titleEn: "Odakyu GSE and Yurikamome out-of-range car clamping and panorama pick",
            focus: .carRecommendation, caseIDs: ["V17", "V18"]
        ),
        .init(
            id: "S09", region: .keihanshin,
            titleZh: "黑潮號紀伊水道太平洋海景側",
            titleEn: "Kuroshio 287 Kii Channel Pacific ocean side",
            focus: .directionSide, caseIDs: ["V19"]
        ),
        .init(
            id: "S10", region: .keihanshin,
            titleZh: "雷鳥號湖西線返程琵琶湖景觀側",
            titleEn: "Thunderbird 683 inbound Kosei Line Lake Biwa side",
            focus: .directionSide, caseIDs: ["V20"]
        ),
        .init(
            id: "S11", region: .keihanshin,
            titleZh: "阪急京とれいん雅洛坪庭車與京阪 8000 雙層車導引",
            titleEn: "Hankyu Kyo-Train Garaku garden salon and Keihan 8000 double-decker pick",
            focus: .carRecommendation, caseIDs: ["V21", "V22"]
        ),
        .init(
            id: "S12", region: .kyushu,
            titleZh: "西九州海鷗號忽略非折返旗標與日輪號海景側查詢",
            titleEn: "Kamome ignores non-junction reversal flag and Nichirin ocean lookup",
            focus: .catalogLookup, caseIDs: ["V23", "V24"]
        ),
    ]

    // MARK: Twenty-four worked cases (pinned to exact Swift & Kotlin parity lines)

    public static let cases: [Map3DScenicCatalogCase] = [
        .init(
            id: "V01", scenarioID: "S01", focus: .directionSide,
            query: .init(trainKey: "kyushuYufuinNoMori", travelDirection: .outbound, carIndex: 0, isReversedAfterJunction: false),
            expectedLine: "V01 status=matchedRecommendedCar key=kyushuYufuinNoMori reg=kyushu grp=kyushuKyudaiMain cars=5 car=0 clamped=false pat=right side=right phys=right col=D pano=false rev=false junc=none foc=waterfall recCar=true nearCar=0 band=highDeckObservation score=580 lbl=scenic.kyushu.yufuin_no_mori.jion_falls"
        ),
        .init(
            id: "V02", scenarioID: "S01", focus: .directionSide,
            query: .init(trainKey: "kyushuYufuinNoMori", travelDirection: .inbound, carIndex: 4, isReversedAfterJunction: false),
            expectedLine: "V02 status=matchedRecommendedCar key=kyushuYufuinNoMori reg=kyushu grp=kyushuKyudaiMain cars=5 car=4 clamped=false pat=right side=left phys=right col=D pano=false rev=false junc=none foc=waterfall recCar=true nearCar=4 band=highDeckObservation score=580 lbl=scenic.kyushu.yufuin_no_mori.jion_falls"
        ),
        .init(
            id: "V03", scenarioID: "S02", focus: .carRecommendation,
            query: .init(trainKey: "kyushuAsoboy", travelDirection: .outbound, carIndex: 0, isReversedAfterJunction: false),
            expectedLine: "V03 status=matchedRecommendedCar key=kyushuAsoboy reg=kyushu grp=kyushuHohiMain cars=4 car=0 clamped=false pat=bothPanoramic side=right phys=right col=D pano=true rev=false junc=none foc=mountainValley recCar=true nearCar=0 band=frontRearPanorama score=560 lbl=scenic.kyushu.asoboy.panorama_caldera"
        ),
        .init(
            id: "V04", scenarioID: "S02", focus: .carRecommendation,
            query: .init(trainKey: "kyushuAsoboy", travelDirection: .outbound, carIndex: 2, isReversedAfterJunction: false),
            expectedLine: "V04 status=matchedStandardCar key=kyushuAsoboy reg=kyushu grp=kyushuHohiMain cars=4 car=2 clamped=false pat=bothPanoramic side=right phys=right col=D pano=true rev=false junc=none foc=mountainValley recCar=false nearCar=3 band=frontRearPanorama score=460 lbl=scenic.kyushu.asoboy.panorama_caldera"
        ),
        .init(
            id: "V05", scenarioID: "S03", focus: .directionSide,
            query: .init(trainKey: "kyushuTamatebako", travelDirection: .outbound, carIndex: 0, isReversedAfterJunction: false),
            expectedLine: "V05 status=matchedRecommendedCar key=kyushuTamatebako reg=kyushu grp=kyushuIbusukiMakurazaki cars=2 car=0 clamped=false pat=left side=left phys=left col=A pano=false rev=false junc=none foc=ocean recCar=true nearCar=0 band=seaFacingCounter score=570 lbl=scenic.kyushu.tamatebako.kinko_bay_bar"
        ),
        .init(
            id: "V06", scenarioID: "S03", focus: .directionSide,
            query: .init(trainKey: "kyushuTamatebako", travelDirection: .inbound, carIndex: 1, isReversedAfterJunction: false),
            expectedLine: "V06 status=matchedRecommendedCar key=kyushuTamatebako reg=kyushu grp=kyushuIbusukiMakurazaki cars=2 car=1 clamped=false pat=left side=right phys=left col=A pano=false rev=false junc=none foc=ocean recCar=true nearCar=1 band=seaFacingCounter score=570 lbl=scenic.kyushu.tamatebako.kinko_bay_bar"
        ),
        .init(
            id: "V07", scenarioID: "S04", focus: .junctionReversal,
            query: .init(trainKey: "kyushu883", travelDirection: .outbound, carIndex: 0, isReversedAfterJunction: false),
            expectedLine: "V07 status=matchedRecommendedCar key=kyushu883 reg=kyushu grp=kyushuNippoMain cars=7 car=0 clamped=false pat=reversesAtJunction side=right phys=right col=D pano=false rev=false junc=kokura foc=ocean recCar=true nearCar=0 band=junctionReversalScenic score=570 lbl=scenic.kyushu.sonic883.kokura_beppu_bay"
        ),
        .init(
            id: "V08", scenarioID: "S04", focus: .junctionReversal,
            query: .init(trainKey: "kyushu883", travelDirection: .outbound, carIndex: 0, isReversedAfterJunction: true),
            expectedLine: "V08 status=matchedRecommendedCar key=kyushu883 reg=kyushu grp=kyushuNippoMain cars=7 car=0 clamped=false pat=reversesAtJunction side=left phys=right col=D pano=false rev=true junc=kokura foc=ocean recCar=true nearCar=0 band=junctionReversalScenic score=570 lbl=scenic.kyushu.sonic883.kokura_beppu_bay"
        ),
        .init(
            id: "V09", scenarioID: "S04", focus: .junctionReversal,
            query: .init(trainKey: "kyushu885", travelDirection: .inbound, carIndex: 3, isReversedAfterJunction: false),
            expectedLine: "V09 status=matchedStandardCar key=kyushu885 reg=kyushu grp=kyushuNippoMain cars=6 car=3 clamped=false pat=reversesAtJunction side=right phys=right col=D pano=false rev=false junc=kokura foc=ocean recCar=false nearCar=5 band=junctionReversalScenic score=470 lbl=scenic.kyushu.sonic885.kokura_beppu_bay"
        ),
        .init(
            id: "V10", scenarioID: "S04", focus: .junctionReversal,
            query: .init(trainKey: "kyushu885", travelDirection: .inbound, carIndex: 5, isReversedAfterJunction: true),
            expectedLine: "V10 status=matchedRecommendedCar key=kyushu885 reg=kyushu grp=kyushuNippoMain cars=6 car=5 clamped=false pat=reversesAtJunction side=left phys=right col=D pano=false rev=true junc=kokura foc=ocean recCar=true nearCar=5 band=junctionReversalScenic score=570 lbl=scenic.kyushu.sonic885.kokura_beppu_bay"
        ),
        .init(
            id: "V11", scenarioID: "S05", focus: .junctionReversal,
            query: .init(trainKey: "kyushu783", travelDirection: .outbound, carIndex: 4, isReversedAfterJunction: false),
            expectedLine: "V11 status=matchedRecommendedCar key=kyushu783 reg=kyushu grp=kyushuSaseboOmura cars=8 car=4 clamped=false pat=reversesAtJunction side=right phys=right col=D pano=false rev=false junc=haiki foc=ocean recCar=true nearCar=4 band=coupledSplitPanorama score=570 lbl=scenic.kyushu.midori_htb783.haiki_sasebo_bay"
        ),
        .init(
            id: "V12", scenarioID: "S05", focus: .junctionReversal,
            query: .init(trainKey: "kyushu783", travelDirection: .outbound, carIndex: 0, isReversedAfterJunction: true),
            expectedLine: "V12 status=matchedRecommendedCar key=kyushu783 reg=kyushu grp=kyushuSaseboOmura cars=8 car=0 clamped=false pat=reversesAtJunction side=left phys=right col=D pano=false rev=true junc=haiki foc=ocean recCar=true nearCar=0 band=coupledSplitPanorama score=570 lbl=scenic.kyushu.midori_htb783.haiki_sasebo_bay"
        ),
        .init(
            id: "V13", scenarioID: "S06", focus: .directionSide,
            query: .init(trainKey: "n700s", travelDirection: .outbound, carIndex: 6, isReversedAfterJunction: false),
            expectedLine: "V13 status=matchedRecommendedCar key=n700s reg=tokyo grp=tokyoTokaidoShinkansen cars=16 car=6 clamped=false pat=right side=right phys=right col=E pano=false rev=false junc=none foc=mountFuji recCar=true nearCar=6 band=fujiSeatE score=600 lbl=scenic.tokyo.tokaido_n700s.mount_fuji_e_seat"
        ),
        .init(
            id: "V14", scenarioID: "S06", focus: .directionSide,
            query: .init(trainKey: "n700s", travelDirection: .inbound, carIndex: 10, isReversedAfterJunction: false),
            expectedLine: "V14 status=matchedRecommendedCar key=n700s reg=tokyo grp=tokyoTokaidoShinkansen cars=16 car=10 clamped=false pat=right side=left phys=right col=E pano=false rev=false junc=none foc=mountFuji recCar=true nearCar=10 band=fujiSeatE score=600 lbl=scenic.tokyo.tokaido_n700s.mount_fuji_e_seat"
        ),
        .init(
            id: "V15", scenarioID: "S07", focus: .catalogLookup,
            query: .init(trainKey: "jreastE259", travelDirection: .outbound, carIndex: 5, isReversedAfterJunction: false),
            expectedLine: "V15 status=matchedRecommendedCar key=jreastE259 reg=tokyo grp=tokyoNaritaCorridor cars=6 car=5 clamped=false pat=left side=left phys=left col=A pano=false rev=false junc=none foc=citySkyline recCar=true nearCar=5 band=skylineWindow score=550 lbl=scenic.tokyo.narita_express.tokyo_skyline"
        ),
        .init(
            id: "V16", scenarioID: "S07", focus: .catalogLookup,
            query: .init(trainKey: "unknownLocal999", travelDirection: .inbound, carIndex: 3, isReversedAfterJunction: true),
            expectedLine: "V16 status=unknownTrainFallback key=unknownLocal999 reg=none grp=none cars=1 car=0 clamped=true pat=none side=right phys=left col=A pano=false rev=false junc=none foc=none recCar=false nearCar=0 band=none score=0 lbl=scenic.fallback.standard_window"
        ),
        .init(
            id: "V17", scenarioID: "S08", focus: .carRecommendation,
            query: .init(trainKey: "odakyuRomancecarGse", travelDirection: .outbound, carIndex: 99, isReversedAfterJunction: false),
            expectedLine: "V17 status=matchedRecommendedCar key=odakyuRomancecarGse reg=tokyo grp=tokyoHakoneCorridor cars=7 car=6 clamped=true pat=bothPanoramic side=right phys=right col=D pano=true rev=false junc=none foc=mountFuji recCar=true nearCar=6 band=frontRearPanorama score=600 lbl=scenic.tokyo.romancecar_gse.hakone_fuji_panorama"
        ),
        .init(
            id: "V18", scenarioID: "S08", focus: .carRecommendation,
            query: .init(trainKey: "yurikamome7300", travelDirection: .outbound, carIndex: -2, isReversedAfterJunction: false),
            expectedLine: "V18 status=matchedRecommendedCar key=yurikamome7300 reg=tokyo grp=tokyoBayMiura cars=6 car=0 clamped=true pat=bothPanoramic side=left phys=left col=L pano=true rev=false junc=none foc=citySkyline recCar=true nearCar=0 band=frontRearPanorama score=550 lbl=scenic.tokyo.yurikamome7300.rainbow_bridge_skyline"
        ),
        .init(
            id: "V19", scenarioID: "S09", focus: .directionSide,
            query: .init(trainKey: "jrWest287Kuroshio", travelDirection: .outbound, carIndex: 0, isReversedAfterJunction: false),
            expectedLine: "V19 status=matchedRecommendedCar key=jrWest287Kuroshio reg=keihanshin grp=kansaiKinokuniCoast cars=6 car=0 clamped=false pat=right side=right phys=right col=D pano=false rev=false junc=none foc=ocean recCar=true nearCar=0 band=oceanScenicWindow score=570 lbl=scenic.keihanshin.kuroshio287.pacific_kii_coast"
        ),
        .init(
            id: "V20", scenarioID: "S10", focus: .directionSide,
            query: .init(trainKey: "jrWest683Thunderbird", travelDirection: .inbound, carIndex: 8, isReversedAfterJunction: false),
            expectedLine: "V20 status=matchedRecommendedCar key=jrWest683Thunderbird reg=keihanshin grp=kansaiKoseiBiwa cars=9 car=8 clamped=false pat=right side=left phys=right col=D pano=false rev=false junc=none foc=lake recCar=true nearCar=8 band=lakeViewWindow score=570 lbl=scenic.keihanshin.thunderbird683.lake_biwa_kosei"
        ),
        .init(
            id: "V21", scenarioID: "S11", focus: .carRecommendation,
            query: .init(trainKey: "hankyu7000Garaku", travelDirection: .outbound, carIndex: 1, isReversedAfterJunction: false),
            expectedLine: "V21 status=matchedRecommendedCar key=hankyu7000Garaku reg=keihanshin grp=kansaiHankyuKyoto cars=6 car=1 clamped=false pat=bothPanoramic side=left phys=left col=A pano=true rev=false junc=none foc=ancientGarden recCar=true nearCar=1 band=kyotoGardenSalon score=560 lbl=scenic.keihanshin.kyo_train_garaku.kyoto_garden_salon"
        ),
        .init(
            id: "V22", scenarioID: "S11", focus: .carRecommendation,
            query: .init(trainKey: "keihan8000", travelDirection: .outbound, carIndex: 4, isReversedAfterJunction: false),
            expectedLine: "V22 status=matchedStandardCar key=keihan8000 reg=keihanshin grp=kansaiKeihanKyoto cars=8 car=4 clamped=false pat=right side=right phys=right col=D pano=false rev=false junc=none foc=ancientGarden recCar=false nearCar=3 band=doubleDeckerUpper score=460 lbl=scenic.keihanshin.keihan8000.double_deck_higashiyama"
        ),
        .init(
            id: "V23", scenarioID: "S12", focus: .catalogLookup,
            query: .init(trainKey: "n700sKamome", travelDirection: .outbound, carIndex: 1, isReversedAfterJunction: true),
            expectedLine: "V23 status=matchedRecommendedCar key=n700sKamome reg=kyushu grp=kyushuNishiShinkansen cars=6 car=1 clamped=false pat=right side=right phys=right col=D pano=false rev=false junc=none foc=ocean recCar=true nearCar=1 band=shinkansen2x2Window score=570 lbl=scenic.kyushu.kamome_n700s.omura_bay"
        ),
        .init(
            id: "V24", scenarioID: "S12", focus: .catalogLookup,
            query: .init(trainKey: "kyushu787", travelDirection: .inbound, carIndex: 2, isReversedAfterJunction: false),
            expectedLine: "V24 status=matchedStandardCar key=kyushu787 reg=kyushu grp=kyushuNippoSouth cars=6 car=2 clamped=false pat=left side=right phys=left col=A pano=false rev=false junc=none foc=ocean recCar=false nearCar=3 band=greenSalonWindow score=470 lbl=scenic.kyushu.nichirin787.hyuga_nada_coast"
        ),
    ]

    /// What is wrong with the catalog registry; empty when every invariant holds.
    public static func problems() -> [String] {
        var found: [String] = []
        if kyushuTrainCount + tokyoTrainCount + keihanshinTrainCount != catalogTrainCount {
            found.append("region counts do not sum to catalogTrainCount")
        }
        if entries.count != catalogTrainCount {
            found.append("\(entries.count) entries, not \(catalogTrainCount)")
        }
        if entries.filter({ $0.region == .kyushu }).count != kyushuTrainCount {
            found.append("kyushu entry count does not match kyushuTrainCount")
        }
        if entries.filter({ $0.region == .tokyo }).count != tokyoTrainCount {
            found.append("tokyo entry count does not match tokyoTrainCount")
        }
        if entries.filter({ $0.region == .keihanshin }).count != keihanshinTrainCount {
            found.append("keihanshin entry count does not match keihanshinTrainCount")
        }
        if !(minRealCarCount >= Map3DPassengerWindowSeatRegistry.minCarCount &&
             minRealCarCount < maxRealCarCount &&
             maxRealCarCount <= Map3DPassengerWindowSeatRegistry.maxCarCount) {
            found.append("real car count bounds out of range")
        }
        if standardCarWidthMm != Map3DPassengerWindowSeatRegistry.defaultCarWidthMm {
            found.append("standardCarWidthMm does not align with Decision 2064 defaultCarWidthMm")
        }
        if shinkansenCarWidthMm < Map3DPassengerWindowSeatRegistry.wideBodyWidthThresholdMm {
            found.append("shinkansenCarWidthMm is below Decision 2064 wideBodyWidthThresholdMm")
        }
        if panoramicSideBonusScore + primaryPanoramicTieBonusScore != scenicSideMatchBonusScore {
            found.append("panoramic side score plus tie bonus does not equal scenicSideMatchBonusScore")
        }
        var seenKeys = Set<String>()
        var seenLabels = Set<String>()
        for entry in entries {
            if !seenKeys.insert(entry.trainKey).inserted {
                found.append("duplicate trainKey \(entry.trainKey)")
            }
            if !seenLabels.insert(entry.labelKey).inserted {
                found.append("duplicate labelKey \(entry.labelKey)")
            }
            if region(for: entry.routeGroup) != entry.region {
                found.append("\(entry.trainKey) routeGroup \(entry.routeGroup.rawValue) does not match region \(entry.region.rawValue)")
            }
            if entry.realCarCount < minRealCarCount || entry.realCarCount > maxRealCarCount {
                found.append("\(entry.trainKey) realCarCount \(entry.realCarCount) out of range")
            }
            if entry.carWidthMm < Map3DPassengerWindowSeatRegistry.minCarWidthMm ||
               entry.carWidthMm > Map3DPassengerWindowSeatRegistry.maxCarWidthMm {
                found.append("\(entry.trainKey) carWidthMm \(entry.carWidthMm) out of Decision 2064 bounds")
            }
            if entry.recommendedCarIndices.isEmpty {
                found.append("\(entry.trainKey) has no recommendedCarIndices")
            }
            var prevCar = -1
            for car in entry.recommendedCarIndices {
                if car < 0 || car >= entry.realCarCount {
                    found.append("\(entry.trainKey) recommended car \(car) out of 0..<\(entry.realCarCount)")
                }
                if car <= prevCar {
                    found.append("\(entry.trainKey) recommendedCarIndices not strictly ascending")
                }
                prevCar = car
            }
            switch entry.scenicSidePattern {
            case .left:
                if entry.outboundScenicSide != .left || entry.inboundScenicSide != .right {
                    found.append("\(entry.trainKey) left pattern sides mismatch")
                }
                if entry.junctionKey != nil {
                    found.append("\(entry.trainKey) non-reversing train carries junctionKey")
                }
            case .right:
                if entry.outboundScenicSide != .right || entry.inboundScenicSide != .left {
                    found.append("\(entry.trainKey) right pattern sides mismatch")
                }
                if entry.junctionKey != nil {
                    found.append("\(entry.trainKey) non-reversing train carries junctionKey")
                }
            case .bothPanoramic:
                if entry.outboundScenicSide.opposite != entry.inboundScenicSide {
                    found.append("\(entry.trainKey) panoramic primary sides are not opposite")
                }
                if entry.junctionKey != nil {
                    found.append("\(entry.trainKey) panoramic train carries junctionKey")
                }
            case .reversesAtJunction:
                if entry.junctionKey == nil || entry.junctionKey?.isEmpty == true {
                    found.append("\(entry.trainKey) reversesAtJunction missing junctionKey")
                }
            }
            if entry.titleZh.isEmpty || entry.titleEn.isEmpty || entry.titleJa.isEmpty ||
               entry.scenicTagZh.isEmpty || entry.scenicTagEn.isEmpty || entry.scenicTagJa.isEmpty {
                found.append("\(entry.trainKey) has empty trilingual text")
            }
        }
        if Set(entries.map(\.scenicSidePattern)) != Set(Map3DScenicSidePattern.allCases) {
            found.append("a scenicSidePattern has no catalog entry")
        }
        if Set(entries.map(\.scenicFocus)) != Set(Map3DScenicFocus.allCases) {
            found.append("a scenicFocus has no catalog entry")
        }
        if Set(entries.map(\.seatLayout)) != Set(Map3DPassengerSeatLayout.allCases) {
            found.append("a Decision 2064 seatLayout has no catalog entry")
        }
        var constNames = Set<String>()
        for constant in constants where !constNames.insert(constant.name).inserted {
            found.append("constant \(constant.name) listed twice")
        }
        if scenarios.count != scenarioCount {
            found.append("\(scenarios.count) scenarios, not \(scenarioCount)")
        }
        if cases.count != workedCaseCount {
            found.append("\(cases.count) cases, not \(workedCaseCount)")
        }
        if Set(scenarios.map(\.id)).count != scenarios.count { found.append("duplicate scenario id") }
        if Set(cases.map(\.id)).count != cases.count { found.append("duplicate case id") }
        if Set(scenarios.map(\.region)) != Set(Map3DScenicTrainRegion.allCases) {
            found.append("a region has no scenario")
        }
        if Set(scenarios.map(\.focus)) != Set(Map3DScenicCatalogCaseFocus.allCases) {
            found.append("a focus has no scenario")
        }
        for (index, item) in cases.enumerated() {
            let expectedID = String(format: "V%02d", index + 1)
            if item.id != expectedID { found.append("case \(index + 1) is \(item.id), not \(expectedID)") }
            if !item.expectedLine.hasPrefix(item.id + " ") {
                found.append("\(item.id) expectedLine does not start with its id")
            }
            guard let scenario = scenarios.first(where: { $0.id == item.scenarioID }) else {
                found.append("\(item.id) names unknown scenario \(item.scenarioID)")
                continue
            }
            if !scenario.caseIDs.contains(item.id) { found.append("\(scenario.id) does not list \(item.id)") }
            if scenario.focus != item.focus { found.append("\(item.id) focus differs from \(scenario.id)") }
        }
        for scenario in scenarios {
            if scenario.caseIDs.isEmpty { found.append("\(scenario.id) has no case") }
            for caseID in scenario.caseIDs where !cases.contains(where: { $0.id == caseID && $0.scenarioID == scenario.id }) {
                found.append("\(scenario.id) lists \(caseID), which is not its case")
            }
        }
        return found
    }
}
