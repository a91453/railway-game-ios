package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.StationPassportJournalSpec as Spec

/*
 * Decision 2066: the arithmetic of the station passport, rule by rule the same as
 * iOS's (Sources/GamePresentation/StationPassportJournalEngine.swift). Every function
 * is pure, works on whole numbers alone and gives the same answer whatever order the
 * stations come in, so it may be called from any thread.
 */

/** One station of a map, visited or not, as the caller counts it. */
internal data class StationPassportInput(
    /** What names the station for good: the same text as on iOS, or the stamp looks different. */
    val id: String,
    val region: StationPassportRegion,
    val kind: StationPassportKind = StationPassportKind.ORDINARY,
    /** The stops passenger trains made here. */
    val stops: Long = 0,
    /** The people who got on or off here. */
    val passengers: Long = 0,
    /** Whether its stamp was collected before. */
    val isStamped: Boolean = false,
)

/** How a station's stamp looks: the same for good, whatever its level. */
internal data class StationPassportDesign(
    val frame: StationPassportFrame,
    /** Which of the palette's eight inks, from 0. */
    val colorSlot: Int,
    /** The motif in one number, 0 to 511: [rays], [rings] and [glyph]. */
    val motif: Int,
    /** The number on the stamp, 1 to 9,999. */
    val serial: Int,
) {
    /** The motif's rays, 3 to 10. */
    val rays: Int get() = Spec.MINIMUM_RAYS + motif % Spec.RAY_COUNT

    /** The motif's rings, 1 to 4. */
    val rings: Int get() = Spec.MINIMUM_RINGS + motif / Spec.RAY_COUNT % Spec.RING_COUNT

    /** Which of the sixteen glyphs is in the middle, from 0. */
    val glyph: Int get() = motif / (Spec.RAY_COUNT * Spec.RING_COUNT)

    /** The number as printed, in four digits. */
    val serialText: String get() = serial.toString().padStart(4, '0')
}

/** One page's stamp. */
internal data class StationPassportStamp(
    val id: String,
    val region: StationPassportRegion,
    val kind: StationPassportKind,
    /** 0 or more. */
    val stops: Long,
    /** 0 or more. */
    val passengers: Long,
    val level: StationPassportLevel,
    val design: StationPassportDesign,
    /** The stops still to make for the next level; 0 at gold. */
    val stopsToNext: Long,
    /** The people still to carry for bronze, the other way to it; `null` unless bronze is next. */
    val passengersToNext: Long?,
    /** How near the next level is, 0 to 999; 1,000 at gold. */
    val progressPermille: Long,
) {
    val isCollected: Boolean get() = level != StationPassportLevel.UNCOLLECTED
}

/** How many stamps are at each level. */
internal data class StationPassportLevelCounts(
    val uncollected: Int = 0,
    val ink: Int = 0,
    val bronze: Int = 0,
    val silver: Int = 0,
    val gold: Int = 0,
) {
    val collected: Int get() = ink + bronze + silver + gold
    val total: Int get() = uncollected + collected

    companion object {
        fun of(stamps: List<StationPassportStamp>): StationPassportLevelCounts {
            fun at(level: StationPassportLevel) = stamps.count { it.level == level }
            return StationPassportLevelCounts(
                uncollected = at(StationPassportLevel.UNCOLLECTED),
                ink = at(StationPassportLevel.INK),
                bronze = at(StationPassportLevel.BRONZE),
                silver = at(StationPassportLevel.SILVER),
                gold = at(StationPassportLevel.GOLD),
            )
        }
    }
}

/** One region's page. */
internal data class StationPassportRegionProgress(
    val region: StationPassportRegion,
    val counts: StationPassportLevelCounts,
    /** The share collected, rounded down; 0 for a region with no stations. */
    val collectedPermille: Long,
    val badge: StationPassportBadge,
    /** The stamps still to collect for the next badge; 0 with the last badge or no stations. */
    val stationsToNextBadge: Int,
    /** The region's stops, at most `Long.MAX_VALUE`. */
    val stops: Long,
    /** The region's people, at most `Long.MAX_VALUE`. */
    val passengers: Long,
)

/** The whole passport. */
internal data class StationPassportJournal(
    /** Each station once: by region, then by the bytes of its ID. */
    val stamps: List<StationPassportStamp>,
    /** All five regions, in the passport's order. */
    val regions: List<StationPassportRegionProgress>,
    val counts: StationPassportLevelCounts,
    val collectedPermille: Long,
    /** The five badges' worth, 0 to 20. */
    val points: Int,
    val rank: StationPassportRank,
    /** The points still to earn for the next rank; 0 at the last. */
    val pointsToNextRank: Int,
)

internal object StationPassportJournalEngine {
    // One stamp

    /**
     * The level [stops] and [passengers] earn. Someone who got on or off did so from a
     * train that stopped, and a stamp once collected is never taken back, so either is
     * ink at least.
     */
    fun level(stops: Long, passengers: Long, isStamped: Boolean): StationPassportLevel = when {
        stops >= StationPassportLevel.GOLD.requiredStops -> StationPassportLevel.GOLD
        stops >= StationPassportLevel.SILVER.requiredStops -> StationPassportLevel.SILVER
        stops >= StationPassportLevel.BRONZE.requiredStops || passengers >= Spec.BRONZE_PASSENGERS -> StationPassportLevel.BRONZE
        stops >= StationPassportLevel.INK.requiredStops || passengers > 0 || isStamped -> StationPassportLevel.INK
        else -> StationPassportLevel.UNCOLLECTED
    }

    /** FNV-1a over the ID, a separator and the region's name, in UTF-8. */
    fun stableHash(id: String, region: StationPassportRegion): ULong {
        var hash = Spec.FNV_OFFSET_BASIS
        fun add(byte: UByte) {
            hash = (hash xor byte.toULong()) * Spec.FNV_PRIME
        }
        id.encodeToByteArray().forEach { add(it.toUByte()) }
        add(Spec.HASH_SEPARATOR)
        region.rawValue.encodeToByteArray().forEach { add(it.toUByte()) }
        return hash
    }

    /**
     * The stamp's look. The number, the motif, the colour and the frame are each read
     * from what the one before left of the hash, so two stations look the same only
     * where all of it agrees. [kind] chooses among frames and nothing else: a station
     * that becomes a hub keeps its number.
     */
    fun design(id: String, region: StationPassportRegion, kind: StationPassportKind): StationPassportDesign {
        var rest = stableHash(id, region)
        fun take(count: ULong): Int {
            val digit = (rest % count).toInt()
            rest /= count
            return digit
        }
        val serial = take(Spec.SERIAL_COUNT) + 1
        val motif = take(Spec.MOTIF_COUNT)
        val colorSlot = take(Spec.COLOR_SLOT_COUNT)
        val frames = Spec.frames(region, kind)
        val frame = frames[take(frames.size.toULong())]
        return StationPassportDesign(frame, colorSlot, motif, serial)
    }

    /** One station's stamp. Counts below 0 are 0. */
    fun stamp(input: StationPassportInput): StationPassportStamp {
        val stops = maxOf(0L, input.stops)
        val passengers = maxOf(0L, input.passengers)
        val level = level(stops, passengers, input.isStamped)
        var stopsToNext = 0L
        var passengersToNext: Long? = null
        var progress = Spec.PERMILLE_SCALE
        level.next?.let { next ->
            // Below the next level the counts are below its numbers, so nothing here can
            // overflow.
            stopsToNext = next.requiredStops - stops
            progress = stops * Spec.PERMILLE_SCALE / next.requiredStops
            if (next == StationPassportLevel.BRONZE) {
                passengersToNext = Spec.BRONZE_PASSENGERS - passengers
                progress = maxOf(progress, passengers * Spec.PERMILLE_SCALE / Spec.BRONZE_PASSENGERS)
            }
        }
        return StationPassportStamp(
            id = input.id, region = input.region, kind = input.kind, stops = stops, passengers = passengers, level = level,
            design = design(input.id, input.region, input.kind),
            stopsToNext = stopsToNext, passengersToNext = passengersToNext, progressPermille = progress,
        )
    }

    // The passport

    /**
     * The passport of [stations]: every station there is to collect, the ones never
     * visited too, since they are what a region's share is of.
     *
     * A station without an ID is left out. One given twice in a region is one station:
     * its larger counts, its higher kind, and stamped if either is.
     */
    fun journal(stations: List<StationPassportInput>): StationPassportJournal {
        val stamps = merged(stations).map(::stamp)
        val regions = StationPassportRegion.entries.map { region -> progress(region, stamps.filter { it.region == region }) }
        val counts = StationPassportLevelCounts.of(stamps)
        val points = regions.sumOf { it.badge.rawValue }
        val rank = rank(points)
        return StationPassportJournal(
            stamps = stamps, regions = regions, counts = counts,
            collectedPermille = permille(counts.collected, counts.total),
            points = points, rank = rank, pointsToNextRank = rank.next?.let { it.requiredPoints - points } ?: 0,
        )
    }

    /** The highest rank [points] reach. */
    fun rank(points: Int): StationPassportRank =
        StationPassportRank.entries.lastOrNull { points >= it.requiredPoints } ?: StationPassportRank.NEWCOMER

    /**
     * The stations nearest their next level, at most [limit], in [region] or in all: the
     * furthest along first, then the fewest stops to go, then the passport's order. One
     * at gold has nothing left to reach.
     */
    fun recommendations(
        journal: StationPassportJournal,
        region: StationPassportRegion? = null,
        limit: Int = Spec.DEFAULT_RECOMMENDATIONS,
    ): List<StationPassportStamp> =
        journal.stamps
            .filter { it.level != StationPassportLevel.GOLD && (region == null || it.region == region) }
            // The stamps are in the passport's order and `sortedWith` keeps it among equals.
            .sortedWith(compareByDescending<StationPassportStamp> { it.progressPermille }.thenBy { it.stopsToNext })
            .take(maxOf(0, limit))

    // Parts

    private fun progress(region: StationPassportRegion, stamps: List<StationPassportStamp>): StationPassportRegionProgress {
        val counts = StationPassportLevelCounts.of(stamps)
        val share = permille(counts.collected, counts.total)
        val badge = StationPassportBadge.entries.last { share >= it.requiredPermille }
        val toNext = badge.next?.let { next ->
            // Rounded up: the first count whose share is enough; 0 of none.
            ((counts.total * next.requiredPermille + Spec.PERMILLE_SCALE - 1) / Spec.PERMILLE_SCALE).toInt() - counts.collected
        } ?: 0
        return StationPassportRegionProgress(
            region = region, counts = counts, collectedPermille = share, badge = badge, stationsToNextBadge = toNext,
            stops = stamps.fold(0L) { sum, stamp -> saturatingSum(sum, stamp.stops) },
            passengers = stamps.fold(0L) { sum, stamp -> saturatingSum(sum, stamp.passengers) },
        )
    }

    /** Numbers of stations in memory, so a thousand times one fits. */
    private fun permille(part: Int, whole: Int): Long = if (whole > 0) part * Spec.PERMILLE_SCALE / whole else 0

    /** The sum of two numbers 0 or more, at most `Long.MAX_VALUE`. */
    private fun saturatingSum(a: Long, b: Long): Long = if (a > Long.MAX_VALUE - b) Long.MAX_VALUE else a + b

    /** A station and the bytes of its ID, for the passport's order. */
    private class Keyed(val station: StationPassportInput) {
        val bytes = station.id.encodeToByteArray()
    }

    /** By region, then by bytes from 0 to 255: `String`'s own order is of UTF-16 units and is not Swift's. */
    private val passportOrder = Comparator<Keyed> { lhs, rhs ->
        val byRegion = lhs.station.region.compareTo(rhs.station.region)
        if (byRegion != 0) return@Comparator byRegion
        for (index in 0 until minOf(lhs.bytes.size, rhs.bytes.size)) {
            val byByte = lhs.bytes[index].toUByte().compareTo(rhs.bytes[index].toUByte())
            if (byByte != 0) return@Comparator byByte
        }
        lhs.bytes.size.compareTo(rhs.bytes.size)
    }

    /** [stations] in the passport's order, each once. */
    private fun merged(stations: List<StationPassportInput>): List<StationPassportInput> {
        val result = mutableListOf<StationPassportInput>()
        for (keyed in stations.filter { it.id.isNotEmpty() }.map(::Keyed).sortedWith(passportOrder)) {
            val station = keyed.station
            val last = result.lastOrNull()
            if (last != null && last.region == station.region && last.id == station.id) {
                result[result.lastIndex] = StationPassportInput(
                    id = last.id, region = last.region,
                    kind = maxOf(last.kind, station.kind),
                    stops = maxOf(last.stops, station.stops), passengers = maxOf(last.passengers, station.passengers),
                    isStamped = last.isStamped || station.isStamped,
                )
            } else {
                result += station
            }
        }
        return result
    }
}
