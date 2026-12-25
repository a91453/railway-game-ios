package io.github.a91453.railwaygame

/*
 * Decision 2090: the Android copy of iOS's decision 1490 engine
 * (Sources/GamePresentation/ShinkansenDepartureBoardEngine.swift), the
 * corridor's LED departure board over the values of
 * ShinkansenDepartureBoardSpec.kt. Pure and deterministic: whole seconds from
 * the start of service day 0 (a time past midnight keeps counting, only its
 * "HH:MM" wraps), no clock, no randomness, the same runs in any order give the
 * same board.
 *
 * A run's times: between neighbouring stations the corridor's standard seconds
 * ([ShinkansenCorridor.SEGMENT_RUN_SECONDS]), plus [STOP_ACCELERATION_SECONDS]
 * leaving a stop and [STOP_BRAKING_SECONDS] arriving at one, and the template's
 * dwell at each intermediate stop. A delay moves every later time by the same
 * seconds (the board does not guess how much a late train makes up).
 */
internal object ShinkansenDepartureBoardEngine {
    /** What a stop costs in running time: slowing down into it… */
    const val STOP_BRAKING_SECONDS = 45

    /** …and getting back up to speed out of it. */
    const val STOP_ACCELERATION_SECONDS = 45

    /** How long a train that has left stays on the board, as "Departed". */
    const val DEPARTED_GRACE_SECONDS = 60

    /** How long before leaving a train shows "Departing". */
    const val DEPARTING_WINDOW_SECONDS = 120

    // Train numbers

    /** Whether [trainNumber] may run [direction]: down (westbound) trains are odd, up (eastbound) even, from 1. */
    fun validateTrainNumberParity(trainNumber: Int, direction: ShinkansenDirection): Boolean =
        trainNumber > 0 && trainNumber % 2 == direction.trainNumberParity

    // Run times

    /**
     * The run's stops from its origin on and the portals it crosses, with the
     * run [delaySeconds] late (its own delay is not read); `null` when
     * [delaySeconds] is negative.
     */
    fun estimateStopTimes(run: ShinkansenScheduledRun, delaySeconds: Int): ShinkansenRunEstimate? {
        if (delaySeconds < 0) return null
        val originIndex = ShinkansenCorridor.index(run.originStationID) ?: return null
        val template = run.template
        val stops = template.stops(run.direction)
        val lastID = stops.lastOrNull() ?: return null
        val lastIndex = ShinkansenCorridor.index(lastID) ?: return null
        val stopSet = stops.toSet()
        // A Mizuho or Sakura leaves Hakata, its last corridor stop, for
        // Kagoshima-Chuo: a departure there, not an end.
        val runsOn = run.direction == ShinkansenDirection.WESTBOUND && template.westThroughDestination != null
        val step = if (run.direction == ShinkansenDirection.WESTBOUND) 1 else -1
        val nodes = ShinkansenCorridor.NODES

        val estimates = mutableListOf<ShinkansenStopEstimate>()
        val crossings = mutableListOf<ShinkansenPortalCrossingEstimate>()
        var leaving = run.originDepartureSeconds
        estimates += stop(nodes[originIndex], arrival = null, departure = leaving, delay = delaySeconds)

        var index = originIndex
        while (index != lastIndex) {
            val next = index + step
            val segment = minOf(index, next)
            val base = ShinkansenCorridor.SEGMENT_RUN_SECONDS[segment]
            val fromStops = nodes[index].id in stopSet
            val toStops = nodes[next].id in stopSet
            val start = leaving + if (fromStops) STOP_ACCELERATION_SECONDS else 0

            for (mark in ShinkansenCorridor.PORTAL_MARKS) {
                if (ShinkansenCorridor.index(mark.eastNodeID) != segment) continue
                val length = nodes[segment + 1].operatingMetres - nodes[segment].operatingMetres
                val along = if (run.direction == ShinkansenDirection.WESTBOUND) {
                    mark.operatingMetres - nodes[index].operatingMetres
                } else {
                    nodes[index].operatingMetres - mark.operatingMetres
                }
                val at = start + base * along / length
                crossings += ShinkansenPortalCrossingEstimate(
                    portalID = mark.portalID, fromRegion = nodes[index].region, toRegion = nodes[next].region,
                    scheduledSeconds = at, expectedSeconds = at + delaySeconds,
                )
            }

            val arrival = start + base + if (toStops) STOP_BRAKING_SECONDS else 0
            if (next == lastIndex && !runsOn) {
                estimates += stop(nodes[next], arrival = arrival, departure = null, delay = delaySeconds)
                leaving = arrival
            } else if (toStops) {
                val departure = arrival + template.dwell(nodes[next].id)
                estimates += stop(nodes[next], arrival = arrival, departure = departure, delay = delaySeconds)
                leaving = departure
            } else {
                leaving = arrival
            }
            index = next
        }
        return ShinkansenRunEstimate(run, estimates, crossings)
    }

    /** The run's stops and crossings with its own delay. */
    fun estimateStopTimes(run: ShinkansenScheduledRun): ShinkansenRunEstimate? = estimateStopTimes(run, run.delaySeconds)

    private fun stop(node: ShinkansenCorridorStation, arrival: Int?, departure: Int?, delay: Int) = ShinkansenStopEstimate(
        stationID = node.id, region = node.region,
        scheduledArrivalSeconds = arrival, scheduledDepartureSeconds = departure,
        expectedArrivalSeconds = arrival?.plus(delay), expectedDepartureSeconds = departure?.plus(delay),
    )

    // The board

    /**
     * The board of [stationID] for trains running [direction] at [nowSeconds]:
     * the runs that leave the station (a run ending here is not a departure),
     * not those gone for more than [DEPARTED_GRACE_SECONDS], soonest expected
     * first (the train number, then the class, breaking ties), at most [limit]
     * rows.
     */
    fun buildDepartureBoard(
        stationID: String,
        direction: ShinkansenDirection,
        nowSeconds: Int,
        runs: List<ShinkansenScheduledRun>,
        limit: Int,
        language: ShinkansenBoardLanguage,
    ): List<ShinkansenBoardRow> {
        if (limit <= 0 || ShinkansenCorridor.node(stationID) == null) return emptyList()
        val candidates = mutableListOf<Pair<ShinkansenRunEstimate, Int>>()
        for (run in runs) {
            if (run.direction != direction) continue
            val estimate = estimateStopTimes(run) ?: continue
            val at = estimate.stops.indexOfFirst { it.stationID == stationID }
            if (at < 0) continue
            val expected = estimate.stops[at].expectedDepartureSeconds ?: continue
            if (nowSeconds > expected + DEPARTED_GRACE_SECONDS) continue
            candidates += estimate to at
        }
        val ordered = candidates.sortedWith(
            compareBy<Pair<ShinkansenRunEstimate, Int>>(
                { it.first.stops[it.second].expectedDepartureSeconds ?: 0 },
                { it.first.run.trainNumber },
                { it.first.run.serviceClass.order },
            ),
        )
        return ordered.take(limit).map { row(it.first, it.second, nowSeconds, language) }
    }

    /** A departure's "HH:MM", whole minutes late and status. */
    data class Departure(val hhmm: String, val delayMinutes: Int, val status: ShinkansenBoardStatus)

    /**
     * Also used on iOS for a live station call (decision 1628), whose timetable
     * already gives the exact seconds, including dwell and short turns.
     */
    fun departure(scheduled: Int, expected: Int, nowSeconds: Int): Departure {
        val delayMinutes = maxOf(0, expected - scheduled) / 60
        val status = when {
            nowSeconds > expected -> ShinkansenBoardStatus.Departed
            expected - nowSeconds <= DEPARTING_WINDOW_SECONDS -> ShinkansenBoardStatus.Departing
            delayMinutes > 0 -> ShinkansenBoardStatus.Delayed(delayMinutes)
            else -> ShinkansenBoardStatus.OnTime
        }
        return Departure(hhmm(scheduled), delayMinutes, status)
    }

    private fun row(
        estimate: ShinkansenRunEstimate,
        index: Int,
        nowSeconds: Int,
        language: ShinkansenBoardLanguage,
    ): ShinkansenBoardRow {
        val run = estimate.run
        val here = estimate.stops[index]
        val scheduled = here.scheduledDepartureSeconds ?: 0
        val expected = here.expectedDepartureSeconds ?: scheduled
        val departure = departure(scheduled, expected, nowSeconds)

        val through = if (run.direction == ShinkansenDirection.WESTBOUND) run.template.westThroughDestination else null
        val callingAt = estimate.stops.drop(index + 1).mapNotNull {
            ShinkansenCorridor.node(it.stationID)?.name?.text(language)
        }.toMutableList()
        if (through != null) callingAt += through.text(language)
        val lastName = estimate.stops.lastOrNull()?.let { ShinkansenCorridor.node(it.stationID) }?.name
        val destination = (through ?: lastName)?.text(language) ?: ""
        val regions = estimate.portalCrossings.filter { it.scheduledSeconds > scheduled }.map { it.toRegion }

        return ShinkansenBoardRow(
            language = language,
            serviceClass = run.serviceClass,
            trainNumber = run.trainNumber,
            serviceDisplayName = run.serviceClass.displayName(run.trainNumber, language),
            destinationDisplayName = destination,
            departureHHMM = departure.hhmm,
            scheduledDepartureSeconds = scheduled,
            expectedDepartureSeconds = expected,
            carCount = run.template.carCount,
            carCountDisplay = ShinkansenBoardLexicon.carCount(run.template.carCount, language),
            delayMinutes = departure.delayMinutes,
            status = departure.status,
            statusBadge = departure.status.badge(language),
            callingAtDisplayList = callingAt,
            crossesRegions = regions,
        )
    }

    /**
     * "06:05" for seconds from the start of service day 0; a time past midnight
     * wraps ("00:12"), a negative one counts back from midnight.
     */
    fun hhmm(seconds: Int): String {
        val minutes = ((seconds / 60) % 1_440 + 1_440) % 1_440
        return twoDigits(minutes / 60) + ":" + twoDigits(minutes % 60)
    }

    private fun twoDigits(value: Int): String = if (value < 10) "0$value" else "$value"

    // Language purity

    /** Kana: hiragana, katakana, their phonetic extensions and half-width katakana. Never in Traditional Chinese. */
    fun isKana(scalar: Int): Boolean =
        scalar in 0x3040..0x30FF || scalar in 0x31F0..0x31FF || scalar in 0xFF66..0xFF9F

    /** Japanese forms of characters Traditional Chinese writes otherwise (浜 for 濱, 号 for 號…). */
    val JAPANESE_ONLY_FORMS: Set<Int> = "浜横静豊戸姫広国徳関児発遅両号狭駅".codePoints().toArray().toSet()

    /** The Traditional forms of the same characters: a Chinese name copied into Japanese. */
    val TRADITIONAL_ONLY_FORMS: Set<Int> = "濱橫靜豐戶姬廣國德關兒發誤輛號狹準".codePoints().toArray().toSet()

    /**
     * What is wrong with [text] as [language], empty when nothing is: Japanese
     * has no Traditional-only forms and no Latin letters, Traditional Chinese
     * has no kana and no Japanese-only forms, English is printable ASCII.
     */
    fun languageProblems(text: String, language: ShinkansenBoardLanguage): List<String> {
        val problems = mutableListOf<String>()
        for (scalar in text.codePoints().toArray()) {
            val shown = String(Character.toChars(scalar))
            when (language) {
                ShinkansenBoardLanguage.JA -> if (scalar in TRADITIONAL_ONLY_FORMS) {
                    problems += "ja: Traditional Chinese form $shown in \"$text\""
                } else if (scalar in 'A'.code..'Z'.code || scalar in 'a'.code..'z'.code) {
                    problems += "ja: Latin letter $shown in \"$text\""
                }
                ShinkansenBoardLanguage.ZH_HANT -> if (isKana(scalar)) {
                    problems += "zh-Hant: kana $shown in \"$text\""
                } else if (scalar in JAPANESE_ONLY_FORMS) {
                    problems += "zh-Hant: Japanese form $shown in \"$text\""
                }
                ShinkansenBoardLanguage.EN -> if (scalar !in 0x20..0x7E) {
                    problems += "en: non-ASCII $shown in \"$text\""
                }
            }
        }
        return problems
    }

    /** What is wrong with every text of [row] as [language], empty when it is pure. */
    fun validateLanguagePurity(row: ShinkansenBoardRow, language: ShinkansenBoardLanguage): List<String> {
        val texts = listOf(row.serviceDisplayName, row.destinationDisplayName, row.departureHHMM, row.carCountDisplay, row.statusBadge) +
            row.callingAtDisplayList
        return texts.flatMap { languageProblems(it, language) }
    }
}
