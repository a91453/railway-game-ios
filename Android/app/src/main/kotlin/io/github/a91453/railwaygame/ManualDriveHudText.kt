package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ManualDriveEngine.Reading
import kotlin.math.abs

/*
 * Decision 2405: what the driving screen says, beside the figures of [ManualDriveEngine]: the
 * stopping bar and the stopping assist's words (`ManualDriveStop.swift`), the cautions
 * (`Map3DDriverHUD.Caution`), the shift (`DriveShiftSummary.swift`, `DriveShiftText.swift`) and the
 * result card's buttons (`Map3DDriveControls.swift`). Change iOS first. The doors ([Doors]) are
 * Android's own.
 */

/** The bar over the last 200 m: where the head is against its stopping point (`ManualDrive.StopBar`, decisions 710 and 1234). */
internal data class ManualDriveStopBar(
    val state: State,
    /** Where the head is along the bar, 0 to 1. */
    val marker: Double,
    /** Tenths of a metre still to the point, negative past it. */
    val remainingTenths: Int,
    /** Where it would stand slowing as now; `null` while it is not slowing to a stand. */
    val prediction: Prediction?,
) {
    enum class State {
        SHORT,

        /** Within half a metre: the position's full marks. */
        ON_TARGET,
        PAST,
    }

    enum class Feel { ON_TARGET, PAST }

    data class Prediction(val aim: Aim, val marker: Double, val offsetTenths: Int) {
        enum class Aim { SHORT, ON_TARGET, PERFECT, PAST }

        fun text(language: AdvisorLanguage): String {
            val tenths = abs(offsetTenths)
            val metres = if (tenths < 100) ManualDriveEngine.metresText(tenths) else ManualDriveEngine.hudDistanceText((tenths / 10).toLong())
            return when (aim) {
                Aim.PERFECT -> language.pick("Stops dead on the mark", "會停得正準", "停止位置ぴったりに止まります")
                Aim.ON_TARGET -> language.pick("Stops on the mark", "會停在目標上", "停止位置内に止まります")
                Aim.SHORT -> language.pick("Stops $metres short", "會差 $metres 沒到", "${metres}手前に止まります")
                Aim.PAST -> language.pick("Stops $metres past", "會超過 $metres", "${metres}行き過ぎます")
            }
        }

        companion object {
            fun of(offsetTenths: Int): Prediction {
                val aim = when {
                    abs(offsetTenths) <= PERFECT_TENTHS -> Aim.PERFECT
                    offsetTenths < -EXACT_TENTHS -> Aim.SHORT
                    offsetTenths > EXACT_TENTHS -> Aim.PAST
                    else -> Aim.ON_TARGET
                }
                return Prediction(aim, share(-offsetTenths / 10.0), offsetTenths)
            }
        }
    }

    /** "Short", "Stop here", "Past". */
    fun stateText(language: AdvisorLanguage): String = when (state) {
        State.SHORT -> language.pick("Short", "未到位", "手前")
        State.ON_TARGET -> language.pick("Stop here", "停車目標", "停止位置")
        State.PAST -> language.pick("Past", "越位", "行き過ぎ")
    }

    /** The figure beside the bar: "40 m", "4.2 m" within 10 m, "On the mark", "1.3 m past". */
    fun text(language: AdvisorLanguage): String = when (state) {
        State.ON_TARGET -> language.pick("On the mark", "在目標上", "停止位置ぴったり")
        State.SHORT ->
            if (remainingTenths < 100) ManualDriveEngine.metresText(remainingTenths)
            else ManualDriveEngine.hudDistanceText((remainingTenths / 10).toLong())
        State.PAST -> {
            val past = ManualDriveEngine.metresText(-remainingTenths)
            language.pick("$past past", "超過 $past", "${past}超過")
        }
    }

    /** What a screen reader says for the bar, and why the assist has not come. */
    fun value(language: AdvisorLanguage, assisting: Boolean = false, tooFastForAssist: Boolean = false): String {
        val figure = text(language)
        val place = when (state) {
            State.SHORT -> language.pick("Short, $figure to go", "未到位，還差 $figure", "手前、あと$figure")
            State.ON_TARGET -> language.pick("On the stopping point", "在停車目標上", "停止位置ぴったり")
            State.PAST -> {
                val past = ManualDriveEngine.metresText(-remainingTenths)
                language.pick("Past, $past past the stopping point", "越位，超過停車目標 $past", "行き過ぎ、停止位置を${past}超過")
            }
        }
        if (assisting) return place + language.pick(", stopping assist braking", "，輔助停車煞車中", "、停車アシストでブレーキ中")
        val aimed = place + (prediction?.let { language.pick(", ", "，", "、") + it.text(language) } ?: "")
        if (tooFastForAssist && state == State.SHORT) {
            return aimed + language.pick(
                ", too fast for the stopping assist: brake harder",
                "，太快，輔助停車接不了手：請加重煞車",
                "、速すぎてアシスト不可：ブレーキを強めてください",
            )
        }
        return aimed
    }

    companion object {
        /** The pointer's best aim, metres. */
        const val PERFECT_METRES: Double = 0.3
        private const val PERFECT_TENTHS = 3
        private const val EXACT_TENTHS = (ManualDriveEngine.EXACT_METRES * 10).toInt()

        /** Metres short (negative past) and the share of the bar there: the last metres take most of it. */
        private val SCALE = listOf(
            ManualDriveEngine.STOP_AHEAD_METRES to 0.0, 50.0 to 0.18, 10.0 to 0.38,
            ManualDriveEngine.EXACT_METRES to 0.62, -ManualDriveEngine.EXACT_METRES to 0.72, -ManualDriveEngine.PAST_METRES to 1.0,
        )

        /** The target's two edges along the bar. */
        val TARGET: ClosedFloatingPointRange<Double> = share(ManualDriveEngine.EXACT_METRES)..share(-ManualDriveEngine.EXACT_METRES)

        /** Where along the bar a head [metres] short of the point is, held on the bar. */
        fun share(metres: Double): Double {
            if (!metres.isFinite() || metres >= SCALE.first().first) return 0.0
            for (index in 1 until SCALE.size) {
                val (far, farShare) = SCALE[index - 1]
                val (near, nearShare) = SCALE[index]
                if (metres >= near) return nearShare + (farShare - nearShare) * (metres - near) / (far - near)
            }
            return 1.0
        }

        fun title(language: AdvisorLanguage): String = language.pick("Stopping position", "停車位置", "停止位置")

        /** The bar for [reading]; `null` before the train has left, over 200 m away, and once the run is over. */
        fun of(reading: Reading): ManualDriveStopBar? {
            val tenths = reading.remainingTenths ?: return null
            if (reading.phase != Reading.Phase.DRIVING || tenths > ManualDriveEngine.STOP_AHEAD_METRES * 10) return null
            val state = if (tenths > EXACT_TENTHS) State.SHORT else if (tenths < -EXACT_TENTHS) State.PAST else State.ON_TARGET
            return ManualDriveStopBar(state, share(tenths / 10.0), tenths, reading.predictedTenths?.let(Prediction::of))
        }

        /** What going from [from] to [to] is felt as: coming onto the target, and running past it. */
        fun feel(from: State?, to: State?): Feel? = when {
            from == null || from == to -> null
            to == State.ON_TARGET -> Feel.ON_TARGET
            to == State.PAST -> Feel.PAST
            else -> null
        }
    }
}

/** A line under the driving card: ATS-P's word, or the wheels' (`Map3DDriverHUD.Caution`, decision 1234). */
internal data class ManualDriveCaution(val kind: Kind, val text: String) {
    enum class Kind { APPROACH, BRAKING, SPIN, SLIDE }

    companion object {
        /** The cautions to show now, ATS-P's first; none before the train has left and once the run is over. */
        fun of(reading: Reading, language: AdvisorLanguage): List<ManualDriveCaution> =
            if (reading.phase != Reading.Phase.DRIVING) emptyList()
            else listOfNotNull(reading.protection?.let { of(it, language) }, reading.slip?.let { of(it, language) })

        private fun of(caution: Reading.Caution, language: AdvisorLanguage): ManualDriveCaution {
            val kmh = caution.kmh
            if (caution.isBraking) return ManualDriveCaution(
                Kind.BRAKING,
                when (caution.cause) {
                    ManualDriveEngine.Protection.Cause.LIMIT ->
                        language.pick("ATS-P braking: over the limit", "ATS-P 煞車中：超過限速", "ATS-Pブレーキ：速度超過")
                    ManualDriveEngine.Protection.Cause.SIGNAL ->
                        language.pick("ATS-P braking: signal at stop", "ATS-P 煞車中：前方號誌停車", "ATS-Pブレーキ：停止信号")
                    ManualDriveEngine.Protection.Cause.STOP ->
                        language.pick("ATS-P braking: end of platform", "ATS-P 煞車中：月台盡頭", "ATS-Pブレーキ：ホーム終端")
                },
            )
            return ManualDriveCaution(
                Kind.APPROACH,
                when {
                    caution.cause != ManualDriveEngine.Protection.Cause.SIGNAL ->
                        language.pick("ATS-P: keep under $kmh km/h", "ATS-P：請低於 $kmh km/h", "ATS-P：$kmh km/h以下に")
                    kmh > 0 ->
                        language.pick("Signal ahead: keep under $kmh km/h", "前方號誌：請低於 $kmh km/h", "前方に信号：$kmh km/h以下に")
                    else -> language.pick("Signal at stop: wait", "前方號誌停車：請等候", "停止信号：お待ちください")
                },
            )
        }

        private fun of(slip: ManualDriveEngine.Slip.Kind, language: AdvisorLanguage): ManualDriveCaution = when (slip) {
            ManualDriveEngine.Slip.Kind.SPIN ->
                ManualDriveCaution(Kind.SPIN, language.pick("Wheelspin: ease the power", "空轉：動力退一段", "空転：力行を一段戻す"))
            ManualDriveEngine.Slip.Kind.SLIDE ->
                ManualDriveCaution(Kind.SLIDE, language.pick("Wheelslide: ease the brake", "滑走：煞車鬆一段", "滑走：ブレーキを一段緩める"))
        }
    }
}

/** The stops already driven to in one go (`DriveShiftSummary`, decisions 1313 and 1340). Each leg is told once. */
internal data class ManualDriveShift(
    private val departures: Set<Long> = emptySet(),
    val points: Long = 0,
    private val grades: Map<DrivenRun.Grade, Int> = emptyMap(),
    /** World units past the mark and milliseconds late, by how far off either way; of the runs that stopped. */
    private val bestOffset: Long? = null,
    private val worstOffset: Long? = null,
    private val bestLateness: Long? = null,
    private val worstLateness: Long? = null,
) {
    /** The report shown once a shift of more than one stop ends. */
    data class Report(val title: String, val grade: String?, val summary: String, val grades: String?, val stopping: String?, val timing: String?)

    val stops: Int get() = departures.size

    /** With [run], the leg that left at game second [departure]; the same when it was told before. */
    fun recording(run: DrivenRun, departure: Long): ManualDriveShift {
        if (departure in departures) return this
        val marks = run.marks
        val next = copy(
            departures = departures + departure,
            points = points + marks.total,
            grades = grades + (marks.grade to (grades[marks.grade] ?: 0) + 1),
        )
        if (run.outcome != DrivenRun.Outcome.STOPPED) return next
        return next.copy(
            bestOffset = nearer(bestOffset, run.offset), worstOffset = farther(worstOffset, run.offset),
            bestLateness = nearer(bestLateness, run.lateness), worstLateness = farther(worstLateness, run.lateness),
        )
    }

    /** The grade of its average stop, by the world's own bands. */
    val grade: DrivenRun.Grade? get() = if (stops == 0) null else DrivenRun.Marks(points / stops, 0, 0).grade

    /** "Shift stop 3", from the second on. */
    fun stopNumberText(language: AdvisorLanguage): String? {
        if (stops == 0) return null
        val number = stops + 1
        return language.pick("Shift stop $number", "本班第 $number 站", "乗務${number}駅目")
    }

    fun progressText(language: AdvisorLanguage): String? = when (stops) {
        0 -> null
        1 -> language.pick("Shift: 1 stop · $points points", "本班：1 站 · $points 分", "この乗務：1駅 · ${points}点")
        else -> language.pick("Shift: $stops stops · $points points", "本班：$stops 站 · $points 分", "この乗務：${stops}駅 · ${points}点")
    }

    fun report(language: AdvisorLanguage): Report = Report(
        title = language.pick("Shift Report", "當班總評", "乗務総評"),
        grade = grade?.rawValue,
        summary = if (stops == 1) language.pick("1 stop · $points points", "1 站 · $points 分", "1駅 · ${points}点")
        else language.pick("$stops stops · $points points", "$stops 站 · $points 分", "${stops}駅 · ${points}点"),
        grades = DrivenRun.Grade.entries.mapNotNull { grade -> grades[grade]?.let { "${grade.rawValue}×$it" } }.takeIf { it.isNotEmpty() }?.joinToString(" · "),
        stopping = bestOffset?.let { offsetText(it, language) }?.let { best ->
            val worst = offsetText(worstOffset ?: 0, language)
            if (best == worst) language.pick("Stopping: $best", "停車：$best", "停止：$best")
            else language.pick("Stopping: best $best, worst $worst", "停車：最佳 $best，最差 $worst", "停止：最良 $best、最悪 $worst")
        },
        timing = bestLateness?.let { timingText(it, language) }?.let { best ->
            val worst = timingText(worstLateness ?: 0, language)
            if (best == worst) language.pick("Timing: $best", "時刻：$best", "時刻：$best")
            else language.pick("Timing: best $best, worst $worst", "時刻：最佳 $best，最差 $worst", "時刻：最良 $best、最悪 $worst")
        },
    )

    private companion object {
        // Equal errors keep the earlier leg's.
        fun nearer(known: Long?, value: Long): Long = if (known == null || abs(value) < abs(known)) value else known
        fun farther(known: Long?, value: Long): Long = if (known == null || abs(value) > abs(known)) value else known

        fun offsetText(units: Long, language: AdvisorLanguage): String {
            val metres = units / ManualDriveTrack.UNITS
            if (abs(metres) <= ManualDriveEngine.EXACT_METRES) return language.pick("on the mark", "對準停車點", "停止位置ぴったり")
            val text = ManualDriveEngine.metresText(ManualDriveEngine.swiftRoundedToInt(abs(metres) * 10))
            return if (metres < 0) language.pick("$text short", "未到 $text", "${text}手前")
            else language.pick("$text past", "超過 $text", "${text}超過")
        }

        fun timingText(milliseconds: Long, language: AdvisorLanguage): String =
            ManualDriveEngine.hudLatenessText(ManualDriveEngine.swiftExactLong(ManualDriveEngine.swiftRounded(milliseconds / 1_000.0)), language)
    }
}

/** The screen's other words. */
internal object ManualDriveWords {
    fun assistTitle(language: AdvisorLanguage): String = language.pick("Stopping assist", "輔助停車", "停車アシスト")

    fun assistHint(language: AdvisorLanguage): String = language.pick(
        "Stops you on the mark. At most half the bonus.",
        "最後幾公尺幫你停準；用了輔助，獎金最多一半。",
        "停止位置に止めます。ボーナスは最大半分です。",
    )

    fun assisting(language: AdvisorLanguage): String = language.pick("Assist", "輔助中", "アシスト中")

    fun tooFast(language: AdvisorLanguage): String = language.pick("Too fast: brake", "太快，先煞車", "速すぎ：ブレーキ")

    fun nextStop(language: AdvisorLanguage): String = language.pick("Next Stop", "續駛下一站", "次の駅へ")

    fun driveAgain(language: AdvisorLanguage): String = language.pick("Drive Again", "重新駕駛", "もう一度運転")

    fun pause(isPaused: Boolean, language: AdvisorLanguage): String =
        if (isPaused) language.pick("Resume", "繼續", "再開") else language.pick("Pause", "暫停", "一時停止")

    fun nextStopHint(language: AdvisorLanguage): String = language.pick(
        "Drives on to the next stop with the same settings.",
        "用同樣的設定繼續開往下一站。",
        "同じ設定のまま次の駅まで運転を続けます。",
    )

    fun driveAgainHint(language: AdvisorLanguage): String = language.pick(
        "Starts a new shift from this train's next departure.",
        "從這班車的下一次發車開始新的一班。",
        "この列車の次の発車から新しい乗務を始めます。",
    )

    fun speed(language: AdvisorLanguage): String = language.pick("Speed", "時速", "速度")

    /** What a screen reader says for the speed with what is drawn round it. */
    fun speedValue(reading: Reading, language: AdvisorLanguage): String {
        val limit = reading.limit
        return "${reading.speed} km/h" +
            (if (limit != null) language.pick(", limit $limit km/h", "，限速 $limit km/h", "、制限$limit km/h") else "") +
            if (reading.isOverspeed) language.pick(", over the limit", "，已超速", "、速度超過") else ""
    }

    fun openDoors(language: AdvisorLanguage): String = language.pick("Open Doors", "開門", "ドアを開ける")

    fun closeDoors(language: AdvisorLanguage): String = language.pick("Close Doors", "關門", "ドアを閉める")

    fun doors(areOpen: Boolean, language: AdvisorLanguage): String =
        if (areOpen) language.pick("Doors open", "車門已開", "ドアが開いています")
        else language.pick("Doors closed", "車門已關", "ドアは閉まっています")
}
