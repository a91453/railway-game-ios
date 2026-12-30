package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DriveShiftSummaryEngine.LegKey
import kotlin.math.abs

/*
 * Decision 2440: the stops driven to in one go and what the driving card says of them, a 1:1 port of
 * `DriveShiftSummary.swift` and `DriveShiftText.swift` (decisions 1313 and 1340). It takes the place
 * of decision 2405's own shorter copy. Change iOS first (tests lock the Swift source).
 */

/** The rules and words of a shift driven by hand. */
internal object DriveShiftSummaryEngine {
    /** Which leg a run was: the same one is never counted twice. */
    data class LegKey(
        val trainId: Long,
        val legSequence: Int,
        /** The actual departure in game seconds, even if a signal hold later replaces the train's running curve. */
        val legStartTick: Long,
    )

    /** The report shown when the shift ends after more than one stop (`DriveShiftSummary.ReportText`). */
    data class ReportText(
        val title: String,
        /** The shift's grade letter. */
        val grade: String?,
        /** "3 stops · 270 points". */
        val summary: String,
        /** "S×2 · A×1". */
        val grades: String?,
        /** The nearest and farthest stop from the mark. */
        val stopping: String?,
        /** The best and worst time against the timetable. */
        val timing: String?,
    )

    /** "Shift stop 3": the stop now driven to, shown from the second on ([settled] stops already behind it). */
    fun stopNumberText(settled: Int, language: AdvisorLanguage): String? {
        if (settled <= 0) return null
        val number = settled + 1
        return language.pick("Shift stop $number", "本班第 $number 站", "乗務${number}駅目")
    }

    /** "on the mark", "2.4 m short", "1.2 m past" from world units past the stopping point. */
    fun offsetText(units: Long, language: AdvisorLanguage): String {
        val metres = units.toDouble() / WorldCoordinate.UNITS_PER_METRE.toDouble()
        if (abs(metres) <= ManualDriveEngine.EXACT_METRES) return language.pick("on the mark", "對準停車點", "停止位置ぴったり")
        val text = ManualDriveEngine.metresText(ManualDriveEngine.swiftRoundedToInt(abs(metres) * 10))
        return if (metres < 0) language.pick("$text short", "未到 $text", "${text}手前")
        else language.pick("$text past", "超過 $text", "${text}超過")
    }

    /** "On time", "12 s late" from milliseconds after the timetable. */
    fun timingText(milliseconds: Long, language: AdvisorLanguage): String =
        ManualDriveEngine.hudLatenessText(ManualDriveEngine.swiftExactLong(ManualDriveEngine.swiftRounded(milliseconds / 1_000.0)), language)
}

/**
 * The settled legs of one manual drive (`DriveShiftSummary`). The marks are sums of the world's three
 * sub-scores. A missed stop counts towards the grades, but only actual stops have position and
 * schedule records.
 */
internal data class DriveShiftSummary(
    private val settled: Set<LegKey> = emptySet(),
    val position: Long = 0,
    val time: Long = 0,
    val handling: Long = 0,
    val gradeCounts: Map<DrivenRun.Grade, Int> = emptyMap(),
    /** World units past the mark and milliseconds late, by how far off either way. Equal errors keep the earlier leg's sign. */
    val bestStopOffset: Long? = null,
    val worstStopOffset: Long? = null,
    val bestScheduleDelta: Long? = null,
    val worstScheduleDelta: Long? = null,
) {
    val legCount: Int get() = settled.size

    operator fun contains(key: LegKey): Boolean = key in settled

    /** With [run], marked [marks], as the leg [key]; the same when it was told before or is another train's. */
    fun recording(run: DrivenRun, key: LegKey, marks: DrivenRun.Marks = run.marks): DriveShiftSummary {
        if (run.train != key.trainId || key in settled) return this
        val next = copy(
            settled = settled + key,
            position = position + marks.position,
            time = time + marks.time,
            handling = handling + marks.handling,
            gradeCounts = gradeCounts + (marks.grade to (gradeCounts[marks.grade] ?: 0) + 1),
        )
        if (run.outcome != DrivenRun.Outcome.STOPPED) return next
        return next.copy(
            bestStopOffset = nearer(bestStopOffset, run.offset), worstStopOffset = farther(worstStopOffset, run.offset),
            bestScheduleDelta = nearer(bestScheduleDelta, run.lateness), worstScheduleDelta = farther(worstScheduleDelta, run.lateness),
        )
    }

    /** The sum of every settled stop's marks. */
    val totalMarks: Long get() = position + time + handling

    /** The grade of its average stop, rounded down, by the world's own bands; `null` before a stop has settled. */
    val grade: DrivenRun.Grade? get() = if (legCount == 0) null else DrivenRun.Marks(totalMarks / legCount, 0, 0).grade

    /** "S×2 · A×1": how many stops took each grade, best first; `null` before any has. */
    val gradesText: String?
        get() = DrivenRun.Grade.entries.mapNotNull { grade -> gradeCounts[grade]?.takeIf { it > 0 }?.let { "${grade.rawValue}×$it" } }
            .takeIf { it.isNotEmpty() }?.joinToString(" · ")

    /** Under a stop's result while the shift goes on: "Shift: 2 stops · 180 points"; `null` before a stop has settled. */
    fun progressText(language: AdvisorLanguage): String? {
        val count = legCount
        val total = totalMarks
        return when (count) {
            0 -> null
            1 -> language.pick("Shift: 1 stop · $total points", "本班：1 站 · $total 分", "この乗務：1駅 · ${total}点")
            else -> language.pick("Shift: $count stops · $total points", "本班：$count 站 · $total 分", "この乗務：${count}駅 · ${total}点")
        }
    }

    fun report(language: AdvisorLanguage): DriveShiftSummaryEngine.ReportText {
        val count = legCount
        val total = totalMarks
        val summary = if (count == 1) language.pick("1 stop · $total points", "1 站 · $total 分", "1駅 · ${total}点")
        else language.pick("$count stops · $total points", "$count 站 · $total 分", "${count}駅 · ${total}点")
        val stopping = ends(bestStopOffset, worstStopOffset) { DriveShiftSummaryEngine.offsetText(it, language) }?.let { (best, worst) ->
            if (best == worst) language.pick("Stopping: $best", "停車：$best", "停止：$best")
            else language.pick("Stopping: best $best, worst $worst", "停車：最佳 $best，最差 $worst", "停止：最良 $best、最悪 $worst")
        }
        val timing = ends(bestScheduleDelta, worstScheduleDelta) { DriveShiftSummaryEngine.timingText(it, language) }?.let { (best, worst) ->
            if (best == worst) language.pick("Timing: $best", "時刻：$best", "時刻：$best")
            else language.pick("Timing: best $best, worst $worst", "時刻：最佳 $best，最差 $worst", "時刻：最良 $best、最悪 $worst")
        }
        return DriveShiftSummaryEngine.ReportText(
            title = language.pick("Shift Report", "當班總評", "乗務総評"),
            grade = grade?.rawValue, summary = summary, grades = gradesText, stopping = stopping, timing = timing,
        )
    }

    private companion object {
        fun nearer(known: Long?, value: Long): Long = if (known == null || magnitude(value) < magnitude(known)) value else known
        fun farther(known: Long?, value: Long): Long = if (known == null || magnitude(value) > magnitude(known)) value else known

        /** Swift's `Int64.magnitude`: the least value has one too. */
        fun magnitude(value: Long): ULong = if (value < 0) 0uL - value.toULong() else value.toULong()

        fun ends(best: Long?, worst: Long?, text: (Long) -> String): Pair<String, String>? =
            if (best == null || worst == null) null else text(best) to text(worst)
    }
}
