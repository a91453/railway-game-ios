package io.github.a91453.railwaygame

/*
 * Decision 2090: the Android copy of iOS's decisions 1654 and 1796
 * (Sources/GamePresentation/TrainAppearanceOverrideSpec.swift), the pure values
 * of the "real train appearance" picker: which appearance a player-built line
 * may wear, the catalogue of 55 appearances across the four launch regions, the
 * gate verdicts and their words, and the versioned preference record
 * (line → appearance) that lives beside a save, never in it.
 *
 * - The game's rules and save format are untouched: overrides are kept only in
 *   the presentation layer's preferences.
 * - A free single-region player may put a real line's trains, once that line is
 *   bought in this world, on their own lines in the same region.
 * - "Unlock All Maps" (paid, family-shared, legacy free access or an inactive
 *   paywall) opens every compatible appearance on any map, with no purchase of
 *   the real line in each world.
 * - Losing the unlock falls back to the default at display time and never
 *   deletes the stored choice, so getting it back restores every override.
 * - Every title, prompt, id and key is free of operators' and makers' marks.
 *
 * Names are Swift's. Where iOS has a type Android already has, it is used:
 * [IapRegion] for `IAPRegion`, [IapProductKind] for `IAPProductKind`,
 * [AdvisorLanguage] for `DisplayLanguage`, [IapEntitlementSnapshot] and
 * [PlayRegionAccess] for the entitlement bridges. A line id is Swift's
 * `LineID.rawValue` as a [Long]. Swift's `TrainType` is the code and family of
 * [TrainAppearanceTrainType]. The StoreKit coordinator and family-revocation
 * bridges read the few fields they need through [TrainAppearanceCoordinatorView]
 * and [TrainAppearanceFamilyRevocationView]. Swift's mutating preference methods
 * return a new [TrainAppearancePreferenceSnapshot] here.
 * TrainAppearanceOverrideEngineTest reads the Swift file and holds the
 * catalogue, every word, constant and case to it, so change the two together.
 */

/** Swift's `trimmingCharacters(in: .whitespacesAndNewlines)`: Unicode spaces, tabs, line and paragraph breaks. */
internal fun trainAppearanceTrimmed(text: String): String {
    fun isSpace(c: Char): Boolean = when (c) {
        '\t', '\n', '\u000B', '\u000C', '\r', '\u0085' -> true
        else -> when (Character.getType(c).toByte()) {
            Character.SPACE_SEPARATOR, Character.LINE_SEPARATOR, Character.PARAGRAPH_SEPARATOR -> true
            else -> false
        }
    }
    return text.trim(::isSpace)
}

/** Swift's `Int(_:)` of a line key: an optional sign and ASCII digits, nothing else, in range. */
internal fun trainAppearanceLineID(key: String): Long? =
    if (Regex("[+-]?[0-9]+").matches(key)) key.toLongOrNull() else null

/** Trilingual display text embedded in the specs so labels and prompts stay self-contained and auditable. */
internal data class TrainAppearanceLocalizedText(
    val english: String,
    val traditionalChinese: String,
    val japanese: String,
) {
    fun text(language: AdvisorLanguage): String = language.pick(english, traditionalChinese, japanese)

    val allVariants: List<String> get() = listOf(english, traditionalChinese, japanese)
}

/** Neutral propulsion / rolling-stock architecture category for formation metadata. */
internal enum class TrainAppearancePropulsion(val rawValue: String) {
    HIGH_SPEED_EMU("highSpeedEMU"),
    ELECTRIC_MULTIPLE_UNIT("electricMultipleUnit"),
    DIESEL_RAILCAR("dieselRailcar"),
    AUTOMATED_GUIDEWAY("automatedGuideway"),
    STRADDLE_MONORAIL("straddleMonorail"),
    STREET_TRAM("streetTram"),
    MOUNTAIN_NARROW_GAUGE("mountainNarrowGauge"),
    ;

    fun label(language: AdvisorLanguage): String = when (this) {
        HIGH_SPEED_EMU -> TrainAppearanceLocalizedText("High-Speed EMU", "高速電聯車", "高速電車")
        ELECTRIC_MULTIPLE_UNIT -> TrainAppearanceLocalizedText("Electric Multiple Unit", "電聯車", "電車")
        DIESEL_RAILCAR -> TrainAppearanceLocalizedText("Diesel Railcar", "柴油客車", "気動車")
        AUTOMATED_GUIDEWAY -> TrainAppearanceLocalizedText("Automated Guideway", "中運量自動導軌列車", "自動案内軌条列車")
        STRADDLE_MONORAIL -> TrainAppearanceLocalizedText("Straddle Monorail", "跨座式單軌電車", "跨座式モノレール")
        STREET_TRAM -> TrainAppearanceLocalizedText("Light Rail / Street Tram", "輕軌／路面電車", "ライトレール・路面電車")
        MOUNTAIN_NARROW_GAUGE -> TrainAppearanceLocalizedText("Narrow-Gauge Mountain Train", "窄軌登山列車", "狭軌登山列車")
    }.text(language)
}

/** Neutral technical formation metadata displayed in the appearance picker; the counts are clamped as Swift's init does. */
internal class TrainAppearanceFormation(
    standardCarCount: Int,
    minCars: Int = 1,
    maxCars: Int? = null,
    gaugeMillimeters: Int,
    val propulsion: TrainAppearancePropulsion,
) {
    val standardCarCount: Int = maxOf(1, standardCarCount)
    val minCars: Int = maxOf(1, minOf(minCars, this.standardCarCount))
    val maxCars: Int = maxOf(this.standardCarCount, maxCars ?: this.standardCarCount)
    val gaugeMillimeters: Int = maxOf(1, gaugeMillimeters)

    /**
     * Concise, trademark-neutral formation badge text.
     * - Straddle monorails and rubber-tyre automated guideways omit rail gauge.
     * - Articulated street trams / light rail omit raw car count and show a
     *   single-set label alongside the thousands-grouped gauge.
     */
    fun summary(language: AdvisorLanguage): String {
        val unit = propulsion.label(language)
        return when (propulsion) {
            TrainAppearancePropulsion.STRADDLE_MONORAIL, TrainAppearancePropulsion.AUTOMATED_GUIDEWAY -> when (language) {
                AdvisorLanguage.ENGLISH -> "$standardCarCount-car · $unit"
                AdvisorLanguage.TRADITIONAL_CHINESE -> "$standardCarCount 節編組・$unit"
                AdvisorLanguage.JAPANESE -> "${standardCarCount}両編成・$unit"
            }
            TrainAppearancePropulsion.STREET_TRAM -> {
                val gaugeText = formattedGauge(gaugeMillimeters)
                when (language) {
                    AdvisorLanguage.ENGLISH -> "Single Set · $gaugeText · $unit"
                    AdvisorLanguage.TRADITIONAL_CHINESE -> "單組・$gaugeText・$unit"
                    AdvisorLanguage.JAPANESE -> "1編成・$gaugeText・$unit"
                }
            }
            TrainAppearancePropulsion.HIGH_SPEED_EMU, TrainAppearancePropulsion.ELECTRIC_MULTIPLE_UNIT,
            TrainAppearancePropulsion.DIESEL_RAILCAR, TrainAppearancePropulsion.MOUNTAIN_NARROW_GAUGE,
            -> {
                val gaugeText = formattedGauge(gaugeMillimeters)
                when (language) {
                    AdvisorLanguage.ENGLISH -> "$standardCarCount-car · $gaugeText · $unit"
                    AdvisorLanguage.TRADITIONAL_CHINESE -> "$standardCarCount 節編組・$gaugeText・$unit"
                    AdvisorLanguage.JAPANESE -> "${standardCarCount}両編成・$gaugeText・$unit"
                }
            }
        }
    }

    private val fields get() = listOf(standardCarCount, minCars, maxCars, gaugeMillimeters, propulsion)

    override fun equals(other: Any?): Boolean = other is TrainAppearanceFormation && other.fields == fields

    override fun hashCode(): Int = fields.hashCode()

    override fun toString(): String = "TrainAppearanceFormation($fields)"

    companion object {
        /** An integer gauge with ASCII thousands commas (`1435` → `"1,435 mm"`, `762` → `"762 mm"`), independent of locale. */
        fun formattedGauge(millimeters: Int): String {
            val digits = maxOf(0, millimeters).toString()
            val grouped = StringBuilder()
            digits.forEachIndexed { index, ch ->
                val remaining = digits.length - index
                if (index > 0 && remaining % 3 == 0) grouped.append(',')
                grouped.append(ch)
            }
            return "$grouped mm"
        }
    }
}

/** GameCore's `TrainFamily`: the catalogue's tabs (decision 224). */
internal enum class TrainAppearanceTrainFamily { METRO, RAILWAY, HIGH_SPEED, SPECIAL }

/** A train type as the picker reads it: GameCore's `TrainType` code (what saves store) and family. */
internal data class TrainAppearanceTrainType(val code: String, val family: TrainAppearanceTrainFamily) {
    companion object {
        /** GameCore's `TrainType.monorail`. */
        val MONORAIL = TrainAppearanceTrainType("MONORAIL", TrainAppearanceTrainFamily.SPECIAL)

        /** GameCore's `TrainType.alishan`. */
        val ALISHAN = TrainAppearanceTrainType("ALISHAN", TrainAppearanceTrainFamily.RAILWAY)
    }
}

/** Codable bridge over GameCore's `TrainFamily` plus the standard untyped car. */
internal enum class TrainAppearanceTrainClass(val rawValue: String, val order: Int) {
    METRO("metro", 0),
    RAILWAY("railway", 1),
    HIGH_SPEED("highSpeed", 2),
    SPECIAL("special", 3),
    STANDARD_CAR("standardCar", 4),
    ;

    companion object {
        fun of(family: TrainAppearanceTrainFamily): TrainAppearanceTrainClass = when (family) {
            TrainAppearanceTrainFamily.METRO -> METRO
            TrainAppearanceTrainFamily.RAILWAY -> RAILWAY
            TrainAppearanceTrainFamily.HIGH_SPEED -> HIGH_SPEED
            TrainAppearanceTrainFamily.SPECIAL -> SPECIAL
        }

        fun of(trainType: TrainAppearanceTrainType?): TrainAppearanceTrainClass =
            if (trainType != null) of(trainType.family) else STANDARD_CAR
    }
}

/** Pure-value description of a service line evaluated by the appearance picker. */
internal data class TrainAppearanceLineTarget(
    val lineID: Long,
    /** Launch real-world region of the active map (`null` on Rovaniemi or sandbox). */
    val region: IapRegion?,
    /** `true` for player-built lines; `false` for bought real lines, which keep their own stock. */
    val isCustomLine: Boolean = true,
    val isFreightLine: Boolean = false,
    val trainClass: TrainAppearanceTrainClass = TrainAppearanceTrainClass.STANDARD_CAR,
    /** Optional `TrainType` code (`null` for standard untyped cars). */
    val trainTypeCode: String? = null,
) {
    companion object {
        /** Swift's `init(lineID:region:isCustomLine:isFreightLine:trainType:)`. */
        fun of(
            lineID: Long,
            region: IapRegion?,
            isCustomLine: Boolean = true,
            isFreightLine: Boolean = false,
            trainType: TrainAppearanceTrainType?,
        ) = TrainAppearanceLineTarget(
            lineID, region, isCustomLine, isFreightLine, TrainAppearanceTrainClass.of(trainType), trainType?.code,
        )
    }
}

/** Which custom lines and train classes may wear a real-line appearance; the lists are deduplicated and sorted. */
internal class TrainAppearanceCompatibilityRule(
    allowedClasses: List<TrainAppearanceTrainClass>,
    allowedTrainTypeCodes: List<String> = emptyList(),
    /** Passenger train appearances never apply to freight lines. */
    val allowsFreightLine: Boolean = false,
    /** Picker applies to custom lines; bought real lines keep their own stock, but the forest railway's (decision 2450). */
    val allowsAcquiredRealLineOverride: Boolean = false,
) {
    /** Allowed train classes in canonical order. */
    val allowedClasses: List<TrainAppearanceTrainClass> = allowedClasses.toSet().sortedBy { it.order }

    /** When non-empty, only lines whose `trainTypeCode` appears here qualify. */
    val allowedTrainTypeCodes: List<String> = allowedTrainTypeCodes.toSet().sorted()

    fun isCompatible(target: TrainAppearanceLineTarget): Boolean {
        if (target.isFreightLine && !allowsFreightLine) return false
        if (!target.isCustomLine && !allowsAcquiredRealLineOverride) return false
        if (allowedTrainTypeCodes.isNotEmpty()) {
            val code = target.trainTypeCode ?: return false
            return code in allowedTrainTypeCodes
        }
        return target.trainClass in allowedClasses
    }

    fun isCompatible(trainType: TrainAppearanceTrainType?, isFreightLine: Boolean = false, isCustomLine: Boolean = true): Boolean =
        isCompatible(TrainAppearanceLineTarget.of(0, null, isCustomLine, isFreightLine, trainType))

    private val fields get() = listOf(allowedClasses, allowedTrainTypeCodes, allowsFreightLine, allowsAcquiredRealLineOverride)

    override fun equals(other: Any?): Boolean = other is TrainAppearanceCompatibilityRule && other.fields == fields

    override fun hashCode(): Int = fields.hashCode()

    override fun toString(): String = "TrainAppearanceCompatibilityRule($fields)"

    companion object {
        val HIGH_SPEED_ONLY = TrainAppearanceCompatibilityRule(listOf(TrainAppearanceTrainClass.HIGH_SPEED))
        val METRO_AND_LIGHT_RAIL = TrainAppearanceCompatibilityRule(
            listOf(TrainAppearanceTrainClass.METRO, TrainAppearanceTrainClass.STANDARD_CAR),
        )
        val RAILWAY_ONLY = TrainAppearanceCompatibilityRule(
            listOf(TrainAppearanceTrainClass.RAILWAY, TrainAppearanceTrainClass.STANDARD_CAR),
        )
        val COMMUTER_RAIL_OR_METRO = TrainAppearanceCompatibilityRule(
            listOf(TrainAppearanceTrainClass.METRO, TrainAppearanceTrainClass.RAILWAY, TrainAppearanceTrainClass.STANDARD_CAR),
        )
        val MONORAIL_ONLY = TrainAppearanceCompatibilityRule(
            listOf(TrainAppearanceTrainClass.SPECIAL), listOf(TrainAppearanceTrainType.MONORAIL.code),
        )
        /** Decision 2450: the forest railway's two trains, on a line laid by hand or on the railway itself once bought. */
        val MOUNTAIN_NARROW_GAUGE_ONLY = TrainAppearanceCompatibilityRule(
            listOf(TrainAppearanceTrainClass.RAILWAY), listOf(TrainAppearanceTrainType.ALISHAN.code),
            allowsAcquiredRealLineOverride = true,
        )
    }
}

/** One real-line train appearance option in the picker. */
internal data class TrainAppearanceOption(
    /** Stable, trademark-neutral appearance identifier persisted in preferences. */
    val id: String,
    /** Launch map region this real-line appearance belongs to. */
    val region: IapRegion,
    /** Primary real line (GameCore's `LineAcquisition.realLine`, e.g. `"tra:PINGXI"`). */
    val sourceRealLineID: String,
    /** Other same-region real lines running the same stock that also unlock it when bought. */
    val alternateSourceRealLineIDs: List<String> = emptyList(),
    /** Key of the 3D map's train set (iOS `Map3DTrainSet` / `RealLineStock`, e.g. `"highSpeed"`). */
    val trainSetKey: String,
    /** Trademark-neutral display name in EN / ZH-Hant / JA. */
    val title: TrainAppearanceLocalizedText,
    /** Neutral technical formation metadata. */
    val formation: TrainAppearanceFormation,
    /** Target line and train-class compatibility rule. */
    val compatibility: TrainAppearanceCompatibilityRule,
    /** Neutral UI / localization identifier key. */
    val displayKey: String = "trainAppearance.$id",
) {
    /** Primary plus alternate source real-line IDs in deterministic order. */
    val allSourceRealLineIDs: List<String>
        get() {
            val result = mutableListOf(sourceRealLineID)
            for (alternate in alternateSourceRealLineIDs) if (alternate !in result) result += alternate
            return result
        }

    /** Whether buying any of this option's real lines satisfies acquisition gating. */
    fun isUnlocked(acquiredRealLineIDs: Set<String>): Boolean = allSourceRealLineIDs.any { it in acquiredRealLineIDs }

    fun displayName(language: AdvisorLanguage): String = title.text(language)

    fun formationSummary(language: AdvisorLanguage): String = formation.summary(language)
}

/** Swift's `AppStoreEffectiveUnlockOrigin`. */
internal enum class TrainAppearanceUnlockOrigin(val rawValue: String) {
    PURCHASED("purchased"),
    FAMILY_SHARED("familyShared"),
    LEGACY_FREE_ACCESS("legacyFreeAccess"),
    LOCKED("locked"),
}

/** What the entitlement bridge reads of the store coordinator's snapshot (Swift `IAPCoordinatorSnapshot`). */
internal data class TrainAppearanceCoordinatorView(
    val isPaywallActive: Boolean,
    val unlockOrigin: TrainAppearanceUnlockOrigin,
    val regions: List<PlayRegionAccess>,
    val starterRegion: IapRegion?,
    val revokedRegions: List<IapRegion>,
)

/** Swift's `StoreKitFamilyRevocationOrigin`. */
internal enum class TrainAppearanceFamilyOrigin(val rawValue: String) {
    BUNDLE_ALL_REGIONS("bundleAllRegions"),
    FAMILY_SHARED("familyShared"),
    PROMO_OR_TEST_FLIGHT("promoOrTestFlight"),
    FREE_STARTER_PICK("freeStarterPick"),
}

/** Swift's `StoreKitFamilyRevocationRegionStatus`. */
internal enum class TrainAppearanceFamilyRegionStatus(val rawValue: String) {
    PLAYABLE("playable"),
    EXISTING_SAVE_PLAYABLE_NEW_GAME_LOCKED("existingSavePlayableNewGameLocked"),
    LOCKED("locked"),
}

/** One region of the family-revocation snapshot (Swift `StoreKitFamilyRevocationRegionState`). */
internal data class TrainAppearanceFamilyRegionState(
    val region: IapRegion,
    val status: TrainAppearanceFamilyRegionStatus,
    val origins: List<TrainAppearanceFamilyOrigin>,
)

/** What the entitlement bridge reads of Swift's `StoreKitFamilyRevocationSnapshot`. */
internal data class TrainAppearanceFamilyRevocationView(
    val regions: List<TrainAppearanceFamilyRegionState>,
    val pickHolder: IapRegion?,
    /** How many revoked records it holds. */
    val revokedCount: Int,
) {
    fun state(region: IapRegion): TrainAppearanceFamilyRegionState? = regions.firstOrNull { it.region == region }
}

/** Pure-value entitlement view consumed by [TrainAppearanceOverrideEngine]. */
internal class TrainAppearanceEntitlementContext(
    /**
     * `true` when "Unlock All Maps" (paid, active Family Sharing, verified legacy
     * free access, or inactive paywall) unlocks all compatible appearances
     * across maps without per-world acquisition gating.
     */
    val allRegionsBundleActive: Boolean,
    entitledRegions: List<IapRegion>,
    /** The player's free starter region, if resolved. */
    val starterRegion: IapRegion? = null,
    /** `true` if a paid/family entitlement revocation is recorded on the ledger. */
    val hasRevocation: Boolean = false,
) {
    /** Currently entitled launch regions, in [IapRegion] order (all of them with the unlock). */
    val entitledRegions: List<IapRegion> = run {
        val unique = (if (allRegionsBundleActive) IapRegion.entries else entitledRegions).toSet()
        IapRegion.entries.filter { it in unique }
    }

    fun entitles(region: IapRegion): Boolean = allRegionsBundleActive || region in entitledRegions

    private val fields get() = listOf(allRegionsBundleActive, entitledRegions, starterRegion, hasRevocation)

    override fun equals(other: Any?): Boolean = other is TrainAppearanceEntitlementContext && other.fields == fields

    override fun hashCode(): Int = fields.hashCode()

    override fun toString(): String = "TrainAppearanceEntitlementContext($fields)"

    companion object {
        fun freeStarter(region: IapRegion, hasRevocation: Boolean = false) =
            TrainAppearanceEntitlementContext(false, listOf(region), region, hasRevocation)

        fun allRegionsUnlocked(starterRegion: IapRegion? = null) =
            TrainAppearanceEntitlementContext(true, IapRegion.entries, starterRegion, false)

        val UNSELECTED_FIRST_LAUNCH = TrainAppearanceEntitlementContext(false, emptyList(), null, false)

        /**
         * Swift's `init(coordinator:)`. With the paywall inactive, or the unlock
         * purchased, family-shared or legacy free access, all regions are open
         * and regions mix. Otherwise only regions that can start a new game
         * count: a region whose existing saves stay open after a refund does
         * not, so its overrides fall back without being erased.
         */
        fun fromCoordinator(snapshot: TrainAppearanceCoordinatorView): TrainAppearanceEntitlementContext {
            val grantsAllRegions = !snapshot.isPaywallActive || when (snapshot.unlockOrigin) {
                TrainAppearanceUnlockOrigin.PURCHASED, TrainAppearanceUnlockOrigin.FAMILY_SHARED,
                TrainAppearanceUnlockOrigin.LEGACY_FREE_ACCESS,
                -> true
                TrainAppearanceUnlockOrigin.LOCKED -> false
            }
            val entitled = if (grantsAllRegions) IapRegion.entries else snapshot.regions.filter { it.canStartNewGame }.map { it.region }
            return TrainAppearanceEntitlementContext(
                grantsAllRegions, entitled, snapshot.starterRegion, snapshot.revokedRegions.isNotEmpty(),
            )
        }

        /** Swift's `init(snapshot:)` of decisions 1522 / 1649. */
        fun fromSnapshot(snapshot: IapEntitlementSnapshot) = TrainAppearanceEntitlementContext(
            snapshot.bundleActive, snapshot.ownedRegions, snapshot.starterRegion, snapshot.revokedProducts.isNotEmpty(),
        )

        /** Swift's `init(familyRevocationSnapshot:)` of decisions 1569 / 1649. */
        fun fromFamilyRevocation(snapshot: TrainAppearanceFamilyRevocationView): TrainAppearanceEntitlementContext {
            val playable = snapshot.regions.filter { it.status == TrainAppearanceFamilyRegionStatus.PLAYABLE }.map { it.region }
            val allRegionsActive = IapRegion.entries.all { region ->
                val state = snapshot.state(region)
                state != null && state.status == TrainAppearanceFamilyRegionStatus.PLAYABLE && state.origins.any {
                    it == TrainAppearanceFamilyOrigin.BUNDLE_ALL_REGIONS || it == TrainAppearanceFamilyOrigin.FAMILY_SHARED ||
                        it == TrainAppearanceFamilyOrigin.PROMO_OR_TEST_FLIGHT
                }
            }
            return TrainAppearanceEntitlementContext(allRegionsActive, playable, snapshot.pickHolder, snapshot.revokedCount > 0)
        }
    }
}

/** Gate verdict when evaluating, applying, or resolving a real-train appearance override on a custom line. */
internal enum class TrainAppearanceGateVerdict(val rawValue: String) {
    /** Allowed within the player's entitled region (free starter or full bundle). */
    ALLOWED_SAME_REGION("allowedSameRegion"),

    /** Allowed across regions because "Unlock All Maps" is active. */
    ALLOWED_CROSS_REGION_MIX("allowedCrossRegionMix"),

    /** Locked: requires the single non-consumable "Unlock All Maps". */
    LOCKED_REQUIRES_ALL_REGIONS_BUNDLE("lockedRequiresAllRegionsBundle"),

    /** Locked: the source real line has not been bought in this world yet. */
    LOCKED_REQUIRES_REAL_LINE_ACQUISITION("lockedRequiresRealLineAcquisition"),

    /** Locked: incompatible with this line's train class, freight status, or non-custom status. */
    LOCKED_INCOMPATIBLE_LINE_OR_TRAIN_TYPE("lockedIncompatibleLineOrTrainType"),

    /** A stored override fell back to the default after a revocation, a missing purchase, or a retired id. */
    FALLBACK_TO_SYSTEM_DEFAULT_AFTER_REVOCATION("fallbackToSystemDefaultAfterRevocation"),
    ;

    val isAllowed: Boolean get() = this == ALLOWED_SAME_REGION || this == ALLOWED_CROSS_REGION_MIX

    val isLocked: Boolean
        get() = when (this) {
            LOCKED_REQUIRES_ALL_REGIONS_BUNDLE, LOCKED_REQUIRES_REAL_LINE_ACQUISITION, LOCKED_INCOMPATIBLE_LINE_OR_TRAIN_TYPE -> true
            ALLOWED_SAME_REGION, ALLOWED_CROSS_REGION_MIX, FALLBACK_TO_SYSTEM_DEFAULT_AFTER_REVOCATION -> false
        }

    val isFallback: Boolean get() = this == FALLBACK_TO_SYSTEM_DEFAULT_AFTER_REVOCATION

    /** Only cross-region locks surface the single non-consumable bundle upsell. */
    val upsellProductKind: IapProductKind?
        get() = if (this == LOCKED_REQUIRES_ALL_REGIONS_BUNDLE) IapProductKind.ALL_REGIONS_BUNDLE else null

    /** Trademark-neutral, player-facing explanation for badges and sheets. */
    fun message(language: AdvisorLanguage): String = when (this) {
        ALLOWED_SAME_REGION -> TrainAppearanceLocalizedText(
            "Available for your custom lines in this region.",
            "可套用於這個地區的自建路線。",
            "この地域の自前路線で使えます。",
        )
        ALLOWED_CROSS_REGION_MIX -> TrainAppearanceLocalizedText(
            "Available on any map with Unlock All Maps.",
            "已啟用「全地圖解鎖」，可用於任何地圖。",
            "「全地図解放」により、どのマップでも使えます。",
        )
        LOCKED_REQUIRES_ALL_REGIONS_BUNDLE -> TrainAppearanceLocalizedText(
            "With Unlock All Maps, you can use this appearance on any map.",
            "購買「全地圖解鎖」後，即可在任何地圖使用這個列車外觀。",
            "「全地図解放」を購入すると、どのマップでもこの車両外観を使えます。",
        )
        LOCKED_REQUIRES_REAL_LINE_ACQUISITION -> TrainAppearanceLocalizedText(
            "Buy the matching real line on this map to use this appearance.",
            "在這張地圖買下對應的真實路線後就能使用這個外觀。",
            "このマップで対応する実在路線を買収すると使えます。",
        )
        LOCKED_INCOMPATIBLE_LINE_OR_TRAIN_TYPE -> TrainAppearanceLocalizedText(
            "This line's trains cannot use this appearance.",
            "這條路線的車種無法使用這個列車外觀。",
            "この路線の車種ではこの車両外観を使えません。",
        )
        FALLBACK_TO_SYSTEM_DEFAULT_AFTER_REVOCATION -> TrainAppearanceLocalizedText(
            "Showing the default appearance for this line.",
            "目前顯示這條路線的預設外觀。",
            "現在は、この路線の標準外観を表示しています。",
        )
    }.text(language)
}

/** Why a stored preference fell back to the default appearance. */
internal enum class TrainAppearanceFallbackReason(val rawValue: String) {
    UNKNOWN_OR_RETIRED_APPEARANCE_ID("unknownOrRetiredAppearanceID"),
    ENTITLEMENT_REVOKED_OR_DOWNGRADED("entitlementRevokedOrDowngraded"),
    CROSS_REGION_REQUIRES_ALL_REGIONS_BUNDLE("crossRegionRequiresAllRegionsBundle"),
    SOURCE_REAL_LINE_NOT_ACQUIRED("sourceRealLineNotAcquired"),
    INCOMPATIBLE_LINE_OR_TRAIN_TYPE("incompatibleLineOrTrainType"),
    LINE_NOT_FOUND("lineNotFound"),
    INVALID_LINE_KEY("invalidLineKey"),
}

/**
 * The versioned preference record (line → appearance), kept beside a save and
 * never in it. Keys and values are trimmed and blank ones dropped, as Swift's
 * init does; Swift's mutating methods return a new record here.
 */
internal class TrainAppearancePreferenceSnapshot(
    /** Schema version written into serialized payloads to guard future upgrades. */
    val schemaVersion: Long = CURRENT_SCHEMA_VERSION,
    overridesByLineKey: Map<String, String> = emptyMap(),
) {
    /** The decimal line id → [TrainAppearanceOption.id]. */
    val overridesByLineKey: Map<String, String> = buildMap {
        for ((rawKey, rawValue) in overridesByLineKey) {
            val key = trainAppearanceTrimmed(rawKey)
            val value = trainAppearanceTrimmed(rawValue)
            if (key.isEmpty() || value.isEmpty()) continue
            put(key, value)
        }
    }

    val isEmpty: Boolean get() = overridesByLineKey.isEmpty()
    val count: Int get() = overridesByLineKey.size

    /** Typed view of the valid integer keys. */
    val overridesByLineID: Map<Long, String>
        get() = buildMap {
            for ((key, value) in overridesByLineKey) {
                val raw = trainAppearanceLineID(key) ?: continue
                put(raw, value)
            }
        }

    operator fun get(lineID: Long): String? = overridesByLineKey[lineID.toString()]

    fun overrideID(lineID: Long): String? = overridesByLineKey[lineID.toString()]

    /** Swift's `setOverride(_:for:)`: `null` or a blank id clears. */
    fun settingOverride(appearanceID: String?, lineID: Long): TrainAppearancePreferenceSnapshot {
        val key = lineID.toString()
        val updated = overridesByLineKey.toMutableMap()
        val trimmed = appearanceID?.let(::trainAppearanceTrimmed)
        if (trimmed.isNullOrEmpty()) updated.remove(key) else updated[key] = trimmed
        return TrainAppearancePreferenceSnapshot(schemaVersion, updated)
    }

    fun clearingOverride(lineID: Long): TrainAppearancePreferenceSnapshot =
        TrainAppearancePreferenceSnapshot(schemaVersion, overridesByLineKey - lineID.toString())

    fun clearingAll(): TrainAppearancePreferenceSnapshot = TrainAppearancePreferenceSnapshot(schemaVersion, emptyMap())

    override fun equals(other: Any?): Boolean =
        other is TrainAppearancePreferenceSnapshot && other.schemaVersion == schemaVersion && other.overridesByLineKey == overridesByLineKey

    override fun hashCode(): Int = 31 * schemaVersion.hashCode() + overridesByLineKey.hashCode()

    override fun toString(): String = "TrainAppearancePreferenceSnapshot(v$schemaVersion, ${overridesByLineKey.toSortedMap()})"

    companion object {
        const val CURRENT_SCHEMA_VERSION: Long = 1

        val EMPTY = TrainAppearancePreferenceSnapshot()

        /** Swift's `init(schemaVersion:overrides:)`. */
        fun of(overrides: Map<Long, String>, schemaVersion: Long = CURRENT_SCHEMA_VERSION) = TrainAppearancePreferenceSnapshot(
            schemaVersion,
            buildMap {
                for ((lineID, appearanceID) in overrides) {
                    val trimmed = trainAppearanceTrimmed(appearanceID)
                    if (trimmed.isNotEmpty()) put(lineID.toString(), trimmed)
                }
            },
        )
    }
}

/** Outcome of decoding or loading a [TrainAppearancePreferenceSnapshot]. */
internal sealed interface TrainAppearancePreferenceLoadStatus {
    data object Loaded : TrainAppearancePreferenceLoadStatus

    data object Empty : TrainAppearancePreferenceLoadStatus

    data object RecoveredCorruptPayload : TrainAppearancePreferenceLoadStatus

    /** Older or invalid schema version (below the current one) recovered to empty. */
    data class RecoveredUnsupportedSchemaVersion(val version: Long) : TrainAppearancePreferenceLoadStatus

    /** Newer schema version kept read-only so this build renders defaults without overwriting newer data. */
    data class UnsupportedFutureSchemaVersion(val version: Long) : TrainAppearancePreferenceLoadStatus
}

/** Decoded snapshot paired with recovery and write-protection metadata. */
internal class TrainAppearancePreferenceLoadResult(
    val snapshot: TrainAppearancePreferenceSnapshot,
    val status: TrainAppearancePreferenceLoadStatus,
    /** The raw bytes, kept when [isReadOnly] (future schema) so newer payloads are never lost or overwritten. */
    val rawPayloadData: ByteArray? = null,
) {
    /** `true` for an unsupported future schema version, which this build must not overwrite or clear. */
    val isReadOnly: Boolean get() = status is TrainAppearancePreferenceLoadStatus.UnsupportedFutureSchemaVersion

    val allowsWriteBack: Boolean get() = !isReadOnly

    val didRecoverWithFallback: Boolean
        get() = status is TrainAppearancePreferenceLoadStatus.RecoveredCorruptPayload ||
            status is TrainAppearancePreferenceLoadStatus.RecoveredUnsupportedSchemaVersion

    override fun equals(other: Any?): Boolean {
        if (other !is TrainAppearancePreferenceLoadResult || other.snapshot != snapshot || other.status != status) return false
        val mine = rawPayloadData
        val theirs = other.rawPayloadData
        return if (mine == null || theirs == null) mine == null && theirs == null else mine.contentEquals(theirs)
    }

    override fun hashCode(): Int = (snapshot.hashCode() * 31 + status.hashCode()) * 31 + (rawPayloadData?.contentHashCode() ?: 0)

    override fun toString(): String = "TrainAppearancePreferenceLoadResult($snapshot, $status, ${rawPayloadData?.size} bytes)"
}

/**
 * The registry of decision 1654: schema constants, trademark guardrail terms,
 * and the built-in four-region real-line appearance catalogue.
 */
internal object TrainAppearanceOverrideRegistry {
    const val DECISION_NUMBER = 1654

    /** Explicit architectural boundary: the game's rules and save format stay untouched. */
    const val TOUCHES_GAME_CORE = false
    val SAVE_FORMAT_VERSION_IMPACTED: Int? = null

    const val PREFERENCES_SCHEMA_VERSION = TrainAppearancePreferenceSnapshot.CURRENT_SCHEMA_VERSION

    /** Versioned storage key prefix to prevent cross-version corruption. */
    const val USER_DEFAULTS_KEY_PREFIX = "alongtheline.presentation.trainAppearanceOverrides.v1."
    const val DEFAULT_STORAGE_KEY = "default"

    fun userDefaultsKey(storageKey: String = DEFAULT_STORAGE_KEY): String {
        val trimmed = trainAppearanceTrimmed(storageKey)
        return USER_DEFAULTS_KEY_PREFIX + trimmed.ifEmpty { DEFAULT_STORAGE_KEY }
    }

    /** Only the single non-consumable bundle is sold (IAP-0 1A). */
    val STORE_PRODUCT_KIND = IapProductKind.ALL_REGIONS_BUNDLE

    val STORE_PRODUCT_TITLE = TrainAppearanceLocalizedText("Unlock All Maps", "全地圖解鎖", "全地図解放")

    val DEFAULT_APPEARANCE_TITLE = TrainAppearanceLocalizedText("System Default", "系統預設外觀", "システム標準外観")

    val PICKER_SECTION_TITLE = TrainAppearanceLocalizedText("Train Appearance", "列車外觀", "車両外観")

    /**
     * Multi-character operator, service brand, maker product and entertainment
     * marks forbidden in product titles, lock prompts, display keys, appearance
     * IDs and catalogue labels (3A + 5A, decision 1110 §7).
     */
    val FORBIDDEN_TRADEMARK_SUBSTRINGS: List<String> = listOf(
        // Taiwan operators & branded train services
        "taiwan railway", "taiwan railways", "taiwan high speed rail", "thsr",
        "taipei metro", "new taipei metro", "trtc", "kaohsiung metro", "krtc",
        "taichung metro", "tmrt", "taoyuan metro", "taoyuan airport mrt", "tymc",
        "alishan forest railway",
        "tze-chiang", "chu-kuang", "puyuma", "taroko", "formosa star", "ming-ri",
        "blue train", "hai-feng", "shan-lan", "midsummer formosa",
        "台鐵", "臺鐵", "台灣鐵路", "臺灣鐵路", "台灣高鐵", "臺灣高鐵", "台高鐵", "台湾高鉄",
        "北捷", "台北捷運", "臺北捷運", "高捷", "高雄捷運", "中捷", "台中捷運", "臺中捷運",
        "桃捷", "桃園捷運", "新北捷運", "機場捷運", "阿里山林鐵", "阿里山森林鉄道", "林鐵處",
        "台北mrt", "新北mrt", "台中mrt", "高雄mrt", "桃園空港mrt",
        "自強", "莒光", "普悠瑪", "太魯閣", "環島之星", "鳴日", "藍皮解憂",
        "海風號", "海風号", "山嵐號", "山嵐号", "仲夏寶島", "仲夏宝島",
        // Hong Kong operators, branded services & entertainment brands
        "mtr corporation", "hong kong mtr", "peak tram",
        "disney", "disneyland", "sanrio",
        "港鐵", "香港鐵路", "機場快綫", "機場快線", "山頂纜車", "迪士尼",
        "エアポート・エクスプレス", "ピークトラム", "ディズニー",
        // Japan operators (JR, Kansai, Kyushu, Tokyo, Nagoya) & trademarked train service brands
        "jr east", "jr west", "jr central", "jr kyushu", "jr shikoku", "jr hokkaido", "jr group",
        "hankyu", "hanshin", "kintetsu", "keihan", "nankai", "meitetsu",
        "osaka metro", "kita-osaka", "kyoto municipal subway", "fukuoka subway",
        "kagoshima city tram", "kumamoto city tram", "nagasaki electric tramway",
        "nishi-nippon railroad", "nishitetsu",
        "keio", "odakyu", "tokyu", "tokyo metro", "toei", "seibu", "tobu", "keisei", "sotetsu",
        "keikyu", "tokyo monorail", "yurikamome", "rinkai", "aonami",
        "nagoya municipal", "nagoya city transportation",
        "rapi:t", "hinotori", "haruka", "kamome", "sonic", "aso boy",
        "yufuin no mori", "ibusuki no tamatebako", "36 plus 3", "seven stars",
        "mu-sky", "μsky", "urban network",
        "jr九州", "jr西日本", "jr東海", "jr東日本", "jr四国", "jr四國", "jr北海道",
        "阪急", "阪神", "近鐵", "近鉄", "京阪", "南海", "名鐵", "名鉄",
        "大阪地鐵", "大阪メトロ", "北大阪急行", "京都市營", "京都市営",
        "福岡市地鐵", "福岡市地下鉄", "鹿兒島市電", "鹿児島市電", "熊本市電",
        "長崎電氣軌道", "長崎電気軌道", "西日本鐵道", "西日本鉄道", "西鐵", "西鉄",
        "京王", "小田急", "東急", "東京地下鐵", "東京メトロ", "都營", "都営",
        "西武", "東武", "京成", "相鐵", "相鉄", "京急",
        "名古屋市營", "名古屋市営", "あおなみ", "青波",
        "火之鳥", "指宿之玉手箱", "由布院之森",
        "かもめ", "ソニック", "あそぼーい", "ゆふいんの森", "たまて箱", "ななつ星",
        "ミュースカイ", "はるか", "ひのとり", "ラピート",
        // Rolling-stock manufacturer product trademarks
        "citadis", "urbos",
    )

    /** Short ASCII operator acronyms checked with ASCII letter boundaries so "train" or "tram" never match. */
    val FORBIDDEN_TRADEMARK_ACRONYMS: List<String> = listOf("tra", "mtr", "jr", "kcr")

    private fun option(
        id: String,
        region: IapRegion,
        source: String,
        alternates: List<String> = emptyList(),
        key: String,
        title: TrainAppearanceLocalizedText,
        cars: Int,
        minCars: Int,
        maxCars: Int,
        gauge: Int,
        propulsion: TrainAppearancePropulsion,
        compatibility: TrainAppearanceCompatibilityRule,
    ) = TrainAppearanceOption(
        id = id, region = region, sourceRealLineID = source, alternateSourceRealLineIDs = alternates,
        trainSetKey = key, title = title,
        formation = TrainAppearanceFormation(cars, minCars, maxCars, gauge, propulsion),
        compatibility = compatibility,
    )

    private val TW = IapRegion.TAIWAN
    private val HK = IapRegion.HONG_KONG
    private val KY = IapRegion.KYUSHU_YAMAGUCHI
    private val KS = IapRegion.KANSAI
    private val HSR = TrainAppearancePropulsion.HIGH_SPEED_EMU
    private val EMU = TrainAppearancePropulsion.ELECTRIC_MULTIPLE_UNIT
    private val DMU = TrainAppearancePropulsion.DIESEL_RAILCAR
    private val TRAM = TrainAppearancePropulsion.STREET_TRAM

    private fun t(english: String, traditionalChinese: String, japanese: String) =
        TrainAppearanceLocalizedText(english, traditionalChinese, japanese)

    /**
     * The curated real-line appearance catalogue across the four launch
     * regions. Every source real line is a `LineAcquisition.realLine` and every
     * set key one of the 3D map's train sets; the symbolic Swift names are
     * written out here and held to Swift by the test.
     */
    val CATALOG: List<TrainAppearanceOption> = listOf(
        // Taiwan
        option("tw.hsr.700t", TW, "thsr_sched:THSR", key = "highSpeed",
            title = t("700T High-Speed Set", "700T 高速列車", "700T 高速列車"),
            cars = 12, minCars = 6, maxCars = 12, gauge = 1435, propulsion = HSR,
            compatibility = TrainAppearanceCompatibilityRule.HIGH_SPEED_ONLY),
        option("tw.commuter.emu800", TW, "tra:LIUJIA",
            listOf("tra:SHALUN", "tra:宜蘭線", "tra:北迴線", "tra:臺東線", "tra:南迴線", "tra:屏東線"), key = "emu800",
            title = t("EMU800 Commuter Set", "EMU800 通勤電聯車", "EMU800 通勤電車"),
            cars = 8, minCars = 4, maxCars = 10, gauge = 1067, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.COMMUTER_RAIL_OR_METRO),
        option("tw.branch.dr1000", TW, "tra:PINGXI", listOf("tra:JIJI", "tra:NEIWAN", "tra:SHENAO"), key = "dieselRailcar",
            title = t("DR1000 Branch Diesel Railcar", "DR1000 支線柴油客車", "DR1000 支線気動車"),
            cars = 3, minCars = 1, maxCars = 6, gauge = 1067, propulsion = DMU,
            compatibility = TrainAppearanceCompatibilityRule.RAILWAY_ONLY),
        option("tw.metro.c341", TW, "trtc:BL", key = "metroC341",
            title = t("C341 Heavy Metro Set", "C341 高運量都會列車", "C341 高輸送量メトロ"),
            cars = 6, minCars = 3, maxCars = 6, gauge = 1435, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.METRO_AND_LIGHT_RAIL),
        option("tw.metro.c381", TW, "trtc:R", listOf("trtc:G"), key = "metroC381",
            title = t("C381 Heavy Metro Set", "C381 高運量都會列車", "C381 高輸送量メトロ"),
            cars = 6, minCars = 3, maxCars = 6, gauge = 1435, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.METRO_AND_LIGHT_RAIL),
        option("tw.metro.c371", TW, "trtc:R_XBT", listOf("trtc:G_XBT"), key = "metroC371",
            title = t("C371 Branch Metro Set", "C371 支線都會列車", "C371 支線メトロ"),
            cars = 3, minCars = 3, maxCars = 6, gauge = 1435, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.METRO_AND_LIGHT_RAIL),
        option("tw.metro.type370", TW, "trtc:BR", key = "wenhu370",
            title = t("Type 370 Automated People Mover", "370 型膠輪中運量列車", "370型 自動案内軌条列車"),
            cars = 4, minCars = 2, maxCars = 6, gauge = 1435, propulsion = TrainAppearancePropulsion.AUTOMATED_GUIDEWAY,
            compatibility = TrainAppearanceCompatibilityRule.METRO_AND_LIGHT_RAIL),
        option("tw.metro.circular610", TW, "trtc:Y", key = "circular610",
            title = t("610 Medium-Capacity Metro", "610 環狀中運量列車", "610 環状中量メトロ"),
            cars = 4, minCars = 2, maxCars = 4, gauge = 1435, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.METRO_AND_LIGHT_RAIL),
        option("tw.airport.type1000", TW, "tymc:A", key = "taoyuanAirport1000",
            title = t("Type 1000 Airport Commuter", "1000 型機場線通勤列車", "1000型 空港通勤列車"),
            cars = 4, minCars = 4, maxCars = 5, gauge = 1435, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.COMMUTER_RAIL_OR_METRO),
        option("tw.metro.elevated2", TW, "sanying:LB", key = "sanying",
            title = t("2-Car Elevated Medium Metro", "2 節高架中運量列車", "2両 高架中量メトロ"),
            cars = 2, minCars = 2, maxCars = 4, gauge = 1435, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.METRO_AND_LIGHT_RAIL),
        option("tw.metro.green2", TW, "tmrt:TG", key = "taichungGreen",
            title = t("2-Car Green Corridor Metro", "2 節綠廊中運量列車", "2両 緑線中量メトロ"),
            cars = 2, minCars = 2, maxCars = 4, gauge = 1435, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.METRO_AND_LIGHT_RAIL),
        option("tw.metro.southern3", TW, "krtc:KR", listOf("krtc:KO"), key = "kaohsiung",
            title = t("3-Car Harbour Metro Set", "3 節港都都會列車", "3両 港湾都市メトロ"),
            cars = 3, minCars = 3, maxCars = 6, gauge = 1435, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.METRO_AND_LIGHT_RAIL),
        option("tw.lrt.coastal5", TW, "ntdlrt:V", listOf("ntdlrt:VB"), key = "danhaiLRT",
            title = t("5-Module Coastal Light Rail", "五模組濱海輕軌列車", "5車体 沿岸ライトレール"),
            cars = 2, minCars = 1, maxCars = 2, gauge = 1435, propulsion = TRAM,
            compatibility = TrainAppearanceCompatibilityRule.METRO_AND_LIGHT_RAIL),
        option("tw.lrt.valley5", TW, "ntalrt:K", key = "ankengLRT",
            title = t("5-Module Valley Light Rail", "五模組河谷輕軌列車", "5車体 渓谷ライトレール"),
            cars = 2, minCars = 1, maxCars = 2, gauge = 1435, propulsion = TRAM,
            compatibility = TrainAppearanceCompatibilityRule.METRO_AND_LIGHT_RAIL),
        option("tw.lrt.harbour5", TW, "krtc:C", key = "klrtCitadis",
            title = t("Circular Low-Floor Light Rail", "環狀低地板輕軌列車", "環状低床ライトレール"),
            cars = 2, minCars = 1, maxCars = 2, gauge = 1435, propulsion = TRAM,
            compatibility = TrainAppearanceCompatibilityRule.METRO_AND_LIGHT_RAIL),
        option("tw.mountain.narrow762", TW, "afr:AFR_ALISHAN", key = "ALISHAN",
            title = t("Classic Alishan (DL-38)", "經典阿里山號（DL-38）", "クラシック阿里山号（DL-38）"),
            cars = 6, minCars = 2, maxCars = 8, gauge = 762, propulsion = TrainAppearancePropulsion.MOUNTAIN_NARROW_GAUGE,
            compatibility = TrainAppearanceCompatibilityRule.MOUNTAIN_NARROW_GAUGE_ONLY),
        // Decision 2450.
        option("tw.mountain.evi762", TW, "afr:AFR_ALISHAN", key = "alishanEvi",
            title = t("Alishan Evi (Senli)", "森里號（Evi）", "森里号（Evi）"),
            cars = 6, minCars = 2, maxCars = 8, gauge = 762, propulsion = TrainAppearancePropulsion.MOUNTAIN_NARROW_GAUGE,
            compatibility = TrainAppearanceCompatibilityRule.MOUNTAIN_NARROW_GAUGE_ONLY),

        // Hong Kong. Decision 1755: the urban lines, the Airport Express, Tung
        // Chung and Disneyland Resort Lines run on 1,432 mm track; the East
        // Rail and Tuen Ma Lines on 1,435 mm.
        option("hk.airport.express8", HK, "hkmtr:AEL", key = "mtrAirportExpress",
            title = t("Airport Rail Link 8-Car Set", "機場聯絡 8 節編組列車", "空港連絡 8両編成"),
            cars = 8, minCars = 4, maxCars = 8, gauge = 1432, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.COMMUTER_RAIL_OR_METRO),
        option("hk.commuter.harbour8", HK, "hkmtr:TCL", key = "mtrTungChung",
            title = t("Harbour Commuter 8-Car Set", "濱海通勤 8 節編組列車", "臨海通勤 8両編成"),
            cars = 8, minCars = 4, maxCars = 8, gauge = 1432, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.COMMUTER_RAIL_OR_METRO),
        option("hk.metro.urban8", HK, "hkmtr:TWL", listOf("hkmtr:ISL", "hkmtr:KTL", "hkmtr:TKL", "hkmtr:TKL_LHP"), key = "mtrUrbanLine",
            title = t("Urban Heavy Metro 8-Car Set", "市區高運量 8 節都會列車", "都市高輸送量 8両メトロ"),
            cars = 8, minCars = 4, maxCars = 8, gauge = 1432, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.METRO_AND_LIGHT_RAIL),
        option("hk.commuter.corridor8", HK, "hkmtr:TML", key = "mtrTuenMaLine",
            title = t("East-West Corridor 8-Car Set", "東西走廊 8 節通勤列車", "東西連絡 8両通勤電車"),
            cars = 8, minCars = 4, maxCars = 8, gauge = 1435, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.COMMUTER_RAIL_OR_METRO),
        option("hk.commuter.northsouth9", HK, "hkmtr:EAL", listOf("hkmtr:EAL_LMC"), key = "mtrEastRailLine",
            title = t("North-South Trunk 9-Car Set", "南北幹線 9 節通勤列車", "南北幹線 9両通勤電車"),
            cars = 9, minCars = 6, maxCars = 12, gauge = 1435, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.COMMUTER_RAIL_OR_METRO),
        option("hk.metro.automated3", HK, "hkmtr:SIL", key = "mtrSouthIslandLine",
            title = t("Automated Metro 3-Car Set", "無人駕駛 3 節都會列車", "自動運転 3両メトロ"),
            cars = 3, minCars = 3, maxCars = 6, gauge = 1435, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.METRO_AND_LIGHT_RAIL),
        option("hk.resort.shuttle4", HK, "hkmtr:DRL", key = "mtrDisneylandLine",
            title = t("Bay Resort Shuttle 4-Car Set", "海灣樂園接駁 4 節列車", "ベイリゾート連絡 4両編成"),
            cars = 4, minCars = 3, maxCars = 4, gauge = 1432, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.METRO_AND_LIGHT_RAIL),

        // Kyushu-Yamaguchi
        option("kyushu.hsr.n700_8", KY, "kyushushinkansen:KS", listOf("kyushushinkansen:KS2"), key = "kyushuN700",
            title = t("N700 Series 8-Car High-Speed Set", "N700 系 8 節高速列車", "N700系 8両高速列車"),
            cars = 8, minCars = 6, maxCars = 8, gauge = 1435, propulsion = HSR,
            compatibility = TrainAppearanceCompatibilityRule.HIGH_SPEED_ONLY),
        option("kyushu.hsr.n700s_6", KY, "kyushushinkansen:NK", key = "n700sKamome",
            title = t("N700S Series 6-Car Coastal High-Speed Set", "N700S 系 6 節西岸高速列車", "N700S系 6両高速列車"),
            cars = 6, minCars = 6, maxCars = 8, gauge = 1435, propulsion = HSR,
            compatibility = TrainAppearanceCompatibilityRule.HIGH_SPEED_ONLY),
        option("kyushu.hsr.n700s_16", KY, "sanyoshinkansen:SY", key = "n700s",
            title = t("N700S Series 16-Car Strait High-Speed Set", "N700S 系 16 節海峽高速列車", "N700S系 16両高速列車"),
            cars = 16, minCars = 8, maxCars = 16, gauge = 1435, propulsion = HSR,
            compatibility = TrainAppearanceCompatibilityRule.HIGH_SPEED_ONLY),
        // Decision 1843: N700A 16-car set sharing Sanyo Shinkansen runs alongside N700S.
        option("kyushu.hsr.n700a_16", KY, "sanyoshinkansen:SY", key = "n700a",
            title = t("N700A Series 16-Car Strait High-Speed Set", "N700A 系 16 節海峽高速列車", "N700A系 16両高速列車"),
            cars = 16, minCars = 8, maxCars = 16, gauge = 1435, propulsion = HSR,
            compatibility = TrainAppearanceCompatibilityRule.HIGH_SPEED_ONLY),
        option("kyushu.express.series885", KY, "jrkyushu:RK", listOf("jrkyushu:NP"), key = "kyushu885",
            title = t("Series 885 Tilting Limited Express", "885 系傾斜式特急列車", "885系 振り子特急電車"),
            cars = 6, minCars = 4, maxCars = 8, gauge = 1067, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.RAILWAY_ONLY),
        option("kyushu.express.series787", KY, "jrkyushu:NS", key = "kyushu787",
            title = t("Series 787 Coastal Limited Express", "787 系海岸特急列車", "787系 特急電車"),
            cars = 4, minCars = 4, maxCars = 8, gauge = 1067, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.RAILWAY_ONLY),
        option("kyushu.mountain.kiha185", KY, "jrkyushu:HH", key = "kyushuKiha185",
            title = t("KiHa 185 Highland Diesel Express", "KiHa 185 系高原柴油特急", "キハ185系 高原気動車特急"),
            cars = 2, minCars = 2, maxCars = 6, gauge = 1067, propulsion = DMU,
            compatibility = TrainAppearanceCompatibilityRule.RAILWAY_ONLY),
        option("kyushu.subway.airport6", KY, "fksubway:K", listOf("fksubway:H"), key = "fukuokaAirportLine",
            title = t("6-Car Airport Subway Set", "6 節機場地下鐵列車", "6両 空港地下鉄電車"),
            cars = 6, minCars = 4, maxCars = 6, gauge = 1067, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.METRO_AND_LIGHT_RAIL),
        // Decision 1843: 305 series 6-car commuter set sharing Airport Line through runs.
        option("kyushu.commuter.series305", KY, "fksubway:K", key = "kyushu305",
            title = t("Series 305 6-Car Airport Through Commuter", "305 系 6 節機場直通通勤車", "305系 6両空港直通通勤電車"),
            cars = 6, minCars = 6, maxCars = 6, gauge = 1067, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.COMMUTER_RAIL_OR_METRO),
        option("kyushu.subway.linear4", KY, "fksubway:N", key = "fukuokaNanakumaLine",
            title = t("4-Car Linear-Motor Subway Set", "4 節線性馬達地下鐵列車", "4両 リニア地下鉄電車"),
            cars = 4, minCars = 4, maxCars = 6, gauge = 1435, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.METRO_AND_LIGHT_RAIL),
        option("kyushu.tram.lowfloor1", KY, "kumamotocity:A", listOf("kumamotocity:B"), key = "kumamotoTram",
            title = t("Low-Floor Articulated Street Tram", "低地板鉸接路面電車", "超低床路面電車"),
            cars = 1, minCars = 1, maxCars = 2, gauge = 1435, propulsion = TRAM,
            compatibility = TrainAppearanceCompatibilityRule.METRO_AND_LIGHT_RAIL),
        // Decision 1843: classic high-floor 1200 / 1350 street tram.
        option("kyushu.tram.classic1200", KY, "kumamotocity:A", listOf("kumamotocity:B"), key = "kumamotoTram1200",
            title = t("Classic High-Floor Street Tram (1200 / 1350)", "經典高地板路面電車（1200／1350 形）", "高床式路面電車（1200・1350形）"),
            cars = 1, minCars = 1, maxCars = 2, gauge = 1435, propulsion = TRAM,
            compatibility = TrainAppearanceCompatibilityRule.METRO_AND_LIGHT_RAIL),
        option("kyushu.tram.port1", KY, "nagasakitram:1", listOf("nagasakitram:3"), key = "nagasakiTram5000",
            title = t("Port City Low-Floor Street Tram", "港都低地板路面電車", "港町超低床路面電車"),
            cars = 1, minCars = 1, maxCars = 2, gauge = 1435, propulsion = TRAM,
            compatibility = TrainAppearanceCompatibilityRule.METRO_AND_LIGHT_RAIL),
        // Decision 1843: classic high-floor 200 / 211 / 300 port city tram.
        option("kyushu.tram.classic300", KY, "nagasakitram:1", listOf("nagasakitram:3"), key = "nagasakiTram300",
            title = t("Port City Classic Street Tram (200 / 211 / 300)", "港都經典路面電車（200／211／300 形）", "港町クラシック路面電車（200・211・300形）"),
            cars = 1, minCars = 1, maxCars = 2, gauge = 1435, propulsion = TRAM,
            compatibility = TrainAppearanceCompatibilityRule.METRO_AND_LIGHT_RAIL),
        option("kyushu.tram.volcano1", KY, "kagoshimatram:1", listOf("kagoshimatram:2"), key = "kagoshimaTram1000",
            title = t("Bayfront Low-Floor Street Tram", "海灣低地板路面電車", "湾岸超低床路面電車"),
            cars = 1, minCars = 1, maxCars = 2, gauge = 1435, propulsion = TRAM,
            compatibility = TrainAppearanceCompatibilityRule.METRO_AND_LIGHT_RAIL),
        // Decision 1843: classic high-floor 9500 bayfront street tram.
        option("kyushu.tram.classic9500", KY, "kagoshimatram:1", listOf("kagoshimatram:2"), key = "kagoshimaTram9500",
            title = t("Bayfront Classic Street Tram (9500)", "海灣經典路面電車（9500 形）", "湾岸クラシック路面電車（9500形）"),
            cars = 1, minCars = 1, maxCars = 2, gauge = 1435, propulsion = TRAM,
            compatibility = TrainAppearanceCompatibilityRule.METRO_AND_LIGHT_RAIL),
        option("kyushu.monorail.straddle4", KY, "kitakyushumonorail:KM", key = "MONORAIL",
            title = t("4-Car Straddle Monorail Set", "4 節跨座式單軌電車", "4両 跨座式モノレール"),
            cars = 4, minCars = 2, maxCars = 6, gauge = 1435, propulsion = TrainAppearancePropulsion.STRADDLE_MONORAIL,
            compatibility = TrainAppearanceCompatibilityRule.MONORAIL_ONLY),

        // Kansai
        option("kansai.hsr.n700s_16", KS, "sanyoshinkansen:SYK", listOf("tokaidoshinkansen:TK"), key = "n700s",
            title = t("N700S Series 16-Car Trunk High-Speed Set", "N700S 系 16 節幹線高速列車", "N700S系 16両幹線高速列車"),
            cars = 16, minCars = 8, maxCars = 16, gauge = 1435, propulsion = HSR,
            compatibility = TrainAppearanceCompatibilityRule.HIGH_SPEED_ONLY),
        // Decision 1843: N700A 16-car set sharing Tokaido and Sanyo Shinkansen runs alongside N700S.
        option("kansai.hsr.n700a_16", KS, "sanyoshinkansen:SYK", listOf("tokaidoshinkansen:TK"), key = "n700a",
            title = t("N700A Series 16-Car Trunk High-Speed Set", "N700A 系 16 節幹線高速列車", "N700A系 16両幹線高速列車"),
            cars = 16, minCars = 8, maxCars = 16, gauge = 1435, propulsion = HSR,
            compatibility = TrainAppearanceCompatibilityRule.HIGH_SPEED_ONLY),
        option("kansai.rapid.series223", KS, "jrwest:A", listOf("jrwest:R", "jrwest:S"), key = "jrWest223",
            title = t("Series 223-2000 Rapid Commuter", "223 系 2000 番台快速通勤車", "223系2000番台 快速電車"),
            cars = 8, minCars = 4, maxCars = 12, gauge = 1067, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.COMMUTER_RAIL_OR_METRO),
        option("kansai.loop.series323", KS, "jrwest:O", key = "jrWest323",
            title = t("Series 323 Urban Loop Commuter", "323 系都會環狀通勤車", "323系 環状通勤電車"),
            cars = 8, minCars = 4, maxCars = 8, gauge = 1067, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.COMMUTER_RAIL_OR_METRO),
        option("kansai.airport.series281", KS, "jrwest:HRK", key = "jrWest281",
            title = t("Series 281 Airport Limited Express", "281 系機場特急列車", "281系 空港特急電車"),
            cars = 6, minCars = 6, maxCars = 9, gauge = 1067, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.RAILWAY_ONLY),
        option("kansai.subway.series30000", KS, "osakametro:M", key = "osakaMetro30000",
            title = t("Series 30000 Trunk Subway Set", "30000 系幹線地下鐵列車", "30000系 幹線地下鉄電車"),
            cars = 10, minCars = 6, maxCars = 10, gauge = 1435, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.METRO_AND_LIGHT_RAIL),
        option("kansai.interurban.series2300", KS, "hankyu:HK", key = "hankyu2300",
            title = t("Series 2300 Interurban Express", "2300 系城際特急列車", "2300系 都市間特急"),
            cars = 8, minCars = 6, maxCars = 8, gauge = 1435, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.COMMUTER_RAIL_OR_METRO),
        option("kansai.commuter.series1000", KS, "hanshin:HS", listOf("hanshin:HSN"), key = "hanshin1000",
            title = t("Series 1000 Through-Running Commuter", "1000 系直通城際通勤車", "1000系 直通通勤電車"),
            cars = 6, minCars = 4, maxCars = 8, gauge = 1435, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.COMMUTER_RAIL_OR_METRO),
        // Decision 1755: the Namba and Nara Lines' own 5820 series.
        option("kansai.commuter.series5820", KS, "kintetsu:A", key = "kintetsu5820",
            title = t("Series 5820 Dual-Seat Commuter", "5820 系雙向座椅通勤車", "5820系 デュアルシート通勤電車"),
            cars = 6, minCars = 6, maxCars = 6, gauge = 1435, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.COMMUTER_RAIL_OR_METRO),
        option("kansai.express.series8000", KS, "keihan:KH", key = "keihan8000",
            title = t("Series 8000 Double-Deck Interurban", "8000 系雙層城際特急列車", "8000系 2階建都市間特急"),
            cars = 8, minCars = 6, maxCars = 8, gauge = 1435, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.COMMUTER_RAIL_OR_METRO),
        // Decision 1810: the Nakanoshima Line's own 3000 series (2nd-gen).
        option("kansai.express.series3000", KS, "keihan:KHN", key = "keihan3000",
            title = t("Series 3000 Interurban Express", "3000 系城際特急列車", "3000系 都市間特急"),
            cars = 8, minCars = 8, maxCars = 8, gauge = 1435, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.COMMUTER_RAIL_OR_METRO),
        // Decision 1813: the seven-car 13000 series shared across the Main and Nakanoshima Lines.
        option("kansai.commuter.series13000", KS, "keihan:KH", listOf("keihan:KHN"), key = "keihan13000",
            title = t("Series 13000 Green Commuter", "13000 系綠白通勤列車", "13000系 緑白通勤電車"),
            cars = 7, minCars = 4, maxCars = 7, gauge = 1435, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.COMMUTER_RAIL_OR_METRO),
        option("kansai.airport.series50000", KS, "nankai:NKA", key = "nankai50000",
            title = t("Series 50000 Streamlined Airport Express", "50000 系流線型機場特急", "50000系 流線型空港特急"),
            cars = 6, minCars = 6, maxCars = 6, gauge = 1067, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.RAILWAY_ONLY),
        option("kansai.commuter.series8300", KS, "nankai:NK", key = "nankai8300",
            title = t("Series 8300 Bay Commuter", "8300 系海灣通勤列車", "8300系 湾岸通勤電車"),
            cars = 4, minCars = 4, maxCars = 8, gauge = 1067, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.COMMUTER_RAIL_OR_METRO),
        // Decision 1817: the four-car 12000 series sharing the Main Line alongside the 8300 series.
        option("kansai.express.series12000", KS, "nankai:NK", key = "nankai12000",
            title = t("Series 12000 Bay Limited Express", "12000 系海灣特急列車", "12000系 湾岸特急電車"),
            cars = 4, minCars = 4, maxCars = 8, gauge = 1067, propulsion = EMU,
            compatibility = TrainAppearanceCompatibilityRule.RAILWAY_ONLY),
    )

    val CATALOG_BY_ID: Map<String, TrainAppearanceOption> = CATALOG.associateBy { it.id }

    fun option(id: String): TrainAppearanceOption? = CATALOG_BY_ID[id]

    fun options(region: IapRegion): List<TrainAppearanceOption> = CATALOG.filter { it.region == region }
}
