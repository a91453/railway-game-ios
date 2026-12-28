package io.github.a91453.railwaygame.ui.panels

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.ContextWrapper
import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import io.github.a91453.railwaygame.AdvisorLanguage
import io.github.a91453.railwaygame.PanelHeader
import io.github.a91453.railwaygame.RailPassportPresenter
import io.github.a91453.railwaygame.RailPassportPresenter.PostcardDetail
import io.github.a91453.railwaygame.RailPassportPresenter.StampDetail
import io.github.a91453.railwaygame.ui.components.AlongActionButton
import io.github.a91453.railwaygame.ui.components.AlongGlyph
import io.github.a91453.railwaygame.ui.components.AlongGlyphIcon
import io.github.a91453.railwaygame.ui.components.AlongMeterBar
import io.github.a91453.railwaygame.ui.components.CtaStyle
import io.github.a91453.railwaygame.ui.theme.AlongTheme

// Decision 2339: a city stamp's page and a landmark postcard's, over the railway passport's
// (iOS's `RailPassportDetailSheet`). What they say is RailPassportPresenter's.

/** A city's stamp, large, how far it is, and the stations and postcards that count for it. */
@Composable
internal fun RailPassportStampDialog(detail: StampDetail, language: AdvisorLanguage, onClose: () -> Unit) {
    val c = AlongTheme.colors
    val stamp = detail.stamp
    DetailDialog(AlongGlyph.Star, RailPassportPresenter.stampPageTitle(language), detail.region, onClose) {
        Column(
            modifier = Modifier.fillMaxWidth().semantics(mergeDescendants = true) {},
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            StampMark(stamp.frame, stamp.emblem, stamp.isUnlocked, side = 132.dp)
            Text(
                text = stamp.name,
                color = c.textPrimary,
                style = AlongTheme.typography.panelTitle,
                textAlign = TextAlign.Center,
                modifier = Modifier.semantics { heading() },
            )
            stamp.emblemLabel?.let { Text(text = it, color = c.textSecondary, style = AlongTheme.typography.bodyCompact) }
            Badge(stamp.state, stamp.isUnlocked)
        }
        PassportCard {
            HeadingRow(detail.hintTitle, detail.percent)
            AlongMeterBar(
                fraction = stamp.share.toFloat(), fillColor = if (stamp.isUnlocked) c.statusGreen else c.accentTeal, trackColor = c.surfaceChip,
            )
            for (goal in detail.goals) CheckRow(goal.title, goal.figure, goal.isDone)
            Body(detail.hint)
        }
        PassportCard {
            HeadingRow(detail.rewardTitle)
            Body(detail.reward)
        }
        PassportCard {
            HeadingRow(detail.stationsTitle)
            Body(detail.stationsLine)
            detail.stations?.let { Text(text = it, color = c.textPrimary, style = AlongTheme.typography.bodyCompact) }
        }
        // East Taiwan has none.
        if (detail.spots.isNotEmpty()) {
            PassportCard {
                HeadingRow(detail.postcards.title, detail.postcards.figure)
                for (spot in detail.spots) CheckRow(spot.title, spot.state, spot.isCollected)
            }
        }
    }
}

/** A landmark's postcard as a card with its postmark, how to frame it, and the way to send it. */
@Composable
internal fun RailPassportPostcardDialog(detail: PostcardDetail, language: AdvisorLanguage, onClose: () -> Unit) {
    val c = AlongTheme.colors
    val context = LocalContext.current
    DetailDialog(AlongGlyph.PhotoCamera, RailPassportPresenter.postcardPageTitle(language), detail.region, onClose) {
        PostcardCard(detail)
        PassportCard {
            HeadingRow(detail.guideTitle)
            for (advice in detail.guide) {
                Row(
                    modifier = Modifier.fillMaxWidth().semantics(mergeDescendants = true) {},
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Text(text = advice.title, color = c.textSecondary, style = AlongTheme.typography.bodyCompact, modifier = Modifier.weight(1f))
                    Text(
                        text = advice.value,
                        color = c.textPrimary,
                        style = AlongTheme.typography.bodyCompact,
                        fontWeight = FontWeight.SemiBold,
                        textAlign = TextAlign.End,
                        modifier = Modifier.weight(1f),
                    )
                }
            }
        }
        PassportCard {
            HeadingRow(detail.tipTitle)
            Body(detail.postcard.tip)
        }
        AlongActionButton(
            text = detail.shareLabel,
            style = CtaStyle.TEAL,
            modifier = Modifier.fillMaxWidth(),
            onClick = { context.sharePostcardText(detail) },
        )
    }
}

/** The card itself, three wide for two tall or as tall as its words: the landmark on the left, the city's postmark on the right. */
@Composable
private fun PostcardCard(detail: PostcardDetail) {
    val c = AlongTheme.colors
    val postcard = detail.postcard
    val stamp = detail.stamp
    val edge = if (postcard.isCollected) stampInk(stamp.frame, c) else c.textTertiary
    val paper = RoundedCornerShape(10.dp)
    BoxWithConstraints(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = maxWidth / 1.5f)
                .height(IntrinsicSize.Min)
                .clip(paper)
                .background(c.surfaceInset)
                .border(1.dp, c.divider, paper)
                .drawBehind {
                    // The printed edge inside the paper's.
                    val gap = 8.dp.toPx()
                    val dashes = if (postcard.isCollected) null else PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 4.dp.toPx()))
                    drawRoundRect(
                        color = edge,
                        topLeft = Offset(gap, gap),
                        size = Size(size.width - 2 * gap, size.height - 2 * gap),
                        cornerRadius = CornerRadius(6.dp.toPx()),
                        style = Stroke(width = 1.5.dp.toPx(), pathEffect = dashes),
                    )
                }
                .padding(20.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Column(modifier = Modifier.weight(1f).fillMaxHeight(), verticalArrangement = Arrangement.spacedBy(5.dp)) {
                Badge(detail.badge, postcard.isCollected)
                Spacer(Modifier.weight(1f))
                Text(
                    text = postcard.title,
                    color = c.textPrimary,
                    style = AlongTheme.typography.panelTitle,
                    modifier = Modifier.semantics { heading() },
                )
                Text(text = detail.region, color = c.textSecondary, style = AlongTheme.typography.bodyCompact)
                Text(text = postcard.settings, color = c.textPrimary, style = AlongTheme.typography.chipLabel)
            }
            Box(Modifier.width(1.dp).fillMaxHeight().background(c.divider))
            Column(
                modifier = Modifier.width(96.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                StampMark(stamp.frame, stamp.emblem, stamp.isUnlocked, side = 76.dp)
                Text(text = stamp.name, color = c.textSecondary, style = AlongTheme.typography.microLabel, textAlign = TextAlign.Center)
            }
        }
    }
}

/** A page over the passport's, with its title and a way to close it. */
@Composable
private fun DetailDialog(glyph: AlongGlyph, title: String, subtitle: String, onClose: () -> Unit, content: @Composable ColumnScope.() -> Unit) {
    val c = AlongTheme.colors
    val shape = RoundedCornerShape(16.dp)
    Dialog(onDismissRequest = onClose, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Column(
            modifier = Modifier
                .padding(16.dp)
                .widthIn(max = 520.dp)
                .fillMaxWidth()
                .clip(shape)
                .background(c.surfaceCard)
                .border(1.dp, c.divider, shape)
                .padding(14.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            PanelHeader(glyph = glyph, title = title, subtitle = subtitle, onClose = onClose)
            Column(
                modifier = Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(10.dp),
                content = content,
            )
        }
    }
}

@Composable
private fun HeadingRow(title: String, figure: String? = null) {
    val c = AlongTheme.colors
    Row(
        modifier = Modifier.fillMaxWidth().semantics(mergeDescendants = true) { heading() },
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Text(text = title, color = c.textPrimary, style = AlongTheme.typography.cardTitle, modifier = Modifier.weight(1f))
        figure?.let { Text(text = it, color = c.textPrimary, style = AlongTheme.typography.metricValue) }
    }
}

@Composable
private fun Body(text: String) = Text(text = text, color = AlongTheme.colors.textSecondary, style = AlongTheme.typography.bodyCompact)

/** Done or still to do, in a word. */
@Composable
private fun Badge(text: String, isDone: Boolean) {
    val c = AlongTheme.colors
    Row(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
        if (isDone) AlongGlyphIcon(glyph = AlongGlyph.Check, tint = c.statusGreen, size = 14.dp)
        Text(text = text, color = if (isDone) c.statusGreen else c.textSecondary, style = AlongTheme.typography.chipLabel)
    }
}

/** One thing that counts for a stamp, and whether it is done. */
@Composable
private fun CheckRow(title: String, figure: String, isDone: Boolean) {
    val c = AlongTheme.colors
    Row(
        modifier = Modifier.fillMaxWidth().semantics(mergeDescendants = true) {},
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.width(16.dp)) { if (isDone) AlongGlyphIcon(glyph = AlongGlyph.Check, tint = c.statusGreen, size = 16.dp) }
        Text(text = title, color = c.textPrimary, style = AlongTheme.typography.bodyCompact, modifier = Modifier.weight(1f))
        Text(text = figure, color = if (isDone) c.statusGreen else c.textSecondary, style = AlongTheme.typography.chipLabel)
    }
}

/** The system's share sheet with the card in words. Where there is no screen to show it from, or nothing to send with, nothing happens. */
private fun Context.sharePostcardText(detail: PostcardDetail) {
    val activity = activity() ?: return
    val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, detail.shareText)
    try {
        activity.startActivity(Intent.createChooser(send, detail.shareLabel))
    } catch (_: ActivityNotFoundException) {
        // Nothing here sends text.
    }
}

private tailrec fun Context.activity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.activity()
    else -> null
}
