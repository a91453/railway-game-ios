package io.github.a91453.railwaygame

import java.io.File

// Decision 1741 (ANDROID-P35-LIVE-ADVISORS-MULTIREGION): the five maps a new
// game can start on (decision 1738's `rg_world_supported_regions_json`), and
// which of them the player may start now under decision 1672's entitlement
// contract: Rovaniemi always; one of the four paid maps as the free first map,
// chosen once; the others after the all-maps unlock. Pure Kotlin, no Play
// Billing: [RegionEntitlement.unlockedAll] is the seam a later store adapter
// fills, and it is `false` until then.
//
// Decision 1811 (`ANDROID-CLOSED-BETA-PREFLIGHT-A1-A3-P0A`):
// - Fail-open paywall master switch ([PlayStoreConfiguration.isPaywallEnabled],
//   default `false`): when [RegionEntitlement.paywallActive] is `false`, paid
//   maps never show unbuyable lock states and starting a game does not spend
//   the free first-map pick.
// - Bundled/installed availability filter ([LaunchRegions.availableIds]): only
//   launch regions whose 2D base map and 3D scene pack are bundled in the APK
//   ([LaunchRegions.BUNDLED_IDS]) or validly installed on disk appear in New
//   Game, keeping [IDS] and [IapRegion] intact and never gating Load Save.

/** One map a new game can start on (decision 1738's `NewWorldRegion`). */
data class LaunchRegion(
    /** GameCore's region id, the key `rg_world_create_region_new` takes. */
    val regionId: String,
    val anchorLatE7: Long,
    val anchorLonE7: Long,
    val widthUnits: Long,
    val heightUnits: Long,
    val keepLeft: Boolean,
    val countryCode: String,
    /** GameCore's own "open from the first day"; not the purchase state ([RegionEntitlement] decides that). */
    val defaultUnlocked: Boolean,
) {
    /** The paid map it is in the entitlement contract; `null` for Rovaniemi, which is always free. */
    val paidRegion: IapRegion? get() = LaunchRegions.paidRegionOf(regionId)

    val isAlwaysFree: Boolean get() = LaunchRegions.isAlwaysFree(regionId)
}

object LaunchRegions {
    /** The schema `rg_world_supported_regions_json` writes. */
    const val SCHEMA = 1L

    /** The five launch maps, in decision 1738's order; nothing else is ever offered. */
    val IDS: List<String> = listOf("taiwan", "hongKong", "fukuoka", "jp-kansai", "rovaniemi")

    /** Decision 1811 (A3): launch maps whose 2D base map and 3D scene pack ship inside the APK. */
    val BUNDLED_IDS: Set<String> = setOf("taiwan")

    /** Decision 1738's list, word for word, for when the native library is not there (JVM tests, previews). */
    val FALLBACK: List<LaunchRegion> = listOf(
        LaunchRegion("taiwan", 250_414_751, 1_213_111_694, 4_194_304, 4_194_304, true, "TW", true),
        LaunchRegion("hongKong", 223_543_496, 1_141_375_000, 4_008_773, 2_909_631, true, "HK", false),
        LaunchRegion("fukuoka", 328_594_971, 1_307_950_000, 17_415_075, 26_505_660, true, "JP", false),
        LaunchRegion("jp-kansai", 349_791_555, 1_357_300_000, 8_522_739, 11_755_547, true, "JP", false),
        LaunchRegion("rovaniemi", 665_512_574, 264_000_000, 6_804_050, 3_562_176, true, "FI", true),
    )

    fun paidRegionOf(regionId: String): IapRegion? = when (regionId) {
        "taiwan" -> IapRegion.TAIWAN
        "hongKong" -> IapRegion.HONG_KONG
        "fukuoka" -> IapRegion.KYUSHU_YAMAGUCHI
        "jp-kansai" -> IapRegion.KANSAI
        else -> null
    }

    fun isAlwaysFree(regionId: String): Boolean = regionId == IapFreeRegion.ROVANIEMI.rawValue

    /** The launch map of a paid region. */
    fun regionIdOf(region: IapRegion): String = when (region) {
        IapRegion.TAIWAN -> "taiwan"
        IapRegion.HONG_KONG -> "hongKong"
        IapRegion.KYUSHU_YAMAGUCHI -> "fukuoka"
        IapRegion.KANSAI -> "jp-kansai"
    }

    /** Primary 3D pack required for a launch map to render its regional 3D assets. */
    fun primaryM3daPackOf(regionId: String): RegionalM3daPack? = when (regionId) {
        "taiwan" -> RegionalM3daPack.TAIPEI
        "hongKong" -> RegionalM3daPack.HONG_KONG
        "fukuoka" -> RegionalM3daPack.KYUSHU
        "jp-kansai" -> RegionalM3daPack.KANSAI
        "rovaniemi" -> RegionalM3daPack.ROVANIEMI
        else -> null
    }

    /**
     * Decision 1811 (A3): subset of [IDS] that actually have playable 2D base map
     * and 3D scene pack data available on this device (bundled inside the APK, or
     * validly installed under managed storage / external Play Asset Delivery roots).
     * Never throws; never filters existing saves (Load Save stays unconstrained).
     */
    fun availableIds(
        basemapPackRoot: File?,
        m3daPackRoot: File?,
        externalBasemapRoots: Map<String, File> = emptyMap(),
        externalM3daRoots: Map<RegionalM3daPack, File> = emptyMap(),
    ): Set<String> {
        val available = LinkedHashSet<String>()
        for (id in IDS) {
            val basemapMap = RegionalBasemapMap.of(id) ?: continue
            val basemapReady = basemapMap.isBundledInApk ||
                (basemapMap.main != null &&
                    RegionalBasemapPackLocator.resolveFile(
                        basemapMap.main,
                        RegionalBasemapPackLocator.BASEMAP_FILE,
                        basemapPackRoot,
                        externalBasemapRoots,
                    ) != null)
            if (!basemapReady) continue
            val m3daPack = primaryM3daPackOf(id) ?: continue
            val m3daReady = m3daPack.isBundledInApk ||
                externalM3daRoots[m3daPack]?.let {
                    RegionalM3daPackLocator.resolveExternalPackFile(m3daPack, it)
                } != null ||
                m3daPackRoot?.let {
                    RegionalM3daPackLocator.resolveReadablePackFile(m3daPack, it)
                } != null
            if (m3daReady) available.add(id)
        }
        return available
    }

    /** Keeps only launch maps in [IDS] whose id is in [availableRegionIds], in order. */
    fun filterAvailable(regions: List<LaunchRegion>, availableRegionIds: Set<String>): List<LaunchRegion> =
        regions.filter { it.regionId in IDS && it.regionId in availableRegionIds }

    /**
     * The launch maps in [bytes]; `null` when it is not decision 1738's
     * schema. A map outside [IDS] is dropped, never offered.
     */
    fun parse(bytes: ByteArray?): List<LaunchRegion>? = parse(MiniJson.parseObject(bytes))

    fun parse(text: String): List<LaunchRegion>? = parse(MiniJson.parseObject(text))

    private fun parse(root: JsonValue.Object?): List<LaunchRegion>? {
        if (root == null || root.long("schema") != SCHEMA) return null
        val rows = root.objects("regions") ?: return null
        val seen = HashSet<String>()
        return rows.mapNotNull { row ->
            val id = row.string("regionId") ?: return null
            if (id !in IDS || !seen.add(id)) return@mapNotNull null
            LaunchRegion(
                regionId = id,
                anchorLatE7 = row.long("anchorLatE7") ?: return null,
                anchorLonE7 = row.long("anchorLonE7") ?: return null,
                widthUnits = row.long("widthUnits") ?: return null,
                heightUnits = row.long("heightUnits") ?: return null,
                keepLeft = row.bool("keepLeft") ?: return null,
                countryCode = row.string("countryCode") ?: return null,
                defaultUnlocked = row.bool("defaultUnlocked") ?: return null,
            )
        }
    }

    /**
     * GameCore's list from [source], or [FALLBACK] when the library is not
     * there, the answer cannot be read, or it holds none of the five.
     */
    fun load(source: () -> ByteArray?): List<LaunchRegion> {
        val bytes = try {
            source()
        } catch (_: LinkageError) {
            null
        } catch (_: RuntimeException) {
            null
        }
        return parse(bytes)?.takeIf { it.isNotEmpty() } ?: FALLBACK
    }
}

/** What the player owns: the free first map once chosen, and the all-maps unlock. */
data class RegionEntitlement(
    /** The free first map, `null` until the player picks one. */
    val chosenFreeMap: IapRegion? = null,
    /** Every map unlocked (the all-maps purchase). */
    val unlockedAll: Boolean = false,
    /**
     * Decision 1811: whether the paywall is active (defaults to [PlayStoreConfiguration.current.isPaywallActive],
     * i.e. `false` fail-open during closed beta so no region is locked without a buy flow).
     */
    val paywallActive: Boolean = PlayStoreConfiguration.current.isPaywallActive,
    /** Decision 2556: what [PlayBillingCoordinator] knows, refunds too; `null` where no store is asked. */
    val storeLedger: IapLedger? = null,
) {
    /** The store's ledger, or decision 1672's of this state alone: the free pick in its first two layers, no store events. */
    val ledger: IapLedger
        get() = storeLedger ?: IapLedger(
            starterFallback = IapStarterFallbackInput(
                launcherPreferencesFreeMap = chosenFreeMap,
                keychainFreeMap = chosenFreeMap,
            ),
        )
}

enum class RegionPickStatus {
    /** Rovaniemi: open to everyone. */
    ALWAYS_FREE,

    /** The free first map, or any map after the all-maps unlock. */
    OWNED,

    /** No free map chosen yet: starting here makes it the free first map. */
    FREE_PICK_AVAILABLE,

    /** Another map was chosen as the free one; this one opens with the all-maps unlock. */
    LOCKED,
    ;

    val canStart: Boolean get() = this != LOCKED
}

data class RegionPickRow(val region: LaunchRegion, val status: RegionPickStatus) {
    val regionId: String get() = region.regionId
    val canStart: Boolean get() = status.canStart
}

data class RegionPickerState(
    val rows: List<RegionPickRow>,
    val chosenFreeMap: IapRegion?,
    val unlockedAll: Boolean,
    val paywallActive: Boolean = false,
) {
    /** Whether the player still has the free first map to choose: after a refund there may be none chosen and none to choose. */
    val freePickOpen: Boolean get() = paywallActive && rows.any { it.status == RegionPickStatus.FREE_PICK_AVAILABLE }
}

/** What starting a new game on a map comes to. */
sealed interface RegionLaunchDecision {
    /** Start it; [claimedFreeMap] is the free first map this start records, once the world opens. */
    data class Launch(val regionId: String, val claimedFreeMap: IapRegion?) : RegionLaunchDecision

    /** Not owned: the all-maps unlock opens it. */
    data object Locked : RegionLaunchDecision

    /** Not one of the five launch maps. */
    data object Unknown : RegionLaunchDecision
}

object NewRegionPicker {
    fun status(region: LaunchRegion, entitlement: RegionEntitlement): RegionPickStatus {
        if (region.isAlwaysFree) return RegionPickStatus.ALWAYS_FREE
        val paid = region.paidRegion ?: return RegionPickStatus.LOCKED
        if (!entitlement.paywallActive || entitlement.unlockedAll) return RegionPickStatus.OWNED
        val snapshot = IapEntitlementEngine.snapshot(entitlement.ledger)
        return when {
            paid in snapshot.ownedRegions -> RegionPickStatus.OWNED
            !snapshot.starterRegionLocked && paid !in snapshot.revokedRegions -> RegionPickStatus.FREE_PICK_AVAILABLE
            else -> RegionPickStatus.LOCKED
        }
    }

    fun state(
        regions: List<LaunchRegion>,
        entitlement: RegionEntitlement,
        availableRegionIds: Set<String>? = null,
    ): RegionPickerState {
        val visible = if (availableRegionIds == null) {
            regions.filter { it.regionId in LaunchRegions.IDS }
        } else {
            LaunchRegions.filterAvailable(regions, availableRegionIds)
        }
        return RegionPickerState(
            rows = visible.map { RegionPickRow(it, status(it, entitlement)) },
            chosenFreeMap = entitlement.chosenFreeMap,
            unlockedAll = entitlement.unlockedAll,
            paywallActive = entitlement.paywallActive,
        )
    }

    /**
     * Whether a new game on [regionId] may start: maps absent from [availableRegionIds]
     * (when supplied) return [RegionLaunchDecision.Unknown]; Rovaniemi, owned maps,
     * and every map while [RegionEntitlement.paywallActive] is `false` launch at once
     * without spending the free pick; with the paywall active and no free map chosen,
     * a paid map launches through decision 1672's free claim (which the caller records
     * when the world opens); otherwise [RegionLaunchDecision.Locked].
     */
    fun decide(
        regionId: String,
        entitlement: RegionEntitlement,
        availableRegionIds: Set<String>? = null,
    ): RegionLaunchDecision {
        if (regionId !in LaunchRegions.IDS) return RegionLaunchDecision.Unknown
        if (availableRegionIds != null && regionId !in availableRegionIds) return RegionLaunchDecision.Unknown
        if (LaunchRegions.isAlwaysFree(regionId)) return RegionLaunchDecision.Launch(regionId, null)
        val paid = LaunchRegions.paidRegionOf(regionId) ?: return RegionLaunchDecision.Unknown
        if (!entitlement.paywallActive || entitlement.unlockedAll) return RegionLaunchDecision.Launch(regionId, null)
        val claim = IapEntitlementEngine.claimStarter(paid, entitlement.ledger)
        return when (claim.verdict) {
            IapPurchaseVerdict.ALREADY_OWNED_BLOCKED -> RegionLaunchDecision.Launch(regionId, null)
            IapPurchaseVerdict.ALLOWED_FREE_CLAIM -> RegionLaunchDecision.Launch(regionId, paid)
            else -> RegionLaunchDecision.Locked
        }
    }

    /** The stored free first map read back (decision 1672's wire name); `null` for none or another word. */
    fun parseFreeMap(raw: String?): IapRegion? = raw?.let { IapRegion.fromRaw(it) }
}
