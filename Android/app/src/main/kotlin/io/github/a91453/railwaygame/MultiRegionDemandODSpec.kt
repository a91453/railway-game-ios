package io.github.a91453.railwaygame

/*
 * Decision 2119 (iOS decision 1489, MULTI-REGION-DEMAND-OD-SPEC): the
 * long-distance travellers between the five regions of Japan on the Tokaido
 * and Sanyo Shinkansen (Tokyo, Nagoya, Kansai, Sanyo, Kyushu with Yamaguchi),
 * how many of them take the train rather than fly, and how they spread over
 * the hours of a day.
 *
 * A 1:1 port of GameCore's `MultiRegionDemandODSpec.swift`, with the few
 * values of `MultiRegionContracts.swift` and `GeoAnchor.swift` it is written
 * in. Pure values: nothing in the game reads them yet and no save holds them.
 * Whole numbers only: shares per ten thousand (basis points), times in whole
 * minutes, travellers in whole people. The figures are game balance values
 * ranked by the real corridors' relative size, not survey counts.
 *
 * Swift's `Int` is 64 bits, so every quantity here is a `Long`; only counts,
 * places in a list and hours of the day are `Int`. A Swift `init?` is a
 * `create` that gives `null`. Change iOS first: the tests read the Swift
 * sources.
 */

// region Reading and writing the values (Swift's `Codable`)

/** What a value refuses to be read from (Swift's `DecodingError`). */
internal class MultiRegionDecodingException(message: String) : Exception(message)

/** A value written as the JSON object, array or string its iOS twin writes. */
internal interface MultiRegionEncodable {
    fun toJson(): JsonValue
}

/** An enum kept under its iOS name. */
internal interface MultiRegionRawValue : MultiRegionEncodable {
    val rawValue: String

    override fun toJson(): JsonValue = JsonValue.Text(rawValue)
}

/** The JSON of the values of decisions 1486 and 1489: whole numbers, keys sorted, as iOS's `.sortedKeys` writes them. */
internal object MultiRegionJson {
    fun parse(text: String): JsonValue = MiniJson.parse(text) ?: throw MultiRegionDecodingException("The text is not JSON of whole numbers.")

    fun encode(value: MultiRegionEncodable): String = encode(value.toJson())

    fun encode(values: List<MultiRegionEncodable>): String = encode(array(values))

    fun encode(value: JsonValue): String = StringBuilder().also { write(value, it) }.toString()

    /** An object of `members`, a `null` one left out as Swift's `encodeIfPresent` does. */
    fun obj(vararg members: Pair<String, JsonValue?>): JsonValue.Object =
        JsonValue.Object(members.mapNotNull { (key, value) -> value?.let { key to it } }.toMap())

    fun number(value: Long): JsonValue = JsonValue.Number(value)

    fun text(value: String): JsonValue = JsonValue.Text(value)

    fun array(values: List<MultiRegionEncodable>): JsonValue = JsonValue.Array(values.map { it.toJson() })

    fun numbers(values: List<Long>): JsonValue = JsonValue.Array(values.map(::number))

    fun texts(values: List<String>): JsonValue = JsonValue.Array(values.map(::text))

    fun <T> list(value: JsonValue, decode: (JsonValue) -> T): List<T> =
        (value as? JsonValue.Array ?: throw MultiRegionDecodingException("An array was expected.")).items.map(decode)

    fun asLong(value: JsonValue): Long =
        (value as? JsonValue.Number ?: throw MultiRegionDecodingException("A whole number was expected.")).value

    fun asText(value: JsonValue): String =
        (value as? JsonValue.Text ?: throw MultiRegionDecodingException("A string was expected.")).value

    inline fun <reified E> asEnum(value: JsonValue): E where E : Enum<E>, E : MultiRegionRawValue {
        val name = asText(value)
        return enumValues<E>().firstOrNull { it.rawValue == name }
            ?: throw MultiRegionDecodingException("\"$name\" is not a ${E::class.java.simpleName}.")
    }

    private fun write(value: JsonValue, out: StringBuilder) {
        when (value) {
            is JsonValue.Null -> out.append("null")
            is JsonValue.Bool -> out.append(value.value)
            is JsonValue.Number -> out.append(value.value)
            is JsonValue.Text -> writeText(value.value, out)
            is JsonValue.Array -> {
                out.append('[')
                value.items.forEachIndexed { index, item ->
                    if (index > 0) out.append(',')
                    write(item, out)
                }
                out.append(']')
            }
            is JsonValue.Object -> {
                out.append('{')
                value.members.keys.sorted().forEachIndexed { index, key ->
                    if (index > 0) out.append(',')
                    writeText(key, out)
                    out.append(':')
                    write(value.members.getValue(key), out)
                }
                out.append('}')
            }
        }
    }

    private fun writeText(text: String, out: StringBuilder) {
        out.append('"')
        for (c in text) {
            when (c) {
                '"' -> out.append("\\\"")
                '\\' -> out.append("\\\\")
                '/' -> out.append("\\/")
                '\b' -> out.append("\\b")
                '\u000C' -> out.append("\\f")
                '\n' -> out.append("\\n")
                '\r' -> out.append("\\r")
                '\t' -> out.append("\\t")
                else -> if (c < ' ') out.append("\\u").append(c.code.toString(16).padStart(4, '0')) else out.append(c)
            }
        }
        out.append('"')
    }
}

/** The members of a JSON object, each missing or mistyped one refused (Swift's keyed container). */
internal class MultiRegionJsonObject(value: JsonValue) {
    private val members = (value as? JsonValue.Object ?: throw MultiRegionDecodingException("An object was expected.")).members

    val keys: Set<String> get() = members.keys

    fun value(key: String): JsonValue = members[key] ?: throw MultiRegionDecodingException("\"$key\" is missing.")

    /** The member, `null` when it is missing or null (Swift's `decodeIfPresent`). */
    fun optional(key: String): JsonValue? = members[key]?.takeIf { it != JsonValue.Null }

    fun long(key: String): Long = MultiRegionJson.asLong(value(key))

    fun int(key: String): Int {
        val number = long(key)
        if (number !in Int.MIN_VALUE..Int.MAX_VALUE) throw MultiRegionDecodingException("\"$key\" is out of range.")
        return number.toInt()
    }

    fun text(key: String): String = MultiRegionJson.asText(value(key))

    fun bool(key: String): Boolean =
        (value(key) as? JsonValue.Bool ?: throw MultiRegionDecodingException("\"$key\" is not true or false.")).value

    fun longs(key: String): List<Long> = MultiRegionJson.list(value(key), MultiRegionJson::asLong)

    fun texts(key: String): List<String> = MultiRegionJson.list(value(key), MultiRegionJson::asText)

    fun <T> list(key: String, decode: (JsonValue) -> T): List<T> = MultiRegionJson.list(value(key), decode)

    inline fun <reified E> enum(key: String): E where E : Enum<E>, E : MultiRegionRawValue = MultiRegionJson.asEnum(value(key))

    inline fun <reified E> enums(key: String): List<E> where E : Enum<E>, E : MultiRegionRawValue =
        MultiRegionJson.list(value(key)) { MultiRegionJson.asEnum<E>(it) }
}

// endregion

// region Regions and the portals between them (GameCore `MultiRegionContracts.swift`, decision 1245)

/** A region of the game: one map, played one at a time, by the name its games are saved under. */
internal enum class RegionID(override val rawValue: String) : MultiRegionRawValue {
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

    /** Whether the region is in Japan. */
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
}

/** A place on the Earth in ten-millionths of a degree. */
@ConsistentCopyVisibility
internal data class GeoAnchor private constructor(val latitude: Long, val longitude: Long) {
    companion object {
        /** 90°: a pole. */
        const val MAXIMUM_LATITUDE = 900_000_000L

        /** 180°. */
        const val LONGITUDE_LIMIT = 1_800_000_000L

        /** The anchor, or `null` when either is out of range (180° east is 180° west). */
        fun create(latitude: Long, longitude: Long): GeoAnchor? =
            if (latitude in -MAXIMUM_LATITUDE..MAXIMUM_LATITUDE && longitude in -LONGITUDE_LIMIT..<LONGITUDE_LIMIT) {
                GeoAnchor(latitude, longitude)
            } else {
                null
            }
    }
}

/**
 * Where a railway leaves one region's map for the next. A portal joins two
 * regions both ways; [fromRegion] and [toRegion] only say which way
 * [headingDegrees] points.
 */
@ConsistentCopyVisibility
internal data class BorderPortalSpec private constructor(
    /** Its name, `portal-<place>`. */
    val id: String,
    val fromRegion: RegionID,
    val toRegion: RegionID,
    /** The point on the line where the two maps meet. */
    val position: GeoAnchor,
    /** Which way a train from [fromRegion] to [toRegion] runs there, in whole degrees clockwise from north, `0..<360`. */
    val headingDegrees: Long,
    /** The systems whose lines run through it, at least one, none twice. */
    val systemIDs: List<String>,
    /** The tunnel a train is in while it crosses; `null` where the line crosses in the open. */
    val tunnelSectionID: String?,
    /** The speed a train is handed over at no faster than, in km/h. */
    val handoverSpeedLimitKmh: Long,
) : MultiRegionEncodable {
    /** Whether it joins [a] and [b], either way round. */
    fun connects(a: RegionID, b: RegionID): Boolean = (fromRegion == a && toRegion == b) || (fromRegion == b && toRegion == a)

    /** The region on its other side from [region], `null` when it does not touch [region]. */
    fun regionAcross(region: RegionID): RegionID? = when (region) {
        fromRegion -> toRegion
        toRegion -> fromRegion
        else -> null
    }

    /** Which way a train leaving [region] through it runs; `null` when it does not touch [region]. */
    fun headingLeaving(region: RegionID): Long? = when (region) {
        fromRegion -> headingDegrees
        toRegion -> (headingDegrees + 180L) % 360L
        else -> null
    }

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "id" to MultiRegionJson.text(id),
        "fromRegion" to fromRegion.toJson(),
        "toRegion" to toRegion.toJson(),
        "latitude" to MultiRegionJson.number(position.latitude),
        "longitude" to MultiRegionJson.number(position.longitude),
        "headingDegrees" to MultiRegionJson.number(headingDegrees),
        "systemIDs" to MultiRegionJson.texts(systemIDs),
        "tunnelSectionID" to tunnelSectionID?.let(MultiRegionJson::text),
        "handoverSpeedLimitKmh" to MultiRegionJson.number(handoverSpeedLimitKmh),
    )

    companion object {
        /** GameCore's `LimitedRunningCurve.maximumSpeed`, in km/h. */
        const val MAXIMUM_SPEED_KMH = 2_000L

        /**
         * The portal, or `null` when any part is out of shape: an empty name,
         * one region on both sides, a heading outside `0..<360`, no system, a
         * system named twice or empty, an empty tunnel, or a speed limit
         * outside `1..`[MAXIMUM_SPEED_KMH].
         */
        fun create(
            id: String,
            fromRegion: RegionID,
            toRegion: RegionID,
            position: GeoAnchor,
            headingDegrees: Long,
            systemIDs: List<String>,
            tunnelSectionID: String?,
            handoverSpeedLimitKmh: Long,
        ): BorderPortalSpec? {
            if (id.isEmpty() || fromRegion == toRegion || headingDegrees !in 0L..<360L ||
                systemIDs.isEmpty() || systemIDs.any { it.isEmpty() } || !isUnique(systemIDs) ||
                tunnelSectionID?.isEmpty() == true ||
                handoverSpeedLimitKmh !in 1L..MAXIMUM_SPEED_KMH
            ) {
                return null
            }
            return BorderPortalSpec(
                id, fromRegion, toRegion, position, headingDegrees, systemIDs.toList(), tunnelSectionID, handoverSpeedLimitKmh,
            )
        }

        fun fromJson(json: JsonValue): BorderPortalSpec {
            val members = MultiRegionJsonObject(json)
            val position = GeoAnchor.create(members.long("latitude"), members.long("longitude"))
                ?: throw MultiRegionDecodingException("A portal's place is out of range.")
            return create(
                id = members.text("id"),
                fromRegion = members.enum("fromRegion"),
                toRegion = members.enum("toRegion"),
                position = position,
                headingDegrees = members.long("headingDegrees"),
                systemIDs = members.texts("systemIDs"),
                tunnelSectionID = members.optional("tunnelSectionID")?.let(MultiRegionJson::asText),
                handoverSpeedLimitKmh = members.long("handoverSpeedLimitKmh"),
            ) ?: throw MultiRegionDecodingException(
                "A portal has a name, two regions, a heading in 0..<360, its systems once each and a speed limit within the game's.",
            )
        }

        fun isUnique(names: List<String>): Boolean = names.toSet().size == names.size
    }
}

/**
 * The portals between the regions of Japan. Each point is measured on
 * OpenStreetMap's tracks (© OpenStreetMap contributors, ODbL 1.0; iOS
 * decision 1245).
 */
internal object BorderPortalCatalog {
    /** The five portals of the regions of Japan, Kyushu's first, then eastward. */
    val japan: List<BorderPortalSpec> = listOf(
        portal(
            "portal-kanmon", RegionID.FUKUOKA, RegionID.JP_SANYO, 342_275_036L, 1_321_866_577L, heading = 29L,
            listOf("sanyoshinkansen"), tunnel = "sanyo-iwakuni-tunnel", kmh = 300L,
        ),
        portal(
            "portal-sanyo-kansai", RegionID.JP_SANYO, RegionID.JP_KANSAI, 346_978_189L, 1_351_523_830L, heading = 80L,
            listOf("sanyoshinkansen"), tunnel = "sanyo-kobe-tunnel", kmh = 275L,
        ),
        portal(
            "portal-tokaido-central", RegionID.JP_KANSAI, RegionID.JP_NAGOYA, 353_610_561L, 1_364_133_866L, heading = 95L,
            listOf("tokaidoshinkansen"), tunnel = null, kmh = 285L,
        ),
        portal(
            "portal-tokaido-east", RegionID.JP_NAGOYA, RegionID.JP_TOKYO, 351_039_112L, 1_390_197_404L, heading = 98L,
            listOf("tokaidoshinkansen"), tunnel = "tokaido-shin-tanna-tunnel", kmh = 285L,
        ),
        portal(
            "portal-hokuriku-south", RegionID.JP_KANSAI, RegionID.JP_HOKURIKU, 357_476_813L, 1_361_350_306L, heading = 17L,
            listOf("hokurikushinkansen"), tunnel = "hokuriku-shin-hokuriku-tunnel", kmh = 260L,
        ),
    )

    /** Every portal the game knows. */
    val all: List<BorderPortalSpec> get() = japan

    /** The portal named [id] among [portals], `null` when none is. */
    fun portal(id: String, portals: List<BorderPortalSpec> = all): BorderPortalSpec? = portals.firstOrNull { it.id == id }

    /** The portals among [portals] that [region] has, in their order. */
    fun portalsTouching(region: RegionID, portals: List<BorderPortalSpec> = all): List<BorderPortalSpec> =
        portals.filter { it.regionAcross(region) != null }

    /** The portals among [portals] between [a] and [b], in their order. */
    fun portalsBetween(a: RegionID, b: RegionID, portals: List<BorderPortalSpec> = all): List<BorderPortalSpec> =
        portals.filter { it.connects(a, b) }

    /** The regions a railway through one of [portals] reaches from [region], each once, in the order of [RegionID]. */
    fun neighbours(region: RegionID, portals: List<BorderPortalSpec> = all): List<RegionID> {
        val across = portals.mapNotNull { it.regionAcross(region) }
        return RegionID.entries.filter(across::contains)
    }

    private fun portal(
        id: String,
        from: RegionID,
        to: RegionID,
        latitude: Long,
        longitude: Long,
        heading: Long,
        systems: List<String>,
        tunnel: String?,
        kmh: Long,
    ): BorderPortalSpec = checkNotNull(
        GeoAnchor.create(latitude, longitude)?.let { BorderPortalSpec.create(id, from, to, it, heading, systems, tunnel, kmh) },
    ) { "BorderPortalCatalog: $id is out of shape" }
}

// endregion

/** The kind of day a corridor's travellers are reckoned for. */
internal enum class DemandDayKind(override val rawValue: String) : MultiRegionRawValue {
    /** A working day: business trips out in the morning, home in the evening. */
    WEEKDAY_BUSINESS("weekdayBusiness"),

    /** A Saturday or Sunday: out in the late morning, back in the late afternoon. */
    WEEKEND_LEISURE("weekendLeisure"),

    /** The long spring holidays: busy all day, and more travellers. */
    GOLDEN_WEEK_PEAK("goldenWeekPeak"),
}

// region Corridors

/**
 * One way of a corridor between two regions: how many travel it a day by any
 * means, how long the fastest through Shinkansen and the airline take, and
 * the portals a train crosses on the way.
 */
@ConsistentCopyVisibility
internal data class CorridorODPair private constructor(
    val origin: RegionID,
    val destination: RegionID,
    /**
     * Travellers a day this way by any means, on a working day: a game balance
     * value, `1..`[MultiRegionDemandODSpec.MAXIMUM_BASE_DAILY_PASSENGERS].
     */
    val baseDailyPassengers: Long,
    /** The fastest through Shinkansen, in minutes, with no change of train. */
    val baselineShinkansenMinutes: Long,
    /** The airline door to door, in minutes; where no airline flies the pair, the fastest road coach instead. */
    val baselineAirDoorToDoorMinutes: Long,
    /** The portals a train crosses from [origin] to [destination], in order, each once. */
    val portalPath: List<String>,
    /** The regions it runs through, [origin] first and [destination] last, each once: one more than [portalPath]. */
    val regionPath: List<RegionID>,
) : MultiRegionEncodable {
    /** How many times a traveller changes train when no train runs through: once at the hub of each region between the two ends. */
    val transfersWithoutThroughService: Long get() = portalPath.size - 1L

    /** The regions between the two ends, in the order a train meets them. */
    val intermediateRegions: List<RegionID> get() = regionPath.drop(1).dropLast(1)

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "origin" to origin.toJson(),
        "destination" to destination.toJson(),
        "baseDailyPassengers" to MultiRegionJson.number(baseDailyPassengers),
        "baselineShinkansenMinutes" to MultiRegionJson.number(baselineShinkansenMinutes),
        "baselineAirDoorToDoorMinutes" to MultiRegionJson.number(baselineAirDoorToDoorMinutes),
        "portalPath" to MultiRegionJson.texts(portalPath),
    )

    companion object {
        /**
         * The corridor, or `null` when any part is out of shape: one region at
         * both ends, travellers or minutes out of range, no portal, a portal
         * named twice, or portals that do not lead from [origin] to
         * [destination] through [portals] without coming back to a region.
         */
        fun create(
            origin: RegionID,
            destination: RegionID,
            baseDailyPassengers: Long,
            baselineShinkansenMinutes: Long,
            baselineAirDoorToDoorMinutes: Long,
            portalPath: List<String>,
            portals: List<BorderPortalSpec> = BorderPortalCatalog.all,
        ): CorridorODPair? {
            if (origin == destination ||
                baseDailyPassengers !in 1L..MultiRegionDemandODSpec.MAXIMUM_BASE_DAILY_PASSENGERS ||
                baselineShinkansenMinutes !in 1L..MultiRegionDemandODSpec.MAXIMUM_MINUTES ||
                baselineAirDoorToDoorMinutes !in 1L..MultiRegionDemandODSpec.MAXIMUM_MINUTES ||
                portalPath.isEmpty() || !BorderPortalSpec.isUnique(portalPath)
            ) {
                return null
            }
            val regions = MultiRegionDemandODSpec.regionsAlong(portalPath, origin, portals) ?: return null
            if (regions.last() != destination || regions.toSet().size != regions.size) return null
            return CorridorODPair(
                origin, destination, baseDailyPassengers, baselineShinkansenMinutes, baselineAirDoorToDoorMinutes,
                portalPath.toList(), regions,
            )
        }

        /** Reads a corridor, refusing one out of shape ([create]). */
        fun fromJson(json: JsonValue): CorridorODPair {
            val members = MultiRegionJsonObject(json)
            return create(
                origin = members.enum("origin"),
                destination = members.enum("destination"),
                baseDailyPassengers = members.long("baseDailyPassengers"),
                baselineShinkansenMinutes = members.long("baselineShinkansenMinutes"),
                baselineAirDoorToDoorMinutes = members.long("baselineAirDoorToDoorMinutes"),
                portalPath = members.texts("portalPath"),
            ) ?: throw MultiRegionDecodingException(
                "A corridor joins two regions through known portals, each once, with travellers and minutes in range.",
            )
        }
    }
}

// endregion

// region The train's share against the airline

/**
 * How the train's share of a corridor's travellers falls as the trip grows
 * longer: high up to three hours, falling fast through the band to four hours
 * (the "four-hour wall"), then down to a floor it never goes below.
 *
 * The share is read at the knots' minutes and straight between them, in whole
 * basis points; above [contestedFromMinutes] the airline's door to door time
 * moves it up or down, never above the share at [contestedFromMinutes] nor
 * below the floor.
 */
@ConsistentCopyVisibility
internal data class RailAirShareCurve private constructor(
    /** The curve's points, minutes rising and shares never rising. */
    val knots: List<Knot>,
    /** From how long a trip on the airline competes; up to it the train keeps its share whatever the airline does. */
    val contestedFromMinutes: Long,
    /** How many minutes one change of train feels like. */
    val transferPenaltyMinutes: Long,
    /** How many basis points each minute the airline is slower (or faster) than the train moves the share. */
    val airAdjustmentBpsPerMinute: Long,
    /** The most the airline moves the share either way, in basis points. */
    val airAdjustmentCapBps: Long,
) : MultiRegionEncodable {
    /** One point of the curve: the share at a trip of so many minutes. */
    data class Knot(val minutes: Long, val bps: Long) : MultiRegionEncodable {
        override fun toJson(): JsonValue =
            MultiRegionJson.obj("minutes" to MultiRegionJson.number(minutes), "bps" to MultiRegionJson.number(bps))

        companion object {
            fun fromJson(json: JsonValue): Knot = MultiRegionJsonObject(json).let { Knot(it.long("minutes"), it.long("bps")) }
        }
    }

    /** The highest share, at the shortest trips. */
    val ceilingBps: Long get() = knots.first().bps

    /** The lowest share, which the longest trips keep. */
    val floorBps: Long get() = knots.last().bps

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "knots" to MultiRegionJson.array(knots),
        "contestedFromMinutes" to MultiRegionJson.number(contestedFromMinutes),
        "transferPenaltyMinutes" to MultiRegionJson.number(transferPenaltyMinutes),
        "airAdjustmentBpsPerMinute" to MultiRegionJson.number(airAdjustmentBpsPerMinute),
        "airAdjustmentCapBps" to MultiRegionJson.number(airAdjustmentCapBps),
    )

    companion object {
        /**
         * The game's curve: 95 % up to an hour, 85 % at three hours, 55 % at
         * four, 25 % at five, 15 % from seven on; a change of train is 15
         * minutes; each minute the airline is slower or faster than the train
         * past three hours moves the share 20 basis points, at most 1,000.
         */
        val STANDARD: RailAirShareCurve = checkNotNull(
            create(
                knots = listOf(
                    Knot(minutes = 60L, bps = 9_500L),
                    Knot(minutes = 180L, bps = 8_500L),
                    Knot(minutes = 240L, bps = 5_500L),
                    Knot(minutes = 300L, bps = 2_500L),
                    Knot(minutes = 420L, bps = 1_500L),
                ),
                contestedFromMinutes = 180L,
                transferPenaltyMinutes = 15L,
                airAdjustmentBpsPerMinute = 20L,
                airAdjustmentCapBps = 1_000L,
            ),
        ) { "RailAirShareCurve.STANDARD is out of shape" }

        /**
         * The curve, or `null` when it is out of shape: fewer than two knots,
         * minutes not rising or out of range, shares rising or outside
         * `1..10_000`, the contested start outside the knots, or a penalty, a
         * rate or a cap out of range.
         */
        fun create(
            knots: List<Knot>,
            contestedFromMinutes: Long,
            transferPenaltyMinutes: Long,
            airAdjustmentBpsPerMinute: Long,
            airAdjustmentCapBps: Long,
        ): RailAirShareCurve? {
            if (knots.size < 2 ||
                !knots.all { it.minutes in 0L..MultiRegionDemandODSpec.MAXIMUM_MINUTES && it.bps in 1L..10_000L } ||
                !knots.zipWithNext().all { (lower, upper) -> lower.minutes < upper.minutes && lower.bps >= upper.bps } ||
                contestedFromMinutes !in knots.first().minutes..knots.last().minutes ||
                transferPenaltyMinutes !in 0L..240L ||
                airAdjustmentBpsPerMinute !in 0L..1_000L ||
                airAdjustmentCapBps !in 0L..10_000L
            ) {
                return null
            }
            return RailAirShareCurve(
                knots.toList(), contestedFromMinutes, transferPenaltyMinutes, airAdjustmentBpsPerMinute, airAdjustmentCapBps,
            )
        }

        fun fromJson(json: JsonValue): RailAirShareCurve {
            val members = MultiRegionJsonObject(json)
            return create(
                knots = members.list("knots", Knot::fromJson),
                contestedFromMinutes = members.long("contestedFromMinutes"),
                transferPenaltyMinutes = members.long("transferPenaltyMinutes"),
                airAdjustmentBpsPerMinute = members.long("airAdjustmentBpsPerMinute"),
                airAdjustmentCapBps = members.long("airAdjustmentCapBps"),
            ) ?: throw MultiRegionDecodingException(
                "A share curve has two or more knots, minutes rising and shares not, within its ranges.",
            )
        }
    }
}

// endregion

// region The hours of a day

/**
 * How a kind of day's travellers spread over its 24 hours, per ten thousand
 * of the day, and how many more or fewer travel than on a working day.
 */
@ConsistentCopyVisibility
internal data class HourlyWeightProfile private constructor(
    val dayKind: DemandDayKind,
    /**
     * The day's travellers against a working day's, per ten thousand:
     * `1..`[MultiRegionDemandODSpec.MAXIMUM_DAY_MULTIPLIER].
     */
    val dayMultiplierPerTenThousand: Long,
    /**
     * Each hour's share of the day, hour 0 first: 24 of them, together exactly
     * `10_000`, and `0` before [MultiRegionDemandODSpec.FIRST_SERVICE_HOUR]
     * (the line's night maintenance, when no Shinkansen runs).
     */
    val weightsBps: List<Long>,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "dayKind" to dayKind.toJson(),
        "dayMultiplierPerTenThousand" to MultiRegionJson.number(dayMultiplierPerTenThousand),
        "weightsBps" to MultiRegionJson.numbers(weightsBps),
    )

    companion object {
        /**
         * The profile, or `null` when the multiplier is out of range, there
         * are not 24 hours, an hour is below zero, the hours do not make
         * `10_000`, or a night hour is not `0`.
         */
        fun create(dayKind: DemandDayKind, dayMultiplierPerTenThousand: Long, weightsBps: List<Long>): HourlyWeightProfile? {
            if (dayMultiplierPerTenThousand !in 1L..MultiRegionDemandODSpec.MAXIMUM_DAY_MULTIPLIER ||
                weightsBps.size != MultiRegionDemandODSpec.HOURS_PER_DAY ||
                !weightsBps.all { it in 0L..MultiRegionDemandODSpec.BASIS_POINTS_SCALE } ||
                weightsBps.sum() != MultiRegionDemandODSpec.BASIS_POINTS_SCALE ||
                !weightsBps.take(MultiRegionDemandODSpec.FIRST_SERVICE_HOUR).all { it == 0L }
            ) {
                return null
            }
            return HourlyWeightProfile(dayKind, dayMultiplierPerTenThousand, weightsBps.toList())
        }

        fun fromJson(json: JsonValue): HourlyWeightProfile {
            val members = MultiRegionJsonObject(json)
            return create(
                dayKind = members.enum("dayKind"),
                dayMultiplierPerTenThousand = members.long("dayMultiplierPerTenThousand"),
                weightsBps = members.longs("weightsBps"),
            ) ?: throw MultiRegionDecodingException(
                "A day's profile has 24 hours making 10000, none below zero, the night hours 0, and a multiplier in range.",
            )
        }
    }
}

/** A day's travellers on a corridor, hour by hour: every one of them in exactly one hour, none at night. */
@ConsistentCopyVisibility
internal data class HourlyDemandSchedule private constructor(
    val dayKind: DemandDayKind,
    /** The day's travellers, `0..`[MultiRegionDemandODSpec.MAXIMUM_DAILY_PASSENGERS]. */
    val dailyPassengers: Long,
    /**
     * Each hour's travellers, hour 0 first: 24 of them, together exactly
     * [dailyPassengers], `0` before [MultiRegionDemandODSpec.FIRST_SERVICE_HOUR].
     */
    val hourlyPassengers: List<Long>,
) : MultiRegionEncodable {
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "dayKind" to dayKind.toJson(),
        "dailyPassengers" to MultiRegionJson.number(dailyPassengers),
        "hourlyPassengers" to MultiRegionJson.numbers(hourlyPassengers),
    )

    companion object {
        /**
         * The schedule, or `null` when the day is out of range, there are not
         * 24 hours, an hour is below zero or above the day, the hours do not
         * add up to the day, or a night hour has anyone.
         */
        fun create(dayKind: DemandDayKind, dailyPassengers: Long, hourlyPassengers: List<Long>): HourlyDemandSchedule? {
            if (dailyPassengers !in 0L..MultiRegionDemandODSpec.MAXIMUM_DAILY_PASSENGERS ||
                hourlyPassengers.size != MultiRegionDemandODSpec.HOURS_PER_DAY ||
                !hourlyPassengers.all { it in 0L..dailyPassengers } ||
                hourlyPassengers.sum() != dailyPassengers ||
                !hourlyPassengers.take(MultiRegionDemandODSpec.FIRST_SERVICE_HOUR).all { it == 0L }
            ) {
                return null
            }
            return HourlyDemandSchedule(dayKind, dailyPassengers, hourlyPassengers.toList())
        }

        fun fromJson(json: JsonValue): HourlyDemandSchedule {
            val members = MultiRegionJsonObject(json)
            return create(
                dayKind = members.enum("dayKind"),
                dailyPassengers = members.long("dailyPassengers"),
                hourlyPassengers = members.longs("hourlyPassengers"),
            ) ?: throw MultiRegionDecodingException(
                "A day's schedule has 24 hours adding up to the day, none below zero, no one at night.",
            )
        }
    }
}

// endregion

// region Which regions are open

/** The regions the player has opened, each once, in the order of [RegionID]. */
internal class RegionUnlockMask(regions: List<RegionID>) : MultiRegionEncodable {
    val regions: List<RegionID> = RegionID.entries.filter(regions::contains)

    operator fun contains(region: RegionID): Boolean = region in regions

    /** These regions and [region]. */
    fun unlocking(region: RegionID): RegionUnlockMask = RegionUnlockMask(regions + region)

    override fun equals(other: Any?): Boolean = other is RegionUnlockMask && other.regions == regions

    override fun hashCode(): Int = regions.hashCode()

    override fun toString(): String = "RegionUnlockMask(regions=$regions)"

    override fun toJson(): JsonValue = MultiRegionJson.obj("regions" to MultiRegionJson.array(regions))

    companion object {
        /** No region open. */
        val NOTHING_UNLOCKED = RegionUnlockMask(emptyList())

        /** The five regions the corridors join. */
        val FIVE_CORRIDOR_REGIONS = RegionUnlockMask(MultiRegionDemandODSpec.corridorRegions)

        /** Reads the regions, in any order, refusing one named twice. */
        fun fromJson(json: JsonValue): RegionUnlockMask {
            val regions = MultiRegionJsonObject(json).enums<RegionID>("regions")
            if (regions.toSet().size != regions.size) throw MultiRegionDecodingException("Each open region is named once.")
            return RegionUnlockMask(regions)
        }
    }
}

// endregion

// region What the engine reckons

/** A corridor's travellers on one kind of day, and how many of them take the train. */
@ConsistentCopyVisibility
internal data class CorridorDemandEstimate private constructor(
    val origin: RegionID,
    val destination: RegionID,
    val dayKind: DemandDayKind,
    val access: Access,
    /** The train's time it was reckoned with, in minutes. */
    val actualRailMinutes: Long,
    /** The changes of train it was reckoned with. */
    val transferCount: Long,
    /** The train's time as it feels: its minutes and each change's penalty. */
    val effectiveRailMinutes: Long,
    /** The train's share of the travellers, in basis points. */
    val railShareBps: Long,
    /** How many basis points the share would gain with no change of train: `0` when it already runs through. */
    val throughServiceGainBps: Long,
    /** The day's travellers this way by any means. */
    val totalTravellers: Long,
    /** The day's travellers this way by train. */
    val railPassengers: Long,
    /** The portals a train crosses, in order. */
    val portalPath: List<String>,
) : MultiRegionEncodable {
    /** How much of the corridor the player's regions reach. */
    enum class Access(override val rawValue: String) : MultiRegionRawValue {
        /** Both ends and every region between are open: the whole demand. */
        FULL_OD("fullOD"),

        /**
         * One end is open, or a region between is not: the travellers come in
         * at the open region's edge, at a discount
         * ([MultiRegionDemandODSpec.EXTERNAL_BOUNDARY_SHARE_BPS]).
         */
        EXTERNAL_BOUNDARY("externalBoundary"),

        /** Neither end is open: no one. */
        DORMANT("dormant"),
    }

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "origin" to origin.toJson(),
        "destination" to destination.toJson(),
        "dayKind" to dayKind.toJson(),
        "access" to access.toJson(),
        "actualRailMinutes" to MultiRegionJson.number(actualRailMinutes),
        "transferCount" to MultiRegionJson.number(transferCount),
        "effectiveRailMinutes" to MultiRegionJson.number(effectiveRailMinutes),
        "railShareBps" to MultiRegionJson.number(railShareBps),
        "throughServiceGainBps" to MultiRegionJson.number(throughServiceGainBps),
        "totalTravellers" to MultiRegionJson.number(totalTravellers),
        "railPassengers" to MultiRegionJson.number(railPassengers),
        "portalPath" to MultiRegionJson.texts(portalPath),
    )

    companion object {
        /**
         * The estimate, or `null` when any part is out of shape: one region at
         * both ends, minutes, changes, shares or travellers out of range, more
         * by train than in all, anyone on a dormant corridor, or a portal list
         * empty or naming one twice.
         */
        fun create(
            origin: RegionID,
            destination: RegionID,
            dayKind: DemandDayKind,
            access: Access,
            actualRailMinutes: Long,
            transferCount: Long,
            effectiveRailMinutes: Long,
            railShareBps: Long,
            throughServiceGainBps: Long,
            totalTravellers: Long,
            railPassengers: Long,
            portalPath: List<String>,
        ): CorridorDemandEstimate? {
            val scale = MultiRegionDemandODSpec.BASIS_POINTS_SCALE
            if (origin == destination ||
                actualRailMinutes !in 0L..MultiRegionDemandODSpec.MAXIMUM_MINUTES ||
                transferCount !in 0L..MultiRegionDemandODSpec.MAXIMUM_TRANSFERS ||
                effectiveRailMinutes < actualRailMinutes ||
                railShareBps !in 0L..scale || throughServiceGainBps !in 0L..scale ||
                railShareBps + throughServiceGainBps > scale ||
                totalTravellers !in 0L..MultiRegionDemandODSpec.MAXIMUM_DAILY_PASSENGERS ||
                railPassengers !in 0L..totalTravellers ||
                (access == Access.DORMANT && railPassengers != 0L) ||
                portalPath.isEmpty() || !BorderPortalSpec.isUnique(portalPath)
            ) {
                return null
            }
            return CorridorDemandEstimate(
                origin, destination, dayKind, access, actualRailMinutes, transferCount, effectiveRailMinutes, railShareBps,
                throughServiceGainBps, totalTravellers, railPassengers, portalPath.toList(),
            )
        }

        fun fromJson(json: JsonValue): CorridorDemandEstimate {
            val members = MultiRegionJsonObject(json)
            return create(
                origin = members.enum("origin"),
                destination = members.enum("destination"),
                dayKind = members.enum("dayKind"),
                access = members.enum("access"),
                actualRailMinutes = members.long("actualRailMinutes"),
                transferCount = members.long("transferCount"),
                effectiveRailMinutes = members.long("effectiveRailMinutes"),
                railShareBps = members.long("railShareBps"),
                throughServiceGainBps = members.long("throughServiceGainBps"),
                totalTravellers = members.long("totalTravellers"),
                railPassengers = members.long("railPassengers"),
                portalPath = members.texts("portalPath"),
            ) ?: throw MultiRegionDecodingException(
                "An estimate joins two regions, its shares within 10000 and no more by train than in all.",
            )
        }
    }
}

/**
 * The travellers by train through one portal in a day, each way. East is the
 * portal's [BorderPortalSpec.fromRegion] to its [BorderPortalSpec.toRegion]:
 * the four Tokaido and Sanyo Shinkansen portals all point that way.
 */
@ConsistentCopyVisibility
internal data class PortalTrafficSummary private constructor(
    val portalID: String,
    val fromRegion: RegionID,
    val toRegion: RegionID,
    val eastboundPassengers: Long,
    val westboundPassengers: Long,
) : MultiRegionEncodable {
    /** Both ways together, no higher than [Long.MAX_VALUE]. */
    val totalPassengers: Long get() = MultiRegionDemandODEngine.saturatingAdd(eastboundPassengers, westboundPassengers)

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "portalID" to MultiRegionJson.text(portalID),
        "fromRegion" to fromRegion.toJson(),
        "toRegion" to toRegion.toJson(),
        "eastboundPassengers" to MultiRegionJson.number(eastboundPassengers),
        "westboundPassengers" to MultiRegionJson.number(westboundPassengers),
    )

    companion object {
        /** The summary, or `null` for an empty name, one region on both sides or a count below zero. */
        fun create(
            portalID: String,
            fromRegion: RegionID,
            toRegion: RegionID,
            eastboundPassengers: Long,
            westboundPassengers: Long,
        ): PortalTrafficSummary? {
            if (portalID.isEmpty() || fromRegion == toRegion || eastboundPassengers < 0L || westboundPassengers < 0L) return null
            return PortalTrafficSummary(portalID, fromRegion, toRegion, eastboundPassengers, westboundPassengers)
        }

        fun fromJson(json: JsonValue): PortalTrafficSummary {
            val members = MultiRegionJsonObject(json)
            return create(
                portalID = members.text("portalID"),
                fromRegion = members.enum("fromRegion"),
                toRegion = members.enum("toRegion"),
                eastboundPassengers = members.long("eastboundPassengers"),
                westboundPassengers = members.long("westboundPassengers"),
            ) ?: throw MultiRegionDecodingException("A portal's traffic names it, two regions and counts of 0 or more.")
        }
    }
}

// endregion

// region The tables

/** The corridors between the five regions, the hours of each kind of day and the limits every value keeps to. */
internal object MultiRegionDemandODSpec {
    /** The five regions the corridors join, west to east along the line. */
    val corridorRegions: List<RegionID> =
        listOf(RegionID.FUKUOKA, RegionID.JP_SANYO, RegionID.JP_KANSAI, RegionID.JP_NAGOYA, RegionID.JP_TOKYO)

    /** A whole in basis points. */
    const val BASIS_POINTS_SCALE = 10_000L
    const val HOURS_PER_DAY = 24

    /** The first hour a Shinkansen runs; hours before it are the line's night maintenance, with no one aboard. */
    const val FIRST_SERVICE_HOUR = 6

    /**
     * The share of a corridor's travellers that come in at the edge of an open
     * region when the other end, or a region between, is not open.
     */
    const val EXTERNAL_BOUNDARY_SHARE_BPS = 3_000L

    /** The longest trip any value may name, in minutes. */
    const val MAXIMUM_MINUTES = 10_000L

    /** The most changes of train reckoned with. */
    const val MAXIMUM_TRANSFERS = 9L

    /** The most travellers a corridor's working day may have. */
    const val MAXIMUM_BASE_DAILY_PASSENGERS = 100_000_000L

    /** The most travellers any day of any corridor may have. */
    const val MAXIMUM_DAILY_PASSENGERS = 1_000_000_000_000L

    /** The most a kind of day may multiply a working day's travellers, per ten thousand. */
    const val MAXIMUM_DAY_MULTIPLIER = 30_000L

    /**
     * The twenty corridors: each pair of the five regions both ways, the way
     * listed first. Travellers are game balance values, ranked as the real
     * corridors are; minutes are the fastest Nozomi between Tokyo, Nagoya,
     * Shin-Osaka, Hiroshima and Hakata, and the airline door to door (the road
     * coach where no airline flies).
     */
    val corridors: List<CorridorODPair> = listOf(
        corridorPair(RegionID.JP_TOKYO, RegionID.JP_NAGOYA, base = 45_000L, rail = 95L, air = 360L, listOf("portal-tokaido-east")),
        corridorPair(
            RegionID.JP_TOKYO, RegionID.JP_KANSAI, base = 60_000L, rail = 150L, air = 160L,
            listOf("portal-tokaido-east", "portal-tokaido-central"),
        ),
        corridorPair(
            RegionID.JP_TOKYO, RegionID.JP_SANYO, base = 14_000L, rail = 238L, air = 235L,
            listOf("portal-tokaido-east", "portal-tokaido-central", "portal-sanyo-kansai"),
        ),
        corridorPair(
            RegionID.JP_TOKYO, RegionID.FUKUOKA, base = 12_000L, rail = 295L, air = 175L,
            listOf("portal-tokaido-east", "portal-tokaido-central", "portal-sanyo-kansai", "portal-kanmon"),
        ),
        corridorPair(RegionID.JP_NAGOYA, RegionID.JP_KANSAI, base = 28_000L, rail = 50L, air = 180L, listOf("portal-tokaido-central")),
        corridorPair(
            RegionID.JP_NAGOYA, RegionID.JP_SANYO, base = 8_000L, rail = 140L, air = 420L,
            listOf("portal-tokaido-central", "portal-sanyo-kansai"),
        ),
        corridorPair(
            RegionID.JP_NAGOYA, RegionID.FUKUOKA, base = 6_000L, rail = 200L, air = 165L,
            listOf("portal-tokaido-central", "portal-sanyo-kansai", "portal-kanmon"),
        ),
        corridorPair(RegionID.JP_KANSAI, RegionID.JP_SANYO, base = 30_000L, rail = 85L, air = 300L, listOf("portal-sanyo-kansai")),
        corridorPair(
            RegionID.JP_KANSAI, RegionID.FUKUOKA, base = 16_000L, rail = 145L, air = 150L,
            listOf("portal-sanyo-kansai", "portal-kanmon"),
        ),
        corridorPair(RegionID.JP_SANYO, RegionID.FUKUOKA, base = 18_000L, rail = 62L, air = 270L, listOf("portal-kanmon")),
    ).flatten()

    /** The corridor from [origin] to [destination], `null` when there is none. */
    fun corridor(origin: RegionID, destination: RegionID): CorridorODPair? =
        corridors.firstOrNull { it.origin == origin && it.destination == destination }

    // Each hour's share of the day, hour 0 first, per ten thousand.

    /** Business: out at 07–09, home at 17–20. */
    val weekdayBusinessWeights: List<Long> = listOf(
        0L, 0L, 0L, 0L, 0L, 0L,
        350L, 900L, 950L, 800L, 550L, 450L,
        400L, 400L, 450L, 500L, 600L, 800L,
        850L, 750L, 500L, 350L, 250L, 150L,
    )

    /** Leisure: out at 08–11, back at 16–19. */
    val weekendLeisureWeights: List<Long> = listOf(
        0L, 0L, 0L, 0L, 0L, 0L,
        200L, 450L, 800L, 950L, 900L, 800L,
        550L, 450L, 450L, 550L, 750L, 850L,
        800L, 650L, 400L, 250L, 150L, 50L,
    )

    /** The long holidays: busy from the first train to the evening. */
    val goldenWeekPeakWeights: List<Long> = listOf(
        0L, 0L, 0L, 0L, 0L, 0L,
        400L, 700L, 800L, 800L, 750L, 700L,
        650L, 650L, 650L, 650L, 700L, 700L,
        650L, 500L, 350L, 200L, 100L, 50L,
    )

    /**
     * The three kinds of day, in the order of [DemandDayKind]: a weekend day
     * has 92 % of a working day's travellers, a Golden Week day 140 %.
     */
    val hourlyProfiles: List<HourlyWeightProfile> = listOf(
        hourlyProfile(DemandDayKind.WEEKDAY_BUSINESS, multiplier = 10_000L, weekdayBusinessWeights),
        hourlyProfile(DemandDayKind.WEEKEND_LEISURE, multiplier = 9_200L, weekendLeisureWeights),
        hourlyProfile(DemandDayKind.GOLDEN_WEEK_PEAK, multiplier = 14_000L, goldenWeekPeakWeights),
    )

    /** The profile of [dayKind]. */
    fun profile(dayKind: DemandDayKind): HourlyWeightProfile = hourlyProfiles.first { it.dayKind == dayKind }

    /**
     * The regions a train crossing [path] from [origin] is in, [origin] first:
     * one more than [path]; `null` when a portal is not among [portals] or
     * does not touch the region the train is in.
     */
    fun regionsAlong(path: List<String>, origin: RegionID, portals: List<BorderPortalSpec>): List<RegionID>? {
        val regions = mutableListOf(origin)
        for (id in path) {
            val next = BorderPortalCatalog.portal(id, portals)?.regionAcross(regions.last()) ?: return null
            regions.add(next)
        }
        return regions.toList()
    }

    private fun corridorPair(a: RegionID, b: RegionID, base: Long, rail: Long, air: Long, path: List<String>): List<CorridorODPair> =
        listOf(
            CorridorODPair.create(a, b, base, rail, air, path),
            CorridorODPair.create(b, a, base, rail, air, path.reversed()),
        ).map { checkNotNull(it) { "MultiRegionDemandODSpec: ${a.rawValue}–${b.rawValue} is out of shape" } }

    private fun hourlyProfile(dayKind: DemandDayKind, multiplier: Long, weights: List<Long>): HourlyWeightProfile =
        checkNotNull(HourlyWeightProfile.create(dayKind, multiplier, weights)) {
            "MultiRegionDemandODSpec: the ${dayKind.rawValue} profile is out of shape"
        }
}

// endregion
