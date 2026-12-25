package io.github.a91453.railwaygame

import java.text.Normalizer

/*
 * Decision 2124: iOS decision 1479's portal engine
 * (`Sources/GameCore/World/MultiRegionPortalHandoverEngine.swift`), line for
 * line. The value types it reads are in `MultiRegionLedgerEngine.kt`.
 *
 * Trains handed between two regions' maps through a portal, both ways: a
 * handover is checked against its portal before anything takes it; each
 * crossing is taken once, however often it is handed in; and a train bound
 * for a region the player has not opened, or over a through route the
 * company has not bought, turns back beyond the border in figures, the
 * company is paid for the passengers it carried over, and the train comes
 * back through the same portal.
 */

/**
 * The trains waiting to enter each region through its portals, and the
 * crossings already taken. The Swift engine is a value: [copy] is what
 * assigning it to another name does there. The lists it answers never change
 * afterwards.
 */
internal class MultiRegionPortalHandoverEngine private constructor(
    queued: List<PortalHandover>,
    seen: List<CrossingKey>,
    forgottenBeforeSeconds: Long,
) {
    /** An engine with no train waiting and no crossing taken. */
    constructor() : this(emptyList(), emptyList(), 0)

    // Values

    /**
     * What makes a crossing the same crossing: its portal, its train and when it crosses. Ordered by time, then
     * portal, then train; two are equal when neither is before the other, as Swift compares text
     * ([compareAsSwift]).
     */
    class CrossingKey(val portalID: String, val trainNumber: String, val crossingTimeSeconds: Long) : Comparable<CrossingKey> {
        /** The key of [handover]. */
        constructor(handover: PortalHandover) : this(handover.portalID, handover.trainNumber, handover.crossingTimeSeconds)

        override fun compareTo(other: CrossingKey): Int {
            if (crossingTimeSeconds != other.crossingTimeSeconds) return crossingTimeSeconds.compareTo(other.crossingTimeSeconds)
            val byPortal = compareAsSwift(portalID, other.portalID)
            return if (byPortal != 0) byPortal else compareAsSwift(trainNumber, other.trainNumber)
        }

        override fun equals(other: Any?): Boolean = other is CrossingKey && compareTo(other) == 0

        override fun hashCode(): Int {
            val names = Normalizer.normalize(portalID, Normalizer.Form.NFC).hashCode() * 31 +
                Normalizer.normalize(trainNumber, Normalizer.Form.NFC).hashCode()
            return names * 31 + crossingTimeSeconds.hashCode()
        }

        override fun toString(): String = "CrossingKey($portalID, $trainNumber, $crossingTimeSeconds)"

        fun toJson(): Map<String, Any?> =
            mapOf("portalID" to portalID, "trainNumber" to trainNumber, "crossingTimeSeconds" to crossingTimeSeconds)

        companion object {
            fun fromJson(value: Any?): CrossingKey {
                val fields = MultiRegionLedgerJson.Fields(value)
                return CrossingKey(fields.string("portalID"), fields.string("trainNumber"), fields.long("crossingTimeSeconds"))
            }
        }
    }

    /** Why a train may not go on into the next region. */
    enum class LockReason(val rawValue: String) {
        /** The player has not opened the region. */
        REGION_NOT_OPEN("regionNotOpen"),

        /** The company has not bought the through route over the portal. */
        THROUGH_ROUTE_NOT_BOUGHT("throughRouteNotBought"),
    }

    /** What the player has opened: the regions, and the portals ([LedgerBorderPortalSpec.id]) trains may run through. */
    data class Access(val openRegions: Set<RegionID>, val throughPortalIDs: Set<String>) {
        /** Why [handover] may not go on into its region, `null` when it may. */
        fun lockReason(handover: PortalHandover): LockReason? = when {
            handover.toRegion !in openRegions -> LockReason.REGION_NOT_OPEN
            handover.portalID in throughPortalIDs -> null
            else -> LockReason.THROUGH_ROUTE_NOT_BOUGHT
        }

        companion object {
            /** The regions a game can be played on today and no through route. */
            val GAME_DEFAULT = Access(RegionID.entries.filter { it.isOpenForGameplay }.toSet(), emptySet())
        }
    }

    /**
     * How trains cross one portal: which way is down, which services run through it, how long a train may be,
     * and what a train turned back beyond it earns and how long it is away.
     */
    @ConsistentCopyVisibility
    data class PortalRule private constructor(
        /** The portal ([LedgerBorderPortalSpec.id]). */
        val portalID: String,
        /** The region a down train (away from its line's origin) runs into; an up train runs into the other. */
        val downInto: RegionID,
        /** The services that run through it, at least one, none twice. */
        val serviceTiers: List<String>,
        /** The longest train through it, in cars, `1` or more. */
        val maximumCarCount: Int,
        /** What the company is paid for each passenger a train carries over the border when it turns back beyond it. */
        val externalRevenuePerPassenger: Money,
        /** How long a train turned back beyond the border is away, in seconds, `1` or more. */
        val turnbackSeconds: Long,
    ) {
        companion object {
            /**
             * The rule, or `null` for an empty name, no service, a service unnamed or twice, no cars, a payment
             * below zero or no time away.
             */
            fun of(
                portalID: String, downInto: RegionID, serviceTiers: List<String>, maximumCarCount: Int,
                externalRevenuePerPassenger: Money = STANDARD_EXTERNAL_REVENUE_PER_PASSENGER,
                turnbackSeconds: Long = STANDARD_TURNBACK_SECONDS,
            ): PortalRule? {
                if (portalID.isEmpty() || serviceTiers.isEmpty() || serviceTiers.any { it.isEmpty() } ||
                    !LedgerBorderPortalSpec.isUnique(serviceTiers) || maximumCarCount < 1 || externalRevenuePerPassenger < Money.ZERO ||
                    turnbackSeconds < 1
                ) {
                    return null
                }
                return PortalRule(portalID, downInto, serviceTiers.toList(), maximumCarCount, externalRevenuePerPassenger, turnbackSeconds)
            }
        }
    }

    /** Why a handover is not taken. */
    sealed interface Rejection {
        /** Its portal is not in the catalog. */
        data object UnknownPortal : Rejection

        /** Its portal does not join its two regions. */
        data object PortalDoesNotJoinRegions : Rejection

        /** One region on both sides. */
        data object SameRegionBothSides : Rejection

        /** Its service does not run through its portal. */
        data object ServiceNotThroughPortal : Rejection

        /** More cars than the portal's trains have. */
        data class FormationTooLong(val maximumCarCount: Int) : Rejection

        /** A down train into the region up trains run into, or the other way round. */
        data object AgainstPortalDirection : Rejection

        /** Driven faster than the portal's handover speed. */
        data class OverPortalSpeed(val limitKmh: Long) : Rejection

        /** It crosses beyond [MAXIMUM_CROSSING_SECOND]. */
        data object TimeOutOfRange : Rejection

        /**
         * It crossed before the time the engine has forgotten up to ([forgottenBeforeSeconds]): whether it was
         * taken is no longer known, so it is not taken again.
         */
        data object Stale : Rejection
    }

    /** A train that turned back beyond the border, in figures. */
    data class VirtualTurnback(
        /** The crossing that was turned. */
        val key: CrossingKey,
        /** The region it could not go on into, and why. */
        val lockedRegion: RegionID,
        val reason: LockReason,
        /** The passengers it carried over the border. */
        val passengers: Long,
        /** The train coming back through the same portal, already waiting to enter the region it left. */
        val returning: PortalHandover,
        /** The camera token the player was following it by, `null` when not: the camera stays on this side. */
        val releasedFollowToken: String?,
    )

    /** What became of a handover. */
    sealed interface Outcome {
        /** It waits to enter its region. */
        data class Forwarded(val handover: PortalHandover) : Outcome

        /** Its region is locked: it turned back beyond the border and the company was paid [externalRevenue]. */
        data class TurnedBack(val externalRevenue: Money, val turnback: VirtualTurnback) : Outcome

        /** The crossing was taken before; nothing changed. */
        data class Duplicate(val key: CrossingKey) : Outcome

        /** It was out of shape; nothing changed. */
        data class Rejected(val rejection: Rejection) : Outcome
    }

    // State

    /** The trains waiting to enter a region, in the order they cross ([CrossingKey]'s, then by the region they enter). */
    var queued: List<PortalHandover> = queued
        private set

    /** The crossings taken, in [CrossingKey]'s order, each once, none before [forgottenBeforeSeconds]. */
    var seen: List<CrossingKey> = seen
        private set

    /** The time the engine has forgotten crossings up to ([forget]), `0` when it has forgotten none. */
    var forgottenBeforeSeconds: Long = forgottenBeforeSeconds
        private set

    /** This engine as it is now, which later changes to either leave alone. */
    fun copy(): MultiRegionPortalHandoverEngine = MultiRegionPortalHandoverEngine(queued, seen, forgottenBeforeSeconds)

    override fun equals(other: Any?): Boolean = other is MultiRegionPortalHandoverEngine &&
        queued == other.queued && seen == other.seen && forgottenBeforeSeconds == other.forgottenBeforeSeconds

    override fun hashCode(): Int = (queued.hashCode() * 31 + seen.hashCode()) * 31 + forgottenBeforeSeconds.hashCode()

    override fun toString(): String = MultiRegionLedgerJson.write(toJson())

    // Handing a train in

    /**
     * Takes [handover], once.
     *
     * Out of shape ([validate]), or from before what the engine remembers: [Outcome.Rejected], nothing changed.
     * A crossing taken before: [Outcome.Duplicate], nothing changed. Into a region [access] has open over a
     * through route it has bought: it waits to enter that region, [Outcome.Forwarded]. Otherwise it turns back
     * beyond the border, [Outcome.TurnedBack]: the company is paid the portal's rate for each passenger aboard
     * (the most a `Long` holds when that does not fit), and the train waits to come back into the region it
     * left, the portal's time away later, the other way round, under its return number, with as many passengers
     * as it took out and no camera or cab on it.
     */
    fun submit(
        handover: PortalHandover, access: Access, portals: List<LedgerBorderPortalSpec> = LedgerBorderPortalCatalog.ALL,
        rules: List<PortalRule> = STANDARD_RULES,
    ): Outcome {
        validate(handover, portals, rules)?.let { return Outcome.Rejected(it) }
        if (handover.crossingTimeSeconds < forgottenBeforeSeconds) return Outcome.Rejected(Rejection.Stale)
        val key = CrossingKey(handover)
        if (hasSeen(key)) return Outcome.Duplicate(key)
        val reason = access.lockReason(handover)
        if (reason == null) {
            remember(key)
            enqueue(handover)
            return Outcome.Forwarded(handover)
        }
        val rule = rule(handover.portalID, rules)
        val passengers = handover.aboardPassengers.total
        val returning = try {
            Math.addExact(handover.crossingTimeSeconds, rule?.turnbackSeconds ?: STANDARD_TURNBACK_SECONDS)
        } catch (_: ArithmeticException) {
            null
        }?.let { returnsAt ->
            PortalHandover.of(
                portalID = handover.portalID, fromRegion = handover.toRegion, toRegion = handover.fromRegion,
                direction = when (handover.direction) {
                    PortalHandover.Direction.DOWN -> PortalHandover.Direction.UP
                    PortalHandover.Direction.UP -> PortalHandover.Direction.DOWN
                },
                trainNumber = returnTrainNumber(handover.trainNumber), serviceTier = handover.serviceTier,
                rollingStockID = handover.rollingStockID, carCount = handover.carCount, crossingTimeSeconds = returnsAt, delaySeconds = 0,
                aboardPassengers = PortalHandover.AboardPassengers.of(passengers, emptyList()) ?: PortalHandover.AboardPassengers.EMPTY,
            )
        } ?: return Outcome.Rejected(Rejection.TimeOutOfRange)
        val rate = (rule?.externalRevenuePerPassenger ?: STANDARD_EXTERNAL_REVENUE_PER_PASSENGER).amount
        val revenue = try {
            Math.multiplyExact(passengers, rate)
        } catch (_: ArithmeticException) {
            Long.MAX_VALUE
        }
        remember(key)
        val returnKey = CrossingKey(returning)
        if (!hasSeen(returnKey)) {
            remember(returnKey)
            enqueue(returning)
        }
        return Outcome.TurnedBack(
            externalRevenue = Money(revenue),
            turnback = VirtualTurnback(key, handover.toRegion, reason, passengers, returning, handover.cameraFollowToken),
        )
    }

    // Taking trains into a region

    /**
     * The trains waiting to enter [region] (through the portal named [portalID] only, when given), in the order
     * they cross.
     */
    fun pending(region: RegionID, portalID: String? = null): List<PortalHandover> =
        queued.filter { it.toRegion == region && (portalID == null || it.portalID == portalID) }

    /**
     * Takes out of the queue, and answers, the trains that enter [region] at [upTo] or before (through the
     * portal named [portalID] only, when given), in the order they cross.
     */
    fun dequeue(region: RegionID, upTo: Long, portalID: String? = null): List<PortalHandover> {
        val (due, waiting) = queued.partition {
            it.toRegion == region && (portalID == null || it.portalID == portalID) && it.crossingTimeSeconds <= upTo
        }
        queued = waiting
        return due
    }

    /**
     * Forgets the crossings before [second], so the list of them does not grow for ever; a handover from before
     * then is refused as [Rejection.Stale] from now on, never taken twice. Trains still waiting stay waiting. A
     * [second] at or before [forgottenBeforeSeconds] changes nothing.
     */
    fun forget(second: Long) {
        if (second <= forgottenBeforeSeconds) return
        forgottenBeforeSeconds = second
        seen = seen.filter { it.crossingTimeSeconds >= second }
    }

    private fun hasSeen(key: CrossingKey): Boolean = seen.binarySearch(key) >= 0

    private fun remember(key: CrossingKey) {
        val index = seen.binarySearch(key)
        if (index >= 0) return
        seen = seen.toMutableList().apply { add(-index - 1, key) }
    }

    private fun enqueue(handover: PortalHandover) {
        val index = queued.indexOfFirst { precedes(handover, it) }
        queued = queued.toMutableList().apply { add(if (index < 0) size else index, handover) }
    }

    fun toJson(): Map<String, Any?> = mapOf(
        "queued" to queued.map { it.toJson() }, "seen" to seen.map { it.toJson() }, "forgottenBeforeSeconds" to forgottenBeforeSeconds,
    )

    companion object {
        // The standard portals

        /**
         * What the company is paid for a passenger carried over a border it may not run beyond: NT$100, far
         * below a fare, so that turning back never pays better than opening the region.
         */
        val STANDARD_EXTERNAL_REVENUE_PER_PASSENGER = Money(10_000)

        /** How long a train turned back beyond a border is away: half an hour. */
        const val STANDARD_TURNBACK_SECONDS: Long = 1_800

        /** The longest train through a portal that has no rule of its own, in cars: the Tokaido and Sanyo Shinkansen's sixteen. */
        const val STANDARD_MAXIMUM_CAR_COUNT = 16

        /** The latest a train may cross, small enough that its return fits. */
        const val MAXIMUM_CROSSING_SECOND: Long = Long.MAX_VALUE / 4

        /**
         * The rules of the five portals of Japan ([LedgerBorderPortalCatalog.JAPAN]), in their order.
         *
         * Down is away from a line's origin: from Tokyo on the Tokaido and Hokuriku Shinkansen, from Shin-Osaka
         * on the Sanyo. Nozomi, Hikari and Kodama run the Tokaido and the Sanyo; Mizuho and Sakura come up from
         * Kyushu as far as Shin-Osaka, so not through the Tokaido's portals; Kagayaki, Hakutaka and Tsurugi run
         * the Hokuriku north of Tsuruga, twelve cars at most.
         */
        val STANDARD_RULES: List<PortalRule> = listOf(
            standardRule("portal-kanmon", RegionID.FUKUOKA, listOf("nozomi", "hikari", "kodama", "mizuho", "sakura"), 16),
            standardRule("portal-sanyo-kansai", RegionID.JP_SANYO, listOf("nozomi", "hikari", "kodama", "mizuho", "sakura"), 16),
            standardRule("portal-tokaido-central", RegionID.JP_KANSAI, listOf("nozomi", "hikari", "kodama"), 16),
            standardRule("portal-tokaido-east", RegionID.JP_NAGOYA, listOf("nozomi", "hikari", "kodama"), 16),
            standardRule("portal-hokuriku-south", RegionID.JP_KANSAI, listOf("kagayaki", "hakutaka", "tsurugi"), 12),
        )

        /** The rule of the portal named [portalID] among [rules], `null` when none is. */
        fun rule(portalID: String, rules: List<PortalRule> = STANDARD_RULES): PortalRule? = rules.firstOrNull { it.portalID == portalID }

        private fun standardRule(portalID: String, downInto: RegionID, tiers: List<String>, cars: Int): PortalRule =
            checkNotNull(PortalRule.of(portalID, downInto, tiers, cars)) {
                "MultiRegionPortalHandoverEngine: the rule of $portalID is out of shape"
            }

        // Checking a handover

        /**
         * Why [handover] is out of shape for its portal, `null` when it is not: its portal is in [portals] and
         * joins its two regions; its service runs through the portal, the right way, no longer than the
         * portal's trains (a portal with no rule among [rules] takes any service either way, up to
         * [STANDARD_MAXIMUM_CAR_COUNT] cars); and, when the player drives it, no faster than the portal's
         * handover speed.
         */
        fun validate(
            handover: PortalHandover, portals: List<LedgerBorderPortalSpec> = LedgerBorderPortalCatalog.ALL, rules: List<PortalRule> = STANDARD_RULES,
        ): Rejection? {
            if (handover.fromRegion == handover.toRegion) return Rejection.SameRegionBothSides
            val portal = LedgerBorderPortalCatalog.portal(handover.portalID, portals) ?: return Rejection.UnknownPortal
            if (!handover.crosses(portal)) return Rejection.PortalDoesNotJoinRegions
            if (handover.crossingTimeSeconds > MAXIMUM_CROSSING_SECOND) return Rejection.TimeOutOfRange
            val rule = rule(handover.portalID, rules)
            if (rule != null) {
                if (handover.serviceTier !in rule.serviceTiers) return Rejection.ServiceNotThroughPortal
                if ((handover.direction == PortalHandover.Direction.DOWN) != (handover.toRegion == rule.downInto)) {
                    return Rejection.AgainstPortalDirection
                }
            }
            val maximumCarCount = rule?.maximumCarCount ?: STANDARD_MAXIMUM_CAR_COUNT
            if (handover.carCount > maximumCarCount) return Rejection.FormationTooLong(maximumCarCount)
            if (handover.speedKmh != null && handover.speedKmh > portal.handoverSpeedLimitKmh) {
                return Rejection.OverPortalSpeed(portal.handoverSpeedLimitKmh)
            }
            return null
        }

        /**
         * [handover] slowed to [portal]'s handover speed when the player drives it faster, as the line's speed
         * control would; itself otherwise.
         */
        fun limited(handover: PortalHandover, portal: LedgerBorderPortalSpec): PortalHandover {
            if (handover.speedKmh == null || handover.speedKmh <= portal.handoverSpeedLimitKmh) return handover
            return PortalHandover.of(
                portalID = handover.portalID, fromRegion = handover.fromRegion, toRegion = handover.toRegion, direction = handover.direction,
                trainNumber = handover.trainNumber, serviceTier = handover.serviceTier, rollingStockID = handover.rollingStockID,
                carCount = handover.carCount, crossingTimeSeconds = handover.crossingTimeSeconds, delaySeconds = handover.delaySeconds,
                aboardPassengers = handover.aboardPassengers, cameraFollowToken = handover.cameraFollowToken,
                manualDriveThrottle = handover.manualDriveThrottle, brakeStep = handover.brakeStep, speedKmh = portal.handoverSpeedLimitKmh,
            ) ?: handover
        }

        /**
         * The handover of the train of [arrived] at the next portal on its way: out of the region it came into,
         * through [portal], at [crossingTimeSeconds]. The same train, service, cars and way, and the player's
         * camera and cab still on it. Its passengers are those it came in with unless [aboardPassengers] says
         * otherwise (their hubs are the next region's, so none are named), and it is as late as it was unless
         * [delaySeconds] says.
         *
         * `null` when [portal] does not touch the region it came into, is the portal it came in by, or the time
         * is before it came in.
         */
        fun onward(
            arrived: PortalHandover, portal: LedgerBorderPortalSpec, crossingTimeSeconds: Long, delaySeconds: Long? = null,
            aboardPassengers: PortalHandover.AboardPassengers? = null,
        ): PortalHandover? {
            if (portal.id == arrived.portalID) return null
            val next = portal.regionAcross(arrived.toRegion) ?: return null
            if (crossingTimeSeconds < arrived.crossingTimeSeconds) return null
            return PortalHandover.of(
                portalID = portal.id, fromRegion = arrived.toRegion, toRegion = next, direction = arrived.direction,
                trainNumber = arrived.trainNumber, serviceTier = arrived.serviceTier, rollingStockID = arrived.rollingStockID,
                carCount = arrived.carCount, crossingTimeSeconds = crossingTimeSeconds, delaySeconds = delaySeconds ?: arrived.delaySeconds,
                aboardPassengers = aboardPassengers
                    ?: PortalHandover.AboardPassengers.of(arrived.aboardPassengers.total, emptyList())
                    ?: PortalHandover.AboardPassengers.EMPTY,
                cameraFollowToken = arrived.cameraFollowToken, manualDriveThrottle = arrived.manualDriveThrottle,
                brakeStep = arrived.brakeStep, speedKmh = arrived.speedKmh,
            )
        }

        /**
         * The number a train comes back under: the next one up for an odd number and the one below for an even,
         * as a down train and the up train it turns into are numbered (`Nozomi 1` comes back as `Nozomi 2`,
         * `Sakura 550` as `Sakura 549`); a name that does not end in a number of up to nine digits gets ` R`
         * after it.
         */
        fun returnTrainNumber(trainNumber: String): String {
            val digits = trainNumber.takeLastWhile { it in '0'..'9' }
            if (digits.length !in 1..9) return "$trainNumber R"
            val number = digits.toInt()
            val paired = if (number % 2 == 1) number + 1 else maxOf(1, number - 1)
            return trainNumber.dropLast(digits.length) + paired
        }

        /** The queue's order: by crossing, then by the region entered. */
        fun precedes(first: PortalHandover, second: PortalHandover): Boolean {
            val byCrossing = CrossingKey(first).compareTo(CrossingKey(second))
            return if (byCrossing != 0) byCrossing < 0 else first.toRegion.rawValue < second.toRegion.rawValue
        }

        /**
         * Reads an engine; all of it may be left out (nothing waiting, nothing taken, nothing forgotten).
         * Refuses one whose trains or crossings are out of order or twice, or that remembers a crossing from
         * before the time it has forgotten up to.
         */
        fun fromJson(value: Any?): MultiRegionPortalHandoverEngine {
            val fields = MultiRegionLedgerJson.Fields(value)
            val queued = fields.listOrEmpty("queued", PortalHandover::fromJson)
            val seen = fields.listOrEmpty("seen", CrossingKey::fromJson)
            val forgotten = fields.longOrNull("forgottenBeforeSeconds") ?: 0
            require(
                forgotten >= 0 && seen.zipWithNext().all { (first, second) -> first < second } &&
                    seen.all { it.crossingTimeSeconds >= forgotten } &&
                    queued.zipWithNext().all { (first, second) -> precedes(first, second) },
            ) { "A handover engine's trains and crossings are in order, each once, none from before what it has forgotten." }
            return MultiRegionPortalHandoverEngine(queued, seen, forgotten)
        }
    }
}
