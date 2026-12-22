package io.github.a91453.railwaygame

import android.annotation.SuppressLint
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
 * Decision 1712 (YEO-4): the 3D map's clay overview is off until the player turns
 * it on, as on iOS (`Map3DClayOverviewConfig.defaultEnabled`).
 */
const val CLAY_OVERVIEW_DEFAULT = false

/**
 * Lightweight SharedPreferences persistence for Android display theme, 3D power tier,
 * 3D graphics backend compatibility mode & Vulkan startup probe marker (decision 1814),
 * optional telemetry overlay, the 3D corner small map's open state, the 3D
 * map's clay overview, and the first five minutes' coach steps already done.
 */
class AppPreferencesStore(context: Context) : GraphicsBackendPreferenceStore {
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

    /** Decision 1712 (YEO-4): whether the 3D map shows the clay overview (off on first launch). */
    fun loadClayOverview(defaultValue: Boolean = CLAY_OVERVIEW_DEFAULT): Boolean =
        prefs.getBoolean(KEY_CLAY_OVERVIEW, defaultValue)

    fun saveClayOverview(enabled: Boolean) {
        prefs.edit().putBoolean(KEY_CLAY_OVERVIEW, enabled).apply()
    }

    /**
     * Decision 1741: the free first map (decision 1672's first fallback layer,
     * by its wire name); `null` until the player starts a paid map with no
     * free map chosen. Written once, when that game opens.
     */
    fun loadStarterFreeMap(): IapRegion? = NewRegionPicker.parseFreeMap(prefs.getString(KEY_STARTER_FREE_MAP, null))

    fun saveStarterFreeMap(region: IapRegion) {
        prefs.edit().putString(KEY_STARTER_FREE_MAP, region.rawValue).apply()
    }

    /** Decision 1748: the first five minutes' coach steps already done or dismissed. */
    fun loadCoachStepsDone(): Set<CoachStep> = FirstFiveMinCoach.parse(prefs.getString(KEY_COACH_STEPS_DONE, null))

    fun saveCoachStepsDone(done: Set<CoachStep>) {
        prefs.edit().putString(KEY_COACH_STEPS_DONE, FirstFiveMinCoach.serialize(done)).apply()
    }

    /** Decision 1814 (A2): whether 3D Compatibility Mode (OpenGL ES 3.0) is enabled. */
    override fun loadPreferOpenGL3D(defaultValue: Boolean): Boolean =
        prefs.getBoolean(KEY_PREFER_OPENGL_3D, defaultValue)

    override fun savePreferOpenGL3D(enabled: Boolean) {
        prefs.edit().putBoolean(KEY_PREFER_OPENGL_3D, enabled).apply()
    }

    /**
     * Decision 1814 (A2): marker written synchronously before Vulkan engine creation
     * and cleared after stable rendering. Must flush via `commit()` when arming (`true`)
     * so a native `SIGSEGV` inside `vkCreateDevice` still leaves the marker on disk.
     */
    override fun loadVulkanStartupProbePending(defaultValue: Boolean): Boolean =
        prefs.getBoolean(KEY_VULKAN_STARTUP_PROBE_PENDING, defaultValue)

    @SuppressLint("ApplySharedPref")
    override fun saveVulkanStartupProbePending(pending: Boolean) {
        val editor = prefs.edit().putBoolean(KEY_VULKAN_STARTUP_PROBE_PENDING, pending)
        if (pending) {
            editor.commit()
        } else {
            editor.apply()
        }
    }

    private companion object {
        const val PREFS_NAME = "along_the_line_prefs"
        const val KEY_THEME = "theme_preference"
        const val KEY_RENDER_TIER = "render_tier_3d"
        const val KEY_DEV_TELEMETRY = "show_dev_telemetry"
        const val KEY_MINI_MAP_3D_EXPANDED = "mini_map_3d_expanded"
        const val KEY_CLAY_OVERVIEW = "clay_overview_3d"
        const val KEY_STARTER_FREE_MAP = "iap_starter_free_map"
        const val KEY_COACH_STEPS_DONE = "first_five_min_coach_done"
        const val KEY_PREFER_OPENGL_3D = "prefer_opengl_3d"
        const val KEY_VULKAN_STARTUP_PROBE_PENDING = "vulkan_startup_probe_pending"
    }
}
