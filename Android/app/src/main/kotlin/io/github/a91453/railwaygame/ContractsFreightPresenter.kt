package io.github.a91453.railwaygame

import java.math.BigInteger
import kotlin.math.roundToLong

/*
 * Decision 2490 (Android 1.0 P1 [G-06]): pure-Kotlin presentation layer for
 * World Rules (`WorldRuleModifiersSpec.kt`, iOS decision 2257), Government &
 * Multi-Region Contracts (`GovernmentContractsEngine.kt`, `EconomyDepthEngine.kt`,
 * `MultiRegionContractsEngine.kt`, `IndustryFreightChainEngine.kt`), and
 * Freight Express / Industry Supply Chains / Tonnage & Siding Advice
 * (`FreightEngine.kt`, `ExpressCargoEngine.kt`, `IndustryFreightChainEngine.kt`,
 * `FreightTonnageShuntingAdvisor.kt`, `RailFreightTonnageShuntingEngine.kt`).
 *
 * Strictly zero `android.*` / `androidx.*` imports, zero `!!` operators, and
 * 100% verbatim approved trilingual strings from iOS `Sources/GamePresentation/`
 * and `Sources/GamePresentation/Translations/Japanese_*.swift` (provenance lines
 * indexed in `docs/decisions/2490.md`).
 *
 * Read-only over existing engines; GameCore remains the single authority for
 * all world state.
 */

// region Trilingual verbatim label helper

/** Three-language text triple backed verbatim by approved iOS sources. */
internal data class TrilingualLabel(
    val english: String,
    val traditionalChinese: String,
    val japanese: String,
) {
    fun text(language: AdvisorLanguage): String = language.pick(english, traditionalChinese, japanese)
}

// endregion

// region Defensive pure-Kotlin formatting & numeric guards

/**
 * Overflow-safe, NaN-safe, zero-division-safe formatting and math utilities
 * shared across world rules, contracts, and freight presentation.
 *
 * Never uses `Double.toString()` for currency or tonnage so formatted output
 * never emits scientific notation (`1.2E7`), `NaN`, or `Infinity`.
 */
internal object ContractsFreightFormatting {
    /** Clamps any negative count to `0L`. */
    fun safeNonNegative(value: Long): Long = if (value < 0L) 0L else value

    /** Overflow-safe addition saturating to `Long.MIN_VALUE..Long.MAX_VALUE`. */
    fun saturatingAdd(a: Long, b: Long): Long {
        val sum = a + b
        return if (((a xor sum) and (b xor sum)) < 0L) {
            if (a < 0L) Long.MIN_VALUE else Long.MAX_VALUE
        } else {
            sum
        }
    }

    /** Overflow-safe non-negative multiplication saturating to `Long.MAX_VALUE`. */
    fun saturatingMultiplyNonNegative(a: Long, b: Long): Long {
        if (a <= 0L || b <= 0L) return 0L
        val max = BigInteger.valueOf(Long.MAX_VALUE)
        val product = BigInteger.valueOf(a).multiply(BigInteger.valueOf(b))
        return if (product > max) Long.MAX_VALUE else product.longValueExact()
    }

    /**
     * Exact integer progress permille in `0L..1_000L`.
     * Protects against `target <= 0`, `current <= 0`, `current > target`, and
     * `current * 1_000` overflow.
     */
    fun safeProgressPermille(current: Long, target: Long): Long {
        if (target <= 0L || current <= 0L) return 0L
        if (current >= target) return 1_000L
        return BigInteger.valueOf(current)
            .multiply(BigInteger.valueOf(1_000L))
            .divide(BigInteger.valueOf(target))
            .longValueExact()
            .coerceIn(0L, 1_000L)
    }

    /**
     * Strictly clamped progress fraction in `0f..1f`.
     * Guards against `target <= 0`, negative values, overflow, and `> 100%`.
     */
    fun safeProgressFraction(current: Long, target: Long): Float {
        if (target <= 0L || current <= 0L) return 0f
        if (current >= target) return 1f
        val ratio = (current.toDouble() / target.toDouble()).toFloat()
        return if (ratio.isFinite()) ratio.coerceIn(0f, 1f) else 0f
    }

    /** Converts a permille integer into a strictly clamped `0f..1f` fraction. */
    fun safeProgressFractionFromPermille(permille: Long): Float {
        val clamped = permille.coerceIn(0L, 1_000L)
        return (clamped.toFloat() / 1_000f).coerceIn(0f, 1f)
    }

    /** Sanitizes a raw floating-point progress ratio (`NaN` / `Infinity` -> `0f`, clamped `0f..1f`). */
    fun safeProgressFraction(raw: Double): Float {
        if (!raw.isFinite()) return 0f
        return raw.toFloat().coerceIn(0f, 1f)
    }

    /**
     * Overflow-safe remaining days count, strictly `>= 0L`.
     * When [inclusive] is true, counts `[referenceDay..deadlineDay]` (matching iOS
     * `max(0, deadline - max(today, accepted + 1) + 1)`).
     */
    fun safeRemainingDays(deadlineDay: Long, referenceDay: Long, inclusive: Boolean = true): Long {
        val diff = BigInteger.valueOf(deadlineDay)
            .subtract(BigInteger.valueOf(referenceDay))
            .let { if (inclusive) it.add(BigInteger.ONE) else it }
        if (diff.signum() <= 0) return 0L
        val maxLong = BigInteger.valueOf(Long.MAX_VALUE)
        return if (diff > maxLong) Long.MAX_VALUE else diff.longValueExact()
    }

    /** Days until the 1st of the next calendar month from [today], clamped `>= 0L` and overflow-safe. */
    fun safeDaysUntilNextMonth(today: Long): Long = try {
        val month = GameCalendar.monthIndex(ofDay = today)
        val nextFirst = GameCalendar.firstDayOfMonthIndex(Math.addExact(month, 1L))
        safeRemainingDays(deadlineDay = nextFirst, referenceDay = today, inclusive = false)
    } catch (_: ArithmeticException) {
        0L
    }

    /** Floor-divides [nowSeconds] into game days without truncating negative timestamps toward zero. */
    fun floorDay(nowSeconds: Long): Long = GameTime.floorDivide(nowSeconds, GameTime.SECONDS_PER_DAY)

    /**
     * Sanitizes a `Double` metric (tonnage, whole dollars) into a safe non-negative `Long`.
     * Rejects `NaN`, `±Infinity`, and negative numbers as `0L`, and clamps huge values
     * below `Long.MAX_VALUE` so no overflow or scientific notation can occur.
     */
    fun sanitizeNonNegativeDoubleToLong(value: Double?): Long {
        if (value == null || !value.isFinite() || value <= 0.0) return 0L
        val cap = 9_000_000_000_000_000.0
        return if (value >= cap) cap.toLong() else value.roundToLong().coerceAtLeast(0L)
    }

    /** Sanitizes a `Double` amount in whole dollars into cents (`Money`), rejecting `NaN`/`Infinity`. */
    fun sanitizeNonNegativeDollarsToCents(dollars: Double?): Long {
        val whole = sanitizeNonNegativeDoubleToLong(dollars)
        return saturatingMultiplyNonNegative(whole, 100L)
    }

    /** Formats whole cents as TWD via [AdvisorText] (never scientific notation, never `NaN`). */
    fun formatMoney(cents: Long, language: AdvisorLanguage, compact: Boolean = false): String =
        if (compact) AdvisorText.compactText(cents, language) else AdvisorText.moneyText(cents)

    fun formatMoney(money: Money, language: AdvisorLanguage, compact: Boolean = false): String =
        formatMoney(money.amount, language, compact)

    /** Formats whole metric tons with thousands grouping (clamping negatives to `0`). */
    fun formatTons(tons: Long, language: AdvisorLanguage): String {
        val grouped = AdvisorText.grouped(safeNonNegative(tons))
        return language.pick("$grouped t", "$grouped 噸", "$grouped t")
    }

    /** Formats a `Double` tonnage defensively (`NaN`/`Infinity`/negative -> `0 t` / `0 噸`). */
    fun formatTons(tons: Double?, language: AdvisorLanguage): String =
        formatTons(sanitizeNonNegativeDoubleToLong(tons), language)

    /** Formats a signed permille bonus cleanly as `"+25%"`, `"-15%"`, `"0%"`, `"12.5%"` without floats. */
    fun formatSignedPermillePercent(permille: Long): String {
        val sign = when {
            permille > 0L -> "+"
            permille < 0L -> "-"
            else -> ""
        }
        val mag = if (permille == Long.MIN_VALUE) Long.MAX_VALUE else kotlin.math.abs(permille)
        val body = if (mag % 10L == 0L) "${mag / 10L}%" else "${mag / 10L}.${mag % 10L}%"
        return "$sign$body"
    }
}

// endregion

// region Pillar 1: World Rules (1:1 iOS WorldRules.swift & WorldRulesSection.swift)

/** The money-rule presets offered as one choice (iOS `WorldRulePreset`, decision 2257). */
internal enum class WorldRulePreset {
    STANDARD,
    SANDBOX,
    FORGIVING_BUILDER,
    CUSTOM,
    ;

    /** Concrete modifiers for fixed presets; `null` for [CUSTOM]. */
    val modifiers: WorldRuleModifiers?
        get() = when (this) {
            STANDARD -> WorldRuleModifiers.STANDARD
            SANDBOX -> WorldRuleModifiers.SANDBOX
            FORGIVING_BUILDER -> WorldRuleModifiers.FORGIVING_BUILDER
            CUSTOM -> null
        }

    /** Verbatim iOS `WorldRulePreset.title(in:)` (`WorldRules.swift:34-39`). */
    fun title(language: AdvisorLanguage): String = when (this) {
        STANDARD -> language.pick("Standard", "標準", "標準")
        SANDBOX -> language.pick("Sandbox, no costs", "沙盒（無成本）", "サンドボックス（費用なし）")
        FORGIVING_BUILDER -> language.pick("Forgiving building", "友善建造", "やさしい建設")
        CUSTOM -> language.pick("Custom", "自訂", "カスタム")
    }

    /** Verbatim iOS `WorldRulePreset.explanation(in:)` (`WorldRules.swift:43-58`). */
    fun explanation(language: AdvisorLanguage): String = when (this) {
        STANDARD -> language.pick(
            "Building, running and upkeep cost what they usually do.",
            "建造、營運與維護照一般價錢。",
            "建設・運行・維持に通常の費用がかかります。",
        )
        SANDBOX -> language.pick(
            "Building, buying, running and upkeep cost nothing, and fares still come in. Loans are still paid back.",
            "建造、購買、營運與維護都不用錢，票收照樣進帳。借款仍要還。",
            "建設・購入・運行・維持がすべて無料になり、運賃収入は入ります。借入金は返済が必要です。",
        )
        FORGIVING_BUILDER -> {
            val window = WorldRuleSteps.windowText(
                WorldRuleModifiers.FORGIVING_BUILDER.misbuildRefundWindowSeconds,
                language,
            )
            val pct = WorldRuleModifiers.FORGIVING_BUILDER.misbuildRefundPermille / 10L
            language.pick(
                "The usual prices. Take down track, a station or a company building within $window of game time and $pct% of its price comes back. The time stands still while the game is paused.",
                "照一般價錢。軌道、車站與公司建物蓋好後，遊戲時間 ${window}內拆除，退還 $pct% 費用。暫停時不計時。",
                "費用は通常どおりです。線路・駅・会社の建物を、建ててからゲーム内時間で${window}以内に撤去すると、費用の${pct}%が戻ります。一時停止中は時間が進みません。",
            )
        }
        CUSTOM -> language.pick(
            "Set the prices, the income and the refund yourself.",
            "自己決定價錢、收入與退費。",
            "費用・収入・返金を自分で決めます。",
        )
    }

    companion object {
        /**
         * Matches iOS `WorldRulePreset.init(of:)` (`WorldRules.swift:12-22`):
         * `noVehicleRetirement` is ignored because nothing in the game retires trains yet.
         */
        fun of(modifiers: WorldRuleModifiers): WorldRulePreset {
            val target = compared(modifiers)
            return entries.firstOrNull { preset ->
                preset.modifiers?.let(::compared) == target
            } ?: CUSTOM
        }

        private fun compared(modifiers: WorldRuleModifiers): WorldRuleModifiers =
            modifiers.copy(noVehicleRetirement = false)
    }
}

/** Custom rule steps and formatting (iOS `WorldRuleSteps`, `WorldRules.swift:62-94`). */
internal object WorldRuleSteps {
    val REVENUE: List<Long> = listOf(250L, 500L, 750L, 1_000L, 1_250L, 1_500L, 2_000L, 3_000L)
    val COSTS: List<Long> = listOf(0L, 250L, 500L, 750L, 1_000L, 1_250L, 1_500L, 2_000L, 3_000L)
    val WINDOWS: List<Long> = listOf(60L, 3_600L, 86_400L)

    fun offering(steps: List<Long>, current: Long): List<Long> =
        if (current in steps) steps else (steps + current).sorted()

    /**
     * `"150%"`, `"33.3%"`, or `"Free"` / `"免費"` / `"無料"` for a zero cost.
     * Note: Japanese uses `"無料"` (`Japanese_D_K.swift:1471`), avoiding the homograph
     * collision with `"空き"` (`Japanese_D_K.swift:577`).
     */
    fun shareText(permille: Long, isCost: Boolean, language: AdvisorLanguage): String {
        val safe = ContractsFreightFormatting.safeNonNegative(permille)
        if (safe == 0L && isCost) {
            return language.pick("Free", "免費", "無料")
        }
        return if (safe % 10L == 0L) "${safe / 10L}%" else "${safe / 10L}.${safe % 10L}%"
    }

    /** `"60 seconds"`, `"1 hour"`, `"1 day"` (clamping negative inputs to `0`). */
    fun windowText(seconds: Long, language: AdvisorLanguage): String {
        val safe = ContractsFreightFormatting.safeNonNegative(seconds)
        return when {
            safe == 86_400L -> language.pick("1 day", "1 天", "1日")
            safe >= 3_600L && safe % 3_600L == 0L -> {
                val hours = safe / 3_600L
                language.pick(
                    "$hours hour${if (hours == 1L) "" else "s"}",
                    "$hours 小時",
                    "${hours}時間",
                )
            }
            else -> language.pick("$safe seconds", "$safe 秒", "${safe}秒")
        }
    }
}

/** Matches iOS `WorldRuleModifiers.easesTheGame` (`WorldRules.swift:100-103`). */
internal fun WorldRuleModifiers.easesTheGame(): Boolean =
    noCosts ||
        revenueMultiplierPermille > 1_000L ||
        constructionCostMultiplierPermille < 1_000L ||
        maintenanceCostMultiplierPermille < 1_000L

/** Matches iOS `WorldRuleModifiers.refundsMisbuilds` (`WorldRules.swift:108-115`). */
internal fun WorldRuleModifiers.refundsMisbuilds(): Boolean =
    misbuildRefundWindowSeconds > 0L && misbuildRefundPermille > 0L

internal enum class WorldRuleModifierKind {
    NO_COSTS,
    REVENUE,
    CONSTRUCTION_COST,
    MAINTENANCE_COST,
    MISBUILD_REFUND,
}

/** One rule modifier row shown inside [WorldRulesCardModel]. */
internal data class WorldRuleModifierItem(
    val kind: WorldRuleModifierKind,
    val label: String,
    val valueText: String,
    val isModifiedFromStandard: Boolean,
    val easesRule: Boolean,
)

/** View-model card summarizing active [WorldRuleModifiers] and Deeper Economy state. */
internal data class WorldRulesCardModel(
    val sectionTitle: String,
    val preset: WorldRulePreset,
    val presetTitle: String,
    val presetExplanation: String,
    val isStandard: Boolean,
    val easesTheGame: Boolean,
    val rulesAreFixed: Boolean,
    val uncountedWarning: String?,
    val fixedNotice: String?,
    val economyDepthTitle: String,
    val economyDepthEnabled: Boolean,
    val economyDepthStatusText: String,
    val economyDepthDescription: String,
    val modifiers: List<WorldRuleModifierItem>,
    val accessibilityText: String,
)

// endregion

// region Pillar 2: Government & Multi-Region Contracts

/** Origin domain of a contract card so single-region and cross-region items stay distinct. */
internal enum class ContractScope {
    GOVERNMENT,
    MULTI_REGION,
}

/** Unified presentation lifecycle across government and cross-region contracts. */
internal enum class ContractStatus {
    OFFER,
    ACTIVE,
    CLAIMABLE,
    COMPLETED,
    EXPIRED,
}

/** Semantic icon selector for Compose rendering without tying presenter to UI icons. */
internal enum class ContractIconKind {
    RURAL_BRANCH,
    AIRPORT_LINK,
    LOW_EMISSION,
    REGIONAL_FREIGHT,
    BORDER_PORTAL,
}

/** Input wrapper connecting [IndustryFreightChainEngine] regional chapters into the contracts board. */
internal data class RegionalFreightContractEntry(
    val input: IndustryFreightContractInput,
    val isRewardClaimed: Boolean = false,
    /** Penalty in cents if overdue/failed (0 for standard no-fine contracts). */
    val penaltyCents: Long = 0L,
    /** Optional linked single-region government contract ID for cross-domain deduplication. */
    val linkedGovernmentContractId: Long? = null,
)

/** Input wrapper connecting [MultiRegionContractsEngine] border portals & snapshots into the contracts board. */
internal data class BorderPortalContractEntry(
    val id: String,
    val portal: MultiRegionContractsEngine.BorderPortalSpec,
    val snapshot: MultiRegionContractsEngine.RegionStatisticalSnapshot?,
    val targetDailyPassengers: Long,
    val reward: Money,
    val penalty: Money = Money.ZERO,
    val deadlineDay: Long,
    val isClaimed: Boolean = false,
    /** Optional linked single-region government contract ID for cross-domain deduplication. */
    val linkedGovernmentContractId: Long? = null,
)

/** Immutable card view-model for one single-region or cross-region contract. */
internal data class ContractCardModel(
    val stableKey: String,
    val contractId: String,
    val governmentContractId: Long?,
    val scope: ContractScope,
    val iconKind: ContractIconKind,
    val status: ContractStatus,
    val statusLabel: String,
    val title: String,
    val detail: String,
    val rewardCents: Long,
    val rewardText: String,
    val penaltyCents: Long,
    val penaltyText: String?,
    val progressPermille: Long,
    val progressFraction: Float,
    val progressText: String?,
    val earnedCents: Long,
    val earnedText: String?,
    val warningText: String?,
    val daysLeft: Long,
    val daysLeftText: String?,
    val endedDay: Long?,
    val resultText: String?,
    val canAccept: Boolean,
    val canDeclineOrAbandon: Boolean,
    val acceptActionLabel: String?,
    val declineActionLabel: String?,
    val acceptAccessibilityLabel: String?,
    val declineAccessibilityLabel: String?,
    val accessibilityText: String,
)

/** Complete contracts board view-model (single-region government + cross-region contracts). */
internal data class ContractsBoardModel(
    val sectionTitle: String,
    val isDeeperEconomyEnabled: Boolean,
    val hasRoom: Boolean,
    val activeCount: Int,
    val capacity: Int,
    val handText: String,
    val totalsText: String,
    val punctualityText: String?,
    val emptyOffersText: String,
    val capacityFullText: String,
    val helpText: String,
    val offersGroupTitle: String,
    val activeGroupTitle: String,
    val resultsGroupTitle: String,
    /** Unified, deduplicated, deterministically sorted contract cards across all scopes. */
    val cards: List<ContractCardModel>,
    val offers: List<ContractCardModel>,
    val active: List<ContractCardModel>,
    val claimable: List<ContractCardModel>,
    val results: List<ContractCardModel>,
) {
    val isEmpty: Boolean get() = cards.isEmpty()
}

// endregion

// region Pillar 3: Freight Express, Industry Chains & Tonnage/Siding Advice

/** Stage observations paired with a recipe ID from [IndustryFreightChainSpec]. */
internal data class IndustryFreightChainInput(
    val recipeId: String,
    val observations: List<IndustryFreightStageObservation>,
)

/** Consist input evaluated via [FreightTonnageShuntingAdvisor.estimate]. */
internal data class FreightConsistAdvisorInput(
    val id: String,
    val lineName: String,
    val region: AdvisorRailRegion,
    val leadType: FreightLeadTrainType? = null,
    val cars: Long,
    val cargoTons: Long,
    val track: FreightTonnageTrack? = null,
)

/** One freight yard row inside [FreightExpressCardModel]. */
internal data class FreightExpressYardRowModel(
    val stationId: Long,
    val stationName: String,
    val productKind: ExpressCargoKind,
    val productLabel: String,
    val isExpress: Boolean,
    val expressBadgeLabel: String?,
    val waitingTons: Long,
    val stockLimitTons: Long,
    val occupancyFraction: Float,
    val waitingText: String,
    val dailySupplyTons: Long,
    val dailySupplyText: String,
    val storageRentCents: Long,
    val storageRentText: String?,
)

/** One active freight line row inside [FreightExpressCardModel]. */
internal data class FreightExpressLineRowModel(
    val lineId: Long,
    val lineName: String,
    val trainCount: Int,
    val carryingTons: Long,
    val capacityTons: Long,
    val loadFraction: Float,
    val carriesExpress: Boolean,
    val carryingText: String,
)

/** One evaluated multi-stage industry supply chain row (via [IndustryFreightChainEngine]). */
internal data class IndustryChainRowModel(
    val recipeId: String,
    val title: String,
    val stageCount: Int,
    val isChainUnbroken: Boolean,
    val finalOutputTons: Long,
    val totalDeliveredTons: Long,
    val totalSpilledTons: Long,
    val totalUnshippedTons: Long,
    val formattedOutputTons: String,
    val formattedDeliveredTons: String,
    val effectiveBonusPermille: Long,
    val bonusText: String,
    val totalCreditsCents: Long,
    val formattedCredits: String,
    val criticalAlertCount: Int,
    val warningAlertCount: Int,
)

/** One tonnage & siding shunting assessment row (via [FreightTonnageShuntingAdvisor]). */
internal data class FreightConsistAdviceModel(
    val id: String,
    val lineName: String,
    val isAvailable: Boolean,
    val title: String,
    val tractionText: String,
    val tonnageText: String?,
    val summaryText: String?,
    val shuntingText: String?,
    val sidingDetailsText: String?,
    val noteText: String?,
    val needsAction: Boolean,
    val sidingWarning: Boolean,
)

/** View-model card summarizing freight express yards, lines, industry chains, tonnage advice and revenue. */
internal data class FreightExpressCardModel(
    val sectionTitle: String,
    val expressSectionLabel: String,
    val expressHelpText: String,
    val hasFreight: Boolean,
    val isEmpty: Boolean,
    val emptyStateText: String?,
    val totalsSummaryText: String?,
    val activeExpressYardCount: Int,
    val totalYardCount: Int,
    val expressTrainsOnBoardCount: Int,
    val dailyTotalSupplyTons: Long,
    val formattedDailyTotalSupplyTons: String,
    val expressOnBoardTons: Long,
    val formattedExpressOnBoardTons: String,
    val freightRevenueLabel: String,
    val freightRevenueCents: Long,
    val formattedFreightRevenue: String,
    val exportRevenueLabel: String,
    val exportRevenueCents: Long,
    val formattedExportRevenue: String?,
    val storageRentLabel: String,
    val storageRentCents: Long,
    val formattedStorageRent: String?,
    val yards: List<FreightExpressYardRowModel>,
    val lines: List<FreightExpressLineRowModel>,
    val industryChains: List<IndustryChainRowModel>,
    val campaignRankTitle: String?,
    val campaignCompletedChapters: Int,
    val campaignTotalChapters: Int,
    val campaignProgressFraction: Float,
    val consistAdvices: List<FreightConsistAdviceModel>,
    val accessibilityText: String,
)

// endregion

// region Aggregate Snapshot & Input

/** Aggregate read-only input passed to [ContractsFreightPresenter.present]. */
internal data class ContractsFreightInput(
    val ruleModifiers: WorldRuleModifiers = WorldRuleModifiers.STANDARD,
    val rulesAreFixed: Boolean = false,
    val isManagedMode: Boolean = true,
    val economyDepth: EconomyDepth? = null,
    val nowSeconds: Long = 0L,
    val lineNames: Map<Long, String> = emptyMap(),
    val airportNames: Map<Long, TrilingualLabel> = emptyMap(),
    val contractLines: List<GovernmentContractsLine> = emptyList(),
    val regionalFreightContracts: List<RegionalFreightContractEntry> = emptyList(),
    val borderPortalContracts: List<BorderPortalContractEntry> = emptyList(),
    val freightWorld: FreightEngine.World? = null,
    val stationNames: Map<Long, String> = emptyMap(),
    val freightLineNames: Map<Long, String> = emptyMap(),
    val dailyFreightRevenueCents: Long? = null,
    val dailyExportRevenueCents: Long? = null,
    /** Optional floating-point telemetry guarded against `NaN`, `Infinity`, and negative numbers. */
    val telemetryDailyTons: Double? = null,
    val telemetryDailyRevenueDollars: Double? = null,
    val industryChains: List<IndustryFreightChainInput> = emptyList(),
    val industryCampaignRecords: List<IndustryFreightCampaignRecord> = emptyList(),
    val industryActiveRegions: Set<IndustryFreightRegion> = IndustryFreightRegion.entries.toSet(),
    val consistAdvisors: List<FreightConsistAdvisorInput> = emptyList(),
    /**
     * The tons a day GameCore says each station's yard is made. A yard not in it
     * is worked out from [freightWorld]'s land, which a bridge snapshot has none of.
     */
    val yardSupplyTons: Map<Long, Long> = emptyMap(),
)

/** Top-level immutable view-model snapshot consumed by `ContractsFreightSection.kt`. */
internal data class ContractsFreightSnapshot(
    val language: AdvisorLanguage,
    val worldRules: WorldRulesCardModel,
    val contracts: ContractsBoardModel,
    val freight: FreightExpressCardModel,
)

// endregion

// region Presenter implementation

/**
 * Pure-Kotlin presenter building [ContractsFreightSnapshot] from Android's
 * existing engines with 1:1 iOS decision 2257 parity.
 */
internal object ContractsFreightPresenter {
    /** Matches iOS `GovernmentContractsBoard.shownResults` (`GovernmentContractsText.swift:49`). */
    const val SHOWN_RESULTS: Int = 5

    /** Builds the complete snapshot for World Rules, Contracts, and Freight Express. */
    fun present(
        input: ContractsFreightInput,
        language: AdvisorLanguage,
    ): ContractsFreightSnapshot = ContractsFreightSnapshot(
        language = language,
        worldRules = buildWorldRules(
            modifiers = input.ruleModifiers,
            economyDepthEnabled = input.economyDepth != null,
            isManagedMode = input.isManagedMode,
            rulesAreFixed = input.rulesAreFixed,
            language = language,
        ),
        contracts = buildContractsBoard(
            economyDepth = input.economyDepth,
            nowSeconds = input.nowSeconds,
            lineNames = input.lineNames,
            airportNames = input.airportNames,
            contractLines = input.contractLines,
            regionalFreightContracts = input.regionalFreightContracts,
            borderPortalContracts = input.borderPortalContracts,
            language = language,
        ),
        freight = buildFreightExpress(
            freightWorld = input.freightWorld,
            stationNames = input.stationNames,
            freightLineNames = input.freightLineNames,
            dailyFreightRevenueCents = input.dailyFreightRevenueCents,
            dailyExportRevenueCents = input.dailyExportRevenueCents,
            telemetryDailyTons = input.telemetryDailyTons,
            telemetryDailyRevenueDollars = input.telemetryDailyRevenueDollars,
            industryChains = input.industryChains,
            industryCampaignRecords = input.industryCampaignRecords,
            industryActiveRegions = input.industryActiveRegions,
            consistAdvisors = input.consistAdvisors,
            yardSupplyTons = input.yardSupplyTons,
            language = language,
        ),
    )

    // region 1. World Rules

    fun buildWorldRules(
        modifiers: WorldRuleModifiers,
        economyDepthEnabled: Boolean,
        isManagedMode: Boolean,
        rulesAreFixed: Boolean,
        language: AdvisorLanguage,
    ): WorldRulesCardModel {
        val sectionTitle = language.pick("Money rules", "收支規則", "収支ルール")
        val preset = WorldRulePreset.of(modifiers)
        val presetTitle = preset.title(language)
        val presetExplanation = preset.explanation(language)
        val isStandard = preset == WorldRulePreset.STANDARD
        val eases = modifiers.easesTheGame()

        val uncountedWarning = if (eases) {
            language.pick(
                "While money rules are easier than standard, the game does not count for achievements or the company rank.",
                "收支規則比標準輕鬆時，不計成就與公司評等。",
                "収支ルールが標準より易しい間は、実績と会社ランクの対象になりません。",
            )
        } else {
            null
        }

        val fixedNotice = if (rulesAreFixed) {
            language.pick(
                "The rules of challenges and lessons are fixed.",
                "挑戰與教學的規則固定，不能更改。",
                "チャレンジとレッスンのルールは固定です。",
            )
        } else {
            null
        }

        val onLabel = language.pick("On", "開啟", "オン")
        val offLabel = language.pick("Off", "關閉", "オフ")
        val depthTitle = language.pick("Deeper economy", "深度經營", "本格経営")
        val depthStatus = if (economyDepthEnabled) onLabel else offLabel
        val depthDescription = if (!isManagedMode && !economyDepthEnabled) {
            language.pick(
                "Deeper economy needs management mode.",
                "深度經營只在經營模式有效。",
                "本格経営は経営モードでのみ使えます。",
            )
        } else {
            language.pick(
                "Uphill trips earn more, freight yards can send express cargo, and the government offers a contract with a subsidy on the 1st of most months. With realistic rules, lines that run on time earn a daily bonus. Nothing is ever fined.",
                "上坡的車資與運費較高，貨運場可以改送快遞，政府常在每月 1 日提出有補助的合約。寫實規則下，準點的路線每天有獎金。沒有任何罰款。",
                "上り坂の運賃と貨物運賃が高くなり、貨物ヤードから宅配貨物を送れます。多くの月の1日に、政府が補助金つきの契約を募集します。リアルルールでは、定時に走る路線に毎日ボーナスが出ます。罰金は一切ありません。",
            )
        }

        val items = mutableListOf<WorldRuleModifierItem>()
        if (modifiers.noCosts) {
            items += WorldRuleModifierItem(
                kind = WorldRuleModifierKind.NO_COSTS,
                label = language.pick("Everything is free", "全部免費", "すべて無料"),
                valueText = onLabel,
                isModifiedFromStandard = true,
                easesRule = true,
            )
        }
        // Japanese uses "収入" (`Japanese_D_K.swift:1483`) instead of "損益計算書" (`:1090`).
        items += WorldRuleModifierItem(
            kind = WorldRuleModifierKind.REVENUE,
            label = language.pick("Income", "收入", "収入"),
            valueText = WorldRuleSteps.shareText(modifiers.revenueMultiplierPermille, isCost = false, language = language),
            isModifiedFromStandard = modifiers.revenueMultiplierPermille != 1_000L,
            easesRule = modifiers.revenueMultiplierPermille > 1_000L,
        )
        val effectiveConstruction = if (modifiers.noCosts) 0L else modifiers.constructionCostMultiplierPermille
        items += WorldRuleModifierItem(
            kind = WorldRuleModifierKind.CONSTRUCTION_COST,
            label = language.pick("Building and buying", "建造與購買", "建設と購入"),
            valueText = WorldRuleSteps.shareText(effectiveConstruction, isCost = true, language = language),
            isModifiedFromStandard = modifiers.noCosts || modifiers.constructionCostMultiplierPermille != 1_000L,
            easesRule = modifiers.noCosts || modifiers.constructionCostMultiplierPermille < 1_000L,
        )
        val effectiveMaintenance = if (modifiers.noCosts) 0L else modifiers.maintenanceCostMultiplierPermille
        items += WorldRuleModifierItem(
            kind = WorldRuleModifierKind.MAINTENANCE_COST,
            label = language.pick("Running and upkeep", "營運與維護", "運行と維持"),
            valueText = WorldRuleSteps.shareText(effectiveMaintenance, isCost = true, language = language),
            isModifiedFromStandard = modifiers.noCosts || modifiers.maintenanceCostMultiplierPermille != 1_000L,
            easesRule = modifiers.noCosts || modifiers.maintenanceCostMultiplierPermille < 1_000L,
        )
        val hasRefund = !modifiers.noCosts && modifiers.refundsMisbuilds()
        val refundValue = if (hasRefund) {
            val pct = WorldRuleSteps.shareText(modifiers.misbuildRefundPermille, isCost = false, language = language)
            val window = WorldRuleSteps.windowText(modifiers.misbuildRefundWindowSeconds, language)
            "$pct · $window"
        } else {
            offLabel
        }
        items += WorldRuleModifierItem(
            kind = WorldRuleModifierKind.MISBUILD_REFUND,
            label = language.pick("Refund for building by mistake", "誤建退費", "建て間違いの返金"),
            valueText = refundValue,
            isModifiedFromStandard = hasRefund,
            easesRule = false,
        )

        val read = listOfNotNull(
            titleJoin(sectionTitle, presetTitle, language),
            presetExplanation,
            fixedNotice,
            uncountedWarning,
            titleJoin(depthTitle, depthStatus, language),
        ).joinToString("\n")

        return WorldRulesCardModel(
            sectionTitle = sectionTitle,
            preset = preset,
            presetTitle = presetTitle,
            presetExplanation = presetExplanation,
            isStandard = isStandard,
            easesTheGame = eases,
            rulesAreFixed = rulesAreFixed,
            uncountedWarning = uncountedWarning,
            fixedNotice = fixedNotice,
            economyDepthTitle = depthTitle,
            economyDepthEnabled = economyDepthEnabled,
            economyDepthStatusText = depthStatus,
            economyDepthDescription = depthDescription,
            modifiers = items,
            accessibilityText = read,
        )
    }

    // endregion

    // region 2. Government & Multi-Region Contracts

    /** Why no contract can be taken on: shown on the offer, and said of a press (decision 2527). */
    fun contractsFullText(capacity: Int, language: AdvisorLanguage): String = language.pick(
        "You have $capacity contracts in hand. Finish or give up one to take on another.",
        "手上已有 $capacity 件合約，先完成或放棄一件才能再承接。",
        "すでに${capacity}件を契約中です。どれかを達成するか、やめると引き受けられます。",
    )

    /**
     * Builds the unified contracts board, deduplicating single-region offers/active/results
     * and cross-region contracts, clamping every progress value to `0f..1f` and every day
     * count to `>= 0L`, and sorting deterministically.
     */
    fun buildContractsBoard(
        economyDepth: EconomyDepth?,
        nowSeconds: Long,
        lineNames: Map<Long, String> = emptyMap(),
        airportNames: Map<Long, TrilingualLabel> = emptyMap(),
        contractLines: List<GovernmentContractsLine> = emptyList(),
        regionalFreightContracts: List<RegionalFreightContractEntry> = emptyList(),
        borderPortalContracts: List<BorderPortalContractEntry> = emptyList(),
        language: AdvisorLanguage,
    ): ContractsBoardModel {
        val today = ContractsFreightFormatting.floorDay(nowSeconds)
        val capacity = GovernmentContracts.CAPACITY
        val linesById = contractLines.associateBy { it.id }

        // Deduplicate single-region government contracts across active, offer, and results.
        val govActiveById = LinkedHashMap<Long, GovernmentContract>()
        if (economyDepth != null) {
            for (contract in economyDepth.active) {
                val existing = govActiveById[contract.id]
                if (existing == null || contract.progress >= existing.progress) {
                    govActiveById[contract.id] = contract
                }
            }
        }
        val activeGovIds = govActiveById.keys.toSet()

        val govOffer: GovernmentContract? = economyDepth?.offer?.takeIf { it.id !in activeGovIds }
        val govHasRoom = govActiveById.size < capacity
        val regionMultiplier = (economyDepth?.regionMultiplier ?: 1L).coerceIn(EconomyDepthRules.REGION_MULTIPLIERS)

        val govActiveCards = govActiveById.values.map { contract ->
            buildGovernmentContractCard(
                contract = contract,
                isActiveEntry = true,
                today = today,
                hasRoom = govHasRoom,
                regionMultiplier = regionMultiplier,
                lineNames = lineNames,
                airportNames = airportNames,
                linesById = linesById,
                language = language,
            )
        }
        val govOfferCards = listOfNotNull(govOffer).map { contract ->
            buildGovernmentContractCard(
                contract = contract,
                isActiveEntry = false,
                today = today,
                hasRoom = govHasRoom,
                regionMultiplier = regionMultiplier,
                lineNames = lineNames,
                airportNames = airportNames,
                linesById = linesById,
                language = language,
            )
        }

        // Latest results first, deduplicated by contract ID, excluding currently active IDs, capped at SHOWN_RESULTS.
        val seenResultIds = HashSet<Long>()
        val govResultCards = mutableListOf<ContractCardModel>()
        if (economyDepth != null) {
            for (result in economyDepth.results.asReversed()) {
                val id = result.contract.id
                if (id in activeGovIds || !seenResultIds.add(id)) continue
                govResultCards += buildGovernmentResultCard(
                    result = result,
                    lineNames = lineNames,
                    airportNames = airportNames,
                    language = language,
                )
                if (govResultCards.size >= SHOWN_RESULTS) break
            }
        }

        val knownGovIds = activeGovIds + listOfNotNull(govOffer?.id) + seenResultIds

        // Build and deduplicate cross-region contracts (IndustryFreightChainEngine + MultiRegionContractsEngine).
        val multiRegionByKey = LinkedHashMap<String, ContractCardModel>()
        fun putMultiRegion(card: ContractCardModel) {
            val existing = multiRegionByKey[card.stableKey]
            if (existing == null || shouldReplaceDuplicate(existing, card)) {
                multiRegionByKey[card.stableKey] = card
            }
        }

        for (entry in regionalFreightContracts) {
            val linked = entry.linkedGovernmentContractId
            if (linked != null && linked in knownGovIds) continue
            val evaluated = IndustryFreightChainEngine.evaluateContract(entry.input) ?: continue
            val chapter = IndustryFreightChainSpec.chapter(evaluated.chapterID) ?: continue
            val recipe = IndustryFreightChainSpec.recipe(evaluated.recipeID) ?: continue
            putMultiRegion(
                buildRegionalFreightContractCard(
                    evaluated = evaluated,
                    chapter = chapter,
                    recipe = recipe,
                    isRewardClaimed = entry.isRewardClaimed,
                    penaltyCents = entry.penaltyCents,
                    language = language,
                ),
            )
        }

        for (entry in borderPortalContracts) {
            val linked = entry.linkedGovernmentContractId
            if (linked != null && linked in knownGovIds) continue
            if (entry.id.isBlank()) continue
            putMultiRegion(
                buildBorderPortalContractCard(
                    entry = entry,
                    today = today,
                    language = language,
                ),
            )
        }

        val allCards = (govActiveCards + govOfferCards + govResultCards + multiRegionByKey.values)
            .sortedWith(CONTRACT_CARD_ORDER)

        val offersList = allCards.filter { it.status == ContractStatus.OFFER }
        val claimableList = allCards.filter { it.status == ContractStatus.CLAIMABLE }
        val activeList = allCards.filter { it.status == ContractStatus.ACTIVE }
        val resultsList = allCards.filter { it.status == ContractStatus.COMPLETED || it.status == ContractStatus.EXPIRED }

        val paidMoney = economyDepth?.paid ?: Money.ZERO
        val owedMoney = economyDepth?.owed ?: Money.ZERO
        val punctualityPaid = economyDepth?.punctualityPaid ?: Money.ZERO
        val paidText = ContractsFreightFormatting.formatMoney(paidMoney, language)
        val owedText = ContractsFreightFormatting.formatMoney(owedMoney, language)
        val totalsText = if (owedMoney > Money.ZERO) {
            language.pick(
                "Subsidies so far $paidText (due on the 1st: $owedText)",
                "累計補助 $paidText（下月 1 日入帳 $owedText）",
                "補助金累計 $paidText（1日入金：$owedText）",
            )
        } else {
            language.pick(
                "Subsidies so far $paidText",
                "累計補助 $paidText",
                "補助金累計 $paidText",
            )
        }

        val punctualityText = if (punctualityPaid > Money.ZERO) {
            val bonusText = ContractsFreightFormatting.formatMoney(punctualityPaid, language)
            language.pick(
                "Punctuality bonuses so far $bonusText",
                "累計準點獎金 $bonusText",
                "定時運行ボーナスの累計 $bonusText",
            )
        } else {
            null
        }

        val handCount = govActiveById.size
        val handText = language.pick(
            "In hand $handCount of $capacity",
            "進行中 $handCount / $capacity 件",
            "契約中 $handCount／${capacity}件",
        )

        return ContractsBoardModel(
            sectionTitle = language.pick("Government contracts", "政府合約", "政府との契約"),
            isDeeperEconomyEnabled = economyDepth != null,
            hasRoom = govHasRoom,
            activeCount = handCount,
            capacity = capacity,
            handText = handText,
            totalsText = totalsText,
            punctualityText = punctualityText,
            emptyOffersText = language.pick(
                "No contract on offer now. One may come on the 1st of next month.",
                "目前沒有可承接的合約，下個月 1 日可能會有新的。",
                "いま募集中の契約はありません。来月1日に新しい契約が出ることがあります。",
            ),
            capacityFullText = contractsFullText(capacity, language),
            helpText = language.pick(
                "A contract starts the day after you take it on. What it earns is paid on the 1st of the next month, and missing one costs nothing.",
                "合約從承接的隔天開始計算，賺到的補助在下個月 1 日入帳；沒達成也不罰錢。",
                "契約は引き受けた翌日から始まります。補助金は翌月1日に入金されます。達成できなくても罰金はありません。",
            ),
            offersGroupTitle = language.pick("On offer", "待承接", "募集中"),
            activeGroupTitle = language.pick("In hand", "進行中", "契約中"),
            resultsGroupTitle = language.pick("Ended", "已結束", "終了"),
            cards = allCards,
            offers = offersList,
            active = activeList,
            claimable = claimableList,
            results = resultsList,
        )
    }

    /**
     * Estimates a rural branch contract's total subsidy from the last week of
     * daily records on its line, matching iOS `GameWorld.estimatedRuralSubsidy`
     * (`GovernmentContractsText.swift:247-259`) with overflow protection.
     */
    fun estimatedRuralSubsidy(
        contract: GovernmentContract,
        line: GovernmentContractsLine?,
        today: Long,
        regionMultiplier: Long,
    ): Money? {
        if (contract.kind != GovernmentContractKind.RURAL_BRANCH || line == null) return null
        val safeMultiplier = regionMultiplier.coerceIn(EconomyDepthRules.REGION_MULTIPLIERS)
        val minDay = ContractsFreightFormatting.saturatingAdd(today, -GovernmentContracts.RURAL_LOSS_DAYS)
        val week = line.days.filter { it.day < today && it.day >= minDay }
        if (week.isEmpty()) return null
        val profitSum = week.fold(BigInteger.ZERO) { acc, day -> acc.add(BigInteger.valueOf(day.profit.amount)) }
        if (profitSum.signum() >= 0) return null
        val averageLossCents = profitSum.negate().divide(BigInteger.valueOf(week.size.toLong()))
        val maxLong = BigInteger.valueOf(Long.MAX_VALUE)
        val avgLoss = Money(if (averageLossCents > maxLong) Long.MAX_VALUE else averageLossCents.longValueExact())
        val daily = try {
            GovernmentContracts.ruralSubsidy(loss = avgLoss, earned = Money.ZERO, regionMultiplier = safeMultiplier)
        } catch (_: ArithmeticException) {
            GovernmentContracts.times(GovernmentContracts.RURAL_DAILY_LIMIT, safeMultiplier)
        }
        if (daily <= Money.ZERO) return null
        val total = ContractsFreightFormatting.saturatingMultiplyNonNegative(
            daily.amount,
            GovernmentContracts.days(GovernmentContractKind.RURAL_BRANCH),
        )
        return minOf(contract.reward, Money(total))
    }

    private fun buildGovernmentContractCard(
        contract: GovernmentContract,
        isActiveEntry: Boolean,
        today: Long,
        hasRoom: Boolean,
        regionMultiplier: Long,
        lineNames: Map<Long, String>,
        airportNames: Map<Long, TrilingualLabel>,
        linesById: Map<Long, GovernmentContractsLine>,
        language: AdvisorLanguage,
    ): ContractCardModel {
        val active = isActiveEntry && contract.acceptedAt != null
        val acceptedDay = contract.acceptedDay
        val deadline = if (acceptedDay != null) {
            ContractsFreightFormatting.saturatingAdd(acceptedDay, GovernmentContracts.days(contract.kind))
        } else {
            null
        }
        val daysLeft = if (active && acceptedDay != null && deadline != null) {
            val startDay = maxOf(today, ContractsFreightFormatting.saturatingAdd(acceptedDay, 1L))
            ContractsFreightFormatting.safeRemainingDays(deadlineDay = deadline, referenceDay = startDay, inclusive = true)
        } else {
            ContractsFreightFormatting.safeDaysUntilNextMonth(today)
        }

        val daysInARow = GovernmentContracts.daysInARow(contract.kind)
        val goalDays = GovernmentContracts.days(contract.kind)
        val needed = daysInARow ?: goalDays
        val done = if (contract.kind == GovernmentContractKind.RURAL_BRANCH) {
            ContractsFreightFormatting.safeNonNegative(goalDays - daysLeft)
        } else {
            ContractsFreightFormatting.safeNonNegative(contract.progress)
        }

        val progressPermille = if (active) {
            ContractsFreightFormatting.safeProgressPermille(done, needed)
        } else {
            0L
        }
        val progressFraction = ContractsFreightFormatting.safeProgressFractionFromPermille(progressPermille)

        val status = when {
            !active -> ContractStatus.OFFER
            daysInARow != null && contract.progress >= daysInARow -> ContractStatus.CLAIMABLE
            contract.kind == GovernmentContractKind.RURAL_BRANCH &&
                daysLeft == 0L &&
                contract.shortDays < GovernmentContracts.RURAL_SHORT_DAYS &&
                contract.progress > 0L -> ContractStatus.CLAIMABLE
            deadline != null && today > deadline -> ContractStatus.EXPIRED
            else -> ContractStatus.ACTIVE
        }

        val title = governmentContractTitle(contract, lineNames, airportNames, language)
        val detail = governmentContractDetail(contract.kind, language)
        val line = contract.line?.let(linesById::get)
        val rewardCents = ContractsFreightFormatting.safeNonNegative(contract.reward.amount)
        val rewardText = governmentContractRewardText(
            contract = contract,
            line = line,
            today = today,
            regionMultiplier = regionMultiplier,
            language = language,
        )
        val earnedCents = ContractsFreightFormatting.safeNonNegative(contract.earned.amount)
        val earnedText = if (earnedCents > 0L) {
            val money = ContractsFreightFormatting.formatMoney(earnedCents, language)
            language.pick("Earned so far $money", "目前已賺 $money", "これまでの獲得額 $money")
        } else {
            null
        }
        val progressText = if (active) {
            governmentContractProgressText(contract, needed, language)
        } else {
            null
        }
        val warningText = if (contract.kind == GovernmentContractKind.RURAL_BRANCH && contract.shortDays > 0L) {
            val shortDays = contract.shortDays
            val limit = GovernmentContracts.RURAL_SHORT_DAYS
            language.pick(
                "Too few trains for $shortDays day${if (shortDays == 1L) "" else "s"}: it ends after $limit in a row.",
                "班次已連續 $shortDays 天不足，滿 $limit 天合約就會結束。",
                "便数の不足が${shortDays}日続いています。${limit}日続くと契約は終了します。",
            )
        } else {
            null
        }
        val daysLeftText = if (active) {
            daysLeftLabel(daysLeft, language)
        } else {
            openForDaysLabel(daysLeft, language)
        }

        val takeOnLabel = language.pick("Take on", "承接", "引き受ける")
        val giveUpLabel = language.pick("Give up", "放棄", "あきらめる")
        val turnDownLabel = language.pick("Turn down", "婉拒", "断る")

        val canAccept = status == ContractStatus.OFFER && hasRoom
        val canDeclineOrAbandon = status == ContractStatus.OFFER || status == ContractStatus.ACTIVE || status == ContractStatus.CLAIMABLE
        val acceptLabel = if (status == ContractStatus.OFFER) takeOnLabel else null
        val declineLabel = when {
            status == ContractStatus.OFFER -> turnDownLabel
            canDeclineOrAbandon -> giveUpLabel
            else -> null
        }
        val acceptA11y = acceptLabel?.let { titleJoin(it, title, language) }
        val declineA11y = declineLabel?.let { titleJoin(it, title, language) }

        val payoutCents = if (earnedCents > 0L) earnedCents else rewardCents
        val statusLabel = statusBadgeText(status, payoutCents, language)
        val a11y = listOfNotNull(
            title,
            detail,
            rewardText,
            progressText,
            earnedText,
            warningText,
            daysLeftText,
        ).joinToString("\n")

        return ContractCardModel(
            stableKey = "gov:${if (active) "active" else "offer"}:${contract.id}",
            contractId = contract.id.toString(),
            governmentContractId = contract.id,
            scope = ContractScope.GOVERNMENT,
            iconKind = iconForGovernmentKind(contract.kind),
            status = status,
            statusLabel = statusLabel,
            title = title,
            detail = detail,
            rewardCents = rewardCents,
            rewardText = rewardText,
            penaltyCents = 0L,
            penaltyText = null,
            progressPermille = progressPermille,
            progressFraction = progressFraction,
            progressText = progressText,
            earnedCents = earnedCents,
            earnedText = earnedText,
            warningText = warningText,
            daysLeft = daysLeft,
            daysLeftText = daysLeftText,
            endedDay = null,
            resultText = null,
            canAccept = canAccept,
            canDeclineOrAbandon = canDeclineOrAbandon,
            acceptActionLabel = acceptLabel,
            declineActionLabel = declineLabel,
            acceptAccessibilityLabel = acceptA11y,
            declineAccessibilityLabel = declineA11y,
            accessibilityText = a11y,
        )
    }

    private fun buildGovernmentResultCard(
        result: GovernmentContractResult,
        lineNames: Map<Long, String>,
        airportNames: Map<Long, TrilingualLabel>,
        language: AdvisorLanguage,
    ): ContractCardModel {
        val contract = result.contract
        val title = governmentContractTitle(contract, lineNames, airportNames, language)
        val displayDay = ContractsFreightFormatting.saturatingAdd(ContractsFreightFormatting.safeNonNegative(result.day), 1L)
        val earnedCents = ContractsFreightFormatting.safeNonNegative(contract.earned.amount)
        val earnedFormatted = ContractsFreightFormatting.formatMoney(earnedCents, language)
        val text = when {
            result.succeeded && earnedCents > 0L -> language.pick(
                "Met on day $displayDay: $earnedFormatted",
                "第 $displayDay 天達成：$earnedFormatted",
                "${displayDay}日目に達成：$earnedFormatted",
            )
            result.succeeded -> language.pick(
                "Met on day $displayDay",
                "第 $displayDay 天達成",
                "${displayDay}日目に達成",
            )
            earnedCents > 0L -> language.pick(
                "Ended on day $displayDay, having earned $earnedFormatted",
                "第 $displayDay 天結束，已賺 $earnedFormatted",
                "${displayDay}日目に終了、獲得額 $earnedFormatted",
            )
            else -> language.pick(
                "Not met by day $displayDay",
                "第 $displayDay 天未達成",
                "${displayDay}日目までに未達成",
            )
        }
        val status = if (result.succeeded) ContractStatus.COMPLETED else ContractStatus.EXPIRED
        val progressPermille = if (result.succeeded) 1_000L else {
            val needed = GovernmentContracts.daysInARow(contract.kind) ?: GovernmentContracts.days(contract.kind)
            ContractsFreightFormatting.safeProgressPermille(contract.progress, needed)
        }
        val rewardCents = ContractsFreightFormatting.safeNonNegative(contract.reward.amount)
        val statusLabel = statusBadgeText(status, if (earnedCents > 0L) earnedCents else rewardCents, language)

        return ContractCardModel(
            stableKey = "gov:result:${contract.id}",
            contractId = contract.id.toString(),
            governmentContractId = contract.id,
            scope = ContractScope.GOVERNMENT,
            iconKind = iconForGovernmentKind(contract.kind),
            status = status,
            statusLabel = statusLabel,
            title = title,
            detail = text,
            rewardCents = rewardCents,
            rewardText = text,
            penaltyCents = 0L,
            penaltyText = null,
            progressPermille = progressPermille,
            progressFraction = ContractsFreightFormatting.safeProgressFractionFromPermille(progressPermille),
            progressText = null,
            earnedCents = earnedCents,
            earnedText = if (earnedCents > 0L) {
                language.pick("Earned so far $earnedFormatted", "目前已賺 $earnedFormatted", "これまでの獲得額 $earnedFormatted")
            } else {
                null
            },
            warningText = null,
            daysLeft = 0L,
            daysLeftText = null,
            endedDay = ContractsFreightFormatting.safeNonNegative(result.day),
            resultText = text,
            canAccept = false,
            canDeclineOrAbandon = false,
            acceptActionLabel = null,
            declineActionLabel = null,
            acceptAccessibilityLabel = null,
            declineAccessibilityLabel = null,
            accessibilityText = "$title\n$text",
        )
    }

    private fun buildRegionalFreightContractCard(
        evaluated: IndustryFreightContractEvaluation,
        chapter: IndustryFreightChapterSpec,
        recipe: IndustryFreightRecipeSpec,
        isRewardClaimed: Boolean,
        penaltyCents: Long,
        language: AdvisorLanguage,
    ): ContractCardModel {
        val regionTitle = language.pick(chapter.region.titleEN, chapter.region.titleZH, chapter.region.titleJA)
        val chapterTitle = language.pick(chapter.titleEN, chapter.titleZH, chapter.titleJA)
        val title = titleJoin(regionTitle, chapterTitle, language)
        val detail = language.pick(recipe.titleEN, recipe.titleZH, recipe.titleJA)

        val progressPermille = ContractsFreightFormatting.safeProgressPermille(
            current = evaluated.totalDeliveredFinalTons,
            target = evaluated.targetFinalTons,
        )
        val progressFraction = ContractsFreightFormatting.safeProgressFractionFromPermille(progressPermille)
        val remainingDays = ContractsFreightFormatting.safeNonNegative(evaluated.remainingDays)

        val status = when (evaluated.status) {
            IndustryFreightContractStatus.ACTIVE -> ContractStatus.ACTIVE
            IndustryFreightContractStatus.COMPLETED ->
                if (isRewardClaimed) ContractStatus.COMPLETED else ContractStatus.CLAIMABLE
            IndustryFreightContractStatus.OVERDUE_FAILED -> ContractStatus.EXPIRED
        }

        val rewardCredits = if (evaluated.contractRewardCredits > 0L) {
            evaluated.contractRewardCredits
        } else {
            ContractsFreightFormatting.safeNonNegative(chapter.baseRewardCredits)
        }
        val rewardCents = ContractsFreightFormatting.saturatingMultiplyNonNegative(rewardCredits, 100L)
        val formattedReward = ContractsFreightFormatting.formatMoney(rewardCents, language)
        val rewardText = paysLabel(formattedReward, language)

        val safePenalty = ContractsFreightFormatting.safeNonNegative(penaltyCents)
        val penaltyText = if (safePenalty > 0L) {
            ContractsFreightFormatting.formatMoney(-safePenalty, language)
        } else {
            null
        }

        val delivered = AdvisorText.grouped(ContractsFreightFormatting.safeNonNegative(evaluated.totalDeliveredFinalTons))
        val target = AdvisorText.grouped(ContractsFreightFormatting.safeNonNegative(evaluated.targetFinalTons))
        val progressText = language.pick("$delivered / $target t", "$delivered / $target 噸", "$delivered/$target t")
        val daysLeftText = if (status == ContractStatus.ACTIVE) daysLeftLabel(remainingDays, language) else null

        val earnedCents = if (evaluated.status == IndustryFreightContractStatus.COMPLETED) rewardCents else 0L
        val earnedText = if (earnedCents > 0L) {
            val formattedEarned = ContractsFreightFormatting.formatMoney(earnedCents, language)
            language.pick("Earned so far $formattedEarned", "目前已賺 $formattedEarned", "これまでの獲得額 $formattedEarned")
        } else {
            null
        }

        val displayDay = ContractsFreightFormatting.saturatingAdd(ContractsFreightFormatting.safeNonNegative(evaluated.elapsedDays), 1L)
        val resultText = when (status) {
            ContractStatus.COMPLETED -> language.pick(
                "Met on day $displayDay: $formattedReward",
                "第 $displayDay 天達成：$formattedReward",
                "${displayDay}日目に達成：$formattedReward",
            )
            ContractStatus.EXPIRED -> language.pick(
                "Not met by day $displayDay",
                "第 $displayDay 天未達成",
                "${displayDay}日目までに未達成",
            )
            else -> null
        }

        val statusLabel = statusBadgeText(status, rewardCents, language)
        val a11y = listOfNotNull(title, detail, rewardText, penaltyText, progressText, earnedText, daysLeftText, resultText)
            .joinToString("\n")

        return ContractCardModel(
            stableKey = "region:freight:${chapter.id}",
            contractId = chapter.id,
            governmentContractId = null,
            scope = ContractScope.MULTI_REGION,
            iconKind = ContractIconKind.REGIONAL_FREIGHT,
            status = status,
            statusLabel = statusLabel,
            title = title,
            detail = detail,
            rewardCents = rewardCents,
            rewardText = rewardText,
            penaltyCents = safePenalty,
            penaltyText = penaltyText,
            progressPermille = progressPermille,
            progressFraction = progressFraction,
            progressText = progressText,
            earnedCents = earnedCents,
            earnedText = earnedText,
            warningText = null,
            daysLeft = remainingDays,
            daysLeftText = daysLeftText,
            endedDay = if (status == ContractStatus.COMPLETED || status == ContractStatus.EXPIRED) {
                ContractsFreightFormatting.safeNonNegative(evaluated.elapsedDays)
            } else {
                null
            },
            resultText = resultText,
            canAccept = false,
            canDeclineOrAbandon = false,
            acceptActionLabel = null,
            declineActionLabel = null,
            acceptAccessibilityLabel = null,
            declineAccessibilityLabel = null,
            accessibilityText = a11y,
        )
    }

    private fun buildBorderPortalContractCard(
        entry: BorderPortalContractEntry,
        today: Long,
        language: AdvisorLanguage,
    ): ContractCardModel {
        val fromName = regionDisplayName(entry.portal.fromRegion, language)
        val toName = regionDisplayName(entry.portal.toRegion, language)
        val title = "$fromName → $toName"

        val flow = entry.snapshot?.portalFlows?.firstOrNull { compareAsSwift(it.portalID, entry.portal.id) == 0 }
        val currentPassengers = if (flow != null) {
            ContractsFreightFormatting.saturatingAdd(
                ContractsFreightFormatting.safeNonNegative(flow.outboundPassengers),
                ContractsFreightFormatting.safeNonNegative(flow.inboundPassengers),
            )
        } else {
            0L
        }
        val target = ContractsFreightFormatting.safeNonNegative(entry.targetDailyPassengers)
        val progressPermille = ContractsFreightFormatting.safeProgressPermille(currentPassengers, target)
        val progressFraction = ContractsFreightFormatting.safeProgressFractionFromPermille(progressPermille)
        val daysLeft = ContractsFreightFormatting.safeRemainingDays(
            deadlineDay = entry.deadlineDay,
            referenceDay = today,
            inclusive = true,
        )

        val status = when {
            target > 0L && currentPassengers >= target ->
                if (entry.isClaimed) ContractStatus.COMPLETED else ContractStatus.CLAIMABLE
            today > entry.deadlineDay -> ContractStatus.EXPIRED
            else -> ContractStatus.ACTIVE
        }

        val rewardCents = ContractsFreightFormatting.safeNonNegative(entry.reward.amount)
        val formattedReward = ContractsFreightFormatting.formatMoney(rewardCents, language)
        val rewardText = paysLabel(formattedReward, language)

        val safePenalty = ContractsFreightFormatting.safeNonNegative(entry.penalty.amount)
        val penaltyText = if (safePenalty > 0L) {
            ContractsFreightFormatting.formatMoney(-safePenalty, language)
        } else {
            null
        }

        val currentGrouped = AdvisorText.grouped(currentPassengers)
        val targetGrouped = AdvisorText.grouped(target)
        val progressText = language.pick(
            "$currentGrouped / $targetGrouped trips a day",
            "每日 $currentGrouped / $targetGrouped 旅次",
            "1日$currentGrouped/${targetGrouped}旅客",
        )
        val daysLeftText = if (status == ContractStatus.ACTIVE) daysLeftLabel(daysLeft, language) else null

        val displayDay = ContractsFreightFormatting.saturatingAdd(ContractsFreightFormatting.safeNonNegative(entry.deadlineDay), 1L)
        val resultText = when (status) {
            ContractStatus.COMPLETED -> language.pick(
                "Met on day $displayDay: $formattedReward",
                "第 $displayDay 天達成：$formattedReward",
                "${displayDay}日目に達成：$formattedReward",
            )
            ContractStatus.EXPIRED -> language.pick(
                "Not met by day $displayDay",
                "第 $displayDay 天未達成",
                "${displayDay}日目までに未達成",
            )
            else -> null
        }

        val statusLabel = statusBadgeText(status, rewardCents, language)
        val a11y = listOfNotNull(title, progressText, rewardText, penaltyText, daysLeftText, resultText)
            .joinToString("\n")

        return ContractCardModel(
            stableKey = "region:portal:${entry.id}",
            contractId = entry.id,
            governmentContractId = null,
            scope = ContractScope.MULTI_REGION,
            iconKind = ContractIconKind.BORDER_PORTAL,
            status = status,
            statusLabel = statusLabel,
            title = title,
            detail = progressText,
            rewardCents = rewardCents,
            rewardText = rewardText,
            penaltyCents = safePenalty,
            penaltyText = penaltyText,
            progressPermille = progressPermille,
            progressFraction = progressFraction,
            progressText = progressText,
            earnedCents = if (status == ContractStatus.COMPLETED || status == ContractStatus.CLAIMABLE) rewardCents else 0L,
            earnedText = null,
            warningText = null,
            daysLeft = daysLeft,
            daysLeftText = daysLeftText,
            endedDay = if (status == ContractStatus.COMPLETED || status == ContractStatus.EXPIRED) {
                ContractsFreightFormatting.safeNonNegative(entry.deadlineDay)
            } else {
                null
            },
            resultText = resultText,
            canAccept = false,
            canDeclineOrAbandon = false,
            acceptActionLabel = null,
            declineActionLabel = null,
            acceptAccessibilityLabel = null,
            declineAccessibilityLabel = null,
            accessibilityText = a11y,
        )
    }

    // endregion

    // region 3. Freight Express, Industry Chains & Tonnage/Siding Advice

    fun buildFreightExpress(
        freightWorld: FreightEngine.World?,
        stationNames: Map<Long, String> = emptyMap(),
        freightLineNames: Map<Long, String> = emptyMap(),
        dailyFreightRevenueCents: Long? = null,
        dailyExportRevenueCents: Long? = null,
        telemetryDailyTons: Double? = null,
        telemetryDailyRevenueDollars: Double? = null,
        industryChains: List<IndustryFreightChainInput> = emptyList(),
        industryCampaignRecords: List<IndustryFreightCampaignRecord> = emptyList(),
        industryActiveRegions: Set<IndustryFreightRegion> = IndustryFreightRegion.entries.toSet(),
        consistAdvisors: List<FreightConsistAdvisorInput> = emptyList(),
        yardSupplyTons: Map<Long, Long> = emptyMap(),
        language: AdvisorLanguage,
    ): FreightExpressCardModel {
        val sectionTitle = language.pick("Freight", "貨運", "貨物")
        val expressLabel = language.pick("Express cargo", "快遞貨運", "宅配貨物")
        val supplyPct = ExpressCargoEngine.SUPPLY_PERCENT
        val priceFactor = ExpressCargoEngine.PRICE_FACTOR
        val expressHelp = language.pick(
            "The yard makes $supplyPct% as much, but each ton pays up to $priceFactor times the usual when it arrives soon. A late one never pays less than ordinary goods. Turned on, $supplyPct% of what is waiting stays.",
            "產量只有平常的 $supplyPct%，但越快送達運費越高，每噸最多 $priceFactor 倍；再慢也不會低於一般貨物。打開時，待運的貨只留下 $supplyPct%。",
            "生産量はふだんの$supplyPct%になりますが、早く届くほど運賃が上がり、1トンあたり最大${priceFactor}倍です。遅れても普通の貨物より安くはなりません。オンにすると、出荷待ちの貨物は$supplyPct%だけ残ります。",
        )

        val state = freightWorld?.freight
        val hasFreight = state != null

        val yardRows = if (freightWorld != null && state != null) {
            state.facilities.map { yard ->
                val stationName = stationNames[yard.station] ?: "#${yard.station}"
                val waiting = ContractsFreightFormatting.safeNonNegative(yard.stock)
                val limit = FreightEngine.STOCK_LIMIT
                val supply = try {
                    ContractsFreightFormatting.safeNonNegative(
                        yardSupplyTons[yard.station] ?: FreightEngine.freightSupply(freightWorld, yard.station),
                    )
                } catch (_: ArithmeticException) {
                    0L
                }
                val productLabel = cargoKindLabel(yard.product, language)
                val waitingText = language.pick(
                    "${AdvisorText.grouped(waiting)} t waiting (up to ${AdvisorText.grouped(limit)} t)",
                    "待運 ${AdvisorText.grouped(waiting)} 噸（最多 ${AdvisorText.grouped(limit)} 噸）",
                    "出荷待ち ${AdvisorText.grouped(waiting)} t（最大 ${AdvisorText.grouped(limit)} t）",
                )
                val catchmentMetres = FreightEngine.CATCHMENT_RADIUS / WorldCoordinate.UNITS_PER_METRE
                val supplyText = if (supply > 0L) {
                    language.pick(
                        "The industry round it makes about ${AdvisorText.grouped(supply)} t a day.",
                        "周圍的工業每天約產出 ${AdvisorText.grouped(supply)} 噸。",
                        "周辺の工業が1日に約${AdvisorText.grouped(supply)} tの貨物を生み出します。",
                    )
                } else {
                    language.pick(
                        "No industry within $catchmentMetres m makes cargo for it.",
                        "周圍 $catchmentMetres 公尺內沒有工業供貨。",
                        "$catchmentMetres m以内に貨物を出す工業がありません。",
                    )
                }
                val rent = try {
                    ContractsFreightFormatting.safeNonNegative(
                        FreightEngine.storageRentPerDay(freightWorld, yard.station).amount,
                    )
                } catch (_: ArithmeticException) {
                    0L
                }
                val rentText = if (rent > 0L) ContractsFreightFormatting.formatMoney(rent, language) else null
                FreightExpressYardRowModel(
                    stationId = yard.station,
                    stationName = stationName,
                    productKind = yard.product,
                    productLabel = productLabel,
                    isExpress = yard.isExpress,
                    expressBadgeLabel = if (yard.isExpress) expressLabel else null,
                    waitingTons = waiting,
                    stockLimitTons = limit,
                    occupancyFraction = ContractsFreightFormatting.safeProgressFraction(waiting, limit),
                    waitingText = waitingText,
                    dailySupplyTons = supply,
                    dailySupplyText = supplyText,
                    storageRentCents = rent,
                    storageRentText = rentText,
                )
            }
        } else {
            emptyList()
        }

        val lineRows = if (freightWorld != null && state != null) {
            val trainsById = freightWorld.trains.associateBy { it.id }
            val loadsByTrain = state.loads.associateBy { it.train }
            freightWorld.lines.filter { it.isFreight }.map { line ->
                val lineName = freightLineNames[line.id]
                    ?: language.pick("Freight line", "貨運路線", "貨物路線")
                var carrying = 0L
                var capacity = 0L
                var carriesExpress = false
                for (trainId in line.trains) {
                    val load = loadsByTrain[trainId]
                    if (load != null) {
                        carrying = ContractsFreightFormatting.saturatingAdd(
                            carrying,
                            ContractsFreightFormatting.safeNonNegative(load.tons),
                        )
                        if (load.groups.any { it.loadedHour != null }) carriesExpress = true
                    }
                    val cars = ContractsFreightFormatting.safeNonNegative(trainsById[trainId]?.cars ?: 0L)
                    capacity = ContractsFreightFormatting.saturatingAdd(
                        capacity,
                        ContractsFreightFormatting.saturatingMultiplyNonNegative(cars, FreightEngine.TONS_PER_CAR),
                    )
                }
                val count = line.trains.size
                val carryingText = language.pick(
                    "Carrying ${AdvisorText.grouped(carrying)} t of ${AdvisorText.grouped(capacity)} t on $count train${if (count == 1) "" else "s"}.",
                    "$count 列列車載運中：${AdvisorText.grouped(carrying)} 噸／${AdvisorText.grouped(capacity)} 噸。",
                    "列車${count}本で${AdvisorText.grouped(carrying)} t／${AdvisorText.grouped(capacity)} tを輸送中。",
                )
                FreightExpressLineRowModel(
                    lineId = line.id,
                    lineName = lineName,
                    trainCount = count,
                    carryingTons = carrying,
                    capacityTons = capacity,
                    loadFraction = ContractsFreightFormatting.safeProgressFraction(carrying, capacity),
                    carriesExpress = carriesExpress,
                    carryingText = carryingText,
                )
            }
        } else {
            emptyList()
        }

        // Evaluate multi-stage industry supply chains via IndustryFreightChainEngine.
        val chainRows = industryChains.mapNotNull { entry ->
            val recipe = IndustryFreightChainSpec.recipe(entry.recipeId) ?: return@mapNotNull null
            val eval = IndustryFreightChainEngine.evaluateChain(recipe, entry.observations)
            val creditsCents = ContractsFreightFormatting.saturatingMultiplyNonNegative(eval.totalCredits, 100L)
            IndustryChainRowModel(
                recipeId = recipe.id,
                title = language.pick(recipe.titleEN, recipe.titleZH, recipe.titleJA),
                stageCount = eval.stages.size,
                isChainUnbroken = eval.isChainUnbroken,
                finalOutputTons = eval.finalOutputTons,
                totalDeliveredTons = eval.totalDeliveredTons,
                totalSpilledTons = eval.totalSpilledTons,
                totalUnshippedTons = eval.totalUnshippedTons,
                formattedOutputTons = ContractsFreightFormatting.formatTons(eval.finalOutputTons, language),
                formattedDeliveredTons = ContractsFreightFormatting.formatTons(eval.totalDeliveredTons, language),
                effectiveBonusPermille = eval.effectiveTransferBonusPermille,
                bonusText = ContractsFreightFormatting.formatSignedPermillePercent(eval.effectiveTransferBonusPermille),
                totalCreditsCents = creditsCents,
                formattedCredits = ContractsFreightFormatting.formatMoney(creditsCents, language),
                criticalAlertCount = eval.alerts.count { it.severity == IndustryFreightAlertSeverity.CRITICAL },
                warningAlertCount = eval.alerts.count { it.severity == IndustryFreightAlertSeverity.WARNING },
            )
        }

        val campaignProgress = if (industryCampaignRecords.isNotEmpty() || chainRows.isNotEmpty()) {
            IndustryFreightChainEngine.evaluateCampaign(
                records = industryCampaignRecords,
                activeRegions = industryActiveRegions,
            )
        } else {
            null
        }
        val campaignRankTitle = campaignProgress?.rank?.let { rank ->
            language.pick(rank.titleEN, rank.titleZH, rank.titleJA)
        }

        // Evaluate tonnage & siding advice via FreightTonnageShuntingAdvisor.
        val adviceTitle = FreightTonnageShuntingAdvisor.title(language)
        val consistAdviceRows = consistAdvisors.map { item ->
            val advisor = FreightTonnageShuntingAdvisor.estimate(
                region = item.region,
                type = item.leadType,
                cars = item.cars,
                cargoTons = item.cargoTons,
                track = item.track,
            )
            if (advisor == null) {
                FreightConsistAdviceModel(
                    id = item.id,
                    lineName = item.lineName,
                    isAvailable = false,
                    title = adviceTitle,
                    tractionText = FreightTonnageShuntingAdvisor.unavailable(language),
                    tonnageText = null,
                    summaryText = null,
                    shuntingText = null,
                    sidingDetailsText = null,
                    noteText = null,
                    needsAction = false,
                    sidingWarning = false,
                )
            } else {
                FreightConsistAdviceModel(
                    id = item.id,
                    lineName = item.lineName,
                    isAvailable = true,
                    title = adviceTitle,
                    tractionText = advisor.traction(language),
                    tonnageText = advisor.tonnage(language),
                    summaryText = advisor.summary(language),
                    shuntingText = advisor.shunting(language),
                    sidingDetailsText = advisor.sidingDetails(language),
                    noteText = advisor.note(language),
                    needsAction = advisor.needsAction,
                    sidingWarning = advisor.sidingWarning,
                )
            }
        }

        val totalsSummaryText = buildFreightTotalsText(state, language)

        val yardDailySupply = yardRows.fold(0L) { acc, row ->
            ContractsFreightFormatting.saturatingAdd(acc, row.dailySupplyTons)
        }
        val chainDailyOutput = chainRows.fold(0L) { acc, row ->
            ContractsFreightFormatting.saturatingAdd(acc, row.finalOutputTons)
        }
        val sanitizedTelemetryTons = ContractsFreightFormatting.sanitizeNonNegativeDoubleToLong(telemetryDailyTons)
        val dailyTotalSupplyTons = when {
            yardDailySupply > 0L || chainDailyOutput > 0L ->
                ContractsFreightFormatting.saturatingAdd(yardDailySupply, chainDailyOutput)
            else -> sanitizedTelemetryTons
        }

        val expressOnBoardTons = state?.loads?.fold(0L) { acc, load ->
            val expressTons = load.groups.filter { it.loadedHour != null }
                .fold(0L) { inner, group ->
                    ContractsFreightFormatting.saturatingAdd(inner, ContractsFreightFormatting.safeNonNegative(group.tons))
                }
            ContractsFreightFormatting.saturatingAdd(acc, expressTons)
        } ?: 0L
        val expressTrainsOnBoard = state?.loads?.count { load -> load.groups.any { it.loadedHour != null } } ?: 0

        val baseFreightRevenueCents = dailyFreightRevenueCents?.let(ContractsFreightFormatting::safeNonNegative)
            ?: state?.pendingRevenue?.amount?.let(ContractsFreightFormatting::safeNonNegative)
            ?: 0L
        val sanitizedTelemetryRevCents = ContractsFreightFormatting.sanitizeNonNegativeDollarsToCents(telemetryDailyRevenueDollars)
        val chainRevenueCents = chainRows.fold(0L) { acc, row ->
            ContractsFreightFormatting.saturatingAdd(acc, row.totalCreditsCents)
        }
        val effectiveFreightRevenueCents = when {
            baseFreightRevenueCents > 0L -> ContractsFreightFormatting.saturatingAdd(baseFreightRevenueCents, chainRevenueCents)
            sanitizedTelemetryRevCents > 0L -> ContractsFreightFormatting.saturatingAdd(sanitizedTelemetryRevCents, chainRevenueCents)
            else -> chainRevenueCents
        }

        val effectiveExportRevenueCents = dailyExportRevenueCents?.let(ContractsFreightFormatting::safeNonNegative)
            ?: state?.pendingExport?.amount?.let(ContractsFreightFormatting::safeNonNegative)
            ?: 0L
        val totalStorageRentCents = if (freightWorld != null && state != null) {
            freightWorld.stations.fold(0L) { acc, station ->
                val stationRent = try {
                    ContractsFreightFormatting.safeNonNegative(FreightEngine.storageRentPerDay(freightWorld, station.id).amount)
                } catch (_: ArithmeticException) {
                    0L
                }
                ContractsFreightFormatting.saturatingAdd(acc, stationRent)
            }
        } else {
            0L
        }

        val hasAnyActiveFreightData = yardRows.isNotEmpty() ||
            lineRows.isNotEmpty() ||
            (state != null && state.produced > 0L) ||
            chainRows.isNotEmpty() ||
            consistAdviceRows.isNotEmpty()

        val emptyStateText = when {
            hasAnyActiveFreightData -> null
            !hasFreight -> language.pick(
                "This game has no freight.",
                "這局遊戲沒有貨運。",
                "このゲームには貨物がありません。",
            )
            else -> language.pick(
                "To make a line carry freight, build a freight yard at one of its stations first.",
                "先在車站蓋貨運場，才能把路線改成貨運。",
                "路線を貨物用にするには、先に停車駅に貨物ヤードを建設してください。",
            )
        }

        val freightRevenueLabel = language.pick("Freight", "貨運收入", "貨物")
        val exportRevenueLabel = language.pick("Sold outside", "外銷收入", "域外販売収入")
        val storageRentLabel = language.pick("Storage rent", "倉租", "保管料")

        val formattedFreightRevenue = ContractsFreightFormatting.formatMoney(effectiveFreightRevenueCents, language)
        val formattedExportRevenue = if (effectiveExportRevenueCents > 0L) {
            ContractsFreightFormatting.formatMoney(effectiveExportRevenueCents, language)
        } else {
            null
        }
        val formattedStorageRent = if (totalStorageRentCents > 0L) {
            ContractsFreightFormatting.formatMoney(totalStorageRentCents, language)
        } else {
            null
        }
        val formattedDailyTons = ContractsFreightFormatting.formatTons(dailyTotalSupplyTons, language)
        val formattedExpressTons = ContractsFreightFormatting.formatTons(expressOnBoardTons, language)

        val a11y = listOfNotNull(
            sectionTitle,
            emptyStateText,
            totalsSummaryText,
            if (!hasAnyActiveFreightData) null else titleJoin(freightRevenueLabel, formattedFreightRevenue, language),
            formattedExportRevenue?.let { titleJoin(exportRevenueLabel, it, language) },
            formattedStorageRent?.let { titleJoin(storageRentLabel, it, language) },
        ).joinToString("\n")

        return FreightExpressCardModel(
            sectionTitle = sectionTitle,
            expressSectionLabel = expressLabel,
            expressHelpText = expressHelp,
            hasFreight = hasFreight,
            isEmpty = !hasAnyActiveFreightData,
            emptyStateText = emptyStateText,
            totalsSummaryText = totalsSummaryText,
            activeExpressYardCount = yardRows.count { it.isExpress },
            totalYardCount = yardRows.size,
            expressTrainsOnBoardCount = expressTrainsOnBoard,
            dailyTotalSupplyTons = dailyTotalSupplyTons,
            formattedDailyTotalSupplyTons = formattedDailyTons,
            expressOnBoardTons = expressOnBoardTons,
            formattedExpressOnBoardTons = formattedExpressTons,
            freightRevenueLabel = freightRevenueLabel,
            freightRevenueCents = effectiveFreightRevenueCents,
            formattedFreightRevenue = formattedFreightRevenue,
            exportRevenueLabel = exportRevenueLabel,
            exportRevenueCents = effectiveExportRevenueCents,
            formattedExportRevenue = formattedExportRevenue,
            storageRentLabel = storageRentLabel,
            storageRentCents = totalStorageRentCents,
            formattedStorageRent = formattedStorageRent,
            yards = yardRows,
            lines = lineRows,
            industryChains = chainRows,
            campaignRankTitle = campaignRankTitle,
            campaignCompletedChapters = campaignProgress?.completedChapters ?: 0,
            campaignTotalChapters = campaignProgress?.totalChapters ?: 0,
            campaignProgressFraction = ContractsFreightFormatting.safeProgressFraction(
                (campaignProgress?.completedChapters ?: 0).toLong(),
                (campaignProgress?.totalChapters ?: 0).toLong(),
            ),
            consistAdvices = consistAdviceRows,
            accessibilityText = a11y,
        )
    }

    /** Matches iOS `GameWorld.freightTotalsText(in:)` (`FreightText.swift:269-278`). */
    private fun buildFreightTotalsText(state: FreightEngine.State?, language: AdvisorLanguage): String? {
        if (state == null || (state.facilities.isEmpty() && state.produced <= 0L)) return null
        val produced = AdvisorText.grouped(ContractsFreightFormatting.safeNonNegative(state.produced))
        val delivered = AdvisorText.grouped(ContractsFreightFormatting.safeNonNegative(state.delivered))
        val waiting = AdvisorText.grouped(ContractsFreightFormatting.safeNonNegative(state.waiting))
        val onBoard = AdvisorText.grouped(ContractsFreightFormatting.safeNonNegative(state.onBoard))
        val spilledOrLost = AdvisorText.grouped(
            ContractsFreightFormatting.saturatingAdd(
                ContractsFreightFormatting.safeNonNegative(state.spilled),
                ContractsFreightFormatting.safeNonNegative(state.lost),
            ),
        )
        val base = language.pick(
            "Freight: $produced t made, $delivered t delivered, $waiting t waiting, $onBoard t on board, $spilledOrLost t spilled or lost.",
            "貨運：累計產出 $produced 噸、送達 $delivered 噸；待運 $waiting 噸、車上 $onBoard 噸；溢出或損失 $spilledOrLost 噸。",
            "貨物：生産$produced t、配達$delivered t、出荷待ち$waiting t、積載中$onBoard t、溢れ・損失$spilledOrLost t。",
        )
        val exported = ContractsFreightFormatting.safeNonNegative(state.exported)
        if (exported <= 0L) return base
        val exportedToday = AdvisorText.grouped(ContractsFreightFormatting.safeNonNegative(state.exportedToday))
        val exportedGrouped = AdvisorText.grouped(exported)
        val suffix = language.pick(
            "Sold outside: $exportedGrouped t ($exportedToday t today).",
            "賣到外地：累計 $exportedGrouped 噸（今天 $exportedToday 噸）。",
            "域外販売：累計$exportedGrouped t（今日$exportedToday t）。",
        )
        return "$base $suffix"
    }

    // endregion

    // region Shared verbatim helpers & ordering

    private fun statusOrder(status: ContractStatus): Int = when (status) {
        ContractStatus.CLAIMABLE -> 0
        ContractStatus.ACTIVE -> 1
        ContractStatus.OFFER -> 2
        ContractStatus.COMPLETED -> 3
        ContractStatus.EXPIRED -> 4
    }

    private fun duplicatePriority(status: ContractStatus): Int = when (status) {
        ContractStatus.COMPLETED -> 4
        ContractStatus.CLAIMABLE -> 3
        ContractStatus.ACTIVE -> 2
        ContractStatus.OFFER -> 1
        ContractStatus.EXPIRED -> 0
    }

    private fun shouldReplaceDuplicate(existing: ContractCardModel, candidate: ContractCardModel): Boolean {
        val existingPrio = duplicatePriority(existing.status)
        val candidatePrio = duplicatePriority(candidate.status)
        if (candidatePrio != existingPrio) return candidatePrio > existingPrio
        return candidate.progressPermille > existing.progressPermille
    }

    private val CONTRACT_CARD_ORDER: Comparator<ContractCardModel> = Comparator { a, b ->
        val statusCmp = statusOrder(a.status).compareTo(statusOrder(b.status))
        if (statusCmp != 0) return@Comparator statusCmp
        when (a.status) {
            ContractStatus.COMPLETED, ContractStatus.EXPIRED -> {
                val endCmp = (b.endedDay ?: Long.MIN_VALUE).compareTo(a.endedDay ?: Long.MIN_VALUE)
                if (endCmp != 0) return@Comparator endCmp
            }
            else -> {
                val daysCmp = a.daysLeft.compareTo(b.daysLeft)
                if (daysCmp != 0) return@Comparator daysCmp
            }
        }
        val scopeCmp = a.scope.ordinal.compareTo(b.scope.ordinal)
        if (scopeCmp != 0) return@Comparator scopeCmp
        compareAsSwift(a.stableKey, b.stableKey)
    }

    private fun iconForGovernmentKind(kind: GovernmentContractKind): ContractIconKind = when (kind) {
        GovernmentContractKind.RURAL_BRANCH -> ContractIconKind.RURAL_BRANCH
        GovernmentContractKind.AIRPORT_LINK -> ContractIconKind.AIRPORT_LINK
        GovernmentContractKind.LOW_EMISSION -> ContractIconKind.LOW_EMISSION
    }

    private fun governmentContractKindTitle(kind: GovernmentContractKind, language: AdvisorLanguage): String = when (kind) {
        GovernmentContractKind.RURAL_BRANCH ->
            language.pick("Rural branch subsidy", "偏鄉支線營運補助", "地方支線の運行補助")
        GovernmentContractKind.AIRPORT_LINK ->
            language.pick("Airport link reward", "機場聯絡線獎勵", "空港アクセス報奨金")
        GovernmentContractKind.LOW_EMISSION ->
            language.pick("Low-emission grant", "低排放汰換津貼", "低排出車両の助成金")
    }

    private fun governmentContractTitle(
        contract: GovernmentContract,
        lineNames: Map<Long, String>,
        airportNames: Map<Long, TrilingualLabel>,
        language: AdvisorLanguage,
    ): String {
        val subject = when (contract.kind) {
            GovernmentContractKind.RURAL_BRANCH, GovernmentContractKind.LOW_EMISSION ->
                contract.line?.let(lineNames::get)
                    ?: language.pick("a line removed", "已刪除的路線", "削除した路線")
            GovernmentContractKind.AIRPORT_LINK ->
                contract.airport?.let(airportNames::get)?.text(language)
                    ?: language.pick("an airport", "機場", "空港")
        }
        return titleJoin(governmentContractKindTitle(contract.kind, language), subject, language)
    }

    private fun governmentContractDetail(kind: GovernmentContractKind, language: AdvisorLanguage): String {
        val days = GovernmentContracts.days(kind)
        return when (kind) {
            GovernmentContractKind.RURAL_BRANCH -> language.pick(
                "Keep this losing line running for $days days with at least ${GovernmentContracts.RURAL_RUNS} runs a day, counted one way each.",
                "讓這條虧損的路線再營運 $days 天，每天至少開 ${GovernmentContracts.RURAL_RUNS} 班（單向計算）。",
                "この赤字路線を${days}日間、1日${GovernmentContracts.RURAL_RUNS}便以上（片道で数えます）運行し続けます。",
            )
            GovernmentContractKind.AIRPORT_LINK -> {
                val needed = GovernmentContracts.daysInARow(kind) ?: 0L
                val residents = AdvisorText.grouped(GovernmentContracts.LINK_RESIDENTS)
                language.pick(
                    "Within $days days, have a station within 800 m of the airport send ${GovernmentContracts.LINK_DEPARTURES} passenger trains a day for $needed days in a row, on a line that also calls where $residents people live within 800 m.",
                    "$days 天內，在機場 800 公尺內的車站連續 $needed 天每天開出 ${GovernmentContracts.LINK_DEPARTURES} 班客運列車，並直達 800 公尺內住了 $residents 人的車站。",
                    "${days}日以内に、空港から800m以内の駅から1日${GovernmentContracts.LINK_DEPARTURES}本の旅客列車を${needed}日続けて出します。その路線は、800m以内に${residents}人が住む駅にも停まる必要があります。",
                )
            }
            GovernmentContractKind.LOW_EMISSION -> {
                val needed = GovernmentContracts.daysInARow(kind) ?: 0L
                language.pick(
                    "Within $days days, run this line for $needed days in a row with no diesel or steam trains.",
                    "$days 天內，讓這條路線連續 $needed 天只開不燒油、不燒煤的列車。",
                    "${days}日以内に、この路線を${needed}日続けて、ディーゼル車や蒸気機関車を使わずに運行します。",
                )
            }
        }
    }

    private fun governmentContractRewardText(
        contract: GovernmentContract,
        line: GovernmentContractsLine?,
        today: Long,
        regionMultiplier: Long,
        language: AdvisorLanguage,
    ): String {
        val rewardMoney = ContractsFreightFormatting.formatMoney(contract.reward, language)
        return when (contract.kind) {
            GovernmentContractKind.AIRPORT_LINK -> paysLabel(rewardMoney, language)
            GovernmentContractKind.RURAL_BRANCH -> {
                val pct = GovernmentContracts.RURAL_LOSS_PERCENT
                val share = language.pick(
                    "Pays $pct% of each day's loss, up to $rewardMoney in all",
                    "每天補助虧損的 $pct%，總共最多 $rewardMoney",
                    "毎日の赤字の$pct%を補助、合計で最大 $rewardMoney",
                )
                val estimate = estimatedRuralSubsidy(contract, line, today, regionMultiplier) ?: return share
                val estimateText = ContractsFreightFormatting.formatMoney(estimate, language)
                share + language.pick(
                    "; about $estimateText at last week's loss",
                    "；照上週的虧損估計約 $estimateText",
                    "。先週の赤字なら約 $estimateText",
                )
            }
            GovernmentContractKind.LOW_EMISSION -> {
                val least = GovernmentContracts.lowEmissionReward(Money.ZERO, regionMultiplier)
                val leastText = ContractsFreightFormatting.formatMoney(least, language)
                val pct = GovernmentContracts.LOW_EMISSION_PERCENT
                language.pick(
                    "Pays $pct% of the price of the clean trains bought for it, $leastText to $rewardMoney",
                    "補助為此新買列車價款的 $pct%，$leastText 到 $rewardMoney",
                    "このために買った低排出車両の価格の$pct%、$leastText〜$rewardMoney",
                )
            }
        }
    }

    private fun governmentContractProgressText(
        contract: GovernmentContract,
        needed: Long,
        language: AdvisorLanguage,
    ): String {
        val safeProgress = ContractsFreightFormatting.safeNonNegative(contract.progress)
        return when (contract.kind) {
            GovernmentContractKind.RURAL_BRANCH -> {
                val runs = ContractsFreightFormatting.safeNonNegative(contract.runsToday)
                language.pick(
                    "Today $runs / ${GovernmentContracts.RURAL_RUNS} runs · $safeProgress days met",
                    "今天 $runs / ${GovernmentContracts.RURAL_RUNS} 班 · 已達標 $safeProgress 天",
                    "今日 $runs／${GovernmentContracts.RURAL_RUNS}便 · 達成 ${safeProgress}日",
                )
            }
            GovernmentContractKind.AIRPORT_LINK, GovernmentContractKind.LOW_EMISSION -> language.pick(
                "$safeProgress / $needed days in a row",
                "已連續 $safeProgress / $needed 天",
                "$safeProgress／${needed}日連続",
            )
        }
    }

    private fun statusBadgeText(status: ContractStatus, rewardCents: Long, language: AdvisorLanguage): String = when (status) {
        ContractStatus.OFFER -> language.pick("On offer", "待承接", "募集中")
        ContractStatus.ACTIVE -> language.pick("In hand", "進行中", "契約中")
        ContractStatus.CLAIMABLE -> paysLabel(ContractsFreightFormatting.formatMoney(rewardCents, language), language)
        ContractStatus.COMPLETED -> language.pick("Done", "完成", "完了")
        ContractStatus.EXPIRED -> language.pick("Ended", "已結束", "終了")
    }

    private fun paysLabel(money: String, language: AdvisorLanguage): String =
        language.pick("Pays $money", "達成可領 $money", "達成で $money")

    private fun daysLeftLabel(days: Long, language: AdvisorLanguage): String {
        val safe = ContractsFreightFormatting.safeNonNegative(days)
        return language.pick(
            "$safe day${if (safe == 1L) "" else "s"} left",
            "剩 $safe 天",
            "残り${safe}日",
        )
    }

    private fun openForDaysLabel(days: Long, language: AdvisorLanguage): String {
        val safe = ContractsFreightFormatting.safeNonNegative(days)
        return language.pick(
            "Open for $safe more day${if (safe == 1L) "" else "s"}",
            "還能承接 $safe 天",
            "あと${safe}日受付",
        )
    }

    /** iOS's `CargoKind.title(in:)`. */
    fun cargoKindLabel(kind: ExpressCargoKind, language: AdvisorLanguage): String = when (kind) {
        ExpressCargoKind.GOODS -> language.pick("Goods", "一般貨物", "一般貨物")
        ExpressCargoKind.MATERIALS -> language.pick("Building materials", "建材", "建材")
    }

    private fun titleJoin(prefix: String, subject: String, language: AdvisorLanguage): String =
        language.pick("$prefix: $subject", "$prefix：$subject", "$prefix：$subject")

    /** Verbatim trilingual region names from `IndustryFreightChainSpec.swift`, `JapanCorridorAnnouncementSpec.swift:929-933`, and `Japanese_D_K.swift:877`. */
    fun regionDisplayName(region: RegionID, language: AdvisorLanguage): String = when (region) {
        RegionID.TAIWAN -> language.pick("Taiwan", "台灣", "台湾")
        RegionID.HONG_KONG -> language.pick("Hong Kong", "香港", "香港")
        RegionID.ROVANIEMI -> language.pick("Rovaniemi", "羅瓦涅米", "ロヴァニエミ")
        RegionID.FUKUOKA -> language.pick("Kyushu and Yamaguchi area", "九州與山口地區", "九州・山口地方")
        RegionID.JP_KANSAI -> language.pick("Kansai area", "關西地區", "関西地方")
        RegionID.JP_NAGOYA -> language.pick("Tokai area", "東海地區", "東海地方")
        RegionID.JP_TOKYO -> language.pick("Tokyo area", "首都圈", "首都圏")
        RegionID.JP_SANYO -> language.pick("Sanyo area", "山陽地區", "山陽地方")
        RegionID.JP_HOKURIKU -> language.pick("Hokuriku", "北陸", "北陸")
    }

    // endregion
}

// endregion
