package io.github.a91453.railwaygame

import android.annotation.SuppressLint
import android.content.Context
import android.content.SharedPreferences
import androidx.core.content.edit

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

/** Decision 2017: the festive decorations are shown until the player turns them off, as on iOS (decision 788). */
const val FESTIVE_DECORATIONS_DEFAULT = true

/**
 * Lightweight SharedPreferences persistence for Android display theme, 3D power tier,
 * 3D graphics backend compatibility mode & 3D startup probe marker (decisions 1814 & 1829),
 * optional telemetry overlay, the 3D corner small map's open state, the 3D
 * map's clay overview and street traffic, the festive decorations, the first five minutes' coach
 * steps already done, the music's and the trains' sounds' switches and volumes,
 * the name and the map on the postcard, a new game's money rules and deeper economy, the stopping assist of a train driven by hand, and the opening festival's badges.
 */
class AppPreferencesStore(context: Context) : GraphicsBackendPreferenceStore {
    private val prefs: SharedPreferences =
        context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    fun loadThemePreference(): ThemePreference =
        parseThemePreference(prefs.getString(KEY_THEME, null))

    fun saveThemePreference(preference: ThemePreference) {
        prefs.edit { putString(KEY_THEME, themePreferenceToStorageKey(preference)) }
    }

    fun loadRenderTier3D(defaultTier: RenderTier3D = RenderTier3D.AUTO): RenderTier3D {
        val raw = prefs.getString(KEY_RENDER_TIER, null) ?: return defaultTier
        return parseRenderTier3D(raw)
    }

    fun saveRenderTier3D(tier: RenderTier3D) {
        prefs.edit { putString(KEY_RENDER_TIER, renderTierToStorageKey(tier)) }
    }

    fun loadShowDevTelemetry(defaultValue: Boolean = false): Boolean =
        prefs.getBoolean(KEY_DEV_TELEMETRY, defaultValue)

    fun saveShowDevTelemetry(enabled: Boolean) {
        prefs.edit { putBoolean(KEY_DEV_TELEMETRY, enabled) }
    }

    /** Decision 1672: whether the 3D map's corner small map is open (open on first launch). */
    fun loadMiniMap3DExpanded(defaultValue: Boolean = true): Boolean =
        prefs.getBoolean(KEY_MINI_MAP_3D_EXPANDED, defaultValue)

    fun saveMiniMap3DExpanded(expanded: Boolean) {
        prefs.edit { putBoolean(KEY_MINI_MAP_3D_EXPANDED, expanded) }
    }

    /** Decision 1950: the network overview's layer, by [NetworkOverviewLayer.key]; none on first launch. */
    fun loadNetworkOverviewLayer(): NetworkOverviewLayer? =
        NetworkOverviewLayer.fromKey(prefs.getString(KEY_NETWORK_OVERVIEW_LAYER, null))

    fun saveNetworkOverviewLayer(layer: NetworkOverviewLayer?) {
        prefs.edit { putString(KEY_NETWORK_OVERVIEW_LAYER, layer?.key) }
    }

    /** Decision 1712 (YEO-4): whether the 3D map shows the clay overview (off on first launch). */
    fun loadClayOverview(defaultValue: Boolean = CLAY_OVERVIEW_DEFAULT): Boolean =
        prefs.getBoolean(KEY_CLAY_OVERVIEW, defaultValue)

    fun saveClayOverview(enabled: Boolean) {
        prefs.edit { putBoolean(KEY_CLAY_OVERVIEW, enabled) }
    }

    /** Decision 2017: whether the festive decorations are shown (on at first launch); kept on the device and never in a save. */
    fun loadFestiveDecorations(defaultValue: Boolean = FESTIVE_DECORATIONS_DEFAULT): Boolean =
        prefs.getBoolean(KEY_FESTIVE_DECORATIONS, defaultValue)

    fun saveFestiveDecorations(enabled: Boolean) {
        prefs.edit { putBoolean(KEY_FESTIVE_DECORATIONS, enabled) }
    }

    /** Decision 2330: the 3D map's street traffic (standard on first launch); kept on the device and never in a save. */
    fun loadTrafficDensity(): Map3DTrafficDensity = parseTrafficDensity(prefs.getString(KEY_TRAFFIC_DENSITY, null))

    fun saveTrafficDensity(density: Map3DTrafficDensity) {
        prefs.edit { putString(KEY_TRAFFIC_DENSITY, trafficDensityToStorageKey(density)) }
    }

    /**
     * Decision 1741: the free first map (decision 1672's first fallback layer,
     * by its wire name); `null` until the player starts a paid map with no
     * free map chosen. Written once, when that game opens.
     */
    fun loadStarterFreeMap(): IapRegion? = NewRegionPicker.parseFreeMap(prefs.getString(KEY_STARTER_FREE_MAP, null))

    fun saveStarterFreeMap(region: IapRegion) {
        prefs.edit { putString(KEY_STARTER_FREE_MAP, region.rawValue) }
    }

    /** Decision 2464: whether the line page's tip about bought trains' looks was seen (iOS `hints.trainAppearance.seen`). */
    fun loadTrainAppearanceTipSeen(): Boolean = prefs.getBoolean(KEY_TRAIN_APPEARANCE_TIP_SEEN, false)

    fun saveTrainAppearanceTipSeen() {
        prefs.edit { putBoolean(KEY_TRAIN_APPEARANCE_TIP_SEEN, true) }
    }

    /** Decision 1748: the first five minutes' coach steps already done or dismissed. */
    fun loadCoachStepsDone(): Set<CoachStep> = FirstFiveMinCoach.parse(prefs.getString(KEY_COACH_STEPS_DONE, null))

    fun saveCoachStepsDone(done: Set<CoachStep>) {
        prefs.edit { putString(KEY_COACH_STEPS_DONE, FirstFiveMinCoach.serialize(done)) }
    }

    /** Decision 1814 (A2): whether 3D Compatibility Mode (OpenGL ES 3.0) is enabled. */
    override fun loadPreferOpenGL3D(defaultValue: Boolean): Boolean =
        prefs.getBoolean(KEY_PREFER_OPENGL_3D, defaultValue)

    override fun savePreferOpenGL3D(enabled: Boolean) {
        prefs.edit { putBoolean(KEY_PREFER_OPENGL_3D, enabled) }
    }

    /** Decision 1829: open on the 2D map, until the player switches back to 3D. */
    override fun loadStartIn2D(): Boolean = prefs.getBoolean(KEY_START_IN_2D_AFTER_CRASH, false)

    override fun saveStartIn2D(enabled: Boolean) {
        prefs.edit { putBoolean(KEY_START_IN_2D_AFTER_CRASH, enabled) }
    }

    /**
     * Decision 1814 (A2): marker written synchronously before 3D engine creation
     * and cleared after stable rendering. Must flush via `commit()` when arming
     * so a native `SIGSEGV` inside `vkCreateDevice` still leaves the marker on disk.
     * Decision 1829: it names the backend; the older marker (a boolean) meant Vulkan.
     */
    override fun loadStartupProbe(): GraphicsStartupProbe? =
        GraphicsStartupProbe.parse(prefs.getString(KEY_3D_STARTUP_PROBE, null))
            ?: GraphicsStartupProbe(GraphicsBackend3D.VULKAN)
                .takeIf { prefs.getBoolean(KEY_VULKAN_STARTUP_PROBE_PENDING, false) }

    @SuppressLint("ApplySharedPref")
    override fun saveStartupProbe(probe: GraphicsStartupProbe?, durable: Boolean) {
        // A `null` value removes the key.
        val editor = prefs.edit()
            .putString(KEY_3D_STARTUP_PROBE, probe?.toStorageValue())
            .remove(KEY_VULKAN_STARTUP_PROBE_PENDING)
        if (durable) {
            editor.commit()
        } else {
            editor.apply()
        }
    }

    /** Decision 1868: the music's switch and volume (on and full on first launch, as on iOS). */
    fun loadMusicSettings(): MusicSettings =
        MusicSettings(on = prefs.getBoolean(KEY_MUSIC_ON, true)).withVolume(prefs.getFloat(KEY_MUSIC_VOLUME, 1f))

    fun saveMusicSettings(settings: MusicSettings) {
        prefs.edit {
            putBoolean(KEY_MUSIC_ON, settings.on)
            putFloat(KEY_MUSIC_VOLUME, settings.volume)
        }
    }

    /** Decision 1972: the trains' sounds' switch and volume (on and full on first launch). */
    fun loadTrainSoundSettings(): MusicSettings =
        MusicSettings(on = prefs.getBoolean(KEY_TRAIN_SOUNDS_ON, true)).withVolume(prefs.getFloat(KEY_TRAIN_SOUNDS_VOLUME, 1f))

    fun saveTrainSoundSettings(settings: MusicSettings) {
        prefs.edit {
            putBoolean(KEY_TRAIN_SOUNDS_ON, settings.on)
            putFloat(KEY_TRAIN_SOUNDS_VOLUME, settings.volume)
        }
    }

    /** Decision 2478: the interface, station and cab sound effects' switch and volume (on and 0.8 on first launch). */
    fun loadSfxSettings(): MusicSettings =
        MusicSettings(on = prefs.getBoolean(KEY_SFX_ON, true))
            .withVolume(prefs.getFloat(KEY_SFX_VOLUME, DEFAULT_SFX_VOLUME))

    fun saveSfxSettings(settings: MusicSettings) {
        prefs.edit {
            putBoolean(KEY_SFX_ON, settings.on)
            putFloat(KEY_SFX_VOLUME, settings.volume)
        }
    }

    /** Decision 2034: the company's name the player last wrote on the postcard, as on iOS (`postcard.companyName`). */
    fun loadPostcardCompanyName(): String = prefs.getString(KEY_POSTCARD_COMPANY_NAME, null).orEmpty()

    fun savePostcardCompanyName(name: String) {
        prefs.edit { putString(KEY_POSTCARD_COMPANY_NAME, name) }
    }

    /** Decision 2413: which map the postcard shows, as on iOS (`postcard.mapStyle`); the route map until the player chooses. */
    fun loadPostcardMapStyle(): PostcardMapStyle = PostcardMapStyle.fromKey(prefs.getString(KEY_POSTCARD_MAP_STYLE, null))

    fun savePostcardMapStyle(style: PostcardMapStyle) {
        prefs.edit { putString(KEY_POSTCARD_MAP_STYLE, style.key) }
    }

    /** Decision 2405: whether the stopping assist is on when a train is driven by hand (on at first, as iOS's `manualDriveStopAssist`). */
    fun loadManualDriveStopAssist(): Boolean = prefs.getBoolean(KEY_MANUAL_DRIVE_STOP_ASSIST, true)

    fun saveManualDriveStopAssist(enabled: Boolean) {
        prefs.edit { putBoolean(KEY_MANUAL_DRIVE_STOP_ASSIST, enabled) }
    }

    /** Decision 2534: the money rules and deeper economy of the next new game, as iOS keeps them (`GameLauncher.newGameOptions`); never in a save. */
    internal fun loadNewGameOptions(): NewGameOptions = NewGameOptions.parse(prefs.getString(KEY_NEW_GAME_OPTIONS, null))

    internal fun saveNewGameOptions(options: NewGameOptions) {
        prefs.edit { putString(KEY_NEW_GAME_OPTIONS, options.toText()) }
    }

    /** Decision 2440: the best result of each manual driving trip, as iOS keeps them (`manualDriveChallenge.best.v1`). */
    internal val manualDriveChallenge: ManualDriveChallengeStore = object : ManualDriveChallengeStore {
        override fun read(): String? = prefs.getString(ManualDriveChallengeRecords.KEY, null)

        override fun write(text: String) = prefs.edit { putString(ManualDriveChallengeRecords.KEY, text) }
    }

    /** Decision 2223: the opening festival's badges, and the year it was last told of; every game's, and never in a save. */
    internal val openingEvent: OpeningEventStore = object : OpeningEventStore {
        override fun readRecords(): String? = prefs.getString(KEY_OPENING_EVENT, null)

        override fun writeRecords(text: String) = prefs.edit { putString(KEY_OPENING_EVENT, text) }

        override fun setAside(text: String) = prefs.edit { putString(KEY_OPENING_EVENT_DAMAGED, text) }

        override fun readToldYear(): String? = prefs.getString(KEY_OPENING_EVENT_TOLD, null)

        override fun writeToldYear(year: String) = prefs.edit { putString(KEY_OPENING_EVENT_TOLD, year) }
    }

    /** Decision 2588: the Lunar New Year event's badges of each year, and what the station master last told of; every game's, and never in a save. */
    internal val lunarNewYear: LunarNewYearStore = object : LunarNewYearStore {
        override fun readRecords(): String? = prefs.getString(KEY_LUNAR_NEW_YEAR, null)

        override fun writeRecords(text: String) = prefs.edit { putString(KEY_LUNAR_NEW_YEAR, text) }

        override fun setAside(text: String) = prefs.edit { putString(KEY_LUNAR_NEW_YEAR_DAMAGED, text) }

        override fun readToldYear(): String? = prefs.getString(KEY_LUNAR_NEW_YEAR_TOLD, null)

        override fun writeToldYear(year: String) = prefs.edit { putString(KEY_LUNAR_NEW_YEAR_TOLD, year) }

        override fun readLastToldDay(): String? = prefs.getString(KEY_EVENT_LAST_TOLD_DAY, null)

        override fun writeLastToldDay(day: String) = prefs.edit { putString(KEY_EVENT_LAST_TOLD_DAY, day) }
    }

    private companion object {
        const val PREFS_NAME = "along_the_line_prefs"
        const val KEY_THEME = "theme_preference"
        const val KEY_RENDER_TIER = "render_tier_3d"
        const val KEY_DEV_TELEMETRY = "show_dev_telemetry"
        const val KEY_MINI_MAP_3D_EXPANDED = "mini_map_3d_expanded"
        const val KEY_NETWORK_OVERVIEW_LAYER = "network_overview_layer"
        const val KEY_CLAY_OVERVIEW = "clay_overview_3d"
        const val KEY_FESTIVE_DECORATIONS = "festive_decorations"
        const val KEY_TRAFFIC_DENSITY = "traffic_density_3d"
        const val KEY_STARTER_FREE_MAP = "iap_starter_free_map"
        const val KEY_COACH_STEPS_DONE = "first_five_min_coach_done"
        const val KEY_TRAIN_APPEARANCE_TIP_SEEN = "hints_train_appearance_seen"
        const val KEY_PREFER_OPENGL_3D = "prefer_opengl_3d"
        const val KEY_START_IN_2D_AFTER_CRASH = "start_in_2d_after_3d_crash"
        const val KEY_3D_STARTUP_PROBE = "startup_probe_3d"
        const val KEY_MUSIC_ON = "music_on"
        const val KEY_MUSIC_VOLUME = "music_volume"
        const val KEY_TRAIN_SOUNDS_ON = "train_sounds_on"
        const val KEY_TRAIN_SOUNDS_VOLUME = "train_sounds_volume"
        const val KEY_SFX_ON = "sfx_on"
        const val KEY_SFX_VOLUME = "sfx_volume"
        const val KEY_POSTCARD_COMPANY_NAME = "postcard_company_name"
        const val KEY_POSTCARD_MAP_STYLE = "postcard_map_style"
        const val KEY_MANUAL_DRIVE_STOP_ASSIST = "manual_drive_stop_assist"
        const val KEY_NEW_GAME_OPTIONS = "new_game_options"
        const val KEY_OPENING_EVENT = "opening_event"
        const val KEY_OPENING_EVENT_DAMAGED = "opening_event_damaged"
        const val KEY_OPENING_EVENT_TOLD = "opening_event_told"
        const val KEY_LUNAR_NEW_YEAR = "lunar_new_year"
        const val KEY_LUNAR_NEW_YEAR_DAMAGED = "lunar_new_year_damaged"
        const val KEY_LUNAR_NEW_YEAR_TOLD = "lunar_new_year_told"
        const val KEY_EVENT_LAST_TOLD_DAY = "event_last_told_day"
        /** Decision 1814's marker, read once more after an update and then removed. */
        const val KEY_VULKAN_STARTUP_PROBE_PENDING = "vulkan_startup_probe_pending"
    }
}
