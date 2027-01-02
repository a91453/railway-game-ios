package io.github.a91453.railwaygame

import android.app.Activity
import java.security.GeneralSecurityException
import java.security.KeyFactory
import java.security.KeyPairGenerator
import java.security.PublicKey
import java.security.Signature
import java.security.spec.X509EncodedKeySpec
import java.util.Base64

// Decision 2556 (docs/decisions/2556.md): what [PlayBillingCoordinator] needs from
// Google Play, as an interface a JVM test can fill. [GooglePlayBillingGateway] is
// the real one. Nothing in these files writes a log: a purchase token must never
// reach one.

/** The all-maps product as Play describes it now. */
sealed interface PlayProductAnswer {
    /** [formattedPrice] in the player's own currency, written by Play. */
    data class Found(val formattedPrice: String) : PlayProductAnswer

    /** Play answered and sells no such product here. */
    data object NotFound : PlayProductAnswer

    data object Unreachable : PlayProductAnswer
}

/** Every call is made from the main thread and may be answered late; none throws for a store that is not there. */
interface PlayBillingGateway {
    suspend fun queryProduct(productId: String): PlayProductAnswer

    /** The account's one-time purchases, the pending ones too. */
    suspend fun queryPurchases(): PlayQueryAnswer

    /**
     * Opens Play's purchase sheet over [activity]. `null` when it opened: the
     * answer then comes through the callback the gateway was made with.
     * [isStillWanted] is asked last, right before the sheet: connecting takes a while, and
     * a player who left meanwhile is not shown one (decision 2573), which counts as cancelled.
     */
    suspend fun launchPurchase(activity: Activity?, productId: String, isStillWanted: () -> Boolean): PlayPurchaseAnswer?

    /** Whether Play confirmed the acknowledgement. */
    suspend fun acknowledge(purchaseToken: String): Boolean

    fun close()
}

/** Makes the gateway, on first use and only behind an active paywall; [onPurchaseAnswer] hears of every purchase, asked for or not. */
fun interface PlayBillingGatewayFactory {
    fun create(onPurchaseAnswer: (PlayPurchaseAnswer) -> Unit): PlayBillingGateway
}

/** Play's signature on a purchase: RSA with SHA-1 over the purchase's JSON, checked with the app's public licensing key. */
object PlayPurchaseSignature {
    private const val KEY_ALGORITHM = "RSA"
    private const val SIGNATURE_ALGORITHM = "SHA1withRSA"

    /** Whether [publicKeyBase64] is a key signatures can be checked with. */
    fun isUsableKey(publicKeyBase64: String): Boolean = publicKey(publicKeyBase64) != null

    /**
     * Decision 2580: a new key nobody can sign with, so that a debug build can show the paywall
     * before Play Console has given the app its own. No purchase unlocks anything under it.
     */
    fun throwawayKey(): String = Base64.getEncoder().encodeToString(
        KeyPairGenerator.getInstance(KEY_ALGORITHM).apply { initialize(2_048) }.generateKeyPair().public.encoded,
    )

    /** `false` for anything that cannot be checked: no key, a broken key, a broken signature. */
    fun isValid(publicKeyBase64: String, signedJson: String, signatureBase64: String): Boolean {
        if (signedJson.isEmpty() || signatureBase64.isEmpty()) return false
        val key = publicKey(publicKeyBase64) ?: return false
        return try {
            val signature = Signature.getInstance(SIGNATURE_ALGORITHM)
            signature.initVerify(key)
            signature.update(signedJson.encodeToByteArray())
            signature.verify(Base64.getDecoder().decode(signatureBase64))
        } catch (_: GeneralSecurityException) {
            false
        } catch (_: IllegalArgumentException) {
            false
        }
    }

    private fun publicKey(base64: String): PublicKey? {
        if (base64.isBlank()) return null
        return try {
            KeyFactory.getInstance(KEY_ALGORITHM).generatePublic(X509EncodedKeySpec(Base64.getDecoder().decode(base64.trim())))
        } catch (_: GeneralSecurityException) {
            null
        } catch (_: IllegalArgumentException) {
            null
        }
    }
}
