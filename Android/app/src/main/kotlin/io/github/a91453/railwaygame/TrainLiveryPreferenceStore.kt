package io.github.a91453.railwaygame

import android.content.Context
import android.content.SharedPreferences
import java.util.Locale

/**
 * Decision 1732: the player's own choice of which train model a line's
 * trains are drawn with on the 3D map, kept on the device, never in a save.
 * GameCore and the save format know nothing of it; a save opened on another
 * device simply shows each line's automatic model ([TrainVariantResolver]).
 *
 * A line is found by its [lineKey]: its code when it has one, its name
 * otherwise, so the choice follows a line of the same code (or name) into
 * any save, as the automatic model does, and never a line's number.
 */
internal object TrainLiveryOverride {
    /** The key of [line] in an override map. */
    fun lineKey(line: LineSummary): String = lineKey(line.name, line.code)

    /** The key of a line of [name] and [code]: `code:` its code, else `name:` its name; blank for neither. */
    fun lineKey(name: String, code: String): String {
        val trimmedCode = code.trim()
        if (trimmedCode.isNotEmpty()) return "code:" + trimmedCode.lowercase(Locale.ROOT)
        val trimmedName = name.trim()
        return if (trimmedName.isEmpty()) "" else "name:$trimmedName"
    }

    /** A variant's stored name. */
    fun storageKey(variant: TrainModelVariant): String = when (variant) {
        TrainModelVariant.INTERCITY -> "intercity"
        TrainModelVariant.EXPRESS -> "express"
        TrainModelVariant.COMMUTER -> "commuter"
    }

    /** The variant of a stored name, `null` for one this build does not know. */
    fun parseVariant(raw: String): TrainModelVariant? = when (raw.trim().lowercase(Locale.ROOT)) {
        "intercity" -> TrainModelVariant.INTERCITY
        "express" -> TrainModelVariant.EXPRESS
        "commuter" -> TrainModelVariant.COMMUTER
        else -> null
    }

    /**
     * [overrides] as one string: a line per entry, `key=variant`, the keys
     * sorted so the same map always gives the same text, and `%`, `=`, a
     * newline and a carriage return in a key written as `%25`, `%3D`, `%0A`, `%0D`.
     * Blank keys are left out.
     */
    fun encode(overrides: Map<String, TrainModelVariant>): String =
        overrides.entries
            .filter { it.key.isNotBlank() }
            .sortedBy { it.key }
            .joinToString("\n") { escape(it.key) + "=" + storageKey(it.value) }

    /**
     * The map [encode] wrote. A line that is not `key=variant`, a bad escape,
     * a blank key or a variant this build does not know is skipped, so one
     * damaged entry never loses the others; a later line of the same key wins.
     */
    fun decode(raw: String?): Map<String, TrainModelVariant> {
        if (raw.isNullOrEmpty()) return emptyMap()
        val out = LinkedHashMap<String, TrainModelVariant>()
        for (entry in raw.split('\n')) {
            val line = entry.trimEnd('\r')
            val split = line.lastIndexOf('=')
            if (split <= 0) continue
            val key = unescape(line.substring(0, split)) ?: continue
            if (key.isBlank()) continue
            val variant = parseVariant(line.substring(split + 1)) ?: continue
            out[key] = variant
        }
        return out
    }

    private fun escape(key: String): String {
        val out = StringBuilder(key.length)
        for (ch in key) {
            when (ch) {
                '%' -> out.append("%25")
                '=' -> out.append("%3D")
                '\n' -> out.append("%0A")
                '\r' -> out.append("%0D")
                else -> out.append(ch)
            }
        }
        return out.toString()
    }

    private fun unescape(text: String): String? {
        val out = StringBuilder(text.length)
        var i = 0
        while (i < text.length) {
            val ch = text[i]
            if (ch != '%') {
                out.append(ch)
                i += 1
                continue
            }
            if (i + 3 > text.length) return null
            when (text.substring(i + 1, i + 3).uppercase(Locale.ROOT)) {
                "25" -> out.append('%')
                "3D" -> out.append('=')
                "0A" -> out.append('\n')
                "0D" -> out.append('\r')
                else -> return null
            }
            i += 3
        }
        return out.toString()
    }
}

/**
 * Decision 1732: where the player's train model choices ([TrainLiveryOverride])
 * are kept. [load] and [save] are the whole map; the rest are built on them.
 */
internal interface TrainLiveryPreferenceStore {
    /** Every line's chosen model, by [TrainLiveryOverride.lineKey]. */
    fun load(): Map<String, TrainModelVariant>

    /** Keeps [overrides] in place of what was kept. */
    fun save(overrides: Map<String, TrainModelVariant>)

    /** Chooses [variant] for [lineKey]; `null` gives the line back its automatic model. Returns the new map. */
    fun set(lineKey: String, variant: TrainModelVariant?): Map<String, TrainModelVariant> {
        val next = LinkedHashMap(load())
        if (variant == null || lineKey.isBlank()) next.remove(lineKey) else next[lineKey] = variant
        save(next)
        return next
    }

    /** Gives [lineKey] back its automatic model. Returns the new map. */
    fun clear(lineKey: String): Map<String, TrainModelVariant> = set(lineKey, null)

    /** Gives every line back its automatic model. */
    fun reset() = save(emptyMap())
}

/** A [TrainLiveryPreferenceStore] that keeps the encoded text in memory: for tests and previews. */
internal class InMemoryTrainLiveryPreferenceStore(initial: String? = null) : TrainLiveryPreferenceStore {
    /** The text a device would keep ([TrainLiveryOverride.encode]); `null` when nothing is kept. */
    var raw: String? = initial
        private set

    override fun load(): Map<String, TrainModelVariant> = TrainLiveryOverride.decode(raw)

    override fun save(overrides: Map<String, TrainModelVariant>) {
        val text = TrainLiveryOverride.encode(overrides)
        raw = text.ifEmpty { null }
    }
}

/** The device's [TrainLiveryPreferenceStore]: one string in its own SharedPreferences file. */
internal class SharedPreferencesTrainLiveryPreferenceStore(context: Context) : TrainLiveryPreferenceStore {
    private val prefs: SharedPreferences =
        context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    override fun load(): Map<String, TrainModelVariant> = TrainLiveryOverride.decode(prefs.getString(KEY_OVERRIDES, null))

    override fun save(overrides: Map<String, TrainModelVariant>) {
        val text = TrainLiveryOverride.encode(overrides)
        val editor = prefs.edit()
        if (text.isEmpty()) editor.remove(KEY_OVERRIDES) else editor.putString(KEY_OVERRIDES, text)
        editor.apply()
    }

    private companion object {
        const val PREFS_NAME = "along_the_line_train_livery"
        const val KEY_OVERRIDES = "train_livery_overrides"
    }
}
