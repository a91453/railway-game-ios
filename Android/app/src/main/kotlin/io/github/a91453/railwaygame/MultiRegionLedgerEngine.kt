package io.github.a91453.railwaygame

import java.math.BigDecimal
import java.text.Normalizer

/*
 * Decision 2124: iOS decision 1479's ledger engine
 * (`Sources/GameCore/World/MultiRegionLedgerEngine.swift`), line for line,
 * and before it the value types it reads: decision 1245's contracts
 * (`MultiRegionContracts.swift`) and the parts of `Money`, `GameTime`,
 * `GeoAnchor`, `SeedDraw` and `LimitedRunningCurve` they stand on.
 *
 * Pure values and whole numbers only (`Long`, `Int`): nothing here reads a
 * clock, and every answer is a function of what it is given. GameCore stays
 * the authority: nothing in the game reads this yet.
 *
 * A Swift `init?` is `of(...)`, `null` when out of shape; a Swift `Codable`
 * is `toJson()` and `fromJson(...)`, which throws [IllegalArgumentException].
 */

// Whole numbers, times and places

/** An amount of in-game currency, in whole units (GameCore's `Money`). */
@JvmInline
internal value class Money(val amount: Long) : Comparable<Money> {
    override fun compareTo(other: Money): Int = amount.compareTo(other.amount)

    /** Throws [ArithmeticException] where Swift stops, when the sum does not fit. */
    operator fun plus(other: Money): Money = Money(Math.addExact(amount, other.amount))

    operator fun minus(other: Money): Money = Money(Math.subtractExact(amount, other.amount))

    companion object {
        val ZERO = Money(0)
    }
}

/** A point in game time, in whole game seconds since the game began (GameCore's `GameTime`). */
@JvmInline
internal value class GameTime(val seconds: Long) : Comparable<GameTime> {
    override fun compareTo(other: GameTime): Int = seconds.compareTo(other.seconds)

    companion object {
        const val SECONDS_PER_MINUTE: Long = 60
        const val SECONDS_PER_HOUR: Long = 60 * SECONDS_PER_MINUTE
        const val SECONDS_PER_DAY: Long = 24 * SECONDS_PER_HOUR
        val ZERO = GameTime(0)

        /** `value ÷ divisor` rounded down, for a positive [divisor]. */
        fun floorDivide(value: Long, divisor: Long): Long {
            val quotient = value / divisor
            return if (value % divisor < 0) quotient - 1 else quotient
        }
    }
}

/** A place in ten-millionths of a degree (GameCore's `GeoAnchor`). */
@ConsistentCopyVisibility
internal data class GeoAnchor private constructor(val latitude: Long, val longitude: Long) {
    fun toJson(): Map<String, Any?> = mapOf("latitude" to latitude, "longitude" to longitude)

    companion object {
        /** 90°: a pole. */
        const val MAXIMUM_LATITUDE: Long = 900_000_000

        /** 180°. */
        const val LONGITUDE_LIMIT: Long = 1_800_000_000

        /** The anchor, or `null` beyond ±90° or outside −180° up to, but not including, 180°. */
        fun of(latitude: Long, longitude: Long): GeoAnchor? =
            if (latitude in -MAXIMUM_LATITUDE..MAXIMUM_LATITUDE && longitude in -LONGITUDE_LIMIT..<LONGITUDE_LIMIT) {
                GeoAnchor(latitude, longitude)
            } else {
                null
            }

        fun fromJson(value: Any?): GeoAnchor {
            val fields = MultiRegionJson.Fields(value)
            return requireNotNull(of(fields.long("latitude"), fields.long("longitude"))) {
                "A latitude is within ±90° and a longitude from −180° up to 180°, in ten-millionths of a degree."
            }
        }
    }
}

/** GameCore's `LimitedRunningCurve.maximumSpeed`, in km/h. */
internal const val MULTI_REGION_MAXIMUM_SPEED_KMH: Long = 2000

/**
 * Draws from a seed (GameCore's `SeedDraw`, decision 69): FNV-1a, 32 bits,
 * over the UTF-8 of `seed|key`.
 */
internal class SeedDraw(val seed: UInt) {
    fun hash(key: String): UInt {
        var value = 2_166_136_261u
        for (byte in "$seed|$key".encodeToByteArray()) {
            value = value xor byte.toUByte().toUInt()
            value *= 16_777_619u
        }
        return value
    }

    /** A whole number in [range], from the hash of [key]. */
    fun roll(key: String, range: LongRange): Long =
        range.first + hash(key).toLong() % (range.last - range.first + 1)
}

/**
 * How Swift orders two strings: by the scalars of their composed (NFC)
 * forms. Kotlin's own order is by UTF-16 units and tells `が` written as one
 * scalar from the same written as two.
 */
internal fun compareAsSwift(first: String, second: String): Int {
    if (first == second) return 0
    val a = Normalizer.normalize(first, Normalizer.Form.NFC)
    val b = Normalizer.normalize(second, Normalizer.Form.NFC)
    var index = 0
    while (index < a.length && index < b.length) {
        val x = a.codePointAt(index)
        val y = b.codePointAt(index)
        if (x != y) return x.compareTo(y)
        index += Character.charCount(x)
    }
    return a.length.compareTo(b.length)
}

// Regions

/**
 * A region of the game: one map, played one at a time. The four maps the
 * game has keep the names their games were saved under; the five regions of
 * Japan after them are named but not open yet.
 */
internal enum class RegionID(val rawValue: String) {
    TAIWAN("taiwan"),
    HONG_KONG("hongKong"),
    ROVANIEMI("rovaniemi"),

    /** Kyushu and Yamaguchi: the map opened round Fukuoka. */
    FUKUOKA("fukuoka"),

    /** Kyoto, Osaka and Kobe, with their prefectures round them. */
    JP_KANSAI("jp-kansai"),

    /** Nagoya and the Tokaido between Kansai and Tokyo. */
    JP_NAGOYA("jp-nagoya"),

    /** Tokyo and the cities round it. */
    JP_TOKYO("jp-tokyo"),

    /** Okayama and Hiroshima, between Kansai and Yamaguchi. */
    JP_SANYO("jp-sanyo"),

    /** Tsuruga, Fukui and Kanazawa. */
    JP_HOKURIKU("jp-hokuriku"),
    ;

    val isJapanRegion: Boolean
        get() = when (this) {
            TAIWAN, HONG_KONG, ROVANIEMI -> false
            FUKUOKA, JP_KANSAI, JP_NAGOYA, JP_TOKYO, JP_SANYO, JP_HOKURIKU -> true
        }

    /** Whether a game can be played on it today. */
    val isOpenForGameplay: Boolean
        get() = when (this) {
            TAIWAN, HONG_KONG, ROVANIEMI, FUKUOKA -> true
            JP_KANSAI, JP_NAGOYA, JP_TOKYO, JP_SANYO, JP_HOKURIKU -> false
        }

    companion object {
        fun fromRaw(rawValue: String): RegionID? = entries.firstOrNull { it.rawValue == rawValue }

        fun fromJson(value: Any?): RegionID =
            requireNotNull(fromRaw(MultiRegionJson.string(value))) { "No region is named $value" }
    }
}

// Border portals

/**
 * Where a railway leaves one region's map for the next: the point on the
 * line the two maps meet at, and how a train crosses it. A portal joins two
 * regions both ways; [fromRegion] and [toRegion] only say which way
 * [headingDegrees] points.
 */
@ConsistentCopyVisibility
internal data class BorderPortalSpec private constructor(
    /** Its name, `portal-<place>`. */
    val id: String,
    val fromRegion: RegionID,
    val toRegion: RegionID,
    val position: GeoAnchor,
    /** Which way a train from [fromRegion] to [toRegion] runs there, degrees clockwise from north, `0..<360`. */
    val headingDegrees: Int,
    /** The systems whose lines run through it, at least one, none twice. */
    val systemIDs: List<String>,
    /** The tunnel a train is in while it crosses; `null` where the line crosses in the open. */
    val tunnelSectionID: String?,
    /** The speed a train is handed over at no faster than, in km/h. */
    val handoverSpeedLimitKmh: Long,
) {
    /** Whether it joins [a] and [b], either way round. */
    fun connects(a: RegionID, b: RegionID): Boolean =
        (fromRegion == a && toRegion == b) || (fromRegion == b && toRegion == a)

    /** The region on its other side from [region], `null` when it does not touch [region]. */
    fun regionAcross(region: RegionID): RegionID? = when (region) {
        fromRegion -> toRegion
        toRegion -> fromRegion
        else -> null
    }

    /** Which way a train leaving [region] through it runs; `null` when it does not touch [region]. */
    fun headingLeaving(region: RegionID): Int? = when (region) {
        fromRegion -> headingDegrees
        toRegion -> (headingDegrees + 180) % 360
        else -> null
    }

    fun toJson(): Map<String, Any?> = mapOf(
        "id" to id, "fromRegion" to fromRegion.rawValue, "toRegion" to toRegion.rawValue,
        "latitude" to position.latitude, "longitude" to position.longitude, "headingDegrees" to headingDegrees,
        "systemIDs" to systemIDs, "tunnelSectionID" to tunnelSectionID, "handoverSpeedLimitKmh" to handoverSpeedLimitKmh,
    )

    companion object {
        /** The portal, or `null` when any part is out of shape. */
        fun of(
            id: String, fromRegion: RegionID, toRegion: RegionID, position: GeoAnchor, headingDegrees: Int,
            systemIDs: List<String>, tunnelSectionID: String?, handoverSpeedLimitKmh: Long,
        ): BorderPortalSpec? {
            if (id.isEmpty() || fromRegion == toRegion || headingDegrees !in 0..<360 ||
                systemIDs.isEmpty() || systemIDs.any { it.isEmpty() } || !isUnique(systemIDs) ||
                tunnelSectionID?.isEmpty() == true || handoverSpeedLimitKmh !in 1..MULTI_REGION_MAXIMUM_SPEED_KMH
            ) {
                return null
            }
            return BorderPortalSpec(
                id, fromRegion, toRegion, position, headingDegrees, systemIDs.toList(), tunnelSectionID, handoverSpeedLimitKmh,
            )
        }

        fun isUnique(names: List<String>): Boolean = names.toSet().size == names.size

        fun fromJson(value: Any?): BorderPortalSpec {
            val fields = MultiRegionJson.Fields(value)
            val portal = of(
                id = fields.string("id"),
                fromRegion = RegionID.fromJson(fields["fromRegion"]),
                toRegion = RegionID.fromJson(fields["toRegion"]),
                position = GeoAnchor.fromJson(value),
                headingDegrees = fields.int("headingDegrees"),
                systemIDs = fields.list("systemIDs", MultiRegionJson::string),
                tunnelSectionID = fields.stringOrNull("tunnelSectionID"),
                handoverSpeedLimitKmh = fields.long("handoverSpeedLimitKmh"),
            )
            return requireNotNull(portal) {
                "A portal has a name, two regions, a heading in 0..<360, its systems once each and a speed limit within the game's."
            }
        }
    }
}

/**
 * The portals between the regions of Japan. Each point is where the line
 * meets the next region's map, measured on OpenStreetMap's tracks
 * (© OpenStreetMap contributors, ODbL 1.0; `docs/decisions/1245.md`).
 */
internal object BorderPortalCatalog {
    /** The five portals of the regions of Japan, Kyushu's first, then eastward. */
    val JAPAN: List<BorderPortalSpec> = listOf(
        // The Oze River bridge between Iwakuni Tunnel (Yamaguchi) and Otake Tunnel (Hiroshima).
        portal(
            "portal-kanmon", RegionID.FUKUOKA, RegionID.JP_SANYO, 342_275_036, 1_321_866_577, 29,
            "sanyoshinkansen", "sanyo-iwakuni-tunnel", 300,
        ),
        // Kobe Tunnel, the first west of Shin-Kobe: Shin-Kobe is Kansai's.
        portal(
            "portal-sanyo-kansai", RegionID.JP_SANYO, RegionID.JP_KANSAI, 346_978_189, 1_351_523_830, 80,
            "sanyoshinkansen", "sanyo-kobe-tunnel", 275,
        ),
        // Shiga is Kansai's, so the border with Gifu, east of Maibara (the tunnel there has no name on the map).
        portal(
            "portal-tokaido-central", RegionID.JP_KANSAI, RegionID.JP_NAGOYA, 353_610_561, 1_364_133_866, 95,
            "tokaidoshinkansen", null, 285,
        ),
        // Shin-Tanna Tunnel, Atami to Mishima.
        portal(
            "portal-tokaido-east", RegionID.JP_NAGOYA, RegionID.JP_TOKYO, 351_039_112, 1_390_197_404, 98,
            "tokaidoshinkansen", "tokaido-shin-tanna-tunnel", 285,
        ),
        // Shin-Hokuriku Tunnel, north of Tsuruga.
        portal(
            "portal-hokuriku-south", RegionID.JP_KANSAI, RegionID.JP_HOKURIKU, 357_476_813, 1_361_350_306, 17,
            "hokurikushinkansen", "hokuriku-shin-hokuriku-tunnel", 260,
        ),
    )

    /** Every portal the game knows. */
    val ALL: List<BorderPortalSpec> get() = JAPAN

    fun portal(id: String, portals: List<BorderPortalSpec> = ALL): BorderPortalSpec? = portals.firstOrNull { it.id == id }

    /** The portals that [region] has, in their order. */
    fun portalsTouching(region: RegionID, portals: List<BorderPortalSpec> = ALL): List<BorderPortalSpec> =
        portals.filter { it.regionAcross(region) != null }

    /** The portals between [a] and [b], in their order. */
    fun portalsBetween(a: RegionID, b: RegionID, portals: List<BorderPortalSpec> = ALL): List<BorderPortalSpec> =
        portals.filter { it.connects(a, b) }

    /** The regions a railway through one of [portals] reaches from [region], each once, in [RegionID]'s order. */
    fun neighbours(region: RegionID, portals: List<BorderPortalSpec> = ALL): List<RegionID> {
        val across = portals.mapNotNull { it.regionAcross(region) }
        return RegionID.entries.filter { it in across }
    }

    private fun portal(
        id: String, from: RegionID, to: RegionID, latitude: Long, longitude: Long, heading: Int, system: String, tunnel: String?, kmh: Long,
    ): BorderPortalSpec = checkNotNull(
        GeoAnchor.of(latitude, longitude)?.let { BorderPortalSpec.of(id, from, to, it, heading, listOf(system), tunnel, kmh) },
    ) { "BorderPortalCatalog: $id is out of shape" }
}

// The record of a region the player is not on

/** A part of the day a line's service is counted in. */
internal enum class ServicePeriod(val rawValue: String) {
    MORNING_PEAK("morningPeak"),
    OFF_PEAK("offPeak"),
    EVENING_PEAK("eveningPeak"),
    LATE_NIGHT("lateNight"),
    ;

    companion object {
        /** Whether [periods] follow the order of [entries], none twice. */
        fun inOrder(periods: List<ServicePeriod>): Boolean = periods.zipWithNext().all { (first, second) -> first < second }

        fun fromJson(value: Any?): ServicePeriod {
            val raw = MultiRegionJson.string(value)
            return requireNotNull(entries.firstOrNull { it.rawValue == raw }) { "No part of the day is named $raw" }
        }
    }
}

/**
 * How a region ran, kept when the player leaves it for another (and at each
 * midnight), so it can go on in figures while no train of it moves.
 */
@ConsistentCopyVisibility
internal data class RegionStatisticalSnapshot private constructor(
    val regionID: RegionID,
    /** When it was taken, in game seconds, `0` or later. */
    val capturedAtSeconds: Long,
    /** A day's fares and other takings, `0` or more. */
    val dailyRevenue: Money,
    /** A day's running costs, `0` or more. */
    val dailyOperatingCost: Money,
    /** How much its cities grow in a day, per ten thousand; below zero when they shrink. */
    val cityGrowthRate: Long,
    /** Each line's service, each line once. */
    val lineMetrics: List<LineMetrics>,
    /** The passengers and trains through each of its portals, each portal once. */
    val portalFlows: List<PortalFlow>,
) {
    fun toJson(): Map<String, Any?> = mapOf(
        "regionID" to regionID.rawValue, "capturedAtSeconds" to capturedAtSeconds, "dailyRevenue" to dailyRevenue.amount,
        "dailyOperatingCost" to dailyOperatingCost.amount, "cityGrowthRate" to cityGrowthRate,
        "lineMetrics" to lineMetrics.map { it.toJson() }, "portalFlows" to portalFlows.map { it.toJson() },
    )

    /** A line's service through the day. */
    @ConsistentCopyVisibility
    data class LineMetrics private constructor(
        val lineID: String,
        /** Its service in each part of the day it runs in, in [ServicePeriod]'s order, each part once. */
        val periods: List<PeriodMetrics>,
    ) {
        fun toJson(): Map<String, Any?> = mapOf("lineID" to lineID, "periods" to periods.map { it.toJson() })

        companion object {
            /** The line's figures, or `null` for an empty name or parts of the day out of order or twice. */
            fun of(lineID: String, periods: List<PeriodMetrics>): LineMetrics? =
                if (lineID.isEmpty() || !ServicePeriod.inOrder(periods.map { it.period })) null else LineMetrics(lineID, periods.toList())

            fun fromJson(value: Any?): LineMetrics {
                val fields = MultiRegionJson.Fields(value)
                return requireNotNull(of(fields.string("lineID"), fields.listOrEmpty("periods", PeriodMetrics::fromJson))) {
                    "A line has a name and its parts of the day in order, each once."
                }
            }
        }
    }

    /** A line's service in one part of the day. */
    @ConsistentCopyVisibility
    data class PeriodMetrics private constructor(
        val period: ServicePeriod,
        /** Seconds between its trains, `0` when none runs. */
        val headwaySeconds: Long,
        /** Seats an hour, each way. */
        val seatsPerHour: Long,
        /** The share of its trains on time, per-mille: `0..1000`. */
        val onTimePerMille: Int,
        /** How late its trains were on average, in seconds. */
        val averageDelaySeconds: Long,
        /** How many of its trains were how late. */
        val delays: DelaySpread,
    ) {
        fun toJson(): Map<String, Any?> = mapOf(
            "period" to period.rawValue, "headwaySeconds" to headwaySeconds, "seatsPerHour" to seatsPerHour,
            "onTimePerMille" to onTimePerMille, "averageDelaySeconds" to averageDelaySeconds, "delays" to delays.toJson(),
        )

        companion object {
            /** The figures, or `null` when one is below zero or the on-time share is over 1000. */
            fun of(
                period: ServicePeriod, headwaySeconds: Long, seatsPerHour: Long, onTimePerMille: Int, averageDelaySeconds: Long,
                delays: DelaySpread,
            ): PeriodMetrics? =
                if (headwaySeconds < 0 || seatsPerHour < 0 || onTimePerMille !in 0..1000 || averageDelaySeconds < 0) {
                    null
                } else {
                    PeriodMetrics(period, headwaySeconds, seatsPerHour, onTimePerMille, averageDelaySeconds, delays)
                }

            fun fromJson(value: Any?): PeriodMetrics {
                val fields = MultiRegionJson.Fields(value)
                val metrics = of(
                    period = ServicePeriod.fromJson(fields["period"]),
                    headwaySeconds = fields.long("headwaySeconds"),
                    seatsPerHour = fields.long("seatsPerHour"),
                    onTimePerMille = fields.int("onTimePerMille"),
                    averageDelaySeconds = fields.longOrNull("averageDelaySeconds") ?: 0,
                    delays = fields["delays"]?.let(DelaySpread::fromJson) ?: DelaySpread.EMPTY,
                )
                return requireNotNull(metrics) { "A part of the day's figures are 0 or more, its on-time share at most 1000 per mille." }
            }
        }
    }

    /** How many trains were how late: within a minute, five, fifteen, or more. */
    @ConsistentCopyVisibility
    data class DelaySpread private constructor(
        val withinOneMinute: Long,
        val withinFiveMinutes: Long,
        val withinFifteenMinutes: Long,
        val overFifteenMinutes: Long,
    ) {
        fun toJson(): Map<String, Any?> = mapOf(
            "withinOneMinute" to withinOneMinute, "withinFiveMinutes" to withinFiveMinutes,
            "withinFifteenMinutes" to withinFifteenMinutes, "overFifteenMinutes" to overFifteenMinutes,
        )

        companion object {
            /** No trains. */
            val EMPTY = DelaySpread(0, 0, 0, 0)

            /** The counts, or `null` when one is below zero. */
            fun of(withinOneMinute: Long, withinFiveMinutes: Long, withinFifteenMinutes: Long, overFifteenMinutes: Long): DelaySpread? =
                if (withinOneMinute < 0 || withinFiveMinutes < 0 || withinFifteenMinutes < 0 || overFifteenMinutes < 0) {
                    null
                } else {
                    DelaySpread(withinOneMinute, withinFiveMinutes, withinFifteenMinutes, overFifteenMinutes)
                }

            fun fromJson(value: Any?): DelaySpread {
                val fields = MultiRegionJson.Fields(value)
                val spread = of(
                    fields.longOrNull("withinOneMinute") ?: 0, fields.longOrNull("withinFiveMinutes") ?: 0,
                    fields.longOrNull("withinFifteenMinutes") ?: 0, fields.longOrNull("overFifteenMinutes") ?: 0,
                )
                return requireNotNull(spread) { "Trains are counted 0 or more." }
            }
        }
    }

    /** The passengers and trains through one portal of the region, a day. */
    @ConsistentCopyVisibility
    data class PortalFlow private constructor(
        /** The portal ([BorderPortalSpec.id]). */
        val portalID: String,
        /** Passengers a day leaving the region through it. */
        val outboundPassengers: Long,
        /** Passengers a day coming into the region through it. */
        val inboundPassengers: Long,
        /** Its trains' headways each way, in each part of the day there are any, in [ServicePeriod]'s order. */
        val headways: List<PortalHeadway>,
    ) {
        fun toJson(): Map<String, Any?> = mapOf(
            "portalID" to portalID, "outboundPassengers" to outboundPassengers, "inboundPassengers" to inboundPassengers,
            "headways" to headways.map { it.toJson() },
        )

        companion object {
            /** The flow, or `null` for an empty portal name, a count below zero, or parts of the day out of order or twice. */
            fun of(portalID: String, outboundPassengers: Long, inboundPassengers: Long, headways: List<PortalHeadway>): PortalFlow? =
                if (portalID.isEmpty() || outboundPassengers < 0 || inboundPassengers < 0 ||
                    !ServicePeriod.inOrder(headways.map { it.period })
                ) {
                    null
                } else {
                    PortalFlow(portalID, outboundPassengers, inboundPassengers, headways.toList())
                }

            fun fromJson(value: Any?): PortalFlow {
                val fields = MultiRegionJson.Fields(value)
                val flow = of(
                    fields.string("portalID"), fields.longOrNull("outboundPassengers") ?: 0, fields.longOrNull("inboundPassengers") ?: 0,
                    fields.listOrEmpty("headways", PortalHeadway::fromJson),
                )
                return requireNotNull(flow) { "A portal's flow names it, counts 0 or more and has its parts of the day in order, each once." }
            }
        }
    }

    /** Seconds between the trains through a portal each way in one part of the day, `0` when none runs that way. */
    @ConsistentCopyVisibility
    data class PortalHeadway private constructor(
        val period: ServicePeriod,
        val outboundHeadwaySeconds: Long,
        val inboundHeadwaySeconds: Long,
    ) {
        fun toJson(): Map<String, Any?> = mapOf(
            "period" to period.rawValue, "outboundHeadwaySeconds" to outboundHeadwaySeconds, "inboundHeadwaySeconds" to inboundHeadwaySeconds,
        )

        companion object {
            /** The headways, or `null` when one is below zero. */
            fun of(period: ServicePeriod, outboundHeadwaySeconds: Long, inboundHeadwaySeconds: Long): PortalHeadway? =
                if (outboundHeadwaySeconds < 0 || inboundHeadwaySeconds < 0) {
                    null
                } else {
                    PortalHeadway(period, outboundHeadwaySeconds, inboundHeadwaySeconds)
                }

            fun fromJson(value: Any?): PortalHeadway {
                val fields = MultiRegionJson.Fields(value)
                val headway = of(
                    ServicePeriod.fromJson(fields["period"]), fields.longOrNull("outboundHeadwaySeconds") ?: 0,
                    fields.longOrNull("inboundHeadwaySeconds") ?: 0,
                )
                return requireNotNull(headway) { "A portal's headways are 0 or more." }
            }
        }
    }

    companion object {
        /** An empty record of [regionID], taken at second 0. */
        fun emptyLedgerFor(regionID: RegionID): RegionStatisticalSnapshot =
            RegionStatisticalSnapshot(regionID, 0, Money.ZERO, Money.ZERO, 0, emptyList(), emptyList())

        /** The record, or `null` when a time or an amount is below zero or a line or a portal is in it twice. */
        fun of(
            regionID: RegionID, capturedAtSeconds: Long, dailyRevenue: Money, dailyOperatingCost: Money, cityGrowthRate: Long,
            lineMetrics: List<LineMetrics>, portalFlows: List<PortalFlow>,
        ): RegionStatisticalSnapshot? {
            if (capturedAtSeconds < 0 || dailyRevenue < Money.ZERO || dailyOperatingCost < Money.ZERO ||
                !BorderPortalSpec.isUnique(lineMetrics.map { it.lineID }) || !BorderPortalSpec.isUnique(portalFlows.map { it.portalID })
            ) {
                return null
            }
            return RegionStatisticalSnapshot(
                regionID, capturedAtSeconds, dailyRevenue, dailyOperatingCost, cityGrowthRate, lineMetrics.toList(), portalFlows.toList(),
            )
        }

        /** Reads a record; everything but the region and its time may be left out. */
        fun fromJson(value: Any?): RegionStatisticalSnapshot {
            val fields = MultiRegionJson.Fields(value)
            val snapshot = of(
                regionID = RegionID.fromJson(fields["regionID"]),
                capturedAtSeconds = fields.long("capturedAtSeconds"),
                dailyRevenue = fields.moneyOrNull("dailyRevenue") ?: Money.ZERO,
                dailyOperatingCost = fields.moneyOrNull("dailyOperatingCost") ?: Money.ZERO,
                cityGrowthRate = fields.longOrNull("cityGrowthRate") ?: 0,
                lineMetrics = fields.listOrEmpty("lineMetrics", LineMetrics::fromJson),
                portalFlows = fields.listOrEmpty("portalFlows", PortalFlow::fromJson),
            )
            return requireNotNull(snapshot) { "A region's record has no time or amount below zero, and each line and portal once." }
        }
    }
}

// A train crossing a portal

/**
 * A train handed from one region's map to the next through a portal: what
 * it is, when it crosses, who is aboard, and, when the player is riding or
 * driving it, how to go on doing so on the other side.
 */
@ConsistentCopyVisibility
internal data class PortalHandover private constructor(
    /** The portal ([BorderPortalSpec.id]). */
    val portalID: String,
    val fromRegion: RegionID,
    val toRegion: RegionID,
    val direction: Direction,
    /** Its train number, the same on both maps (`Nozomi 1`). */
    val trainNumber: String,
    /** Its service (`nozomi`, `hikari`, `kodama`, `mizuho`, `sakura`). */
    val serviceTier: String,
    /** Its rolling stock, as the game's train list names it. */
    val rollingStockID: String,
    /** Its cars, `1` or more. */
    val carCount: Int,
    /** When it crosses, in game seconds, `0` or later: one clock for every region. */
    val crossingTimeSeconds: Long,
    /** How late it crosses against its timetable, in seconds; below zero when early. */
    val delaySeconds: Long,
    val aboardPassengers: AboardPassengers,
    /** Set while the player's camera follows it, so it follows it on. */
    val cameraFollowToken: String?,
    /** Its power notch while the player drives it, `0` or more. */
    val manualDriveThrottle: Int?,
    /** Its brake step while the player drives it, `0` or more; never with power on. */
    val brakeStep: Int?,
    /** Its speed while the player drives it, in km/h: `0..`[MULTI_REGION_MAXIMUM_SPEED_KMH]. */
    val speedKmh: Long?,
) {
    /** Which way it runs on its line: toward the line's origin (up) or away from it (down). */
    enum class Direction(val rawValue: String) {
        UP("up"),
        DOWN("down"),
        ;

        companion object {
            fun fromJson(value: Any?): Direction {
                val raw = MultiRegionJson.string(value)
                return requireNotNull(entries.firstOrNull { it.rawValue == raw }) { "No direction is named $raw" }
            }
        }
    }

    /** The passengers aboard: all of them, and how many of them are bound for each hub of the region it is going into. */
    @ConsistentCopyVisibility
    data class AboardPassengers private constructor(
        val total: Long,
        /** Each hub once; together at most [total] (the rest go on past the region's hubs). */
        val byHub: List<HubCount>,
    ) {
        fun toJson(): Map<String, Any?> = mapOf("total" to total, "byHub" to byHub.map { it.toJson() })

        companion object {
            /** No one aboard. */
            val EMPTY = AboardPassengers(0, emptyList())

            /** The count, or `null` when one is below zero, a hub is in it twice, or the hubs hold more than [total]. */
            fun of(total: Long, byHub: List<HubCount>): AboardPassengers? {
                if (total < 0 || !BorderPortalSpec.isUnique(byHub.map { it.hubID })) return null
                var sum = 0L
                for (hub in byHub) sum = checkedSum(sum, hub.passengers) ?: return null
                return if (sum <= total) AboardPassengers(total, byHub.toList()) else null
            }

            fun fromJson(value: Any?): AboardPassengers {
                val fields = MultiRegionJson.Fields(value)
                return requireNotNull(of(fields.long("total"), fields.listOrEmpty("byHub", HubCount::fromJson))) {
                    "The passengers aboard are 0 or more, each hub once, the hubs together at most the total."
                }
            }
        }
    }

    /** The passengers bound for one hub. */
    @ConsistentCopyVisibility
    data class HubCount private constructor(
        /** The hub, as the region's map names its station. */
        val hubID: String,
        val passengers: Long,
    ) {
        fun toJson(): Map<String, Any?> = mapOf("hubID" to hubID, "passengers" to passengers)

        companion object {
            /** The count, or `null` for an unnamed hub or one below zero. */
            fun of(hubID: String, passengers: Long): HubCount? =
                if (hubID.isEmpty() || passengers < 0) null else HubCount(hubID, passengers)

            fun fromJson(value: Any?): HubCount {
                val fields = MultiRegionJson.Fields(value)
                return requireNotNull(of(fields.string("hubID"), fields.long("passengers"))) { "A hub has a name and 0 or more passengers." }
            }
        }
    }

    /** Whether it crosses through [portal]: the portal it names, between the two regions the portal joins. */
    fun crosses(portal: BorderPortalSpec): Boolean = portal.id == portalID && portal.connects(fromRegion, toRegion)

    /** Whether the player is riding or driving it, so the next map takes the camera or the cab over. */
    val isFollowed: Boolean
        get() = cameraFollowToken != null || manualDriveThrottle != null || brakeStep != null || speedKmh != null

    fun toJson(): Map<String, Any?> = mapOf(
        "portalID" to portalID, "fromRegion" to fromRegion.rawValue, "toRegion" to toRegion.rawValue, "direction" to direction.rawValue,
        "trainNumber" to trainNumber, "serviceTier" to serviceTier, "rollingStockID" to rollingStockID, "carCount" to carCount,
        "crossingTimeSeconds" to crossingTimeSeconds, "delaySeconds" to delaySeconds, "aboardPassengers" to aboardPassengers.toJson(),
        "cameraFollowToken" to cameraFollowToken, "manualDriveThrottle" to manualDriveThrottle, "brakeStep" to brakeStep,
        "speedKmh" to speedKmh,
    )

    companion object {
        /**
         * The handover, or `null` when any part is out of shape: an empty name, one region on both sides, no
         * cars, a time before second 0, an empty camera token, a notch or a speed below zero, power and brake
         * together, or a speed over the game's.
         */
        fun of(
            portalID: String, fromRegion: RegionID, toRegion: RegionID, direction: Direction, trainNumber: String, serviceTier: String,
            rollingStockID: String, carCount: Int, crossingTimeSeconds: Long, delaySeconds: Long, aboardPassengers: AboardPassengers,
            cameraFollowToken: String? = null, manualDriveThrottle: Int? = null, brakeStep: Int? = null, speedKmh: Long? = null,
        ): PortalHandover? {
            val power = manualDriveThrottle ?: 0
            val brake = brakeStep ?: 0
            if (portalID.isEmpty() || fromRegion == toRegion || trainNumber.isEmpty() || serviceTier.isEmpty() || rollingStockID.isEmpty() ||
                carCount < 1 || crossingTimeSeconds < 0 || cameraFollowToken?.isEmpty() == true ||
                power < 0 || brake < 0 || (power > 0 && brake > 0) ||
                (speedKmh != null && speedKmh !in 0..MULTI_REGION_MAXIMUM_SPEED_KMH)
            ) {
                return null
            }
            return PortalHandover(
                portalID, fromRegion, toRegion, direction, trainNumber, serviceTier, rollingStockID, carCount, crossingTimeSeconds,
                delaySeconds, aboardPassengers, cameraFollowToken, manualDriveThrottle, brakeStep, speedKmh,
            )
        }

        /** Reads a handover; its delay, its passengers and what the player was doing on it may be left out. */
        fun fromJson(value: Any?): PortalHandover {
            val fields = MultiRegionJson.Fields(value)
            val handover = of(
                portalID = fields.string("portalID"),
                fromRegion = RegionID.fromJson(fields["fromRegion"]),
                toRegion = RegionID.fromJson(fields["toRegion"]),
                direction = Direction.fromJson(fields["direction"]),
                trainNumber = fields.string("trainNumber"),
                serviceTier = fields.string("serviceTier"),
                rollingStockID = fields.string("rollingStockID"),
                carCount = fields.int("carCount"),
                crossingTimeSeconds = fields.long("crossingTimeSeconds"),
                delaySeconds = fields.longOrNull("delaySeconds") ?: 0,
                aboardPassengers = fields["aboardPassengers"]?.let(AboardPassengers::fromJson) ?: AboardPassengers.EMPTY,
                cameraFollowToken = fields.stringOrNull("cameraFollowToken"),
                manualDriveThrottle = fields.intOrNull("manualDriveThrottle"),
                brakeStep = fields.intOrNull("brakeStep"),
                speedKmh = fields.longOrNull("speedKmh"),
            )
            return requireNotNull(handover) {
                "A handover names its portal, two regions, its train and at least one car, and its cab within the game's limits."
            }
        }
    }
}

// Coding

/**
 * JSON as the iOS types write it with sorted keys: a key whose value is
 * `null` is left out and `/` is escaped. Text is read with [StyleJson].
 */
internal object MultiRegionJson {
    fun parse(text: String): Any? = StyleJson.parse(text)

    fun write(value: Any?): String = StringBuilder().also { write(value, it) }.toString()

    private fun write(value: Any?, out: StringBuilder) {
        when (value) {
            is Map<*, *> -> {
                val items = value.entries.filter { it.value != null }.map { it.key as String to it.value }.sortedBy { it.first }
                out.append('{')
                items.forEachIndexed { index, (key, item) ->
                    if (index > 0) out.append(',')
                    write(key, out)
                    out.append(':')
                    write(item, out)
                }
                out.append('}')
            }
            is List<*> -> {
                out.append('[')
                value.forEachIndexed { index, item ->
                    if (index > 0) out.append(',')
                    write(item, out)
                }
                out.append(']')
            }
            is String -> {
                out.append('"')
                for (character in value) {
                    when (character) {
                        '"' -> out.append("\\\"")
                        '\\' -> out.append("\\\\")
                        '/' -> out.append("\\/")
                        '\b' -> out.append("\\b")
                        '\u000C' -> out.append("\\f")
                        '\n' -> out.append("\\n")
                        '\r' -> out.append("\\r")
                        '\t' -> out.append("\\t")
                        else -> if (character < ' ') {
                            out.append("\\u").append(character.code.toString(16).padStart(4, '0'))
                        } else {
                            out.append(character)
                        }
                    }
                }
                out.append('"')
            }
            is Long, is Int -> out.append(value)
            else -> throw IllegalArgumentException("Not a value the regions' types write: $value")
        }
    }

    fun string(value: Any?): String = requireNotNull(value as? String) { "Expected a text, not $value" }

    /** A whole number, however it is written (`10`, `10.0`, `1e1`); nothing else, and none that does not fit. */
    fun long(value: Any?): Long {
        val text = requireNotNull(value as? StyleJsonNumber) { "Expected a number, not $value" }.text
        require(NUMBER.matches(text)) { "Not a number: $text" }
        if (text.none { it in ".eE" }) return requireNotNull(text.toLongOrNull()) { "Does not fit: $text" }
        val number = requireNotNull(text.toBigDecimalOrNull()?.stripTrailingZeros()) { "Does not fit: $text" }
        // Looked at before it is written out: 1e999999999 has a billion digits.
        require(number.signum() == 0 || number.scale() in -MAXIMUM_DIGITS..0) { "Not a whole number that fits: $text" }
        return if (number.signum() == 0) 0 else requireWhole(number, text)
    }

    private fun requireWhole(number: BigDecimal, text: String): Long =
        requireNotNull(number.toPlainString().toLongOrNull()) { "Does not fit: $text" }

    private const val MAXIMUM_DIGITS = 19
    private val NUMBER = Regex("""-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?""")

    /** The fields of a JSON object; one that is `null` is as one left out. */
    class Fields(value: Any?) {
        private val fields = requireNotNull(value as? Map<*, *>) { "Expected an object, not $value" }

        operator fun get(key: String): Any? = fields[key]

        fun string(key: String): String = string(fields[key])

        fun stringOrNull(key: String): String? = fields[key]?.let(MultiRegionJson::string)

        fun long(key: String): Long = long(fields[key])

        fun longOrNull(key: String): Long? = fields[key]?.let(MultiRegionJson::long)

        fun int(key: String): Int {
            val number = long(key)
            require(number in Int.MIN_VALUE..Int.MAX_VALUE) { "Does not fit: $number" }
            return number.toInt()
        }

        fun intOrNull(key: String): Int? = if (fields[key] == null) null else int(key)

        fun money(key: String): Money = Money(long(key))

        fun moneyOrNull(key: String): Money? = longOrNull(key)?.let(::Money)

        fun <T> list(key: String, item: (Any?) -> T): List<T> =
            requireNotNull(fields[key] as? List<*>) { "Expected a list for $key" }.map(item)

        fun <T> listOrEmpty(key: String, item: (Any?) -> T): List<T> = if (fields[key] == null) emptyList() else list(key, item)
    }
}

// Whole-number sums that say when they do not fit

private inline fun exactOrNull(work: () -> Long): Long? = try {
    work()
} catch (_: ArithmeticException) {
    null
}

private fun checkedSum(a: Long, b: Long): Long? = exactOrNull { Math.addExact(a, b) }

private fun checkedDifference(a: Long, b: Long): Long? = exactOrNull { Math.subtractExact(a, b) }

private fun checkedProduct(a: Long, b: Long): Long? = exactOrNull { Math.multiplyExact(a, b) }

// The engine

/**
 * What a region the player is not on does while no train of it moves,
 * worked out from its record ([RegionStatisticalSnapshot]) alone: its money,
 * a day or many days at once; the trains it sends through a portal into the
 * region the player is on; and where its trains stand on their lines at the
 * moment the player comes back, without running the time in between.
 */
internal object MultiRegionLedgerEngine {
    // What is refused

    /** Why the engine refused what it was given. */
    sealed interface Failure {
        /** The record is of the region the player is on: settling it too would count its day twice. */
        data class RegionIsActive(val region: RegionID) : Failure

        /** Two records of one region. */
        data class RegionTwice(val region: RegionID) : Failure

        /** Fewer than no days. */
        data object DaysBelowZero : Failure

        /** A region owes less than nothing. */
        data class LoanBelowZero(val region: RegionID) : Failure

        /** The record was taken after the time asked about. */
        data class SnapshotFromTheFuture(val region: RegionID) : Failure

        /** A portal the catalog does not have. */
        data class UnknownPortal(val portalID: String) : Failure

        /** A portal that does not touch the record's region. */
        data class PortalNotOfRegion(val portalID: String) : Failure

        /** A line the record does not have. */
        data class UnknownLine(val lineID: String) : Failure

        /** One line's table twice. */
        data class LineTwice(val lineID: String) : Failure

        /** Trains closer together than [MINIMUM_HEADWAY_SECONDS] on the line or portal named. */
        data class HeadwayTooShort(val name: String) : Failure

        /** A stretch of time that ends before it starts. */
        data object WindowOutOfOrder : Failure

        /** A stretch of time longer than [MAXIMUM_INJECTION_WINDOW_SECONDS]. */
        data object WindowTooLong : Failure

        /** A time before second 0 or beyond [MAXIMUM_SECOND]. */
        data object TimeOutOfRange : Failure

        /** An amount that does not fit. */
        data object Overflow : Failure
    }

    /** Thrown where the Swift engine throws its [failure]. */
    class RefusedException(val failure: Failure) : Exception(failure.toString())

    private fun refuse(failure: Failure): Nothing = throw RefusedException(failure)

    /** The closest together a record's trains may run, in seconds. */
    const val MINIMUM_HEADWAY_SECONDS: Long = 30

    /** The latest time the engine answers for, small enough that every sum below fits. */
    const val MAXIMUM_SECOND: Long = Long.MAX_VALUE / 4

    /** The most a region may owe and still be settled, small enough that a day's interest on it fits. */
    val MAXIMUM_LOAN_OWED = Money(Long.MAX_VALUE / 2_000)

    /**
     * Refuses a record whose portals are not its region's or whose trains run closer together than
     * [MINIMUM_HEADWAY_SECONDS]. (Its amounts and names are checked when it is made.)
     */
    fun validate(snapshot: RegionStatisticalSnapshot, portals: List<BorderPortalSpec> = BorderPortalCatalog.ALL) {
        for (line in snapshot.lineMetrics) {
            if (line.periods.any { isTooShort(it.headwaySeconds) }) refuse(Failure.HeadwayTooShort(line.lineID))
        }
        for (flow in snapshot.portalFlows) {
            val portal = BorderPortalCatalog.portal(flow.portalID, portals) ?: refuse(Failure.UnknownPortal(flow.portalID))
            if (portal.regionAcross(snapshot.regionID) == null) refuse(Failure.PortalNotOfRegion(flow.portalID))
            if (flow.headways.any { isTooShort(it.outboundHeadwaySeconds) || isTooShort(it.inboundHeadwaySeconds) }) {
                refuse(Failure.HeadwayTooShort(flow.portalID))
            }
        }
    }

    fun isTooShort(headway: Long): Boolean = headway > 0 && headway < MINIMUM_HEADWAY_SECONDS

    // Money

    /** The yearly interest, in hundredths of a percent (GameCore's `CompanyAccounts.interestBasisPoints`). */
    const val INTEREST_BASIS_POINTS: Long = 500

    /** The days a year's interest is spread over (GameCore's `CompanyAccounts.interestYearDays`). */
    const val INTEREST_YEAR_DAYS: Long = 360

    /**
     * A day's interest on [loan]: `loan × 5 % ÷ 360`, rounded half up to whole dollars (GameCore's
     * `GameWorld.dailyLoanInterest(on:)`, decision 67). Throws [ArithmeticException] where Swift stops, on a
     * loan it does not fit for; none up to [MAXIMUM_LOAN_OWED].
     */
    fun dailyLoanInterest(loan: Money): Money {
        val numerator = Math.multiplyExact(loan.amount, INTEREST_BASIS_POINTS)
        val denominator = 100 * 10_000 * INTEREST_YEAR_DAYS
        val doubled = Math.addExact(Math.multiplyExact(2, numerator), denominator)
        return Money(Math.multiplyExact(GameTime.floorDivide(doubled, 2 * denominator), 100L))
    }

    /** What a region the player is not on made in some days: its record's day, that many times. */
    @ConsistentCopyVisibility
    data class Settlement private constructor(
        val regionID: RegionID,
        /** The days settled, `0` or more. */
        val days: Long,
        /** Its takings in those days, `0` or more. */
        val revenue: Money,
        /** Its running costs in those days, `0` or more. */
        val operatingCost: Money,
        /** The interest on what the region owes in those days, `0` or more. */
        val loanInterest: Money,
        /** How much its cities grew in those days, per ten thousand, each day's growth added (not compounded). */
        val cityGrowth: Long,
        /** [revenue] less [operatingCost] and [loanInterest]: what the company's balance moves by. */
        val netCashFlow: Money,
    ) {
        fun toJson(): Map<String, Any?> = mapOf(
            "regionID" to regionID.rawValue, "days" to days, "revenue" to revenue.amount, "operatingCost" to operatingCost.amount,
            "loanInterest" to loanInterest.amount, "cityGrowth" to cityGrowth, "netCashFlow" to netCashFlow.amount,
        )

        companion object {
            /** The settlement, or `null` when the days or an amount is below zero or the net does not fit. */
            fun of(
                regionID: RegionID, days: Long, revenue: Money, operatingCost: Money, loanInterest: Money, cityGrowth: Long,
            ): Settlement? {
                if (days < 0 || revenue < Money.ZERO || operatingCost < Money.ZERO || loanInterest < Money.ZERO) return null
                val net = checkedDifference(revenue.amount - operatingCost.amount, loanInterest.amount) ?: return null
                return Settlement(regionID, days, revenue, operatingCost, loanInterest, cityGrowth, Money(net))
            }

            /** Reads a settlement, refusing one out of shape or whose net is not its takings less its costs and interest. */
            fun fromJson(value: Any?): Settlement {
                val fields = MultiRegionJson.Fields(value)
                val net = fields.moneyOrNull("netCashFlow")
                val settlement = of(
                    regionID = RegionID.fromJson(fields["regionID"]),
                    days = fields.long("days"),
                    revenue = fields.money("revenue"),
                    operatingCost = fields.money("operatingCost"),
                    loanInterest = fields.moneyOrNull("loanInterest") ?: Money.ZERO,
                    cityGrowth = fields.longOrNull("cityGrowth") ?: 0,
                )
                return requireNotNull(settlement?.takeIf { net == null || net == it.netCashFlow }) {
                    "A settlement has days and amounts of 0 or more, and its net is its takings less its costs and interest."
                }
            }
        }
    }

    /** What the regions the player is not on add to the company's one ledger: each region's settlement and their sums. */
    @ConsistentCopyVisibility
    data class CompanyLedgerDelta private constructor(
        /** Each region once, in [RegionID]'s order. */
        val settlements: List<Settlement>,
        val revenue: Money,
        val operatingCost: Money,
        val loanInterest: Money,
        /** What the company's balance moves by; below zero for a loss. */
        val netCashFlow: Money,
    ) {
        /** [balance] after these settlements, or `null` when it does not fit. */
        fun balanceAfter(balance: Money): Money? = checkedSum(balance.amount, netCashFlow.amount)?.let(::Money)

        fun toJson(): Map<String, Any?> = mapOf(
            "settlements" to settlements.map { it.toJson() }, "revenue" to revenue.amount, "operatingCost" to operatingCost.amount,
            "loanInterest" to loanInterest.amount, "netCashFlow" to netCashFlow.amount,
        )

        companion object {
            /** Nothing settled. */
            val EMPTY = CompanyLedgerDelta(emptyList(), Money.ZERO, Money.ZERO, Money.ZERO, Money.ZERO)

            /** The sums of [settlements], or `null` when a region is in them twice or out of order, or a sum does not fit. */
            fun of(settlements: List<Settlement>): CompanyLedgerDelta? {
                if (!settlements.zipWithNext().all { (first, second) -> first.regionID < second.regionID }) return null
                var revenue = 0L
                var cost = 0L
                var interest = 0L
                var net = 0L
                for (settlement in settlements) {
                    revenue = checkedSum(revenue, settlement.revenue.amount) ?: return null
                    cost = checkedSum(cost, settlement.operatingCost.amount) ?: return null
                    interest = checkedSum(interest, settlement.loanInterest.amount) ?: return null
                    net = checkedSum(net, settlement.netCashFlow.amount) ?: return null
                }
                return CompanyLedgerDelta(settlements.toList(), Money(revenue), Money(cost), Money(interest), Money(net))
            }

            /** Reads an addition to the ledger from its settlements, refusing one whose sums are not theirs. */
            fun fromJson(value: Any?): CompanyLedgerDelta {
                val fields = MultiRegionJson.Fields(value)
                val delta = of(fields.list("settlements", Settlement::fromJson))
                return requireNotNull(
                    delta?.takeIf {
                        (fields.moneyOrNull("revenue") ?: it.revenue) == it.revenue &&
                            (fields.moneyOrNull("operatingCost") ?: it.operatingCost) == it.operatingCost &&
                            (fields.moneyOrNull("loanInterest") ?: it.loanInterest) == it.loanInterest &&
                            (fields.moneyOrNull("netCashFlow") ?: it.netCashFlow) == it.netCashFlow
                    },
                ) { "An addition to the ledger has each region once, in the regions' order, and sums that are its settlements'." }
            }
        }
    }

    /**
     * Settles [days] days of the region [snapshot] records: its takings less its running costs and the
     * interest on [loanOwed], the part of the company's debt that is this region's. Many days at once are the
     * same as each day by itself, added.
     */
    fun settle(
        snapshot: RegionStatisticalSnapshot, days: Long = 1, loanOwed: Money = Money.ZERO,
        portals: List<BorderPortalSpec> = BorderPortalCatalog.ALL,
    ): Settlement {
        if (days < 0) refuse(Failure.DaysBelowZero)
        if (loanOwed < Money.ZERO) refuse(Failure.LoanBelowZero(snapshot.regionID))
        if (loanOwed > MAXIMUM_LOAN_OWED) refuse(Failure.Overflow)
        validate(snapshot, portals)
        val interest = dailyLoanInterest(loanOwed)
        val revenue = checkedProduct(snapshot.dailyRevenue.amount, days) ?: refuse(Failure.Overflow)
        val cost = checkedProduct(snapshot.dailyOperatingCost.amount, days) ?: refuse(Failure.Overflow)
        val interestPaid = checkedProduct(interest.amount, days) ?: refuse(Failure.Overflow)
        val growth = checkedProduct(snapshot.cityGrowthRate, days) ?: refuse(Failure.Overflow)
        return Settlement.of(snapshot.regionID, days, Money(revenue), Money(cost), Money(interestPaid), growth) ?: refuse(Failure.Overflow)
    }

    /**
     * Settles [days] days of every region in [snapshots], none of which is [activeRegion], into one addition
     * to the company's ledger. The order they are given in does not matter.
     */
    fun settleInactiveRegions(
        snapshots: List<RegionStatisticalSnapshot>, activeRegion: RegionID, days: Long = 1, loansOwed: Map<RegionID, Money> = emptyMap(),
        portals: List<BorderPortalSpec> = BorderPortalCatalog.ALL,
    ): CompanyLedgerDelta {
        if (days < 0) refuse(Failure.DaysBelowZero)
        return combine(snapshots, activeRegion, loansOwed, portals) { days }
    }

    /**
     * Settles every midnight after [from] up to and including [to], for every region in [snapshots]. A record
     * taken after [from] is settled only from when it was taken: until then its region ran for real and
     * settled its own days.
     */
    fun settleInactiveRegions(
        snapshots: List<RegionStatisticalSnapshot>, activeRegion: RegionID, from: GameTime, to: GameTime,
        loansOwed: Map<RegionID, Money> = emptyMap(), portals: List<BorderPortalSpec> = BorderPortalCatalog.ALL,
    ): CompanyLedgerDelta {
        if (from > to) refuse(Failure.WindowOutOfOrder)
        return combine(snapshots, activeRegion, loansOwed, portals) { snapshot ->
            if (snapshot.capturedAtSeconds > to.seconds) refuse(Failure.SnapshotFromTheFuture(snapshot.regionID))
            midnights(GameTime(maxOf(from.seconds, snapshot.capturedAtSeconds)), to)
        }
    }

    /** The midnights after [from] up to and including [to]: the days the game settles in that time. */
    fun midnights(from: GameTime, to: GameTime): Long =
        GameTime.floorDivide(to.seconds, GameTime.SECONDS_PER_DAY) - GameTime.floorDivide(from.seconds, GameTime.SECONDS_PER_DAY)

    private fun combine(
        snapshots: List<RegionStatisticalSnapshot>, activeRegion: RegionID, loansOwed: Map<RegionID, Money>, portals: List<BorderPortalSpec>,
        days: (RegionStatisticalSnapshot) -> Long,
    ): CompanyLedgerDelta {
        val regions = mutableListOf<RegionID>()
        for (snapshot in snapshots) {
            if (snapshot.regionID == activeRegion) refuse(Failure.RegionIsActive(activeRegion))
            if (snapshot.regionID in regions) refuse(Failure.RegionTwice(snapshot.regionID))
            regions.add(snapshot.regionID)
        }
        val settlements = mutableListOf<Settlement>()
        for (region in RegionID.entries) {
            val snapshot = snapshots.firstOrNull { it.regionID == region } ?: continue
            settlements.add(settle(snapshot, days(snapshot), loansOwed[region] ?: Money.ZERO, portals))
        }
        return CompanyLedgerDelta.of(settlements) ?: refuse(Failure.Overflow)
    }

    // The parts of a day

    /** A stretch of the day ([startSecond] up to, but not including, [endSecond]) and the part of the day it is counted in. */
    data class DaySegment(val startSecond: Long, val endSecond: Long, val period: ServicePeriod)

    /**
     * The day in stretches, from midnight to midnight: the two peaks are the three hours the game's own demand
     * is highest in (07:00–10:00 and 17:00–20:00), the late night is 23:00–05:00, and the rest is off-peak.
     */
    val DAY_SEGMENTS: List<DaySegment> = listOf(
        DaySegment(0, 5 * GameTime.SECONDS_PER_HOUR, ServicePeriod.LATE_NIGHT),
        DaySegment(5 * GameTime.SECONDS_PER_HOUR, 7 * GameTime.SECONDS_PER_HOUR, ServicePeriod.OFF_PEAK),
        DaySegment(7 * GameTime.SECONDS_PER_HOUR, 10 * GameTime.SECONDS_PER_HOUR, ServicePeriod.MORNING_PEAK),
        DaySegment(10 * GameTime.SECONDS_PER_HOUR, 17 * GameTime.SECONDS_PER_HOUR, ServicePeriod.OFF_PEAK),
        DaySegment(17 * GameTime.SECONDS_PER_HOUR, 20 * GameTime.SECONDS_PER_HOUR, ServicePeriod.EVENING_PEAK),
        DaySegment(20 * GameTime.SECONDS_PER_HOUR, 23 * GameTime.SECONDS_PER_HOUR, ServicePeriod.OFF_PEAK),
        DaySegment(23 * GameTime.SECONDS_PER_HOUR, 24 * GameTime.SECONDS_PER_HOUR, ServicePeriod.LATE_NIGHT),
    )

    /** The part of the day [time] is counted in (also before second 0). */
    fun period(time: GameTime): ServicePeriod {
        val second = time.seconds - GameTime.floorDivide(time.seconds, GameTime.SECONDS_PER_DAY) * GameTime.SECONDS_PER_DAY
        return DAY_SEGMENTS.firstOrNull { second < it.endSecond }?.period ?: ServicePeriod.LATE_NIGHT
    }

    /** A train's place in a day's timetable: when it leaves, on which day, and which of that day's trains it is, from midnight. */
    data class Slot(val time: Long, val day: Long, val indexOfDay: Long, val period: ServicePeriod)

    /**
     * The trains leaving at `lower..<upper` (both `0..`[MAXIMUM_SECOND]) when each stretch of the day starts a
     * train at its first second and one every [headway] of its part of the day after (none for `0`). What it
     * answers for a second does not depend on where the stretch asked about starts or ends.
     */
    fun slots(lower: Long, upper: Long, headway: (ServicePeriod) -> Long): List<Slot> {
        if (lower >= upper) return emptyList()
        val slots = mutableListOf<Slot>()
        for (day in lower / GameTime.SECONDS_PER_DAY..(upper - 1) / GameTime.SECONDS_PER_DAY) {
            val dayStart = day * GameTime.SECONDS_PER_DAY
            var indexOfDay = 0L
            for (segment in DAY_SEGMENTS) {
                val gap = headway(segment.period)
                if (gap <= 0) continue
                // A headway longer than the stretch is one train at its start, as a step of the stretch's own length is.
                val step = minOf(gap, segment.endSecond - segment.startSecond)
                val count = (segment.endSecond - segment.startSecond - 1) / step + 1
                val base = dayStart + segment.startSecond
                if (upper - 1 >= base) {
                    val first = if (lower > base) (lower - base + step - 1) / step else 0
                    val last = minOf(count - 1, (upper - 1 - base) / step)
                    for (k in first..last) slots.add(Slot(base + k * step, day, indexOfDay + k, segment.period))
                }
                indexOfDay += count
            }
        }
        return slots
    }

    /** How many trains a day those headways make. */
    fun departuresPerDay(headway: (ServicePeriod) -> Long): Long {
        var count = 0L
        for (segment in DAY_SEGMENTS) {
            val gap = headway(segment.period)
            if (gap <= 0) continue
            val length = segment.endSecond - segment.startSecond
            count += (length - 1) / minOf(gap, length) + 1
        }
        return count
    }

    // Trains through a portal

    /**
     * A service the region sends through one of its portals: which line's punctuality it has, what it is called
     * and what it is made of.
     */
    @ConsistentCopyVisibility
    data class BoundaryService private constructor(
        /** The portal ([BorderPortalSpec.id]). */
        val portalID: String,
        /** The line of the region whose figures say how late it runs. */
        val lineID: String,
        /** The name its train numbers start with (`Nozomi`). */
        val trainName: String,
        /** Its service (`nozomi`). */
        val serviceTier: String,
        /** Its rolling stock, as the game's train list names it. */
        val rollingStockID: String,
        /** Its cars, `1` or more. */
        val carCount: Int,
        /** Which way it runs on its line as it leaves the region. */
        val direction: PortalHandover.Direction,
    ) {
        companion object {
            /** The service, or `null` for an empty name or no cars. */
            fun of(
                portalID: String, lineID: String, trainName: String, serviceTier: String, rollingStockID: String, carCount: Int,
                direction: PortalHandover.Direction,
            ): BoundaryService? =
                if (portalID.isEmpty() || lineID.isEmpty() || trainName.isEmpty() || serviceTier.isEmpty() || rollingStockID.isEmpty() ||
                    carCount < 1
                ) {
                    null
                } else {
                    BoundaryService(portalID, lineID, trainName, serviceTier, rollingStockID, carCount, direction)
                }
        }
    }

    /**
     * The latest a train is sent through a portal, in seconds: no train is drawn this late or later, so a
     * stretch of time needs only the timetable of the half hour before it.
     */
    const val MAXIMUM_INJECTED_DELAY_SECONDS: Long = 1_800

    /** The longest stretch of time asked for at once: a week. */
    const val MAXIMUM_INJECTION_WINDOW_SECONDS: Long = 7 * GameTime.SECONDS_PER_DAY

    /** How late a train of each count of [RegionStatisticalSnapshot.DelaySpread] is drawn, in seconds. */
    val DELAY_BUCKETS: List<LongRange> = listOf(0L..59L, 60L..299L, 300L..899L, 900L..<MAXIMUM_INJECTED_DELAY_SECONDS)

    /**
     * The trains the region [snapshot] records sends into [activeRegion] that cross at
     * `fromSecond..<toSecond`, in the order they cross (then by portal and train number).
     *
     * Each portal's trains leave by its outbound headways: one at the start of each stretch of the day
     * ([DAY_SEGMENTS]) and one every headway after. A portal's [services] take its trains in turn, in the order
     * given (name one twice to give it two trains in three). A train is numbered by its place in the day, odd
     * when it runs down and even when up. It crosses as late as its line's figures for that part of the day
     * say, drawn from [seed] by its portal, day and place in the day, so the same train is as late whichever
     * stretch of time is asked for. Its passengers are the portal's outbound passengers a day shared equally
     * among the day's trains.
     *
     * A service through a portal to some other region is passed over; one through a portal that is not the
     * region's is refused.
     */
    fun injections(
        snapshot: RegionStatisticalSnapshot, activeRegion: RegionID, services: List<BoundaryService>, fromSecond: Long, toSecond: Long,
        seed: UInt, portals: List<BorderPortalSpec> = BorderPortalCatalog.ALL,
    ): List<PortalHandover> {
        if (snapshot.regionID == activeRegion) refuse(Failure.RegionIsActive(activeRegion))
        if (fromSecond < 0 || toSecond > MAXIMUM_SECOND) refuse(Failure.TimeOutOfRange)
        if (fromSecond > toSecond) refuse(Failure.WindowOutOfOrder)
        if (toSecond - fromSecond > MAXIMUM_INJECTION_WINDOW_SECONDS) refuse(Failure.WindowTooLong)
        validate(snapshot, portals)
        val draw = SeedDraw(seed)
        val handovers = mutableListOf<PortalHandover>()
        for (portalID in services.map { it.portalID }.distinct()) {
            val portal = BorderPortalCatalog.portal(portalID, portals) ?: refuse(Failure.UnknownPortal(portalID))
            val far = portal.regionAcross(snapshot.regionID) ?: refuse(Failure.PortalNotOfRegion(portalID))
            if (far != activeRegion) continue
            val flow = snapshot.portalFlows.firstOrNull { it.portalID == portalID } ?: continue
            val pattern = services.filter { it.portalID == portalID }
            val headway = { period: ServicePeriod -> flow.headways.firstOrNull { it.period == period }?.outboundHeadwaySeconds ?: 0 }
            val perDay = departuresPerDay(headway)
            if (perDay <= 0) continue
            val aboard = PortalHandover.AboardPassengers.of(flow.outboundPassengers / perDay, emptyList())
                ?: PortalHandover.AboardPassengers.EMPTY
            // A train due before the stretch may still cross in it, late.
            val lower = maxOf(0, fromSecond - (MAXIMUM_INJECTED_DELAY_SECONDS - 1))
            for (slot in slots(lower, toSecond, headway)) {
                val service = pattern[(slot.indexOfDay % pattern.size).toInt()]
                val metrics = snapshot.lineMetrics.firstOrNull { it.lineID == service.lineID }
                    ?.periods?.firstOrNull { it.period == slot.period }
                val delay = delaySeconds(metrics, draw, "portal-injection|$portalID|${slot.day}|${slot.indexOfDay}")
                val crossing = slot.time + delay
                if (crossing < fromSecond || crossing >= toSecond) continue
                val number = 2 * slot.indexOfDay + if (service.direction == PortalHandover.Direction.DOWN) 1 else 2
                val handover = PortalHandover.of(
                    portalID = portalID, fromRegion = snapshot.regionID, toRegion = activeRegion, direction = service.direction,
                    trainNumber = "${service.trainName} $number", serviceTier = service.serviceTier,
                    rollingStockID = service.rollingStockID, carCount = service.carCount, crossingTimeSeconds = crossing,
                    delaySeconds = delay, aboardPassengers = aboard,
                ) ?: continue
                handovers.add(handover)
            }
        }
        return handovers.sortedWith { first, second ->
            when {
                first.crossingTimeSeconds != second.crossingTimeSeconds -> first.crossingTimeSeconds.compareTo(second.crossingTimeSeconds)
                first.portalID != second.portalID -> compareAsSwift(first.portalID, second.portalID)
                else -> compareAsSwift(first.trainNumber, second.trainNumber)
            }
        }
    }

    /**
     * How late one train crosses, `0..<`[MAXIMUM_INJECTED_DELAY_SECONDS]: drawn from its line's count of trains
     * by lateness when there is one ([DELAY_BUCKETS]); otherwise on time as often as the line's on-time share
     * says, and as late as its average when not. On time for a line with no figures for that part of the day.
     */
    fun delaySeconds(metrics: RegionStatisticalSnapshot.PeriodMetrics?, draw: SeedDraw, key: String): Long {
        if (metrics == null) return 0
        val counts = listOf(
            metrics.delays.withinOneMinute, metrics.delays.withinFiveMinutes, metrics.delays.withinFifteenMinutes,
            metrics.delays.overFifteenMinutes,
        )
        var total: Long? = 0L
        for (count in counts) total = total?.let { checkedSum(it, count) }
        if (total != null && total > 0) {
            var pick = draw.roll("$key|count", 0..<total)
            for ((index, count) in counts.withIndex()) {
                if (pick < count) return draw.roll("$key|seconds", DELAY_BUCKETS[index])
                pick -= count
            }
        }
        if (draw.roll("$key|on-time", 0L..999L) < metrics.onTimePerMille) return 0
        return minOf(metrics.averageDelaySeconds, MAXIMUM_INJECTED_DELAY_SECONDS - 1)
    }

    // Trains on the line when the player comes back

    /** The longest a train may take from one end of its line to the other: a day. */
    const val MAXIMUM_ONE_WAY_RUN_SECONDS: Long = GameTime.SECONDS_PER_DAY

    /** A line's timetable in short: how long a train takes end to end and how far apart its trains leave in each part of the day. */
    @ConsistentCopyVisibility
    data class LineHeadwayTable private constructor(
        val lineID: String,
        /** From one end to the other, stops and all, in seconds: `1..`[MAXIMUM_ONE_WAY_RUN_SECONDS]. */
        val oneWayRunSeconds: Long,
        /** Seconds between its trains in each part of the day; none in a part left out or `0`. */
        val headwaySeconds: Map<ServicePeriod, Long>,
    ) {
        companion object {
            /**
             * The table, or `null` for an empty name, a run outside `1..`[MAXIMUM_ONE_WAY_RUN_SECONDS], or a
             * headway below zero or closer than [MINIMUM_HEADWAY_SECONDS].
             */
            fun of(lineID: String, oneWayRunSeconds: Long, headwaySeconds: Map<ServicePeriod, Long>): LineHeadwayTable? =
                if (lineID.isEmpty() || oneWayRunSeconds !in 1..MAXIMUM_ONE_WAY_RUN_SECONDS ||
                    headwaySeconds.values.any { it < 0 || isTooShort(it) }
                ) {
                    null
                } else {
                    LineHeadwayTable(lineID, oneWayRunSeconds, headwaySeconds.toMap())
                }

            /** The table of [line] as its region's record has it. */
            fun of(line: RegionStatisticalSnapshot.LineMetrics, oneWayRunSeconds: Long): LineHeadwayTable? =
                of(line.lineID, oneWayRunSeconds, line.periods.associate { it.period to it.headwaySeconds })
        }
    }

    /** A train put on its line when the player comes back to its region. */
    @ConsistentCopyVisibility
    data class MaterializedTrain private constructor(
        val lineID: String,
        /** Down trains left the line's origin, up trains its far end. */
        val direction: PortalHandover.Direction,
        /** When it left its end of the line, in game seconds, `0` or later. */
        val departedAtSeconds: Long,
        /** How far along its run it is, per-mille: `0..1000`, `0` as it leaves. */
        val progressPerMille: Int,
    ) {
        fun toJson(): Map<String, Any?> = mapOf(
            "lineID" to lineID, "direction" to direction.rawValue, "departedAtSeconds" to departedAtSeconds,
            "progressPerMille" to progressPerMille,
        )

        companion object {
            /** The train, or `null` for an empty line name, a time before second 0 or a progress outside `0..1000`. */
            fun of(lineID: String, direction: PortalHandover.Direction, departedAtSeconds: Long, progressPerMille: Int): MaterializedTrain? =
                if (lineID.isEmpty() || departedAtSeconds < 0 || progressPerMille !in 0..1000) {
                    null
                } else {
                    MaterializedTrain(lineID, direction, departedAtSeconds, progressPerMille)
                }

            fun fromJson(value: Any?): MaterializedTrain {
                val fields = MultiRegionJson.Fields(value)
                val train = of(
                    fields.string("lineID"), PortalHandover.Direction.fromJson(fields["direction"]), fields.long("departedAtSeconds"),
                    fields.int("progressPerMille"),
                )
                return requireNotNull(train) {
                    "A train on its line names the line, left at second 0 or later and is 0 to 1000 per mille along."
                }
            }
        }
    }

    /**
     * The trains of the region [snapshot] records that are on their lines at [now], worked out from the
     * timetable alone: every train that left an end of its line (one at the start of each stretch of the day
     * and one every headway after, both ways at once) and has not yet reached the other, with how far it has
     * come. Nothing is run forward to find them, so the answer for a moment is the same however long the player
     * was away.
     *
     * In the order of the record's lines, down trains before up, the one that left first first. A line with no
     * table is left empty; a table for a line the record does not have is refused.
     */
    fun materialize(
        snapshot: RegionStatisticalSnapshot, now: GameTime, tables: List<LineHeadwayTable>,
        portals: List<BorderPortalSpec> = BorderPortalCatalog.ALL,
    ): List<MaterializedTrain> {
        if (now.seconds !in 0..MAXIMUM_SECOND) refuse(Failure.TimeOutOfRange)
        if (snapshot.capturedAtSeconds > now.seconds) refuse(Failure.SnapshotFromTheFuture(snapshot.regionID))
        validate(snapshot, portals)
        for ((index, table) in tables.withIndex()) {
            if (tables.subList(0, index).any { it.lineID == table.lineID }) refuse(Failure.LineTwice(table.lineID))
            if (snapshot.lineMetrics.none { it.lineID == table.lineID }) refuse(Failure.UnknownLine(table.lineID))
        }
        val trains = mutableListOf<MaterializedTrain>()
        for (line in snapshot.lineMetrics) {
            val table = tables.firstOrNull { it.lineID == line.lineID } ?: continue
            val run = table.oneWayRunSeconds
            // Left at most a run ago, the one arriving this second not counted.
            val departures = slots(maxOf(0, now.seconds - run + 1), now.seconds + 1) { table.headwaySeconds[it] ?: 0 }
            for (direction in listOf(PortalHandover.Direction.DOWN, PortalHandover.Direction.UP)) {
                for (slot in departures) {
                    val progress = ((now.seconds - slot.time) * 1000 / run).toInt()
                    trains.add(MaterializedTrain.of(line.lineID, direction, slot.time, progress) ?: continue)
                }
            }
        }
        return trains
    }
}
