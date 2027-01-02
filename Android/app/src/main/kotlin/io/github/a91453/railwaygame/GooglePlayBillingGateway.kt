package io.github.a91453.railwaygame

import android.app.Activity
import android.content.Context
import com.android.billingclient.api.AcknowledgePurchaseParams
import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.BillingClient.BillingResponseCode
import com.android.billingclient.api.BillingClientStateListener
import com.android.billingclient.api.BillingFlowParams
import com.android.billingclient.api.BillingResult
import com.android.billingclient.api.PendingPurchasesParams
import com.android.billingclient.api.ProductDetails
import com.android.billingclient.api.Purchase
import com.android.billingclient.api.QueryProductDetailsParams
import com.android.billingclient.api.QueryPurchasesParams
import com.android.billingclient.api.acknowledgePurchase
import com.android.billingclient.api.queryProductDetails
import com.android.billingclient.api.queryPurchasesAsync
import kotlin.coroutines.resume
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull

/** Decision 2556: what Play's numbers mean to the state machine, apart from the client so a JVM test can ask. */
internal object PlayBillingCodes {
    /** [purchases] only count with [BillingResponseCode.OK]. */
    fun purchaseAnswer(responseCode: Int, purchases: List<PlayPurchaseSummary> = emptyList()): PlayPurchaseAnswer =
        when (responseCode) {
            BillingResponseCode.OK -> PlayPurchaseAnswer.Delivered(purchases)
            BillingResponseCode.USER_CANCELED -> PlayPurchaseAnswer.UserCancelled
            BillingResponseCode.ITEM_ALREADY_OWNED -> PlayPurchaseAnswer.AlreadyOwned
            // Play was there and refused: nothing was delivered, which the machine calls "not granted".
            BillingResponseCode.ITEM_UNAVAILABLE, BillingResponseCode.ITEM_NOT_OWNED,
            BillingResponseCode.DEVELOPER_ERROR, BillingResponseCode.FEATURE_NOT_SUPPORTED,
            -> PlayPurchaseAnswer.Delivered(emptyList())
            else -> PlayPurchaseAnswer.Unreachable
        }

    /** [formattedPrice] of the product; without one there is nothing the page could offer. */
    fun productAnswer(formattedPrice: String?): PlayProductAnswer =
        if (formattedPrice.isNullOrBlank()) PlayProductAnswer.NotFound else PlayProductAnswer.Found(formattedPrice)

    fun purchaseState(state: Int): PlayPurchaseState = when (state) {
        Purchase.PurchaseState.PURCHASED -> PlayPurchaseState.PURCHASED
        Purchase.PurchaseState.PENDING -> PlayPurchaseState.PENDING
        else -> PlayPurchaseState.UNSPECIFIED
    }
}

/**
 * Decision 2556: Google Play Billing behind [PlayBillingGateway]. It connects at
 * the first question, and the library connects again by itself after Play's
 * service went away. It writes no log and keeps no purchase.
 */
internal class GooglePlayBillingGateway(
    context: Context,
    private val licensingPublicKey: String,
    private val onPurchaseAnswer: (PlayPurchaseAnswer) -> Unit,
) : PlayBillingGateway {
    private val client: BillingClient = BillingClient.newBuilder(context.applicationContext)
        .setListener { result, purchases ->
            onPurchaseAnswer(PlayBillingCodes.purchaseAnswer(result.responseCode, purchases.orEmpty().map(::summary)))
        }
        .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
        .enableAutoServiceReconnection()
        .build()
    private val connecting = Mutex()

    /** What the price on the screen was read from: the sheet sells the same offer. */
    private var product: ProductDetails? = null

    override suspend fun queryProduct(productId: String): PlayProductAnswer {
        if (!connect()) return PlayProductAnswer.Unreachable
        val params = QueryProductDetailsParams.newBuilder()
            .setProductList(
                listOf(
                    QueryProductDetailsParams.Product.newBuilder()
                        .setProductId(productId)
                        .setProductType(BillingClient.ProductType.INAPP)
                        .build(),
                ),
            )
            .build()
        val answer = client.queryProductDetails(params)
        if (answer.billingResult.responseCode != BillingResponseCode.OK) return PlayProductAnswer.Unreachable
        val found = answer.productDetailsList.orEmpty().firstOrNull { it.productId == productId }
        val described = PlayBillingCodes.productAnswer(found?.oneTimePurchaseOfferDetails?.formattedPrice)
        product = found.takeIf { described is PlayProductAnswer.Found }
        return described
    }

    override suspend fun queryPurchases(): PlayQueryAnswer {
        if (!connect()) return PlayQueryAnswer.Unreachable
        val params = QueryPurchasesParams.newBuilder().setProductType(BillingClient.ProductType.INAPP).build()
        val answer = client.queryPurchasesAsync(params)
        if (answer.billingResult.responseCode != BillingResponseCode.OK) return PlayQueryAnswer.Unreachable
        return PlayQueryAnswer.Listed(answer.purchasesList.map(::summary))
    }

    override suspend fun launchPurchase(activity: Activity?, productId: String, isStillWanted: () -> Boolean): PlayPurchaseAnswer? {
        if (product?.productId != productId) {
            when (queryProduct(productId)) {
                is PlayProductAnswer.Found -> Unit
                PlayProductAnswer.NotFound -> return PlayPurchaseAnswer.Delivered(emptyList())
                PlayProductAnswer.Unreachable -> return PlayPurchaseAnswer.Unreachable
            }
        }
        val details = product ?: return PlayPurchaseAnswer.Unreachable
        if (!connect()) return PlayPurchaseAnswer.Unreachable
        // The screen that asked went away while Play was asked: there is nobody to sell to.
        if (activity == null || activity.isFinishing || activity.isDestroyed || !isStillWanted()) return PlayPurchaseAnswer.UserCancelled
        val sold = BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(details)
        details.oneTimePurchaseOfferDetails?.offerToken?.takeIf { it.isNotEmpty() }?.let(sold::setOfferToken)
        val params = BillingFlowParams.newBuilder().setProductDetailsParamsList(listOf(sold.build())).build()
        val code = client.launchBillingFlow(activity, params).responseCode
        return if (code == BillingResponseCode.OK) null else PlayBillingCodes.purchaseAnswer(code)
    }

    override suspend fun acknowledge(purchaseToken: String): Boolean {
        if (!connect()) return false
        val params = AcknowledgePurchaseParams.newBuilder().setPurchaseToken(purchaseToken).build()
        return client.acknowledgePurchase(params).responseCode == BillingResponseCode.OK
    }

    override fun close() = client.endConnection()

    /** One connection at a time; a device without Play answers `false`, one that never answers does after a while. */
    private suspend fun connect(): Boolean = connecting.withLock {
        if (client.isReady) return@withLock true
        withTimeoutOrNull(CONNECT_TIMEOUT_MILLIS) {
            suspendCancellableCoroutine { waiting ->
                client.startConnection(object : BillingClientStateListener {
                    override fun onBillingSetupFinished(result: BillingResult) = answer(result.responseCode == BillingResponseCode.OK)

                    override fun onBillingServiceDisconnected() = answer(false)

                    // Play calls these again at every reconnection: only the first is waited for.
                    private fun answer(connected: Boolean) {
                        if (waiting.isActive) waiting.resume(connected)
                    }
                })
            }
        } ?: false
    }

    private fun summary(purchase: Purchase): PlayPurchaseSummary {
        val state = PlayBillingCodes.purchaseState(purchase.purchaseState)
        return PlayPurchaseSummary(
            productIds = purchase.products,
            purchaseToken = purchase.purchaseToken,
            purchaseTimeMillis = purchase.purchaseTime,
            state = state,
            isAcknowledged = purchase.isAcknowledged,
            // One still waiting for its payment unlocks nothing, so it is taken at its word.
            isSignatureValid = state == PlayPurchaseState.PENDING ||
                PlayPurchaseSignature.isValid(licensingPublicKey, purchase.originalJson, purchase.signature),
        )
    }

    private companion object {
        const val CONNECT_TIMEOUT_MILLIS = 15_000L
    }
}
