package io.github.a91453.railwaygame

/**
 * Decision 2593 (AUD-08): infers Layer 4 ([IapStarterFallbackInput.earliestRealWorldSave])
 * from existing Android saves off the main thread, aligned with iOS
 * `AppStoreStarterRegionInferenceEngine` and GameCoreC's `RegionLocator` boxes.
 *
 * - Orders existing saves earliest-first: legacy saves without [SaveSlotSummary.writeOrder]
 *   come before counted saves; counted saves order by ascending [SaveSlotSummary.writeOrder]
 *   (immune to device clock rollbacks); ties break by positive [SaveSlotSummary.savedAtEpochMillis]
 *   ascending, previous autosave before current autosave, then slot [SaveSlotSummary.id].
 * - Damaged/unsealed saves ([SaveSlotRepository.readSlot] returning `null`) and blank/sandbox
 *   saves (no valid `world.geoAnchor`) are skipped and do not consume [MAX_REAL_WORLD_SAVES_TO_SCAN].
 * - Scans at most [MAX_REAL_WORLD_SAVES_TO_SCAN] (3, matching iOS) readable real-world saves.
 * - Always-free regions (Rovaniemi) and unknown coordinates never occupy the free starter pick
 *   and are skipped so an eligible paid-launch save can still be found within the scan limit.
 * - Pure read-only helper: never modifies save files, never throws on corrupt JSON.
 */
internal object SaveSlotStarterInference {
    /** Matches iOS `AppStoreStarterRegionInferenceEngine.defaultMaxRealWorldSavesToScan`. */
    const val MAX_REAL_WORLD_SAVES_TO_SCAN = 3

    private val GEO_ANCHOR_OUTLINE = JsonOutline.of(
        "world" to JsonOutline.of("geoAnchor" to JsonOutline.WHOLE),
    )

    private data class RegionBox(
        val regionId: String,
        val south: Long,
        val north: Long,
        val west: Long,
        val east: Long,
    ) {
        fun holds(anchor: GeoAnchor): Boolean =
            anchor.latitude in south..north && anchor.longitude in west..east
    }

    /**
     * Bounding boxes matching `Sources/GameCoreC/Phase5ABridge.swift`'s `RegionLocator.boxes`
     * (ten-millionths of a degree, mutually disjoint).
     */
    private val REGION_BOXES = listOf(
        // Taiwan with Penghu, Kinmen and Matsu.
        RegionBox("taiwan", 215_000_000L, 266_000_000L, 1_180_000_000L, 1_225_000_000L),
        RegionBox("hongKong", 220_000_000L, 228_000_000L, 1_135_000_000L, 1_146_000_000L),
        RegionBox("rovaniemi", 650_000_000L, 680_000_000L, 230_000_000L, 300_000_000L),
        // Kyushu with Yamaguchi.
        RegionBox("fukuoka", 300_000_000L, 350_000_000L, 1_280_000_000L, 1_328_000_000L),
        RegionBox("jp-kansai", 333_000_000L, 360_000_000L, 1_340_000_000L, 1_370_000_000L),
    )

    /** Orders slots earliest-first deterministically, invariant to input order. */
    fun earliestFirstOrder(slots: List<SaveSlotSummary>): List<SaveSlotSummary> =
        slots.sortedWith(
            compareBy<SaveSlotSummary> { it.writeOrder.coerceAtLeast(0L) }
                .thenBy { if (it.savedAtEpochMillis > 0L) 0 else 1 }
                .thenBy { if (it.savedAtEpochMillis > 0L) it.savedAtEpochMillis else Long.MAX_VALUE }
                .thenByDescending { it.isPreviousAutosave }
                .thenBy { it.id },
        )

    /** Maps a save's [GeoAnchor] to its GameCore `RegionID` raw value, or `null` for blank/unknown coordinates. */
    fun regionIdForAnchor(anchor: GeoAnchor): String? =
        REGION_BOXES.firstOrNull { it.holds(anchor) }?.regionId

    /** Maps a save's [GeoAnchor] to its paid [IapRegion], or `null` for Rovaniemi (always free) or unknown areas. */
    fun paidRegionForAnchor(anchor: GeoAnchor): IapRegion? =
        regionIdForAnchor(anchor)?.let(LaunchRegions::paidRegionOf)

    /** Extracts `world.geoAnchor` from a `SavedGame` JSON byte array without allocating the full world AST. */
    fun readGeoAnchor(saveBytes: ByteArray): GeoAnchor? {
        val root = GEO_ANCHOR_OUTLINE.read(saveBytes) as? JsonValue.Object ?: return null
        val world = root.obj("world") ?: return null
        val anchorObj = world.obj("geoAnchor") ?: return null
        return try {
            GeoAnchorEngine.fromJson(anchorObj)
        } catch (_: MultiRegionDecodingException) {
            null
        }
    }

    /**
     * Scans existing saves in [repository] from earliest to newest on the caller's thread
     * (must be invoked off the main thread) and returns the earliest paid-launch real-world
     * [IapRegion], or `null` when none is found.
     */
    fun earliestRealWorldSave(
        repository: SaveSlotRepository,
        maxRealWorldSavesToScan: Int = MAX_REAL_WORLD_SAVES_TO_SCAN,
    ): IapRegion? {
        val limit = maxRealWorldSavesToScan.coerceAtLeast(0)
        if (limit == 0) return null
        val ordered = earliestFirstOrder(repository.listSlots())
        var realWorldScanned = 0
        for (slot in ordered) {
            if (realWorldScanned >= limit) break
            val payload = repository.readSlot(slot.id) ?: continue
            val anchor = readGeoAnchor(payload.save) ?: continue
            realWorldScanned += 1
            val paid = paidRegionForAnchor(anchor)
            if (paid != null) return paid
        }
        return null
    }
}
