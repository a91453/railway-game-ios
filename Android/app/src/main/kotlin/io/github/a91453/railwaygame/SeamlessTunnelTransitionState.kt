package io.github.a91453.railwaygame

import java.text.Normalizer

/*
 * Decision 2174 (iOS decision 1479): the steps by which the map round a train
 * the player is riding or driving changes from one region's to the next while
 * the train is in a long tunnel, whose walls hide it. A 1:1 port of GameCore's
 * `World/SeamlessTunnelTransitionState.swift`.
 *
 * Two regions' scenery never fits in memory together on a phone, so the order
 * is fixed: the old region's is let go, that is confirmed, and only then is the
 * new region's loaded. The state refuses any other order. A slow device is not
 * hurried: the train goes on through the tunnel at the speed it came in at for
 * as long as loading takes, the extra seconds are counted, and the player's
 * camera and cab stay on the train throughout.
 *
 * A pure value: a step gives a new state and never changes the old one. Its
 * caller tells it what happened and when (a count of seconds that never goes
 * back; nothing here reads a clock). [PortalHandover] and
 * [LedgerBorderPortalSpec] are decision 2124's. Nothing in the app reads this
 * yet and no save holds it. Change iOS first: the tests read the Swift source.
 */

/** Whether Swift would call the two texts equal: canonically, whichever way an accent or a voiced kana is written. */
private fun sameText(first: String?, second: String?): Boolean =
    if (first == null || second == null) first == second else compareAsSwift(first, second) == 0

/** The same for texts [sameText] calls equal. */
private fun textHash(text: String?): Int = text?.let { Normalizer.normalize(it, Normalizer.Form.NFC).hashCode() } ?: 0

/** What a step gives: the state after it, or why it was refused, the state staying as it was. */
internal sealed interface SeamlessTunnelStep {
    data class Taken(val state: SeamlessTunnelTransitionState) : SeamlessTunnelStep

    data class Refused(val refusal: SeamlessTunnelTransitionState.Refusal) : SeamlessTunnelStep
}

/** Where the change of map round a followed train has got to. */
@ConsistentCopyVisibility
internal data class SeamlessTunnelTransitionState private constructor(
    val phase: Phase,
    /** The crossing the change is for; `null` only while [Phase.IDLE]. */
    val crossing: Crossing?,
    val budget: Budget,
    /** Whether the old region's scenery has been confirmed gone. The next region's is never loading or in while this is `false`. */
    val oldRegionReleased: Boolean,
    /** Whether the next region's scenery has been confirmed in. */
    val targetRegionLoaded: Boolean,
    /** When the step it is at began, in the caller's seconds, `0` or later. */
    val phaseEnteredAtSeconds: Long,
    /** The last time it was told, never going back. */
    val lastObservedSeconds: Long,
    /** The extra seconds in the tunnel of the steps already left. */
    val settledExtensionSeconds: Long,
    /** Why and at which step the change was given up; set only while [Phase.ABORTED]. */
    val abortReason: AbortReason?,
    val abortedFrom: Phase?,
) : MultiRegionEncodable {
    /** No change under way. */
    constructor(budget: Budget = Budget.STANDARD) : this(Phase.IDLE, null, budget, false, false, 0L, 0L, 0L, null, null)

    // region Values

    /** A step of the change. */
    enum class Phase(override val rawValue: String) : MultiRegionRawValue {
        /** No change under way. */
        IDLE("idle"),

        /** The train nears the tunnel; the next region's figures (not its scenery) are being read. */
        PRELOADING("preloading"),

        /** In the tunnel; the old region's scenery is being let go. */
        INSIDE_TUNNEL_RELEASING_OLD("insideTunnelReleasingOld"),

        /** In the tunnel, the old region's scenery gone; the next region's is being loaded. */
        INSIDE_TUNNEL_LOADING_TARGET("insideTunnelLoadingTarget"),

        /** The next region's scenery is in; the train runs out of the tunnel into it. */
        EXITING_TUNNEL("exitingTunnel"),

        /** The train is out, on the next region's map. */
        COMPLETED("completed"),

        /** The change was given up. */
        ABORTED("aborted"),
    }

    /** Why a change was given up. */
    enum class AbortReason(override val rawValue: String) : MultiRegionRawValue {
        /** The player let the train go. */
        PLAYER_STOPPED_FOLLOWING("playerStoppedFollowing"),

        /** The next region could not be entered after all. */
        TARGET_REGION_UNAVAILABLE("targetRegionUnavailable"),

        /** The next region's scenery could not be loaded. */
        LOAD_FAILED("loadFailed"),

        /** The device ran short of memory. */
        MEMORY_PRESSURE("memoryPressure"),
    }

    /** Why the state refused a step. Nothing changes when it does. */
    sealed interface Refusal {
        /** The step does not follow the step the change is at. */
        data class IllegalTransition(val from: Phase) : Refusal

        /** The old region's scenery has not been confirmed gone: the next region's may not be loaded beside it. */
        data object OldRegionStillResident : Refusal

        /** The next region's scenery has not been confirmed in. */
        data object TargetRegionNotLoaded : Refusal

        /** The handover does not cross the portal named. */
        data object HandoverDoesNotCrossPortal : Refusal

        /** The player is neither riding nor driving the train, so no map needs changing round it. */
        data object NotFollowed : Refusal

        /** The train is driven faster than the portal's handover speed. */
        data class OverPortalSpeed(val limitKmh: Long) : Refusal

        /** The camera or the cab on the far side is not as it was handed over. */
        data object FollowStateChanged : Refusal

        /** A time before second 0, or before the last one told. */
        data object TimeWentBackwards : Refusal
    }

    /**
     * How the player is on the train: the camera's token, which way the train
     * runs, and, when the player drives it, its speed and its power and brake
     * notches. Carried through the tunnel unchanged.
     */
    @ConsistentCopyVisibility
    data class FollowState private constructor(
        /** Set while the player's camera follows the train. */
        val cameraFollowToken: String?,
        val direction: PortalHandover.Direction,
        /** Its speed while the player drives it, in km/h: `0..`[MULTI_REGION_MAXIMUM_SPEED_KMH]. The speed it holds through the tunnel. */
        val speedKmh: Long?,
        /** Its power notch while the player drives it, `0` or more. */
        val manualDriveThrottle: Long?,
        /** Its brake step while the player drives it, `0` or more; never with power on. */
        val brakeStep: Long?,
    ) : MultiRegionEncodable {
        /** Whether the player is riding or driving the train at all. */
        val isFollowed: Boolean
            get() = cameraFollowToken != null || manualDriveThrottle != null || brakeStep != null || speedKmh != null

        override fun equals(other: Any?): Boolean = other is FollowState && sameText(cameraFollowToken, other.cameraFollowToken) &&
            direction == other.direction && speedKmh == other.speedKmh && manualDriveThrottle == other.manualDriveThrottle &&
            brakeStep == other.brakeStep

        override fun hashCode(): Int = listOf(textHash(cameraFollowToken), direction, speedKmh, manualDriveThrottle, brakeStep).hashCode()

        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "cameraFollowToken" to cameraFollowToken?.let(MultiRegionJson::text),
            "direction" to MultiRegionJson.text(direction.rawValue),
            "speedKmh" to speedKmh?.let(MultiRegionJson::number),
            "manualDriveThrottle" to manualDriveThrottle?.let(MultiRegionJson::number),
            "brakeStep" to brakeStep?.let(MultiRegionJson::number),
        )

        companion object {
            /**
             * The state, or `null` when out of shape as a handover's would be: an
             * empty token, a notch or a speed below zero, power and brake together,
             * or a speed over the game's.
             */
            fun of(
                cameraFollowToken: String?,
                direction: PortalHandover.Direction,
                speedKmh: Long? = null,
                manualDriveThrottle: Long? = null,
                brakeStep: Long? = null,
            ): FollowState? {
                val power = manualDriveThrottle ?: 0L
                val brake = brakeStep ?: 0L
                if (cameraFollowToken?.isEmpty() == true || power < 0L || brake < 0L || (power > 0L && brake > 0L) ||
                    (speedKmh != null && speedKmh !in 0L..MULTI_REGION_MAXIMUM_SPEED_KMH)
                ) {
                    return null
                }
                return FollowState(cameraFollowToken, direction, speedKmh, manualDriveThrottle, brakeStep)
            }

            /** How the player is on the train of [handover]. */
            fun of(handover: PortalHandover): FollowState = FollowState(
                handover.cameraFollowToken, handover.direction, handover.speedKmh, handover.manualDriveThrottle?.toLong(),
                handover.brakeStep?.toLong(),
            )

            /** Reads how the player is on the train, refusing what a handover would refuse. */
            fun fromJson(json: JsonValue): FollowState {
                val members = MultiRegionJsonObject(json)
                fun number(key: String): Long? = members.optional(key)?.let(MultiRegionJson::asLong)
                val way = members.text("direction")
                return of(
                    cameraFollowToken = members.optional("cameraFollowToken")?.let(MultiRegionJson::asText),
                    direction = PortalHandover.Direction.entries.firstOrNull { it.rawValue == way }
                        ?: throw MultiRegionDecodingException("No direction is named \"$way\"."),
                    speedKmh = number("speedKmh"),
                    manualDriveThrottle = number("manualDriveThrottle"),
                    brakeStep = number("brakeStep"),
                ) ?: throw MultiRegionDecodingException(
                    "A followed train's camera token is not empty and its cab is within the game's limits, never power and brake together.",
                )
            }
        }
    }

    /** The crossing a change is for. */
    @ConsistentCopyVisibility
    data class Crossing private constructor(
        /** The portal ([LedgerBorderPortalSpec.id]). */
        val portalID: String,
        /** The region whose scenery is let go, and the one whose is loaded. */
        val fromRegion: RegionID,
        val toRegion: RegionID,
        val trainNumber: String,
        val follow: FollowState,
    ) : MultiRegionEncodable {
        override fun equals(other: Any?): Boolean = other is Crossing && sameText(portalID, other.portalID) &&
            fromRegion == other.fromRegion && toRegion == other.toRegion && sameText(trainNumber, other.trainNumber) &&
            follow == other.follow

        override fun hashCode(): Int = listOf(textHash(portalID), fromRegion, toRegion, textHash(trainNumber), follow).hashCode()

        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "portalID" to MultiRegionJson.text(portalID),
            "fromRegion" to fromRegion.toJson(),
            "toRegion" to toRegion.toJson(),
            "trainNumber" to MultiRegionJson.text(trainNumber),
            "follow" to follow.toJson(),
        )

        companion object {
            /** The crossing, or `null` for an empty name or one region on both sides. */
            fun of(portalID: String, fromRegion: RegionID, toRegion: RegionID, trainNumber: String, follow: FollowState): Crossing? =
                if (portalID.isEmpty() || fromRegion == toRegion || trainNumber.isEmpty()) {
                    null
                } else {
                    Crossing(portalID, fromRegion, toRegion, trainNumber, follow)
                }

            fun fromJson(json: JsonValue): Crossing {
                val members = MultiRegionJsonObject(json)
                return of(
                    portalID = members.text("portalID"),
                    fromRegion = members.enum("fromRegion"),
                    toRegion = members.enum("toRegion"),
                    trainNumber = members.text("trainNumber"),
                    follow = FollowState.fromJson(members.value("follow")),
                ) ?: throw MultiRegionDecodingException("A crossing names its portal, its train and two regions.")
            }
        }
    }

    /** How long the two steps in the tunnel are expected to take, and how much longer than that is worth telling the player about. */
    @ConsistentCopyVisibility
    data class Budget private constructor(
        /** Seconds letting the old region's scenery go is expected to take, `0` or more. */
        val releaseSeconds: Long,
        /** Seconds loading the next region's scenery is expected to take, `0` or more. */
        val loadSeconds: Long,
        /** Extra seconds in the tunnel beyond which [isPastHardLimit] is set, `0` or more. */
        val hardLimitSeconds: Long,
    ) : MultiRegionEncodable {
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "releaseSeconds" to MultiRegionJson.number(releaseSeconds),
            "loadSeconds" to MultiRegionJson.number(loadSeconds),
            "hardLimitSeconds" to MultiRegionJson.number(hardLimitSeconds),
        )

        companion object {
            /** Two seconds to let go, eight to load, and a minute over before the player is told. */
            val STANDARD = Budget(2L, 8L, 60L)

            /** The budget, or `null` when a time is below zero. */
            fun of(releaseSeconds: Long, loadSeconds: Long, hardLimitSeconds: Long): Budget? =
                if (releaseSeconds < 0L || loadSeconds < 0L || hardLimitSeconds < 0L) {
                    null
                } else {
                    Budget(releaseSeconds, loadSeconds, hardLimitSeconds)
                }

            fun fromJson(json: JsonValue): Budget {
                val members = MultiRegionJsonObject(json)
                return of(members.long("releaseSeconds"), members.long("loadSeconds"), members.long("hardLimitSeconds"))
                    ?: throw MultiRegionDecodingException("A budget's times are 0 or more.")
            }
        }
    }

    // endregion

    // region Questions

    /** Whether the change has ended, done or given up. */
    val isTerminal: Boolean get() = phase == Phase.COMPLETED || phase == Phase.ABORTED

    /** Whether the next region's scenery may be loaded now: only once the old region's is confirmed gone. */
    val mayLoadTargetRegion: Boolean get() = phase == Phase.INSIDE_TUNNEL_LOADING_TARGET && oldRegionReleased

    /**
     * The regions whose scenery is in memory or coming in: never more than one.
     * Empty while idle (the state does not know which map the player is on
     * then) and in the moment between the old region's going and the next one's
     * coming.
     */
    val residentRegions: List<RegionID>
        get() {
            val crossing = crossing ?: return emptyList()
            return when (phase) {
                Phase.IDLE -> emptyList()
                Phase.PRELOADING -> listOf(crossing.fromRegion)
                Phase.INSIDE_TUNNEL_RELEASING_OLD -> if (oldRegionReleased) emptyList() else listOf(crossing.fromRegion)
                Phase.INSIDE_TUNNEL_LOADING_TARGET, Phase.EXITING_TUNNEL, Phase.COMPLETED -> listOf(crossing.toRegion)
                Phase.ABORTED -> when {
                    !oldRegionReleased -> listOf(crossing.fromRegion)
                    targetRegionLoaded || abortedFrom == Phase.INSIDE_TUNNEL_LOADING_TARGET -> listOf(crossing.toRegion)
                    else -> emptyList()
                }
            }
        }

    /** The speed the train holds through the tunnel, in km/h: the speed it was handed over at, `null` when the player only rides. */
    val cruiseSpeedKmh: Long? get() = crossing?.follow?.speedKmh

    /**
     * The seconds the train has run on through the tunnel beyond what letting
     * go and loading were expected to take, as of the last time told: `0` on a
     * device that keeps up.
     */
    val extendedCruiseSeconds: Long get() = extended(overrun(lastObservedSeconds))

    /** Whether the tunnel has had to be made longer at all. */
    val isCruiseExtended: Boolean get() = extendedCruiseSeconds > 0L

    /**
     * Whether the extra seconds have passed the budget's limit. The state does
     * nothing about it by itself: the train cruises on and the player stays on
     * it; whoever drives the state may tell the player, or give the change up
     * ([abort]).
     */
    val isPastHardLimit: Boolean get() = extendedCruiseSeconds > budget.hardLimitSeconds

    // endregion

    // region Steps

    /**
     * Starts a change for the followed train of [handover] through [portal]:
     * [Phase.IDLE] to [Phase.PRELOADING]. Refused unless the handover crosses
     * the portal, the player is riding or driving the train, and it is driven no
     * faster than the portal's handover speed. As every other step, it is
     * refused with a [second] before the last one told, while idle too.
     */
    fun begin(handover: PortalHandover, portal: LedgerBorderPortalSpec, second: Long): SeamlessTunnelStep {
        if (phase != Phase.IDLE) return refused(Refusal.IllegalTransition(phase))
        // The last time told is 0 or later, and may have been told while idle (decision 2183).
        if (second < lastObservedSeconds) return refused(Refusal.TimeWentBackwards)
        if (!handover.crosses(portal)) return refused(Refusal.HandoverDoesNotCrossPortal)
        if (!handover.isFollowed) return refused(Refusal.NotFollowed)
        val speed = handover.speedKmh
        if (speed != null && speed > portal.handoverSpeedLimitKmh) return refused(Refusal.OverPortalSpeed(portal.handoverSpeedLimitKmh))
        val crossing = Crossing.of(
            handover.portalID, handover.fromRegion, handover.toRegion, handover.trainNumber, FollowState.of(handover),
        ) ?: return refused(Refusal.HandoverDoesNotCrossPortal)
        return SeamlessTunnelStep.Taken(
            SeamlessTunnelTransitionState(Phase.PRELOADING, crossing, budget, false, false, second, second, 0L, null, null),
        )
    }

    /** The train is in the tunnel and the old region's scenery starts to go: to [Phase.INSIDE_TUNNEL_RELEASING_OLD]. */
    fun enterTunnel(second: Long): SeamlessTunnelStep =
        refusal(Phase.PRELOADING, second)?.let(::refused) ?: taken(entering(Phase.INSIDE_TUNNEL_RELEASING_OLD, second))

    /** The old region's scenery is gone, all of it. Only while [Phase.INSIDE_TUNNEL_RELEASING_OLD]. */
    fun confirmOldRegionReleased(second: Long): SeamlessTunnelStep =
        refusal(Phase.INSIDE_TUNNEL_RELEASING_OLD, second)?.let(::refused)
            ?: taken(copy(oldRegionReleased = true, lastObservedSeconds = second))

    /**
     * The next region's scenery starts to load: to
     * [Phase.INSIDE_TUNNEL_LOADING_TARGET]. Refused with
     * [Refusal.OldRegionStillResident] until [confirmOldRegionReleased] has been
     * told: the two regions' scenery is never in memory together.
     */
    fun beginLoadingTarget(second: Long): SeamlessTunnelStep {
        refusal(Phase.INSIDE_TUNNEL_RELEASING_OLD, second)?.let { return refused(it) }
        if (!oldRegionReleased) return refused(Refusal.OldRegionStillResident)
        return taken(entering(Phase.INSIDE_TUNNEL_LOADING_TARGET, second))
    }

    /** The next region's scenery is in, all of it. Only while [Phase.INSIDE_TUNNEL_LOADING_TARGET]. */
    fun confirmTargetRegionLoaded(second: Long): SeamlessTunnelStep {
        refusal(Phase.INSIDE_TUNNEL_LOADING_TARGET, second)?.let { return refused(it) }
        if (!oldRegionReleased) return refused(Refusal.OldRegionStillResident)
        return taken(copy(targetRegionLoaded = true, lastObservedSeconds = second))
    }

    /**
     * The train runs out of the tunnel: to [Phase.EXITING_TUNNEL]. Refused with
     * [Refusal.TargetRegionNotLoaded] until [confirmTargetRegionLoaded] has been
     * told.
     */
    fun beginExit(second: Long): SeamlessTunnelStep {
        refusal(Phase.INSIDE_TUNNEL_LOADING_TARGET, second)?.let { return refused(it) }
        if (!targetRegionLoaded) return refused(Refusal.TargetRegionNotLoaded)
        return taken(entering(Phase.EXITING_TUNNEL, second))
    }

    /**
     * The train is out on the next region's map with the player on it as
     * [arriving]: to [Phase.COMPLETED]. Refused with [Refusal.FollowStateChanged]
     * unless [arriving] is exactly what was handed over: the same camera token,
     * way, speed and notches.
     */
    fun complete(arriving: FollowState, second: Long): SeamlessTunnelStep {
        refusal(Phase.EXITING_TUNNEL, second)?.let { return refused(it) }
        if (!oldRegionReleased) return refused(Refusal.OldRegionStillResident)
        if (!targetRegionLoaded) return refused(Refusal.TargetRegionNotLoaded)
        if (arriving != crossing?.follow) return refused(Refusal.FollowStateChanged)
        return taken(entering(Phase.COMPLETED, second))
    }

    /**
     * Tells the state the time and nothing else, so the extra seconds in the
     * tunnel are counted while a slow device loads. It never changes the step
     * and never takes the player off the train.
     */
    fun observe(second: Long): SeamlessTunnelStep =
        if (second < lastObservedSeconds) refused(Refusal.TimeWentBackwards) else taken(copy(lastObservedSeconds = second))

    /**
     * Gives the change up, from any step between [Phase.PRELOADING] and
     * [Phase.EXITING_TUNNEL]: to [Phase.ABORTED]. [residentRegions] then says
     * which region's scenery, if any, is still there to go back to.
     */
    fun abort(reason: AbortReason, second: Long): SeamlessTunnelStep {
        if (phase == Phase.IDLE || isTerminal) return refused(Refusal.IllegalTransition(phase))
        if (second < lastObservedSeconds) return refused(Refusal.TimeWentBackwards)
        return taken(entering(Phase.ABORTED, second).copy(abortReason = reason, abortedFrom = phase))
    }

    /** Back to [Phase.IDLE] after a change has ended, keeping the budget. */
    fun reset(): SeamlessTunnelStep =
        if (isTerminal) taken(SeamlessTunnelTransitionState(budget)) else refused(Refusal.IllegalTransition(phase))

    // endregion

    /** Why a step that follows [expected] may not be taken at [second], or `null`. */
    private fun refusal(expected: Phase, second: Long): Refusal? = when {
        phase != expected -> Refusal.IllegalTransition(phase)
        second < lastObservedSeconds -> Refusal.TimeWentBackwards
        else -> null
    }

    private fun entering(next: Phase, second: Long): SeamlessTunnelTransitionState = copy(
        settledExtensionSeconds = extended(overrun(second)),
        phase = next,
        phaseEnteredAtSeconds = second,
        lastObservedSeconds = second,
    )

    /** The extra seconds of the steps already left and [seconds] more, held at the most a `Long` holds (decision 2183). */
    private fun extended(seconds: Long): Long =
        if (settledExtensionSeconds > Long.MAX_VALUE - seconds) Long.MAX_VALUE else settledExtensionSeconds + seconds

    private fun taken(state: SeamlessTunnelTransitionState): SeamlessTunnelStep = SeamlessTunnelStep.Taken(state)

    private fun refused(refusal: Refusal): SeamlessTunnelStep = SeamlessTunnelStep.Refused(refusal)

    /**
     * The seconds the step it is at has run over what it was expected to take by
     * [second]; nothing outside the tunnel's two steps. Times are 0 or later and
     * the budget 0 or more, so neither difference can pass the ends of a `Long`.
     */
    private fun overrun(second: Long): Long {
        val expected = when (phase) {
            Phase.INSIDE_TUNNEL_RELEASING_OLD -> budget.releaseSeconds
            Phase.INSIDE_TUNNEL_LOADING_TARGET -> budget.loadSeconds
            Phase.IDLE, Phase.PRELOADING, Phase.EXITING_TUNNEL, Phase.COMPLETED, Phase.ABORTED -> return 0L
        }
        return maxOf(0L, second - phaseEnteredAtSeconds - expected)
    }

    /** Whether the parts agree with the step: what a state read must pass, and what every step above keeps. */
    private val isConsistent: Boolean
        get() {
            if (phaseEnteredAtSeconds < 0L || lastObservedSeconds < phaseEnteredAtSeconds || settledExtensionSeconds < 0L ||
                (targetRegionLoaded && !oldRegionReleased) ||
                (phase == Phase.ABORTED) != (abortReason != null) || (phase == Phase.ABORTED) != (abortedFrom != null) ||
                (phase == Phase.IDLE) != (crossing == null)
            ) {
                return false
            }
            return when (phase) {
                Phase.IDLE, Phase.PRELOADING -> !oldRegionReleased && !targetRegionLoaded && settledExtensionSeconds == 0L
                Phase.INSIDE_TUNNEL_RELEASING_OLD -> !targetRegionLoaded
                Phase.INSIDE_TUNNEL_LOADING_TARGET -> oldRegionReleased
                Phase.EXITING_TUNNEL, Phase.COMPLETED -> oldRegionReleased && targetRegionLoaded
                Phase.ABORTED -> when (abortedFrom) {
                    Phase.PRELOADING -> !oldRegionReleased
                    Phase.INSIDE_TUNNEL_RELEASING_OLD -> !targetRegionLoaded
                    Phase.INSIDE_TUNNEL_LOADING_TARGET -> oldRegionReleased
                    Phase.EXITING_TUNNEL -> oldRegionReleased && targetRegionLoaded
                    Phase.IDLE, Phase.COMPLETED, Phase.ABORTED, null -> false
                }
            }
        }

    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "phase" to phase.toJson(),
        "crossing" to crossing?.toJson(),
        "budget" to budget.toJson(),
        "oldRegionReleased" to JsonValue.Bool(oldRegionReleased),
        "targetRegionLoaded" to JsonValue.Bool(targetRegionLoaded),
        "phaseEnteredAtSeconds" to MultiRegionJson.number(phaseEnteredAtSeconds),
        "lastObservedSeconds" to MultiRegionJson.number(lastObservedSeconds),
        "settledExtensionSeconds" to MultiRegionJson.number(settledExtensionSeconds),
        "abortReason" to abortReason?.toJson(),
        "abortedFrom" to abortedFrom?.toJson(),
    )

    companion object {
        /**
         * Reads a state; all but its step may be left out. Refused when its parts
         * do not agree with its step: above all one with the next region's scenery
         * loading or in while the old region's is not confirmed gone.
         */
        fun fromJson(json: JsonValue): SeamlessTunnelTransitionState {
            val members = MultiRegionJsonObject(json)
            fun flag(key: String): Boolean = members.optional(key) != null && members.bool(key)
            fun seconds(key: String): Long = members.optional(key)?.let(MultiRegionJson::asLong) ?: 0L
            val state = SeamlessTunnelTransitionState(
                phase = members.enum("phase"),
                crossing = members.optional("crossing")?.let(Crossing::fromJson),
                budget = members.optional("budget")?.let(Budget::fromJson) ?: Budget.STANDARD,
                oldRegionReleased = flag("oldRegionReleased"),
                targetRegionLoaded = flag("targetRegionLoaded"),
                phaseEnteredAtSeconds = seconds("phaseEnteredAtSeconds"),
                lastObservedSeconds = seconds("lastObservedSeconds"),
                settledExtensionSeconds = seconds("settledExtensionSeconds"),
                abortReason = members.optional("abortReason")?.let { MultiRegionJson.asEnum<AbortReason>(it) },
                abortedFrom = members.optional("abortedFrom")?.let { MultiRegionJson.asEnum<Phase>(it) },
            )
            if (!state.isConsistent) {
                throw MultiRegionDecodingException(
                    "A tunnel change's parts agree with its step: the next region's scenery is never there before the old region's is gone.",
                )
            }
            return state
        }
    }
}
