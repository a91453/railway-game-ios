package io.github.a91453.railwaygame

// Decision 2441: building, upgrading and demolishing a station's shops, after
// iOS's `buildNextStationCommerce(at:)` and `demolishStationCommerce(at:)`
// (decision 222). GameCore decides and charges; this asks it and turns its
// answer into what the player is told. Pure Kotlin, JVM-testable.

/** What GameCore says of a station's shops (`rg_world_station_commerce_offer`). */
data class StationCommerceOffer(
    /** 0 with none. */
    val level: Int,
    /** 0 at the top. */
    val nextLevel: Int,
    /** What this game's own rules charge. */
    val priceCents: Long,
    val isAffordable: Boolean,
) {
    companion object {
        fun from(raw: LongArray?): StationCommerceOffer? {
            if (raw == null || raw.size < GameCoreNative.STATION_COMMERCE_OFFER_STRIDE) return null
            return StationCommerceOffer(raw[0].toInt(), raw[1].toInt(), raw[2], raw[3] != 0L)
        }
    }
}

/** One tap on the card, with the level it showed and the world it showed it of ([StationDetail.worldEpoch], decision 2515). */
data class StationCommerceRequest(
    val stationId: Long,
    val stationName: String,
    /** 0 with no shops. */
    val shownLevel: Int,
    val action: Action,
    val worldEpoch: Long,
) {
    enum class Action { BUILD_NEXT, DEMOLISH }
}

data class StationCommerceOutcome(
    val kind: FeedbackKind,
    val tone: FeedbackTone,
    /** The level built; 0 for none. */
    val level: Int = 0,
    val priceCents: Long = 0L,
) {
    val isDone: Boolean get() = tone == FeedbackTone.SUCCESS
}

/** The GameCore thread's side of the card: every call is made on that thread, with the world it has open. */
class StationCommerceDesk(
    // Lambdas, not references: a reference would load the library as the desk is made, on whatever thread that is.
    private val read: (world: Long, stationId: Long) -> LongArray? = { world, id -> GameCoreNative.stationCommerceOffer(world, id) },
    private val build: (world: Long, stationId: Long) -> LongArray? = { world, id -> GameCoreNative.buildStationCommerce(world, id) },
    private val upgrade: (world: Long, stationId: Long) -> LongArray? = { world, id -> GameCoreNative.upgradeStationCommerce(world, id) },
    private val demolish: (world: Long, stationId: Long) -> Int = { world, id -> GameCoreNative.demolishStationCommerce(world, id) },
) {
    fun offer(world: Long, stationId: Long): StationCommerceOffer? = StationCommerceOffer.from(read(world, stationId))

    /**
     * What became of [request]; `null` when the station's shops are no longer at the level the card
     * showed: a second tap before the card is drawn again must not buy the level after. `null` too
     * when it was made of another world than the open one ([worldEpoch], decision 2515).
     */
    fun apply(world: Long, worldEpoch: Long, request: StationCommerceRequest): StationCommerceOutcome? {
        if (request.worldEpoch != worldEpoch) return null
        val now = offer(world, request.stationId) ?: return refusal(GameCoreNative.STATUS_INVALID_TARGET)
        if (now.level != request.shownLevel) return null
        if (request.action == StationCommerceRequest.Action.DEMOLISH) {
            val status = demolish(world, request.stationId)
            if (status != GameCoreNative.STATUS_OK) return refusal(status)
            return StationCommerceOutcome(FeedbackKind.COMMERCE_DEMOLISHED, FeedbackTone.SUCCESS)
        }
        val answer = if (now.level == 0) build(world, request.stationId) else upgrade(world, request.stationId)
        val status = answer?.getOrNull(0)?.toInt() ?: GameCoreNative.STATUS_FAILED
        if (status != GameCoreNative.STATUS_OK) return refusal(status)
        return StationCommerceOutcome(FeedbackKind.COMMERCE_BUILT, FeedbackTone.SUCCESS, now.nextLevel, answer?.getOrNull(1) ?: now.priceCents)
    }

    private fun refusal(status: Int): StationCommerceOutcome = when (status) {
        GameCoreNative.STATUS_INSUFFICIENT_FUNDS -> StationCommerceOutcome(FeedbackKind.COMMERCE_INSUFFICIENT_FUNDS, FeedbackTone.ERROR)
        GameCoreNative.STATUS_COMMERCE_MAXED_OUT -> StationCommerceOutcome(FeedbackKind.COMMERCE_MAXED_OUT, FeedbackTone.WARNING)
        GameCoreNative.STATUS_NO_COMMERCE -> StationCommerceOutcome(FeedbackKind.COMMERCE_NONE, FeedbackTone.WARNING)
        else -> StationCommerceOutcome(FeedbackKind.COMMERCE_FAILED, FeedbackTone.ERROR)
    }
}
