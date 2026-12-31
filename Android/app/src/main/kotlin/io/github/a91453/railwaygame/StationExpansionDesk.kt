package io.github.a91453.railwaygame

// Decision 2515: expanding a station so more can wait there, after iOS's
// `expandStation(at:)` (decision 506). GameCore decides and charges; this asks
// it and turns its answer into what the player is told. Pure Kotlin,
// JVM-testable.

/** What GameCore says of a station's room to wait (`rg_world_station_expansion_offer`). */
data class StationExpansionOffer(
    /** 0 with no expansion yet. */
    val level: Int,
    /** How many may wait there now. */
    val capacity: Long,
    /** 0 at the largest. */
    val nextLevel: Int,
    val nextCapacity: Long,
    /** What this game's own rules charge. */
    val priceCents: Long,
    val isAffordable: Boolean,
    /** What expanding would answer now, a `GameCoreNative.STATUS_*`. */
    val status: Int,
    /** The people through the station yesterday, and those the next expansion needs. */
    val people: Long,
    val neededPeople: Long,
    /** On how many of the last [fullDaysWindow] days it turned people away, and on how many it must have. */
    val fullDays: Long,
    val neededFullDays: Long,
    val fullDaysWindow: Long,
) {
    companion object {
        fun from(raw: LongArray?): StationExpansionOffer? {
            if (raw == null || raw.size < GameCoreNative.STATION_EXPANSION_OFFER_STRIDE) return null
            return StationExpansionOffer(
                level = raw[0].toInt(), capacity = raw[1], nextLevel = raw[2].toInt(), nextCapacity = raw[3],
                priceCents = raw[4], isAffordable = raw[5] != 0L, status = raw[6].toInt(), people = raw[7],
                neededPeople = raw[8], fullDays = raw[9], neededFullDays = raw[10], fullDaysWindow = raw[11],
            )
        }
    }
}

/** One tap on the card, with the level it showed and the world it showed it of ([StationDetail.worldEpoch]). */
data class StationExpansionRequest(
    val stationId: Long,
    val stationName: String,
    /** 0 with no expansion yet. */
    val shownLevel: Int,
    val worldEpoch: Long,
)

data class StationExpansionOutcome(
    val kind: FeedbackKind,
    val tone: FeedbackTone,
    /** How many can wait now, once expanded; the people a day it needs, when it is too quiet. */
    val number: Long = 0L,
    val priceCents: Long = 0L,
) {
    val isDone: Boolean get() = tone == FeedbackTone.SUCCESS
}

/** The GameCore thread's side of the card: every call is made on that thread, with the world it has open. */
class StationExpansionDesk(
    // Lambdas, not references: a reference would load the library as the desk is made, on whatever thread that is.
    private val read: (world: Long, stationId: Long) -> LongArray? = { world, id -> GameCoreNative.stationExpansionOffer(world, id) },
    private val expand: (world: Long, stationId: Long) -> LongArray? = { world, id -> GameCoreNative.expandStation(world, id) },
) {
    fun offer(world: Long, stationId: Long): StationExpansionOffer? = StationExpansionOffer.from(read(world, stationId))

    /**
     * What became of [request]; `null` when it was made of another world than the open one
     * ([worldEpoch]), whose station of that number is not the one shown, or when the station is no
     * longer at the level shown: a second tap before the card is drawn again must not buy the next.
     */
    fun apply(world: Long, worldEpoch: Long, request: StationExpansionRequest): StationExpansionOutcome? {
        if (request.worldEpoch != worldEpoch) return null
        val now = offer(world, request.stationId) ?: return refusal(GameCoreNative.STATUS_INVALID_TARGET, null)
        if (now.level != request.shownLevel) return null
        val answer = expand(world, request.stationId)
        val status = answer?.getOrNull(0)?.toInt() ?: GameCoreNative.STATUS_FAILED
        if (status != GameCoreNative.STATUS_OK) return refusal(status, now)
        return StationExpansionOutcome(FeedbackKind.EXPANSION_BUILT, FeedbackTone.SUCCESS, now.nextCapacity, answer?.getOrNull(2) ?: now.priceCents)
    }

    private fun refusal(status: Int, now: StationExpansionOffer?): StationExpansionOutcome = when (status) {
        GameCoreNative.STATUS_INSUFFICIENT_FUNDS -> StationExpansionOutcome(FeedbackKind.EXPANSION_INSUFFICIENT_FUNDS, FeedbackTone.ERROR)
        GameCoreNative.STATUS_EXPANSION_MAXED_OUT -> StationExpansionOutcome(FeedbackKind.EXPANSION_MAXED_OUT, FeedbackTone.WARNING)
        GameCoreNative.STATUS_STATION_TOO_QUIET ->
            StationExpansionOutcome(FeedbackKind.EXPANSION_TOO_QUIET, FeedbackTone.WARNING, now?.neededPeople ?: 0L)
        GameCoreNative.STATUS_STATION_NOT_FULL -> StationExpansionOutcome(FeedbackKind.EXPANSION_NOT_FULL, FeedbackTone.WARNING)
        else -> StationExpansionOutcome(FeedbackKind.EXPANSION_FAILED, FeedbackTone.ERROR)
    }
}
