package io.github.a91453.railwaygame

/**
 * Decision 1732, a port of iOS `AirRotationAdvisory` (decision 1407): a
 * read-only reckoner for one aircraft flying several legs in a row. It
 * answers three questions about a proposed rotation without changing how
 * GameCore flies an air route (decision 758), its saves or its golden
 * scenarios:
 *
 * 1. How long each aircraft size needs on the ground between two legs
 *    ([TurnaroundProfile]): the shortest physical turnaround and the
 *    scheduled one, whose difference is the slack a late arrival can use up.
 * 2. How a late arrival carries to the legs after it ([evaluateRotation]):
 *    the next departure is late by `max(0, arrivalDelay − slack)`, slack
 *    being the scheduled turn less the shortest one (AhmadBeygi, Cohn and
 *    Lapp 2008, §3.2.2). Whole minutes, no floating point.
 * 3. Whether each take-off and landing, once late, still falls inside its
 *    airport's hours ([AirportOperatingWindow]): the airport catalogue's
 *    first and last hours, narrowed to the minute where the catalogue's own
 *    notes give a curfew to the minute (Kaohsiung's to 06:30), with Hong
 *    Kong's night noise hours as a note.
 *
 * GameCore's `AirRoute.turnaroundMinutes` (45) is the narrow-body's
 * scheduled turn here; `AirRoute.groundMinutes` (30) is taxiing, climbing
 * out and coming in, part of each flight, and never slack. The aircraft
 * sizes are [ApronAircraftSize] (GameCore's `AircraftSize`).
 */
object AirRotationAdvisory {
    /** GameCore `AirRoute.turnaroundMinutes`. */
    const val GAME_CORE_TURNAROUND_MINUTES: Long = 45

    /** GameCore `AirRoute.groundMinutes`. */
    const val GAME_CORE_GROUND_MINUTES: Long = 30

    /** The minutes of a day. */
    const val MINUTES_PER_DAY: Long = 1_440

    /**
     * The margin a rotation's last landing should leave before its airport
     * closes, so a late day ends on the ground rather than in a
     * cancellation: twice the 7–16 minutes real turns overrun their
     * schedule, rounded (this project's estimate).
     */
    const val CURFEW_MARGIN_MINUTES: Long = 30

    /** How much is done on the ground between two legs. */
    enum class ServiceLevel(val raw: String) {
        /** A quick turn: no cleaning or catering, little fuel, both doors. */
        QUICK("quick"),

        /** A full turn: everyone off and on, fuel, catering, cleaning, water and toilets. */
        FULL("full"),
    }

    /** The minutes an aircraft size needs between landing and leaving again (decision 1407's table). */
    data class TurnaroundProfile(
        val size: ApronAircraftSize,
        /** The shortest quick turn: below it the aircraft cannot leave. */
        val minimumMinutes: Long,
        /** The shortest full-service turn. */
        val minimumFullServiceMinutes: Long,
        /** The turn a timetable gives it, buffer included. */
        val scheduledMinutes: Long,
    ) {
        /** The shortest turn of [service]. */
        fun minimumMinutes(service: ServiceLevel): Long = when (service) {
            ServiceLevel.QUICK -> minimumMinutes
            ServiceLevel.FULL -> minimumFullServiceMinutes
        }

        /** The minutes of a scheduled turn a late arrival can use up. */
        fun slackMinutes(service: ServiceLevel = ServiceLevel.QUICK): Long =
            maxOf(0, scheduledMinutes - minimumMinutes(service))

        companion object {
            /**
             * The profile of [size]. Narrow-body 25/38/45: Ryanair's 25 and
             * the older A320's 25 quick and 38 full, EUROCONTROL's median
             * scheduled turn of a medium aircraft (45). Wide-body 34/62/90:
             * the A350-900's minimum and full servicing, EUROCONTROL's median
             * scheduled turn of a heavy one (90). Regional 20/20/30: the
             * E190's some 20 minutes and ten of buffer. Commuter 15/15/20:
             * this project's estimate, a nineteen-seater being a fifth of a
             * regional jet's load.
             */
            fun of(size: ApronAircraftSize): TurnaroundProfile = when (size) {
                ApronAircraftSize.COMMUTER -> TurnaroundProfile(size, 15, 15, 20)
                ApronAircraftSize.REGIONAL -> TurnaroundProfile(size, 20, 20, 30)
                ApronAircraftSize.NARROW_BODY -> TurnaroundProfile(size, 25, 38, 45)
                ApronAircraftSize.WIDE_BODY -> TurnaroundProfile(size, 34, 62, 90)
            }
        }
    }

    /**
     * The delay a late arrival carries to the next departure of the same
     * aircraft: what the scheduled turn's slack over the shortest one does
     * not absorb. A scheduled turn shorter than the shortest adds its
     * shortfall, since the aircraft cannot leave sooner.
     */
    fun propagatedDelay(arrivalDelayMinutes: Long, scheduledTurnMinutes: Long, minimumTurnMinutes: Long): Long =
        maxOf(0, maxOf(0, arrivalDelayMinutes) - (scheduledTurnMinutes - minimumTurnMinutes))

    /** When an airport's flights may land and leave: minutes after local midnight, both ends allowed. */
    data class AirportOperatingWindow(
        /** The catalogue's key, `tpe1`, `khh`. */
        val key: String,
        /** The catalogue's hours, unchanged. */
        val catalogFirstHour: Int,
        val catalogLastHour: Int,
        /** The first and last minutes flights may land or leave in. */
        val openMinute: Long,
        val closeMinute: Long,
        /**
         * Night hours an airport with no curfew still flies quieter in
         * (fewer runways, noise routes); `null` when it has none.
         */
        val quietHours: QuietHours?,
    ) {
        /** Minutes after midnight, running over midnight when the start is later than the end. */
        data class QuietHours(val start: Long, val end: Long)

        /** Whether it is open all day. */
        val isAllDay: Boolean get() = openMinute == 0L && closeMinute == MINUTES_PER_DAY

        /** Whether a flight at minute [minute] of the rotation (any day) keeps its hours. */
        fun allows(minute: Long): Boolean {
            val clock = clock(minute)
            return clock in openMinute..closeMinute || minutesPastClose(minute) == 0L
        }

        /** The minutes since it last closed, on the clock: 0 at the close. */
        fun minutesPastClose(minute: Long): Long = clock(clock(minute) - closeMinute)

        /** The minutes until it next opens, on the clock: 0 at the opening. */
        fun minutesBeforeOpen(minute: Long): Long = clock(openMinute - clock(minute))

        /** Whether minute [minute] falls in its quiet night hours. */
        fun isQuiet(minute: Long): Boolean {
            val quiet = quietHours ?: return false
            val clock = clock(minute)
            return if (quiet.start <= quiet.end) {
                clock >= quiet.start && clock < quiet.end
            } else {
                clock >= quiet.start || clock < quiet.end
            }
        }

        companion object {
            /**
             * iOS `AirportCatalog.places` then `overseasPlaces`: each key with
             * its first and last hour (the last not included), in order.
             */
            internal val CATALOG_HOURS: List<Triple<String, Int, Int>> = listOf(
                Triple("tpe1", 0, 24), Triple("tpe2", 0, 24), Triple("tsa", 6, 23), Triple("rmq", 7, 23),
                Triple("khh", 6, 24), Triple("mzg", 7, 21), Triple("hun", 8, 21), Triple("ttt", 7, 21),
                Triple("tnn", 7, 19), Triple("cyi", 12, 17), Triple("cmj", 8, 17), Triple("kyd", 8, 17),
                Triple("gni", 8, 17),
                Triple("hkg", 0, 24), Triple("fuk", 7, 22), Triple("kmj", 7, 22), Triple("hsg", 7, 22),
                Triple("kkj", 0, 24), Triple("axj", 8, 20), Triple("ngs", 7, 22), Triple("iki", 8, 19),
                Triple("koj", 7, 22), Triple("ubj", 7, 22), Triple("iwk", 7, 23), Triple("oit", 7, 23),
                Triple("kmi", 7, 22), Triple("kix", 0, 24), Triple("itm", 7, 21), Triple("ukb", 7, 23),
            )

            /**
             * The hours to the minute where the catalogue's notes give them
             * and its whole hours round them outward: Kaohsiung's curfew to
             * 06:30; Kumamoto's, Yamaguchi Ube's and Miyazaki's 07:30 to
             * 21:30; Iwakuni Kintaikyo's and Oita's 07:30 to 22:30; Iki's
             * 08:30 to 19:00.
             */
            internal val REFINED_MINUTES: Map<String, Pair<Long, Long>> = linkedMapOf(
                "khh" to (390L to 1_440L),
                "kmj" to (450L to 1_290L), "ubj" to (450L to 1_290L), "kmi" to (450L to 1_290L),
                "iwk" to (450L to 1_350L), "oit" to (450L to 1_350L),
                "iki" to (510L to 1_140L),
            )

            /**
             * Hong Kong flies all night with no curfew, but 23:00 to 07:00 on
             * its night routes and runway directions (the Civil Aviation
             * Department's and the Airport Authority's noise pages).
             */
            internal val QUIET_MINUTES: Map<String, QuietHours> = mapOf(
                "hkg" to QuietHours(start = 1_380, end = 420),
            )

            /** Every place of the catalogue, in its order. */
            val all: List<AirportOperatingWindow> = CATALOG_HOURS.map { (key, first, last) ->
                val minutes = REFINED_MINUTES[key]
                AirportOperatingWindow(
                    key = key, catalogFirstHour = first, catalogLastHour = last,
                    openMinute = minutes?.first ?: (first.toLong() * 60),
                    closeMinute = minutes?.second ?: (last.toLong() * 60),
                    quietHours = QUIET_MINUTES[key],
                )
            }

            /**
             * The hours of the catalogue's place [key] (and `tpe`, Taoyuan as
             * a destination, for its first terminal); `null` for a key the
             * catalogue does not hold.
             */
            fun of(key: String): AirportOperatingWindow? {
                val wanted = if (key == "tpe") "tpe1" else key
                return all.firstOrNull { it.key == wanted }
            }
        }
    }

    /**
     * One leg of a rotation. Each time is the local clock of the airport it
     * happens at, in minutes from midnight of the rotation's first day, so a
     * later day's minutes run past 1,440.
     */
    data class RotationLeg(
        /** The catalogue's keys of the airports it leaves and lands at. */
        val origin: String,
        val destination: String,
        val departureMinute: Long,
        val arrivalMinute: Long,
        /** Delay the leg makes itself, in the air or on its own ground. */
        val addedDelayMinutes: Long = 0,
    )

    /** When a flight happens. */
    enum class Phase(val raw: String) { DEPARTURE("departure"), ARRIVAL("arrival") }

    /** What a rotation's check found. `leg` is the leg's index. */
    sealed interface RotationIssue {
        val leg: Int

        /** Whether the rotation cannot be flown as planned. */
        val blocksRotation: Boolean

        /** The leg's times run backwards or before the rotation's day. */
        data class InvalidTimes(override val leg: Int) : RotationIssue {
            override val blocksRotation: Boolean get() = true
        }

        /** The catalogue holds no such airport. */
        data class UnknownAirport(override val leg: Int, val key: String) : RotationIssue {
            override val blocksRotation: Boolean get() = true
        }

        /** The leg does not leave from where the one before landed. */
        data class DisconnectedAirport(override val leg: Int, val arrivedAt: String, val departsFrom: String) :
            RotationIssue {
            override val blocksRotation: Boolean get() = true
        }

        /** The scheduled turn before the leg is shorter than the shortest. */
        data class InfeasibleTurnaround(override val leg: Int, val scheduledMinutes: Long, val minimumMinutes: Long) :
            RotationIssue {
            override val blocksRotation: Boolean get() = true
        }

        /** The scheduled turn before the leg is just the shortest: any late arrival carries whole. */
        data class NoBuffer(override val leg: Int) : RotationIssue {
            override val blocksRotation: Boolean get() = false
        }

        /** A take-off or landing, once late, falls outside its airport's hours. */
        data class CurfewBreach(
            override val leg: Int,
            val airport: String,
            val phase: Phase,
            val minuteOfDay: Long,
            val minutesPastClose: Long,
            val minutesBeforeOpen: Long,
        ) : RotationIssue {
            override val blocksRotation: Boolean get() = true
        }

        /** A take-off or landing falls in its airport's quiet night hours. */
        data class QuietHours(override val leg: Int, val airport: String, val phase: Phase, val minuteOfDay: Long) :
            RotationIssue {
            override val blocksRotation: Boolean get() = false
        }

        /** The last landing keeps its airport's hours by less than [CURFEW_MARGIN_MINUTES]. */
        data class ThinCurfewMargin(override val leg: Int, val airport: String, val minutesBeforeClose: Long) :
            RotationIssue {
            override val blocksRotation: Boolean get() = false
        }
    }

    /** One leg once the delays before it are carried. */
    data class LegOutcome(
        val leg: RotationLeg,
        /** The scheduled turn before it and the shortest; 0 for the first. */
        val scheduledTurnMinutes: Long,
        val minimumTurnMinutes: Long,
        /** The minutes of the turn's slack the arrival's delay used up. */
        val absorbedMinutes: Long,
        val departureDelayMinutes: Long,
        val arrivalDelayMinutes: Long,
    ) {
        val actualDepartureMinute: Long get() = leg.departureMinute + departureDelayMinutes
        val actualArrivalMinute: Long get() = leg.arrivalMinute + arrivalDelayMinutes
    }

    /** A rotation's legs and what was found. */
    data class RotationResult(
        val size: ApronAircraftSize,
        val service: ServiceLevel,
        val legs: List<LegOutcome>,
        val issues: List<RotationIssue>,
    ) {
        /** Whether nothing stops it flying as planned. */
        val isFeasible: Boolean get() = issues.none { it.blocksRotation }

        /** The last landing's delay. */
        val finalArrivalDelayMinutes: Long get() = legs.lastOrNull()?.arrivalDelayMinutes ?: 0

        /** The minutes of delay the turns absorbed. */
        val totalAbsorbedMinutes: Long get() = legs.sumOf { it.absorbedMinutes }
    }

    /** [legs] flown by one aircraft of [size] in order, the first leaving [initialDelayMinutes] late. */
    fun evaluateRotation(
        legs: List<RotationLeg>,
        size: ApronAircraftSize,
        service: ServiceLevel = ServiceLevel.QUICK,
        initialDelayMinutes: Long = 0,
    ): RotationResult {
        val minimum = TurnaroundProfile.of(size).minimumMinutes(service)
        val outcomes = ArrayList<LegOutcome>(legs.size)
        val issues = ArrayList<RotationIssue>()
        for ((index, leg) in legs.withIndex()) {
            if (leg.departureMinute < 0 || leg.arrivalMinute < leg.departureMinute) {
                issues.add(RotationIssue.InvalidTimes(index))
            }
            for (key in listOf(leg.origin, leg.destination)) {
                if (AirportOperatingWindow.of(key) == null) issues.add(RotationIssue.UnknownAirport(index, key))
            }
            var turn = 0L
            var turnMinimum = 0L
            var absorbed = 0L
            val departureDelay: Long
            val previous = outcomes.lastOrNull()
            if (previous != null) {
                if (previous.leg.destination != leg.origin) {
                    issues.add(RotationIssue.DisconnectedAirport(index, previous.leg.destination, leg.origin))
                }
                turn = leg.departureMinute - previous.leg.arrivalMinute
                turnMinimum = minimum
                if (turn < minimum) {
                    issues.add(RotationIssue.InfeasibleTurnaround(index, turn, minimum))
                } else if (turn == minimum) {
                    issues.add(RotationIssue.NoBuffer(index))
                }
                departureDelay = propagatedDelay(previous.arrivalDelayMinutes, turn, minimum)
                absorbed = minOf(previous.arrivalDelayMinutes, maxOf(0, turn - minimum))
            } else {
                departureDelay = maxOf(0, initialDelayMinutes)
            }
            val outcome = LegOutcome(
                leg = leg, scheduledTurnMinutes = turn, minimumTurnMinutes = turnMinimum, absorbedMinutes = absorbed,
                departureDelayMinutes = departureDelay,
                arrivalDelayMinutes = departureDelay + maxOf(0, leg.addedDelayMinutes),
            )
            outcomes.add(outcome)
            check(outcome, index, issues)
        }
        val last = outcomes.lastOrNull()
        if (last != null) {
            val window = AirportOperatingWindow.of(last.leg.destination)
            if (window != null && !window.isAllDay && window.allows(last.actualArrivalMinute)) {
                val left = clock(window.closeMinute - clock(last.actualArrivalMinute))
                if (left < CURFEW_MARGIN_MINUTES) {
                    issues.add(RotationIssue.ThinCurfewMargin(outcomes.size - 1, last.leg.destination, left))
                }
            }
        }
        return RotationResult(size, service, outcomes, issues)
    }

    /** The hours checks of one leg's take-off and landing. */
    private fun check(outcome: LegOutcome, index: Int, issues: MutableList<RotationIssue>) {
        val flights = listOf(
            Triple(outcome.leg.origin, Phase.DEPARTURE, outcome.actualDepartureMinute),
            Triple(outcome.leg.destination, Phase.ARRIVAL, outcome.actualArrivalMinute),
        )
        for ((key, phase, minute) in flights) {
            val window = AirportOperatingWindow.of(key) ?: continue
            if (!window.allows(minute)) {
                issues.add(
                    RotationIssue.CurfewBreach(
                        index, key, phase, clock(minute),
                        window.minutesPastClose(minute), window.minutesBeforeOpen(minute),
                    ),
                )
            } else if (window.isQuiet(minute)) {
                issues.add(RotationIssue.QuietHours(index, key, phase, clock(minute)))
            }
        }
    }

    /** [minute] on a day's clock, 0 to 1,439. */
    internal fun clock(minute: Long): Long {
        val remainder = minute % MINUTES_PER_DAY
        return if (remainder < 0) remainder + MINUTES_PER_DAY else remainder
    }
}
