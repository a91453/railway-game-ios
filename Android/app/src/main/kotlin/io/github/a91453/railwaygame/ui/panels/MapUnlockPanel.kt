package io.github.a91453.railwaygame.ui.panels

import androidx.activity.compose.LocalActivity
import androidx.annotation.StringRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import io.github.a91453.railwaygame.IapPurchaseVerdict
import io.github.a91453.railwaygame.IapRegion
import io.github.a91453.railwaygame.IapRestoreOutcome
import io.github.a91453.railwaygame.LaunchRegions
import io.github.a91453.railwaygame.PlayBillingCoordinator
import io.github.a91453.railwaygame.PlayBillingSnapshot
import io.github.a91453.railwaygame.PlayEntitlementLossCause
import io.github.a91453.railwaygame.PlayProductState
import io.github.a91453.railwaygame.PlayPurchaseFailure
import io.github.a91453.railwaygame.PlayRegionAccessOrigin
import io.github.a91453.railwaygame.PlayStorePhase
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.ui.components.AlongActionButton
import io.github.a91453.railwaygame.ui.components.AlongFloatingCard
import io.github.a91453.railwaygame.ui.components.AlongGlyph
import io.github.a91453.railwaygame.ui.components.CtaStyle
import io.github.a91453.railwaygame.ui.theme.AlongTheme

// Decision 2556: the all-maps unlock's purchase page, its part of the settings and the
// notice that it was lost (iOS's `MapUnlockSheet` and `MapUnlockRow`). None of it is
// there while the paywall is off. What is shown is [MapUnlockPresenter]'s, tested on the JVM.

/** One line about a purchase or a restore. */
internal data class MapUnlockNotice(@StringRes val text: Int, val tone: Tone) {
    enum class Tone { NEUTRAL, GOOD, BAD }
}

/** The purchase page's first button. */
internal enum class MapUnlockAction { PLAY, BUY, PRICE_LOADING, RELOAD_PRICE, NONE }

internal object MapUnlockPresenter {
    /** What the last purchase or restore came to, or what is running; `null` when there is nothing to say. */
    fun notice(store: PlayBillingSnapshot): MapUnlockNotice? {
        fun neutral(@StringRes text: Int) = MapUnlockNotice(text, MapUnlockNotice.Tone.NEUTRAL)
        fun good(@StringRes text: Int) = MapUnlockNotice(text, MapUnlockNotice.Tone.GOOD)
        fun bad(@StringRes text: Int) = MapUnlockNotice(text, MapUnlockNotice.Tone.BAD)
        if (store.isBusy) return neutral(R.string.unlock_waiting)
        // Whatever else was asked since, the purchase that waits is what matters.
        if (store.isAwaitingApproval) return neutral(R.string.unlock_result_pending)
        return when (val phase = store.phase) {
            PlayStorePhase.Idle, PlayStorePhase.Purchasing, PlayStorePhase.Restoring, PlayStorePhase.AwaitingApproval -> null
            PlayStorePhase.PurchaseCompleted -> good(R.string.unlock_result_bought)
            is PlayStorePhase.RestoreCompleted -> when (phase.outcome) {
                is IapRestoreOutcome.RestoredCount -> good(R.string.unlock_result_restored)
                IapRestoreOutcome.NoPurchasesFound -> neutral(R.string.unlock_result_none)
                // Nothing was lost: not an error, as on iOS.
                IapRestoreOutcome.NetworkUnavailableKeptLocalCache -> neutral(R.string.unlock_result_offline_restore)
            }
            is PlayStorePhase.Failed -> when (phase.failure) {
                PlayPurchaseFailure.STORE_UNREACHABLE -> bad(R.string.unlock_result_offline)
                PlayPurchaseFailure.VERIFICATION_FAILED -> bad(R.string.unlock_result_unverified)
                PlayPurchaseFailure.PURCHASE_NOT_GRANTED -> bad(R.string.unlock_result_failed)
                PlayPurchaseFailure.TIMED_OUT -> neutral(R.string.unlock_result_timeout)
            }
        }
    }

    /** Why nothing is for sale, when nothing else is being said: there is no price, or it is owned already. */
    fun priceNotice(store: PlayBillingSnapshot): MapUnlockNotice? = when {
        store.unlockedAll -> MapUnlockNotice(R.string.unlock_result_bought, MapUnlockNotice.Tone.NEUTRAL)
        store.product == PlayProductState.NotFound -> MapUnlockNotice(R.string.unlock_result_unavailable, MapUnlockNotice.Tone.NEUTRAL)
        store.product == PlayProductState.Unavailable -> MapUnlockNotice(R.string.unlock_result_offline, MapUnlockNotice.Tone.BAD)
        else -> null
    }

    fun action(store: PlayBillingSnapshot): MapUnlockAction = when {
        store.purchaseVerdict == IapPurchaseVerdict.ALREADY_OWNED_BLOCKED -> MapUnlockAction.PLAY
        else -> when (store.product) {
            is PlayProductState.Available -> MapUnlockAction.BUY
            PlayProductState.NotLoaded, PlayProductState.Loading -> MapUnlockAction.PRICE_LOADING
            PlayProductState.Unavailable -> MapUnlockAction.RELOAD_PRICE
            PlayProductState.NotFound -> MapUnlockAction.NONE
        }
    }

    /** What the player has now; the free region's name fills the text when there is one. */
    @StringRes
    fun status(store: PlayBillingSnapshot): Int = when {
        store.unlockedAll && store.regions.any { it.origin == PlayRegionAccessOrigin.FAMILY_SHARED_BUNDLE } -> R.string.unlock_status_family
        store.unlockedAll -> R.string.unlock_status_owned
        store.starterRegion != null -> R.string.unlock_status_locked_fmt
        store.needsStarterSelection -> R.string.unlock_status_unselected
        else -> R.string.unlock_status_refunded
    }

    @StringRes
    fun lossText(cause: PlayEntitlementLossCause): Int = when (cause) {
        PlayEntitlementLossCause.REFUNDED -> R.string.unlock_lost_refunded
        PlayEntitlementLossCause.FAMILY_SHARING_EXITED -> R.string.unlock_lost_family
        PlayEntitlementLossCause.NOT_OWNED_CONFIRMED -> R.string.unlock_lost_not_owned
    }
}

/** What the settings panel needs of the unlock. */
internal class MapUnlockControls(
    val store: PlayBillingSnapshot,
    val onOpen: () -> Unit,
    val onRestore: () -> Unit,
    val onResultRead: () -> Unit,
)

/** Given by the game while the paywall is on; `null` shows none of it. */
internal val LocalMapUnlock = staticCompositionLocalOf<MapUnlockControls?> { null }

/** The controls of [billing] for [LocalMapUnlock]; `null` while the paywall is off. */
internal fun mapUnlockControls(
    billing: PlayBillingCoordinator?,
    store: PlayBillingSnapshot?,
    isPageOpen: Boolean,
    onOpen: () -> Unit,
): MapUnlockControls? {
    if (billing == null || store == null || !store.isPaywallActive) return null
    return MapUnlockControls(
        store = store,
        onOpen = onOpen,
        onRestore = billing::restorePurchases,
        // Decision 2573: turning the phone makes the settings anew under the page, whose result is still being read.
        onResultRead = { if (!isPageOpen) billing.dismissPhase() },
    )
}

/** The purchase page while [isOpen], and the one notice that the unlock was lost. */
@Composable
internal fun MapUnlockDialogs(billing: PlayBillingCoordinator, store: PlayBillingSnapshot, isOpen: Boolean, onClose: () -> Unit) {
    if (!store.isPaywallActive) return
    val activity = LocalActivity.current
    val loss = store.lossNotice
    if (loss != null) {
        MapUnlockLossDialog(loss, onRead = billing::dismissLossNotice)
    } else if (isOpen) {
        // A price of another day, or of another country, is read again each time.
        LaunchedEffect(billing) { billing.loadProduct() }
        MapUnlockDialog(
            store = store,
            onBuy = { billing.purchase(activity) },
            onReloadPrice = billing::loadProduct,
            onRestore = billing::restorePurchases,
            onClose = {
                billing.dismissPhase()
                onClose()
            },
        )
    }
}

@Composable
private fun MapUnlockDialog(
    store: PlayBillingSnapshot,
    onBuy: () -> Unit,
    onReloadPrice: () -> Unit,
    onRestore: () -> Unit,
    onClose: () -> Unit,
) {
    val c = AlongTheme.colors
    val regions = IapRegion.entries.map { stringResource(regionNameRes(LaunchRegions.regionIdOf(it))) }
    Dialog(onDismissRequest = onClose) {
        AlongFloatingCard(modifier = Modifier.widthIn(max = 420.dp).testTag("map-unlock-dialog"), borderColor = c.accentTeal) {
            Column(modifier = Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(
                    text = stringResource(R.string.unlock_title),
                    color = c.textPrimary,
                    style = AlongTheme.typography.cardTitle,
                    modifier = Modifier.semantics { heading() },
                )
                Body(stringResource(R.string.unlock_lead))
                Body(stringResource(R.string.unlock_list_fmt, *regions.toTypedArray()))
                Body(stringResource(R.string.unlock_one_time))
                Body(stringResource(R.string.unlock_saves))
                Body(stringResource(R.string.unlock_download))
                NoticeText(MapUnlockPresenter.notice(store) ?: MapUnlockPresenter.priceNotice(store), store.isBusy)
                when (MapUnlockPresenter.action(store)) {
                    MapUnlockAction.PLAY -> WideButton(R.string.unlock_play, CtaStyle.GOLD, onClick = onClose)
                    MapUnlockAction.BUY -> AlongActionButton(
                        text = stringResource(R.string.unlock_buy_fmt, (store.product as? PlayProductState.Available)?.formattedPrice.orEmpty()),
                        style = CtaStyle.GOLD,
                        enabled = store.canPurchase,
                        modifier = Modifier.fillMaxWidth(),
                        onClick = onBuy,
                    )
                    MapUnlockAction.PRICE_LOADING -> WideButton(R.string.unlock_price_loading, CtaStyle.GOLD, enabled = false) {}
                    MapUnlockAction.RELOAD_PRICE -> WideButton(R.string.unlock_price_reload, CtaStyle.GOLD, enabled = !store.isBusy, onClick = onReloadPrice)
                    MapUnlockAction.NONE -> Unit
                }
                if (!store.unlockedAll) {
                    WideButton(R.string.unlock_restore, CtaStyle.SECONDARY, enabled = store.canRestore, onClick = onRestore)
                    WideButton(R.string.unlock_close, CtaStyle.SECONDARY, onClick = onClose)
                }
            }
        }
    }
}

/** Under the maps of a new game: what the player has, the way to the purchase page, and Restore Purchases. */
@Composable
internal fun MapUnlockSettingsSection(controls: MapUnlockControls) {
    val c = AlongTheme.colors
    val store = controls.store
    // The result was read once the page is left; the next visit starts clean.
    val onResultRead by rememberUpdatedState(controls.onResultRead)
    DisposableEffect(Unit) { onDispose { onResultRead() } }
    Text(text = stringResource(R.string.unlock_settings_heading), color = c.textSecondary, style = AlongTheme.typography.microLabel)
    val status = MapUnlockPresenter.status(store)
    val starter = store.starterRegion
    Body(
        if (status == R.string.unlock_status_locked_fmt && starter != null) {
            stringResource(status, stringResource(regionNameRes(LaunchRegions.regionIdOf(starter))))
        } else {
            stringResource(status)
        },
    )
    NoticeText(MapUnlockPresenter.notice(store), store.isBusy)
    if (!store.unlockedAll) WideButton(R.string.unlock_title, CtaStyle.TEAL, onClick = controls.onOpen)
    WideButton(R.string.unlock_restore, CtaStyle.SECONDARY, enabled = store.canRestore, onClick = controls.onRestore)
}

@Composable
private fun MapUnlockLossDialog(cause: PlayEntitlementLossCause, onRead: () -> Unit) {
    val c = AlongTheme.colors
    Dialog(onDismissRequest = onRead) {
        AlongFloatingCard(modifier = Modifier.widthIn(max = 420.dp).testTag("map-unlock-lost-dialog"), borderColor = c.statusOrange) {
            Column(modifier = Modifier.verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(
                    text = stringResource(R.string.unlock_title),
                    color = c.textPrimary,
                    style = AlongTheme.typography.cardTitle,
                    modifier = Modifier.semantics { heading() },
                )
                Body(stringResource(MapUnlockPresenter.lossText(cause)))
                AlongActionButton(
                    text = stringResource(R.string.unlock_lost_ok),
                    style = CtaStyle.GOLD,
                    leadingGlyph = AlongGlyph.Check,
                    modifier = Modifier.fillMaxWidth(),
                    onClick = onRead,
                )
            }
        }
    }
}

/** Read aloud when it changes: it answers a button the player pressed a while ago. */
@Composable
private fun NoticeText(notice: MapUnlockNotice?, isBusy: Boolean) {
    val c = AlongTheme.colors
    if (notice != null) {
        Text(
            text = stringResource(notice.text),
            color = when (notice.tone) {
                MapUnlockNotice.Tone.NEUTRAL -> c.textPrimary
                MapUnlockNotice.Tone.GOOD -> c.statusGreen
                MapUnlockNotice.Tone.BAD -> c.statusRed
            },
            style = AlongTheme.typography.bodyCompact,
            modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite },
        )
    }
    if (isBusy) LinearProgressIndicator(modifier = Modifier.fillMaxWidth(), color = c.accentTeal, trackColor = c.divider)
}

@Composable
private fun Body(text: String) = Text(text = text, color = AlongTheme.colors.textSecondary, style = AlongTheme.typography.bodyCompact)

@Composable
private fun WideButton(@StringRes text: Int, style: CtaStyle, enabled: Boolean = true, onClick: () -> Unit) =
    AlongActionButton(text = stringResource(text), style = style, enabled = enabled, modifier = Modifier.fillMaxWidth(), onClick = onClick)
