// Decision 2263: 1.1 industry freight supply chains and regional contract
// campaign rules (`IndustryFreightChain`).
//
// Values only: integer and permille constants, the five active regions, the
// five industry node kinds, multi-stage supply chain recipes, regional
// campaign chapters, campaign ranks, and sixteen cross-platform worked cases
// pinned by FNV-1a 64-bit digests. The pure stateless engine lives in
// `IndustryFreightChainEngine.swift`.
//
// Whole integers only (`Int64`, `Int`, `UInt64`): tonnage in whole metric
// tons, durations in whole days, ratios in thousandths (`Permille`), and
// rewards in whole credit units. Zero floating-point types appear anywhere in
// this contract. Nothing here touches `GameCore`, saves (locked at v131), or
// any UI screen yet.
//
// Android mirrors this file 1:1 in `IndustryFreightChainSpec.kt`: change the
// two together.

// MARK: - Core Enumerations

/// The five active regions supported by the industry freight campaign.
public enum IndustryFreightRegion: String, CaseIterable, Hashable, Sendable, Codable {
    case taiwan = "tw"
    case hongKong = "hk"
    case kyushu = "jp-kyushu"
    case kansai = "jp-kansai"
    case rovaniemi = "fi-rovaniemi"

    /// Canonical campaign ordering, 0 to 4.
    public var order: Int {
        switch self {
        case .taiwan: 0
        case .hongKong: 1
        case .kyushu: 2
        case .kansai: 3
        case .rovaniemi: 4
        }
    }

    public var titleZH: String {
        switch self {
        case .taiwan: "台灣"
        case .hongKong: "香港"
        case .kyushu: "九州"
        case .kansai: "關西"
        case .rovaniemi: "羅瓦涅米"
        }
    }

    public var titleEN: String {
        switch self {
        case .taiwan: "Taiwan"
        case .hongKong: "Hong Kong"
        case .kyushu: "Kyushu"
        case .kansai: "Kansai"
        case .rovaniemi: "Rovaniemi"
        }
    }

    public var titleJA: String {
        switch self {
        case .taiwan: "台湾"
        case .hongKong: "香港"
        case .kyushu: "九州"
        case .kansai: "関西"
        case .rovaniemi: "ロヴァニエミ"
        }
    }
}

/// The five industry node categories participating in freight chains.
public enum IndustryFreightNodeKind: String, CaseIterable, Hashable, Sendable, Codable {
    case port = "port"
    case agriculture = "agriculture"
    case industrial = "industrial"
    case warehouse = "warehouse"
    case forestry = "forestry"

    public var order: Int {
        switch self {
        case .port: 0
        case .agriculture: 1
        case .industrial: 2
        case .warehouse: 3
        case .forestry: 4
        }
    }

    public var titleZH: String {
        switch self {
        case .port: "港口"
        case .agriculture: "農產"
        case .industrial: "工業"
        case .warehouse: "倉儲"
        case .forestry: "林業"
        }
    }

    public var titleEN: String {
        switch self {
        case .port: "Port"
        case .agriculture: "Agriculture"
        case .industrial: "Industrial"
        case .warehouse: "Warehouse"
        case .forestry: "Forestry"
        }
    }

    public var titleJA: String {
        switch self {
        case .port: "港湾"
        case .agriculture: "農産"
        case .industrial: "工業"
        case .warehouse: "倉庫"
        case .forestry: "林業"
        }
    }
}

/// Generic commodity classes flowing along multi-stage freight chains.
public enum IndustryFreightCommodity: String, CaseIterable, Hashable, Sendable, Codable {
    case rawTimber = "raw-timber"
    case farmProduce = "farm-produce"
    case importBulk = "import-bulk"
    case lumberPulp = "lumber-pulp"
    case processedFood = "processed-food"
    case industrialGoods = "industrial-goods"
    case coldChainSupply = "cold-chain-supply"
    case constructionSupply = "construction-supply"
    case arcticTimberExport = "arctic-timber-export"
    case exportContainers = "export-containers"

    /// Supply chain tier: 0 = raw primary, 1 = processed intermediate, 2 = finished/consolidated.
    public var tier: Int {
        switch self {
        case .rawTimber, .farmProduce, .importBulk: 0
        case .lumberPulp, .processedFood, .industrialGoods: 1
        case .coldChainSupply, .constructionSupply, .arcticTimberExport, .exportContainers: 2
        }
    }
}

/// Kind of bottleneck detected in a supply chain or contract run.
public enum IndustryFreightBottleneckKind: String, CaseIterable, Hashable, Sendable, Codable {
    case upstreamStarvation = "upstream-starvation"
    case capacityShortfall = "capacity-shortfall"
    case downstreamSaturation = "downstream-saturation"
    case transferCongestion = "transfer-congestion"
    case deadlineRisk = "deadline-risk"

    public var order: Int {
        switch self {
        case .upstreamStarvation: 0
        case .capacityShortfall: 1
        case .downstreamSaturation: 2
        case .transferCongestion: 3
        case .deadlineRisk: 4
        }
    }
}

/// Severity of a bottleneck alert.
public enum IndustryFreightAlertSeverity: Int, Comparable, CaseIterable, Hashable, Sendable, Codable {
    case warning = 1
    case critical = 2

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var code: String {
        switch self {
        case .warning: "warn"
        case .critical: "crit"
        }
    }
}

/// Lifecycle verdict of a freight contract evaluation.
public enum IndustryFreightContractStatus: String, CaseIterable, Hashable, Sendable, Codable {
    case active = "active"
    case completed = "completed"
    case overdueFailed = "overdue-failed"
}

/// Deadline & quality grade earned upon contract completion.
public enum IndustryFreightContractGrade: Int, Comparable, CaseIterable, Hashable, Sendable, Codable {
    case unmet = 0
    case c = 1
    case b = 2
    case a = 3
    case s = 4

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// Campaign mastery points granted by this grade (0 to 4).
    public var points: Int64 { Int64(rawValue) }

    /// Whether the contract counts as passed (grade C or higher).
    public var isPassed: Bool { rawValue >= Self.c.rawValue }

    /// Reward multiplier in permille applied to a chapter's base reward.
    public var rewardMultiplierPermille: Int64 {
        switch self {
        case .unmet: 0
        case .c: 1_000
        case .b: 1_150
        case .a: 1_300
        case .s: 1_500
        }
    }

    public var letter: String {
        switch self {
        case .unmet: "-"
        case .c: "C"
        case .b: "B"
        case .a: "A"
        case .s: "S"
        }
    }
}

/// Unlock state of a regional campaign chapter.
public enum IndustryFreightChapterUnlockStatus: String, CaseIterable, Hashable, Sendable, Codable {
    case locked = "locked"
    case unlocked = "unlocked"
    case completed = "completed"
}

/// Overall freight campaign mastery rank, determined by earned points permille.
public enum IndustryFreightCampaignRank: Int, Comparable, CaseIterable, Hashable, Sendable, Codable {
    case apprentice = 0
    case dispatcher = 1
    case corridorDirector = 2
    case regionalMaster = 3
    case grandLogistics = 4

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// Minimum points share (permille of max campaign points) needed for this rank.
    public var requiredPointsPermille: Int64 {
        switch self {
        case .apprentice: 0
        case .dispatcher: 150
        case .corridorDirector: 400
        case .regionalMaster: 700
        case .grandLogistics: 950
        }
    }

    public var titleZH: String {
        switch self {
        case .apprentice: "見習調度員"
        case .dispatcher: "貨運調度員"
        case .corridorDirector: "幹線物流長"
        case .regionalMaster: "區域聯運大師"
        case .grandLogistics: "全線貨運典範"
        }
    }

    public var titleEN: String {
        switch self {
        case .apprentice: "Freight Apprentice"
        case .dispatcher: "Freight Dispatcher"
        case .corridorDirector: "Corridor Director"
        case .regionalMaster: "Intermodal Master"
        case .grandLogistics: "Grand Freight Steward"
        }
    }

    public var titleJA: String {
        switch self {
        case .apprentice: "見習い輸送指令"
        case .dispatcher: "貨物輸送指令"
        case .corridorDirector: "幹線物流長"
        case .regionalMaster: "広域連運マスター"
        case .grandLogistics: "全線貨物マスター"
        }
    }
}

// MARK: - Specification Records

/// One transport & transformation stage inside a multi-stage freight recipe.
public struct IndustryFreightStageSpec: Hashable, Sendable, Codable {
    public let stageIndex: Int
    public let fromNodeKind: IndustryFreightNodeKind
    public let toNodeKind: IndustryFreightNodeKind
    public let inputCommodity: IndustryFreightCommodity
    public let outputCommodity: IndustryFreightCommodity
    /// Output tons per 1,000 delivered input tons (integer floor).
    public let yieldPermille: Int64
    /// Base credit units per delivered ton before transfer bonuses.
    public let baseValuePerTon: Int64
    /// Whether routing through a dedicated transshipment hub awards the hub bonus.
    public let requiresTransferHub: Bool

    public init(
        stageIndex: Int,
        fromNodeKind: IndustryFreightNodeKind,
        toNodeKind: IndustryFreightNodeKind,
        inputCommodity: IndustryFreightCommodity,
        outputCommodity: IndustryFreightCommodity,
        yieldPermille: Int64,
        baseValuePerTon: Int64,
        requiresTransferHub: Bool
    ) {
        self.stageIndex = stageIndex
        self.fromNodeKind = fromNodeKind
        self.toNodeKind = toNodeKind
        self.inputCommodity = inputCommodity
        self.outputCommodity = outputCommodity
        self.yieldPermille = yieldPermille
        self.baseValuePerTon = baseValuePerTon
        self.requiresTransferHub = requiresTransferHub
    }
}

/// One multi-stage supply chain recipe.
public struct IndustryFreightRecipeSpec: Hashable, Sendable, Codable {
    public let id: String
    /// `nil` denotes a shared recipe usable across all five active regions.
    public let region: IndustryFreightRegion?
    public let stages: [IndustryFreightStageSpec]
    /// Whole-chain completion bonus in permille when every stage maintains unbroken flow.
    public let chainCompletionBonusPermille: Int64
    public let titleZH: String
    public let titleEN: String
    public let titleJA: String

    public init(
        id: String,
        region: IndustryFreightRegion?,
        stages: [IndustryFreightStageSpec],
        chainCompletionBonusPermille: Int64,
        titleZH: String,
        titleEN: String,
        titleJA: String
    ) {
        self.id = id
        self.region = region
        self.stages = stages
        self.chainCompletionBonusPermille = chainCompletionBonusPermille
        self.titleZH = titleZH
        self.titleEN = titleEN
        self.titleJA = titleJA
    }
}

/// One regional contract campaign chapter.
public struct IndustryFreightChapterSpec: Hashable, Sendable, Codable {
    public let id: String
    public let region: IndustryFreightRegion
    /// 1-based chapter sequence within its region.
    public let chapterOrder: Int
    public let recipeID: String
    /// Final-stage output tonnage required to complete the chapter contract.
    public let targetFinalTons: Int64
    /// Maximum allowed days from contract start (inclusive).
    public let deadlineDays: Int64
    /// Base credit reward at Grade C (`1_000‰`).
    public let baseRewardCredits: Int64
    /// Optional prerequisite chapter that must be unlocked and completed first.
    public let prerequisiteChapterID: String?
    /// Minimum grade required on `prerequisiteChapterID` (ignored when prerequisite is `nil`).
    public let minimumPrerequisiteGrade: IndustryFreightContractGrade?
    /// Minimum earned mastery points within this region to unlock.
    public let requiredRegionPoints: Int64
    /// Minimum earned mastery points across active regions to unlock.
    public let requiredTotalPoints: Int64
    public let titleZH: String
    public let titleEN: String
    public let titleJA: String

    public init(
        id: String,
        region: IndustryFreightRegion,
        chapterOrder: Int,
        recipeID: String,
        targetFinalTons: Int64,
        deadlineDays: Int64,
        baseRewardCredits: Int64,
        prerequisiteChapterID: String?,
        minimumPrerequisiteGrade: IndustryFreightContractGrade?,
        requiredRegionPoints: Int64,
        requiredTotalPoints: Int64,
        titleZH: String,
        titleEN: String,
        titleJA: String
    ) {
        self.id = id
        self.region = region
        self.chapterOrder = chapterOrder
        self.recipeID = recipeID
        self.targetFinalTons = targetFinalTons
        self.deadlineDays = deadlineDays
        self.baseRewardCredits = baseRewardCredits
        self.prerequisiteChapterID = prerequisiteChapterID
        self.minimumPrerequisiteGrade = minimumPrerequisiteGrade
        self.requiredRegionPoints = requiredRegionPoints
        self.requiredTotalPoints = requiredTotalPoints
        self.titleZH = titleZH
        self.titleEN = titleEN
        self.titleJA = titleJA
    }
}

/// One cross-platform worked case pinned by exact canonical string and FNV-1a 64 digest.
public struct IndustryFreightStandardCase: Hashable, Sendable {
    public let id: String
    public let chapterID: String
    public let elapsedDays: Int64
    public let deliveredFinalTonsSoFar: Int64
    public let stageObservations: [IndustryFreightStageObservation]
    public let priorCampaignRecords: [IndustryFreightCampaignRecord]
    public let activeRegions: Set<IndustryFreightRegion>
    public let expected: String
    public let digest: UInt64

    public init(
        id: String,
        chapterID: String,
        elapsedDays: Int64,
        deliveredFinalTonsSoFar: Int64 = 0,
        stageObservations: [IndustryFreightStageObservation],
        priorCampaignRecords: [IndustryFreightCampaignRecord] = [],
        activeRegions: Set<IndustryFreightRegion> = Set(IndustryFreightRegion.allCases),
        expected: String,
        digest: UInt64
    ) {
        self.id = id
        self.chapterID = chapterID
        self.elapsedDays = elapsedDays
        self.deliveredFinalTonsSoFar = deliveredFinalTonsSoFar
        self.stageObservations = stageObservations
        self.priorCampaignRecords = priorCampaignRecords
        self.activeRegions = activeRegions
        self.expected = expected
        self.digest = digest
    }
}

// MARK: - Constants, Catalogue & Worked Cases

public enum IndustryFreightChainSpec {
    /// Contract schema version (pure presentation contract; never written to SavedGame v131).
    public static let contractVersion: Int64 = 1

    /// Permille denominator (exact).
    public static let permilleScale: Int64 = 1_000

    /// Upper clamps that eliminate `Int64` intermediate multiplication overflow.
    public static let maxTons: Int64 = 1_000_000_000
    public static let maxDays: Int64 = 36_500
    public static let maxHops: Int64 = 16
    public static let maxCongestionPermille: Int64 = 2_000
    public static let maxCredits: Int64 = 1_000_000_000_000

    // MARK: Transfer Bonus Constants (Permille)

    /// Bonus when a stage requiring a hub uses a dedicated transshipment hub with >= 1 hop.
    public static let hubTransferBonusPermille: Int64 = 120
    /// Extra bonus per additional planned hop beyond the first (up to `maxBonusExtraHops`).
    public static let additionalHopBonusPermille: Int64 = 40
    /// Maximum additional hops beyond the first that earn extra transfer bonus.
    public static let maxBonusExtraHops: Int64 = 1
    /// Intermodal bonus when a dedicated hub links to or from a port node.
    public static let portIntermodalBonusPermille: Int64 = 80
    /// Hard cap on positive transfer bonus per stage.
    public static let maxStageTransferBonusPermille: Int64 = 250
    /// Hops above this threshold incur an anti-exploit inefficiency penalty.
    public static let maxEfficientHops: Int64 = 3
    /// Penalty per hop exceeding `maxEfficientHops`.
    public static let excessHopPenaltyPerHopPermille: Int64 = 50
    /// Floor on net stage transfer modifier.
    public static let minStageTransferModifierPermille: Int64 = -150
    /// Yard congestion ratio from which transfer bonuses linearly degrade to zero at `1_000‰`.
    public static let congestionPenaltyStartPermille: Int64 = 850
    /// Minimum demand fulfillment permille on every stage to earn the whole-chain completion bonus.
    public static let unbrokenChainMinFulfillmentPermille: Int64 = 700

    // MARK: Bottleneck Alert Thresholds

    public static let starvationWarningPermille: Int64 = 800
    public static let starvationCriticalPermille: Int64 = 500
    public static let capacityWarningPermille: Int64 = 850
    public static let capacityCriticalPermille: Int64 = 500
    public static let saturationWarningPermille: Int64 = 900
    public static let congestionWarningPermille: Int64 = 850
    public static let congestionCriticalPermille: Int64 = 1_000
    public static let excessHopCriticalThreshold: Int64 = 5
    public static let deadlineLagWarningPermille: Int64 = 150
    public static let deadlineLagCriticalPermille: Int64 = 300

    // MARK: Contract Grade Thresholds (Early Margin Permille & Alert Caps)

    public static let gradeSEarlyMarginPermille: Int64 = 250
    public static let gradeSMaxWarnings: Int64 = 1
    public static let gradeAEarlyMarginPermille: Int64 = 150
    public static let gradeBEarlyMarginPermille: Int64 = 50
    public static let gradeBMaxCriticals: Int64 = 1

    // MARK: FNV-1a 64-bit Constants

    public static let fnvOffsetBasis: UInt64 = 0xcbf2_9ce4_8422_2325
    public static let fnvPrime: UInt64 = 0x100_0000_01b3

    /// FNV-1a 64-bit over UTF-8 bytes of `text`.
    public static func fnv1a64(_ text: String) -> UInt64 {
        var hash = fnvOffsetBasis
        for byte in text.utf8 {
            hash = (hash ^ UInt64(byte)) &* fnvPrime
        }
        return hash
    }

    // MARK: Multi-Stage Supply Chain Recipes (8 Recipes Covering All 5 Regions & 5 Node Kinds)

    public static let recipes: [IndustryFreightRecipeSpec] = [
        IndustryFreightRecipeSpec(
            id: "tw:recipe:port-industrial-export",
            region: .taiwan,
            stages: [
                IndustryFreightStageSpec(
                    stageIndex: 0, fromNodeKind: .port, toNodeKind: .industrial,
                    inputCommodity: .importBulk, outputCommodity: .industrialGoods,
                    yieldPermille: 900, baseValuePerTon: 140, requiresTransferHub: false
                ),
                IndustryFreightStageSpec(
                    stageIndex: 1, fromNodeKind: .industrial, toNodeKind: .warehouse,
                    inputCommodity: .industrialGoods, outputCommodity: .exportContainers,
                    yieldPermille: 950, baseValuePerTon: 180, requiresTransferHub: true
                ),
                IndustryFreightStageSpec(
                    stageIndex: 2, fromNodeKind: .warehouse, toNodeKind: .port,
                    inputCommodity: .exportContainers, outputCommodity: .exportContainers,
                    yieldPermille: 1_000, baseValuePerTon: 220, requiresTransferHub: true
                ),
            ],
            chainCompletionBonusPermille: 250,
            titleZH: "港埠工業外銷鏈",
            titleEN: "Port-to-Industry Export Chain",
            titleJA: "港湾工業輸出チェーン"
        ),
        IndustryFreightRecipeSpec(
            id: "tw:recipe:agri-cold-chain",
            region: .taiwan,
            stages: [
                IndustryFreightStageSpec(
                    stageIndex: 0, fromNodeKind: .agriculture, toNodeKind: .industrial,
                    inputCommodity: .farmProduce, outputCommodity: .processedFood,
                    yieldPermille: 850, baseValuePerTon: 150, requiresTransferHub: false
                ),
                IndustryFreightStageSpec(
                    stageIndex: 1, fromNodeKind: .industrial, toNodeKind: .warehouse,
                    inputCommodity: .processedFood, outputCommodity: .coldChainSupply,
                    yieldPermille: 950, baseValuePerTon: 190, requiresTransferHub: true
                ),
            ],
            chainCompletionBonusPermille: 150,
            titleZH: "農產冷鏈配銷鏈",
            titleEN: "Farm Cold-Chain Distribution",
            titleJA: "農産コールドチェーン輸送"
        ),
        IndustryFreightRecipeSpec(
            id: "hk:recipe:port-warehouse-distribution",
            region: .hongKong,
            stages: [
                IndustryFreightStageSpec(
                    stageIndex: 0, fromNodeKind: .port, toNodeKind: .warehouse,
                    inputCommodity: .importBulk, outputCommodity: .industrialGoods,
                    yieldPermille: 950, baseValuePerTon: 170, requiresTransferHub: true
                ),
                IndustryFreightStageSpec(
                    stageIndex: 1, fromNodeKind: .warehouse, toNodeKind: .industrial,
                    inputCommodity: .industrialGoods, outputCommodity: .coldChainSupply,
                    yieldPermille: 900, baseValuePerTon: 210, requiresTransferHub: true
                ),
            ],
            chainCompletionBonusPermille: 180,
            titleZH: "貨櫃倉儲民生鏈",
            titleEN: "Container Warehouse Supply Chain",
            titleJA: "コンテナ倉庫供給チェーン"
        ),
        IndustryFreightRecipeSpec(
            id: "jp-kyushu:recipe:agri-port-corridor",
            region: .kyushu,
            stages: [
                IndustryFreightStageSpec(
                    stageIndex: 0, fromNodeKind: .agriculture, toNodeKind: .industrial,
                    inputCommodity: .farmProduce, outputCommodity: .processedFood,
                    yieldPermille: 850, baseValuePerTon: 150, requiresTransferHub: false
                ),
                IndustryFreightStageSpec(
                    stageIndex: 1, fromNodeKind: .industrial, toNodeKind: .warehouse,
                    inputCommodity: .processedFood, outputCommodity: .coldChainSupply,
                    yieldPermille: 950, baseValuePerTon: 180, requiresTransferHub: true
                ),
                IndustryFreightStageSpec(
                    stageIndex: 2, fromNodeKind: .warehouse, toNodeKind: .port,
                    inputCommodity: .coldChainSupply, outputCommodity: .exportContainers,
                    yieldPermille: 1_000, baseValuePerTon: 230, requiresTransferHub: true
                ),
            ],
            chainCompletionBonusPermille: 250,
            titleZH: "九州農產港埠聯運鏈",
            titleEN: "Kyushu Agri-to-Port Corridor",
            titleJA: "九州農産港湾連運ルート"
        ),
        IndustryFreightRecipeSpec(
            id: "jp-kansai:recipe:bay-manufacturing-loop",
            region: .kansai,
            stages: [
                IndustryFreightStageSpec(
                    stageIndex: 0, fromNodeKind: .port, toNodeKind: .industrial,
                    inputCommodity: .importBulk, outputCommodity: .industrialGoods,
                    yieldPermille: 900, baseValuePerTon: 160, requiresTransferHub: false
                ),
                IndustryFreightStageSpec(
                    stageIndex: 1, fromNodeKind: .industrial, toNodeKind: .warehouse,
                    inputCommodity: .industrialGoods, outputCommodity: .constructionSupply,
                    yieldPermille: 950, baseValuePerTon: 200, requiresTransferHub: true
                ),
                IndustryFreightStageSpec(
                    stageIndex: 2, fromNodeKind: .warehouse, toNodeKind: .port,
                    inputCommodity: .constructionSupply, outputCommodity: .exportContainers,
                    yieldPermille: 1_000, baseValuePerTon: 240, requiresTransferHub: true
                ),
            ],
            chainCompletionBonusPermille: 250,
            titleZH: "灣岸臨海工業循環鏈",
            titleEN: "Bay Area Manufacturing Loop",
            titleJA: "湾岸工業循環チェーン"
        ),
        IndustryFreightRecipeSpec(
            id: "fi-rovaniemi:recipe:arctic-forestry-export",
            region: .rovaniemi,
            stages: [
                IndustryFreightStageSpec(
                    stageIndex: 0, fromNodeKind: .forestry, toNodeKind: .industrial,
                    inputCommodity: .rawTimber, outputCommodity: .lumberPulp,
                    yieldPermille: 800, baseValuePerTon: 160, requiresTransferHub: false
                ),
                IndustryFreightStageSpec(
                    stageIndex: 1, fromNodeKind: .industrial, toNodeKind: .warehouse,
                    inputCommodity: .lumberPulp, outputCommodity: .arcticTimberExport,
                    yieldPermille: 950, baseValuePerTon: 200, requiresTransferHub: true
                ),
                IndustryFreightStageSpec(
                    stageIndex: 2, fromNodeKind: .warehouse, toNodeKind: .port,
                    inputCommodity: .arcticTimberExport, outputCommodity: .exportContainers,
                    yieldPermille: 1_000, baseValuePerTon: 260, requiresTransferHub: true
                ),
            ],
            chainCompletionBonusPermille: 300,
            titleZH: "極圈原木紙漿外銷鏈",
            titleEN: "Arctic Timber and Pulp Export",
            titleJA: "極圏木材パルプ輸出チェーン"
        ),
        IndustryFreightRecipeSpec(
            id: "shared:recipe:forestry-construction",
            region: nil,
            stages: [
                IndustryFreightStageSpec(
                    stageIndex: 0, fromNodeKind: .forestry, toNodeKind: .industrial,
                    inputCommodity: .rawTimber, outputCommodity: .lumberPulp,
                    yieldPermille: 800, baseValuePerTon: 140, requiresTransferHub: false
                ),
                IndustryFreightStageSpec(
                    stageIndex: 1, fromNodeKind: .industrial, toNodeKind: .warehouse,
                    inputCommodity: .lumberPulp, outputCommodity: .constructionSupply,
                    yieldPermille: 950, baseValuePerTon: 180, requiresTransferHub: true
                ),
            ],
            chainCompletionBonusPermille: 150,
            titleZH: "林產製材營建鏈",
            titleEN: "Forestry Construction Supply",
            titleJA: "林産製材資材チェーン"
        ),
        IndustryFreightRecipeSpec(
            id: "shared:recipe:port-agri-consolidation",
            region: nil,
            stages: [
                IndustryFreightStageSpec(
                    stageIndex: 0, fromNodeKind: .agriculture, toNodeKind: .warehouse,
                    inputCommodity: .farmProduce, outputCommodity: .coldChainSupply,
                    yieldPermille: 900, baseValuePerTon: 130, requiresTransferHub: true
                ),
                IndustryFreightStageSpec(
                    stageIndex: 1, fromNodeKind: .warehouse, toNodeKind: .port,
                    inputCommodity: .coldChainSupply, outputCommodity: .exportContainers,
                    yieldPermille: 1_000, baseValuePerTon: 170, requiresTransferHub: true
                ),
            ],
            chainCompletionBonusPermille: 150,
            titleZH: "農產倉儲外銷集運鏈",
            titleEN: "Agri Warehouse Port Consolidation",
            titleJA: "農産倉庫港湾集約チェーン"
        ),
    ]

    // MARK: Regional Contract Campaign Chapters (15 Chapters = 3 per Active Region)

    public static let chapters: [IndustryFreightChapterSpec] = [
        // Taiwan
        IndustryFreightChapterSpec(
            id: "tw:chapter:1", region: .taiwan, chapterOrder: 1,
            recipeID: "tw:recipe:port-industrial-export",
            targetFinalTons: 600, deadlineDays: 20, baseRewardCredits: 200_000,
            prerequisiteChapterID: nil, minimumPrerequisiteGrade: nil,
            requiredRegionPoints: 0, requiredTotalPoints: 0,
            titleZH: "港埠工業啟航", titleEN: "Harbour Industry Launch", titleJA: "港湾工業の始動"
        ),
        IndustryFreightChapterSpec(
            id: "tw:chapter:2", region: .taiwan, chapterOrder: 2,
            recipeID: "tw:recipe:agri-cold-chain",
            targetFinalTons: 900, deadlineDays: 24, baseRewardCredits: 320_000,
            prerequisiteChapterID: "tw:chapter:1", minimumPrerequisiteGrade: .c,
            requiredRegionPoints: 2, requiredTotalPoints: 2,
            titleZH: "平原農產冷鏈", titleEN: "Plains Cold-Chain Express", titleJA: "平野農産コールド便"
        ),
        IndustryFreightChapterSpec(
            id: "tw:chapter:3", region: .taiwan, chapterOrder: 3,
            recipeID: "shared:recipe:forestry-construction",
            targetFinalTons: 1_400, deadlineDays: 28, baseRewardCredits: 500_000,
            prerequisiteChapterID: "tw:chapter:2", minimumPrerequisiteGrade: .b,
            requiredRegionPoints: 5, requiredTotalPoints: 5,
            titleZH: "環島林產營建聯運", titleEN: "Island Timber Supply Network", titleJA: "環島林産資材連運"
        ),
        // Hong Kong
        IndustryFreightChapterSpec(
            id: "hk:chapter:1", region: .hongKong, chapterOrder: 1,
            recipeID: "hk:recipe:port-warehouse-distribution",
            targetFinalTons: 500, deadlineDays: 18, baseRewardCredits: 220_000,
            prerequisiteChapterID: nil, minimumPrerequisiteGrade: nil,
            requiredRegionPoints: 0, requiredTotalPoints: 0,
            titleZH: "碼頭倉儲接駁", titleEN: "Wharf Warehouse Link", titleJA: "埠頭倉庫連絡輸送"
        ),
        IndustryFreightChapterSpec(
            id: "hk:chapter:2", region: .hongKong, chapterOrder: 2,
            recipeID: "shared:recipe:port-agri-consolidation",
            targetFinalTons: 800, deadlineDays: 22, baseRewardCredits: 340_000,
            prerequisiteChapterID: "hk:chapter:1", minimumPrerequisiteGrade: .c,
            requiredRegionPoints: 2, requiredTotalPoints: 2,
            titleZH: "口岸農產集散", titleEN: "Cross-Border Produce Hub", titleJA: "口岸農産集散輸送"
        ),
        IndustryFreightChapterSpec(
            id: "hk:chapter:3", region: .hongKong, chapterOrder: 3,
            recipeID: "hk:recipe:port-warehouse-distribution",
            targetFinalTons: 1_300, deadlineDays: 25, baseRewardCredits: 520_000,
            prerequisiteChapterID: "hk:chapter:2", minimumPrerequisiteGrade: .b,
            requiredRegionPoints: 5, requiredTotalPoints: 5,
            titleZH: "高密轉運樞紐", titleEN: "High-Density Transfer Hub", titleJA: "高密度積替拠点"
        ),
        // Kyushu
        IndustryFreightChapterSpec(
            id: "jp-kyushu:chapter:1", region: .kyushu, chapterOrder: 1,
            recipeID: "jp-kyushu:recipe:agri-port-corridor",
            targetFinalTons: 650, deadlineDays: 22, baseRewardCredits: 240_000,
            prerequisiteChapterID: nil, minimumPrerequisiteGrade: nil,
            requiredRegionPoints: 0, requiredTotalPoints: 0,
            titleZH: "農產北送幹線", titleEN: "Northern Produce Trunk", titleJA: "農産北上貨物幹線"
        ),
        IndustryFreightChapterSpec(
            id: "jp-kyushu:chapter:2", region: .kyushu, chapterOrder: 2,
            recipeID: "shared:recipe:forestry-construction",
            targetFinalTons: 950, deadlineDays: 24, baseRewardCredits: 360_000,
            prerequisiteChapterID: "jp-kyushu:chapter:1", minimumPrerequisiteGrade: .c,
            requiredRegionPoints: 2, requiredTotalPoints: 2,
            titleZH: "山林紙漿營建網", titleEN: "Mountain Timber Corridor", titleJA: "山林製材資材網"
        ),
        IndustryFreightChapterSpec(
            id: "jp-kyushu:chapter:3", region: .kyushu, chapterOrder: 3,
            recipeID: "jp-kyushu:recipe:agri-port-corridor",
            targetFinalTons: 1_500, deadlineDays: 28, baseRewardCredits: 560_000,
            prerequisiteChapterID: "jp-kyushu:chapter:2", minimumPrerequisiteGrade: .b,
            requiredRegionPoints: 5, requiredTotalPoints: 5,
            titleZH: "海峽港埠總聯運", titleEN: "Strait Intermodal Mastery", titleJA: "海峡港湾総連運"
        ),
        // Kansai
        IndustryFreightChapterSpec(
            id: "jp-kansai:chapter:1", region: .kansai, chapterOrder: 1,
            recipeID: "jp-kansai:recipe:bay-manufacturing-loop",
            targetFinalTons: 700, deadlineDays: 20, baseRewardCredits: 250_000,
            prerequisiteChapterID: nil, minimumPrerequisiteGrade: nil,
            requiredRegionPoints: 0, requiredTotalPoints: 0,
            titleZH: "灣岸工業循環", titleEN: "Bay Industrial Circuit", titleJA: "湾岸工業ループ"
        ),
        IndustryFreightChapterSpec(
            id: "jp-kansai:chapter:2", region: .kansai, chapterOrder: 2,
            recipeID: "shared:recipe:port-agri-consolidation",
            targetFinalTons: 1_000, deadlineDays: 24, baseRewardCredits: 380_000,
            prerequisiteChapterID: "jp-kansai:chapter:1", minimumPrerequisiteGrade: .c,
            requiredRegionPoints: 2, requiredTotalPoints: 2,
            titleZH: "丘陵農產外銷線", titleEN: "Hillside Produce Export", titleJA: "丘陵農産輸出便"
        ),
        IndustryFreightChapterSpec(
            id: "jp-kansai:chapter:3", region: .kansai, chapterOrder: 3,
            recipeID: "jp-kansai:recipe:bay-manufacturing-loop",
            targetFinalTons: 1_600, deadlineDays: 28, baseRewardCredits: 600_000,
            prerequisiteChapterID: "jp-kansai:chapter:2", minimumPrerequisiteGrade: .b,
            requiredRegionPoints: 5, requiredTotalPoints: 5,
            titleZH: "廣域港工雙樞紐", titleEN: "Wide-Area Port-Industry Hub", titleJA: "広域港工ダブル拠点"
        ),
        // Rovaniemi
        IndustryFreightChapterSpec(
            id: "fi-rovaniemi:chapter:1", region: .rovaniemi, chapterOrder: 1,
            recipeID: "fi-rovaniemi:recipe:arctic-forestry-export",
            targetFinalTons: 550, deadlineDays: 22, baseRewardCredits: 260_000,
            prerequisiteChapterID: nil, minimumPrerequisiteGrade: nil,
            requiredRegionPoints: 0, requiredTotalPoints: 0,
            titleZH: "極圈原木採運", titleEN: "Arctic Timber Haul", titleJA: "極圏原木輸送"
        ),
        IndustryFreightChapterSpec(
            id: "fi-rovaniemi:chapter:2", region: .rovaniemi, chapterOrder: 2,
            recipeID: "shared:recipe:forestry-construction",
            targetFinalTons: 850, deadlineDays: 24, baseRewardCredits: 390_000,
            prerequisiteChapterID: "fi-rovaniemi:chapter:1", minimumPrerequisiteGrade: .c,
            requiredRegionPoints: 2, requiredTotalPoints: 2,
            titleZH: "寒帶營建儲運線", titleEN: "Subarctic Timber Depot", titleJA: "寒帯資材備蓄ルート"
        ),
        IndustryFreightChapterSpec(
            id: "fi-rovaniemi:chapter:3", region: .rovaniemi, chapterOrder: 3,
            recipeID: "fi-rovaniemi:recipe:arctic-forestry-export",
            targetFinalTons: 1_350, deadlineDays: 28, baseRewardCredits: 620_000,
            prerequisiteChapterID: "fi-rovaniemi:chapter:2", minimumPrerequisiteGrade: .b,
            requiredRegionPoints: 5, requiredTotalPoints: 5,
            titleZH: "極夜不凍港總輸送", titleEN: "Polar Night Ice-Free Export", titleJA: "極夜不凍港総輸送"
        ),
    ]

    public static func recipe(id: String) -> IndustryFreightRecipeSpec? {
        recipes.first { $0.id == id }
    }

    public static func chapter(id: String) -> IndustryFreightChapterSpec? {
        chapters.first { $0.id == id }
    }

    // MARK: Sixteen Cross-Platform Standard Cases (Pinned Outputs & FNV-1a 64 Digests)

    private static func obs(
        _ index: Int,
        supply: Int64,
        cap: Int64,
        demand: Int64,
        stock: Int64 = 100,
        storageCap: Int64 = 2_000,
        hops: Int64 = 1,
        hub: Bool = true,
        congestion: Int64 = 400
    ) -> IndustryFreightStageObservation {
        IndustryFreightStageObservation(
            stageIndex: index,
            sourceSupplyTons: supply,
            transportCapacityTons: cap,
            destinationDemandTons: demand,
            destinationStockTons: stock,
            destinationStorageCapTons: storageCap,
            transferHops: hops,
            usesDedicatedTransferHub: hub,
            transferCongestionPermille: congestion
        )
    }

    public static let cases: [IndustryFreightStandardCase] = [
        // C01: Taiwan Ch1 — S grade perfect 3-stage port-industry-export chain (day 14/20 = 300 permille early).
        IndustryFreightStandardCase(
            id: "C01",
            chapterID: "tw:chapter:1",
            elapsedDays: 14,
            stageObservations: [
                obs(0, supply: 800, cap: 800, demand: 800, hops: 1, hub: true, congestion: 300),
                obs(1, supply: 0, cap: 750, demand: 700, hops: 1, hub: true, congestion: 400),
                obs(2, supply: 0, cap: 700, demand: 650, hops: 2, hub: true, congestion: 500),
            ],
            expected: "C01 tw:chapter:1 st=completed gr=S out=684/600(1000) day=14/20(300) intact=true mass=true bon=443 cred=565883+300000=865883 stages=[s0:800/720/0/0/80,s1:720/684/0/0/120,s2:684/684/0/0/240] alerts=[] camp=1/15:4/60(66) rank=0 next=tw:chapter:2 reg=[tw=1/3:4,hk=0/3:0,jp-kyushu=0/3:0,jp-kansai=0/3:0,fi-rovaniemi=0/3:0] unl=[tw:chapter:1=S,tw:chapter:2=open,hk:chapter:1=open,jp-kyushu:chapter:1=open,jp-kansai:chapter:1=open,fi-rovaniemi:chapter:1=open]",
            digest: 0x81c1_f306_e5e0_20c6
        ),
        // C02: Taiwan Ch1 — A grade early (day 16/20 = 200 permille) with 2 warnings (congestion 880 + storage 920).
        IndustryFreightStandardCase(
            id: "C02",
            chapterID: "tw:chapter:1",
            elapsedDays: 16,
            stageObservations: [
                obs(0, supply: 800, cap: 800, demand: 800, stock: 1_840, storageCap: 2_000, hops: 1, hub: true, congestion: 300),
                obs(1, supply: 0, cap: 750, demand: 700, stock: 100, storageCap: 2_000, hops: 1, hub: true, congestion: 880),
                obs(2, supply: 0, cap: 700, demand: 650, stock: 100, storageCap: 2_000, hops: 1, hub: true, congestion: 400),
            ],
            expected: "C02 tw:chapter:1 st=completed gr=A out=684/600(1000) day=16/20(200) intact=true mass=true bon=414 cred=554471+260000=814471 stages=[s0:800/720/0/0/80,s1:720/684/0/0/96,s2:684/684/0/0/200] alerts=[0:downstream-saturation:warn:920:0,1:transfer-congestion:warn:880:0] camp=1/15:3/60(50) rank=0 next=tw:chapter:2 reg=[tw=1/3:3,hk=0/3:0,jp-kyushu=0/3:0,jp-kansai=0/3:0,fi-rovaniemi=0/3:0] unl=[tw:chapter:1=A,tw:chapter:2=open,hk:chapter:1=open,jp-kyushu:chapter:1=open,jp-kansai:chapter:1=open,fi-rovaniemi:chapter:1=open]",
            digest: 0x42a9_0010_88cb_d7ba
        ),
        // C03: Taiwan Ch2 — B grade narrow early margin (day 22/24 = 83 permille) with 1 critical upstream starvation compensated by stage-1 buffer.
        IndustryFreightStandardCase(
            id: "C03",
            chapterID: "tw:chapter:2",
            elapsedDays: 22,
            stageObservations: [
                obs(0, supply: 400, cap: 1_000, demand: 1_000, hops: 0, hub: false, congestion: 200),
                obs(1, supply: 700, cap: 1_100, demand: 1_000, hops: 1, hub: true, congestion: 400),
            ],
            priorCampaignRecords: [
                IndustryFreightCampaignRecord(chapterID: "tw:chapter:1", bestGrade: .b, bestElapsedDays: 18, bestDeliveredTons: 620),
            ],
            expected: "C03 tw:chapter:2 st=completed gr=B out=988/900(1000) day=22/24(83) intact=false mass=true bon=92 cred=281312+368000=649312 stages=[s0:400/340/0/0/0,s1:1040/988/0/0/120] alerts=[0:upstream-starvation:crit:400:600] camp=2/15:4/60(66) rank=0 next=hk:chapter:1 reg=[tw=2/3:4,hk=0/3:0,jp-kyushu=0/3:0,jp-kansai=0/3:0,fi-rovaniemi=0/3:0] unl=[tw:chapter:1=B,tw:chapter:2=B,hk:chapter:1=open,jp-kyushu:chapter:1=open,jp-kansai:chapter:1=open,fi-rovaniemi:chapter:1=open]",
            digest: 0x88eb_3802_f412_3fea
        ),
        // C04: Taiwan Ch2 — C grade exact deadline boundary (day 24/24 = 0 permille early).
        IndustryFreightStandardCase(
            id: "C04",
            chapterID: "tw:chapter:2",
            elapsedDays: 24,
            stageObservations: [
                obs(0, supply: 1_200, cap: 1_200, demand: 1_100, hops: 0, hub: false, congestion: 300),
                obs(1, supply: 0, cap: 1_100, demand: 1_000, hops: 1, hub: true, congestion: 450),
            ],
            priorCampaignRecords: [
                IndustryFreightCampaignRecord(chapterID: "tw:chapter:1", bestGrade: .a, bestElapsedDays: 16, bestDeliveredTons: 650),
            ],
            expected: "C04 tw:chapter:2 st=completed gr=C out=969/900(1000) day=24/24(0) intact=true mass=true bon=221 cred=456614+320000=776614 stages=[s0:1200/1020/0/0/0,s1:1020/969/0/0/120] alerts=[] camp=2/15:4/60(66) rank=0 next=hk:chapter:1 reg=[tw=2/3:4,hk=0/3:0,jp-kyushu=0/3:0,jp-kansai=0/3:0,fi-rovaniemi=0/3:0] unl=[tw:chapter:1=A,tw:chapter:2=C,hk:chapter:1=open,jp-kyushu:chapter:1=open,jp-kansai:chapter:1=open,fi-rovaniemi:chapter:1=open]",
            digest: 0x9e74_abd4_9342_dd4f
        ),
        // C05: Hong Kong Ch1 — Overdue failure at deadline (day 18/18, short of 500 t target).
        IndustryFreightStandardCase(
            id: "C05",
            chapterID: "hk:chapter:1",
            elapsedDays: 18,
            stageObservations: [
                obs(0, supply: 400, cap: 400, demand: 500, hops: 1, hub: true, congestion: 600),
                obs(1, supply: 0, cap: 400, demand: 500, hops: 1, hub: true, congestion: 600),
            ],
            expected: "C05 hk:chapter:1 st=overdue-failed gr=- out=342/500(684) day=18/18(0) intact=true mass=true bon=365 cred=201751+0=201751 stages=[s0:400/380/0/0/200,s1:380/342/0/0/120] alerts=[-1:deadline-risk:crit:316:158,1:upstream-starvation:warn:760:120] camp=0/15:0/60(0) rank=0 next=tw:chapter:1 reg=[tw=0/3:0,hk=0/3:0,jp-kyushu=0/3:0,jp-kansai=0/3:0,fi-rovaniemi=0/3:0] unl=[tw:chapter:1=open,hk:chapter:1=open,jp-kyushu:chapter:1=open,jp-kansai:chapter:1=open,fi-rovaniemi:chapter:1=open]",
            digest: 0x7ea7_feba_5fe3_7766
        ),
        // C06: Hong Kong Ch1 — Active in-progress with deadline lag warning (day 12/18 = 666 permille elapsed vs 472 permille delivered).
        IndustryFreightStandardCase(
            id: "C06",
            chapterID: "hk:chapter:1",
            elapsedDays: 12,
            deliveredFinalTonsSoFar: 100,
            stageObservations: [
                obs(0, supply: 160, cap: 200, demand: 200, hops: 1, hub: true, congestion: 400),
                obs(1, supply: 0, cap: 200, demand: 150, hops: 1, hub: true, congestion: 400),
            ],
            expected: "C06 hk:chapter:1 st=active gr=- out=236/500(472) day=12/18(333) intact=true mass=true bon=365 cred=80700+0=80700 stages=[s0:160/152/0/0/200,s1:152/136/0/0/120] alerts=[-1:deadline-risk:warn:194:264] camp=0/15:0/60(0) rank=0 next=tw:chapter:1 reg=[tw=0/3:0,hk=0/3:0,jp-kyushu=0/3:0,jp-kansai=0/3:0,fi-rovaniemi=0/3:0] unl=[tw:chapter:1=open,hk:chapter:1=open,jp-kyushu:chapter:1=open,jp-kansai:chapter:1=open,fi-rovaniemi:chapter:1=open]",
            digest: 0x8498_14e0_89b8_6577
        ),
        // C07: Hong Kong Ch1 — Active on-pace with zero deadline risk (day 6/18 = 333 permille elapsed vs 432 permille delivered).
        IndustryFreightStandardCase(
            id: "C07",
            chapterID: "hk:chapter:1",
            elapsedDays: 6,
            deliveredFinalTonsSoFar: 80,
            stageObservations: [
                obs(0, supply: 160, cap: 200, demand: 160, hops: 1, hub: true, congestion: 300),
                obs(1, supply: 0, cap: 200, demand: 150, hops: 1, hub: true, congestion: 300),
            ],
            expected: "C07 hk:chapter:1 st=active gr=- out=216/500(432) day=6/18(666) intact=true mass=true bon=365 cred=80700+0=80700 stages=[s0:160/152/0/0/200,s1:152/136/0/0/120] alerts=[] camp=0/15:0/60(0) rank=0 next=tw:chapter:1 reg=[tw=0/3:0,hk=0/3:0,jp-kyushu=0/3:0,jp-kansai=0/3:0,fi-rovaniemi=0/3:0] unl=[tw:chapter:1=open,hk:chapter:1=open,jp-kyushu:chapter:1=open,jp-kansai:chapter:1=open,fi-rovaniemi:chapter:1=open]",
            digest: 0xebe3_e5c3_72b4_29d4
        ),
        // C08: Kyushu Ch1 — Downstream storage saturation and spill on stage 1.
        IndustryFreightStandardCase(
            id: "C08",
            chapterID: "jp-kyushu:chapter:1",
            elapsedDays: 19,
            stageObservations: [
                obs(0, supply: 1_000, cap: 1_000, demand: 1_000, stock: 200, storageCap: 2_000, hops: 0, hub: false, congestion: 200),
                obs(1, supply: 0, cap: 850, demand: 600, stock: 480, storageCap: 500, hops: 1, hub: true, congestion: 500),
                obs(2, supply: 120, cap: 800, demand: 700, stock: 100, storageCap: 2_000, hops: 1, hub: true, congestion: 400),
            ],
            expected: "C08 jp-kyushu:chapter:1 st=completed gr=B out=709/650(1000) day=19/22(136) intact=true mass=true bon=385 cred=588345+276000=864345 stages=[s0:1000/850/0/0/0,s1:620/589/230/0/120,s2:709/709/0/0/200] alerts=[1:downstream-saturation:crit:1000:230] camp=1/15:2/60(33) rank=0 next=tw:chapter:1 reg=[tw=0/3:0,hk=0/3:0,jp-kyushu=1/3:2,jp-kansai=0/3:0,fi-rovaniemi=0/3:0] unl=[tw:chapter:1=open,hk:chapter:1=open,jp-kyushu:chapter:1=B,jp-kyushu:chapter:2=open,jp-kansai:chapter:1=open,fi-rovaniemi:chapter:1=open]",
            digest: 0xb83c_7b0a_1c0a_ef0d
        ),
        // C09: Kyushu Ch2 — Rail transport capacity shortfall (cargo waiting for trains).
        IndustryFreightStandardCase(
            id: "C09",
            chapterID: "jp-kyushu:chapter:2",
            elapsedDays: 20,
            deliveredFinalTonsSoFar: 600,
            stageObservations: [
                obs(0, supply: 1_500, cap: 400, demand: 400, hops: 0, hub: false, congestion: 200),
                obs(1, supply: 100, cap: 450, demand: 420, hops: 1, hub: true, congestion: 350),
            ],
            priorCampaignRecords: [
                IndustryFreightCampaignRecord(chapterID: "jp-kyushu:chapter:1", bestGrade: .s, bestElapsedDays: 14, bestDeliveredTons: 720),
            ],
            expected: "C09 jp-kyushu:chapter:2 st=completed gr=B out=999/950(1000) day=20/24(166) intact=true mass=true bon=229 cred=161772+414000=575772 stages=[s0:400/320/0/1100/0,s1:420/399/0/0/120] alerts=[0:capacity-shortfall:crit:266:1100] camp=2/15:6/60(100) rank=0 next=tw:chapter:1 reg=[tw=0/3:0,hk=0/3:0,jp-kyushu=2/3:6,jp-kansai=0/3:0,fi-rovaniemi=0/3:0] unl=[tw:chapter:1=open,hk:chapter:1=open,jp-kyushu:chapter:1=S,jp-kyushu:chapter:2=B,jp-kyushu:chapter:3=open,jp-kansai:chapter:1=open,fi-rovaniemi:chapter:1=open]",
            digest: 0xc443_28e9_2cea_8bc6
        ),
        // C10: Kansai Ch1 — Anti-exploit excess transfer hops (6 hops) and 1,050 permille yard congestion cutoff.
        IndustryFreightStandardCase(
            id: "C10",
            chapterID: "jp-kansai:chapter:1",
            elapsedDays: 15,
            stageObservations: [
                obs(0, supply: 900, cap: 900, demand: 900, hops: 6, hub: true, congestion: 300),
                obs(1, supply: 0, cap: 850, demand: 800, hops: 2, hub: true, congestion: 1_050),
                obs(2, supply: 0, cap: 800, demand: 750, hops: 1, hub: true, congestion: 925),
            ],
            expected: "C10 jp-kansai:chapter:1 st=completed gr=C out=769/700(1000) day=15/20(250) intact=true mass=true bon=286 cred=630870+250000=880870 stages=[s0:900/810/0/0/-30,s1:810/769/0/0/0,s2:769/769/0/0/100] alerts=[0:transfer-congestion:crit:2000:0,1:transfer-congestion:crit:1050:0,2:transfer-congestion:warn:925:0] camp=1/15:1/60(16) rank=0 next=tw:chapter:1 reg=[tw=0/3:0,hk=0/3:0,jp-kyushu=0/3:0,jp-kansai=1/3:1,fi-rovaniemi=0/3:0] unl=[tw:chapter:1=open,hk:chapter:1=open,jp-kyushu:chapter:1=open,jp-kansai:chapter:1=C,fi-rovaniemi:chapter:1=open]",
            digest: 0x6463_3448_3d13_332c
        ),
        // C11: Rovaniemi Ch1 — Full Arctic forestry 3-stage chain with port intermodal & 300 permille arctic chain bonus.
        IndustryFreightStandardCase(
            id: "C11",
            chapterID: "fi-rovaniemi:chapter:1",
            elapsedDays: 15,
            stageObservations: [
                obs(0, supply: 800, cap: 800, demand: 800, hops: 0, hub: false, congestion: 200),
                obs(1, supply: 0, cap: 650, demand: 640, hops: 1, hub: true, congestion: 350),
                obs(2, supply: 0, cap: 650, demand: 600, hops: 2, hub: true, congestion: 400),
            ],
            expected: "C11 fi-rovaniemi:chapter:1 st=completed gr=S out=608/550(1000) day=15/22(318) intact=true mass=true bon=467 cred=607592+390000=997592 stages=[s0:800/640/0/0/0,s1:640/608/0/0/120,s2:608/608/0/0/240] alerts=[] camp=1/15:4/60(66) rank=0 next=tw:chapter:1 reg=[tw=0/3:0,hk=0/3:0,jp-kyushu=0/3:0,jp-kansai=0/3:0,fi-rovaniemi=1/3:4] unl=[tw:chapter:1=open,hk:chapter:1=open,jp-kyushu:chapter:1=open,jp-kansai:chapter:1=open,fi-rovaniemi:chapter:1=S,fi-rovaniemi:chapter:2=open]",
            digest: 0x8d9a_5135_df70_4ca6
        ),
        // C12: Rovaniemi Ch3 unlocked via Ch1(A=3)+Ch2(B=2)=5 pts; Taiwan Ch2 stays locked with Ch1(C=1)<2 pts.
        IndustryFreightStandardCase(
            id: "C12",
            chapterID: "fi-rovaniemi:chapter:3",
            elapsedDays: 21,
            stageObservations: [
                obs(0, supply: 1_900, cap: 1_900, demand: 1_900, hops: 0, hub: false, congestion: 200),
                obs(1, supply: 0, cap: 1_600, demand: 1_500, hops: 1, hub: true, congestion: 400),
                obs(2, supply: 0, cap: 1_500, demand: 1_400, hops: 2, hub: true, congestion: 500),
            ],
            priorCampaignRecords: [
                IndustryFreightCampaignRecord(chapterID: "fi-rovaniemi:chapter:1", bestGrade: .a, bestElapsedDays: 17, bestDeliveredTons: 580),
                IndustryFreightCampaignRecord(chapterID: "fi-rovaniemi:chapter:2", bestGrade: .b, bestElapsedDays: 22, bestDeliveredTons: 880),
                IndustryFreightCampaignRecord(chapterID: "tw:chapter:1", bestGrade: .c, bestElapsedDays: 20, bestDeliveredTons: 600),
            ],
            expected: "C12 fi-rovaniemi:chapter:3 st=completed gr=S out=1444/1350(1000) day=21/28(250) intact=true mass=true bon=467 cred=1443032+930000=2373032 stages=[s0:1900/1520/0/0/0,s1:1520/1444/0/0/120,s2:1444/1444/0/0/240] alerts=[] camp=4/15:10/60(166) rank=1 next=hk:chapter:1 reg=[tw=1/3:1,hk=0/3:0,jp-kyushu=0/3:0,jp-kansai=0/3:0,fi-rovaniemi=3/3:9] unl=[tw:chapter:1=C,hk:chapter:1=open,jp-kyushu:chapter:1=open,jp-kansai:chapter:1=open,fi-rovaniemi:chapter:1=A,fi-rovaniemi:chapter:2=B,fi-rovaniemi:chapter:3=S]",
            digest: 0x9acf_0a8f_6c3d_fbef
        ),
        // C13: Duplicate / shuffled campaign records & locked Ch2 record isolation.
        IndustryFreightStandardCase(
            id: "C13",
            chapterID: "tw:chapter:1",
            elapsedDays: 17,
            stageObservations: [
                obs(0, supply: 800, cap: 800, demand: 800, hops: 1, hub: true, congestion: 300),
                obs(1, supply: 0, cap: 750, demand: 700, hops: 1, hub: true, congestion: 400),
                obs(2, supply: 0, cap: 700, demand: 650, hops: 1, hub: true, congestion: 400),
            ],
            priorCampaignRecords: [
                IndustryFreightCampaignRecord(chapterID: "hk:chapter:2", bestGrade: .s, bestElapsedDays: 10, bestDeliveredTons: 900),
                IndustryFreightCampaignRecord(chapterID: "tw:chapter:1", bestGrade: .c, bestElapsedDays: 20, bestDeliveredTons: 605),
                IndustryFreightCampaignRecord(chapterID: "tw:chapter:1", bestGrade: .s, bestElapsedDays: 13, bestDeliveredTons: 640),
                IndustryFreightCampaignRecord(chapterID: "tw:chapter:1", bestGrade: .b, bestElapsedDays: 12, bestDeliveredTons: 700),
            ],
            expected: "C13 tw:chapter:1 st=completed gr=A out=684/600(1000) day=17/20(150) intact=true mass=true bon=424 cred=558360+260000=818360 stages=[s0:800/720/0/0/80,s1:720/684/0/0/120,s2:684/684/0/0/200] alerts=[] camp=1/15:4/60(66) rank=0 next=tw:chapter:2 reg=[tw=1/3:4,hk=0/3:0,jp-kyushu=0/3:0,jp-kansai=0/3:0,fi-rovaniemi=0/3:0] unl=[tw:chapter:1=S,tw:chapter:2=open,hk:chapter:1=open,jp-kyushu:chapter:1=open,jp-kansai:chapter:1=open,fi-rovaniemi:chapter:1=open]",
            digest: 0xd405_7f45_7624_924f
        ),
        // C14: Exact integer yield floor (odd tonnage 333 * 850 / 1000 = 283) and A/S boundary (17/22 = 227 permille -> A, not S).
        IndustryFreightStandardCase(
            id: "C14",
            chapterID: "jp-kyushu:chapter:1",
            elapsedDays: 17,
            deliveredFinalTonsSoFar: 400,
            stageObservations: [
                obs(0, supply: 333, cap: 333, demand: 333, hops: 0, hub: false, congestion: 100),
                obs(1, supply: 0, cap: 300, demand: 283, hops: 1, hub: true, congestion: 200),
                obs(2, supply: 0, cap: 300, demand: 268, hops: 1, hub: true, congestion: 300),
            ],
            expected: "C14 jp-kyushu:chapter:1 st=completed gr=A out=668/650(1000) day=17/22(227) intact=true mass=true bon=391 cred=226212+312000=538212 stages=[s0:333/283/0/0/0,s1:283/268/0/0/120,s2:268/268/0/0/200] alerts=[] camp=1/15:3/60(50) rank=0 next=tw:chapter:1 reg=[tw=0/3:0,hk=0/3:0,jp-kyushu=1/3:3,jp-kansai=0/3:0,fi-rovaniemi=0/3:0] unl=[tw:chapter:1=open,hk:chapter:1=open,jp-kyushu:chapter:1=A,jp-kyushu:chapter:2=open,jp-kansai:chapter:1=open,fi-rovaniemi:chapter:1=open]",
            digest: 0xd306_19ad_c81c_4d01
        ),
        // C15: Defensive clamping — negative values, zero storage cap, missing stage observation, Int64.max overflow guard.
        IndustryFreightStandardCase(
            id: "C15",
            chapterID: "jp-kansai:chapter:1",
            elapsedDays: -5,
            deliveredFinalTonsSoFar: -100,
            stageObservations: [
                obs(0, supply: Int64.max, cap: Int64.max, demand: 700, stock: -50, storageCap: 0, hops: -3, hub: true, congestion: -10),
                obs(1, supply: -20, cap: 100, demand: 500, stock: 500, storageCap: 500, hops: 99, hub: true, congestion: 9_999),
            ],
            expected: "C15 jp-kansai:chapter:1 st=active gr=- out=0/700(0) day=0/20(1000) intact=false mass=true bon=-22 cred=129000+0=129000 stages=[s0:700/630/999999300/0/0,s1:100/95/0/530/-150,s2:0/0/0/95/0] alerts=[0:downstream-saturation:crit:1000:999999300,1:capacity-shortfall:crit:158:530,1:transfer-congestion:crit:2000:0,2:capacity-shortfall:crit:0:95,2:downstream-saturation:crit:1000:0,1:downstream-saturation:warn:1000:0] camp=0/15:0/60(0) rank=0 next=tw:chapter:1 reg=[tw=0/3:0,hk=0/3:0,jp-kyushu=0/3:0,jp-kansai=0/3:0,fi-rovaniemi=0/3:0] unl=[tw:chapter:1=open,hk:chapter:1=open,jp-kyushu:chapter:1=open,jp-kansai:chapter:1=open,fi-rovaniemi:chapter:1=open]",
            digest: 0x58ea_1eda_fe36_7719
        ),
        // C16: Full 5-region Grand Logistics campaign completion (all 15 chapters at Grade S = 60/60 pts).
        IndustryFreightStandardCase(
            id: "C16",
            chapterID: "fi-rovaniemi:chapter:3",
            elapsedDays: 18,
            stageObservations: [
                obs(0, supply: 2_000, cap: 2_000, demand: 2_000, hops: 0, hub: false, congestion: 150),
                obs(1, supply: 0, cap: 1_700, demand: 1_600, hops: 1, hub: true, congestion: 250),
                obs(2, supply: 0, cap: 1_600, demand: 1_500, hops: 2, hub: true, congestion: 350),
            ],
            priorCampaignRecords: [
                IndustryFreightCampaignRecord(chapterID: "tw:chapter:1", bestGrade: .s, bestElapsedDays: 12, bestDeliveredTons: 650),
                IndustryFreightCampaignRecord(chapterID: "tw:chapter:2", bestGrade: .s, bestElapsedDays: 16, bestDeliveredTons: 950),
                IndustryFreightCampaignRecord(chapterID: "tw:chapter:3", bestGrade: .s, bestElapsedDays: 18, bestDeliveredTons: 1_450),
                IndustryFreightCampaignRecord(chapterID: "hk:chapter:1", bestGrade: .s, bestElapsedDays: 11, bestDeliveredTons: 550),
                IndustryFreightCampaignRecord(chapterID: "hk:chapter:2", bestGrade: .s, bestElapsedDays: 14, bestDeliveredTons: 860),
                IndustryFreightCampaignRecord(chapterID: "hk:chapter:3", bestGrade: .s, bestElapsedDays: 17, bestDeliveredTons: 1_360),
                IndustryFreightCampaignRecord(chapterID: "jp-kyushu:chapter:1", bestGrade: .s, bestElapsedDays: 14, bestDeliveredTons: 700),
                IndustryFreightCampaignRecord(chapterID: "jp-kyushu:chapter:2", bestGrade: .s, bestElapsedDays: 16, bestDeliveredTons: 1_000),
                IndustryFreightCampaignRecord(chapterID: "jp-kyushu:chapter:3", bestGrade: .s, bestElapsedDays: 19, bestDeliveredTons: 1_550),
                IndustryFreightCampaignRecord(chapterID: "jp-kansai:chapter:1", bestGrade: .s, bestElapsedDays: 13, bestDeliveredTons: 760),
                IndustryFreightCampaignRecord(chapterID: "jp-kansai:chapter:2", bestGrade: .s, bestElapsedDays: 16, bestDeliveredTons: 1_050),
                IndustryFreightCampaignRecord(chapterID: "jp-kansai:chapter:3", bestGrade: .s, bestElapsedDays: 19, bestDeliveredTons: 1_680),
                IndustryFreightCampaignRecord(chapterID: "fi-rovaniemi:chapter:1", bestGrade: .s, bestElapsedDays: 14, bestDeliveredTons: 600),
                IndustryFreightCampaignRecord(chapterID: "fi-rovaniemi:chapter:2", bestGrade: .s, bestElapsedDays: 16, bestDeliveredTons: 900),
            ],
            expected: "C16 fi-rovaniemi:chapter:3 st=completed gr=S out=1520/1350(1000) day=18/28(357) intact=true mass=true bon=467 cred=1518982+930000=2448982 stages=[s0:2000/1600/0/0/0,s1:1600/1520/0/0/120,s2:1520/1520/0/0/240] alerts=[] camp=15/15:60/60(1000) rank=4 next=none reg=[tw=3/3:12,hk=3/3:12,jp-kyushu=3/3:12,jp-kansai=3/3:12,fi-rovaniemi=3/3:12] unl=[tw:chapter:1=S,tw:chapter:2=S,tw:chapter:3=S,hk:chapter:1=S,hk:chapter:2=S,hk:chapter:3=S,jp-kyushu:chapter:1=S,jp-kyushu:chapter:2=S,jp-kyushu:chapter:3=S,jp-kansai:chapter:1=S,jp-kansai:chapter:2=S,jp-kansai:chapter:3=S,fi-rovaniemi:chapter:1=S,fi-rovaniemi:chapter:2=S,fi-rovaniemi:chapter:3=S]",
            digest: 0x6fb8_577c_fb0e_9bfe
        ),
    ]
}
