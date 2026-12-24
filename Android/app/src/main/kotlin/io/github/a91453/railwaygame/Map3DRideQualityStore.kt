package io.github.a91453.railwaygame

import android.content.Context
import android.content.SharedPreferences
import androidx.core.content.edit

/**
 * Decision 2009: where [Map3DRideAdaptiveQuality] keeps its step down, on the
 * device and never in the save: one line of text ([Map3DRideRecord.encode]).
 */
internal interface Map3DRideQualityStore {
    /** The text kept; `null` for none. */
    fun load(): String?

    /** Keeps [record] in place of what was kept; `null` keeps nothing. */
    fun save(record: String?)

    companion object {
        /** The same key as on iOS (decision 2001). */
        const val KEY = "map3DRideTier.v1"
    }
}

/** A [Map3DRideQualityStore] in memory: for tests and previews. */
internal class InMemoryMap3DRideQualityStore(initial: String? = null) : Map3DRideQualityStore {
    var raw: String? = initial
        private set

    override fun load(): String? = raw

    override fun save(record: String?) {
        raw = record
    }
}

/** The device's [Map3DRideQualityStore], in its own SharedPreferences file. */
internal class SharedPreferencesMap3DRideQualityStore(context: Context) : Map3DRideQualityStore {
    private val prefs: SharedPreferences =
        context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    override fun load(): String? = prefs.getString(Map3DRideQualityStore.KEY, null)

    /** A `null` value removes the key. */
    override fun save(record: String?) = prefs.edit { putString(Map3DRideQualityStore.KEY, record) }

    private companion object {
        const val PREFS_NAME = "along_the_line_ride_quality"
    }
}
