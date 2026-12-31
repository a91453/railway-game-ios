package io.github.a91453.railwaygame

/*
 * Decision 2066: the station passport's grades, stamp designs and regional
 * milestones, value by value the same as iOS's
 * (Sources/GamePresentation/StationPassportJournalSpec.swift). The arithmetic is
 * in StationPassportJournalEngine.kt.
 *
 * Everything is worked out from counts the caller has; nothing here is written to
 * a save. Counts are `Long`, ratios thousandths (`Permille`).
 *
 * Decision 2507's StationPassportPresenter.kt words it for the passport's page; iOS has
 * no screen for it yet. StationPassportJournalEngineTest reads
 * the Swift files and holds this one to them, so change the two together.
 */

/** The five maps, in the passport's order. */
internal enum class StationPassportRegion(val rawValue: String) {
    TAIWAN("taiwan"),
    HONG_KONG("hongKong"),
    KYUSHU_YAMAGUCHI("kyushuYamaguchi"),
    KANSAI("kansai"),
    ROVANIEMI("rovaniemi"),
}

/**
 * What a station is to a stamp collector, plainest first. A station that is several
 * of these is the last of them.
 */
internal enum class StationPassportKind(val rawValue: Int) {
    ORDINARY(0),

    /** Two lines or more meet here. */
    INTERCHANGE_HUB(1),

    /** A station of cultural or historical note. */
    CULTURAL_LANDMARK(2),

    /** A high-speed or Shinkansen station, or a line's end on the Arctic Circle's map. */
    SIGNATURE_TERMINUS(3),
}

/** How far a station's stamp has come. */
internal enum class StationPassportLevel(
    val rawValue: Int,
    /** The stops that earn it. */
    val requiredStops: Long,
) {
    UNCOLLECTED(0, 0),
    INK(1, 1),
    BRONZE(2, 10),
    SILVER(3, 50),
    GOLD(4, 200),
    ;

    /** The level after it; `null` after gold. */
    val next: StationPassportLevel? get() = entries.getOrNull(ordinal + 1)
}

/** The outline a stamp is printed in. */
internal enum class StationPassportFrame(val rawValue: String) {
    CIRCLE("circle"),
    OCTAGON("octagon"),
    STATION_WINDOW("stationWindow"),

    /** Rovaniemi's only. */
    SNOWFLAKE_ARCTIC("snowflakeArctic"),

    /** Japan's only. */
    VERMILION_TORII("vermilionTorii"),
}

/** How much of a region is collected. */
internal enum class StationPassportBadge(
    val rawValue: Int,
    /** The share of the region's stations that unlocks it. */
    val requiredPermille: Long,
) {
    LOCKED(0, 0),
    QUARTER(1, 250),
    HALF(2, 500),
    MOST(3, 800),
    COMPLETE(4, 1_000),
    ;

    /** The badge after it; `null` after the last. */
    val next: StationPassportBadge? get() = entries.getOrNull(ordinal + 1)
}

/**
 * The whole passport's rank, by the badges of the five regions: a region's badge is
 * worth its `rawValue`, so 20 points are all there are.
 */
internal enum class StationPassportRank(
    val rawValue: Int,
    val requiredPoints: Int,
    val titleZH: String,
    val titleEN: String,
    val titleJA: String,
) {
    NEWCOMER(0, 0, "初次啟程", "First Departure", "はじめての出発"),
    TRAVELLER(1, 1, "沿線旅人", "Line Traveller", "沿線の旅人"),
    REGULAR(2, 4, "鐵道常客", "Railway Regular", "鉄道の常連"),
    EXPLORER(3, 8, "路網探索家", "Network Explorer", "路線網の探検家"),
    EXPERT(4, 14, "集章達人", "Stamp Expert", "スタンプの達人"),
    LEGEND(5, 20, "全線傳奇", "Legend of Every Line", "全線の伝説"),
    ;

    /** The rank after it; `null` after the last. */
    val next: StationPassportRank? get() = entries.getOrNull(ordinal + 1)
}

/** The numbers of the contract that belong to no single case above. */
internal object StationPassportJournalSpec {
    /**
     * The people on and off that earn bronze as well as ten stops do. Silver and gold
     * are for stops alone.
     */
    const val BRONZE_PASSENGERS: Long = 1_000
    const val PERMILLE_SCALE: Long = 1_000

    /** How many stations are recommended when the caller does not say. */
    const val DEFAULT_RECOMMENDATIONS = 5

    /** FNV-1a, 64 bits. */
    const val FNV_OFFSET_BASIS: ULong = 0xcbf29ce484222325uL
    const val FNV_PRIME: ULong = 0x100000001b3uL

    /**
     * Between the station's ID and the region in what is hashed: no UTF-8 text has this
     * byte, so no two pairs read the same.
     */
    const val HASH_SEPARATOR: UByte = 0xffu

    /** A stamp's number is 1 to this, so that it has four digits and is never 0000. */
    const val SERIAL_COUNT: ULong = 9_999uL

    /** A motif: [RAY_COUNT] × [RING_COUNT] × [GLYPH_COUNT]. */
    const val MOTIF_COUNT: ULong = 512uL
    const val MINIMUM_RAYS = 3
    const val RAY_COUNT = 8
    const val MINIMUM_RINGS = 1
    const val RING_COUNT = 4
    const val GLYPH_COUNT = 16
    const val COLOR_SLOT_COUNT: ULong = 8uL

    /** The frames a stamp of [kind] in [region] may have; the station's ID picks one. */
    fun frames(region: StationPassportRegion, kind: StationPassportKind): List<StationPassportFrame> = when (kind) {
        StationPassportKind.ORDINARY -> listOf(StationPassportFrame.CIRCLE, StationPassportFrame.OCTAGON)
        StationPassportKind.INTERCHANGE_HUB -> listOf(StationPassportFrame.OCTAGON, StationPassportFrame.STATION_WINDOW)
        StationPassportKind.CULTURAL_LANDMARK -> when (region) {
            StationPassportRegion.TAIWAN, StationPassportRegion.HONG_KONG ->
                listOf(StationPassportFrame.CIRCLE, StationPassportFrame.STATION_WINDOW)
            StationPassportRegion.KYUSHU_YAMAGUCHI, StationPassportRegion.KANSAI -> listOf(StationPassportFrame.VERMILION_TORII)
            StationPassportRegion.ROVANIEMI -> listOf(StationPassportFrame.SNOWFLAKE_ARCTIC)
        }
        StationPassportKind.SIGNATURE_TERMINUS ->
            listOf(if (region == StationPassportRegion.ROVANIEMI) StationPassportFrame.SNOWFLAKE_ARCTIC else StationPassportFrame.STATION_WINDOW)
    }
}
