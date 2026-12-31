package io.github.a91453.railwaygame

/*
 * Decision 2263: 1.1 industry freight supply chains and regional contract
 * campaign rules, value by value identical to iOS's
 * (Sources/GamePresentation/IndustryFreightChainSpec.swift). The pure
 * stateless engine lives in IndustryFreightChainEngine.kt.
 *
 * Whole integers only (Long, Int, ULong): tonnage in whole metric tons,
 * durations in whole days, ratios in thousandths (Permille), and rewards in
 * whole credit units. Zero floating-point types appear anywhere in this
 * contract. Nothing here touches GameCore, saves (locked at v131), or UI.
 *
 * IndustryFreightChainEngineTest reads the Swift files and holds this port
 * to them, so change the two together.
 */

/** The five active regions supported by the industry freight campaign. */
internal enum class IndustryFreightRegion(
    val rawValue: String,
    val order: Int,
    val titleZH: String,
    val titleEN: String,
    val titleJA: String,
) {
    TAIWAN("tw", 0, "台灣", "Taiwan", "台湾"),
    HONG_KONG("hk", 1, "香港", "Hong Kong", "香港"),
    KYUSHU("jp-kyushu", 2, "九州", "Kyushu", "九州"),
    KANSAI("jp-kansai", 3, "關西", "Kansai", "関西"),
    ROVANIEMI("fi-rovaniemi", 4, "羅瓦涅米", "Rovaniemi", "ロヴァニエミ"),
}

/** The five industry node categories participating in freight chains. */
internal enum class IndustryFreightNodeKind(
    val rawValue: String,
    val order: Int,
    val titleZH: String,
    val titleEN: String,
    val titleJA: String,
) {
    PORT("port", 0, "港口", "Port", "港湾"),
    AGRICULTURE("agriculture", 1, "農產", "Agriculture", "農産"),
    INDUSTRIAL("industrial", 2, "工業", "Industrial", "工業"),
    WAREHOUSE("warehouse", 3, "倉儲", "Warehouse", "倉庫"),
    FORESTRY("forestry", 4, "林業", "Forestry", "林業"),
}

/** Generic commodity classes flowing along multi-stage freight chains. */
internal enum class IndustryFreightCommodity(
    val rawValue: String,
    val tier: Int,
) {
    RAW_TIMBER("raw-timber", 0),
    FARM_PRODUCE("farm-produce", 0),
    IMPORT_BULK("import-bulk", 0),
    LUMBER_PULP("lumber-pulp", 1),
    PROCESSED_FOOD("processed-food", 1),
    INDUSTRIAL_GOODS("industrial-goods", 1),
    COLD_CHAIN_SUPPLY("cold-chain-supply", 2),
    CONSTRUCTION_SUPPLY("construction-supply", 2),
    ARCTIC_TIMBER_EXPORT("arctic-timber-export", 2),
    EXPORT_CONTAINERS("export-containers", 2),
}

/** Kind of bottleneck detected in a supply chain or contract run. */
internal enum class IndustryFreightBottleneckKind(
    val rawValue: String,
    val order: Int,
) {
    UPSTREAM_STARVATION("upstream-starvation", 0),
    CAPACITY_SHORTFALL("capacity-shortfall", 1),
    DOWNSTREAM_SATURATION("downstream-saturation", 2),
    TRANSFER_CONGESTION("transfer-congestion", 3),
    DEADLINE_RISK("deadline-risk", 4),
}

/** Severity of a bottleneck alert. */
internal enum class IndustryFreightAlertSeverity(
    val rawValue: Int,
    val code: String,
) {
    WARNING(1, "warn"),
    CRITICAL(2, "crit"),
}

/** Lifecycle verdict of a freight contract evaluation. */
internal enum class IndustryFreightContractStatus(val rawValue: String) {
    ACTIVE("active"),
    COMPLETED("completed"),
    OVERDUE_FAILED("overdue-failed"),
}

/** Deadline and quality grade earned upon contract completion. */
internal enum class IndustryFreightContractGrade(
    val rawValue: Int,
    val rewardMultiplierPermille: Long,
    val letter: String,
) {
    UNMET(0, 0L, "-"),
    C(1, 1_000L, "C"),
    B(2, 1_150L, "B"),
    A(3, 1_300L, "A"),
    S(4, 1_500L, "S"),
    ;

    val points: Long get() = rawValue.toLong()
    val isPassed: Boolean get() = rawValue >= C.rawValue
}

/** Unlock state of a regional campaign chapter. */
internal enum class IndustryFreightChapterUnlockStatus(val rawValue: String) {
    LOCKED("locked"),
    UNLOCKED("unlocked"),
    COMPLETED("completed"),
}

/** Overall freight campaign mastery rank, determined by earned points permille. */
internal enum class IndustryFreightCampaignRank(
    val rawValue: Int,
    val requiredPointsPermille: Long,
    val titleZH: String,
    val titleEN: String,
    val titleJA: String,
) {
    APPRENTICE(0, 0L, "見習調度員", "Freight Apprentice", "見習い輸送指令"),
    DISPATCHER(1, 150L, "貨運調度員", "Freight Dispatcher", "貨物輸送指令"),
    CORRIDOR_DIRECTOR(2, 400L, "幹線物流長", "Corridor Director", "幹線物流長"),
    REGIONAL_MASTER(3, 700L, "區域聯運大師", "Intermodal Master", "広域連運マスター"),
    GRAND_LOGISTICS(4, 950L, "全線貨運典範", "Grand Freight Steward", "全線貨物マスター"),
}

/** One transport and transformation stage inside a multi-stage freight recipe. */
internal data class IndustryFreightStageSpec(
    val stageIndex: Int,
    val fromNodeKind: IndustryFreightNodeKind,
    val toNodeKind: IndustryFreightNodeKind,
    val inputCommodity: IndustryFreightCommodity,
    val outputCommodity: IndustryFreightCommodity,
    val yieldPermille: Long,
    val baseValuePerTon: Long,
    val requiresTransferHub: Boolean,
)

/** One multi-stage supply chain recipe. */
internal data class IndustryFreightRecipeSpec(
    val id: String,
    val region: IndustryFreightRegion?,
    val stages: List<IndustryFreightStageSpec>,
    val chainCompletionBonusPermille: Long,
    val titleZH: String,
    val titleEN: String,
    val titleJA: String,
)

/** One regional contract campaign chapter. */
internal data class IndustryFreightChapterSpec(
    val id: String,
    val region: IndustryFreightRegion,
    val chapterOrder: Int,
    val recipeID: String,
    val targetFinalTons: Long,
    val deadlineDays: Long,
    val baseRewardCredits: Long,
    val prerequisiteChapterID: String?,
    val minimumPrerequisiteGrade: IndustryFreightContractGrade?,
    val requiredRegionPoints: Long,
    val requiredTotalPoints: Long,
    val titleZH: String,
    val titleEN: String,
    val titleJA: String,
)

/** One cross-platform worked case pinned by exact canonical string and FNV-1a 64 digest. */
internal data class IndustryFreightStandardCase(
    val id: String,
    val chapterID: String,
    val elapsedDays: Long,
    val deliveredFinalTonsSoFar: Long = 0L,
    val stageObservations: List<IndustryFreightStageObservation>,
    val priorCampaignRecords: List<IndustryFreightCampaignRecord> = emptyList(),
    val activeRegions: Set<IndustryFreightRegion> = IndustryFreightRegion.entries.toSet(),
    val expected: String,
    val digest: ULong,
)

internal object IndustryFreightChainSpec {
    const val CONTRACT_VERSION: Long = 1L
    const val PERMILLE_SCALE: Long = 1_000L

    const val MAX_TONS: Long = 1_000_000_000L
    const val MAX_DAYS: Long = 36_500L
    const val MAX_HOPS: Long = 16L
    const val MAX_CONGESTION_PERMILLE: Long = 2_000L
    const val MAX_CREDITS: Long = 1_000_000_000_000L

    const val HUB_TRANSFER_BONUS_PERMILLE: Long = 120L
    const val ADDITIONAL_HOP_BONUS_PERMILLE: Long = 40L
    const val MAX_BONUS_EXTRA_HOPS: Long = 1L
    const val PORT_INTERMODAL_BONUS_PERMILLE: Long = 80L
    const val MAX_STAGE_TRANSFER_BONUS_PERMILLE: Long = 250L
    const val MAX_EFFICIENT_HOPS: Long = 3L
    const val EXCESS_HOP_PENALTY_PER_HOP_PERMILLE: Long = 50L
    const val MIN_STAGE_TRANSFER_MODIFIER_PERMILLE: Long = -150L
    const val CONGESTION_PENALTY_START_PERMILLE: Long = 850L
    const val UNBROKEN_CHAIN_MIN_FULFILLMENT_PERMILLE: Long = 700L

    const val STARVATION_WARNING_PERMILLE: Long = 800L
    const val STARVATION_CRITICAL_PERMILLE: Long = 500L
    const val CAPACITY_WARNING_PERMILLE: Long = 850L
    const val CAPACITY_CRITICAL_PERMILLE: Long = 500L
    const val SATURATION_WARNING_PERMILLE: Long = 900L
    const val CONGESTION_WARNING_PERMILLE: Long = 850L
    const val CONGESTION_CRITICAL_PERMILLE: Long = 1_000L
    const val EXCESS_HOP_CRITICAL_THRESHOLD: Long = 5L
    const val DEADLINE_LAG_WARNING_PERMILLE: Long = 150L
    const val DEADLINE_LAG_CRITICAL_PERMILLE: Long = 300L

    const val GRADE_S_EARLY_MARGIN_PERMILLE: Long = 250L
    const val GRADE_S_MAX_WARNINGS: Long = 1L
    const val GRADE_A_EARLY_MARGIN_PERMILLE: Long = 150L
    const val GRADE_B_EARLY_MARGIN_PERMILLE: Long = 50L
    const val GRADE_B_MAX_CRITICALS: Long = 1L

    const val FNV_OFFSET_BASIS: ULong = 0xcbf29ce484222325uL
    const val FNV_PRIME: ULong = 0x100000001b3uL

    /** FNV-1a 64-bit over UTF-8 bytes of [text]. */
    fun fnv1a64(text: String): ULong =
        text.encodeToByteArray().fold(FNV_OFFSET_BASIS) { hash, byte ->
            (hash xor byte.toUByte().toULong()) * FNV_PRIME
        }

    val recipes: List<IndustryFreightRecipeSpec> = listOf(
        IndustryFreightRecipeSpec(
            id = "tw:recipe:port-industrial-export",
            region = IndustryFreightRegion.TAIWAN,
            stages = listOf(
                IndustryFreightStageSpec(
                    0, IndustryFreightNodeKind.PORT, IndustryFreightNodeKind.INDUSTRIAL,
                    IndustryFreightCommodity.IMPORT_BULK, IndustryFreightCommodity.INDUSTRIAL_GOODS,
                    900L, 140L, false,
                ),
                IndustryFreightStageSpec(
                    1, IndustryFreightNodeKind.INDUSTRIAL, IndustryFreightNodeKind.WAREHOUSE,
                    IndustryFreightCommodity.INDUSTRIAL_GOODS, IndustryFreightCommodity.EXPORT_CONTAINERS,
                    950L, 180L, true,
                ),
                IndustryFreightStageSpec(
                    2, IndustryFreightNodeKind.WAREHOUSE, IndustryFreightNodeKind.PORT,
                    IndustryFreightCommodity.EXPORT_CONTAINERS, IndustryFreightCommodity.EXPORT_CONTAINERS,
                    1_000L, 220L, true,
                ),
            ),
            chainCompletionBonusPermille = 250L,
            titleZH = "港埠工業外銷鏈",
            titleEN = "Port-to-Industry Export Chain",
            titleJA = "港湾工業輸出チェーン",
        ),
        IndustryFreightRecipeSpec(
            id = "tw:recipe:agri-cold-chain",
            region = IndustryFreightRegion.TAIWAN,
            stages = listOf(
                IndustryFreightStageSpec(
                    0, IndustryFreightNodeKind.AGRICULTURE, IndustryFreightNodeKind.INDUSTRIAL,
                    IndustryFreightCommodity.FARM_PRODUCE, IndustryFreightCommodity.PROCESSED_FOOD,
                    850L, 150L, false,
                ),
                IndustryFreightStageSpec(
                    1, IndustryFreightNodeKind.INDUSTRIAL, IndustryFreightNodeKind.WAREHOUSE,
                    IndustryFreightCommodity.PROCESSED_FOOD, IndustryFreightCommodity.COLD_CHAIN_SUPPLY,
                    950L, 190L, true,
                ),
            ),
            chainCompletionBonusPermille = 150L,
            titleZH = "農產冷鏈配銷鏈",
            titleEN = "Farm Cold-Chain Distribution",
            titleJA = "農産コールドチェーン輸送",
        ),
        IndustryFreightRecipeSpec(
            id = "hk:recipe:port-warehouse-distribution",
            region = IndustryFreightRegion.HONG_KONG,
            stages = listOf(
                IndustryFreightStageSpec(
                    0, IndustryFreightNodeKind.PORT, IndustryFreightNodeKind.WAREHOUSE,
                    IndustryFreightCommodity.IMPORT_BULK, IndustryFreightCommodity.INDUSTRIAL_GOODS,
                    950L, 170L, true,
                ),
                IndustryFreightStageSpec(
                    1, IndustryFreightNodeKind.WAREHOUSE, IndustryFreightNodeKind.INDUSTRIAL,
                    IndustryFreightCommodity.INDUSTRIAL_GOODS, IndustryFreightCommodity.COLD_CHAIN_SUPPLY,
                    900L, 210L, true,
                ),
            ),
            chainCompletionBonusPermille = 180L,
            titleZH = "貨櫃倉儲民生鏈",
            titleEN = "Container Warehouse Supply Chain",
            titleJA = "コンテナ倉庫供給チェーン",
        ),
        IndustryFreightRecipeSpec(
            id = "jp-kyushu:recipe:agri-port-corridor",
            region = IndustryFreightRegion.KYUSHU,
            stages = listOf(
                IndustryFreightStageSpec(
                    0, IndustryFreightNodeKind.AGRICULTURE, IndustryFreightNodeKind.INDUSTRIAL,
                    IndustryFreightCommodity.FARM_PRODUCE, IndustryFreightCommodity.PROCESSED_FOOD,
                    850L, 150L, false,
                ),
                IndustryFreightStageSpec(
                    1, IndustryFreightNodeKind.INDUSTRIAL, IndustryFreightNodeKind.WAREHOUSE,
                    IndustryFreightCommodity.PROCESSED_FOOD, IndustryFreightCommodity.COLD_CHAIN_SUPPLY,
                    950L, 180L, true,
                ),
                IndustryFreightStageSpec(
                    2, IndustryFreightNodeKind.WAREHOUSE, IndustryFreightNodeKind.PORT,
                    IndustryFreightCommodity.COLD_CHAIN_SUPPLY, IndustryFreightCommodity.EXPORT_CONTAINERS,
                    1_000L, 230L, true,
                ),
            ),
            chainCompletionBonusPermille = 250L,
            titleZH = "九州農產港埠聯運鏈",
            titleEN = "Kyushu Agri-to-Port Corridor",
            titleJA = "九州農産港湾連運ルート",
        ),
        IndustryFreightRecipeSpec(
            id = "jp-kansai:recipe:bay-manufacturing-loop",
            region = IndustryFreightRegion.KANSAI,
            stages = listOf(
                IndustryFreightStageSpec(
                    0, IndustryFreightNodeKind.PORT, IndustryFreightNodeKind.INDUSTRIAL,
                    IndustryFreightCommodity.IMPORT_BULK, IndustryFreightCommodity.INDUSTRIAL_GOODS,
                    900L, 160L, false,
                ),
                IndustryFreightStageSpec(
                    1, IndustryFreightNodeKind.INDUSTRIAL, IndustryFreightNodeKind.WAREHOUSE,
                    IndustryFreightCommodity.INDUSTRIAL_GOODS, IndustryFreightCommodity.CONSTRUCTION_SUPPLY,
                    950L, 200L, true,
                ),
                IndustryFreightStageSpec(
                    2, IndustryFreightNodeKind.WAREHOUSE, IndustryFreightNodeKind.PORT,
                    IndustryFreightCommodity.CONSTRUCTION_SUPPLY, IndustryFreightCommodity.EXPORT_CONTAINERS,
                    1_000L, 240L, true,
                ),
            ),
            chainCompletionBonusPermille = 250L,
            titleZH = "灣岸臨海工業循環鏈",
            titleEN = "Bay Area Manufacturing Loop",
            titleJA = "湾岸工業循環チェーン",
        ),
        IndustryFreightRecipeSpec(
            id = "fi-rovaniemi:recipe:arctic-forestry-export",
            region = IndustryFreightRegion.ROVANIEMI,
            stages = listOf(
                IndustryFreightStageSpec(
                    0, IndustryFreightNodeKind.FORESTRY, IndustryFreightNodeKind.INDUSTRIAL,
                    IndustryFreightCommodity.RAW_TIMBER, IndustryFreightCommodity.LUMBER_PULP,
                    800L, 160L, false,
                ),
                IndustryFreightStageSpec(
                    1, IndustryFreightNodeKind.INDUSTRIAL, IndustryFreightNodeKind.WAREHOUSE,
                    IndustryFreightCommodity.LUMBER_PULP, IndustryFreightCommodity.ARCTIC_TIMBER_EXPORT,
                    950L, 200L, true,
                ),
                IndustryFreightStageSpec(
                    2, IndustryFreightNodeKind.WAREHOUSE, IndustryFreightNodeKind.PORT,
                    IndustryFreightCommodity.ARCTIC_TIMBER_EXPORT, IndustryFreightCommodity.EXPORT_CONTAINERS,
                    1_000L, 260L, true,
                ),
            ),
            chainCompletionBonusPermille = 300L,
            titleZH = "極圈原木紙漿外銷鏈",
            titleEN = "Arctic Timber and Pulp Export",
            titleJA = "極圏木材パルプ輸出チェーン",
        ),
        IndustryFreightRecipeSpec(
            id = "shared:recipe:forestry-construction",
            region = null,
            stages = listOf(
                IndustryFreightStageSpec(
                    0, IndustryFreightNodeKind.FORESTRY, IndustryFreightNodeKind.INDUSTRIAL,
                    IndustryFreightCommodity.RAW_TIMBER, IndustryFreightCommodity.LUMBER_PULP,
                    800L, 140L, false,
                ),
                IndustryFreightStageSpec(
                    1, IndustryFreightNodeKind.INDUSTRIAL, IndustryFreightNodeKind.WAREHOUSE,
                    IndustryFreightCommodity.LUMBER_PULP, IndustryFreightCommodity.CONSTRUCTION_SUPPLY,
                    950L, 180L, true,
                ),
            ),
            chainCompletionBonusPermille = 150L,
            titleZH = "林產製材營建鏈",
            titleEN = "Forestry Construction Supply",
            titleJA = "林産製材資材チェーン",
        ),
        IndustryFreightRecipeSpec(
            id = "shared:recipe:port-agri-consolidation",
            region = null,
            stages = listOf(
                IndustryFreightStageSpec(
                    0, IndustryFreightNodeKind.AGRICULTURE, IndustryFreightNodeKind.WAREHOUSE,
                    IndustryFreightCommodity.FARM_PRODUCE, IndustryFreightCommodity.COLD_CHAIN_SUPPLY,
                    900L, 130L, true,
                ),
                IndustryFreightStageSpec(
                    1, IndustryFreightNodeKind.WAREHOUSE, IndustryFreightNodeKind.PORT,
                    IndustryFreightCommodity.COLD_CHAIN_SUPPLY, IndustryFreightCommodity.EXPORT_CONTAINERS,
                    1_000L, 170L, true,
                ),
            ),
            chainCompletionBonusPermille = 150L,
            titleZH = "農產倉儲外銷集運鏈",
            titleEN = "Agri Warehouse Port Consolidation",
            titleJA = "農産倉庫港湾集約チェーン",
        ),
    )

    val chapters: List<IndustryFreightChapterSpec> = listOf(
        // Taiwan
        IndustryFreightChapterSpec(
            id = "tw:chapter:1", region = IndustryFreightRegion.TAIWAN, chapterOrder = 1,
            recipeID = "tw:recipe:port-industrial-export",
            targetFinalTons = 600L, deadlineDays = 20L, baseRewardCredits = 200_000L,
            prerequisiteChapterID = null, minimumPrerequisiteGrade = null,
            requiredRegionPoints = 0L, requiredTotalPoints = 0L,
            titleZH = "港埠工業啟航", titleEN = "Harbour Industry Launch", titleJA = "港湾工業の始動",
        ),
        IndustryFreightChapterSpec(
            id = "tw:chapter:2", region = IndustryFreightRegion.TAIWAN, chapterOrder = 2,
            recipeID = "tw:recipe:agri-cold-chain",
            targetFinalTons = 900L, deadlineDays = 24L, baseRewardCredits = 320_000L,
            prerequisiteChapterID = "tw:chapter:1", minimumPrerequisiteGrade = IndustryFreightContractGrade.C,
            requiredRegionPoints = 2L, requiredTotalPoints = 2L,
            titleZH = "平原農產冷鏈", titleEN = "Plains Cold-Chain Express", titleJA = "平野農産コールド便",
        ),
        IndustryFreightChapterSpec(
            id = "tw:chapter:3", region = IndustryFreightRegion.TAIWAN, chapterOrder = 3,
            recipeID = "shared:recipe:forestry-construction",
            targetFinalTons = 1_400L, deadlineDays = 28L, baseRewardCredits = 500_000L,
            prerequisiteChapterID = "tw:chapter:2", minimumPrerequisiteGrade = IndustryFreightContractGrade.B,
            requiredRegionPoints = 5L, requiredTotalPoints = 5L,
            titleZH = "環島林產營建聯運", titleEN = "Island Timber Supply Network", titleJA = "環島林産資材連運",
        ),
        // Hong Kong
        IndustryFreightChapterSpec(
            id = "hk:chapter:1", region = IndustryFreightRegion.HONG_KONG, chapterOrder = 1,
            recipeID = "hk:recipe:port-warehouse-distribution",
            targetFinalTons = 500L, deadlineDays = 18L, baseRewardCredits = 220_000L,
            prerequisiteChapterID = null, minimumPrerequisiteGrade = null,
            requiredRegionPoints = 0L, requiredTotalPoints = 0L,
            titleZH = "碼頭倉儲接駁", titleEN = "Wharf Warehouse Link", titleJA = "埠頭倉庫連絡輸送",
        ),
        IndustryFreightChapterSpec(
            id = "hk:chapter:2", region = IndustryFreightRegion.HONG_KONG, chapterOrder = 2,
            recipeID = "shared:recipe:port-agri-consolidation",
            targetFinalTons = 800L, deadlineDays = 22L, baseRewardCredits = 340_000L,
            prerequisiteChapterID = "hk:chapter:1", minimumPrerequisiteGrade = IndustryFreightContractGrade.C,
            requiredRegionPoints = 2L, requiredTotalPoints = 2L,
            titleZH = "口岸農產集散", titleEN = "Cross-Border Produce Hub", titleJA = "口岸農産集散輸送",
        ),
        IndustryFreightChapterSpec(
            id = "hk:chapter:3", region = IndustryFreightRegion.HONG_KONG, chapterOrder = 3,
            recipeID = "hk:recipe:port-warehouse-distribution",
            targetFinalTons = 1_300L, deadlineDays = 25L, baseRewardCredits = 520_000L,
            prerequisiteChapterID = "hk:chapter:2", minimumPrerequisiteGrade = IndustryFreightContractGrade.B,
            requiredRegionPoints = 5L, requiredTotalPoints = 5L,
            titleZH = "高密轉運樞紐", titleEN = "High-Density Transfer Hub", titleJA = "高密度積替拠点",
        ),
        // Kyushu
        IndustryFreightChapterSpec(
            id = "jp-kyushu:chapter:1", region = IndustryFreightRegion.KYUSHU, chapterOrder = 1,
            recipeID = "jp-kyushu:recipe:agri-port-corridor",
            targetFinalTons = 650L, deadlineDays = 22L, baseRewardCredits = 240_000L,
            prerequisiteChapterID = null, minimumPrerequisiteGrade = null,
            requiredRegionPoints = 0L, requiredTotalPoints = 0L,
            titleZH = "農產北送幹線", titleEN = "Northern Produce Trunk", titleJA = "農産北上貨物幹線",
        ),
        IndustryFreightChapterSpec(
            id = "jp-kyushu:chapter:2", region = IndustryFreightRegion.KYUSHU, chapterOrder = 2,
            recipeID = "shared:recipe:forestry-construction",
            targetFinalTons = 950L, deadlineDays = 24L, baseRewardCredits = 360_000L,
            prerequisiteChapterID = "jp-kyushu:chapter:1", minimumPrerequisiteGrade = IndustryFreightContractGrade.C,
            requiredRegionPoints = 2L, requiredTotalPoints = 2L,
            titleZH = "山林紙漿營建網", titleEN = "Mountain Timber Corridor", titleJA = "山林製材資材網",
        ),
        IndustryFreightChapterSpec(
            id = "jp-kyushu:chapter:3", region = IndustryFreightRegion.KYUSHU, chapterOrder = 3,
            recipeID = "jp-kyushu:recipe:agri-port-corridor",
            targetFinalTons = 1_500L, deadlineDays = 28L, baseRewardCredits = 560_000L,
            prerequisiteChapterID = "jp-kyushu:chapter:2", minimumPrerequisiteGrade = IndustryFreightContractGrade.B,
            requiredRegionPoints = 5L, requiredTotalPoints = 5L,
            titleZH = "海峽港埠總聯運", titleEN = "Strait Intermodal Mastery", titleJA = "海峡港湾総連運",
        ),
        // Kansai
        IndustryFreightChapterSpec(
            id = "jp-kansai:chapter:1", region = IndustryFreightRegion.KANSAI, chapterOrder = 1,
            recipeID = "jp-kansai:recipe:bay-manufacturing-loop",
            targetFinalTons = 700L, deadlineDays = 20L, baseRewardCredits = 250_000L,
            prerequisiteChapterID = null, minimumPrerequisiteGrade = null,
            requiredRegionPoints = 0L, requiredTotalPoints = 0L,
            titleZH = "灣岸工業循環", titleEN = "Bay Industrial Circuit", titleJA = "湾岸工業ループ",
        ),
        IndustryFreightChapterSpec(
            id = "jp-kansai:chapter:2", region = IndustryFreightRegion.KANSAI, chapterOrder = 2,
            recipeID = "shared:recipe:port-agri-consolidation",
            targetFinalTons = 1_000L, deadlineDays = 24L, baseRewardCredits = 380_000L,
            prerequisiteChapterID = "jp-kansai:chapter:1", minimumPrerequisiteGrade = IndustryFreightContractGrade.C,
            requiredRegionPoints = 2L, requiredTotalPoints = 2L,
            titleZH = "丘陵農產外銷線", titleEN = "Hillside Produce Export", titleJA = "丘陵農産輸出便",
        ),
        IndustryFreightChapterSpec(
            id = "jp-kansai:chapter:3", region = IndustryFreightRegion.KANSAI, chapterOrder = 3,
            recipeID = "jp-kansai:recipe:bay-manufacturing-loop",
            targetFinalTons = 1_600L, deadlineDays = 28L, baseRewardCredits = 600_000L,
            prerequisiteChapterID = "jp-kansai:chapter:2", minimumPrerequisiteGrade = IndustryFreightContractGrade.B,
            requiredRegionPoints = 5L, requiredTotalPoints = 5L,
            titleZH = "廣域港工雙樞紐", titleEN = "Wide-Area Port-Industry Hub", titleJA = "広域港工ダブル拠点",
        ),
        // Rovaniemi
        IndustryFreightChapterSpec(
            id = "fi-rovaniemi:chapter:1", region = IndustryFreightRegion.ROVANIEMI, chapterOrder = 1,
            recipeID = "fi-rovaniemi:recipe:arctic-forestry-export",
            targetFinalTons = 550L, deadlineDays = 22L, baseRewardCredits = 260_000L,
            prerequisiteChapterID = null, minimumPrerequisiteGrade = null,
            requiredRegionPoints = 0L, requiredTotalPoints = 0L,
            titleZH = "極圈原木採運", titleEN = "Arctic Timber Haul", titleJA = "極圏原木輸送",
        ),
        IndustryFreightChapterSpec(
            id = "fi-rovaniemi:chapter:2", region = IndustryFreightRegion.ROVANIEMI, chapterOrder = 2,
            recipeID = "shared:recipe:forestry-construction",
            targetFinalTons = 850L, deadlineDays = 24L, baseRewardCredits = 390_000L,
            prerequisiteChapterID = "fi-rovaniemi:chapter:1", minimumPrerequisiteGrade = IndustryFreightContractGrade.C,
            requiredRegionPoints = 2L, requiredTotalPoints = 2L,
            titleZH = "寒帶營建儲運線", titleEN = "Subarctic Timber Depot", titleJA = "寒帯資材備蓄ルート",
        ),
        IndustryFreightChapterSpec(
            id = "fi-rovaniemi:chapter:3", region = IndustryFreightRegion.ROVANIEMI, chapterOrder = 3,
            recipeID = "fi-rovaniemi:recipe:arctic-forestry-export",
            targetFinalTons = 1_350L, deadlineDays = 28L, baseRewardCredits = 620_000L,
            prerequisiteChapterID = "fi-rovaniemi:chapter:2", minimumPrerequisiteGrade = IndustryFreightContractGrade.B,
            requiredRegionPoints = 5L, requiredTotalPoints = 5L,
            titleZH = "極夜不凍港總輸送", titleEN = "Polar Night Ice-Free Export", titleJA = "極夜不凍港総輸送",
        ),
    )

    fun recipe(id: String): IndustryFreightRecipeSpec? = recipes.firstOrNull { it.id == id }

    fun chapter(id: String): IndustryFreightChapterSpec? = chapters.firstOrNull { it.id == id }

    private fun obs(
        index: Int,
        supply: Long,
        cap: Long,
        demand: Long,
        stock: Long = 100L,
        storageCap: Long = 2_000L,
        hops: Long = 1L,
        hub: Boolean = true,
        congestion: Long = 400L,
    ) = IndustryFreightStageObservation(
        stageIndex = index,
        sourceSupplyTons = supply,
        transportCapacityTons = cap,
        destinationDemandTons = demand,
        destinationStockTons = stock,
        destinationStorageCapTons = storageCap,
        transferHops = hops,
        usesDedicatedTransferHub = hub,
        transferCongestionPermille = congestion,
    )

    val cases: List<IndustryFreightStandardCase> = listOf(
        IndustryFreightStandardCase(
            id = "C01",
            chapterID = "tw:chapter:1",
            elapsedDays = 14L,
            stageObservations = listOf(
                obs(0, supply = 800L, cap = 800L, demand = 800L, hops = 1L, hub = true, congestion = 300L),
                obs(1, supply = 0L, cap = 750L, demand = 700L, hops = 1L, hub = true, congestion = 400L),
                obs(2, supply = 0L, cap = 700L, demand = 650L, hops = 2L, hub = true, congestion = 500L),
            ),
            expected = "C01 tw:chapter:1 st=completed gr=S out=684/600(1000) day=14/20(300) intact=true mass=true bon=443 cred=565883+300000=865883 stages=[s0:800/720/0/0/80,s1:720/684/0/0/120,s2:684/684/0/0/240] alerts=[] camp=1/15:4/60(66) rank=0 next=tw:chapter:2 reg=[tw=1/3:4,hk=0/3:0,jp-kyushu=0/3:0,jp-kansai=0/3:0,fi-rovaniemi=0/3:0] unl=[tw:chapter:1=S,tw:chapter:2=open,hk:chapter:1=open,jp-kyushu:chapter:1=open,jp-kansai:chapter:1=open,fi-rovaniemi:chapter:1=open]",
            digest = 0x81c1f306e5e020c6uL,
        ),
        IndustryFreightStandardCase(
            id = "C02",
            chapterID = "tw:chapter:1",
            elapsedDays = 16L,
            stageObservations = listOf(
                obs(0, supply = 800L, cap = 800L, demand = 800L, stock = 1_840L, storageCap = 2_000L, hops = 1L, hub = true, congestion = 300L),
                obs(1, supply = 0L, cap = 750L, demand = 700L, stock = 100L, storageCap = 2_000L, hops = 1L, hub = true, congestion = 880L),
                obs(2, supply = 0L, cap = 700L, demand = 650L, stock = 100L, storageCap = 2_000L, hops = 1L, hub = true, congestion = 400L),
            ),
            expected = "C02 tw:chapter:1 st=completed gr=A out=684/600(1000) day=16/20(200) intact=true mass=true bon=414 cred=554471+260000=814471 stages=[s0:800/720/0/0/80,s1:720/684/0/0/96,s2:684/684/0/0/200] alerts=[0:downstream-saturation:warn:920:0,1:transfer-congestion:warn:880:0] camp=1/15:3/60(50) rank=0 next=tw:chapter:2 reg=[tw=1/3:3,hk=0/3:0,jp-kyushu=0/3:0,jp-kansai=0/3:0,fi-rovaniemi=0/3:0] unl=[tw:chapter:1=A,tw:chapter:2=open,hk:chapter:1=open,jp-kyushu:chapter:1=open,jp-kansai:chapter:1=open,fi-rovaniemi:chapter:1=open]",
            digest = 0x42a9001088cbd7bauL,
        ),
        IndustryFreightStandardCase(
            id = "C03",
            chapterID = "tw:chapter:2",
            elapsedDays = 22L,
            stageObservations = listOf(
                obs(0, supply = 400L, cap = 1_000L, demand = 1_000L, hops = 0L, hub = false, congestion = 200L),
                obs(1, supply = 700L, cap = 1_100L, demand = 1_000L, hops = 1L, hub = true, congestion = 400L),
            ),
            priorCampaignRecords = listOf(
                IndustryFreightCampaignRecord("tw:chapter:1", IndustryFreightContractGrade.B, 18L, 620L),
            ),
            expected = "C03 tw:chapter:2 st=completed gr=B out=988/900(1000) day=22/24(83) intact=false mass=true bon=92 cred=281312+368000=649312 stages=[s0:400/340/0/0/0,s1:1040/988/0/0/120] alerts=[0:upstream-starvation:crit:400:600] camp=2/15:4/60(66) rank=0 next=hk:chapter:1 reg=[tw=2/3:4,hk=0/3:0,jp-kyushu=0/3:0,jp-kansai=0/3:0,fi-rovaniemi=0/3:0] unl=[tw:chapter:1=B,tw:chapter:2=B,hk:chapter:1=open,jp-kyushu:chapter:1=open,jp-kansai:chapter:1=open,fi-rovaniemi:chapter:1=open]",
            digest = 0x88eb3802f4123feauL,
        ),
        IndustryFreightStandardCase(
            id = "C04",
            chapterID = "tw:chapter:2",
            elapsedDays = 24L,
            stageObservations = listOf(
                obs(0, supply = 1_200L, cap = 1_200L, demand = 1_100L, hops = 0L, hub = false, congestion = 300L),
                obs(1, supply = 0L, cap = 1_100L, demand = 1_000L, hops = 1L, hub = true, congestion = 450L),
            ),
            priorCampaignRecords = listOf(
                IndustryFreightCampaignRecord("tw:chapter:1", IndustryFreightContractGrade.A, 16L, 650L),
            ),
            expected = "C04 tw:chapter:2 st=completed gr=C out=969/900(1000) day=24/24(0) intact=true mass=true bon=221 cred=456614+320000=776614 stages=[s0:1200/1020/0/0/0,s1:1020/969/0/0/120] alerts=[] camp=2/15:4/60(66) rank=0 next=hk:chapter:1 reg=[tw=2/3:4,hk=0/3:0,jp-kyushu=0/3:0,jp-kansai=0/3:0,fi-rovaniemi=0/3:0] unl=[tw:chapter:1=A,tw:chapter:2=C,hk:chapter:1=open,jp-kyushu:chapter:1=open,jp-kansai:chapter:1=open,fi-rovaniemi:chapter:1=open]",
            digest = 0x9e74abd49342dd4fuL,
        ),
        IndustryFreightStandardCase(
            id = "C05",
            chapterID = "hk:chapter:1",
            elapsedDays = 18L,
            stageObservations = listOf(
                obs(0, supply = 400L, cap = 400L, demand = 500L, hops = 1L, hub = true, congestion = 600L),
                obs(1, supply = 0L, cap = 400L, demand = 500L, hops = 1L, hub = true, congestion = 600L),
            ),
            expected = "C05 hk:chapter:1 st=overdue-failed gr=- out=342/500(684) day=18/18(0) intact=true mass=true bon=365 cred=201751+0=201751 stages=[s0:400/380/0/0/200,s1:380/342/0/0/120] alerts=[-1:deadline-risk:crit:316:158,1:upstream-starvation:warn:760:120] camp=0/15:0/60(0) rank=0 next=tw:chapter:1 reg=[tw=0/3:0,hk=0/3:0,jp-kyushu=0/3:0,jp-kansai=0/3:0,fi-rovaniemi=0/3:0] unl=[tw:chapter:1=open,hk:chapter:1=open,jp-kyushu:chapter:1=open,jp-kansai:chapter:1=open,fi-rovaniemi:chapter:1=open]",
            digest = 0x7ea7feba5fe37766uL,
        ),
        IndustryFreightStandardCase(
            id = "C06",
            chapterID = "hk:chapter:1",
            elapsedDays = 12L,
            deliveredFinalTonsSoFar = 100L,
            stageObservations = listOf(
                obs(0, supply = 160L, cap = 200L, demand = 200L, hops = 1L, hub = true, congestion = 400L),
                obs(1, supply = 0L, cap = 200L, demand = 150L, hops = 1L, hub = true, congestion = 400L),
            ),
            expected = "C06 hk:chapter:1 st=active gr=- out=236/500(472) day=12/18(333) intact=true mass=true bon=365 cred=80700+0=80700 stages=[s0:160/152/0/0/200,s1:152/136/0/0/120] alerts=[-1:deadline-risk:warn:194:264] camp=0/15:0/60(0) rank=0 next=tw:chapter:1 reg=[tw=0/3:0,hk=0/3:0,jp-kyushu=0/3:0,jp-kansai=0/3:0,fi-rovaniemi=0/3:0] unl=[tw:chapter:1=open,hk:chapter:1=open,jp-kyushu:chapter:1=open,jp-kansai:chapter:1=open,fi-rovaniemi:chapter:1=open]",
            digest = 0x849814e089b86577uL,
        ),
        IndustryFreightStandardCase(
            id = "C07",
            chapterID = "hk:chapter:1",
            elapsedDays = 6L,
            deliveredFinalTonsSoFar = 80L,
            stageObservations = listOf(
                obs(0, supply = 160L, cap = 200L, demand = 160L, hops = 1L, hub = true, congestion = 300L),
                obs(1, supply = 0L, cap = 200L, demand = 150L, hops = 1L, hub = true, congestion = 300L),
            ),
            expected = "C07 hk:chapter:1 st=active gr=- out=216/500(432) day=6/18(666) intact=true mass=true bon=365 cred=80700+0=80700 stages=[s0:160/152/0/0/200,s1:152/136/0/0/120] alerts=[] camp=0/15:0/60(0) rank=0 next=tw:chapter:1 reg=[tw=0/3:0,hk=0/3:0,jp-kyushu=0/3:0,jp-kansai=0/3:0,fi-rovaniemi=0/3:0] unl=[tw:chapter:1=open,hk:chapter:1=open,jp-kyushu:chapter:1=open,jp-kansai:chapter:1=open,fi-rovaniemi:chapter:1=open]",
            digest = 0xebe3e5c372b429d4uL,
        ),
        IndustryFreightStandardCase(
            id = "C08",
            chapterID = "jp-kyushu:chapter:1",
            elapsedDays = 19L,
            stageObservations = listOf(
                obs(0, supply = 1_000L, cap = 1_000L, demand = 1_000L, stock = 200L, storageCap = 2_000L, hops = 0L, hub = false, congestion = 200L),
                obs(1, supply = 0L, cap = 850L, demand = 600L, stock = 480L, storageCap = 500L, hops = 1L, hub = true, congestion = 500L),
                obs(2, supply = 120L, cap = 800L, demand = 700L, stock = 100L, storageCap = 2_000L, hops = 1L, hub = true, congestion = 400L),
            ),
            expected = "C08 jp-kyushu:chapter:1 st=completed gr=B out=709/650(1000) day=19/22(136) intact=true mass=true bon=385 cred=588345+276000=864345 stages=[s0:1000/850/0/0/0,s1:620/589/230/0/120,s2:709/709/0/0/200] alerts=[1:downstream-saturation:crit:1000:230] camp=1/15:2/60(33) rank=0 next=tw:chapter:1 reg=[tw=0/3:0,hk=0/3:0,jp-kyushu=1/3:2,jp-kansai=0/3:0,fi-rovaniemi=0/3:0] unl=[tw:chapter:1=open,hk:chapter:1=open,jp-kyushu:chapter:1=B,jp-kyushu:chapter:2=open,jp-kansai:chapter:1=open,fi-rovaniemi:chapter:1=open]",
            digest = 0xb83c7b0a1c0aef0duL,
        ),
        IndustryFreightStandardCase(
            id = "C09",
            chapterID = "jp-kyushu:chapter:2",
            elapsedDays = 20L,
            deliveredFinalTonsSoFar = 600L,
            stageObservations = listOf(
                obs(0, supply = 1_500L, cap = 400L, demand = 400L, hops = 0L, hub = false, congestion = 200L),
                obs(1, supply = 100L, cap = 450L, demand = 420L, hops = 1L, hub = true, congestion = 350L),
            ),
            priorCampaignRecords = listOf(
                IndustryFreightCampaignRecord("jp-kyushu:chapter:1", IndustryFreightContractGrade.S, 14L, 720L),
            ),
            expected = "C09 jp-kyushu:chapter:2 st=completed gr=B out=999/950(1000) day=20/24(166) intact=true mass=true bon=229 cred=161772+414000=575772 stages=[s0:400/320/0/1100/0,s1:420/399/0/0/120] alerts=[0:capacity-shortfall:crit:266:1100] camp=2/15:6/60(100) rank=0 next=tw:chapter:1 reg=[tw=0/3:0,hk=0/3:0,jp-kyushu=2/3:6,jp-kansai=0/3:0,fi-rovaniemi=0/3:0] unl=[tw:chapter:1=open,hk:chapter:1=open,jp-kyushu:chapter:1=S,jp-kyushu:chapter:2=B,jp-kyushu:chapter:3=open,jp-kansai:chapter:1=open,fi-rovaniemi:chapter:1=open]",
            digest = 0xc44328e92cea8bc6uL,
        ),
        IndustryFreightStandardCase(
            id = "C10",
            chapterID = "jp-kansai:chapter:1",
            elapsedDays = 15L,
            stageObservations = listOf(
                obs(0, supply = 900L, cap = 900L, demand = 900L, hops = 6L, hub = true, congestion = 300L),
                obs(1, supply = 0L, cap = 850L, demand = 800L, hops = 2L, hub = true, congestion = 1_050L),
                obs(2, supply = 0L, cap = 800L, demand = 750L, hops = 1L, hub = true, congestion = 925L),
            ),
            expected = "C10 jp-kansai:chapter:1 st=completed gr=C out=769/700(1000) day=15/20(250) intact=true mass=true bon=286 cred=630870+250000=880870 stages=[s0:900/810/0/0/-30,s1:810/769/0/0/0,s2:769/769/0/0/100] alerts=[0:transfer-congestion:crit:2000:0,1:transfer-congestion:crit:1050:0,2:transfer-congestion:warn:925:0] camp=1/15:1/60(16) rank=0 next=tw:chapter:1 reg=[tw=0/3:0,hk=0/3:0,jp-kyushu=0/3:0,jp-kansai=1/3:1,fi-rovaniemi=0/3:0] unl=[tw:chapter:1=open,hk:chapter:1=open,jp-kyushu:chapter:1=open,jp-kansai:chapter:1=C,fi-rovaniemi:chapter:1=open]",
            digest = 0x646334483d13332cuL,
        ),
        IndustryFreightStandardCase(
            id = "C11",
            chapterID = "fi-rovaniemi:chapter:1",
            elapsedDays = 15L,
            stageObservations = listOf(
                obs(0, supply = 800L, cap = 800L, demand = 800L, hops = 0L, hub = false, congestion = 200L),
                obs(1, supply = 0L, cap = 650L, demand = 640L, hops = 1L, hub = true, congestion = 350L),
                obs(2, supply = 0L, cap = 650L, demand = 600L, hops = 2L, hub = true, congestion = 400L),
            ),
            expected = "C11 fi-rovaniemi:chapter:1 st=completed gr=S out=608/550(1000) day=15/22(318) intact=true mass=true bon=467 cred=607592+390000=997592 stages=[s0:800/640/0/0/0,s1:640/608/0/0/120,s2:608/608/0/0/240] alerts=[] camp=1/15:4/60(66) rank=0 next=tw:chapter:1 reg=[tw=0/3:0,hk=0/3:0,jp-kyushu=0/3:0,jp-kansai=0/3:0,fi-rovaniemi=1/3:4] unl=[tw:chapter:1=open,hk:chapter:1=open,jp-kyushu:chapter:1=open,jp-kansai:chapter:1=open,fi-rovaniemi:chapter:1=S,fi-rovaniemi:chapter:2=open]",
            digest = 0x8d9a5135df704ca6uL,
        ),
        IndustryFreightStandardCase(
            id = "C12",
            chapterID = "fi-rovaniemi:chapter:3",
            elapsedDays = 21L,
            stageObservations = listOf(
                obs(0, supply = 1_900L, cap = 1_900L, demand = 1_900L, hops = 0L, hub = false, congestion = 200L),
                obs(1, supply = 0L, cap = 1_600L, demand = 1_500L, hops = 1L, hub = true, congestion = 400L),
                obs(2, supply = 0L, cap = 1_500L, demand = 1_400L, hops = 2L, hub = true, congestion = 500L),
            ),
            priorCampaignRecords = listOf(
                IndustryFreightCampaignRecord("fi-rovaniemi:chapter:1", IndustryFreightContractGrade.A, 17L, 580L),
                IndustryFreightCampaignRecord("fi-rovaniemi:chapter:2", IndustryFreightContractGrade.B, 22L, 880L),
                IndustryFreightCampaignRecord("tw:chapter:1", IndustryFreightContractGrade.C, 20L, 600L),
            ),
            expected = "C12 fi-rovaniemi:chapter:3 st=completed gr=S out=1444/1350(1000) day=21/28(250) intact=true mass=true bon=467 cred=1443032+930000=2373032 stages=[s0:1900/1520/0/0/0,s1:1520/1444/0/0/120,s2:1444/1444/0/0/240] alerts=[] camp=4/15:10/60(166) rank=1 next=hk:chapter:1 reg=[tw=1/3:1,hk=0/3:0,jp-kyushu=0/3:0,jp-kansai=0/3:0,fi-rovaniemi=3/3:9] unl=[tw:chapter:1=C,hk:chapter:1=open,jp-kyushu:chapter:1=open,jp-kansai:chapter:1=open,fi-rovaniemi:chapter:1=A,fi-rovaniemi:chapter:2=B,fi-rovaniemi:chapter:3=S]",
            digest = 0x9acf0a8f6c3dfbefuL,
        ),
        IndustryFreightStandardCase(
            id = "C13",
            chapterID = "tw:chapter:1",
            elapsedDays = 17L,
            stageObservations = listOf(
                obs(0, supply = 800L, cap = 800L, demand = 800L, hops = 1L, hub = true, congestion = 300L),
                obs(1, supply = 0L, cap = 750L, demand = 700L, hops = 1L, hub = true, congestion = 400L),
                obs(2, supply = 0L, cap = 700L, demand = 650L, hops = 1L, hub = true, congestion = 400L),
            ),
            priorCampaignRecords = listOf(
                IndustryFreightCampaignRecord("hk:chapter:2", IndustryFreightContractGrade.S, 10L, 900L),
                IndustryFreightCampaignRecord("tw:chapter:1", IndustryFreightContractGrade.C, 20L, 605L),
                IndustryFreightCampaignRecord("tw:chapter:1", IndustryFreightContractGrade.S, 13L, 640L),
                IndustryFreightCampaignRecord("tw:chapter:1", IndustryFreightContractGrade.B, 12L, 700L),
            ),
            expected = "C13 tw:chapter:1 st=completed gr=A out=684/600(1000) day=17/20(150) intact=true mass=true bon=424 cred=558360+260000=818360 stages=[s0:800/720/0/0/80,s1:720/684/0/0/120,s2:684/684/0/0/200] alerts=[] camp=1/15:4/60(66) rank=0 next=tw:chapter:2 reg=[tw=1/3:4,hk=0/3:0,jp-kyushu=0/3:0,jp-kansai=0/3:0,fi-rovaniemi=0/3:0] unl=[tw:chapter:1=S,tw:chapter:2=open,hk:chapter:1=open,jp-kyushu:chapter:1=open,jp-kansai:chapter:1=open,fi-rovaniemi:chapter:1=open]",
            digest = 0xd4057f457624924fuL,
        ),
        IndustryFreightStandardCase(
            id = "C14",
            chapterID = "jp-kyushu:chapter:1",
            elapsedDays = 17L,
            deliveredFinalTonsSoFar = 400L,
            stageObservations = listOf(
                obs(0, supply = 333L, cap = 333L, demand = 333L, hops = 0L, hub = false, congestion = 100L),
                obs(1, supply = 0L, cap = 300L, demand = 283L, hops = 1L, hub = true, congestion = 200L),
                obs(2, supply = 0L, cap = 300L, demand = 268L, hops = 1L, hub = true, congestion = 300L),
            ),
            expected = "C14 jp-kyushu:chapter:1 st=completed gr=A out=668/650(1000) day=17/22(227) intact=true mass=true bon=391 cred=226212+312000=538212 stages=[s0:333/283/0/0/0,s1:283/268/0/0/120,s2:268/268/0/0/200] alerts=[] camp=1/15:3/60(50) rank=0 next=tw:chapter:1 reg=[tw=0/3:0,hk=0/3:0,jp-kyushu=1/3:3,jp-kansai=0/3:0,fi-rovaniemi=0/3:0] unl=[tw:chapter:1=open,hk:chapter:1=open,jp-kyushu:chapter:1=A,jp-kyushu:chapter:2=open,jp-kansai:chapter:1=open,fi-rovaniemi:chapter:1=open]",
            digest = 0xd30619adc81c4d01uL,
        ),
        IndustryFreightStandardCase(
            id = "C15",
            chapterID = "jp-kansai:chapter:1",
            elapsedDays = -5L,
            deliveredFinalTonsSoFar = -100L,
            stageObservations = listOf(
                obs(0, supply = Long.MAX_VALUE, cap = Long.MAX_VALUE, demand = 700L, stock = -50L, storageCap = 0L, hops = -3L, hub = true, congestion = -10L),
                obs(1, supply = -20L, cap = 100L, demand = 500L, stock = 500L, storageCap = 500L, hops = 99L, hub = true, congestion = 9_999L),
            ),
            expected = "C15 jp-kansai:chapter:1 st=active gr=- out=0/700(0) day=0/20(1000) intact=false mass=true bon=-22 cred=129000+0=129000 stages=[s0:700/630/999999300/0/0,s1:100/95/0/530/-150,s2:0/0/0/95/0] alerts=[0:downstream-saturation:crit:1000:999999300,1:capacity-shortfall:crit:158:530,1:transfer-congestion:crit:2000:0,2:capacity-shortfall:crit:0:95,2:downstream-saturation:crit:1000:0,1:downstream-saturation:warn:1000:0] camp=0/15:0/60(0) rank=0 next=tw:chapter:1 reg=[tw=0/3:0,hk=0/3:0,jp-kyushu=0/3:0,jp-kansai=0/3:0,fi-rovaniemi=0/3:0] unl=[tw:chapter:1=open,hk:chapter:1=open,jp-kyushu:chapter:1=open,jp-kansai:chapter:1=open,fi-rovaniemi:chapter:1=open]",
            digest = 0x58ea1edafe367719uL,
        ),
        IndustryFreightStandardCase(
            id = "C16",
            chapterID = "fi-rovaniemi:chapter:3",
            elapsedDays = 18L,
            stageObservations = listOf(
                obs(0, supply = 2_000L, cap = 2_000L, demand = 2_000L, hops = 0L, hub = false, congestion = 150L),
                obs(1, supply = 0L, cap = 1_700L, demand = 1_600L, hops = 1L, hub = true, congestion = 250L),
                obs(2, supply = 0L, cap = 1_600L, demand = 1_500L, hops = 2L, hub = true, congestion = 350L),
            ),
            priorCampaignRecords = listOf(
                IndustryFreightCampaignRecord("tw:chapter:1", IndustryFreightContractGrade.S, 12L, 650L),
                IndustryFreightCampaignRecord("tw:chapter:2", IndustryFreightContractGrade.S, 16L, 950L),
                IndustryFreightCampaignRecord("tw:chapter:3", IndustryFreightContractGrade.S, 18L, 1_450L),
                IndustryFreightCampaignRecord("hk:chapter:1", IndustryFreightContractGrade.S, 11L, 550L),
                IndustryFreightCampaignRecord("hk:chapter:2", IndustryFreightContractGrade.S, 14L, 860L),
                IndustryFreightCampaignRecord("hk:chapter:3", IndustryFreightContractGrade.S, 17L, 1_360L),
                IndustryFreightCampaignRecord("jp-kyushu:chapter:1", IndustryFreightContractGrade.S, 14L, 700L),
                IndustryFreightCampaignRecord("jp-kyushu:chapter:2", IndustryFreightContractGrade.S, 16L, 1_000L),
                IndustryFreightCampaignRecord("jp-kyushu:chapter:3", IndustryFreightContractGrade.S, 19L, 1_550L),
                IndustryFreightCampaignRecord("jp-kansai:chapter:1", IndustryFreightContractGrade.S, 13L, 760L),
                IndustryFreightCampaignRecord("jp-kansai:chapter:2", IndustryFreightContractGrade.S, 16L, 1_050L),
                IndustryFreightCampaignRecord("jp-kansai:chapter:3", IndustryFreightContractGrade.S, 19L, 1_680L),
                IndustryFreightCampaignRecord("fi-rovaniemi:chapter:1", IndustryFreightContractGrade.S, 14L, 600L),
                IndustryFreightCampaignRecord("fi-rovaniemi:chapter:2", IndustryFreightContractGrade.S, 16L, 900L),
            ),
            expected = "C16 fi-rovaniemi:chapter:3 st=completed gr=S out=1520/1350(1000) day=18/28(357) intact=true mass=true bon=467 cred=1518982+930000=2448982 stages=[s0:2000/1600/0/0/0,s1:1600/1520/0/0/120,s2:1520/1520/0/0/240] alerts=[] camp=15/15:60/60(1000) rank=4 next=none reg=[tw=3/3:12,hk=3/3:12,jp-kyushu=3/3:12,jp-kansai=3/3:12,fi-rovaniemi=3/3:12] unl=[tw:chapter:1=S,tw:chapter:2=S,tw:chapter:3=S,hk:chapter:1=S,hk:chapter:2=S,hk:chapter:3=S,jp-kyushu:chapter:1=S,jp-kyushu:chapter:2=S,jp-kyushu:chapter:3=S,jp-kansai:chapter:1=S,jp-kansai:chapter:2=S,jp-kansai:chapter:3=S,fi-rovaniemi:chapter:1=S,fi-rovaniemi:chapter:2=S,fi-rovaniemi:chapter:3=S]",
            digest = 0x6fb8577cfb0e9bfeuL,
        ),
    )
}
