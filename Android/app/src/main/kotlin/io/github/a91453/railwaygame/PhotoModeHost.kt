package io.github.a91453.railwaygame

import android.graphics.Bitmap
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import io.github.a91453.railwaygame.data.CreditLanguage
import io.github.a91453.railwaygame.data.DataSourceCreditsCatalog
import io.github.a91453.railwaygame.ui.components.PhotoModeBar
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** What the postcard near the camera depends on: it is asked for again only when any of it changed. */
internal data class PhotoGuideQuestion(
    val sight: PhotoSight,
    val landmarks: PhotoLandmarks,
    val progress: RailPassportProgress,
    val postcardsKept: Int,
)

/**
 * Decision 2325: the photo mode on the screen: its buttons ([PhotoModeBar]), the postcard near the
 * camera, asked for off the main thread and no oftener than [PhotoMode.GUIDE_MILLIS], and its shutter.
 * Kept composed while the mode is closed, so a picture just taken is saved whatever is pressed next.
 */
@Composable
internal fun PhotoModeHost(
    mode: PhotoMode,
    bridge: Camera3DControlBridge,
    session: GameSession,
    region: WorldRegionInfo?,
    stations: List<StationPlace>,
    sceneMesh: Scene3DMeshData?,
    language: AdvisorLanguage,
    creditLanguage: CreditLanguage,
    onClose: () -> Unit,
) {
    val context = LocalContext.current
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val scope = rememberCoroutineScope()
    val isOpen = mode.isOpen
    val collects = isOpen && session.keepsPostcards
    val postcards by produceState<PhotoPostcards?>(null, collects, region, stations, sceneMesh) {
        // The last land's stay until this one's are read: the camera may move over from one to the other.
        value = if (collects) withContext(Dispatchers.Default) { readPostcards(region, stations, sceneMesh) } else null
    }
    val latestPostcards by rememberUpdatedState(postcards)

    LaunchedEffect(collects, bridge, lifecycle) {
        if (!collects) return@LaunchedEffect
        lifecycle.repeatOnLifecycle(Lifecycle.State.STARTED) {
            var asked: PhotoGuideQuestion? = null
            var askedOf: PhotoPostcards? = null
            while (true) {
                val map = bridge.photo
                val known = latestPostcards
                val sight = if (mode.showsControls && !mode.isTaking) map?.sight() else null
                if (map != null && known != null && sight != null) {
                    val question = PhotoGuideQuestion(sight, map.landmarks(), session.railProgress(), mode.postcardsKept)
                    if (question != asked || known !== askedOf) {
                        asked = question
                        askedOf = known
                        mode.guide(withContext(Dispatchers.Default) { known.guidance(question.sight, question.landmarks, question.progress) })
                    }
                }
                delay(PhotoMode.GUIDE_MILLIS)
            }
        }
    }

    val notice = mode.notice
    LaunchedEffect(notice?.serial) {
        if (notice == null) return@LaunchedEffect
        delay(PhotoMode.NOTICE_MILLIS)
        mode.sayNothing(notice.serial)
    }

    if (!isOpen) return
    PhotoModeBar(
        mode = mode,
        language = language,
        onClose = onClose,
        onShutter = {
            val map = bridge.photo
            if (map != null && mode.beginTaking()) {
                val standing = map.landmarks()
                val app = context.applicationContext
                val credit = DataSourceCreditsCatalog.map3DCorner(region?.regionId, creditLanguage)
                val shutter = PhotoShutter<Bitmap>(
                    take = map::photograph,
                    postcards = { sight ->
                        if (!session.keepsPostcards) emptyList() else withContext(Dispatchers.Default) {
                            val known = latestPostcards ?: readPostcards(region, stations, sceneMesh)
                            known?.capture(sight, standing, session.railProgress())?.postcards.orEmpty().map { it.id }
                        }
                    },
                    keep = session::keepPostcards,
                    save = { picture ->
                        withContext(Dispatchers.IO) {
                            PhotoPictures.save(app.contentResolver, picture, credit, app.resources.displayMetrics.density)
                        }
                    },
                )
                // Neither closing the mode nor the game stops a picture half way.
                scope.launch {
                    val outcome = withContext(NonCancellable) { shutter.press() }
                    mode.taken(outcome.isSaved, outcome.kept, language)
                }
            }
        },
    )
}

private fun GameSession.railProgress(): RailPassportProgress = passport.value.rail?.progress ?: RailPassportProgress.EMPTY

private fun readPostcards(region: WorldRegionInfo?, stations: List<StationPlace>, mesh: Scene3DMeshData?): PhotoPostcards? =
    PhotoPostcards.of(region, SceneGeoFrame.of(region, stations), mesh)
