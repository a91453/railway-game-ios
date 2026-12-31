package io.github.a91453.railwaygame

/*
 * Decision 2123: Android 1:1 port of iOS decision 1488
 * (`Sources/GameCore/World/MultiRegionDelayDispatchSpec.swift`,
 * MULTI-REGION-DELAY-RECOVERY-DISPATCH-SPEC): the value types of the
 * dispatching engine that carries one late train's delay down a line through
 * the regions of Japan (Tokyo, Nagoya, Kansai, Sanyo, Kyushu): which train
 * goes first, where a slower train may wait in a passing loop for a faster
 * one, how much of a late arrival a terminal's turnaround swallows, and what
 * delay a train carries through each border portal.
 *
 * Pure values, nothing more: no GameWorld rule reads them yet, no save holds
 * them (`SavedGame.currentVersion` stays as it is). Whole numbers only: every
 * point in time and every duration is in whole game seconds (`Long`, matching
 * Swift `Int64`), never a floating point. Zero imports (reuses package-internal
 * `StyleJson` from `TrainMapStyleRewriter.kt` for deterministic sorted-key
 * JSON round-trips). The engine is [MultiRegionDelayRecoveryEngine].
 *
 * GameCore support value types not yet defined canonically on Android
 * (`GameTime`, `RegionID`, `GeoAnchor`, `BorderPortalSpec`,
 * `BorderPortalCatalog`) are provided here with domain-scoped names
 * (`DelayDispatch*`) so parallel multi-region ports never collide; every field
 * and catalog row is held 1:1 against the GameCore Swift sources by
 * `MultiRegionDelayRecoveryEngineTest`.
 */

// region GameCore lightweight value-type equivalents (GameClock, GeoAnchor, MultiRegionContracts)

/**
 * A point in game time, counted in whole game seconds since the game began
 * (1:1 equivalent of GameCore `GameTime` in `GameClock.swift`).
 */
internal data class DelayDispatchGameTime(val seconds: Long) : Comparable<DelayDispatchGameTime> {
    /**
     * The game minute this second falls in, rounded down (also before
     * second 0): minute `m` runs from second `60m` to `60m + 59`.
     */
    val minute: Long
        get() = floorDivide(seconds, SECONDS_PER_MINUTE)

    /** The second within its minute, `0 until 60` (also before second 0). */
    val secondOfMinute: Long
        get() {
            val remainder = seconds % SECONDS_PER_MINUTE
            return if (remainder < 0L) remainder + SECONDS_PER_MINUTE else remainder
        }

    /** Whether this is the start of a game minute. */
    val isWholeMinute: Boolean
        get() = secondOfMinute == 0L

    override fun compareTo(other: DelayDispatchGameTime): Int = seconds.compareTo(other.seconds)

    companion object {
        val ZERO = DelayDispatchGameTime(seconds = 0L)

        /** Game seconds in a game minute. */
        const val SECONDS_PER_MINUTE: Long = 60L

        /** Game seconds in a game hour. */
        const val SECONDS_PER_HOUR: Long = 60L * SECONDS_PER_MINUTE

        /** Game seconds in a game day. */
        const val SECONDS_PER_DAY: Long = 24L * SECONDS_PER_HOUR

        /** The start of game minute [minutes]: `minutes * 60` seconds. */
        fun fromMinutes(minutes: Long): DelayDispatchGameTime {
            require(minutes in (Long.MIN_VALUE / SECONDS_PER_MINUTE)..(Long.MAX_VALUE / SECONDS_PER_MINUTE)) {
                "DelayDispatchGameTime.fromMinutes needs minutes * 60 to fit in a Long"
            }
            return DelayDispatchGameTime(seconds = minutes * SECONDS_PER_MINUTE)
        }

        /** `value / divisor` rounded down, for a positive [divisor]. */
        internal fun floorDivide(value: Long, divisor: Long): Long {
            val quotient = value / divisor
            return if (value % divisor < 0L) quotient - 1L else quotient
        }
    }
}

/**
 * A region of the game: one map, played one at a time (1:1 equivalent of
 * GameCore `RegionID` in `MultiRegionContracts.swift`, decision 1245).
 */
internal enum class DelayDispatchRegionID(
    val rawValue: String,
    val isJapanRegion: Boolean,
    val isOpenForGameplay: Boolean,
) {
    TAIWAN("taiwan", isJapanRegion = false, isOpenForGameplay = true),
    HONG_KONG("hongKong", isJapanRegion = false, isOpenForGameplay = true),
    ROVANIEMI("rovaniemi", isJapanRegion = false, isOpenForGameplay = true),

    /** Kyushu and Yamaguchi: the map opened round Fukuoka. */
    FUKUOKA("fukuoka", isJapanRegion = true, isOpenForGameplay = true),

    /** Kyoto, Osaka and Kobe, with their prefectures round them. */
    JP_KANSAI("jp-kansai", isJapanRegion = true, isOpenForGameplay = false),

    /** Nagoya and the Tokaido between Kansai and Tokyo. */
    JP_NAGOYA("jp-nagoya", isJapanRegion = true, isOpenForGameplay = false),

    /** Tokyo and the cities round it. */
    JP_TOKYO("jp-tokyo", isJapanRegion = true, isOpenForGameplay = false),

    /** Okayama and Hiroshima, between Kansai and Yamaguchi. */
    JP_SANYO("jp-sanyo", isJapanRegion = true, isOpenForGameplay = false),

    /** Tsuruga, Fukui and Kanazawa. */
    JP_HOKURIKU("jp-hokuriku", isJapanRegion = true, isOpenForGameplay = false),
    ;

    companion object {
        fun fromRawValue(rawValue: String): DelayDispatchRegionID? =
            entries.firstOrNull { it.rawValue == rawValue }
    }
}

/**
 * A geographic point in ten-millionths of a degree (1:1 equivalent of GameCore
 * `GeoAnchor` in `GeoAnchor.swift`, decision 50).
 */
@ConsistentCopyVisibility
internal data class DelayDispatchGeoAnchor private constructor(
    /** North of the equator, in ten-millionths of a degree: within +-MAXIMUM_LATITUDE. */
    val latitude: Long,
    /** East of Greenwich, in ten-millionths of a degree: from -LONGITUDE_LIMIT up to, excluding, LONGITUDE_LIMIT. */
    val longitude: Long,
) {
    companion object {
        /** 90 degrees: a pole. */
        const val MAXIMUM_LATITUDE: Long = 900_000_000L

        /** 180 degrees. */
        const val LONGITUDE_LIMIT: Long = 1_800_000_000L

        /** The anchor at [latitude] and [longitude], or `null` when either is out of range. */
        fun create(latitude: Long, longitude: Long): DelayDispatchGeoAnchor? =
            if (latitude in -MAXIMUM_LATITUDE..MAXIMUM_LATITUDE &&
                longitude in -LONGITUDE_LIMIT until LONGITUDE_LIMIT
            ) {
                DelayDispatchGeoAnchor(latitude = latitude, longitude = longitude)
            } else {
                null
            }
    }
}

/**
 * Where a railway leaves one region's map for the next (1:1 equivalent of
 * GameCore `BorderPortalSpec` in `MultiRegionContracts.swift`, decision 1245).
 *
 * A portal joins two regions both ways; [fromRegion] and [toRegion] only say
 * which way [headingDegrees] points.
 */
@ConsistentCopyVisibility
internal data class DelayDispatchBorderPortalSpec private constructor(
    /** Its name, `portal-<place>`. */
    val id: String,
    val fromRegion: DelayDispatchRegionID,
    val toRegion: DelayDispatchRegionID,
    /** The point on the line where the two maps meet. */
    val position: DelayDispatchGeoAnchor,
    /** Which way a train from [fromRegion] to [toRegion] runs there, whole degrees clockwise from north, `0 until 360`. */
    val headingDegrees: Int,
    /** The systems whose lines run through it, at least one, none twice. */
    val systemIDs: List<String>,
    /** The tunnel a train is in while it crosses; `null` in the open. */
    val tunnelSectionID: String?,
    /** The speed a train is handed over at no faster than, in km/h: `1..MAXIMUM_HANDOVER_SPEED_KMH`. */
    val handoverSpeedLimitKmh: Long,
) {
    /** Whether it joins [a] and [b], either way round. */
    fun connects(a: DelayDispatchRegionID, b: DelayDispatchRegionID): Boolean =
        (fromRegion == a && toRegion == b) || (fromRegion == b && toRegion == a)

    /** The region on its other side from [region], `null` when it does not touch [region]. */
    fun regionAcross(region: DelayDispatchRegionID): DelayDispatchRegionID? = when (region) {
        fromRegion -> toRegion
        toRegion -> fromRegion
        else -> null
    }

    /** Which way a train leaving [region] through it runs, in whole degrees from north; `null` when it does not touch [region]. */
    fun headingLeaving(region: DelayDispatchRegionID): Int? = when (region) {
        fromRegion -> headingDegrees
        toRegion -> (headingDegrees + 180) % 360
        else -> null
    }

    companion object {
        /** Matches GameCore `LimitedRunningCurve.maximumSpeed`. */
        const val MAXIMUM_HANDOVER_SPEED_KMH: Long = 2_000L

        /** The portal, or `null` when any part is out of shape. */
        fun create(
            id: String,
            fromRegion: DelayDispatchRegionID,
            toRegion: DelayDispatchRegionID,
            position: DelayDispatchGeoAnchor,
            headingDegrees: Int,
            systemIDs: List<String>,
            tunnelSectionID: String?,
            handoverSpeedLimitKmh: Long,
        ): DelayDispatchBorderPortalSpec? {
            if (id.isEmpty() ||
                fromRegion == toRegion ||
                headingDegrees !in 0 until 360 ||
                systemIDs.isEmpty() ||
                systemIDs.any { it.isEmpty() } ||
                !isUnique(systemIDs) ||
                (tunnelSectionID != null && tunnelSectionID.isEmpty()) ||
                handoverSpeedLimitKmh !in 1L..MAXIMUM_HANDOVER_SPEED_KMH
            ) {
                return null
            }
            return DelayDispatchBorderPortalSpec(
                id = id,
                fromRegion = fromRegion,
                toRegion = toRegion,
                position = position,
                headingDegrees = headingDegrees,
                systemIDs = systemIDs,
                tunnelSectionID = tunnelSectionID,
                handoverSpeedLimitKmh = handoverSpeedLimitKmh,
            )
        }

        internal fun isUnique(names: List<String>): Boolean {
            for (index in names.indices) {
                val name = names[index]
                for (earlier in 0 until index) {
                    if (names[earlier] == name) return false
                }
            }
            return true
        }
    }
}

/**
 * The portals between the regions of Japan, and which regions they join (1:1
 * equivalent of GameCore `BorderPortalCatalog` in `MultiRegionContracts.swift`,
 * decision 1245).
 */
internal object DelayDispatchBorderPortalCatalog {
    /** The five portals of the regions of Japan, Kyushu's first, then eastward. */
    val japan: List<DelayDispatchBorderPortalSpec> = listOf(
        // Yamaguchi stays in Kyushu's map, so its border with Hiroshima is the portal:
        // the Oze River bridge between Iwakuni Tunnel (Yamaguchi) and Otake Tunnel (Hiroshima).
        portal(
            id = "portal-kanmon",
            from = DelayDispatchRegionID.FUKUOKA,
            to = DelayDispatchRegionID.JP_SANYO,
            latitude = 342_275_036L,
            longitude = 1_321_866_577L,
            heading = 29,
            systems = listOf("sanyoshinkansen"),
            tunnel = "sanyo-iwakuni-tunnel",
            kmh = 300L,
        ),
        // Kobe Tunnel, the first west of Shin-Kobe: Shin-Kobe is Kansai's.
        portal(
            id = "portal-sanyo-kansai",
            from = DelayDispatchRegionID.JP_SANYO,
            to = DelayDispatchRegionID.JP_KANSAI,
            latitude = 346_978_189L,
            longitude = 1_351_523_830L,
            heading = 80,
            systems = listOf("sanyoshinkansen"),
            tunnel = "sanyo-kobe-tunnel",
            kmh = 275L,
        ),
        // Shiga is Kansai's, so the border with Gifu, east of Maibara, in the tunnel there.
        portal(
            id = "portal-tokaido-central",
            from = DelayDispatchRegionID.JP_KANSAI,
            to = DelayDispatchRegionID.JP_NAGOYA,
            latitude = 353_610_561L,
            longitude = 1_364_133_866L,
            heading = 95,
            systems = listOf("tokaidoshinkansen"),
            tunnel = null,
            kmh = 285L,
        ),
        // Shin-Tanna Tunnel, Atami to Mishima.
        portal(
            id = "portal-tokaido-east",
            from = DelayDispatchRegionID.JP_NAGOYA,
            to = DelayDispatchRegionID.JP_TOKYO,
            latitude = 351_039_112L,
            longitude = 1_390_197_404L,
            heading = 98,
            systems = listOf("tokaidoshinkansen"),
            tunnel = "tokaido-shin-tanna-tunnel",
            kmh = 285L,
        ),
        // Shin-Hokuriku Tunnel, north of Tsuruga.
        portal(
            id = "portal-hokuriku-south",
            from = DelayDispatchRegionID.JP_KANSAI,
            to = DelayDispatchRegionID.JP_HOKURIKU,
            latitude = 357_476_813L,
            longitude = 1_361_350_306L,
            heading = 17,
            systems = listOf("hokurikushinkansen"),
            tunnel = "hokuriku-shin-hokuriku-tunnel",
            kmh = 260L,
        ),
    )

    /** Every portal the game knows. */
    val all: List<DelayDispatchBorderPortalSpec>
        get() = japan

    /** The portal named [id] among [portals], `null` when none is. */
    fun portal(
        id: String,
        portals: List<DelayDispatchBorderPortalSpec> = all,
    ): DelayDispatchBorderPortalSpec? = portals.firstOrNull { it.id == id }

    /** The portals among [portals] that [region] has, in their order. */
    fun portalsTouching(
        region: DelayDispatchRegionID,
        portals: List<DelayDispatchBorderPortalSpec> = all,
    ): List<DelayDispatchBorderPortalSpec> = portals.filter { it.regionAcross(region) != null }

    /** The portals among [portals] between [a] and [b], in their order. */
    fun portalsBetween(
        a: DelayDispatchRegionID,
        b: DelayDispatchRegionID,
        portals: List<DelayDispatchBorderPortalSpec> = all,
    ): List<DelayDispatchBorderPortalSpec> = portals.filter { it.connects(a, b) }

    /** The regions a railway through one of [portals] reaches from [region], each once, in [DelayDispatchRegionID.entries] order. */
    fun neighboursOf(
        region: DelayDispatchRegionID,
        portals: List<DelayDispatchBorderPortalSpec> = all,
    ): List<DelayDispatchRegionID> {
        val across = portals.mapNotNull { it.regionAcross(region) }
        return DelayDispatchRegionID.entries.filter { it in across }
    }

    private fun portal(
        id: String,
        from: DelayDispatchRegionID,
        to: DelayDispatchRegionID,
        latitude: Long,
        longitude: Long,
        heading: Int,
        systems: List<String>,
        tunnel: String?,
        kmh: Long,
    ): DelayDispatchBorderPortalSpec {
        val position = DelayDispatchGeoAnchor.create(latitude = latitude, longitude = longitude)
            ?: error("DelayDispatchBorderPortalCatalog: $id position is out of shape")
        return DelayDispatchBorderPortalSpec.create(
            id = id,
            fromRegion = from,
            toRegion = to,
            position = position,
            headingDegrees = heading,
            systemIDs = systems,
            tunnelSectionID = tunnel,
            handoverSpeedLimitKmh = kmh,
        ) ?: error("DelayDispatchBorderPortalCatalog: $id is out of shape")
    }
}

// endregion

// region Priority

/**
 * Which trains a dispatcher lets through first: the seven tiers of a Japanese
 * line, from the fastest Shinkansen down to an empty train.
 *
 * Declaration order matches Swift `DispatchPriorityTier.allCases` (`rank` 1 to 7).
 * Because Kotlin's `Enum.compareTo` is final by declaration order, precedence
 * ordering ("`this` gives way to `other`", Swift's `<`) is provided explicitly
 * via [yieldsTo] and [PRECEDENCE_COMPARATOR], so `DEADHEAD` yields to
 * `CONVENTIONAL_LOCAL` ... yields to `SHINKANSEN_SUPER_EXPRESS`. A train may
 * pass another only when its tier [outranks] the other's, never one of the
 * same tier.
 */
internal enum class DispatchPriorityTier(val rawValue: String) {
    /** Nozomi and Mizuho: the highest. */
    SHINKANSEN_SUPER_EXPRESS("shinkansenSuperExpress"),

    /** Hikari and Sakura. */
    SHINKANSEN_EXPRESS("shinkansenExpress"),

    /** Kodama and Tsubame. */
    SHINKANSEN_LOCAL("shinkansenLocal"),

    /** Limited expresses and airport expresses on the conventional lines. */
    CONVENTIONAL_LIMITED_EXPRESS("conventionalLimitedExpress"),

    /** Special rapids, rapids and the like. */
    CONVENTIONAL_RAPID("conventionalRapid"),

    /** Trains that call at every station. */
    CONVENTIONAL_LOCAL("conventionalLocal"),

    /** A train running empty: the lowest. */
    DEADHEAD("deadhead"),
    ;

    /** Its place from the top, `1` ([SHINKANSEN_SUPER_EXPRESS]) to `7` ([DEADHEAD]). */
    val rank: Int
        get() = when (this) {
            SHINKANSEN_SUPER_EXPRESS -> 1
            SHINKANSEN_EXPRESS -> 2
            SHINKANSEN_LOCAL -> 3
            CONVENTIONAL_LIMITED_EXPRESS -> 4
            CONVENTIONAL_RAPID -> 5
            CONVENTIONAL_LOCAL -> 6
            DEADHEAD -> 7
        }

    /** Whether a train of this tier goes before one of [other]: strictly higher, never the same tier. */
    fun outranks(other: DispatchPriorityTier): Boolean = rank < other.rank

    /** Whether `this` gives way to [other] (exact equivalent of Swift's `lhs < rhs`). */
    fun yieldsTo(other: DispatchPriorityTier): Boolean = other.outranks(this)

    companion object {
        /** Precedence comparator matching Swift `DispatchPriorityTier: Comparable` (lesser yields to higher). */
        val PRECEDENCE_COMPARATOR: Comparator<DispatchPriorityTier> =
            Comparator { lhs, rhs -> rhs.rank.compareTo(lhs.rank) }

        fun fromRawValue(rawValue: String): DispatchPriorityTier? =
            entries.firstOrNull { it.rawValue == rawValue }
    }
}

// endregion

// region Defaults

/**
 * The standard values of the engine: headways, the overtake clearance and
 * the shortest turnarounds, in whole game seconds.
 */
internal object DelayDispatchDefaults {
    /** The Shinkansen's usual block headway: three minutes. */
    const val SHINKANSEN_STANDARD_HEADWAY_SECONDS: Long = 180L

    /** The Shinkansen's headway in the peak, as the Tokaido runs it. */
    const val SHINKANSEN_PEAK_HEADWAY_SECONDS: Long = 150L

    /** A busy conventional trunk line in a city. */
    const val METROPOLITAN_TRUNK_HEADWAY_SECONDS: Long = 120L

    /** How long a train held in a passing loop waits after the train that passed it, at least, before it leaves. */
    const val OVERTAKE_CLEARANCE_SECONDS: Long = 60L

    /** The shortest Shinkansen turnaround at a terminal (cleaning and the crew changing ends). */
    const val SHINKANSEN_MINIMUM_TURNAROUND_SECONDS: Long = 720L

    /** The shortest turnaround of a city metro. */
    const val METRO_MINIMUM_TURNAROUND_SECONDS: Long = 180L

    /** The largest headway or clearance the engine takes: an hour. */
    const val MAXIMUM_INTERVAL_SECONDS: Long = DelayDispatchGameTime.SECONDS_PER_HOUR

    /** The largest point in time or duration the engine takes: a week, so no sum it makes can overflow. */
    const val MAXIMUM_TIMETABLE_SECONDS: Long = 7L * DelayDispatchGameTime.SECONDS_PER_DAY
}

// endregion

// region Stations

/** Whether a station has tracks beside the main line for a train to wait on while another passes it. */
internal sealed interface StationPassingCapability {
    /** The tracks of its passing loop, `0` with none. */
    val passingTracks: Int

    /** Whether a train may be passed here. */
    val allowsOvertake: Boolean
        get() = passingTracks > 0

    /** Whether it is in shape: a passing loop has `1..16` tracks. */
    val isWellFormed: Boolean
        get() = when (this) {
            None -> true
            is SideSiding -> passingTracks in 1..MAXIMUM_PASSING_TRACKS
        }

    /**
     * No passing loop (Shin-Kobe, Atami, Okayama, Hiroshima): trains leave
     * in the order they came, and one that catches up follows at the headway.
     */
    data object None : StationPassingCapability {
        override val passingTracks: Int
            get() = 0
    }

    /**
     * A passing loop with [passingTracks] tracks beside the main line
     * (Hamamatsu, Toyohashi, Nishi-Akashi, Himeji, Fukuyama): a slower
     * train calling here may be held for a faster one to pass.
     */
    data class SideSiding(override val passingTracks: Int) : StationPassingCapability

    companion object {
        /** The most tracks a passing loop may have. */
        const val MAXIMUM_PASSING_TRACKS: Int = 16
    }
}

/** A station of the line the engine runs, in the order trains pass them. */
internal data class CorridorDispatchStation(
    val id: String,
    /** The region whose map it is on. */
    val regionID: DelayDispatchRegionID,
    val passingCapability: StationPassingCapability,
    /** The shortest stop a late train may make here, in seconds; a train whose timetable gives it a longer stop makes up the difference. */
    val minimumDwellSeconds: Long = 0L,
    /** The headway of the section from here to the next station when it is longer than the line's, `null` for the line's. */
    val sectionHeadwaySeconds: Long? = null,
    /** The border portal the line passes between here and the next station, which must join this station's region with the next one's; `null` when both are in one region. */
    val portalToNextID: String? = null,
) {
    /**
     * Whether its own fields are in shape: a name, a passing loop of `1..16`
     * tracks if any, a minimum stop and a headway within an hour, a portal
     * named if given.
     */
    val isWellFormed: Boolean
        get() = id.isNotEmpty() &&
            passingCapability.isWellFormed &&
            minimumDwellSeconds in 0L..DelayDispatchDefaults.MAXIMUM_INTERVAL_SECONDS &&
            (sectionHeadwaySeconds == null || sectionHeadwaySeconds in 1L..DelayDispatchDefaults.MAXIMUM_INTERVAL_SECONDS) &&
            (portalToNextID == null || portalToNextID.isNotEmpty())
}

// endregion

// region Trains

/** What a terminal's turnaround gives a train before it runs back. */
internal data class TurnaroundPolicy(
    /** The time the timetable gives it between arriving and leaving again. */
    val scheduledTurnaroundSeconds: Long,
    /** The shortest it can be: cleaning and the crew changing ends. */
    val minTurnaroundSeconds: Long,
    /** The train it runs back as, `null` when it is not named. */
    val returnTrainID: String? = null,
) {
    /** The time it can give up to a late arrival: `maxOf(0, scheduled - minimum)`. */
    val slackSeconds: Long
        get() = maxOf(0L, scheduledTurnaroundSeconds - minTurnaroundSeconds)

    /**
     * Whether it is in shape: a minimum of `0..` and a timetable no shorter
     * than the minimum, both within a week, a return train named if given.
     */
    val isWellFormed: Boolean
        get() = minTurnaroundSeconds in 0L..DelayDispatchDefaults.MAXIMUM_TIMETABLE_SECONDS &&
            scheduledTurnaroundSeconds in minTurnaroundSeconds..DelayDispatchDefaults.MAXIMUM_TIMETABLE_SECONDS &&
            (returnTrainID == null || returnTrainID.isNotEmpty())

    companion object {
        /** A Shinkansen terminal's: at least [DelayDispatchDefaults.SHINKANSEN_MINIMUM_TURNAROUND_SECONDS]. */
        fun shinkansenTerminal(
            scheduledTurnaroundSeconds: Long,
            returnTrainID: String? = null,
        ): TurnaroundPolicy = TurnaroundPolicy(
            scheduledTurnaroundSeconds = scheduledTurnaroundSeconds,
            minTurnaroundSeconds = DelayDispatchDefaults.SHINKANSEN_MINIMUM_TURNAROUND_SECONDS,
            returnTrainID = returnTrainID,
        )

        /** A city metro's: at least [DelayDispatchDefaults.METRO_MINIMUM_TURNAROUND_SECONDS]. */
        fun metroTerminal(
            scheduledTurnaroundSeconds: Long,
            returnTrainID: String? = null,
        ): TurnaroundPolicy = TurnaroundPolicy(
            scheduledTurnaroundSeconds = scheduledTurnaroundSeconds,
            minTurnaroundSeconds = DelayDispatchDefaults.METRO_MINIMUM_TURNAROUND_SECONDS,
            returnTrainID = returnTrainID,
        )
    }
}

/**
 * One train's run down the line: when its timetable has it at each station,
 * from the one it starts at to the one it ends at, with none skipped (a
 * station it does not call at is passed, [Call.stops] false).
 */
internal data class ScheduledTrainLeg(
    val trainID: String,
    val tier: DispatchPriorityTier,
    /** Its stations in the line's order, two at least. */
    val calls: List<Call>,
    /** What its last station's turnaround gives it, `null` when it does not run back. */
    val turnaround: TurnaroundPolicy? = null,
) {
    /** The train at one station. */
    data class Call(
        val stationID: String,
        /** When the timetable has it arrive (or pass), in game seconds; at the first station, ignored. */
        val arrivalSeconds: Long,
        /** When the timetable has it leave (or pass); at the last station, ignored. */
        val departureSeconds: Long,
        /** Whether it calls here; a train passing has the same arrival and departure and cannot be held for another to pass it. */
        val stops: Boolean = true,
        /** The recovery time (余裕時分) of the section to the next station: how much faster than its timetable it can run that section when late, `0 until run`; `0` at the last station. */
        val recoveryAllowanceSeconds: Long = 0L,
    ) {
        /** The timetable's departure as a [DelayDispatchGameTime]. */
        val scheduledDeparture: DelayDispatchGameTime
            get() = DelayDispatchGameTime(seconds = departureSeconds)

        /** The timetable's arrival as a [DelayDispatchGameTime]. */
        val scheduledArrival: DelayDispatchGameTime
            get() = DelayDispatchGameTime(seconds = arrivalSeconds)
    }

    /** Whether its own fields are in shape: a name, two calls at least, a turnaround in shape if any. */
    val isWellFormed: Boolean
        get() = trainID.isNotEmpty() && calls.size >= 2 && (turnaround?.isWellFormed ?: true)
}

/**
 * A delay that starts the cascade: a train leaving a station later than it
 * otherwise could (a door fault, a passenger taken ill, a late crew).
 */
internal data class DelayInjection(
    val trainID: String,
    /** The station it leaves late, any of its stations but its last. */
    val stationID: String,
    /** How much later, `1..SECONDS_PER_DAY`. */
    val extraSeconds: Long,
)

// endregion

// region Overtakes

/**
 * A train standing at a station, about to leave down the next section: what
 * [MultiRegionDelayRecoveryEngine.evaluateOvertake] weighs.
 */
internal data class DispatchTrainState(
    val trainID: String,
    val tier: DispatchPriorityTier,
    /** The earliest it can leave: its timetable, its arrival plus the shortest stop, and any delay put on it here. */
    val readySeconds: Long,
    /** When its timetable has it leave. */
    val scheduledDepartureSeconds: Long,
    /** Whether it calls here, so may be held for another train. */
    val canWaitHere: Boolean,
    /** The fastest it can run the next section: its timetable's running time less the recovery allowance. */
    val minimumRunSecondsToNext: Long,
    /** When its timetable has it at the next station; it never arrives earlier. */
    val scheduledArrivalAtNextSeconds: Long,
)

/**
 * The section ahead as the last train into it left it: when that train left
 * the station and when it reached the next, `null` when no train has gone yet.
 */
internal data class SectionClearance(
    val lastDepartureSeconds: Long?,
    val lastArrivalSeconds: Long?,
) {
    companion object {
        /** No train has gone into the section yet. */
        val FREE = SectionClearance(lastDepartureSeconds = null, lastArrivalSeconds = null)
    }
}

/** A slower train held in a passing loop so a faster one behind it goes first. */
internal data class OvertakeDecision(
    /** The station whose loop the slower train waits in. */
    val stationID: String,
    val heldTrainID: String,
    val heldTier: DispatchPriorityTier,
    val overtakingTrainID: String,
    val overtakingTier: DispatchPriorityTier,
    /** When the faster train leaves (or passes) the station. */
    val overtakingDepartureSeconds: Long,
    /** When the faster train reaches the next station. */
    val overtakingArrivalAtNextSeconds: Long,
    /** The earliest the held train may leave now: the faster train's departure plus the clearance, or its own ready time if later. */
    val heldEarliestDepartureSeconds: Long,
    /** How much later the held train leaves than it would have, `0..`. */
    val heldExtraDelaySeconds: Long,
    /** How much earlier the faster train reaches the next station than it would have behind the slower one, `1..`. */
    val overtakingSavedSeconds: Long,
    /** Whether the timetable already has the faster train leave first (a planned 待避), not one the dispatcher made. */
    val wasPlanned: Boolean,
)

// endregion

// region Results

/**
 * What a terminal's turnaround did with a late arrival:
 * `absorbed = min(delay, max(0, scheduled - minimum))`, and the rest is
 * carried into the train running back.
 */
internal data class TurnaroundRecovery(
    /** The arrival's delay, `0` when it was early or on time. */
    val arrivalDelaySeconds: Long,
    /** The time the turnaround could give up. */
    val slackSeconds: Long,
    /** The part of the delay the turnaround swallowed. */
    val absorbedSeconds: Long,
    /** The part the train running back leaves late by, never negative. */
    val propagatedReturnDelaySeconds: Long,
    /** The train it runs back as, when named. */
    val returnTrainID: String?,
)

/**
 * A train's delay as it passed one border portal: the same field names as
 * GameCore `PortalHandover`, for the hand-over to the next region's map.
 */
internal data class PortalDelaySnapshot(
    val portalID: String,
    val fromRegion: DelayDispatchRegionID,
    val toRegion: DelayDispatchRegionID,
    val trainID: String,
    /** The middle of its run through the section the portal is in: `departure + (arrival - departure) / 2`, rounded down. */
    val crossingTimeSeconds: Long,
    /** The same of its timetable. */
    val scheduledCrossingTimeSeconds: Long,
    /** How late it crossed, `0..`. */
    val delaySeconds: Long,
)

/**
 * What one start of delay did to the whole line: every train's times, the
 * overtakes the dispatcher made, the delays carried through each portal, and
 * the dispatcher's summary.
 */
internal data class DelayCascadeReport(
    /** Every train, by its first timetabled departure, then its name. */
    val trains: List<TrainOutcome>,
    /** Every overtake, planned ones too, station by station in the order they happened. */
    val overtakes: List<OvertakeDecision>,
    /** Every train through every portal, section by section down the line, then by crossing time, then by train. */
    val portalSnapshots: List<PortalDelaySnapshot>,
    val summary: Summary,
) {
    /** A train at one station. */
    data class StationRecord(
        val stationID: String,
        val regionID: DelayDispatchRegionID,
        /** When it arrived (or passed), `null` at its first station. */
        val arrivalSeconds: Long?,
        /** When it left (or passed), `null` at its last station. */
        val departureSeconds: Long?,
        /** How late it arrived, `0` at its first station. */
        val arrivalDelaySeconds: Long,
        /** How late it left, `0` at its last station. */
        val departureDelaySeconds: Long,
    ) {
        /** Its delay at the station: how late it left, or at its last station how late it arrived. */
        val delaySeconds: Long
            get() = if (departureSeconds == null) arrivalDelaySeconds else departureDelaySeconds
    }

    /** One train's run. */
    data class TrainOutcome(
        val trainID: String,
        val tier: DispatchPriorityTier,
        val stations: List<StationRecord>,
        /** The most it was late anywhere, arriving or leaving. */
        val maximumDelaySeconds: Long,
        /** How late it reached its last station. */
        val terminalDelaySeconds: Long,
        /** The station from which it ran on time to the end, `null` when it was never late or was still late at its end. */
        val recoveryStationID: String?,
        /** When it left that station on time (or arrived, at its last). */
        val recoveredAtSeconds: Long?,
        /** What its terminal's turnaround did, `null` when it does not run back. */
        val turnaround: TurnaroundRecovery?,
    ) {
        /** Whether it was late anywhere. */
        val wasDelayed: Boolean
            get() = maximumDelaySeconds > 0L
    }

    /** The dispatcher's summary (運転整理): how bad, how wide, how much the turnarounds swallowed and how much crossed into another region. */
    data class Summary(
        /** The most any train was late. */
        val maximumDelaySeconds: Long,
        /** The trains late anywhere. */
        val affectedTrainCount: Int,
        /** The trains still late at their last station. */
        val unrecoveredTrainCount: Int,
        /** The sum of every train's delay at its last station. */
        val totalTerminalDelaySeconds: Long,
        /** The sum of what the turnarounds swallowed. */
        val totalAbsorbedSeconds: Long,
        /** The sum of what the turnarounds passed on to trains running back. */
        val totalPropagatedReturnDelaySeconds: Long,
        /** The sum of the delays carried through the portals into another region. */
        val crossRegionSpilloverSeconds: Long,
        /** The overtakes the dispatcher made, planned ones not counted. */
        val unplannedOvertakeCount: Int,
    )

    /** The train named [trainID], `null` when none is. */
    fun outcome(trainID: String): TrainOutcome? = trains.firstOrNull { it.trainID == trainID }
}

// endregion

// region Errors

/**
 * Why the engine refused its inputs, the first problem found: the line's
 * settings, then the stations in order, then the trains in order, then the
 * delays in order, then whether the timetable runs on time at all.
 */
internal sealed class DelayDispatchInputError(message: String) : IllegalArgumentException(message) {
    /** A headway outside `1..` an hour. */
    data class HeadwayOutOfRange(val seconds: Long) :
        DelayDispatchInputError("headwayOutOfRange($seconds)")

    /** An overtake clearance outside `0..` an hour. */
    data class ClearanceOutOfRange(val seconds: Long) :
        DelayDispatchInputError("clearanceOutOfRange($seconds)")

    /** Fewer than two stations. */
    data object CorridorTooShort :
        DelayDispatchInputError("corridorTooShort")

    data class StationOutOfShape(val stationID: String) :
        DelayDispatchInputError("stationOutOfShape(stationID: $stationID)")

    data class DuplicateStationID(val stationID: String) :
        DelayDispatchInputError("duplicateStationID($stationID)")

    /** The last station names a portal: there is no section after it. */
    data class PortalPastLastStation(val stationID: String) :
        DelayDispatchInputError("portalPastLastStation(stationID: $stationID)")

    /** The next station is in another region but no portal is named. */
    data class RegionChangeWithoutPortal(val stationID: String) :
        DelayDispatchInputError("regionChangeWithoutPortal(stationID: $stationID)")

    /** The portal is not one of the catalog's. */
    data class UnknownPortal(val stationID: String, val portalID: String) :
        DelayDispatchInputError("unknownPortal(stationID: $stationID, portalID: $portalID)")

    /** The portal does not join this station's region with the next one's. */
    data class PortalDoesNotJoin(val stationID: String, val portalID: String) :
        DelayDispatchInputError("portalDoesNotJoin(stationID: $stationID, portalID: $portalID)")

    data class TrainOutOfShape(val trainID: String) :
        DelayDispatchInputError("trainOutOfShape(trainID: $trainID)")

    data class DuplicateTrainID(val trainID: String) :
        DelayDispatchInputError("duplicateTrainID($trainID)")

    /** A call at a station the line does not have. */
    data class UnknownStation(val trainID: String, val stationID: String) :
        DelayDispatchInputError("unknownStation(trainID: $trainID, stationID: $stationID)")

    /** Calls not at consecutive stations of the line, in its order. */
    data class CallsNotInCorridorOrder(val trainID: String) :
        DelayDispatchInputError("callsNotInCorridorOrder(trainID: $trainID)")

    /** A time out of a week, a departure before its arrival, a pass with a stop's times, a section of no running time, or a recovery allowance outside `0 until run`. */
    data class TimesOutOfOrder(val trainID: String, val stationID: String) :
        DelayDispatchInputError("timesOutOfOrder(trainID: $trainID, stationID: $stationID)")

    data class UnknownInjectionTrain(val trainID: String) :
        DelayDispatchInputError("unknownInjectionTrain(trainID: $trainID)")

    /** A delay at a station the train does not leave. */
    data class InjectionOffRoute(val trainID: String, val stationID: String) :
        DelayDispatchInputError("injectionOffRoute(trainID: $trainID, stationID: $stationID)")

    /** A delay outside `1..` a day. */
    data class InjectionOutOfRange(val trainID: String, val stationID: String) :
        DelayDispatchInputError("injectionOutOfRange(trainID: $trainID, stationID: $stationID)")

    data class DuplicateInjection(val trainID: String, val stationID: String) :
        DelayDispatchInputError("duplicateInjection(trainID: $trainID, stationID: $stationID)")

    /** With no delay at all, this train cannot keep its timetable here: the timetable itself does not run. */
    data class TimetableNotRunnable(val trainID: String, val stationID: String) :
        DelayDispatchInputError("timetableNotRunnable(trainID: $trainID, stationID: $stationID)")
}

// endregion

// region Deterministic sorted-key JSON codec (matches Swift Codable + JSONEncoder.sortedKeys)

/**
 * Pure Kotlin sorted-key JSON codec over [StyleJson] (no `org.json`, zero
 * floating point). Produces byte-for-byte identical JSON to Swift's
 * `JSONEncoder(outputFormatting: .sortedKeys)` and validates the exact same
 * decoding invariants (`StationPassingCapability`, `DispatchPriorityTier`,
 * `DelayDispatchRegionID`).
 */
internal object DelayDispatchJsonCodec {
    fun encodePriorityTier(value: DispatchPriorityTier): String = StyleJson.write(value.rawValue)

    fun decodePriorityTier(json: String): DispatchPriorityTier =
        parsePriorityTier(StyleJson.parse(json))

    fun encodePriorityTiers(values: List<DispatchPriorityTier>): String =
        StyleJson.write(values.map { it.rawValue })

    fun decodePriorityTiers(json: String): List<DispatchPriorityTier> =
        asList(StyleJson.parse(json), "tiers").map(::parsePriorityTier)

    fun encodePassingCapability(value: StationPassingCapability): String =
        StyleJson.write(toJson(value))

    fun decodePassingCapability(json: String): StationPassingCapability =
        parsePassingCapability(StyleJson.parse(json))

    fun encodeStations(values: List<CorridorDispatchStation>): String =
        StyleJson.write(values.map(::toJson))

    fun decodeStations(json: String): List<CorridorDispatchStation> =
        asList(StyleJson.parse(json), "stations").map(::parseStation)

    fun encodeTrains(values: List<ScheduledTrainLeg>): String =
        StyleJson.write(values.map(::toJson))

    fun decodeTrains(json: String): List<ScheduledTrainLeg> =
        asList(StyleJson.parse(json), "trains").map(::parseTrain)

    fun encodeDelays(values: List<DelayInjection>): String =
        StyleJson.write(values.map(::toJson))

    fun decodeDelays(json: String): List<DelayInjection> =
        asList(StyleJson.parse(json), "delays").map(::parseDelayInjection)

    fun encodeTurnaroundRecovery(value: TurnaroundRecovery): String =
        StyleJson.write(toJson(value))

    fun decodeTurnaroundRecovery(json: String): TurnaroundRecovery =
        parseTurnaroundRecovery(StyleJson.parse(json))

    fun encodeReport(value: DelayCascadeReport): String =
        StyleJson.write(toJson(value))

    fun decodeReport(json: String): DelayCascadeReport =
        parseReport(StyleJson.parse(json))

    private fun toJson(value: StationPassingCapability): Map<String, Any?> = when (value) {
        StationPassingCapability.None -> linkedMapOf("kind" to "none")
        is StationPassingCapability.SideSiding -> linkedMapOf(
            "kind" to "sideSiding",
            "passingTracks" to value.passingTracks,
        )
    }

    private fun toJson(value: CorridorDispatchStation): Map<String, Any?> = LinkedHashMap<String, Any?>().apply {
        put("id", value.id)
        put("minimumDwellSeconds", value.minimumDwellSeconds)
        put("passingCapability", toJson(value.passingCapability))
        value.portalToNextID?.let { put("portalToNextID", it) }
        put("regionID", value.regionID.rawValue)
        value.sectionHeadwaySeconds?.let { put("sectionHeadwaySeconds", it) }
    }

    private fun toJson(value: TurnaroundPolicy): Map<String, Any?> = LinkedHashMap<String, Any?>().apply {
        put("minTurnaroundSeconds", value.minTurnaroundSeconds)
        value.returnTrainID?.let { put("returnTrainID", it) }
        put("scheduledTurnaroundSeconds", value.scheduledTurnaroundSeconds)
    }

    private fun toJson(value: ScheduledTrainLeg.Call): Map<String, Any?> = linkedMapOf(
        "arrivalSeconds" to value.arrivalSeconds,
        "departureSeconds" to value.departureSeconds,
        "recoveryAllowanceSeconds" to value.recoveryAllowanceSeconds,
        "stationID" to value.stationID,
        "stops" to value.stops,
    )

    private fun toJson(value: ScheduledTrainLeg): Map<String, Any?> = LinkedHashMap<String, Any?>().apply {
        put("calls", value.calls.map(::toJson))
        put("tier", value.tier.rawValue)
        put("trainID", value.trainID)
        value.turnaround?.let { put("turnaround", toJson(it)) }
    }

    private fun toJson(value: DelayInjection): Map<String, Any?> = linkedMapOf(
        "extraSeconds" to value.extraSeconds,
        "stationID" to value.stationID,
        "trainID" to value.trainID,
    )

    private fun toJson(value: OvertakeDecision): Map<String, Any?> = linkedMapOf(
        "heldEarliestDepartureSeconds" to value.heldEarliestDepartureSeconds,
        "heldExtraDelaySeconds" to value.heldExtraDelaySeconds,
        "heldTier" to value.heldTier.rawValue,
        "heldTrainID" to value.heldTrainID,
        "overtakingArrivalAtNextSeconds" to value.overtakingArrivalAtNextSeconds,
        "overtakingDepartureSeconds" to value.overtakingDepartureSeconds,
        "overtakingSavedSeconds" to value.overtakingSavedSeconds,
        "overtakingTier" to value.overtakingTier.rawValue,
        "overtakingTrainID" to value.overtakingTrainID,
        "stationID" to value.stationID,
        "wasPlanned" to value.wasPlanned,
    )

    private fun toJson(value: TurnaroundRecovery): Map<String, Any?> = LinkedHashMap<String, Any?>().apply {
        put("absorbedSeconds", value.absorbedSeconds)
        put("arrivalDelaySeconds", value.arrivalDelaySeconds)
        put("propagatedReturnDelaySeconds", value.propagatedReturnDelaySeconds)
        value.returnTrainID?.let { put("returnTrainID", it) }
        put("slackSeconds", value.slackSeconds)
    }

    private fun toJson(value: PortalDelaySnapshot): Map<String, Any?> = linkedMapOf(
        "crossingTimeSeconds" to value.crossingTimeSeconds,
        "delaySeconds" to value.delaySeconds,
        "fromRegion" to value.fromRegion.rawValue,
        "portalID" to value.portalID,
        "scheduledCrossingTimeSeconds" to value.scheduledCrossingTimeSeconds,
        "toRegion" to value.toRegion.rawValue,
        "trainID" to value.trainID,
    )

    private fun toJson(value: DelayCascadeReport.StationRecord): Map<String, Any?> = LinkedHashMap<String, Any?>().apply {
        put("arrivalDelaySeconds", value.arrivalDelaySeconds)
        value.arrivalSeconds?.let { put("arrivalSeconds", it) }
        put("departureDelaySeconds", value.departureDelaySeconds)
        value.departureSeconds?.let { put("departureSeconds", it) }
        put("regionID", value.regionID.rawValue)
        put("stationID", value.stationID)
    }

    private fun toJson(value: DelayCascadeReport.TrainOutcome): Map<String, Any?> = LinkedHashMap<String, Any?>().apply {
        put("maximumDelaySeconds", value.maximumDelaySeconds)
        value.recoveredAtSeconds?.let { put("recoveredAtSeconds", it) }
        value.recoveryStationID?.let { put("recoveryStationID", it) }
        put("stations", value.stations.map(::toJson))
        put("terminalDelaySeconds", value.terminalDelaySeconds)
        put("tier", value.tier.rawValue)
        put("trainID", value.trainID)
        value.turnaround?.let { put("turnaround", toJson(it)) }
    }

    private fun toJson(value: DelayCascadeReport.Summary): Map<String, Any?> = linkedMapOf(
        "affectedTrainCount" to value.affectedTrainCount,
        "crossRegionSpilloverSeconds" to value.crossRegionSpilloverSeconds,
        "maximumDelaySeconds" to value.maximumDelaySeconds,
        "totalAbsorbedSeconds" to value.totalAbsorbedSeconds,
        "totalPropagatedReturnDelaySeconds" to value.totalPropagatedReturnDelaySeconds,
        "totalTerminalDelaySeconds" to value.totalTerminalDelaySeconds,
        "unplannedOvertakeCount" to value.unplannedOvertakeCount,
        "unrecoveredTrainCount" to value.unrecoveredTrainCount,
    )

    private fun toJson(value: DelayCascadeReport): Map<String, Any?> = linkedMapOf(
        "overtakes" to value.overtakes.map(::toJson),
        "portalSnapshots" to value.portalSnapshots.map(::toJson),
        "summary" to toJson(value.summary),
        "trains" to value.trains.map(::toJson),
    )

    private fun parsePriorityTier(raw: Any?): DispatchPriorityTier {
        val text = raw as? String ?: throw IllegalArgumentException("Expected DispatchPriorityTier string")
        return DispatchPriorityTier.fromRawValue(text)
            ?: throw IllegalArgumentException("Unknown DispatchPriorityTier: '$text'")
    }

    private fun parseRegionID(raw: Any?): DelayDispatchRegionID {
        val text = raw as? String ?: throw IllegalArgumentException("Expected DelayDispatchRegionID string")
        return DelayDispatchRegionID.fromRawValue(text)
            ?: throw IllegalArgumentException("Unknown DelayDispatchRegionID: '$text'")
    }

    private fun parsePassingCapability(raw: Any?): StationPassingCapability {
        val obj = asObject(raw, "StationPassingCapability")
        val capability = when (val kind = reqString(obj, "kind")) {
            "none" -> StationPassingCapability.None
            "sideSiding" -> StationPassingCapability.SideSiding(passingTracks = reqInt(obj, "passingTracks"))
            else -> throw IllegalArgumentException("A station's passing capability is none or sideSiding, got '$kind'.")
        }
        if (!capability.isWellFormed) {
            throw IllegalArgumentException("A passing loop has 1 to ${StationPassingCapability.MAXIMUM_PASSING_TRACKS} tracks.")
        }
        return capability
    }

    private fun parseStation(raw: Any?): CorridorDispatchStation {
        val obj = asObject(raw, "CorridorDispatchStation")
        return CorridorDispatchStation(
            id = reqString(obj, "id"),
            regionID = parseRegionID(obj["regionID"]),
            passingCapability = parsePassingCapability(obj["passingCapability"]),
            minimumDwellSeconds = reqLong(obj, "minimumDwellSeconds"),
            sectionHeadwaySeconds = optLong(obj, "sectionHeadwaySeconds"),
            portalToNextID = optString(obj, "portalToNextID"),
        )
    }

    private fun parseTurnaroundPolicy(raw: Any?): TurnaroundPolicy {
        val obj = asObject(raw, "TurnaroundPolicy")
        return TurnaroundPolicy(
            scheduledTurnaroundSeconds = reqLong(obj, "scheduledTurnaroundSeconds"),
            minTurnaroundSeconds = reqLong(obj, "minTurnaroundSeconds"),
            returnTrainID = optString(obj, "returnTrainID"),
        )
    }

    private fun parseCall(raw: Any?): ScheduledTrainLeg.Call {
        val obj = asObject(raw, "ScheduledTrainLeg.Call")
        return ScheduledTrainLeg.Call(
            stationID = reqString(obj, "stationID"),
            arrivalSeconds = reqLong(obj, "arrivalSeconds"),
            departureSeconds = reqLong(obj, "departureSeconds"),
            stops = reqBoolean(obj, "stops"),
            recoveryAllowanceSeconds = reqLong(obj, "recoveryAllowanceSeconds"),
        )
    }

    private fun parseTrain(raw: Any?): ScheduledTrainLeg {
        val obj = asObject(raw, "ScheduledTrainLeg")
        return ScheduledTrainLeg(
            trainID = reqString(obj, "trainID"),
            tier = parsePriorityTier(obj["tier"]),
            calls = asList(obj["calls"], "calls").map(::parseCall),
            turnaround = obj["turnaround"]?.let(::parseTurnaroundPolicy),
        )
    }

    private fun parseDelayInjection(raw: Any?): DelayInjection {
        val obj = asObject(raw, "DelayInjection")
        return DelayInjection(
            trainID = reqString(obj, "trainID"),
            stationID = reqString(obj, "stationID"),
            extraSeconds = reqLong(obj, "extraSeconds"),
        )
    }

    private fun parseOvertakeDecision(raw: Any?): OvertakeDecision {
        val obj = asObject(raw, "OvertakeDecision")
        return OvertakeDecision(
            stationID = reqString(obj, "stationID"),
            heldTrainID = reqString(obj, "heldTrainID"),
            heldTier = parsePriorityTier(obj["heldTier"]),
            overtakingTrainID = reqString(obj, "overtakingTrainID"),
            overtakingTier = parsePriorityTier(obj["overtakingTier"]),
            overtakingDepartureSeconds = reqLong(obj, "overtakingDepartureSeconds"),
            overtakingArrivalAtNextSeconds = reqLong(obj, "overtakingArrivalAtNextSeconds"),
            heldEarliestDepartureSeconds = reqLong(obj, "heldEarliestDepartureSeconds"),
            heldExtraDelaySeconds = reqLong(obj, "heldExtraDelaySeconds"),
            overtakingSavedSeconds = reqLong(obj, "overtakingSavedSeconds"),
            wasPlanned = reqBoolean(obj, "wasPlanned"),
        )
    }

    private fun parseTurnaroundRecovery(raw: Any?): TurnaroundRecovery {
        val obj = asObject(raw, "TurnaroundRecovery")
        return TurnaroundRecovery(
            arrivalDelaySeconds = reqLong(obj, "arrivalDelaySeconds"),
            slackSeconds = reqLong(obj, "slackSeconds"),
            absorbedSeconds = reqLong(obj, "absorbedSeconds"),
            propagatedReturnDelaySeconds = reqLong(obj, "propagatedReturnDelaySeconds"),
            returnTrainID = optString(obj, "returnTrainID"),
        )
    }

    private fun parsePortalSnapshot(raw: Any?): PortalDelaySnapshot {
        val obj = asObject(raw, "PortalDelaySnapshot")
        return PortalDelaySnapshot(
            portalID = reqString(obj, "portalID"),
            fromRegion = parseRegionID(obj["fromRegion"]),
            toRegion = parseRegionID(obj["toRegion"]),
            trainID = reqString(obj, "trainID"),
            crossingTimeSeconds = reqLong(obj, "crossingTimeSeconds"),
            scheduledCrossingTimeSeconds = reqLong(obj, "scheduledCrossingTimeSeconds"),
            delaySeconds = reqLong(obj, "delaySeconds"),
        )
    }

    private fun parseStationRecord(raw: Any?): DelayCascadeReport.StationRecord {
        val obj = asObject(raw, "DelayCascadeReport.StationRecord")
        return DelayCascadeReport.StationRecord(
            stationID = reqString(obj, "stationID"),
            regionID = parseRegionID(obj["regionID"]),
            arrivalSeconds = optLong(obj, "arrivalSeconds"),
            departureSeconds = optLong(obj, "departureSeconds"),
            arrivalDelaySeconds = reqLong(obj, "arrivalDelaySeconds"),
            departureDelaySeconds = reqLong(obj, "departureDelaySeconds"),
        )
    }

    private fun parseTrainOutcome(raw: Any?): DelayCascadeReport.TrainOutcome {
        val obj = asObject(raw, "DelayCascadeReport.TrainOutcome")
        return DelayCascadeReport.TrainOutcome(
            trainID = reqString(obj, "trainID"),
            tier = parsePriorityTier(obj["tier"]),
            stations = asList(obj["stations"], "stations").map(::parseStationRecord),
            maximumDelaySeconds = reqLong(obj, "maximumDelaySeconds"),
            terminalDelaySeconds = reqLong(obj, "terminalDelaySeconds"),
            recoveryStationID = optString(obj, "recoveryStationID"),
            recoveredAtSeconds = optLong(obj, "recoveredAtSeconds"),
            turnaround = obj["turnaround"]?.let(::parseTurnaroundRecovery),
        )
    }

    private fun parseSummary(raw: Any?): DelayCascadeReport.Summary {
        val obj = asObject(raw, "DelayCascadeReport.Summary")
        return DelayCascadeReport.Summary(
            maximumDelaySeconds = reqLong(obj, "maximumDelaySeconds"),
            affectedTrainCount = reqInt(obj, "affectedTrainCount"),
            unrecoveredTrainCount = reqInt(obj, "unrecoveredTrainCount"),
            totalTerminalDelaySeconds = reqLong(obj, "totalTerminalDelaySeconds"),
            totalAbsorbedSeconds = reqLong(obj, "totalAbsorbedSeconds"),
            totalPropagatedReturnDelaySeconds = reqLong(obj, "totalPropagatedReturnDelaySeconds"),
            crossRegionSpilloverSeconds = reqLong(obj, "crossRegionSpilloverSeconds"),
            unplannedOvertakeCount = reqInt(obj, "unplannedOvertakeCount"),
        )
    }

    private fun parseReport(raw: Any?): DelayCascadeReport {
        val obj = asObject(raw, "DelayCascadeReport")
        return DelayCascadeReport(
            trains = asList(obj["trains"], "trains").map(::parseTrainOutcome),
            overtakes = asList(obj["overtakes"], "overtakes").map(::parseOvertakeDecision),
            portalSnapshots = asList(obj["portalSnapshots"], "portalSnapshots").map(::parsePortalSnapshot),
            summary = parseSummary(obj["summary"]),
        )
    }

    @Suppress("UNCHECKED_CAST")
    private fun asObject(raw: Any?, name: String): Map<String, Any?> =
        raw as? Map<String, Any?> ?: throw IllegalArgumentException("Expected JSON object for $name")

    private fun asList(raw: Any?, name: String): List<Any?> =
        raw as? List<Any?> ?: throw IllegalArgumentException("Expected JSON array for $name")

    private fun reqString(obj: Map<String, Any?>, key: String): String =
        obj[key] as? String ?: throw IllegalArgumentException("Expected string for '$key'")

    private fun optString(obj: Map<String, Any?>, key: String): String? {
        val value = obj[key] ?: return null
        return value as? String ?: throw IllegalArgumentException("Expected string or null for '$key'")
    }

    private fun reqBoolean(obj: Map<String, Any?>, key: String): Boolean =
        obj[key] as? Boolean ?: throw IllegalArgumentException("Expected boolean for '$key'")

    private fun reqInt(obj: Map<String, Any?>, key: String): Int {
        val num = obj[key] as? StyleJsonNumber ?: throw IllegalArgumentException("Expected integer for '$key'")
        return num.text.toIntOrNull() ?: throw IllegalArgumentException("Expected Int for '$key', got '${num.text}'")
    }

    private fun reqLong(obj: Map<String, Any?>, key: String): Long {
        val num = obj[key] as? StyleJsonNumber ?: throw IllegalArgumentException("Expected integer for '$key'")
        return num.text.toLongOrNull() ?: throw IllegalArgumentException("Expected Long for '$key', got '${num.text}'")
    }

    private fun optLong(obj: Map<String, Any?>, key: String): Long? {
        val value = obj[key] ?: return null
        val num = value as? StyleJsonNumber ?: throw IllegalArgumentException("Expected integer or null for '$key'")
        return num.text.toLongOrNull() ?: throw IllegalArgumentException("Expected Long for '$key', got '${num.text}'")
    }
}

// endregion
