package io.github.a91453.railwaygame

/*
 * Decision 2484: real-time signal waits, deadlocks and held departures through
 * `Sources/GameCoreC/DeadlockBridge.swift` (`rg_world_signal_alerts_json`).
 *
 * Pure Kotlin data and bridge layer: zero Android / Compose UI dependencies,
 * zero non-null assertion operators, deterministic ordering and whole-number JSON parsing via
 * [MiniJson]. GameCore stays the sole authority; this reads its snapshot and
 * offers typed filtering and summary helpers for 2D/3D maps, train cards and
 * alert lists. Any malformed, truncated or inconsistent JSON returns `null`,
 * never an exception.
 */

private const val SIGNAL_ALERTS_SCHEMA = 1L
private const val MAX_LATITUDE_E7 = 900_000_000L
private const val MAX_LONGITUDE_E7 = 1_800_000_000L

private fun <T> readingSignalAlerts(json: ByteArray?, read: (MultiRegionJsonObject) -> T): T? = try {
    MiniJson.parseObject(json)?.let(::MultiRegionJsonObject)?.takeIf { it.long("schema") == SIGNAL_ALERTS_SCHEMA }?.let(read)
} catch (_: MultiRegionDecodingException) {
    null
}

private fun MultiRegionJsonObject.positiveId(key: String): Long {
    val id = long(key)
    if (id < 1L) throw MultiRegionDecodingException("\"$key\" must be >= 1.")
    return id
}

private fun MultiRegionJsonObject.optionalPositiveId(key: String): Long? =
    optional(key)?.let { value ->
        val id = MultiRegionJson.asLong(value)
        if (id < 1L) throw MultiRegionDecodingException("\"$key\" must be >= 1.")
        id
    }

private fun MultiRegionJsonObject.optionalText(key: String): String? =
    optional(key)?.let(MultiRegionJson::asText)

private fun MultiRegionJsonObject.nonEmptyText(key: String): String {
    val value = text(key)
    if (value.isEmpty()) throw MultiRegionDecodingException("\"$key\" must not be empty.")
    return value
}

private fun MultiRegionJsonObject.nonNegativeInt(key: String): Int {
    val number = long(key)
    if (number < 0L || number > Int.MAX_VALUE) throw MultiRegionDecodingException("\"$key\" is out of range.")
    return number.toInt()
}

private fun MultiRegionJsonObject.optionalLocation(key: String): SignalLocation? =
    optional(key)?.let { SignalLocation.fromJson(MultiRegionJsonObject(it)) }

/**
 * A point on the railway in GameCore world units (`1/64 m`), 3D scene
 * millimetres relative to the bridge's `sceneOrigin`, and optional WGS-84
 * coordinates (`1e-7` degrees; `null` on a blank map without a geo anchor).
 */
internal data class SignalLocation(
    val worldX: Long,
    val worldY: Long,
    val sceneXMm: Long,
    val sceneZMm: Long,
    val latitudeE7: Long?,
    val longitudeE7: Long?,
) {
    val sceneXMetres: Double get() = sceneXMm / 1_000.0
    val sceneZMetres: Double get() = sceneZMm / 1_000.0
    val latitude: Double? get() = latitudeE7?.let { it / 10_000_000.0 }
    val longitude: Double? get() = longitudeE7?.let { it / 10_000_000.0 }

    companion object {
        internal fun fromJson(obj: MultiRegionJsonObject): SignalLocation {
            val lat = obj.optional("latitudeE7")?.let(MultiRegionJson::asLong)
            val lon = obj.optional("longitudeE7")?.let(MultiRegionJson::asLong)
            if ((lat == null) != (lon == null)) {
                throw MultiRegionDecodingException("latitudeE7 and longitudeE7 must both be present or both null.")
            }
            if (lat != null && (lat < -MAX_LATITUDE_E7 || lat > MAX_LATITUDE_E7)) {
                throw MultiRegionDecodingException("latitudeE7 out of range.")
            }
            if (lon != null && (lon < -MAX_LONGITUDE_E7 || lon > MAX_LONGITUDE_E7)) {
                throw MultiRegionDecodingException("longitudeE7 out of range.")
            }
            return SignalLocation(
                worldX = obj.long("worldX"),
                worldY = obj.long("worldY"),
                sceneXMm = obj.long("sceneXMm"),
                sceneZMm = obj.long("sceneZMm"),
                latitudeE7 = lat,
                longitudeE7 = lon,
            )
        }
    }
}

/**
 * Why a train waits for its route (1:1 with iOS `TrafficOverlay.WaitReason` and
 * `ServiceText.routeWaitText`). Unrecognized non-empty values degrade to
 * [UNKNOWN] so future GameCoreC additions never drop live deadlock warnings.
 */
internal enum class RouteWaitReason(val rawValue: String) {
    DEADLOCK("deadlock"),
    MEET("meet"),
    STAND_ASIDE("standAside"),
    FOLLOWING("following"),
    ROUTE("route"),
    YIELD_TURN("yieldTurn"),
    PLATFORM_QUEUE("platformQueue"),
    UNKNOWN("unknown"),
    ;

    companion object {
        fun of(raw: String): RouteWaitReason = entries.firstOrNull { it.rawValue == raw } ?: UNKNOWN
    }
}

/**
 * Why the holder train will not move off by itself (1:1 with iOS
 * `ServiceText.StandingStill`, decision 497).
 */
internal enum class HolderStandingStillReason(val rawValue: String) {
    STOPPED_BY_PLAYER("stoppedByPlayer"),
    NO_ROUTE("noRoute"),
    DEPOT_FULL("depotFull"),
    ON_NO_LINE("onNoLine"),
    OUT_OF_HOURS("outOfHours"),
    UNKNOWN("unknown"),
    ;

    companion object {
        fun of(raw: String): HolderStandingStillReason = entries.firstOrNull { it.rawValue == raw } ?: UNKNOWN
    }
}

/**
 * Why a train due to leave stands held by infrastructure rather than another
 * train (1:1 with `GameCore.HeldDeparture`, decision 497).
 */
internal enum class HeldDepartureReason(val rawValue: String) {
    NO_ROUTE("noRoute"),
    DEPOT_FULL("depotFull"),
    UNKNOWN("unknown"),
    ;

    companion object {
        fun of(raw: String): HeldDepartureReason = entries.firstOrNull { it.rawValue == raw } ?: UNKNOWN
    }
}

/**
 * Track resource contested between a waiting train and its holder
 * (`GameCore.TrackResource`). Unknown resource kinds degrade safely to
 * [Unknown] instead of failing the snapshot.
 */
internal sealed interface ContestedResource {
    val location: SignalLocation?
    val stationId: Long?
    val stationName: String?

    data class Node(
        val nodeId: Long,
        override val location: SignalLocation?,
    ) : ContestedResource {
        override val stationId: Long? get() = null
        override val stationName: String? get() = null
    }

    data class Span(
        val edgeId: Long,
        val startUnits: Long,
        val endUnits: Long,
        override val stationId: Long?,
        override val stationName: String?,
        override val location: SignalLocation?,
    ) : ContestedResource {
        val lengthUnits: Long get() = endUnits - startUnits
    }

    data class Station(
        override val stationId: Long,
        override val stationName: String?,
        override val location: SignalLocation?,
    ) : ContestedResource

    data class Unknown(
        val rawKind: String,
        override val stationId: Long?,
        override val stationName: String?,
        override val location: SignalLocation?,
    ) : ContestedResource

    companion object {
        internal val canonicalOrder: Comparator<ContestedResource> = Comparator { a, b ->
            val rankDiff = rank(a) - rank(b)
            if (rankDiff != 0) return@Comparator rankDiff
            when {
                a is Node && b is Node -> a.nodeId.compareTo(b.nodeId)
                a is Span && b is Span -> compareValuesBy(a, b, { it.edgeId }, { it.startUnits }, { it.endUnits })
                a is Station && b is Station -> a.stationId.compareTo(b.stationId)
                a is Unknown && b is Unknown -> a.rawKind.compareTo(b.rawKind)
                else -> 0
            }
        }

        private fun rank(resource: ContestedResource): Int = when (resource) {
            is Node -> 0
            is Span -> 1
            is Station -> 2
            is Unknown -> 3
        }

        internal fun fromJson(value: JsonValue): ContestedResource {
            val obj = MultiRegionJsonObject(value)
            val kind = obj.nonEmptyText("kind")
            val location = obj.optionalLocation("location")
            return when (kind) {
                "node" -> Node(
                    nodeId = obj.positiveId("nodeId"),
                    location = location,
                )
                "span" -> {
                    val edgeId = obj.positiveId("edgeId")
                    val start = obj.long("start")
                    val end = obj.long("end")
                    if (start < 0L || end <= start) {
                        throw MultiRegionDecodingException("span must satisfy 0 <= start < end.")
                    }
                    Span(
                        edgeId = edgeId,
                        startUnits = start,
                        endUnits = end,
                        stationId = obj.optionalPositiveId("stationId"),
                        stationName = obj.optionalText("stationName"),
                        location = location,
                    )
                }
                "station" -> Station(
                    stationId = obj.positiveId("stationId"),
                    stationName = obj.optionalText("stationName"),
                    location = location,
                )
                else -> Unknown(
                    rawKind = kind,
                    stationId = obj.optionalPositiveId("stationId"),
                    stationName = obj.optionalText("stationName"),
                    location = location,
                )
            }
        }
    }
}

/** One train waiting for its route under traffic control (or spacing ring). */
internal data class RouteWaitAlert(
    val trainId: Long,
    val trainName: String,
    val lineId: Long?,
    val lineName: String?,
    val holderTrainId: Long,
    val holderTrainName: String,
    val holderLineId: Long?,
    val holderLineName: String?,
    val isDeadlocked: Boolean,
    /** Deadlocked, or waiting for a holder that will not move by itself (iOS `MapAlerts.situationAlerts`). */
    val isStuck: Boolean,
    val isAtPassingPlace: Boolean,
    val reason: RouteWaitReason,
    val holderStandingStill: HolderStandingStillReason?,
    val stationId: Long?,
    val stationName: String?,
    val location: SignalLocation?,
    /** Nearest contested point to the waiting train's head (iOS `TrafficOverlay.Wait.to`). */
    val focusLocation: SignalLocation?,
    val contested: List<ContestedResource>,
) {
    fun involvesStation(stationId: Long): Boolean =
        this.stationId == stationId || contested.any { it.stationId == stationId }

    companion object {
        internal fun fromJson(value: JsonValue): RouteWaitAlert {
            val obj = MultiRegionJsonObject(value)
            val holderStillRaw = obj.optionalText("holderStandingStill")
            if (holderStillRaw != null && holderStillRaw.isEmpty()) {
                throw MultiRegionDecodingException("holderStandingStill must be null or non-empty.")
            }
            return RouteWaitAlert(
                trainId = obj.positiveId("trainId"),
                trainName = obj.text("trainName"),
                lineId = obj.optionalPositiveId("lineId"),
                lineName = obj.optionalText("lineName"),
                holderTrainId = obj.positiveId("holderTrainId"),
                holderTrainName = obj.text("holderTrainName"),
                holderLineId = obj.optionalPositiveId("holderLineId"),
                holderLineName = obj.optionalText("holderLineName"),
                isDeadlocked = obj.bool("isDeadlocked"),
                isStuck = obj.bool("isStuck"),
                isAtPassingPlace = obj.bool("isAtPassingPlace"),
                reason = RouteWaitReason.of(obj.nonEmptyText("reason")),
                holderStandingStill = holderStillRaw?.let(HolderStandingStillReason::of),
                stationId = obj.optionalPositiveId("stationId"),
                stationName = obj.optionalText("stationName"),
                location = obj.optionalLocation("location"),
                focusLocation = obj.optionalLocation("focusLocation"),
                contested = obj.list("contested", ContestedResource::fromJson).sortedWith(ContestedResource.canonicalOrder),
            )
        }
    }
}

/** One train held by missing track route or a full depot (`GameCore.HeldDeparture`). */
internal data class HeldDepartureAlert(
    val trainId: Long,
    val trainName: String,
    val lineId: Long?,
    val lineName: String?,
    val reason: HeldDepartureReason,
    val targetStationId: Long,
    val targetStationName: String,
    val atStationId: Long?,
    val atStationName: String?,
    val blockingOtherTrains: Boolean,
    val isStranded: Boolean,
    val location: SignalLocation?,
) {
    /**
     * Decision 1270: a depot-full wait shows a map bubble only while another
     * train waits for this train; its own train card always shows the reason.
     */
    val showsOnMap: Boolean
        get() = reason != HeldDepartureReason.DEPOT_FULL || blockingOtherTrains

    fun involvesStation(stationId: Long): Boolean =
        atStationId == stationId || targetStationId == stationId

    companion object {
        internal fun fromJson(value: JsonValue): HeldDepartureAlert {
            val obj = MultiRegionJsonObject(value)
            return HeldDepartureAlert(
                trainId = obj.positiveId("trainId"),
                trainName = obj.text("trainName"),
                lineId = obj.optionalPositiveId("lineId"),
                lineName = obj.optionalText("lineName"),
                reason = HeldDepartureReason.of(obj.nonEmptyText("reason")),
                targetStationId = obj.positiveId("targetStationId"),
                targetStationName = obj.text("targetStationName"),
                atStationId = obj.optionalPositiveId("atStationId"),
                atStationName = obj.optionalText("atStationName"),
                blockingOtherTrains = obj.bool("blockingOtherTrains"),
                isStranded = obj.bool("isStranded"),
                location = obj.optionalLocation("location"),
            )
        }
    }
}

/** Filtered signal-alert summary scoped to one line or one station. */
internal data class SignalAlertsScopeSummary(
    val routeWaits: List<RouteWaitAlert>,
    val heldDepartures: List<HeldDepartureAlert>,
) {
    val deadlockedTrains: List<RouteWaitAlert> get() = routeWaits.filter { it.isDeadlocked }
    val signalWaitingTrains: List<RouteWaitAlert> get() = routeWaits.filter { !it.isDeadlocked }
    val deadlockedCount: Int get() = routeWaits.count { it.isDeadlocked }
    val waitingCount: Int get() = routeWaits.size - deadlockedCount
    val hasCriticalDeadlock: Boolean get() = deadlockedCount > 0
    val isEmpty: Boolean get() = routeWaits.isEmpty() && heldDepartures.isEmpty()
}

/**
 * Full read-only snapshot of signal waits, deadlocks and held departures
 * (`rg_world_signal_alerts_json`). Lists are deterministically sorted by
 * ascending `trainId`; [prioritizedRouteWaits] places deadlocked trains first
 * (matching iOS `MapProblems.shownWaits`).
 */
internal data class SignalAlertsSnapshot(
    val clockSeconds: Long,
    val trafficControlEnabled: Boolean,
    val clearedCount: Int,
    val waitingCount: Int,
    val deadlockedCount: Int,
    val heldDepartureCount: Int,
    val strandedTrainIds: List<Long>,
    val routeWaits: List<RouteWaitAlert>,
    val heldDepartures: List<HeldDepartureAlert>,
) {
    /** Waiting trains ordered by severity: deadlocked first, then stuck, then ascending [RouteWaitAlert.trainId]. */
    val prioritizedRouteWaits: List<RouteWaitAlert>
        get() = routeWaits.sortedWith(
            compareByDescending<RouteWaitAlert> { it.isDeadlocked }
                .thenByDescending { it.isStuck }
                .thenBy { it.trainId },
        )

    /** Trains currently in a deadlock, in ascending [RouteWaitAlert.trainId] order. */
    val deadlockedTrains: List<RouteWaitAlert>
        get() = routeWaits.filter { it.isDeadlocked }

    /** Trains waiting on a signal/route without being deadlocked, in ascending [RouteWaitAlert.trainId] order. */
    val signalWaitingTrains: List<RouteWaitAlert>
        get() = routeWaits.filter { !it.isDeadlocked }

    /** Trains that will not move on their own (deadlocked or waiting on a standing-still holder). */
    val stuckTrains: List<RouteWaitAlert>
        get() = prioritizedRouteWaits.filter { it.isStuck }

    /** Held departures that warrant a map-level alert bubble (decision 1270). */
    val mapVisibleHeldDepartures: List<HeldDepartureAlert>
        get() = heldDepartures.filter { it.showsOnMap }

    /** True when at least one train is deadlocked. */
    val hasCriticalDeadlock: Boolean
        get() = deadlockedCount > 0

    /** True when any train is stuck (deadlocked, blocked by standing-still holder, or map-visible held departure). */
    val hasStuckAlert: Boolean
        get() = hasCriticalDeadlock || routeWaits.any { it.isStuck } || mapVisibleHeldDepartures.isNotEmpty()

    /** True when any signal wait, deadlock, held departure or long-stranded train is present. */
    val hasAnyAlert: Boolean
        get() = routeWaits.isNotEmpty() || heldDepartures.isNotEmpty() || strandedTrainIds.isNotEmpty()

    fun alertForTrain(trainId: Long): RouteWaitAlert? =
        routeWaits.firstOrNull { it.trainId == trainId }

    fun heldDepartureForTrain(trainId: Long): HeldDepartureAlert? =
        heldDepartures.firstOrNull { it.trainId == trainId }

    fun alertsForLine(lineId: Long): SignalAlertsScopeSummary = SignalAlertsScopeSummary(
        routeWaits = routeWaits.filter { it.lineId == lineId },
        heldDepartures = heldDepartures.filter { it.lineId == lineId },
    )

    fun alertsForStation(stationId: Long): SignalAlertsScopeSummary = SignalAlertsScopeSummary(
        routeWaits = routeWaits.filter { it.involvesStation(stationId) },
        heldDepartures = heldDepartures.filter { it.involvesStation(stationId) },
    )

    companion object {
        fun parse(json: ByteArray?): SignalAlertsSnapshot? = readingSignalAlerts(json) { obj ->
            val routeWaits = obj.list("routeWaits", RouteWaitAlert::fromJson).sortedBy { it.trainId }
            val heldDepartures = obj.list("heldDepartures", HeldDepartureAlert::fromJson).sortedBy { it.trainId }
            val strandedIds = obj.list("strandedTrainIds") { value ->
                val id = MultiRegionJson.asLong(value)
                if (id < 1L) throw MultiRegionDecodingException("strandedTrainIds entries must be >= 1.")
                id
            }.sorted()

            // Guard against duplicate train IDs from corrupt payloads.
            if (routeWaits.zipWithNext().any { (a, b) -> a.trainId == b.trainId }) {
                throw MultiRegionDecodingException("duplicate trainId in routeWaits.")
            }
            if (heldDepartures.zipWithNext().any { (a, b) -> a.trainId == b.trainId }) {
                throw MultiRegionDecodingException("duplicate trainId in heldDepartures.")
            }
            if (strandedIds.zipWithNext().any { (a, b) -> a == b }) {
                throw MultiRegionDecodingException("duplicate trainId in strandedTrainIds.")
            }

            val clearedCount = obj.nonNegativeInt("clearedCount")
            val waitingCount = obj.nonNegativeInt("waitingCount")
            val deadlockedCount = obj.nonNegativeInt("deadlockedCount")
            val heldDepartureCount = obj.nonNegativeInt("heldDepartureCount")

            val actualDeadlocked = routeWaits.count { it.isDeadlocked }
            val actualWaiting = routeWaits.size - actualDeadlocked
            if (deadlockedCount != actualDeadlocked || waitingCount != actualWaiting || heldDepartureCount != heldDepartures.size) {
                throw MultiRegionDecodingException("summary counts do not match list entries.")
            }

            SignalAlertsSnapshot(
                clockSeconds = obj.long("second"),
                trafficControlEnabled = obj.bool("trafficControlEnabled"),
                clearedCount = clearedCount,
                waitingCount = waitingCount,
                deadlockedCount = deadlockedCount,
                heldDepartureCount = heldDepartureCount,
                strandedTrainIds = strandedIds,
                routeWaits = routeWaits,
                heldDepartures = heldDepartures,
            )
        }
    }
}

/**
 * What GameCore is asked for live signal waits, deadlocks and held departures,
 * on a world's handle and only on the thread that owns the world.
 */
internal interface DeadlockCore {
    fun signalAlerts(world: Long): SignalAlertsSnapshot?
}

/** Live JNI bridge backed by `rg_world_signal_alerts_json`. */
internal object DeadlockBridge : DeadlockCore {
    override fun signalAlerts(world: Long): SignalAlertsSnapshot? =
        if (world == 0L) null else SignalAlertsSnapshot.parse(GameCoreNative.signalAlertsJson(world))
}
