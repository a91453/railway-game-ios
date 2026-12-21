package io.github.a91453.railwaygame

/**
 * Decision 1729 (iOS decision 1621): the terminus turnaround card. The
 * minimum and its breakdown describe normal work; the decision also tries a
 * standby driver and a shorter clean when needed. A what-if for one arrival:
 * no driver is dispatched and no timetable is changed. Pure Kotlin.
 */
data class TimetableTurnaroundSummary(
    val decision: TurnaroundDecisionResult,
    val minimumSec: Int,
    val relaySavingSec: Int,
    val title: String,
    val statusText: String,
    val conclusion: String,
    val windowText: String,
    val minimumText: String,
    val clearanceText: String,
    val parallelText: String,
    val relayText: String,
)

object TimetableTurnaroundAdvisor {
    /** iOS `Train.minimumCars`. */
    const val MINIMUM_CARS = 1

    /** iOS `Train.maximumCars`. */
    const val MAXIMUM_CARS = 16

    /**
     * A duration in whole seconds (iOS `durationText(seconds:in:)`): "16 s",
     * "7 min", "7 min 4 s"; "16 秒", "7 分", "7 分 4 秒"; "16秒", "7分", "7分4秒".
     */
    fun durationText(seconds: Long, language: AdvisorLanguage): String {
        val minutes = seconds / 60L
        val rest = seconds % 60L
        return when {
            minutes == 0L -> language.pick("$rest s", "$rest 秒", "${rest}秒")
            rest == 0L -> language.pick("$minutes min", "$minutes 分", "${minutes}分")
            else -> language.pick("$minutes min $rest s", "$minutes 分 $rest 秒", "${minutes}分${rest}秒")
        }
    }

    /**
     * How late a waiting train arrived: its actual arrival less the
     * scheduled one shifted by the repeating timetable's current [cycle];
     * `null` when any step overflows.
     */
    fun arrivalDelay(actual: Long, scheduled: Long, cycle: Long, period: Long?): Long? = try {
        val shift = Math.multiplyExact(cycle, period ?: 0L)
        val due = Math.addExact(scheduled, shift)
        Math.subtractExact(actual, due)
    } catch (_: ArithmeticException) {
        null
    }

    /** iOS `summary(type:cars:...)` with the type already mapped to its stock class. */
    fun summary(
        stock: TerminusTurnaroundStockClass,
        cars: Int,
        scheduledTurnaroundSec: Int,
        arrivalDelaySec: Int,
        platformLengthM: Int,
        language: AdvisorLanguage,
        stationName: String = "",
        estimated: Boolean = false,
    ): TimetableTurnaroundSummary? {
        if (cars !in MINIMUM_CARS..MAXIMUM_CARS || scheduledTurnaroundSec < 0) return null
        val profile = TerminusTurnaroundCrewSpec.profile(stock)
        val length = TerminusTurnaroundCrewEngine.trainLengthM(cars, stock)
        val walk = TerminusTurnaroundCrewEngine.sameDriverEndChangeSec(length)
        val minimum = TerminusTurnaroundCrewEngine.requiredTurnaroundSec(profile.deboardClearanceSec, walk, profile.cabinFullSec)
        val saving = TerminusTurnaroundCrewEngine.relaySavingSec(length)
        // Both the window and the worst-case outbound delay (minimum minus window) must fit.
        val available = try {
            Math.subtractExact(scheduledTurnaroundSec, arrivalDelaySec)
        } catch (_: ArithmeticException) {
            return null
        }
        if (available < minimum - Int.MAX_VALUE) return null
        val decision = TerminusTurnaroundCrewEngine.evaluate(
            TerminusTurnaroundInput(
                stockClass = stock, cars = cars, platformLengthM = platformLengthM,
                scheduledTurnaroundSec = scheduledTurnaroundSec, arrivalDelaySec = arrivalDelaySec,
                endChangePlan = TerminusTurnaroundEndChangePlan.SAME_DRIVER_WALK, standbyRelayCrew = 1,
                crewOnDutySec = 0, returnRunSec = 0, reliefCrewEtaSec = null, faultHoldSec = 0,
                platformHoldLimitSec = Int.MAX_VALUE, pocketSidingFree = false, reserveCars = 0,
            ),
        )

        fun words(en: String, zh: String, ja: String) = language.pick(en, zh, ja)
        fun time(seconds: Int) = durationText(seconds.toLong(), language)

        val status: String
        val conclusion: String
        val relay = decision.flags.contains(TurnaroundFlag.CREW_RELAY_SWAP) ||
            decision.flags.contains(TurnaroundFlag.CREW_RELIEF_ASSIGNED)
        val shorter = decision.flags.contains(TurnaroundFlag.MINOR_CLEANING_SKIPPED)
        val required = time(decision.requiredTurnaroundSec)
        when (decision.statusCode) {
            TurnaroundStatusCode.ON_TIME -> {
                status = words("Enough time", "餘裕足夠", "折り返し可能")
                val margin = time(available - minimum)
                conclusion = words("Time to spare · $margin", "折返餘裕 $margin", "余裕時間 $margin")
            }
            TurnaroundStatusCode.RECOVERED -> {
                status = words("Tight turnaround", "折返緊迫", "折り返し時間が短い")
                conclusion = if (relay) {
                    words(
                        "With a relay driver, $required is enough.",
                        "建議接力換班，$required 可準點折返。", "運転士を交代すれば $required で折り返せます。",
                    )
                } else {
                    words(
                        "A shorter clean allows a $required turnaround.",
                        "建議縮短客室整備，$required 可準點折返。", "車内整備を短縮すれば $required で折り返せます。",
                    )
                }
            }
            TurnaroundStatusCode.DELAYED_OUTBOUND -> {
                val minutes = (decision.outboundDelaySec - 1) / 60 + 1
                status = words("Return expected $minutes min late", "預估回程誤點 $minutes 分", "折り返し列車は約 $minutes 分遅れの見込み")
                conclusion = if (relay) {
                    words("Even with a relay driver, allow $required.", "即使接力換班仍需 $required。", "運転士を交代しても $required 必要です。")
                } else if (shorter) {
                    words("Even with a shorter clean, allow $required.", "即使縮短客室整備仍需 $required。", "車内整備を短縮しても $required 必要です。")
                } else {
                    words(
                        "Allow more time or use a spare train.",
                        "建議延長停留或改派備用編組。", "停車時間を延ばすか、予備編成を手配してください。",
                    )
                }
            }
            TurnaroundStatusCode.RESERVE_SUBSTITUTED, TurnaroundStatusCode.RETURN_RUN_CANCELLED -> {
                status = words("Return at risk", "回程有停駛風險", "折り返し運休のおそれ")
                conclusion = words("Consider a spare train.", "建議改派備用編組。", "予備編成の手配を検討してください。")
            }
            TurnaroundStatusCode.REJECTED -> {
                if (decision.flags.contains(TurnaroundFlag.TRAIN_LONGER_THAN_PLATFORM)) {
                    status = words("Platform too short", "列車超過月台長度", "ホーム有効長不足")
                    conclusion = words(
                        "Train $length m · Platform $platformLengthM m",
                        "列車 $length 公尺 · 月台 $platformLengthM 公尺",
                        "列車 $length m・ホーム $platformLengthM m",
                    )
                } else {
                    status = words("No platform", "終點站沒有月台", "終着駅にホームがありません")
                    conclusion = words(
                        "Provide a platform at least $length m long.",
                        "需要至少 $length 公尺的月台。", "$length m 以上のホームが必要です。",
                    )
                }
            }
        }

        val title = words("Terminus turnaround", "終點站折返整備", "終着駅での折り返し整備")
        val source = if (estimated) {
            words("Estimated stop", "估算停留", "想定停車時間")
        } else {
            words("Scheduled stop", "排定停留", "所定停車時間")
        }
        var window = "$source ${time(scheduledTurnaroundSec)}"
        if (arrivalDelaySec != 0) {
            val difference = time(kotlin.math.abs(arrivalDelaySec))
            val arrival = if (arrivalDelaySec > 0) {
                words("$difference late", "晚到 $difference", "${difference}遅着")
            } else {
                words("$difference early", "早到 $difference", "${difference}早着")
            }
            val gap = time(kotlin.math.abs(available))
            val remaining = if (available >= 0) {
                words("Available $gap", "可用 $gap", "残り$gap")
            } else {
                words("Past departure by $gap", "超過發車時間 $gap", "発車時刻を${gap}超過")
            }
            window += " · $arrival · $remaining"
        }
        val normal = time(minimum)
        val clear = time(profile.deboardClearanceSec)
        val change = time(walk)
        val clean = time(profile.cabinFullSec)
        val handoff = TerminusTurnaroundCrewSpec.RELAY_HANDOFF_SEC
        return TimetableTurnaroundSummary(
            decision = decision,
            minimumSec = minimum,
            relaySavingSec = saving,
            title = if (stationName.isEmpty()) title else "$title · $stationName",
            statusText = status,
            conclusion = conclusion,
            windowText = window,
            minimumText = words("Normal minimum $normal", "建議最短折返 $normal", "通常の最短折り返し時間 $normal"),
            clearanceText = words("First, passengers alight · $clear", "先下客淨空 $clear", "降車・安全確認 $clear"),
            parallelText = words(
                "Then in parallel · Driver walk and cab setup $change · Cabin service $clean",
                "接著同時進行 · 司機步行換端及整備駕駛室 $change · 客室整備 $clean",
                "続いて並行作業・運転士の移動と運転台の準備 $change・車内整備 $clean",
            ),
            relayText = words(
                "Relay handoff $handoff s · Saves $saving s on changing ends",
                "接力換班 $handoff 秒 · 換端可省 $saving 秒",
                "運転士交代なら $handoff 秒・運転台の移動と準備を $saving 秒短縮",
            ),
        )
    }
}
