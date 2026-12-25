package io.github.a91453.railwaygame.ui.panels

import android.content.Context
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.data.BundledLicense
import io.github.a91453.railwaygame.data.CreditLanguage
import io.github.a91453.railwaygame.data.DataSourceCreditEntry
import io.github.a91453.railwaygame.data.DataSourceCreditSection
import io.github.a91453.railwaygame.data.DataSourceCreditsCatalog
import io.github.a91453.railwaygame.ui.components.AlongActionButton
import io.github.a91453.railwaygame.ui.components.CtaStyle
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Decision 1762: the credits' language, from the screen's locale ("zh", "ja", anything else English). */
@Composable
internal fun rememberCreditLanguage(): CreditLanguage {
    // Read from the configuration, so a change of language recomposes.
    val locales = LocalConfiguration.current.locales
    return CreditLanguage.of(if (locales.isEmpty) null else locales[0].language)
}

/** The least height of a control a finger can reach (decision 1762: links, expanders, licence buttons). */
private const val TOUCH_TARGET_DP = 48

/**
 * Decision 1762: every data source and bundled library by section, the open
 * map's region first and open, the others folded; each with its notice, its
 * links ([onOpenUrl]) and, for a library, its licence text read offline.
 */
@Composable
internal fun DataSourceCreditSections(activeRegionId: String?, onOpenUrl: (String) -> Unit) {
    val language = rememberCreditLanguage()
    val activeId = DataSourceCreditsCatalog.regionSectionId(activeRegionId)
    var openLicense by remember { mutableStateOf<BundledLicense?>(null) }
    for (section in DataSourceCreditsCatalog.orderedFor(activeRegionId)) {
        CreditSectionCard(
            section = section,
            language = language,
            isActiveRegion = section.id == activeId,
            onOpenUrl = onOpenUrl,
            onOpenLicense = { openLicense = it },
        )
    }
    openLicense?.let { license ->
        LicenseTextDialog(license = license, onDismiss = { openLicense = null })
    }
}

@Composable
private fun CreditSectionCard(
    section: DataSourceCreditSection,
    language: CreditLanguage,
    isActiveRegion: Boolean,
    onOpenUrl: (String) -> Unit,
    onOpenLicense: (BundledLicense) -> Unit,
) {
    val c = AlongTheme.colors
    var expanded by rememberSaveable(section.id.name) { mutableStateOf(isActiveRegion) }
    val expandedText = stringResource(R.string.sources_section_expanded)
    val collapsedText = stringResource(R.string.sources_section_collapsed)
    val expandAction = stringResource(R.string.a11y_expand)
    val collapseAction = stringResource(R.string.a11y_collapse)
    Surface(
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(12.dp),
        color = c.surfaceInset,
        border = BorderStroke(1.dp, if (isActiveRegion) c.accentTeal else c.divider),
    ) {
        Column(modifier = Modifier.padding(horizontal = 10.dp, vertical = 4.dp)) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = TOUCH_TARGET_DP.dp)
                    .clickable(
                        role = Role.Button,
                        onClickLabel = if (expanded) collapseAction else expandAction,
                    ) { expanded = !expanded }
                    .semantics {
                        heading()
                        stateDescription = if (expanded) expandedText else collapsedText
                    },
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Text(
                    text = section.title.of(language),
                    color = c.textPrimary,
                    style = AlongTheme.typography.cardTitle.copy(fontSize = 13.sp, fontWeight = FontWeight.Bold),
                    modifier = Modifier.weight(1f),
                )
                if (isActiveRegion) {
                    Text(
                        text = stringResource(R.string.sources_active_map_badge),
                        color = c.accentTeal,
                        style = AlongTheme.typography.microLabel.copy(fontWeight = FontWeight.Bold),
                    )
                }
                Text(
                    text = if (expanded) "▾" else "▸",
                    color = c.textSecondary,
                    style = AlongTheme.typography.cardTitle,
                    modifier = Modifier.clearAndSetSemantics {},
                )
            }
            if (expanded) {
                Column(
                    modifier = Modifier.padding(bottom = 8.dp),
                    verticalArrangement = Arrangement.spacedBy(7.dp),
                ) {
                    section.credits.forEachIndexed { index, credit ->
                        if (index > 0) Box(Modifier.fillMaxWidth().height(1.dp).background(c.divider))
                        CreditEntry(credit, language, onOpenUrl, onOpenLicense)
                    }
                    // Decision 1973: who processed the Japanese data, under both Japanese maps.
                    section.footer?.let { footer ->
                        Box(Modifier.fillMaxWidth().height(1.dp).background(c.divider))
                        Text(
                            text = footer.of(language),
                            color = c.textSecondary,
                            style = AlongTheme.typography.microLabel,
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun CreditEntry(
    credit: DataSourceCreditEntry,
    language: CreditLanguage,
    onOpenUrl: (String) -> Unit,
    onOpenLicense: (BundledLicense) -> Unit,
) {
    val c = AlongTheme.colors
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        // A credit is read whole: never cut short.
        Text(
            text = credit.title.of(language),
            color = c.textPrimary,
            style = AlongTheme.typography.cardTitle.copy(fontSize = 13.sp),
        )
        Text(
            text = credit.detail.of(language),
            color = c.textSecondary,
            style = AlongTheme.typography.bodyCompact,
        )
        Text(
            text = credit.notice.of(language),
            color = c.textTertiary,
            style = AlongTheme.typography.microLabel,
        )
        val openInBrowserLabel = stringResource(R.string.a11y_open_in_browser)
        for (link in credit.links) {
            Box(
                contentAlignment = Alignment.CenterStart,
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = TOUCH_TARGET_DP.dp)
                    .clickable(role = Role.Button, onClickLabel = openInBrowserLabel) { onOpenUrl(link.url) },
            ) {
                Text(
                    text = link.title.of(language),
                    color = c.accentTeal,
                    style = AlongTheme.typography.bodyCompact.copy(textDecoration = TextDecoration.Underline),
                )
            }
        }
        for (license in credit.licenses) {
            AlongActionButton(
                text = stringResource(R.string.sources_view_license),
                style = CtaStyle.SECONDARY,
                modifier = Modifier.fillMaxWidth().heightIn(min = TOUCH_TARGET_DP.dp),
                onClick = { onOpenLicense(license) },
            )
        }
    }
}

/** Reads a licence text the app carries, `null` when it cannot be read. */
private fun readBundledLicense(context: Context, license: BundledLicense): String? =
    runCatching {
        context.assets.open(license.assetPath).use { it.readBytes().toString(Charsets.UTF_8) }
    }.getOrNull()

/** Decision 1762: a licence text in full, read from the app's own assets, with no network. */
@Composable
private fun LicenseTextDialog(license: BundledLicense, onDismiss: () -> Unit) {
    val c = AlongTheme.colors
    val context = LocalContext.current
    var text by remember(license.id) { mutableStateOf<String?>(null) }
    var failed by remember(license.id) { mutableStateOf(false) }
    LaunchedEffect(license.id) {
        val read = withContext(Dispatchers.IO) { readBundledLicense(context, license) }
        text = read
        failed = read == null
    }
    Dialog(onDismissRequest = onDismiss) {
        Surface(
            modifier = Modifier.fillMaxWidth(),
            shape = RoundedCornerShape(14.dp),
            color = c.surfaceCard,
            border = BorderStroke(1.dp, c.borderSubtle),
        ) {
            Column(
                modifier = Modifier.padding(12.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Text(
                    text = license.title,
                    color = c.textPrimary,
                    style = AlongTheme.typography.cardTitle.copy(fontSize = 14.sp, fontWeight = FontWeight.Bold),
                    modifier = Modifier.semantics { heading() },
                )
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .weight(1f, fill = false)
                        .heightIn(max = 520.dp)
                        .verticalScroll(rememberScrollState()),
                ) {
                    Text(
                        text = when {
                            failed -> stringResource(R.string.sources_license_unavailable)
                            else -> text ?: ""
                        },
                        color = c.textSecondary,
                        style = AlongTheme.typography.microLabel,
                    )
                }
                AlongActionButton(
                    text = stringResource(R.string.sources_license_close),
                    style = CtaStyle.SECONDARY,
                    modifier = Modifier.fillMaxWidth().heightIn(min = TOUCH_TARGET_DP.dp),
                    onClick = onDismiss,
                )
            }
        }
    }
}
