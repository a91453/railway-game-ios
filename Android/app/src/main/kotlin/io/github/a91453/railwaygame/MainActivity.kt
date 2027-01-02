// Decision 1986: this lint check comes with MapLibre's own Timber, and asks an app
// that logs with Timber not to mix in Log. The app plants no Timber tree, so a
// line sent there would be lost.
@file:Suppress("LogNotTimber")

package io.github.a91453.railwaygame

import android.content.pm.ApplicationInfo
import android.content.res.Configuration
import android.os.Bundle
import android.os.Process
import android.util.Log
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.core.view.WindowCompat
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import java.io.File
import kotlin.concurrent.thread

/**
 * Android Phase 2 & 3 3D-First Activity (decisions 1191 & 1193): boots directly into
 * the live Google Filament 3D Taipei world with full edge-to-edge display cutout
 * coverage (`LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS`) and handles foldable/DeX/split-screen
 * configuration changes in-place without recreating Activity or resetting 3D state.
 *
 * Decision 1419: the game opens where the player left it (the save written
 * last that still reads, else the bundled game), is saved when the app leaves
 * the screen ([onStop]) and once more when it closes ([onDestroy]); a change
 * of language, text size or layout direction is taken in place as well, so
 * none of them restarts the game.
 *
 * Decision 1421: a cold start marks the save it reads, and the mark goes once
 * the game has run a while ([GameSession.markLaunchStable]: a few seconds
 * after the first frame, or when the player leaves the screen); a save the
 * app died reading is passed by at the next start.
 *
 * Decision 2564: a phone plays on its side and a tablet any way up ([ScreenOrientationPolicy]).
 *
 * Decision 1868: the background music ([AudioEngine]) plays between
 * [onResume] and [onPause] and ends in [onDestroy].
 */
class MainActivity : ComponentActivity() {
    private lateinit var session: GameSession
    private lateinit var audio: AudioEngine
    private lateinit var billing: PlayBillingCoordinator
    private val runtimeGuard = RuntimeMemoryThermalController()
    private var allowPortraitForTest = false
    /** Decision 2593 (AUD-07): records whether onStop's autosave wait timed out, so onDestroy caps its join. */
    private var lastAutosaveTimedOut = false

    /** Decision 2291: where Play put the overseas maps, asked for once a game on one of them looks for its real lines. */
    private val mapPacks = lazy { PlayAssetDeliveryFactory.create(applicationContext) }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        applyEdgeToEdgeCutoutWindow()
        AndroidMotionPolicy.watch(this)
        AndroidContrastPolicy.watch(this)
        // Decision 2605: require compile-time debug AND runtime FLAG_DEBUGGABLE
        // so repackaged release binaries cannot enable debug-only intent extras.
        val isDebuggable = RuntimeIntegrityPolicy.isGenuineDebugBuild(
            isDebugBuild = BuildConfig.DEBUG,
            isFlagDebuggable = (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0,
        )
        // Decision 2564: `--ez portrait true`, ignored in release builds.
        allowPortraitForTest = ScreenOrientationPolicy.allowsPortraitForTest(
            isDebuggable = isDebuggable,
            portraitRequested = intent?.getBooleanExtra("portrait", false) == true,
        )
        applyPreferredScreenOrientation(resources.configuration)

        val prefsStore = AppPreferencesStore(applicationContext)
        audio = AudioEngine.create(applicationContext, prefsStore) {
            mapPacks.value.externalBasemapRoots()
        }
        val saveRepository = SaveSlotRepository(applicationContext.filesDir)
        val assets = applicationContext.assets
        val requestedMode: ViewMode? = when {
            intent?.hasExtra("map3d") == true ->
                if (intent.getBooleanExtra("map3d", true)) ViewMode.MAP_3D else ViewMode.MAP_2D
            intent?.getStringExtra("view") == "2d" -> ViewMode.MAP_2D
            intent?.getStringExtra("view") == "3d" -> ViewMode.MAP_3D
            else -> null
        }
        val initialPreset = when (intent?.getStringExtra("preset")) {
            "overview" -> CameraPreset3D.OVERVIEW
            "101" -> CameraPreset3D.TAIPEI_101
            "train" -> CameraPreset3D.LIVE_TRAIN
            else -> CameraPreset3D.TAIPEI
        }
        val initialPanel = when (intent?.getStringExtra("panel")) {
            "camera" -> HudPanel.CAMERA
            "lines" -> HudPanel.LINES
            "stations" -> HudPanel.STATIONS
            "build" -> HudPanel.BUILD
            "trains" -> HudPanel.TRAINS
            "finance" -> HudPanel.FINANCE
            "network" -> HudPanel.NETWORK
            "records" -> HudPanel.RECORDS
            "postcard" -> HudPanel.POSTCARD
            "goals" -> HudPanel.GOALS
            "passport" -> HudPanel.PASSPORT
            "settings" -> HudPanel.SETTINGS
            else -> HudPanel.NONE
        }
        val intentOpenGL3DOverride: Boolean? = if (intent?.hasExtra("opengl3d") == true) {
            intent.getBooleanExtra("opengl3d", false)
        } else {
            null
        }
        val intentTierOverride = intent?.hasExtra("lowPower3d") == true || intent?.hasExtra("renderTier") == true
        val initialRenderTier3D = when {
            intent?.hasExtra("lowPower3d") == true ->
                if (intent.getBooleanExtra("lowPower3d", false)) RenderTier3D.LOW_POWER else RenderTier3D.AUTO
            intent?.hasExtra("renderTier") == true ->
                parseRenderTier3D(intent.getStringExtra("renderTier"))
            else -> prefsStore.loadRenderTier3D()
        }
        // Decision 1769: inspect device RAM tier (4 GB bucket) and historical process exits on launch.
        runtimeGuard.initializeFromDevice(
            context = applicationContext,
            initialTier = initialRenderTier3D,
            intentTierOverride = intentTierOverride,
        )
        // Decision 1814 (A2): fall back only if the prior launch left its 3D startup probe armed
        // AND exited with ApplicationExitInfo.REASON_CRASH_NATIVE: from Vulkan to OpenGL ES 3.0,
        // from OpenGL ES 3.0 to the 2D map (decision 1829).
        val graphicsStartup = VulkanFallbackPolicy.resolveStartup(
            store = prefsStore,
            exitSummary = runtimeGuard.currentSnapshot().exitSummary,
            intentPreferOpenGL = intentOpenGL3DOverride,
        )
        when (graphicsStartup.probeOutcome) {
            GraphicsStartupProbeOutcome.NATIVE_CRASH_FALLBACK_TO_OPENGL -> Log.w(
                TAG,
                "Previous launch exited with CRASH_NATIVE during Vulkan 3D startup; " +
                    "enabled persistent OpenGL ES 3.0 compatibility mode " +
                    "(effectivePreferOpenGL=${graphicsStartup.effectivePreferOpenGL})",
            )
            GraphicsStartupProbeOutcome.NATIVE_CRASH_FALLBACK_TO_2D -> Log.w(
                TAG,
                "Previous launch exited with CRASH_NATIVE during OpenGL ES 3.0 3D startup; " +
                    "opening on the 2D map until the player switches back to 3D",
            )
            GraphicsStartupProbeOutcome.NON_NATIVE_EXIT_CLEARED -> Log.i(
                TAG,
                "Cleared prior 3D startup probe after non-native exit " +
                    "(latest=${runtimeGuard.currentSnapshot().exitSummary.latestReasonLabel}); " +
                    "keeping preferOpenGL3D=${graphicsStartup.persistedPreferOpenGL}",
            )
            GraphicsStartupProbeOutcome.NO_PENDING_PROBE -> Unit
        }
        // Decision 1829: before the session reads a save.
        clearSaveSuspicionAfter3DCrash(saveRepository, graphicsStartup)
        val preferOpenGL3D = graphicsStartup.effectivePreferOpenGL
        val initialMode = requestedMode ?: if (graphicsStartup.startIn2D) ViewMode.MAP_2D else ViewMode.MAP_3D
        val initialGraphicsNotice = graphicsStartup.notice(opensIn3D = initialMode == ViewMode.MAP_3D)
        val initialShowDevTelemetry = if (intent?.hasExtra("devTelemetry") == true) {
            intent.getBooleanExtra("devTelemetry", false)
        } else {
            prefsStore.loadShowDevTelemetry()
        }
        val initialThemePreference = if (intent?.hasExtra("theme") == true) {
            parseThemePreference(intent.getStringExtra("theme"))
        } else {
            prefsStore.loadThemePreference()
        }
        val initialSpeed = intent?.getIntExtra("speed", 10)?.let { req ->
            Speed.entries.firstOrNull { it.tenthsPerTick == req }
        } ?: Speed.X10
        val initialAdvanceTicks = intent?.getIntExtra("advanceTicks", 0)?.coerceAtLeast(0) ?: 0
        val hasFocus = intent?.hasExtra("focusX") == true && intent.hasExtra("focusZ")
        val initialFocusX = if (hasFocus) intent?.getFloatExtra("focusX", 195f) else null
        val initialFocusZ = if (hasFocus) intent?.getFloatExtra("focusZ", 125f) else null
        val initialFocusDistance = if (intent?.hasExtra("focusDistance") == true) {
            intent?.getFloatExtra("focusDistance", 580f)
        } else null
        // `--ez demo true` opens the bundled game instead of continuing a save.
        val continueSavedGame = intent?.getBooleanExtra("demo", false) != true
        // Decision 1811: Debug-only intent switch (`--ez iapPaywall true`), ignored in release builds.
        val storeConfiguration = if (isDebuggable && intent?.getBooleanExtra("iapPaywall", false) == true) {
            val shipped = PlayStoreConfiguration.current
            // Decision 2580: a paywall with no usable key is never active, in a debug build either.
            val key = shipped.licensingPublicKey.ifBlank { PlayPurchaseSignature.throwawayKey() }
            shipped.copy(isPaywallEnabled = true, licensingPublicKey = key)
        } else {
            PlayStoreConfiguration.current
        }
        // Decision 2556: inert while the paywall is off: no connection to Google Play, nothing read or written.
        billing = PlayBillingCoordinator.create(applicationContext, storeConfiguration)
        val starterFreeMap = prefsStore.loadStarterFreeMap()
        billing.start(IapStarterFallbackInput(launcherPreferencesFreeMap = starterFreeMap))
        // Decision 2593 (AUD-08): when the paywall is active and no explicit starter or purchase
        // is known yet, infer Layer 4 (earliestRealWorldSave) from existing saves off the main thread.
        if (billing.snapshot.value.isPaywallActive && billing.snapshot.value.needsStarterSelection) {
            val coordinator = billing
            thread(name = "StarterSaveInference", isDaemon = true) {
                val inferred = SaveSlotStarterInference.earliestRealWorldSave(saveRepository)
                if (inferred != null) {
                    coordinator.applyStarterEvidence(
                        IapStarterFallbackInput(
                            launcherPreferencesFreeMap = starterFreeMap,
                            earliestRealWorldSave = inferred,
                        ),
                    )
                }
            }
        }

        val realRailwayFiles = RealRailwayFiles.onDevice(
            asset = { name -> assets.open(name).use { it.readBytes() } },
            managed = RegionalBasemapPackLocator.packRoot(applicationContext.filesDir),
            packs = { mapPacks.value.externalBasemapRoots() },
        )
        session = GameSession(
            save = { assets.open(SAVE).use { it.readBytes() } },
            initialSpeed = initialSpeed,
            initialAdvanceTicks = initialAdvanceTicks,
            saveRepository = saveRepository,
            continueSavedGame = continueSavedGame,
            passportFile = File(applicationContext.filesDir, StationPassportJournalStore.FILE_NAME),
            railPassportFile = File(applicationContext.filesDir, RailPassportStore.FILE_NAME),
            stationStampFile = File(applicationContext.filesDir, StationStampRecordsStore.FILE_NAME),
            realStations = RealStationReader(
                files = realRailwayFiles,
                background = { work -> thread(name = "RealStations", isDaemon = true) { work() } },
                problem = { Log.w(TAG, "No real stations for the passport: $it") },
            ),
            trainAppearanceStore = SharedPreferencesTrainAppearancePreferenceStore(applicationContext),
            // Read when an autosave is written: the language may change while the game runs.
            autosaveName = { getString(R.string.saves_autosave_label) },
            realLineSource = AndroidRealLineSource(
                files = realRailwayFiles,
                // Read at each purchase, as the autosave's name is.
                language = { OperationalAdvisorLanguage.of(resources.configuration.locales[0]?.language) },
                background = { work -> thread(name = "RealRailways", isDaemon = true) { work() } },
                problem = { Log.w(TAG, "No real lines for sale: $it") },
            ),
            realRailwayFiles = realRailwayFiles,
        )
        setContent {
            var themePreference by rememberSaveable { mutableStateOf(initialThemePreference) }
            val systemDark = isSystemInDarkTheme()
            val darkTheme = when (themePreference) {
                ThemePreference.SYSTEM -> systemDark
                ThemePreference.LIGHT -> false
                ThemePreference.DARK -> true
            }

            SideEffect {
                val controller = WindowCompat.getInsetsController(window, window.decorView)
                controller.isAppearanceLightStatusBars = !darkTheme
                controller.isAppearanceLightNavigationBars = !darkTheme
            }

            AlongTheme(darkTheme = darkTheme) {
                MaterialTheme(colorScheme = if (darkTheme) darkColorScheme() else lightColorScheme()) {
                    CompositionLocalProvider(LocalAudioEngine provides audio) {
                        GameScreen(
                            session = session,
                            themePreference = themePreference,
                            onThemePreferenceChange = { chosen ->
                                themePreference = chosen
                                prefsStore.saveThemePreference(chosen)
                            },
                            initialMode = initialMode,
                            initialPreset = initialPreset,
                            initialPanel = initialPanel,
                            initialRenderTier3D = initialRenderTier3D,
                            onRenderTier3DChange = { tier ->
                                prefsStore.saveRenderTier3D(tier)
                                runtimeGuard.setRequestedRenderTier(tier, fromIntentOverride = false)
                            },
                            initialShowDevTelemetry = initialShowDevTelemetry,
                            onShowDevTelemetryChange = { enabled -> prefsStore.saveShowDevTelemetry(enabled) },
                            preferOpenGL3D = preferOpenGL3D,
                            onPreferOpenGL3DChange = { enabled -> prefsStore.savePreferOpenGL3D(enabled) },
                            initialGraphicsNotice = initialGraphicsNotice,
                            onGraphicsProbeChange = { backend ->
                                prefsStore.saveStartupProbe(backend?.let { GraphicsStartupProbe(it, Process.myPid()) })
                            },
                            onReturnTo3D = { prefsStore.saveStartIn2D(false) },
                            initialFocusX = initialFocusX,
                            initialFocusZ = initialFocusZ,
                            initialFocusDistance = initialFocusDistance,
                            runtimeGuard = runtimeGuard,
                            storeConfiguration = storeConfiguration,
                            billing = billing,
                            onCloseGame = { finish() },
                        )
                    }
                }
            }
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        // Re-assert cutout coverage across foldable cover<->inner & DeX window transitions
        // without recreating the Activity, preserving GameSession & Filament 3D camera state.
        applyEdgeToEdgeCutoutWindow()
        applyPreferredScreenOrientation(newConfig)
    }

    override fun onMultiWindowModeChanged(isInMultiWindowMode: Boolean, newConfig: Configuration) {
        super.onMultiWindowModeChanged(isInMultiWindowMode, newConfig)
        applyPreferredScreenOrientation(newConfig, isInMultiWindowMode)
    }

    /** Decision 2564: asked again as a foldable opens or a window is split; the same answer is not set twice. */
    private fun applyPreferredScreenOrientation(
        config: Configuration,
        inMultiWindow: Boolean = isInMultiWindowMode,
    ) {
        val wanted = ScreenOrientationPolicy.resolveRequestedOrientation(
            smallestScreenWidthDp = config.smallestScreenWidthDp,
            isInMultiWindowMode = inMultiWindow,
            allowPortraitForTest = allowPortraitForTest,
        )
        if (requestedOrientation != wanted) requestedOrientation = wanted
    }

    private fun applyEdgeToEdgeCutoutWindow() {
        enableEdgeToEdge()
        window.attributes = window.attributes.apply {
            layoutInDisplayCutoutMode = WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_ALWAYS
        }
    }

    override fun onStart() {
        super.onStart()
        lastAutosaveTimedOut = false
        runtimeGuard.startThermalMonitoring(applicationContext)
        session.setForeground(true)
    }

    override fun onResume() {
        super.onResume()
        audio.setInFront(true)
        // Decision 2556: a purchase may have been paid, approved or refunded while the game was away.
        billing.refresh()
    }

    override fun onPause() {
        audio.setInFront(false)
        super.onPause()
    }

    override fun onStop() {
        runtimeGuard.stopThermalMonitoring(applicationContext)
        session.setForeground(false)
        // The system may end the process any time after this returns.
        lastAutosaveTimedOut = !session.autosaveIfChanged(waitMillis = AUTOSAVE_WAIT_MILLIS)
        // Decision 1421: the game ran until the player left it, so the save it
        // opened is no suspect should the system end the process from here on.
        session.markLaunchStable()
        super.onStop()
    }

    override fun onDestroy() {
        audio.release()
        billing.close()
        runtimeGuard.stopThermalMonitoring(applicationContext)
        // The GameCore thread saves what changed since onStop before it ends.
        // Decision 2593 (AUD-07): shorten join when onStop already timed out to stay well below the 5 s ANR ceiling.
        session.close(waitMillis = ActivityShutdownWaitBudget.closeWaitMillis(lastAutosaveTimedOut))
        if (mapPacks.isInitialized()) mapPacks.value.close()
        super.onDestroy()
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        Log.i(TAG, "onTrimMemory(level=$level)")
        runtimeGuard.onTrimMemory(level)
        if (::session.isInitialized) session.memoryRunsShort(runtimeGuard.state.value.deviceMemoryTier)
    }

    @Suppress("DEPRECATION")
    override fun onLowMemory() {
        super.onLowMemory()
        Log.i(TAG, "onLowMemory()")
        runtimeGuard.onLowMemory()
    }

    private companion object {
        const val TAG = "MainActivity"
        /** `SaveFixtures/v107-terminal-platform-wait.json`, copied in by the build. */
        const val SAVE = "saves/demo.json"
        /** How long leaving the screen waits for the autosave; a longer one finishes by itself. */
        const val AUTOSAVE_WAIT_MILLIS = ActivityShutdownWaitBudget.AUTOSAVE_WAIT_MILLIS
        const val CLOSE_WAIT_MILLIS = ActivityShutdownWaitBudget.CLOSE_WAIT_MILLIS
        const val CLOSE_WAIT_AFTER_TIMEOUT_MILLIS = ActivityShutdownWaitBudget.CLOSE_WAIT_AFTER_TIMEOUT_MILLIS
    }
}
