package io.github.a91453.railwaygame

/**
 * Decision 1734: the train look picker over the choices of
 * decision 1732 ([TrainLiveryPreferenceStore]), since decision 1842 on each
 * line's own page. Pure Kotlin: which lines have one, what each shows as its automatic model, and the map a choice gives.
 * The screens pass [TrainLiveryChoice] (public); the store and the 3D map keep
 * [TrainModelVariant] (internal), turned one into the other here.
 */

/** A choice in the picker: automatic, or one of the three train models. */
enum class TrainLiveryChoice {
    AUTO, INTERCITY, EXPRESS, COMMUTER;

    internal val variant: TrainModelVariant?
        get() = when (this) {
            AUTO -> null
            INTERCITY -> TrainModelVariant.INTERCITY
            EXPRESS -> TrainModelVariant.EXPRESS
            COMMUTER -> TrainModelVariant.COMMUTER
        }

    companion object {
        internal fun of(variant: TrainModelVariant?): TrainLiveryChoice = when (variant) {
            null -> AUTO
            TrainModelVariant.INTERCITY -> INTERCITY
            TrainModelVariant.EXPRESS -> EXPRESS
            TrainModelVariant.COMMUTER -> COMMUTER
        }
    }
}

/** One line of the picker. */
data class TrainLiveryPickerRow(
    /** [TrainLiveryOverride.lineKey]: never blank. */
    val lineKey: String,
    val name: String,
    val code: String,
    val colorRgb: Int,
    /**
     * The model the line gets with no choice ([TrainVariantResolver.fromLine]);
     * [TrainLiveryChoice.AUTO] when it depends on each train's length.
     */
    val automatic: TrainLiveryChoice,
    /** The player's choice, [TrainLiveryChoice.AUTO] for none. */
    val chosen: TrainLiveryChoice,
)

object TrainLiveryPicker {
    /** The choices offered for every line, in order. */
    val OPTIONS: List<TrainLiveryChoice> = TrainLiveryChoice.entries

    /**
     * A row for each of [lines] that has a key (a code or a name), the first
     * of lines sharing a key (one choice covers them all), in the lines' order.
     */
    fun rows(lines: List<LineSummary>, choices: Map<String, TrainLiveryChoice>): List<TrainLiveryPickerRow> {
        val seen = HashSet<String>()
        val out = ArrayList<TrainLiveryPickerRow>(lines.size)
        for (line in lines) {
            val key = TrainLiveryOverride.lineKey(line)
            if (key.isEmpty() || !seen.add(key)) continue
            row(line, choices)?.let(out::add)
        }
        return out
    }

    /** Decision 1842: [line]'s own row, for its page; `null` for a line with neither code nor name to keep a choice under. */
    fun row(line: LineSummary, choices: Map<String, TrainLiveryChoice>): TrainLiveryPickerRow? {
        val key = TrainLiveryOverride.lineKey(line)
        if (key.isEmpty()) return null
        return TrainLiveryPickerRow(
            lineKey = key,
            name = line.name.trim().ifEmpty { line.code.trim() },
            code = line.code.trim(),
            colorRgb = line.colorRgb,
            automatic = TrainLiveryChoice.of(TrainVariantResolver.fromLine(line)),
            chosen = choices[key] ?: TrainLiveryChoice.AUTO,
        )
    }

    /** The store's map as the screens' choices. */
    internal fun choicesOf(overrides: Map<String, TrainModelVariant>): Map<String, TrainLiveryChoice> =
        overrides.mapValues { TrainLiveryChoice.of(it.value) }

    /** The screens' choices as the store's (and the 3D map's) map; [TrainLiveryChoice.AUTO] is left out. */
    internal fun overridesOf(choices: Map<String, TrainLiveryChoice>): Map<String, TrainModelVariant> {
        val out = LinkedHashMap<String, TrainModelVariant>()
        for ((key, choice) in choices) {
            val variant = choice.variant ?: continue
            if (key.isNotBlank()) out[key] = variant
        }
        return out
    }

    /**
     * Keeps [choice] for [lineKey] in [store] and returns the new overrides;
     * [TrainLiveryChoice.AUTO] gives the line back its automatic model. A
     * blank key changes nothing.
     */
    internal fun choose(
        store: TrainLiveryPreferenceStore,
        lineKey: String,
        choice: TrainLiveryChoice,
    ): Map<String, TrainModelVariant> =
        if (lineKey.isBlank()) store.load() else store.set(lineKey, choice.variant)

    /** Gives every line back its automatic model and returns the (empty) overrides. */
    internal fun reset(store: TrainLiveryPreferenceStore): Map<String, TrainModelVariant> {
        store.reset()
        return store.load()
    }

    /** Whether any line has a choice, so "Restore defaults" has something to do. */
    fun hasChoices(choices: Map<String, TrainLiveryChoice>): Boolean = choices.values.any { it != TrainLiveryChoice.AUTO }
}
