package io.github.a91453.railwaygame

import java.util.Locale

/**
 * Decision 1719: which of the 3D map's train models ([TrainModelVariant]) a
 * live train is drawn with, from what GameCore says of the train and its
 * line, never from the train's number. Plain Kotlin, so it is tested without
 * a device.
 *
 * In order, the first that applies:
 * 1. a high-speed or freight line ([LineSummary.isHighSpeed],
 *    [LineSummary.isFreight]): [TrainModelVariant.INTERCITY];
 * 2. the line's name or code names a high-speed, TRA, Shinkansen,
 *    limited-express or long-distance service: [TrainModelVariant.INTERCITY];
 * 3. it names a stopping service (local, commuter, 普通, 各停, 區間):
 *    [TrainModelVariant.COMMUTER] (so the Airport MRT's commuter trains keep
 *    the commuter model);
 * 4. it names an airport, express or rapid service: [TrainModelVariant.EXPRESS];
 * 5. it names a metro, subway, light rail or tram: [TrainModelVariant.COMMUTER];
 * 6. nothing is known of the line, or its name says none of these: a train
 *    of [INTERCITY_MIN_CARS] cars or more is [TrainModelVariant.INTERCITY],
 *    any other [TrainModelVariant.COMMUTER].
 *
 * When the chosen model did not load, [withAvailable] gives the nearest one
 * that did.
 *
 * Decision 1732: before all of these, the player's own choice for the line
 * ([TrainLiveryOverride], kept outside the save), passed as `liveryOverrides`
 * by [TrainLiveryOverride.lineKey]; an empty map (the default) changes nothing.
 */
internal object TrainVariantResolver {
    /** A train this long or longer, on a line that says nothing of its kind, is drawn as an intercity train. */
    const val INTERCITY_MIN_CARS = 10

    private val INTERCITY_SCRIPT = listOf(
        "高鐵", "高速鐵路", "新幹線", "台鐵", "臺鐵", "自強", "莒光", "普悠瑪", "太魯閣",
        "特急", "特快", "城際", "長途", "縱貫", "寝台", "夜行",
    )
    private val INTERCITY_WORDS = listOf(
        "thsr", "hsr", "tra", "shinkansen", "high speed", "intercity", "inter city",
        "limited express", "long distance", "tze chiang", "puyuma", "taroko",
    )
    private val STOPPING_SCRIPT = listOf("普通", "各停", "各駅停車", "區間", "区間")
    private val STOPPING_WORDS = listOf("local", "commuter", "all stops")
    private val EXPRESS_SCRIPT = listOf("機場", "机场", "空港", "快速", "急行", "快車", "直達", "快線")
    private val EXPRESS_WORDS = listOf("airport", "express", "rapid", "skyliner")
    private val METRO_SCRIPT = listOf(
        "捷運", "地下鐵", "地下鉄", "地铁", "メトロ", "輕軌", "轻轨", "路面電車", "環狀", "文湖",
    )
    private val METRO_WORDS = listOf(
        "mrt", "metro", "subway", "lrt", "light rail", "tram", "u bahn", "underground",
    )

    /**
     * What a line's own flags, name and code say, `null` when they say
     * nothing (steps 1–5 of the type's rules).
     */
    fun fromLine(
        name: String,
        code: String,
        isHighSpeed: Boolean = false,
        isFreight: Boolean = false,
    ): TrainModelVariant? {
        if (isHighSpeed || isFreight) return TrainModelVariant.INTERCITY
        val text = "$name $code".lowercase(Locale.ROOT)
        if (text.isBlank()) return null
        val words = wordsOf(text)
        return when {
            names(text, words, INTERCITY_SCRIPT, INTERCITY_WORDS) -> TrainModelVariant.INTERCITY
            names(text, words, STOPPING_SCRIPT, STOPPING_WORDS) -> TrainModelVariant.COMMUTER
            names(text, words, EXPRESS_SCRIPT, EXPRESS_WORDS) -> TrainModelVariant.EXPRESS
            names(text, words, METRO_SCRIPT, METRO_WORDS) -> TrainModelVariant.COMMUTER
            else -> null
        }
    }

    /** [fromLine] for [line], `null` for no line. */
    fun fromLine(line: LineSummary?): TrainModelVariant? =
        line?.let { fromLine(it.name, it.code, it.isHighSpeed, it.isFreight) }

    /** Whether a line called [name], [code] says one of [script] anywhere or one of [latin] as a whole word (decision 1972, for its sound). */
    fun mentions(name: String, code: String, script: List<String>, latin: List<String>): Boolean {
        val text = "$name $code".lowercase(Locale.ROOT)
        return names(text, wordsOf(text), script, latin)
    }

    /** Step 3's words: a stopping service. */
    fun isStopping(name: String, code: String): Boolean = mentions(name, code, STOPPING_SCRIPT, STOPPING_WORDS)

    /** Step 5's words: a metro, subway, light rail or tram. */
    fun isMetro(name: String, code: String): Boolean = mentions(name, code, METRO_SCRIPT, METRO_WORDS)

    /** Step 6: by the train's length alone; 0 or fewer cars (not known) is the commuter model. */
    fun fromCars(cars: Int): TrainModelVariant =
        if (cars >= INTERCITY_MIN_CARS) TrainModelVariant.INTERCITY else TrainModelVariant.COMMUTER

    /**
     * The model a train of [cars] cars on [line] (`null`: no line known) is
     * drawn with: the player's choice for the line in [liveryOverrides] first.
     */
    fun resolve(
        line: LineSummary?,
        cars: Int,
        liveryOverrides: Map<String, TrainModelVariant> = emptyMap(),
    ): TrainModelVariant =
        line?.let { overrideOf(TrainLiveryOverride.lineKey(it), liveryOverrides) }
            ?: fromLine(line) ?: fromCars(cars)

    /** [resolve] from a line's name, code and flags. */
    fun resolve(
        name: String,
        code: String,
        isHighSpeed: Boolean,
        isFreight: Boolean,
        cars: Int,
        liveryOverrides: Map<String, TrainModelVariant> = emptyMap(),
    ): TrainModelVariant =
        overrideOf(TrainLiveryOverride.lineKey(name, code), liveryOverrides)
            ?: fromLine(name, code, isHighSpeed, isFreight) ?: fromCars(cars)

    /** The player's choice for [lineKey] in [liveryOverrides], `null` for none (or a blank key). */
    fun overrideOf(lineKey: String, liveryOverrides: Map<String, TrainModelVariant>): TrainModelVariant? =
        if (lineKey.isEmpty() || liveryOverrides.isEmpty()) null else liveryOverrides[lineKey]

    /**
     * Decision 1732: the model actually drawn when the player chose
     * [chosen] (`null`: no choice) and the automatic answer is [automatic].
     * The choice when its model loaded; otherwise [withAvailable] of the
     * automatic answer, as if no choice had been made.
     */
    fun withOverride(
        chosen: TrainModelVariant?,
        automatic: TrainModelVariant,
        available: BooleanArray,
    ): TrainModelVariant {
        if (chosen != null && available.getOrElse(chosen.ordinal) { false }) return chosen
        return withAvailable(automatic, available)
    }

    /**
     * [preferred], or when its model did not load ([available] by
     * [TrainModelVariant.ordinal]), the nearest that did: an intercity
     * train as the express, then the commuter; an express as the commuter,
     * then the intercity; a commuter as the express, then the intercity.
     * [preferred] when none loaded (it is then not drawn).
     */
    fun withAvailable(preferred: TrainModelVariant, available: BooleanArray): TrainModelVariant {
        for (candidate in fallbackOrder(preferred)) {
            if (available.getOrElse(candidate.ordinal) { false }) return candidate
        }
        return preferred
    }

    /** The order [withAvailable] tries, [preferred] first. */
    fun fallbackOrder(preferred: TrainModelVariant): List<TrainModelVariant> = when (preferred) {
        TrainModelVariant.INTERCITY -> INTERCITY_ORDER
        TrainModelVariant.EXPRESS -> EXPRESS_ORDER
        TrainModelVariant.COMMUTER -> COMMUTER_ORDER
    }

    private val INTERCITY_ORDER =
        listOf(TrainModelVariant.INTERCITY, TrainModelVariant.EXPRESS, TrainModelVariant.COMMUTER)
    private val EXPRESS_ORDER =
        listOf(TrainModelVariant.EXPRESS, TrainModelVariant.COMMUTER, TrainModelVariant.INTERCITY)
    private val COMMUTER_ORDER =
        listOf(TrainModelVariant.COMMUTER, TrainModelVariant.EXPRESS, TrainModelVariant.INTERCITY)

    /** The text's Latin words, space-separated with a space at each end, so a word is found only whole. */
    private fun wordsOf(text: String): String {
        val out = StringBuilder(text.length + 2).append(' ')
        var gap = false
        for (ch in text) {
            if (ch in 'a'..'z' || ch in '0'..'9') {
                if (gap && out.length > 1) out.append(' ')
                out.append(ch)
                gap = false
            } else {
                gap = true
            }
        }
        return out.append(' ').toString()
    }

    private fun names(text: String, words: String, script: List<String>, latin: List<String>): Boolean =
        script.any { text.contains(it) } || latin.any { words.contains(" $it ") }
}

/**
 * Decision 1719: the 3D map's answer of [TrainVariantResolver] for each live
 * train, kept between frames: each line's own answer is worked out when the
 * line list changes, so a frame only looks a train's line up. The lists come
 * from the screen ([setLines], [setTrainLines]); the map's frame reads
 * [variantOf].
 */
internal class TrainVariantTable {
    @Volatile private var lines: List<LineSummary> = emptyList()
    @Volatile private var lineAnswers: Array<TrainModelVariant?> = emptyArray()
    @Volatile private var lineKeys: Array<String?> = emptyArray()
    @Volatile private var trainLines: Map<Long, Int> = emptyMap()

    /** [GameSession.lines]: each line's answer, by its index. */
    fun setLines(next: List<LineSummary>) {
        val current = lines
        if (current.size == next.size && current.indices.all { sameKind(current[it], next[it]) }) {
            lines = next
            return
        }
        val size = (next.maxOfOrNull { it.index } ?: -1) + 1
        val answers = arrayOfNulls<TrainModelVariant>(size.coerceIn(0, MAX_LINE_INDEX))
        val keys = arrayOfNulls<String>(answers.size)
        for (line in next) {
            if (line.index in answers.indices) {
                answers[line.index] = TrainVariantResolver.fromLine(line)
                keys[line.index] = TrainLiveryOverride.lineKey(line)
            }
        }
        lines = next
        lineKeys = keys
        lineAnswers = answers
    }

    /** Decision 2464: the kind of model of each line whose trains wear a chosen appearance ([WornTrainModels.kindsByLine]). */
    private var wornKinds: Map<Int, Int> = emptyMap()

    fun setWornKinds(next: Map<Int, Int>) {
        wornKinds = next
    }

    /** The kind train [trainId] wears, -1 for its line's ordinary one ([variantOf]). */
    fun wornKindOf(trainId: Long, followed: TrainFollowState?): Int {
        val worn = wornKinds
        if (worn.isEmpty()) return -1
        return TrainLineBadgeResolver.lineIndexOf(trainId, followed, trainLines)?.let { worn[it] } ?: -1
    }

    /** [GameSession.trainLines]: which line each train runs on. */
    fun setTrainLines(next: Map<Long, Int>) {
        trainLines = next
    }

    /**
     * The model train [trainId] of [cars] cars is drawn with, among those
     * [available]; [followed] is the followed train's own state (its line is
     * read each tick, [TrainLineBadgeResolver.lineIndexOf]). Decision 1732:
     * the player's choice for the train's line in [liveryOverrides] comes
     * first when its model loaded ([TrainVariantResolver.withOverride]).
     */
    fun variantOf(
        trainId: Long,
        cars: Int,
        followed: TrainFollowState?,
        available: BooleanArray,
        liveryOverrides: Map<String, TrainModelVariant> = emptyMap(),
    ): TrainModelVariant {
        val lineIndex = TrainLineBadgeResolver.lineIndexOf(trainId, followed, trainLines)
        val answers = lineAnswers
        val fromLine = if (lineIndex != null && lineIndex in answers.indices) answers[lineIndex] else null
        val preferred = fromLine ?: TrainVariantResolver.fromCars(cars)
        if (liveryOverrides.isEmpty()) return TrainVariantResolver.withAvailable(preferred, available)
        val keys = lineKeys
        val key = if (lineIndex != null && lineIndex in keys.indices) keys[lineIndex] else null
        val chosen = key?.let { TrainVariantResolver.overrideOf(it, liveryOverrides) }
        return TrainVariantResolver.withOverride(chosen, preferred, available)
    }

    /**
     * Decision 1970: the most train [trainId] runs at, m/s, for how fast its
     * speed feels: 300 km/h on a high-speed line; `null` (not known) on any
     * other, as GameCore's interface does not say a train's own.
     */
    fun topSpeedOf(trainId: Long, followed: TrainFollowState?): Float? =
        if (lineOf(trainId, followed)?.isHighSpeed == true) SpeedSense3D.REFERENCE_TOP_SPEED else null

    /** Decision 1972: how train [trainId] of [cars] cars sounds, by its line ([TrainAcoustics.of]). */
    fun acousticsOf(trainId: Long, cars: Int, followed: TrainFollowState?): TrainAcoustics =
        TrainAcoustics.of(lineOf(trainId, followed), cars)

    private fun lineOf(trainId: Long, followed: TrainFollowState?): LineSummary? {
        val lineIndex = TrainLineBadgeResolver.lineIndexOf(trainId, followed, trainLines) ?: return null
        val current = lines
        return current.getOrNull(lineIndex)?.takeIf { it.index == lineIndex } ?: current.firstOrNull { it.index == lineIndex }
    }

    private fun sameKind(a: LineSummary, b: LineSummary): Boolean =
        a.index == b.index && a.name == b.name && a.code == b.code &&
            a.isHighSpeed == b.isHighSpeed && a.isFreight == b.isFreight

    private companion object {
        /** No line list is this long; a wrong index does not make a huge array. */
        const val MAX_LINE_INDEX = 1 shl 16
    }
}
