package io.github.a91453.railwaygame

/*
 * Decision 2195 (Android port of Stage C4 and decisions 49, 499, 769, 772,
 * 773, 910, 951, 970 and 1802): versioned save envelope, version bounds,
 * legacy money decoding scale, pre-spacing flag, and ordered post-decode
 * migration pipeline of `Sources/GameCore/World/SavedGame.swift`, rule for
 * rule.
 *
 * Pure values, whole numbers only: all new types live inside [SavedGameEngine]
 * to guarantee zero top-level symbol collisions. GameCore stays the sole
 * authority for a running game; change iOS first (tests lock the Swift source).
 */

/** Versioned save envelope and migration rules (`SavedGame.swift`). */
internal object SavedGameEngine {
    /** The save version this build writes (`SavedGame.currentVersion`). */
    const val CURRENT_VERSION: Int = 131

    /** Earliest valid save version (`version >= 1`). */
    const val MINIMUM_VERSION: Int = 1

    /** Money decoding multiplier for saves written before version 76 (decision 499). */
    const val LEGACY_MONEY_SCALE: Long = 3L

    /** Money decoding multiplier from version 76 onward. */
    const val STANDARD_MONEY_SCALE: Long = 1L

    /** Saves strictly below this version predate track spacing exemptions (`version < 5`). */
    const val MADE_BEFORE_SPACING_BEFORE_VERSION: Int = 5

    /** Only saves of this exact version seed roads on bought tiles (`version == 72`). */
    const val SEED_BOUGHT_TILES_ROADS_VERSION: Int = 72

    /** Saves strictly below this version decode Money × 3 and convert high-speed fares (`version < 76`). */
    const val LEGACY_MONEY_BEFORE_VERSION: Int = 76

    /** Saves strictly below this version reclassify night markets (`version < 105`, decision 769). */
    const val RECLASSIFY_NIGHT_MARKETS_BEFORE_VERSION: Int = 105

    /** Saves strictly below this version reclassify sight kinds (`version < 106`, decision 772). */
    const val RECLASSIFY_SIGHT_KINDS_BEFORE_VERSION: Int = 106

    /** Saves strictly below this version reclassify harbours (`version < 107`, decision 773). */
    const val RECLASSIFY_HARBOURS_BEFORE_VERSION: Int = 107

    /** Saves strictly below this version convert guideway-only track (`version < 112`, decision 951). */
    const val LAY_GUIDEWAYS_BEFORE_VERSION: Int = 112

    /** Saves strictly below this version assign gauges to ordinary track (`version < 114`, decision 970). */
    const val LAY_GAUGES_BEFORE_VERSION: Int = 114

    /** Post-decode migration steps applied in Swift's exact order (`SavedGame.init(from:)`). */
    enum class MigrationStep {
        SEED_BOUGHT_TILES_ROADS,
        CONVERT_HIGH_SPEED_FARES_TO_NEW_TAIWAN_DOLLARS,
        RECLASSIFY_NIGHT_MARKETS,
        RECLASSIFY_SIGHT_KINDS,
        RECLASSIFY_HARBOURS,
        LAY_GUIDEWAYS,
        LAY_GAUGES,
    }

    /** Derived decoding parameters and ordered post-decode migrations for one save version. */
    data class DecodePlan(
        val saveVersion: Int,
        val moneyDecodingScale: Long,
        val madeBeforeSpacing: Boolean,
        val migrations: List<MigrationStep>,
    )

    /** A versioned save holding a decoded world (`SavedGame`). */
    data class SavedGame<W>(
        val world: W,
    )

    /** Inspected envelope before decoding `"world"`. */
    data class Envelope(
        val plan: DecodePlan,
        val worldJson: JsonValue,
    )

    /** Callbacks implementing `GameWorld` decoding and the seven post-decode migrations. */
    interface MigrationHooks<W> {
        fun decodeWorld(json: JsonValue, moneyDecodingScale: Long, madeBeforeSpacing: Boolean): W
        fun seedBoughtTilesRoads(world: W): W
        fun convertHighSpeedFaresToNewTaiwanDollars(world: W): W
        fun reclassifyNightMarkets(world: W): W
        fun reclassifySightKinds(world: W): W
        fun reclassifyHarbours(world: W): W
        fun layGuideways(world: W): W
        fun layGauges(world: W): W
    }

    /**
     * Validates [saveVersion] and computes the exact decode plan (`SavedGame.init(from:)`).
     *
     * Refuses versions `< 1` and `> CURRENT_VERSION` with Swift's exact
     * diagnostic messages.
     */
    fun decodePlan(saveVersion: Long): DecodePlan {
        if (saveVersion < MINIMUM_VERSION.toLong()) {
            throw MultiRegionDecodingException("Save version $saveVersion does not exist.")
        }
        if (saveVersion > CURRENT_VERSION.toLong()) {
            throw MultiRegionDecodingException(
                "The save is version $saveVersion; this build reads up to version $CURRENT_VERSION.",
            )
        }
        val version = saveVersion.toInt()
        val migrations = ArrayList<MigrationStep>(7)
        if (version == SEED_BOUGHT_TILES_ROADS_VERSION) {
            migrations += MigrationStep.SEED_BOUGHT_TILES_ROADS
        }
        if (version < LEGACY_MONEY_BEFORE_VERSION) {
            migrations += MigrationStep.CONVERT_HIGH_SPEED_FARES_TO_NEW_TAIWAN_DOLLARS
        }
        if (version < RECLASSIFY_NIGHT_MARKETS_BEFORE_VERSION) {
            migrations += MigrationStep.RECLASSIFY_NIGHT_MARKETS
        }
        if (version < RECLASSIFY_SIGHT_KINDS_BEFORE_VERSION) {
            migrations += MigrationStep.RECLASSIFY_SIGHT_KINDS
        }
        if (version < RECLASSIFY_HARBOURS_BEFORE_VERSION) {
            migrations += MigrationStep.RECLASSIFY_HARBOURS
        }
        if (version < LAY_GUIDEWAYS_BEFORE_VERSION) {
            migrations += MigrationStep.LAY_GUIDEWAYS
        }
        if (version < LAY_GAUGES_BEFORE_VERSION) {
            migrations += MigrationStep.LAY_GAUGES
        }
        return DecodePlan(
            saveVersion = version,
            moneyDecodingScale = if (version < LEGACY_MONEY_BEFORE_VERSION) LEGACY_MONEY_SCALE else STANDARD_MONEY_SCALE,
            madeBeforeSpacing = version < MADE_BEFORE_SPACING_BEFORE_VERSION,
            migrations = migrations,
        )
    }

    /**
     * Validates `{"saveVersion": n, "world": ...}` and returns its [DecodePlan]
     * together with the raw `"world"` JSON value.
     */
    fun inspectEnvelope(json: JsonValue): Envelope {
        val container = MultiRegionJsonObject(json)
        val version = container.long("saveVersion")
        val plan = decodePlan(version)
        val worldJson = container.value("world")
        return Envelope(plan = plan, worldJson = worldJson)
    }

    fun inspectEnvelope(text: String): Envelope = inspectEnvelope(MultiRegionJson.parse(text))

    /**
     * Decodes a saved game and runs every applicable migration in Swift's exact
     * order (`SavedGame.init(from:)`).
     */
    fun <W> decode(json: JsonValue, hooks: MigrationHooks<W>): SavedGame<W> {
        val envelope = inspectEnvelope(json)
        var world = hooks.decodeWorld(
            json = envelope.worldJson,
            moneyDecodingScale = envelope.plan.moneyDecodingScale,
            madeBeforeSpacing = envelope.plan.madeBeforeSpacing,
        )
        for (step in envelope.plan.migrations) {
            world = when (step) {
                MigrationStep.SEED_BOUGHT_TILES_ROADS -> hooks.seedBoughtTilesRoads(world)
                MigrationStep.CONVERT_HIGH_SPEED_FARES_TO_NEW_TAIWAN_DOLLARS ->
                    hooks.convertHighSpeedFaresToNewTaiwanDollars(world)
                MigrationStep.RECLASSIFY_NIGHT_MARKETS -> hooks.reclassifyNightMarkets(world)
                MigrationStep.RECLASSIFY_SIGHT_KINDS -> hooks.reclassifySightKinds(world)
                MigrationStep.RECLASSIFY_HARBOURS -> hooks.reclassifyHarbours(world)
                MigrationStep.LAY_GUIDEWAYS -> hooks.layGuideways(world)
                MigrationStep.LAY_GAUGES -> hooks.layGauges(world)
            }
        }
        return SavedGame(world = world)
    }

    fun <W> decode(text: String, hooks: MigrationHooks<W>): SavedGame<W> =
        decode(MultiRegionJson.parse(text), hooks)

    /**
     * Encodes `{"saveVersion": 131, "world": ...}` (`SavedGame.encode(to:)`).
     */
    fun <W> encode(saved: SavedGame<W>, encodeWorld: (W) -> JsonValue): JsonValue = MultiRegionJson.obj(
        "saveVersion" to MultiRegionJson.number(CURRENT_VERSION.toLong()),
        "world" to encodeWorld(saved.world),
    )

    fun <W> encodeToString(saved: SavedGame<W>, encodeWorld: (W) -> JsonValue): String =
        MultiRegionJson.encode(encode(saved, encodeWorld))
}
