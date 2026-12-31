package io.github.a91453.railwaygame

/*
 * Decision 2181 (Android port of decisions 693 and 710): a run driven by hand
 * as the world counts it, `Sources/GameCore/Railway/DrivenRun.swift`, rule for
 * rule: its marks, what a good one earns, and the company's record of them.
 *
 * Pure values, whole numbers only: GameCore stays the one authority for a
 * running game, and nothing in the app reads this yet. Swift settles a run in
 * the world; here [DrivenRunEngine.settle] takes what it reads of the world and
 * returns the new record and the ledger row. Where Swift stops on an overflow
 * this throws [ArithmeticException]. Marks are `Long`, as Swift's `Int` is 64
 * bits. Change iOS first: the tests lock the Swift source.
 */

/** What a run driven by hand came to, in whole world units and milliseconds (iOS `DrivenRun`). */
internal data class DrivenRun(
    val train: Long,
    val outcome: Outcome,
    /** World units past the stopping point; negative: short of it. */
    val offset: Long,
    /** Milliseconds after the timetable's arrival; negative: early. */
    val lateness: Long,
    /** Milliseconds spent over the speed limit. */
    val overspeed: Long,
    val usedEmergency: Boolean,
    /** Whether the stopping assist held the brake at any time of the run (decision 710). */
    val assisted: Boolean = false,
) : MultiRegionEncodable {
    /** How the run ended. */
    enum class Outcome(override val rawValue: String) : MultiRegionRawValue {
        /** Stood near the stopping point. */
        STOPPED("stopped"),

        /** Ran past the stop. */
        PASSED("passed"),

        /** Not there in time. */
        TIMED_OUT("timedOut"),
    }

    /** The marks of a run, by grade. */
    enum class Grade(override val rawValue: String) : MultiRegionRawValue {
        S("S"),
        A("A"),
        B("B"),
        C("C"),
        D("D"),
    }

    /** What a run is marked: for where it stopped, for when, and for how it was handled. */
    data class Marks(val position: Long, val time: Long, val handling: Long) {
        val total: Long get() = Math.addExact(Math.addExact(position, time), handling)

        val grade: Grade
            get() {
                val total = total
                return when {
                    total >= 95 -> Grade.S
                    total >= 85 -> Grade.A
                    total >= 70 -> Grade.B
                    total >= 50 -> Grade.C
                    else -> Grade.D
                }
            }
    }

    /** Whether the figures are ones a run can have. */
    val isWellFormed: Boolean
        get() = lateness in -LONGEST..LONGEST && overspeed in 0..LONGEST && offset in -LONGEST..LONGEST &&
            (outcome != Outcome.STOPPED || offset in -STOP_WINDOW..STOP_WINDOW)

    /** The run's marks. */
    val marks: Marks get() = DrivenRunEngine.marks(outcome, offset, lateness, overspeed, usedEmergency)

    /** Every figure by its iOS name, `"assisted"` only when true. */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "train" to MultiRegionJson.number(train),
        "outcome" to outcome.toJson(),
        "offset" to MultiRegionJson.number(offset),
        "lateness" to MultiRegionJson.number(lateness),
        "overspeed" to MultiRegionJson.number(overspeed),
        "usedEmergency" to JsonValue.Bool(usedEmergency),
        "assisted" to if (assisted) JsonValue.Bool(true) else null,
    )

    companion object {
        const val POSITION_MARKS: Long = 50
        const val TIME_MARKS: Long = 30
        const val HANDLING_MARKS: Long = 20

        /** Within half a metre of the stopping point is on it; 25 m short or 12.5 m past earns nothing. */
        const val EXACT_OFFSET: Long = WorldCoordinate.UNITS_PER_METRE / 2
        const val SHORT_OFFSET: Long = 25 * WorldCoordinate.UNITS_PER_METRE
        const val PAST_OFFSET: Long = 25 * WorldCoordinate.UNITS_PER_METRE / 2

        /** Within 5 s of the timetable is on time; a minute off earns nothing. */
        const val EXACT_LATENESS: Long = 5_000
        const val OFF_LATENESS: Long = 60_000

        /** Two marks a second over the limit, ten for the emergency brake. */
        const val OVERSPEED_MARKS_PER_SECOND: Long = 2
        const val EMERGENCY_MARKS: Long = 10

        /** How far from its stopping point a run that stopped can be, and how much of any time a run is told of. */
        const val STOP_WINDOW: Long = 50 * WorldCoordinate.UNITS_PER_METRE
        const val LONGEST: Long = 3_600_000

        /** A run earns from this many marks up, in proportion to the marks above it. */
        const val BONUS_FLOOR: Long = 50

        /** For any train, and for each passenger on it, in cents. */
        const val BONUS_BASE: Long = 500_00
        const val BONUS_PER_RIDER: Long = 5_00

        /** The game seconds between two settlements, at least. */
        const val SHORTEST_SECONDS: Long = 20

        /** A run the stopping assist helped with is paid as one of no more than this many marks (decision 710). */
        const val ASSISTED_BONUS_MARKS: Long = 75

        /** Reads what [toJson] writes; whether the figures are ones a run can have is asked when it is settled. */
        fun fromJson(json: JsonValue): DrivenRun {
            val members = MultiRegionJsonObject(json)
            return DrivenRun(
                train = members.long("train"),
                outcome = members.enum("outcome"),
                offset = members.long("offset"),
                lateness = members.long("lateness"),
                overspeed = members.long("overspeed"),
                usedEmergency = members.bool("usedEmergency"),
                assisted = members.optional("assisted") != null && members.bool("assisted"),
            )
        }

        fun fromJson(text: String): DrivenRun = fromJson(MultiRegionJson.parse(text))
    }
}

/** The company's record of the runs driven by hand (iOS `DrivingRecord`, decision 693). */
internal data class DrivingRecord(
    /** The runs settled, and those of them that stopped at their stop. */
    val runs: Long,
    val arrivals: Long,
    /** The most marks any run stopped unaided was given. */
    val best: Long,
    /** What the runs have earned the company. */
    val earned: Money,
    /** The game second the last was settled at. */
    val last: Long,
    /** Those of [arrivals] the stopping assist helped with (decision 710). */
    val assisted: Long = 0,
) : MultiRegionEncodable {
    /** Every figure by its iOS name, `"assisted"` only when above 0. */
    override fun toJson(): JsonValue = MultiRegionJson.obj(
        "runs" to MultiRegionJson.number(runs),
        "arrivals" to MultiRegionJson.number(arrivals),
        "best" to MultiRegionJson.number(best),
        "earned" to earned.toJson(),
        "last" to MultiRegionJson.number(last),
        "assisted" to if (assisted > 0) MultiRegionJson.number(assisted) else null,
    )

    companion object {
        /** Reads what [toJson] writes; [scale] is what an older save's amounts are multiplied by ([MoneyEngine]). */
        fun fromJson(json: JsonValue, scale: Long = MoneyEngine.DECODING_SCALE): DrivingRecord {
            val members = MultiRegionJsonObject(json)
            return DrivingRecord(
                runs = members.long("runs"),
                arrivals = members.long("arrivals"),
                best = members.long("best"),
                earned = MoneyEngine.required(members, "earned", scale),
                last = members.long("last"),
                assisted = members.optional("assisted")?.let(MultiRegionJson::asLong) ?: 0,
            )
        }

        fun fromJson(text: String): DrivingRecord = fromJson(MultiRegionJson.parse(text))
    }
}

/** What settling a run driven by hand came to (iOS `DrivenRunSettlement`). */
internal data class DrivenRunSettlement(
    val marks: DrivenRun.Marks,
    /** The passengers on the train when it was settled. */
    val riders: Long,
    /** What the company was paid for it. */
    val bonus: Money,
    /** Whether the company keeps accounts, so a good run is paid for. */
    val keepsAccounts: Boolean,
    /** Whether it is the most marks of any run so far; never for one the stopping assist helped with. */
    val isBest: Boolean,
    /** Whether the stopping assist kept the run from more (decision 710). */
    val isCapped: Boolean,
    /** The record with this run in it. */
    val record: DrivingRecord,
)

/** The train a run was driven with, as the settlement reads it of the world. */
internal data class DrivenRunTrain(
    /** Whether it is on the track. */
    val isPlaced: Boolean,
    /** Whether it runs to a timetable. */
    val runsService: Boolean,
    /** Whether a line has it. */
    val hasLine: Boolean,
    /** The passengers on it now. */
    val riders: Long = 0,
) {
    /** Whether a run driven by hand is settled for it (`GameWorld.settlesDrivenRuns(of:)`). */
    val settlesDrivenRuns: Boolean get() = isPlaced && (runsService || hasLine)
}

/** The ledger row a paid run writes: kind `drivenRun`, all of it the item `drivingBonus`. */
internal data class DrivenRunLedgerRow(val time: GameTime, val amount: Money, val day: Long)

/** What [DrivenRunEngine.settle] answers. */
internal sealed interface DrivenRunOutcome {
    /** The run is settled: the settlement holds the new record; [row] is `null` when nothing was paid. */
    data class Settled(val settlement: DrivenRunSettlement, val row: DrivenRunLedgerRow?) : DrivenRunOutcome

    /** iOS `GameError.unknownTrain`. */
    data class UnknownTrain(val train: Long) : DrivenRunOutcome

    /** iOS `GameError.invalidDrivenRun`. */
    data object InvalidDrivenRun : DrivenRunOutcome
}

/** The rules of decisions 693 and 710. */
internal object DrivenRunEngine {
    /** iOS `LedgerEntry.Kind.drivenRun` and `LedgerItem.drivingBonus`, as a save names them. */
    const val LEDGER_KIND = "drivenRun"
    const val LEDGER_ITEM = "drivingBonus"

    /** What [problem] answers for a record no settlement leaves. */
    const val RECORD_PROBLEM = "The record of the runs driven by hand is not one settlements leave."

    /** [marks] in full while [off] is within [full], none from [none] on, evenly between, rounded half up. */
    fun marks(marks: Long, off: Long, full: Long, none: Long): Long {
        if (off <= full) return marks
        if (off >= none) return 0
        val span = Math.subtractExact(none, full)
        val scaled = Math.multiplyExact(Math.multiplyExact(2L, marks), Math.subtractExact(none, off))
        return Math.addExact(scaled, span) / Math.multiplyExact(2L, span)
    }

    /** The marks of a run that ended so; all 0 unless it stopped. */
    fun marks(outcome: DrivenRun.Outcome, offset: Long, lateness: Long, overspeed: Long, usedEmergency: Boolean): DrivenRun.Marks {
        if (outcome != DrivenRun.Outcome.STOPPED) return DrivenRun.Marks(0, 0, 0)
        val none = if (offset < 0) DrivenRun.SHORT_OFFSET else DrivenRun.PAST_OFFSET
        val position = marks(DrivenRun.POSITION_MARKS, magnitude(offset), DrivenRun.EXACT_OFFSET, none)
        val time = marks(DrivenRun.TIME_MARKS, magnitude(lateness), DrivenRun.EXACT_LATENESS, DrivenRun.OFF_LATENESS)
        val over = Math.addExact(Math.multiplyExact(overspeed, DrivenRun.OVERSPEED_MARKS_PER_SECOND), 500L) / 1_000
        val lost = over + if (usedEmergency) DrivenRun.EMERGENCY_MARKS else 0
        return DrivenRun.Marks(position, time, DrivenRun.HANDLING_MARKS - lost.coerceIn(0, DrivenRun.HANDLING_MARKS))
    }

    /**
     * What a run of [marks] with [riders] on the train earns, in whole dollars
     * rounded down; [assisted], as a run of no more than
     * [DrivenRun.ASSISTED_BONUS_MARKS].
     */
    fun bonus(marks: Long, riders: Long, assisted: Boolean = false): Money {
        val paid = if (assisted) minOf(marks, DrivenRun.ASSISTED_BONUS_MARKS) else marks
        if (paid <= DrivenRun.BONUS_FLOOR) return Money.ZERO
        val full = Math.addExact(DrivenRun.BONUS_BASE, Math.multiplyExact(DrivenRun.BONUS_PER_RIDER, maxOf(0L, riders)))
        val share = Math.multiplyExact(full, minOf(paid, 100L) - DrivenRun.BONUS_FLOOR)
        return Money(share / (100 - DrivenRun.BONUS_FLOOR) / 100 * 100)
    }

    /**
     * Settles [run] at [now] (`GameWorld.settleDrivenRun(_:)`): marks it, pays a
     * company that keeps accounts for the passengers on the train, and adds it
     * to [driving]. [train] is the run's train, `null` when the world has none.
     */
    fun settle(run: DrivenRun, train: DrivenRunTrain?, driving: DrivingRecord?, now: GameTime, keepsAccounts: Boolean): DrivenRunOutcome {
        if (train == null) return DrivenRunOutcome.UnknownTrain(run.train)
        if (!run.isWellFormed || !train.settlesDrivenRuns) return DrivenRunOutcome.InvalidDrivenRun
        if (driving != null && Math.subtractExact(now.seconds, driving.last) < DrivenRun.SHORTEST_SECONDS) {
            return DrivenRunOutcome.InvalidDrivenRun
        }
        val marks = run.marks
        val bonus = if (keepsAccounts) bonus(marks.total, train.riders, run.assisted) else Money.ZERO
        val row = if (bonus > Money.ZERO) {
            DrivenRunLedgerRow(now, bonus, day = GameTime.floorDivide(now.seconds, GameTime.SECONDS_PER_DAY))
        } else {
            null
        }
        val before = driving ?: DrivingRecord(runs = 0, arrivals = 0, best = 0, earned = Money.ZERO, last = now.seconds)
        val stopped = run.outcome == DrivenRun.Outcome.STOPPED
        // Decision 710: the best on record is of the runs stopped unaided.
        val unaided = stopped && !run.assisted
        val isBest = unaided && (before.arrivals == before.assisted || marks.total > before.best)
        val record = DrivingRecord(
            runs = Math.addExact(before.runs, 1L),
            arrivals = if (stopped) Math.addExact(before.arrivals, 1L) else before.arrivals,
            best = if (unaided) maxOf(before.best, marks.total) else before.best,
            earned = before.earned + bonus,
            last = now.seconds,
            assisted = if (stopped && run.assisted) Math.addExact(before.assisted, 1L) else before.assisted,
        )
        val settlement = DrivenRunSettlement(
            marks = marks,
            riders = train.riders,
            bonus = bonus,
            keepsAccounts = keepsAccounts,
            isBest = isBest,
            isCapped = keepsAccounts && run.assisted && marks.total > DrivenRun.ASSISTED_BONUS_MARKS,
            record = record,
        )
        return DrivenRunOutcome.Settled(settlement, row)
    }

    /** What is wrong with [driving] at [now], or `null` for one settlements leave (`GameWorld.drivingProblem()`). */
    fun problem(driving: DrivingRecord?, now: GameTime): String? {
        if (driving == null) return null
        val isSound = driving.runs >= 1 && driving.arrivals in 0..driving.runs && driving.best in 0L..100L &&
            driving.assisted in 0..driving.arrivals && (driving.arrivals > driving.assisted || driving.best == 0L) &&
            driving.earned >= Money.ZERO && driving.last <= now.seconds
        return if (isSound) null else RECORD_PROBLEM
    }

    /** `|value|`, throwing where Swift's `abs` stops. */
    private fun magnitude(value: Long): Long = if (value < 0) Math.negateExact(value) else value
}
