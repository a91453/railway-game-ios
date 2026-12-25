package io.github.a91453.railwaygame

/*
 * Decision 2101: Android 1:1 port of iOS decision 1575
 * (`Sources/GamePresentation/NagoyaWave2NetworkGaugeEngine.swift`): the
 * deterministic rules over [NagoyaWave2NetworkGaugeSpec]'s tables.
 *
 * - Line codes: `operator:code`; the Nagoya Municipal Subway's class is read
 *   from its code (H, M, E: 1,435 mm on a 600 V third rail; S, T, K: 1,067 mm
 *   under a 1,500 V wire), never from the operator alone.
 * - Dispatch: a train may run on a line only when four things agree: gauge,
 *   traction (volts and how the current is collected; fuel burnt on board is
 *   refused in a subway tunnel; an electric train is refused where there is no
 *   wire), the car width against the line's structure gauge, and the formation
 *   against both the line and the train.
 * - Through running: every pair of consecutive lines must meet at a junction of
 *   the table, and every line must take the train.
 * - Twelve scenarios, sixteen standard cases and a 64-bit FNV-1a digest of the
 *   canonical text, pinned to the same value as iOS and
 *   `nagoya_wave2_network_gauge_audit.py --check`.
 *
 * Integers only, no shared state: the same inputs give the same results on
 * every platform.
 */

/** A line id split into its operator and its code. */
internal data class NagoyaWave2LineCode(
    val operatorKey: String,
    val code: String,
) {
    companion object {
        /** `operator:code`, or `null` when the id is not of that form. */
        fun parse(lineID: String): NagoyaWave2LineCode? {
            val parts = lineID.split(':')
            if (parts.size != 2 || parts[0].isEmpty() || parts[1].isEmpty()) return null
            return NagoyaWave2LineCode(operatorKey = parts[0], code = parts[1])
        }
    }
}

/** One reason a train may not run on a line. */
internal sealed interface NagoyaWave2DispatchBlocker {
    val code: String

    data class Gauge(val trainMm: Int, val lineMm: Int) : NagoyaWave2DispatchBlocker {
        override val code = "gauge"
    }

    /** Fuel burnt on board in a subway tunnel. */
    data object CombustionInSubway : NagoyaWave2DispatchBlocker {
        override val code = "traction:combustion"
    }

    /** An electric train where there is no wire. */
    data object NoWire : NagoyaWave2DispatchBlocker {
        override val code = "traction:noWire"
    }

    data class Volts(val train: Int, val line: Int) : NagoyaWave2DispatchBlocker {
        override val code = "traction:volts"
    }

    data class Collection(val train: NagoyaWave2Collection, val line: NagoyaWave2Collection) : NagoyaWave2DispatchBlocker {
        override val code = "traction:collection"
    }

    /** The car is wider than the structure gauge by this many millimetres. */
    data class Width(val overMm: Int) : NagoyaWave2DispatchBlocker {
        override val code get() = "width:$overMm"
    }

    data class FormationNotOnLine(val cars: Int) : NagoyaWave2DispatchBlocker {
        override val code get() = "formationLine:$cars"
    }

    data class FormationNotBuilt(val cars: Int) : NagoyaWave2DispatchBlocker {
        override val code get() = "formationTrain:$cars"
    }
}

/** One reason a route is refused, with the line it is on where it has one. */
internal sealed interface NagoyaWave2RouteBlocker {
    val code: String

    data class OnLine(val lineID: String, val blocker: NagoyaWave2DispatchBlocker) : NagoyaWave2RouteBlocker {
        override val code get() = "$lineID/${blocker.code}"
    }

    data class NoJunction(val from: String, val to: String) : NagoyaWave2RouteBlocker {
        override val code get() = "junction:$from~$to"
    }

    data class UnknownLine(val lineID: String) : NagoyaWave2RouteBlocker {
        override val code get() = "unknownLine:$lineID"
    }

    data class UnknownTrain(val key: String) : NagoyaWave2RouteBlocker {
        override val code get() = "unknownTrain:$key"
    }

    data object NoLegs : NagoyaWave2RouteBlocker {
        override val code = "noLegs"
    }
}

/** The engine's answer for a route. */
internal data class NagoyaWave2DispatchVerdict(
    val blockers: List<NagoyaWave2RouteBlocker>,
) {
    val accepted: Boolean get() = blockers.isEmpty()

    /** `accepted`, or `rejected:` and the blockers' codes joined by `;`. */
    val code: String
        get() = if (accepted) "accepted" else "rejected:" + blockers.joinToString(";") { it.code }
}

/** One scenario's id and the verdict the engine gives it. */
internal data class NagoyaWave2ScenarioVerdict(
    val id: String,
    val verdict: NagoyaWave2DispatchVerdict,
)

/** One standard case: a value computed from the tables. */
internal data class NagoyaWave2StandardCase(
    val id: String,
    val value: Int,
)

/** Decision 1575 / 2101: the rules. */
internal object NagoyaWave2NetworkGaugeEngine {
    /** The canonical text's FNV-1a 64; iOS and the audit pin the same value. */
    const val CANONICAL_DIGEST: ULong = 0xD8CC_3142_00AC_3303uL

    // Line codes, gauge and supply

    /** The subway's class for a line code, `null` for a code it does not run. */
    fun subwayTraction(code: String): NagoyaWave2TractionClass? =
        NagoyaWave2NetworkGaugeSpec.subwayCodeTraction[code]

    /** Every line this decision knows, Wave 2 first, as the dispatch check reads them. */
    val envelopes: List<NagoyaWave2LineEnvelope>
        get() = NagoyaWave2NetworkGaugeSpec.lines.map { it.envelope } +
            NagoyaWave2NetworkGaugeSpec.neighbours.map { it.envelope }

    fun envelope(lineID: String): NagoyaWave2LineEnvelope? = envelopes.firstOrNull { it.id == lineID }

    fun train(key: String): NagoyaWave2RollingStock? =
        NagoyaWave2NetworkGaugeSpec.rollingStock.firstOrNull { it.key == key }

    /** A line's class: for the subway, by its code; otherwise from the tables. */
    fun traction(lineID: String): NagoyaWave2TractionClass? {
        val parsed = NagoyaWave2LineCode.parse(lineID) ?: return null
        if (parsed.operatorKey == NagoyaWave2NetworkGaugeSpec.SUBWAY_OPERATOR) {
            return subwayTraction(parsed.code)
        }
        return envelope(lineID)?.traction
    }

    /** The gauges an operator's known lines use, smallest first. */
    fun gauges(operatorKey: String): List<Int> {
        val found = envelopes.mapNotNull { item ->
            val parsed = NagoyaWave2LineCode.parse(item.id) ?: return@mapNotNull null
            if (parsed.operatorKey != operatorKey) return@mapNotNull null
            item.traction.gaugeMm
        }
        return found.toSet().sorted()
    }

    // Integer arithmetic

    /** The headway in tenths of a minute, 600 / tph rounded half up. */
    fun headwayTenthMin(tph: Int): Int {
        require(tph > 0) { "a headway needs at least one train an hour" }
        return ((1_200L + tph.toLong()) / (2L * tph.toLong())).toInt()
    }

    /** Average distance between stations in metres, rounded down. */
    fun averageSpacingMetres(lengthTenthKm: Int, stations: Int): Int {
        require(stations > 1) { "a spacing needs two stations" }
        return (lengthTenthKm.toLong() * 100L / (stations.toLong() - 1L)).toInt()
    }

    // Dispatch

    /** Everything that keeps [train] in a formation of [cars] off [line]; empty when it may run there. */
    fun dispatchBlockers(
        train: NagoyaWave2RollingStock,
        line: NagoyaWave2LineEnvelope,
        cars: Int,
    ): List<NagoyaWave2DispatchBlocker> {
        val found = ArrayList<NagoyaWave2DispatchBlocker>()
        val traction = line.traction
        if (train.gaugeMm != traction.gaugeMm) {
            found.add(NagoyaWave2DispatchBlocker.Gauge(trainMm = train.gaugeMm, lineMm = traction.gaugeMm))
        }
        if (train.propulsion.burnsFuel) {
            if (line.combustionBan) found.add(NagoyaWave2DispatchBlocker.CombustionInSubway)
        } else if (traction.collection == NagoyaWave2Collection.NONE) {
            found.add(NagoyaWave2DispatchBlocker.NoWire)
        } else {
            if (train.propulsion.volts != traction.volts) {
                found.add(NagoyaWave2DispatchBlocker.Volts(train = train.propulsion.volts, line = traction.volts))
            }
            if (train.propulsion.collection != traction.collection) {
                found.add(NagoyaWave2DispatchBlocker.Collection(train = train.propulsion.collection, line = traction.collection))
            }
        }
        if (train.widthMm > line.maxCarWidthMm) {
            found.add(NagoyaWave2DispatchBlocker.Width(overMm = train.widthMm - line.maxCarWidthMm))
        }
        if (cars !in line.allowedCars) found.add(NagoyaWave2DispatchBlocker.FormationNotOnLine(cars = cars))
        if (cars !in train.formations) found.add(NagoyaWave2DispatchBlocker.FormationNotBuilt(cars = cars))
        return found
    }

    fun hasJunction(first: String, second: String): Boolean =
        NagoyaWave2NetworkGaugeSpec.junctions.any { it.joins(first, second) }

    /** The verdict for a train of [trainKey] in [cars] cars over [legs], in order. */
    fun throughVerdict(legs: List<String>, trainKey: String, cars: Int): NagoyaWave2DispatchVerdict {
        val found = ArrayList<NagoyaWave2RouteBlocker>()
        val stock = train(trainKey)
        if (stock == null) found.add(NagoyaWave2RouteBlocker.UnknownTrain(trainKey))
        for ((index, leg) in legs.withIndex()) {
            if (index > 0 && !hasJunction(legs[index - 1], leg)) {
                found.add(NagoyaWave2RouteBlocker.NoJunction(from = legs[index - 1], to = leg))
            }
            val line = envelope(leg)
            if (line == null) {
                found.add(NagoyaWave2RouteBlocker.UnknownLine(leg))
                continue
            }
            if (stock != null) {
                found.addAll(dispatchBlockers(stock, line, cars).map { NagoyaWave2RouteBlocker.OnLine(leg, it) })
            }
        }
        if (legs.isEmpty()) found.add(NagoyaWave2RouteBlocker.NoLegs)
        return NagoyaWave2DispatchVerdict(blockers = found)
    }

    /** Each scenario's id and the verdict the engine gives it. */
    fun scenarioVerdicts(): List<NagoyaWave2ScenarioVerdict> =
        NagoyaWave2NetworkGaugeSpec.scenarios.map { scenario ->
            NagoyaWave2ScenarioVerdict(
                id = scenario.id,
                verdict = throughVerdict(legs = scenario.legs, trainKey = scenario.trainKey, cars = scenario.cars),
            )
        }

    // Standard cases

    private fun line(id: String): NagoyaWave2Line =
        NagoyaWave2NetworkGaugeSpec.lines.firstOrNull { it.id == id }
            ?: error("decision 1575 has no line $id")

    private fun stock(key: String): NagoyaWave2RollingStock =
        train(key) ?: error("decision 1575 has no train $key")

    /** The sixteen standard cases, computed from the tables. */
    fun standardCases(): List<NagoyaWave2StandardCase> {
        val s = line("nagoyasubway:S")
        val t = line("nagoyasubway:T")
        val k = line("nagoyasubway:K")
        val nh = line("meitetsu:NH")
        val iy = line("meitetsu:IY")
        val cj = line("jrcentral:CJ")
        val cg = line("jrcentral:CG")
        val s6000 = stock("nagoyasubway-6000")
        val n3000 = stock("nagoyasubway-n3000")
        val jr313 = stock("jrcentral-313")
        val sOffpeak = s.offpeakTph ?: 0
        val sStations = s.stationCount ?: 0
        val tStations = t.stationCount ?: 0
        val sCars = s.peak[0].cars ?: 0
        val n3000Length = n3000.lengthMm ?: 0
        return listOf(
            NagoyaWave2StandardCase("sPeakHeadwayTenthMin", headwayTenthMin(s.peak[0].tph)),
            NagoyaWave2StandardCase("tPeakHeadwayTenthMin", headwayTenthMin(t.peak[0].tph)),
            NagoyaWave2StandardCase("kPeakHeadwayTenthMin", headwayTenthMin(k.peak[0].tph)),
            NagoyaWave2StandardCase("sOffpeakHeadwayTenthMin", headwayTenthMin(sOffpeak)),
            NagoyaWave2StandardCase("nhEastPeakHeadwayTenthMin", headwayTenthMin(nh.peak[0].tph)),
            NagoyaWave2StandardCase("nhWestPeakHeadwayTenthMin", headwayTenthMin(nh.peak[1].tph)),
            NagoyaWave2StandardCase("iyPeakHeadwayTenthMin", headwayTenthMin(iy.peak[0].tph)),
            NagoyaWave2StandardCase("cjPeakHeadwayTenthMin", headwayTenthMin(cj.peak[0].tph)),
            NagoyaWave2StandardCase("cgLocalHeadwayTenthMin", headwayTenthMin(cg.peak[0].tph)),
            NagoyaWave2StandardCase("jr313SubwayOverrunMm", jr313.widthMm - t.maxCarWidthMm),
            NagoyaWave2StandardCase("subway6000MarginMm", s.maxCarWidthMm - s6000.widthMm),
            NagoyaWave2StandardCase("sAverageSpacingM", averageSpacingMetres(s.lengthTenthKm, sStations)),
            NagoyaWave2StandardCase("tAverageSpacingM", averageSpacingMetres(t.lengthTenthKm, tStations)),
            NagoyaWave2StandardCase("sPeakCarsPerHour", s.peak[0].tph * sCars),
            NagoyaWave2StandardCase("tConsistLengthMm", n3000Length * t.allowedCars[0]),
            NagoyaWave2StandardCase("wave2RouteTenthKm", NagoyaWave2NetworkGaugeSpec.lines.sumOf { it.lengthTenthKm }),
        )
    }

    /** What each standard case must give. */
    val expectedStandardCases: List<NagoyaWave2StandardCase> = listOf(
        NagoyaWave2StandardCase("sPeakHeadwayTenthMin", 46),
        NagoyaWave2StandardCase("tPeakHeadwayTenthMin", 46),
        NagoyaWave2StandardCase("kPeakHeadwayTenthMin", 86),
        NagoyaWave2StandardCase("sOffpeakHeadwayTenthMin", 100),
        NagoyaWave2StandardCase("nhEastPeakHeadwayTenthMin", 18),
        NagoyaWave2StandardCase("nhWestPeakHeadwayTenthMin", 21),
        NagoyaWave2StandardCase("iyPeakHeadwayTenthMin", 55),
        NagoyaWave2StandardCase("cjPeakHeadwayTenthMin", 86),
        NagoyaWave2StandardCase("cgLocalHeadwayTenthMin", 300),
        NagoyaWave2StandardCase("jr313SubwayOverrunMm", 228),
        NagoyaWave2StandardCase("subway6000MarginMm", 4),
        NagoyaWave2StandardCase("sAverageSpacingM", 955),
        NagoyaWave2StandardCase("tAverageSpacingM", 1_073),
        NagoyaWave2StandardCase("sPeakCarsPerHour", 65),
        NagoyaWave2StandardCase("tConsistLengthMm", 120_000),
        NagoyaWave2StandardCase("wave2RouteTenthKm", 4_160),
    )

    // Canonical text and digest

    private fun optional(value: Int?): String = value?.toString() ?: "-"

    private fun list(values: List<Int>): String = values.joinToString(",")

    private fun flag(value: Boolean): String = if (value) "1" else "0"

    /** The canonical text, one row a line, matching iOS and the audit's `canonical_lines`. */
    fun canonicalLines(): List<String> {
        val spec = NagoyaWave2NetworkGaugeSpec
        val out = ArrayList<String>()
        out.add("decision|${spec.DECISION}|${spec.TASK}")
        for (item in spec.lines) {
            val peak = item.peak.joinToString(",") { segment -> "${segment.label}:${segment.tph}:${optional(segment.cars)}" }
            out.add(
                listOf(
                    "line", item.id, item.traction.rawValue, item.traction.gaugeMm.toString(),
                    item.traction.volts.toString(), item.lengthTenthKm.toString(), optional(item.stationCount),
                    peak, optional(item.offpeakTph), optional(item.maxKmh), item.maxCarWidthMm.toString(),
                    list(item.allowedCars), flag(item.combustionBan),
                ).joinToString("|"),
            )
        }
        for (item in spec.neighbours) {
            out.add(
                listOf(
                    "neighbour", item.id, item.traction.rawValue, item.maxCarWidthMm.toString(),
                    list(item.allowedCars), flag(item.combustionBan),
                ).joinToString("|"),
            )
        }
        for (item in spec.rollingStock) {
            out.add(
                listOf(
                    "train", item.key, item.gaugeMm.toString(), item.propulsion.rawValue, optional(item.lengthMm),
                    item.widthMm.toString(), optional(item.heightMm), optional(item.doors),
                    list(item.formations), optional(item.pantographs),
                ).joinToString("|"),
            )
        }
        for (item in spec.junctions) {
            out.add(listOf("junction", item.station, item.lineA, item.lineB).joinToString("|"))
        }
        out.add("constant|hidaDailyRoundTrips|${spec.HIDA_DAILY_ROUND_TRIPS}")
        for (code in spec.subwayCodeTraction.keys.sorted()) {
            val traction = spec.subwayCodeTraction[code]
            if (traction != null) {
                out.add("subwayCode|$code|${traction.rawValue}")
            }
        }
        for (row in scenarioVerdicts()) {
            out.add("scenario|${row.id}|${row.verdict.code}")
        }
        for (item in standardCases()) {
            out.add("case|${item.id}|${item.value}")
        }
        for (item in spec.facts) {
            out.add("fact|${item.key}|${item.evidence.rawValue}")
        }
        return out
    }

    /** FNV-1a 64 over UTF-8 bytes. */
    fun fnv1a64(text: String): ULong {
        var value: ULong = 0xCBF2_9CE4_8422_2325uL
        for (byte in text.encodeToByteArray()) {
            value = value xor byte.toUByte().toULong()
            value *= 0x0000_0100_0000_01B3uL
        }
        return value
    }

    /** The digest of the canonical text. */
    fun digest(): ULong = fnv1a64(canonicalLines().joinToString("\n"))

    /** The digest as sixteen upper-case hex digits. */
    fun hex(value: ULong): String = value.toString(16).uppercase().padStart(16, '0')
}
