package io.github.a91453.railwaygame

import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import io.github.a91453.railwaygame.ui.panels.rememberPassportLanguage
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import kotlinx.coroutines.delay

// Decision 2584: a sightseeing train's welcome on the card of the train followed.

internal val LocalTourTrainGreeting = staticCompositionLocalOf<TourTrainGreeting?> { null }

/** The welcome on the screen now ([TourTrainGreetingTracker]), gone after [TourTrainAnnouncements.CAPTION_SECONDS]. */
@Composable
internal fun rememberTourTrainGreeting(
    session: GameSession,
    isFollowingTrain: Boolean,
    speed: Speed,
    isDriving: Boolean,
    stations: List<StationPlace>,
    wornSetKeys: Map<Int, String>,
): TourTrainGreeting? {
    val tracker = remember(session) { TourTrainGreetingTracker() }
    var shown by remember(session) { mutableStateOf<TourTrainGreeting?>(null) }
    val askedStopsOf = remember(session) { HashSet<Long>() }
    val currentSpeed by rememberUpdatedState(speed)
    val currentDriving by rememberUpdatedState(isDriving)
    val currentStations by rememberUpdatedState(stations)
    val currentWorn by rememberUpdatedState(wornSetKeys)

    fun look(followed: TrainFollowState?) {
        val worn = followed?.let { currentWorn[it.lineIndex] }
        val line = followed?.let { follow -> session.lines.value.firstOrNull { it.index == follow.lineIndex } }
        val stops = line?.let { session.networkLineStops.value[it.id] }
        // Only a line dressed as one of these trains needs to know its ends, and is asked once.
        if (line != null && stops == null && worn in TourTrain.BY_SET_KEY && askedStopsOf.add(line.id)) session.requestNetworkLineStops()
        shown = tracker.observe(
            followed = followed,
            nowGameSeconds = session.frame.value?.seconds,
            speed = currentSpeed,
            isDriving = currentDriving,
            stations = currentStations,
            wornSetKey = worn,
            lineEnds = TourTrainGreetingTracker.lineEnds(stops?.stationIndices, line?.isRing == true),
        )
    }

    LaunchedEffect(session, isFollowingTrain) {
        if (!isFollowingTrain) look(null) else session.followedTrain.collect { look(it) }
    }
    LaunchedEffect(session, speed, isDriving) { if (isFollowingTrain) look(session.followedTrain.value) }
    LaunchedEffect(shown) {
        if (shown != null) {
            delay(TourTrainAnnouncements.CAPTION_SECONDS * 1_000)
            tracker.clear()
            shown = null
        }
    }
    return shown
}

/** The welcome of train [trainId], over the rest of its card; nothing when it has none now. */
@Composable
internal fun TourTrainGreetingText(trainId: Long?) {
    val greeting = LocalTourTrainGreeting.current?.takeIf { it.trainId == trainId } ?: return
    Text(
        text = greeting.tour.greeting(rememberPassportLanguage()),
        color = AlongTheme.colors.textPrimary,
        style = AlongTheme.typography.bodyCompact.copy(fontWeight = FontWeight.Bold),
        modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
    )
}
