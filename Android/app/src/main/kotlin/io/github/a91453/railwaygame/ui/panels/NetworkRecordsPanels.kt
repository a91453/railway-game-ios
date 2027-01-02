package io.github.a91453.railwaygame.ui.panels

import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.InputTransformation
import androidx.compose.foundation.text.input.TextFieldLineLimits
import androidx.compose.foundation.text.input.maxLengthTrim
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.layer.GraphicsLayer
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import io.github.a91453.railwaygame.AdvisorLanguage
import io.github.a91453.railwaygame.MIN_TOUCH_TARGET_DP
import io.github.a91453.railwaygame.NetworkRecords
import io.github.a91453.railwaygame.OperationalAdvisorLanguage
import io.github.a91453.railwaygame.PostcardMapStyle
import io.github.a91453.railwaygame.PostcardPicture
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.data.DataSourceCreditsCatalog
import io.github.a91453.railwaygame.ui.components.AlongSegmentedTabs
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import java.io.File
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

// Decision 2034: the two panels of the network's records (decision 2028) and
// its postcard (decision 2030), and the postcard's way to other apps.

/** What the records and the postcard read and do; the screen keeps it, so going from one to the other keeps it too. */
class NetworkRecordsProps(
    /** `null` while the network is read and compared. */
    val records: NetworkRecords?,
    /** As the player wrote it; kept on the device and never in a save. */
    val companyName: String = "",
    val onCompanyNameChange: (String) -> Unit = {},
    /** The card the player chose, light or dark; `null` for the app's own. */
    val cardDark: Boolean? = null,
    val onCardDarkChange: (Boolean) -> Unit = {},
    /** Decision 2413: the route map, or the lines where they run. */
    val mapStyle: PostcardMapStyle = PostcardMapStyle.STANDARD,
    val onMapStyleChange: (PostcardMapStyle) -> Unit = {},
    /** While the player writes, the keyboard's letters are not the map's shortcuts. */
    val onWritingChange: (Boolean) -> Unit = {},
    val onOpenRecords: () -> Unit = {},
    val onOpenPostcard: () -> Unit = {},
    val onLocate: (NetworkExtremesPresentation.Target) -> Unit = {},
    val onClose: () -> Unit = {},
)

/** The longest name kept as written; the card itself shows [NetworkPostcardModel.COMPANY_NAME_LIMIT] characters of it. */
private const val COMPANY_NAME_KEPT = 200

@Composable
private fun rememberRecordsLanguage(): AdvisorLanguage {
    val locales = LocalConfiguration.current.locales
    return OperationalAdvisorLanguage.of(if (locales.isEmpty) null else locales[0].language)
}

@Composable
internal fun NetworkRecordsPanelLeaf(props: NetworkRecordsProps) {
    val language = rememberRecordsLanguage()
    val records = props.records ?: return RecordsWaiting(stringResource(R.string.network_records_title), props.onClose)
    val presentation = remember(records, language) { buildNetworkExtremesPresentation(records.extremes, language) }
    NetworkExtremesPanel(
        presentation = presentation,
        onClose = props.onClose,
        lineColors = records.lineColors,
        onLocate = props.onLocate,
    )
}

@Composable
internal fun NetworkPostcardPanelLeaf(props: NetworkRecordsProps) {
    val language = rememberRecordsLanguage()
    val records = props.records ?: return RecordsWaiting(stringResource(R.string.postcard_title), props.onClose)
    val region = records.snapshot.region
    val mapName = region?.regionId?.let { stringResource(regionNameRes(it)) }.orEmpty()
    val gameName = stringResource(R.string.app_name)
    val creditLanguage = rememberCreditLanguage()
    val poster = rememberPostcardMap(records, props.mapStyle)
    val model = remember(records, props.companyName, language, mapName, gameName, creditLanguage, props.mapStyle) {
        // The stations, the track and their names are the real ones: the credit the network overview owes,
        // with its water's too where the sea is drawn.
        val hasSea = props.mapStyle == PostcardMapStyle.GEOGRAPHIC
        val credit = if (region == null) "" else DataSourceCreditsCatalog.networkOverviewCorner(region.regionId, creditLanguage, hasBaseMap = hasSea)
        buildNetworkPostcardModel(records.postcardInput(props.companyName, mapName, gameName, credit), language, props.mapStyle)
    }
    val dark = props.cardDark ?: AlongTheme.colors.isDark
    val context = LocalContext.current
    val picture = rememberGraphicsLayer()
    val scope = rememberCoroutineScope()
    var isSharing by remember { mutableStateOf(false) }
    var hasFailed by remember { mutableStateOf(false) }

    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        ExtremesHeader(model.subtitle, props.onClose)
        NetworkPostcardCard(
            model = model,
            onOpenExtremes = props.onOpenRecords,
            onShare = {
                isSharing = true
                hasFailed = false
                scope.launch {
                    try {
                        hasFailed = !PostcardPicture.share(
                            make = { picture.writeTo(context.cacheDir) },
                            handOn = { file -> context.sharePostcard(file, model) },
                        )
                    } finally {
                        isSharing = false
                    }
                }
            },
            // Not before the map is on it.
            canShare = !isSharing && poster != null,
            dark = dark,
            face = Modifier.recordedInto(picture),
            poster = poster,
        ) {
            CompanyNameField(props.companyName, props.onCompanyNameChange, props.onWritingChange)
            PostcardModeToggle(props.mapStyle, language, props.onMapStyleChange)
            PostcardLook(dark, props.onCardDarkChange)
            if (hasFailed) {
                Text(
                    text = stringResource(R.string.postcard_share_failed),
                    color = AlongTheme.colors.statusRed,
                    style = AlongTheme.typography.bodyCompact,
                    modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
                )
            }
        }
    }
}

/** While the network is read, which a large one takes a moment for. */
@Composable
private fun RecordsWaiting(title: String, onClose: () -> Unit) {
    val waiting = stringResource(R.string.network_records_waiting)
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        ExtremesHeader(title, onClose)
        Box(modifier = Modifier.fillMaxWidth().padding(vertical = 32.dp), contentAlignment = Alignment.Center) {
            CircularProgressIndicator(color = AlongTheme.colors.accentTeal, modifier = Modifier.semantics { contentDescription = waiting })
        }
    }
}

@Composable
private fun CompanyNameField(name: String, onChange: (String) -> Unit, onWritingChange: (Boolean) -> Unit) {
    val c = AlongTheme.colors
    val label = stringResource(R.string.postcard_company_name)
    val focus = LocalFocusManager.current
    val written = rememberTextFieldState(name)
    val latestOnChange by rememberUpdatedState(onChange)
    LaunchedEffect(written) { snapshotFlow { written.text.toString() }.drop(1).collect { latestOnChange(it) } }
    val latestOnWritingChange by rememberUpdatedState(onWritingChange)
    // A field taken away while it is written in does not say so itself.
    DisposableEffect(Unit) { onDispose { latestOnWritingChange(false) } }
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(text = label, color = c.textSecondary, style = AlongTheme.typography.chipLabel)
        BasicTextField(
            state = written,
            lineLimits = TextFieldLineLimits.SingleLine,
            inputTransformation = InputTransformation.maxLengthTrim(COMPANY_NAME_KEPT),
            textStyle = AlongTheme.typography.bodyCompact.copy(color = c.textPrimary),
            cursorBrush = SolidColor(c.accentTeal),
            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
            onKeyboardAction = { focus.clearFocus() },
            modifier = Modifier
                .fillMaxWidth()
                .onFocusChanged { latestOnWritingChange(it.isFocused) }
                .semantics { contentDescription = label },
            decorator = { field ->
                val shape = RoundedCornerShape(10.dp)
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(min = MIN_TOUCH_TARGET_DP)
                        .background(c.surfaceInset, shape)
                        .border(1.dp, c.borderStrong, shape)
                        .padding(horizontal = 12.dp, vertical = 8.dp),
                    contentAlignment = Alignment.CenterStart,
                ) {
                    if (written.text.isEmpty()) {
                        Text(
                            text = stringResource(R.string.postcard_company_name_default),
                            color = c.textTertiary,
                            style = AlongTheme.typography.bodyCompact,
                        )
                    }
                    field()
                }
            },
        )
    }
}

@Composable
private fun PostcardLook(dark: Boolean, onChange: (Boolean) -> Unit) {
    Column {
        Text(
            text = stringResource(R.string.postcard_appearance),
            color = AlongTheme.colors.textSecondary,
            style = AlongTheme.typography.chipLabel,
        )
        AlongSegmentedTabs(
            tabs = listOf(stringResource(R.string.postcard_light), stringResource(R.string.postcard_dark)),
            selectedIndex = if (dark) 1 else 0,
            onSelect = { onChange(it == 1) },
        )
    }
}

/** Draws as before, through [picture], which then holds the same card at the size it is shared in. */
private fun Modifier.recordedInto(picture: GraphicsLayer): Modifier = drawWithContent {
    val larger = PostcardPicture.scale(size.width, size.height)
    val whole = IntSize((size.width * larger).roundToInt().coerceAtLeast(1), (size.height * larger).roundToInt().coerceAtLeast(1))
    picture.record(size = whole) {
        scale(larger, pivot = Offset.Zero) { this@drawWithContent.drawContent() }
    }
    scale(1 / larger, pivot = Offset.Zero) { drawLayer(picture) }
}

private suspend fun GraphicsLayer.writeTo(cacheDir: File): File? {
    val bitmap = toImageBitmap().asAndroidBitmap()
    return withContext(Dispatchers.IO) {
        PostcardPicture.write(cacheDir, System.currentTimeMillis()) { out -> bitmap.compress(Bitmap.CompressFormat.PNG, 100, out) }
    }
}

/** The system's share sheet with the picture and the card in words; the app chosen may read this one file and nothing else. */
private fun Context.sharePostcard(picture: File, model: NetworkPostcardModel) {
    val uri = FileProvider.getUriForFile(this, "$packageName.shared", picture)
    val send = Intent(Intent.ACTION_SEND)
        .setType(PostcardPicture.MIME_TYPE)
        .putExtra(Intent.EXTRA_STREAM, uri)
        .putExtra(Intent.EXTRA_TEXT, model.shareCaption())
        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    // The share sheet shows the picture from here, and the permission goes with it.
    send.clipData = ClipData.newRawUri(model.title, uri)
    startActivity(Intent.createChooser(send, model.shareLabel))
}
