package io.github.a91453.railwaygame

import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import java.io.File
import java.time.ZoneId
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

// Decision 2223: the opening festival (`OpeningEventEngine.kt`) at work in the
// game: what the screen reads of it, and when it looks at the missions.

/** What the festival tells the player over the map, one at a time. */
internal sealed interface OpeningNotice {
    /** It has begun: once a year. */
    data object Opened : OpeningNotice

    data class BadgeEarned(val mission: OpeningMission) : OpeningNotice
}

/** The festival as the screen reads it. Used on the main thread. */
internal class OpeningFestival(
    private val store: OpeningEventStore,
    private val now: () -> Long = System::currentTimeMillis,
    private val zone: () -> ZoneId = ZoneId::systemDefault,
) {
    /** Whether it is on by the device's date, as of the last [refresh]. */
    var isOn by mutableStateOf(OpeningEventEngine.isOn(now(), zone()))
        private set
    var records by mutableStateOf(OpeningEventRecords.read(store))
        private set
    private var notices by mutableStateOf(emptyList<OpeningNotice>())
    val notice: OpeningNotice? get() = notices.firstOrNull()

    /** The fireworks over the 3D map. */
    val show = OpeningShowRequest { OpeningEventEngine.isOn(now(), zone()) }

    fun refresh() {
        isOn = OpeningEventEngine.isOn(now(), zone())
    }

    /** Tells of this year's festival if it was not told of yet. */
    fun announce() {
        val year = OpeningEventEngine.announcement(now(), zone(), store.readToldYear()) ?: return
        store.writeToldYear(year)
        notices = notices + OpeningNotice.Opened
    }

    /** Looks at the missions: every badge [facts] meet is the player's, told of, and the fireworks go up. */
    fun look(facts: OpeningFacts) {
        refresh()
        val earning = records.earn(facts, now(), zone(), store)
        if (earning.missions.isEmpty()) return
        records = earning.records
        notices = notices + earning.missions.map(OpeningNotice::BadgeEarned)
        show.ask()
    }

    fun dismissNotice() {
        notices = notices.drop(1)
    }
}

/** The landmarks the map of [region] draws, those installed with the game (decision 2287) and its downloaded packs' too. Reads the disk: off the main thread. */
internal fun openingLandmarksOf(
    region: WorldRegionInfo?,
    regionalPackRoot: File?,
    installed: InstalledSceneAssets? = null,
): List<OpeningLandmark> {
    val resolver = RegionalM3daRuntimeResolver
    val packed = listOf(resolver.sourceFor(region, regionalPackRoot, installed), resolver.supplementarySourceFor(region, regionalPackRoot, installed))
        .flatMap { loadRegionalLandmarkPack(it)?.anchors.orEmpty() }
    return (if (resolver.showsTaipeiLandmarks(region)) OpeningLandmarkPhoto.BUNDLED else emptyList()) +
        OpeningLandmarkPhoto.ofAnchors(packed)
}

/**
 * When the missions are looked at: each hour of the game, as the goals open, as
 * a train is followed on the 3D map, and once the controls are hidden there with
 * a landmark in view. Outside the festival, or with every badge earned, nothing is.
 */
@Composable
internal fun OpeningFestivalEffects(
    festival: OpeningFestival,
    session: GameSession,
    goalsOpen: Boolean,
    isRidingTrain: Boolean,
    isDrivingTrain: Boolean,
    /** Android's photo of the map: the 3D map alone, its controls hidden. */
    isTakingPhoto: Boolean,
    region: WorldRegionInfo?,
    stations: List<StationPlace>,
    regionalPackRoot: File?,
    orbitFlow: StateFlow<CameraOrbitalState?>,
) {
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val assets = LocalContext.current.applicationContext.assets
    LaunchedEffect(festival, lifecycle) {
        lifecycle.repeatOnLifecycle(Lifecycle.State.STARTED) {
            while (true) {
                festival.refresh()
                delay(REFRESH_MILLIS)
            }
        }
    }
    if (!festival.isOn) return
    LaunchedEffect(festival) { festival.announce() }
    if (festival.records.hasAllBadges) return
    LaunchedEffect(festival, session) {
        // The session looks for a train on time only while this is read.
        launch { session.lineOnTime.collect {} }
        session.frame.filterNotNull().map { Math.floorDiv(it.seconds, HOUR_SECONDS) }.distinctUntilChanged().drop(1)
            .collect { festival.look(OpeningFacts(hasLineOnTime = session.lineOnTime.value)) }
    }
    LaunchedEffect(festival, session, goalsOpen) {
        if (goalsOpen) festival.look(OpeningFacts(hasLineOnTime = session.lineOnTime.value))
    }
    LaunchedEffect(festival, session, isRidingTrain) {
        if (isRidingTrain) festival.look(OpeningFacts(hasLineOnTime = session.lineOnTime.value, deed = OpeningDeed.RODE))
    }
    LaunchedEffect(festival, session, isDrivingTrain) {
        if (isDrivingTrain) festival.look(OpeningFacts(hasLineOnTime = session.lineOnTime.value, deed = OpeningDeed.DROVE))
    }
    LaunchedEffect(festival, session, isTakingPhoto, region, stations, regionalPackRoot) {
        if (!isTakingPhoto || festival.records.hasEarned(OpeningMission.STAMPS)) return@LaunchedEffect
        val frame = SceneGeoFrame.of(region, stations) ?: return@LaunchedEffect
        val places = withContext(Dispatchers.IO) { openingLandmarksOf(region, regionalPackRoot, AndroidInstalledSceneAssets(assets)) }
        orbitFlow.filterNotNull().first { OpeningLandmarkPhoto.showsLandmark(places, frame, it) }
        festival.look(OpeningFacts(hasLineOnTime = session.lineOnTime.value, deed = OpeningDeed.PHOTOGRAPHED_LANDMARK))
    }
}

private const val REFRESH_MILLIS = 60_000L
private const val HOUR_SECONDS = 3_600L
