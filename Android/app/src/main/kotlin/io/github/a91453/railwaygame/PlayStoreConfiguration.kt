package io.github.a91453.railwaygame

/**
 * Decision 1811 (`ANDROID-CLOSED-BETA-PREFLIGHT-A1-A3-P0A`): configuration issues
 * that make [PlayStoreConfiguration] fail open so players are never locked behind
 * a paywall they cannot buy through. Mirrors iOS `IAPStoreConfigurationIssue`.
 */
enum class PlayStoreConfigurationIssue {
    EMPTY_PRODUCT_ID,
    MALFORMED_PRODUCT_ID,
    /** Decision 1862: a purchase could never be released from "in progress". */
    NON_POSITIVE_PURCHASE_TIMEOUT,
    /** Decision 2580: on, and no purchase could be checked: Play would take the money and the game unlock nothing. */
    UNUSABLE_LICENSING_KEY,
}

/**
 * Decision 1811: Play Store paywall master switch and product identifier, matching
 * iOS `IAPStoreConfiguration` fail-open semantics (`isPaywallActive` requires
 * `isPaywallEnabled == true` AND zero [validationIssues]).
 *
 * Pure Kotlin: no Google Play Billing dependency is added here. Turning the paywall
 * on needs [isPaywallEnabled] and [licensingPublicKey] together (decision 2556;
 * `PlayBillingCoordinatorTest` refuses one without the other).
 */
data class PlayStoreConfiguration(
    /** Single non-consumable Play Console one-time product id (matches iOS `unlock_all_maps`). */
    val allRegionsProductId: String,
    /** Master switch; `false` during closed beta so no unbuyable paywall can lock players out. */
    val isPaywallEnabled: Boolean = false,
    /** Decision 1862: whether a purchase a family member shared unlocks (iOS `familySharingEnabled`); off. */
    val familySharingEnabled: Boolean = false,
    /** Decision 1862: how long a purchase may stay unanswered; a late answer is still applied. */
    val purchaseTimeoutSeconds: Long = DEFAULT_PURCHASE_TIMEOUT_SECONDS,
    /**
     * Decision 2556: the app's public licensing key from Play Console (Base64), which every
     * purchase's signature is checked with. Empty until the paywall is turned on: without it
     * no purchase can be trusted, so none unlocks.
     */
    val licensingPublicKey: String = "",
) {
    /** Empty when the configuration is valid to gate regions. */
    val validationIssues: List<PlayStoreConfigurationIssue> by lazy {
        buildList {
            if (allRegionsProductId.isEmpty()) {
                add(PlayStoreConfigurationIssue.EMPTY_PRODUCT_ID)
            } else if (!isWellFormedProductId(allRegionsProductId)) {
                add(PlayStoreConfigurationIssue.MALFORMED_PRODUCT_ID)
            }
            if (purchaseTimeoutSeconds <= 0) add(PlayStoreConfigurationIssue.NON_POSITIVE_PURCHASE_TIMEOUT)
            if (isPaywallEnabled && !PlayPurchaseSignature.isUsableKey(licensingPublicKey)) {
                add(PlayStoreConfigurationIssue.UNUSABLE_LICENSING_KEY)
            }
        }
    }

    /**
     * Only locks when switched on AND valid. Any missing or malformed product id,
     * or licensing key, fails open (all available regions stay open with no buy dead-end).
     */
    val isPaywallActive: Boolean get() = isPaywallEnabled && validationIssues.isEmpty()

    companion object {
        /** Placeholder Play one-time product id aligned with iOS `IAPStoreConfiguration`. */
        const val PLACEHOLDER_ALL_REGIONS_PRODUCT_ID = "unlock_all_maps"

        /** iOS `defaultPurchaseTimeoutSeconds`. */
        const val DEFAULT_PURCHASE_TIMEOUT_SECONDS: Long = 120

        /** Closed-beta default: paywall disabled (fail-open). */
        val current = PlayStoreConfiguration(
            allRegionsProductId = PLACEHOLDER_ALL_REGIONS_PRODUCT_ID,
            isPaywallEnabled = false,
            familySharingEnabled = false,
        )

        /**
         * Google Play product IDs: 1..150 ASCII characters, starting with a
         * lowercase letter or digit, containing only `a-z`, `0-9`, `_`, and `.`.
         */
        fun isWellFormedProductId(identifier: String): Boolean {
            if (identifier.isEmpty() || identifier.length > 150) return false
            val first = identifier[0]
            if (first !in 'a'..'z' && first !in '0'..'9') return false
            return identifier.all { ch ->
                ch in 'a'..'z' || ch in '0'..'9' || ch == '_' || ch == '.'
            }
        }
    }
}
