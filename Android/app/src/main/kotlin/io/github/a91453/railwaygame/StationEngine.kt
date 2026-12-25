package io.github.a91453.railwaygame

/*
 * Decision 2185 (Android port of Stage F1 / F3c / F3d, Phase 5F, decisions 51,
 * 54, 209, 222, 298, 506, 866, 883 and 1153): the station identity, operation
 * mode and station record of `Sources/GameCore/Railway/Station.swift`, rule
 * for rule.
 *
 * Reuses `CatalogPlanPoint` / `WorldCoordPlanPoints` (decision 2148),
 * `StationCommerceLevel` (decision 2142), `TransferDemandEngine.MAXIMUM_POINTS`
 * (decision 2151), `StationChime` and `DepartureMelody` (decision 2178), and
 * `MultiRegionJson` (decision 2119). Pure values, whole numbers only; GameCore
 * stays the sole authority for a running game. Change iOS first: the tests
 * lock the Swift source.
 */

/** Stable identifier of a station, unique within a `GameWorld` (`StationID`). */
@JvmInline
internal value class StationID(val rawValue: Long) : Comparable<StationID>, MultiRegionEncodable {
    override fun compareTo(other: StationID): Int = rawValue.compareTo(other.rawValue)

    override fun toJson(): JsonValue = MultiRegionJson.number(rawValue)

    companion object {
        fun of(rawValue: Int): StationID = StationID(rawValue.toLong())

        fun fromJson(json: JsonValue): StationID = StationID(MultiRegionJson.asLong(json))

        fun fromJson(text: String): StationID = fromJson(MultiRegionJson.parse(text))
    }
}

/**
 * A station's operation mode (`StationOperationMode`, Phase 5F).
 *
 * - [NORMAL_FLOW]: passengers enter, change and leave as usual.
 * - [FLOW_CONTROL]: no new passengers enter here, but trains still serve it
 *   and passengers still change and arrive here.
 * - [CLOSED]: no passenger boards, alights, changes or arrives here.
 */
internal enum class StationOperationMode(override val rawValue: String) : MultiRegionRawValue {
    NORMAL_FLOW("normalFlow"),
    FLOW_CONTROL("flowControl"),
    CLOSED("closed"),
    ;

    /** Whether new passengers may set out from the station (`StationOperationMode.allowsEntry`). */
    val allowsEntry: Boolean get() = this == NORMAL_FLOW

    /** Whether passengers may board, alight, change or arrive here (`StationOperationMode.allowsService`). */
    val allowsService: Boolean get() = this != CLOSED

    companion object {
        fun fromRawValue(rawValue: String): StationOperationMode? =
            entries.firstOrNull { it.rawValue == rawValue }

        fun fromJson(json: JsonValue): StationOperationMode = MultiRegionJson.asEnum(json)

        fun fromJson(text: String): StationOperationMode = fromJson(MultiRegionJson.parse(text))
    }
}

/**
 * Station expansion level wire value as stored on [Station]
 * (`StationExpansion`, decision 506: `1` concourse, `2` hall).
 */
internal enum class StationExpansionTier(val rawValue: Int) : MultiRegionEncodable {
    CONCOURSE(1),
    HALL(2),
    ;

    override fun toJson(): JsonValue = MultiRegionJson.number(rawValue.toLong())

    companion object {
        fun fromRawValue(rawValue: Int): StationExpansionTier? =
            entries.firstOrNull { it.rawValue == rawValue }

        fun fromJson(json: JsonValue): StationExpansionTier {
            val raw = MultiRegionJson.asLong(json)
            if (raw !in Int.MIN_VALUE..Int.MAX_VALUE) {
                throw MultiRegionDecodingException("StationExpansion $raw is out of range.")
            }
            return fromRawValue(raw.toInt())
                ?: throw MultiRegionDecodingException("$raw is not a StationExpansion.")
        }

        fun fromJson(text: String): StationExpansionTier = fromJson(MultiRegionJson.parse(text))
    }
}

/**
 * A station: a point of the world it stands at (`Station`, Stage F1).
 *
 * Precondition: both components of [point] are 0 or more.
 */
internal data class Station(
    val id: StationID,
    val name: String,
    val point: CatalogPlanPoint,
    val operationMode: StationOperationMode = StationOperationMode.NORMAL_FLOW,
    val isDepot: Boolean = false,
    val isSignal: Boolean = false,
    val commerce: StationCommerceLevel? = null,
    val transferPoints: Long = 0L,
    val expansion: StationExpansionTier? = null,
    val chime: StationChime? = null,
    val departureMelody: DepartureMelody? = null,
    val playerMelody: Long? = null,
) : MultiRegionEncodable {
    init {
        require(point.x >= 0L && point.y >= 0L) { "A station's point lies in the world" }
    }

    /** Where the station is seen from above: its point (`Station.location`). */
    val location: CatalogPlanPoint get() = point

    /**
     * Encodes `{"id", "name", "point"}` plus optional non-default fields in
     * exact iOS `Station.encode(to:)` canonical form.
     */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "id" to id.toJson(),
        "name" to MultiRegionJson.text(name),
        "point" to WorldCoordPlanPoints.toJson(point),
        "operationMode" to if (operationMode != StationOperationMode.NORMAL_FLOW) operationMode.toJson() else null,
        "depot" to if (isDepot) JsonValue.Bool(true) else null,
        "signal" to if (isSignal) JsonValue.Bool(true) else null,
        "commerce" to commerce?.toJson(),
        "transferPoints" to if (transferPoints > 0L) MultiRegionJson.number(transferPoints) else null,
        "expansion" to expansion?.toJson(),
        "chime" to chime?.toJson(),
        "departureMelody" to departureMelody?.toJson(),
        "playerMelody" to playerMelody?.let(MultiRegionJson::number),
    )

    companion object {
        /**
         * Decodes a station matching `Station.init(from:)` rule for rule:
         * refuses legacy grid `"position"` / `"annexes"`, negative point
         * components, explicit `"operationMode": "normalFlow"` (or `null`),
         * explicit `"depot": false` (or `null`), explicit `"signal": false`
         * (or `null`), depot with commerce / transfers / expansion,
         * out-of-range transfer points (`1..100`), and signal stations that
         * are not closed or have depot / commerce / expansion / transfers.
         */
        fun fromJson(json: JsonValue): Station {
            val container = MultiRegionJsonObject(json)
            val id = StationID.fromJson(container.value("id"))
            val name = container.text("name")
            if ("position" in container.keys || "annexes" in container.keys) {
                throw MultiRegionDecodingException(
                    "Station ${id.rawValue} stands on tiles, which is no longer supported: " +
                        "the grid was removed in Stage F3c. Only a save made by hand could hold one.",
                )
            }
            val point = WorldCoordPlanPoints.fromJson(container.value("point"))
            if (point.x < 0L || point.y < 0L) {
                throw MultiRegionDecodingException("Station ${id.rawValue} stands outside the world.")
            }
            val operationMode = container.optional("operationMode")
                ?.let(StationOperationMode::fromJson)
                ?: StationOperationMode.NORMAL_FLOW
            if ("operationMode" in container.keys && operationMode == StationOperationMode.NORMAL_FLOW) {
                throw MultiRegionDecodingException(
                    "Station ${id.rawValue} is written with \"normalFlow\", which a save leaves out.",
                )
            }
            val isDepot = container.optional("depot")?.let(::asBool) ?: false
            if ("depot" in container.keys && !isDepot) {
                throw MultiRegionDecodingException(
                    "Station ${id.rawValue} is written with \"depot\": false, which a save leaves out.",
                )
            }
            val commerce = if ("commerce" in container.keys) {
                StationCommerceLevel.fromJson(container.value("commerce"))
            } else {
                null
            }
            if (commerce != null && isDepot) {
                throw MultiRegionDecodingException("Station ${id.rawValue} is a depot, which has no shops.")
            }
            var transferPoints = 0L
            if ("transferPoints" in container.keys) {
                transferPoints = container.long("transferPoints")
                if (transferPoints !in 1L..TransferDemandEngine.MAXIMUM_POINTS || isDepot) {
                    throw MultiRegionDecodingException(
                        "Station ${id.rawValue} has $transferPoints transfer points: " +
                            "1 to ${TransferDemandEngine.MAXIMUM_POINTS}, and none at a depot.",
                    )
                }
            }
            val expansion = container.optional("expansion")?.let(StationExpansionTier::fromJson)
            if (expansion != null && isDepot) {
                throw MultiRegionDecodingException("Station ${id.rawValue} is a depot, which is never expanded.")
            }
            val chime = container.optional("chime")?.let(StationChime::fromJson)
            val departureMelody = container.optional("departureMelody")?.let(DepartureMelody::fromJson)
            val playerMelody = container.optional("playerMelody")?.let(MultiRegionJson::asLong)
            val isSignal = container.optional("signal")?.let(::asBool) ?: false
            if ("signal" in container.keys) {
                if (!isSignal) {
                    throw MultiRegionDecodingException(
                        "Station ${id.rawValue} is written with \"signal\": false, which a save leaves out.",
                    )
                }
                if (operationMode != StationOperationMode.CLOSED ||
                    isDepot ||
                    commerce != null ||
                    expansion != null ||
                    transferPoints != 0L
                ) {
                    throw MultiRegionDecodingException(
                        "Station ${id.rawValue} is a signal station, which is closed to passengers " +
                            "and is no depot, with no shops, expansion or transfers.",
                    )
                }
            }
            return Station(
                id = id,
                name = name,
                point = point,
                operationMode = operationMode,
                isDepot = isDepot,
                isSignal = isSignal,
                commerce = commerce,
                transferPoints = transferPoints,
                expansion = expansion,
                chime = chime,
                departureMelody = departureMelody,
                playerMelody = playerMelody,
            )
        }

        fun fromJson(text: String): Station = fromJson(MultiRegionJson.parse(text))

        private fun asBool(value: JsonValue): Boolean =
            (value as? JsonValue.Bool ?: throw MultiRegionDecodingException("A boolean was expected.")).value
    }
}

/** Companion entry point for station JSON and pure helper operations (`Station.swift`). */
internal object StationEngine {
    fun encode(station: Station): String = MultiRegionJson.encode(station)

    fun decode(json: JsonValue): Station = Station.fromJson(json)

    fun decode(text: String): Station = Station.fromJson(text)
}
