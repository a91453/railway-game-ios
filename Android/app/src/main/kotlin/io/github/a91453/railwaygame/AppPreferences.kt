package io.github.a91453.railwaygame

import android.content.Context
import android.content.SharedPreferences

/**
 * 3D Filament rendering performance tier persisted in [AppPreferencesStore]
 * and applied directly to `FilamentMap3D`.
 */
enum class RenderTier3D {
    AUTO,
    BALANCED,
    LOW_POWER,
}

fun themePreferenceToStorageKey(preference: ThemePreference): String = when (preference) {
    ThemePreference.SYSTEM -> "system"
    ThemePreference.LIGHT -> "light"
    ThemePreference.DARK -> "dark"
}

fun parseThemePreference(raw: String?): ThemePreference = when (raw?.trim()?.lowercase()) {
    "light" -> ThemePreference.LIGHT
    "dark" -> ThemePreference.DARK
    else -> ThemePreference.SYSTEM
}

fun renderTierToStorageKey(tier: RenderTier3D): String = when (tier) {
    RenderTier3D.AUTO -> "auto"
    RenderTier3D.BALANCED -> "balanced"
    RenderTier3D.LOW_POWER -> "low_power"
}

fun parseRenderTier3D(raw: String?): RenderTier3D = when (raw?.trim()?.lowercase()) {
    "balanced" -> RenderTier3D.BALANCED
    "low_power", "lowpower", "eco" -> RenderTier3D.LOW_POWER
    else -> RenderTier3D.AUTO
}

/**
 * Lightweight SharedPreferences persistence for Android display theme, 3D power tier,
 * optional telemetry overlay, and the 3D corner small map's open state.
 */
class AppPreferencesStore(context: Context) {
    private val prefs: SharedPreferences =
        context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    fun loadThemePreference(): ThemePreference =
        parseThemePreference(prefs.getString(KEY_THEME, null))

    fun saveThemePreference(preference: ThemePreference) {
        prefs.edit().putString(KEY_THEME, themePreferenceToStorageKey(preference)).apply()
    }

    fun loadRenderTier3D(defaultTier: RenderTier3D = RenderTier3D.AUTO): RenderTier3D {
        val raw = prefs.getString(KEY_RENDER_TIER, null) ?: return defaultTier
        return parseRenderTier3D(raw)
    }

    fun saveRenderTier3D(tier: RenderTier3D) {
        prefs.edit().putString(KEY_RENDER_TIER, renderTierToStorageKey(tier)).apply()
    }

    fun loadShowDevTelemetry(defaultValue: Boolean = false): Boolean =
        prefs.getBoolean(KEY_DEV_TELEMETRY, defaultValue)

    fun saveShowDevTelemetry(enabled: Boolean) {
        prefs.edit().putBoolean(KEY_DEV_TELEMETRY, enabled).apply()
    }

    /** Decision 1672: whether the 3D map's corner small map is open (open on first launch). */
    fun loadMiniMap3DExpanded(defaultValue: Boolean = true): Boolean =
        prefs.getBoolean(KEY_MINI_MAP_3D_EXPANDED, defaultValue)

    fun saveMiniMap3DExpanded(expanded: Boolean) {
        prefs.edit().putBoolean(KEY_MINI_MAP_3D_EXPANDED, expanded).apply()
    }

    private companion object {
        const val PREFS_NAME = "along_the_line_prefs"
        const val KEY_THEME = "theme_preference"
        const val KEY_RENDER_TIER = "render_tier_3d"
        const val KEY_DEV_TELEMETRY = "show_dev_telemetry"
        const val KEY_MINI_MAP_3D_EXPANDED = "mini_map_3d_expanded"
    }
}
