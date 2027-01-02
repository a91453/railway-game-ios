package io.github.a91453.railwaygame.ui.components

import androidx.annotation.StringRes
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import io.github.a91453.railwaygame.FreePlaySwitchCheck
import io.github.a91453.railwaygame.FreePlaySwitchRefusal
import io.github.a91453.railwaygame.HudLayoutMode
import io.github.a91453.railwaygame.InsolvencyBannerState
import io.github.a91453.railwaygame.InsolvencyGuard
import io.github.a91453.railwaygame.MAP_CREDIT_ROW_DP
import io.github.a91453.railwaygame.NarrowTopHudLayout
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.formatCompactMoney
import io.github.a91453.railwaygame.isLargeFontScale
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import io.github.a91453.railwaygame.ui.theme.inkOn
import java.util.Locale

/*
 * Decision 2485: non-blocking top insolvency countdown and cash-crisis slowdown banner,
 * aligned 1:1 with iOS `HUDView` insolvency pill, `MapAlerts` `.insolvency(days:)` tap-to-loans,
 * and `HighSpeedGuardrailBanner`.
 *
 * Uses only `AlongTheme` high-contrast tokens (`statusRed` on `surfaceCard`/`statusRedBg`,
 * `inkOn(statusRed)` on `statusRed`), >= 48 dp touch targets, adaptive action stacking for
 * large font scales, and verbatim iOS trilingual strings from `strings_insolvency.xml`.
 */

/** Top margin placing [InsolvencyBanner] cleanly beneath the active HUD top bar, and on the 3D map its credit (decision 2564). */
internal fun resolveInsolvencyBannerTopPadding(
    layoutMode: HudLayoutMode,
    narrowTopLayout: NarrowTopHudLayout,
    maxWidth: Dp,
    fontScale: Float,
    belowMapCredit: Boolean = false,
): Dp = (if (belowMapCredit) MAP_CREDIT_ROW_DP.dp else 0.dp) + when (layoutMode) {
    HudLayoutMode.TABLET_FOLDABLE_DOCK -> if (maxWidth >= 900.dp) 68.dp else 112.dp
    HudLayoutMode.PHONE_LANDSCAPE_RAIL -> 62.dp
    HudLayoutMode.NARROW_BOTTOM_SHEET -> when (narrowTopLayout) {
        NarrowTopHudLayout.SINGLE_ROW -> 66.dp
        NarrowTopHudLayout.TWO_ROW -> 118.dp
        NarrowTopHudLayout.STACKED -> if (isLargeFontScale(fontScale)) 136.dp else 118.dp
    }
}

/**
 * Non-blocking top banner rendered whenever an active challenge has an insolvency countdown.
 * Tapping the primary CTA opens the Finance panel directly on the Loans tab. When high-speed
 * auto-slowdown (`>= 60x -> 10x`) fired, also exposes a one-tap speed restore button and a
 * dismiss button for the slowdown header.
 */
@Composable
fun InsolvencyBanner(
    state: InsolvencyBannerState,
    onOpenFinanceLoans: () -> Unit,
    onResumeSpeed: () -> Unit,
    onDismissSlowdown: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val c = AlongTheme.colors
    val policy = rememberPanelLayoutPolicy()
    val quantity = InsolvencyGuard.pluralQuantity(state.daysLeft)
    val countdownLabel = pluralStringResource(R.plurals.insolvency_countdown_fmt, quantity, state.daysLeft)
    val detailText = pluralStringResource(R.plurals.insolvency_cash_crisis_detail_fmt, quantity, state.daysLeft)
    val crisisTitle = stringResource(R.string.insolvency_cash_crisis_title)
    val slowdown = state.slowdown
    val headlineText = if (slowdown != null) {
        stringResource(
            R.string.insolvency_slowdown_headline_fmt,
            InsolvencyGuard.speedLabel(slowdown.previousSpeed),
            InsolvencyGuard.speedLabel(slowdown.slowedTo),
        )
    } else {
        countdownLabel
    }

    val containerColor = if (state.isCritical) c.statusRedBg else c.surfaceCard
    val borderColor = if (state.isCritical) c.statusRed else c.statusRed.copy(alpha = 0.65f)
    val detailColor = if (state.isCritical) c.statusRed else c.textSecondary
    val shape = RoundedCornerShape(14.dp)

    Surface(
        modifier = modifier
            .widthIn(max = 440.dp)
            .fillMaxWidth()
            .testTag("insolvency-banner")
            .semantics {
                liveRegion = LiveRegionMode.Polite
            },
        shape = shape,
        color = containerColor,
        border = BorderStroke(if (state.isCritical) 1.5.dp else 1.dp, borderColor),
        shadowElevation = 6.dp,
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .height(IntrinsicSize.Min),
        ) {
            // Leading error stripe mirroring iOS `HighSpeedGuardrailBanner` (6 pt leading bar).
            Box(
                modifier = Modifier
                    .width(6.dp)
                    .fillMaxHeight()
                    .background(c.statusRed),
            )
            Column(
                modifier = Modifier
                    .weight(1f)
                    .padding(start = 12.dp, end = if (slowdown != null) 4.dp else 12.dp, top = 10.dp, bottom = 10.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                    verticalAlignment = Alignment.Top,
                ) {
                    Box(
                        modifier = Modifier
                            .size(28.dp)
                            .clip(CircleShape)
                            .background(c.statusRed)
                            .semantics { contentDescription = crisisTitle },
                        contentAlignment = Alignment.Center,
                    ) {
                        AlongGlyphIcon(
                            glyph = AlongGlyph.Bell,
                            tint = inkOn(c.statusRed),
                            size = 15.dp,
                        )
                    }
                    Column(
                        modifier = Modifier
                            .weight(1f)
                            .padding(end = if (slowdown != null) 0.dp else 4.dp),
                        verticalArrangement = Arrangement.spacedBy(2.dp),
                    ) {
                        Text(
                            text = headlineText,
                            color = c.statusRed,
                            style = AlongTheme.typography.cardTitle.copy(fontWeight = FontWeight.Bold),
                            maxLines = policy.titleMaxLines,
                            overflow = TextOverflow.Ellipsis,
                        )
                        Text(
                            text = detailText,
                            color = detailColor,
                            style = AlongTheme.typography.bodyCompact,
                            maxLines = policy.bodyMaxLines,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                    if (slowdown != null) {
                        val dismissLabel = stringResource(R.string.insolvency_dismiss_slowdown)
                        AlongTouchTargetBox(
                            onClick = onDismissSlowdown,
                            modifier = Modifier.semantics { contentDescription = dismissLabel },
                        ) {
                            AlongGlyphIcon(
                                glyph = AlongGlyph.Close,
                                tint = detailColor,
                                size = 14.dp,
                            )
                        }
                    }
                }

                val openFinanceLabel = stringResource(R.string.insolvency_open_finance)
                val resumeLabel = slowdown?.let {
                    stringResource(R.string.insolvency_resume_speed_fmt, InsolvencyGuard.speedLabel(it.previousSpeed))
                }
                val actionRowModifier = Modifier
                    .fillMaxWidth()
                    .padding(end = if (slowdown != null) 8.dp else 0.dp)

                if (resumeLabel != null && policy.stackActionButtons) {
                    Column(
                        modifier = actionRowModifier,
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        AlongActionButton(
                            text = openFinanceLabel,
                            style = CtaStyle.TEAL,
                            modifier = Modifier.fillMaxWidth(),
                            onClick = onOpenFinanceLoans,
                        )
                        AlongActionButton(
                            text = resumeLabel,
                            style = CtaStyle.SECONDARY,
                            modifier = Modifier.fillMaxWidth(),
                            onClick = onResumeSpeed,
                        )
                    }
                } else {
                    Row(
                        modifier = actionRowModifier,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        AlongActionButton(
                            text = openFinanceLabel,
                            style = CtaStyle.TEAL,
                            modifier = if (resumeLabel != null) Modifier.weight(1f) else Modifier.fillMaxWidth(),
                            onClick = onOpenFinanceLoans,
                        )
                        if (resumeLabel != null) {
                            AlongActionButton(
                                text = resumeLabel,
                                style = CtaStyle.SECONDARY,
                                modifier = Modifier.weight(1f),
                                onClick = onResumeSpeed,
                            )
                        }
                    }
                }
            }
        }
    }
}

/**
 * Compact high-contrast insolvency capsule matching iOS `HUDView`'s `hud.insolvency` badge
 * (`statusRed` fill with WCAG AA `inkOn(statusRed)` text).
 */
@Composable
internal fun InsolvencyCountdownPill(
    daysLeft: Long,
    modifier: Modifier = Modifier,
) {
    val c = AlongTheme.colors
    val quantity = InsolvencyGuard.pluralQuantity(daysLeft)
    Text(
        text = pluralStringResource(R.plurals.insolvency_countdown_fmt, quantity, daysLeft),
        color = inkOn(c.statusRed),
        style = AlongTheme.typography.microLabel.copy(fontWeight = FontWeight.Bold),
        maxLines = 1,
        softWrap = false,
        overflow = TextOverflow.Ellipsis,
        modifier = modifier
            .background(c.statusRed, CircleShape)
            .padding(horizontal = 7.dp, vertical = 2.dp),
    )
}

/**
 * Resource mapping for iOS `GameSession.setEconomyMode(_:)` confirmation, success, and the
 * five anti-escape refusal messages (`strings_insolvency.xml`). Ready for any Settings or
 * Economy switch UI that calls `GameSession.evaluateFreePlaySwitch`.
 */
internal object FreePlaySwitchResources {
    @StringRes
    fun switchTitleRes(): Int = R.string.free_play_switch_title

    @StringRes
    fun switchConfirmRes(): Int = R.string.free_play_switch_confirm

    @StringRes
    fun switchedSuccessRes(): Int = R.string.free_play_switched_success

    @StringRes
    fun refusalMessageRes(reason: FreePlaySwitchRefusal): Int = when (reason) {
        FreePlaySwitchRefusal.CANNOT_RETURN_TO_MANAGEMENT -> R.string.free_play_refuse_not_free
        FreePlaySwitchRefusal.SCENARIO_ACTIVE -> R.string.free_play_refuse_challenge_locked
        FreePlaySwitchRefusal.IN_THE_RED -> R.string.free_play_refuse_in_the_red
        FreePlaySwitchRefusal.REVOLVING_LOAN_OWED -> R.string.free_play_refuse_revolving_loan_fmt
        FreePlaySwitchRefusal.TERM_LOANS_OUTSTANDING -> R.string.free_play_refuse_term_loans_fmt
    }

    @Composable
    fun formatResult(check: FreePlaySwitchCheck, locale: Locale): String? = when (check) {
        FreePlaySwitchCheck.Unchanged -> null
        FreePlaySwitchCheck.Allowed -> stringResource(switchedSuccessRes())
        is FreePlaySwitchCheck.Refused -> when (check.reason) {
            FreePlaySwitchRefusal.REVOLVING_LOAN_OWED,
            FreePlaySwitchRefusal.TERM_LOANS_OUTSTANDING,
            -> stringResource(refusalMessageRes(check.reason), formatCompactMoney(check.owedCents, locale))
            FreePlaySwitchRefusal.CANNOT_RETURN_TO_MANAGEMENT,
            FreePlaySwitchRefusal.SCENARIO_ACTIVE,
            FreePlaySwitchRefusal.IN_THE_RED,
            -> stringResource(refusalMessageRes(check.reason))
        }
    }
}
