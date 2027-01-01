package io.github.a91453.railwaygame

// Decision 1672 (ANDROID-P14-YEO2-MINIMAP-AND-IAP0B-CORE): the region-unlock
// entitlement contract of iOS decision 1649 (`IAP-0b`, with decision 1656's
// refunded-region guard), ported to pure Kotlin from
// `Sources/GamePresentation/AppStoreIAPEntitlementSpec.swift` and
// `AppStoreIAPEntitlementEngine.swift` with the same semantics and the same
// sixteen standard cases, whose output lines hash (FNV-1a 64) to the number
// the iOS registry and its Python audit pin.
//
// - Four paid-launch regions (TAIWAN, HONG_KONG, KYUSHU_YAMAGUCHI, KANSAI),
//   one free starter pick among them; ROVANIEMI and SANDBOX are always open.
// - One non-consumable product, the all-regions bundle; the starter pick is a
//   local record, never a zero-price store product.
// - The starter pick is found through five fallback layers (local
//   preferences, the keystore copy, the first air route opened, the earliest
//   real-world save, none yet).
// - A refund (4A) never locks, rewrites or deletes an existing save; it only
//   locks new games in the refunded regions until the bundle is bought again.
// - Offline, a bought region stays playable however long ago the store was
//   last reached.
//
// - A family share that ended is no refund (iOS decision 1856, ported by
//   decision 1862): saves go on and the free pick stays available.
//
// No Play Billing here: the game talks to Play through [PlayBillingGateway]
// (decision 2556), and [PlayUnlockStoreProviding] stays the contract's own small
// seam for tests. No clock, no randomness: every
// timestamp is passed in. Integer arithmetic only (seconds, minor units).

/** One paid-launch real-world region (iOS `IAPRegion`); [rawValue] is the shared wire name. */
enum class IapRegion(val rawValue: String) {
    TAIWAN("taiwan"),
    HONG_KONG("hongKong"),
    KYUSHU_YAMAGUCHI("kyushuYamaguchi"),
    KANSAI("kansai"),
    ;

    /** Position in [entries]; every list the engine prints follows it. */
    val order: Int get() = ordinal

    companion object {
        fun fromRaw(raw: String): IapRegion? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** Maps that are always playable and never part of a purchase or the starter pick. */
enum class IapFreeRegion(val rawValue: String) {
    ROVANIEMI("rovaniemi"),
    SANDBOX("sandbox"),
    ;

    companion object {
        fun fromRaw(raw: String): IapFreeRegion? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** iOS `IAPProductKind` (option 1A: one non-consumable bundle, no single-region packs). */
enum class IapProductKind(val rawValue: String) {
    /** The free starter region: a local record, not a store product. */
    STARTER_FREE_REGION("starterFreeRegion"),
    /** The one store product: every current and future real-world region. */
    ALL_REGIONS_BUNDLE("allRegionsBundle"),
    ;

    val isStoreProduct: Boolean get() = this == ALL_REGIONS_BUNDLE

    companion object {
        fun fromRaw(raw: String): IapProductKind? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** A product: a kind and, for the starter, its region (iOS `IAPProduct`). */
data class IapProduct(val kind: IapProductKind, val region: IapRegion?) {
    /** A starter record needs a region; the bundle must not have one. */
    val isWellFormed: Boolean
        get() = when (kind) {
            IapProductKind.STARTER_FREE_REGION -> region != null
            IapProductKind.ALL_REGIONS_BUNDLE -> region == null
        }

    val isStoreProduct: Boolean get() = kind.isStoreProduct

    /** `starterFreeRegion.taiwan` or `allRegionsBundle` (not a Play product id). */
    val key: String get() = if (region != null) "${kind.rawValue}.${region.rawValue}" else kind.rawValue

    /** Starters 0–3, the bundle 4. */
    val sortIndex: Int
        get() = when (kind) {
            IapProductKind.STARTER_FREE_REGION -> region?.order ?: 0
            IapProductKind.ALL_REGIONS_BUNDLE -> IapRegion.entries.size
        }

    companion object {
        val BUNDLE = IapProduct(IapProductKind.ALL_REGIONS_BUNDLE, null)

        fun starter(region: IapRegion) = IapProduct(IapProductKind.STARTER_FREE_REGION, region)

        /** Reads [key] back; `null` for anything else (retired single-region packs too). */
        fun fromKey(key: String): IapProduct? {
            if (key == IapProductKind.ALL_REGIONS_BUNDLE.rawValue) return BUNDLE
            val parts = key.split(".")
            if (parts.size != 2 || parts[0] != IapProductKind.STARTER_FREE_REGION.rawValue) return null
            val region = IapRegion.fromRaw(parts[1]) ?: return null
            return starter(region)
        }
    }
}

/** The five fallback layers for the free starter region, in priority order (iOS `IAPStarterRegionSource`). */
enum class IapStarterRegionSource(val rawValue: String) {
    /** Layer 1: the device's own preferences. */
    LAUNCHER_PREFERENCES_FREE_MAP("launcherPreferencesFreeMap"),
    /** Layer 2: the copy that survives a reinstall (iOS Keychain; Android Keystore-backed or backup storage). */
    KEYCHAIN_FREE_MAP("keychainFreeMap"),
    /** Layer 3: the first launch region among the air routes opened (players from before IAP). */
    AIR_ROUTES_OPENED_FIRST("airRoutesOpenedFirst"),
    /** Layer 4: the earliest real-world save. */
    EARLIEST_REAL_WORLD_SAVE("earliestRealWorldSave"),
    /** Layer 5: none yet; the player picks on the first real-world new game. */
    UNSELECTED_FIRST_LAUNCH("unselectedFirstLaunch"),
}

/** The four fallback inputs; callers map Rovaniemi, the sandbox and unknown maps to `null`. */
data class IapStarterFallbackInput(
    val launcherPreferencesFreeMap: IapRegion? = null,
    val keychainFreeMap: IapRegion? = null,
    val airRoutesOpenedFirst: IapRegion? = null,
    val earliestRealWorldSave: IapRegion? = null,
)

data class IapStarterResolution(val region: IapRegion?, val source: IapStarterRegionSource) {
    val isLocked: Boolean get() = region != null
}

/** What the store reports for one transaction (iOS `IAPTransactionState`). */
enum class IapTransactionState(val rawValue: String) {
    /** Signed and not revoked: grants its product. */
    VERIFIED_ACTIVE("verifiedActive"),
    /** Waiting for a parent: grants nothing, charges nothing, not asked twice. */
    PENDING_ASK_TO_BUY("pendingAskToBuy"),
    /** Refunded or revoked: the paid grant goes, existing saves stay (4A). */
    REVOKED_REFUNDED("revokedRefunded"),
    /** Failed signature verification: trusted neither to grant nor to revoke. */
    UNVERIFIED_SIGNATURE_REJECTED("unverifiedSignatureRejected"),
    ;

    companion object {
        fun fromRaw(raw: String): IapTransactionState? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** The identity a replayed transaction is merged by. */
data class IapTransactionKey(val originalTransactionId: Long, val purchaseTimestampSec: Long) : Comparable<IapTransactionKey> {
    /** A positive id and a timestamp not before 1970. */
    val isWellFormed: Boolean get() = originalTransactionId > 0 && purchaseTimestampSec >= 0

    override fun compareTo(other: IapTransactionKey): Int =
        compareValuesBy(this, other, { it.originalTransactionId }, { it.purchaseTimestampSec })
}

/** One delivery of a transaction (a purchase, an update, a restore, a replay). */
data class IapTransactionEvent(val key: IapTransactionKey, val product: IapProduct, val state: IapTransactionState) {
    constructor(id: Long, at: Long, product: IapProduct, state: IapTransactionState) :
        this(IapTransactionKey(id, at), product, state)
}

/** The verdict before a purchase or a free claim starts (iOS `IAPPurchaseVerdict`). */
enum class IapPurchaseVerdict(val rawValue: String) {
    ALLOWED_PURCHASE("allowedPurchase"),
    ALLOWED_FREE_CLAIM("allowedFreeClaim"),
    ALREADY_OWNED_BLOCKED("alreadyOwnedBlocked"),
    AWAITING_APPROVAL_BLOCKED("awaitingApprovalBlocked"),
    REFUNDED_REGION_NOT_ELIGIBLE("refundedRegionNotEligible"),
    STARTER_ALREADY_LOCKED_BLOCKED("starterAlreadyLockedBlocked"),
    NOT_PURCHASABLE("notPurchasable"),
}

/** What a region's saves and new games can do now (option 4A). */
enum class IapSaveStatus(val rawValue: String) {
    /** Entitled: existing saves and new games. */
    PLAYABLE("playable"),
    /** Refunded: existing saves load, play and save; only new games are locked. */
    EXISTING_SAVE_PLAYABLE_NEW_GAME_LOCKED("existingSavePlayableNewGameLocked"),
    /** Not owned and never refunded: new games locked. */
    NOT_OWNED("notOwned"),
    ;

    val canLoadAndPlayExistingSave: Boolean get() = this != NOT_OWNED
    val canSaveExistingGame: Boolean get() = this != NOT_OWNED
    val canStartNewGame: Boolean get() = this == PLAYABLE
}

/** What the engine may do to a save file: one case on purpose, nothing is ever deleted or rewritten. */
enum class IapSaveFileAction { KEEP_UNTOUCHED }

enum class IapNetwork(val rawValue: String) {
    ONLINE("online"),
    OFFLINE("offline"),
    ;

    companion object {
        fun fromRaw(raw: String): IapNetwork? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** What owned regions can do when the game starts. Every case is playable. */
enum class IapOfflineAccess(val rawValue: String) {
    VERIFIED_ONLINE("verifiedOnline"),
    CACHED_PLAYABLE("cachedPlayable"),
    CACHED_PLAYABLE_REVERIFY_WHEN_ONLINE("cachedPlayableReverifyWhenOnline"),
}

/** The result of Restore Purchases: exactly three outcomes. */
sealed interface IapRestoreOutcome {
    val label: String

    data class RestoredCount(val count: Int) : IapRestoreOutcome {
        override val label: String get() = "restoredCount($count)"
    }

    data object NoPurchasesFound : IapRestoreOutcome {
        override val label: String get() = "noPurchasesFound"
    }

    data object NetworkUnavailableKeptLocalCache : IapRestoreOutcome {
        override val label: String get() = "networkUnavailableKeptLocalCache"
    }
}

/** The device's cache of store transactions and the starter's fallback inputs; everything else is derived. */
data class IapLedger(
    val events: List<IapTransactionEvent> = emptyList(),
    val starterFallback: IapStarterFallbackInput = IapStarterFallbackInput(),
    /** When the store last confirmed the cache (0: never). */
    val lastVerifiedAtUnixSec: Long = 0,
    /**
     * Decision 1862 (iOS decision 1856): the original transaction ids a family
     * member shared with this account. When such a share ends it is no refund.
     */
    val familySharedOriginalIds: Set<Long> = emptySet(),
)

data class IapMergedRecord(val key: IapTransactionKey, val product: IapProduct, val state: IapTransactionState)

data class IapMergeResult(
    /** Sorted by key. */
    val records: List<IapMergedRecord>,
    /** Keys whose every delivery failed verification or was malformed. */
    val rejectedKeyCount: Int,
    /** Keys whose verified deliveries named different products: none trusted. */
    val conflictingKeyCount: Int,
)

data class IapRegionOwnership(val region: IapRegion, val viaStarter: Boolean, val viaBundle: Boolean) {
    val isOwned: Boolean get() = viaStarter || viaBundle
}

data class IapRegionSave(
    val region: IapRegion,
    val status: IapSaveStatus,
    val fileAction: IapSaveFileAction = IapSaveFileAction.KEEP_UNTOUCHED,
)

/** Everything the game reads about purchases, derived from a ledger (iOS `IAPEntitlementSnapshot`). */
data class IapEntitlementSnapshot(
    val ownedRegions: List<IapRegion>,
    val ownership: List<IapRegionOwnership>,
    val starterRegion: IapRegion?,
    val starterSource: IapStarterRegionSource,
    val starterRegionLocked: Boolean,
    val bundleActive: Boolean,
    val pendingProducts: List<IapProduct>,
    val revokedProducts: List<IapProduct>,
    val saves: List<IapRegionSave>,
    val rejectedKeyCount: Int,
    val conflictingKeyCount: Int,
    /** Verified, non-revoked store purchases (what a restore brings back). */
    val verifiedActiveCount: Int,
) {
    /** Regions any revoked product covered, in [IapRegion] order. */
    val revokedRegions: List<IapRegion>
        get() {
            val covered = HashSet<IapRegion>()
            for (product in revokedProducts) {
                if (product.region != null) covered.add(product.region) else covered.addAll(IapRegion.entries)
            }
            return IapRegion.entries.filter { it in covered }
        }

    fun saveStatus(region: IapRegion): IapSaveStatus = saves.first { it.region == region }.status
}

data class IapPurchaseDecision(val product: IapProduct, val verdict: IapPurchaseVerdict, val chargeMinorUnits: Long)

data class IapStarterClaimResult(val verdict: IapPurchaseVerdict, val ledger: IapLedger)

data class IapRestoreResult(val outcome: IapRestoreOutcome, val ledger: IapLedger)

data class IapAccessResult(
    val network: IapNetwork,
    val access: IapOfflineAccess,
    /** Whole days since the last confirmation (0 if the clock went backwards). */
    val elapsedDays: Long,
    /** Every owned region stays playable, online or offline. */
    val playableRegions: List<IapRegion>,
    val ledger: IapLedger,
)

/** A script and the one line it must print, verbatim (iOS `IAPStandardCase`). */
data class IapStandardCase(val id: String, val title: String, val script: String, val expected: String)

class IapScriptException(message: String) : IllegalArgumentException(message)

/**
 * Decision 1672's Android seam for a store; the game itself uses decision 2556's
 * [PlayBillingGateway]. Each call answers in the
 * contract's own values; a `null` from [queryTransactions] means the store
 * could not be reached.
 */
interface PlayUnlockStoreProviding {
    /** The Play product id of the bundle; `null` until it exists in Play Console. */
    val bundleProductId: String?

    /** Every transaction the store knows for this account (Play: `queryPurchasesAsync`); `null` when offline. */
    suspend fun queryTransactions(): List<IapTransactionEvent>?

    /**
     * Starts the purchase flow for [product] (only ever the bundle, after
     * [IapEntitlementEngine.evaluatePurchase] allowed it); the store's answer,
     * or `null` when the player cancelled or the store could not be reached.
     */
    suspend fun launchPurchase(product: IapProduct): IapTransactionEvent?
}

/** The constants and standard cases of the contract (iOS `AppStoreIAPEntitlementRegistry`). */
object IapEntitlementRegistry {
    const val DECISION_NUMBER = 1672
    /** The iOS decisions this contract follows. */
    const val IOS_DECISION_NUMBER = 1522
    const val IOS_ALIGNED_DECISION_NUMBER = 1649

    /** A bought non-consumable stays playable offline for a hundred years. */
    const val OFFLINE_GRACE_DAYS: Long = 36_500
    const val SECONDS_PER_DAY: Long = 86_400
    const val OFFLINE_GRACE_SECONDS: Long = OFFLINE_GRACE_DAYS * SECONDS_PER_DAY

    /** Option 2A: the 1.0 early-bird price, TWD 150 in minor units. */
    const val ALL_REGIONS_BUNDLE_EARLY_BIRD_PRICE_MINOR_UNITS: Long = 15_000
    /** Option 2A: the later price for new buyers once the first expansion region ships. */
    const val ALL_REGIONS_BUNDLE_EXPANSION_PRICE_MINOR_UNITS: Long = 22_000
    /** The price the purchase guard charges now. */
    const val ALL_REGIONS_BUNDLE_PRICE_MINOR_UNITS: Long = 15_000

    /** How many save files the engine deletes, in every case: none. */
    const val SAVE_FILES_DELETED_BY_ENGINE = 0

    val regions: List<IapRegion> = IapRegion.entries.toList()
    val freeRegions: List<IapFreeRegion> = IapFreeRegion.entries.toList()
    val productKinds: List<IapProductKind> = IapProductKind.entries.toList()
    val storeProductKinds: List<IapProductKind> = IapProductKind.entries.filter { it.isStoreProduct }
    val starterRegionSources: List<IapStarterRegionSource> = IapStarterRegionSource.entries.toList()
    val transactionStates: List<IapTransactionState> = IapTransactionState.entries.toList()

    /** The sixteen standard cases, verbatim from the iOS registry. */
    val standardCases: List<IapStandardCase> = listOf(
        IapStandardCase("C01", "首次安裝選台灣為免費首區（本機偏好與鑰匙圈）", "claim taiwan; snap", "C01|claim taiwan=allowedFreeClaim|snap owned=taiwan starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=0 pending=- revoked=- saves=taiwan:playable rejected=0 conflicts=0"),
        IapStandardCase("C02", "重複領取台灣、改選京阪神與買首區皆攔截", "claim taiwan; claim taiwan; claim kansai; buy starterFreeRegion.taiwan; snap", "C02|claim taiwan=allowedFreeClaim|claim taiwan=alreadyOwnedBlocked|claim kansai=starterAlreadyLockedBlocked|buy starterFreeRegion.taiwan=notPurchasable charge=0|snap owned=taiwan starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=0 pending=- revoked=- saves=taiwan:playable rejected=0 conflicts=0"),
        IapStandardCase("C03", "首區後以早鳥價買單一全地圖解鎖全部 4 區", "claim taiwan; buy allRegionsBundle; ev 3001 3000 allRegionsBundle verifiedActive; buy allRegionsBundle; snap", "C03|claim taiwan=allowedFreeClaim|buy allRegionsBundle=allowedPurchase charge=15000|buy allRegionsBundle=alreadyOwnedBlocked charge=0|snap owned=taiwan,hongKong,kyushuYamaguchi,kansai starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=1 pending=- revoked=- saves=taiwan:playable,hongKong:playable,kyushuYamaguchi:playable,kansai:playable rejected=0 conflicts=0"),
        IapStandardCase("C04", "已有全地圖解鎖再點購買與領首區皆攔截", "ev 3001 3000 allRegionsBundle verifiedActive; buy allRegionsBundle; claim hongKong; snap", "C04|buy allRegionsBundle=alreadyOwnedBlocked charge=0|claim hongKong=alreadyOwnedBlocked|snap owned=taiwan,hongKong,kyushuYamaguchi,kansai starter=- source=unselectedFirstLaunch locked=0 bundle=1 pending=- revoked=- saves=taiwan:playable,hongKong:playable,kyushuYamaguchi:playable,kansai:playable rejected=0 conflicts=0"),
        IapStandardCase("C05", "小孩帳號購買全地圖解鎖等待家長同意並核准", "claim taiwan; ev 2001 2000 allRegionsBundle pendingAskToBuy; buy allRegionsBundle; snap; ev 2001 2000 allRegionsBundle verifiedActive; snap", "C05|claim taiwan=allowedFreeClaim|buy allRegionsBundle=awaitingApprovalBlocked charge=0|snap owned=taiwan starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=0 pending=allRegionsBundle revoked=- saves=taiwan:playable rejected=0 conflicts=0|snap owned=taiwan,hongKong,kyushuYamaguchi,kansai starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=1 pending=- revoked=- saves=taiwan:playable,hongKong:playable,kyushuYamaguchi:playable,kansai:playable rejected=0 conflicts=0"),
        IapStandardCase("C06", "4A 全地圖退款：舊存檔照玩照存僅鎖非免費區開新局、他區禁免費領回，重買恢復", "claim taiwan; ev 3001 3000 allRegionsBundle verifiedActive; ev 3001 3000 allRegionsBundle revokedRefunded; snap; claim hongKong; buy allRegionsBundle; ev 3002 5000 allRegionsBundle verifiedActive; snap", "C06|claim taiwan=allowedFreeClaim|snap owned=taiwan starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=0 pending=- revoked=allRegionsBundle saves=taiwan:playable,hongKong:existingSavePlayableNewGameLocked,kyushuYamaguchi:existingSavePlayableNewGameLocked,kansai:existingSavePlayableNewGameLocked rejected=0 conflicts=0|claim hongKong=refundedRegionNotEligible|buy allRegionsBundle=allowedPurchase charge=15000|snap owned=taiwan,hongKong,kyushuYamaguchi,kansai starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=1 pending=- revoked=allRegionsBundle saves=taiwan:playable,hongKong:playable,kyushuYamaguchi:playable,kansai:playable rejected=0 conflicts=0"),
        IapStandardCase("C07", "未選首區全地圖退款禁轉免費首區，新交易聯集保護仍有效", "ev 3001 2000 allRegionsBundle verifiedActive; ev 3001 2000 allRegionsBundle revokedRefunded; claim kansai; ev 3002 3000 allRegionsBundle verifiedActive; snap", "C07|claim kansai=refundedRegionNotEligible|snap owned=taiwan,hongKong,kyushuYamaguchi,kansai starter=- source=unselectedFirstLaunch locked=0 bundle=1 pending=- revoked=allRegionsBundle saves=taiwan:playable,hongKong:playable,kyushuYamaguchi:playable,kansai:playable rejected=0 conflicts=0"),
        IapStandardCase("C08", "驗簽失敗不授信也不撤銷有效全地圖解鎖", "claim taiwan; ev 3001 2000 allRegionsBundle unverifiedSignatureRejected; buy allRegionsBundle; ev 3002 3000 allRegionsBundle verifiedActive; ev 3002 3000 allRegionsBundle unverifiedSignatureRejected; snap", "C08|claim taiwan=allowedFreeClaim|buy allRegionsBundle=allowedPurchase charge=15000|snap owned=taiwan,hongKong,kyushuYamaguchi,kansai starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=1 pending=- revoked=- saves=taiwan:playable,hongKong:playable,kyushuYamaguchi:playable,kansai:playable rejected=1 conflicts=0"),
        IapStandardCase("C09", "換新裝置恢復購買還原全地圖解鎖並以鑰匙圈回推首區", "fallback keychain hongKong; fetch 3001 3000 allRegionsBundle verifiedActive; restore online 90000; snap; claim kansai", "C09|restore=restoredCount(1)|snap owned=taiwan,hongKong,kyushuYamaguchi,kansai starter=hongKong source=keychainFreeMap locked=1 bundle=1 pending=- revoked=- saves=taiwan:playable,hongKong:playable,kyushuYamaguchi:playable,kansai:playable rejected=0 conflicts=0|claim kansai=alreadyOwnedBlocked"),
        IapStandardCase("C10", "飛航模式玩已買 4 區不掉鎖", "claim taiwan; ev 3001 2000 allRegionsBundle verifiedActive; verified 10000; access offline 269205; snap", "C10|claim taiwan=allowedFreeClaim|offline=cachedPlayable days=3 regions=taiwan,hongKong,kyushuYamaguchi,kansai|snap owned=taiwan,hongKong,kyushuYamaguchi,kansai starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=1 pending=- revoked=- saves=taiwan:playable,hongKong:playable,kyushuYamaguchi:playable,kansai:playable rejected=0 conflicts=0"),
        IapStandardCase("C11", "離線按恢復購買保留快取與免費首區", "claim hongKong; verified 10000; fetch 3001 3000 allRegionsBundle verifiedActive; restore offline 20000; snap; access offline 20000", "C11|claim hongKong=allowedFreeClaim|restore=networkUnavailableKeptLocalCache|snap owned=hongKong starter=hongKong source=launcherPreferencesFreeMap locked=1 bundle=0 pending=- revoked=- saves=hongKong:playable rejected=0 conflicts=0|offline=cachedPlayable days=0 regions=hongKong"),
        IapStandardCase("C12", "交易亂序重播冪等與 4A 狀態穩定", "claim kyushuYamaguchi; ev 3001 2000 allRegionsBundle revokedRefunded; ev 3001 2000 allRegionsBundle verifiedActive; ev 3002 2100 allRegionsBundle pendingAskToBuy; ev 3001 2000 allRegionsBundle pendingAskToBuy; snap; replay; snap", "C12|claim kyushuYamaguchi=allowedFreeClaim|snap owned=kyushuYamaguchi starter=kyushuYamaguchi source=launcherPreferencesFreeMap locked=1 bundle=0 pending=allRegionsBundle revoked=allRegionsBundle saves=taiwan:existingSavePlayableNewGameLocked,hongKong:existingSavePlayableNewGameLocked,kyushuYamaguchi:playable,kansai:existingSavePlayableNewGameLocked rejected=0 conflicts=0|replay=stable|snap owned=kyushuYamaguchi starter=kyushuYamaguchi source=launcherPreferencesFreeMap locked=1 bundle=0 pending=allRegionsBundle revoked=allRegionsBundle saves=taiwan:existingSavePlayableNewGameLocked,hongKong:existingSavePlayableNewGameLocked,kyushuYamaguchi:playable,kansai:existingSavePlayableNewGameLocked rejected=0 conflicts=0"),
        IapStandardCase("C13", "五層免費首區回推優先序與鎖定驗證", "fallback save kansai; snap; fallback airroute kyushuYamaguchi; snap; fallback keychain hongKong; snap; fallback prefs taiwan; snap; claim kansai", "C13|snap owned=kansai starter=kansai source=earliestRealWorldSave locked=1 bundle=0 pending=- revoked=- saves=kansai:playable rejected=0 conflicts=0|snap owned=kyushuYamaguchi starter=kyushuYamaguchi source=airRoutesOpenedFirst locked=1 bundle=0 pending=- revoked=- saves=kyushuYamaguchi:playable rejected=0 conflicts=0|snap owned=hongKong starter=hongKong source=keychainFreeMap locked=1 bundle=0 pending=- revoked=- saves=hongKong:playable rejected=0 conflicts=0|snap owned=taiwan starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=0 pending=- revoked=- saves=taiwan:playable rejected=0 conflicts=0|claim kansai=starterAlreadyLockedBlocked"),
        IapStandardCase("C14", "恢復購買查無紀錄後選京阪神首區並查全地圖早鳥價", "restore online 50000; snap; claim kansai; buy allRegionsBundle; snap", "C14|restore=noPurchasesFound|snap owned=- starter=- source=unselectedFirstLaunch locked=0 bundle=0 pending=- revoked=- saves=- rejected=0 conflicts=0|claim kansai=allowedFreeClaim|buy allRegionsBundle=allowedPurchase charge=15000|snap owned=kansai starter=kansai source=launcherPreferencesFreeMap locked=1 bundle=0 pending=- revoked=- saves=kansai:playable rejected=0 conflicts=0"),
        IapStandardCase("C15", "全地圖退款 4A 保留、恢復購買不計 0 元首區紀錄、重買恢復", "fallback keychain hongKong; ev 3001 3000 allRegionsBundle verifiedActive; ev 3001 3000 allRegionsBundle revokedRefunded; snap; fetch 1001 1000 starterFreeRegion.hongKong verifiedActive; restore online 6000; snap; ev 3002 8000 allRegionsBundle verifiedActive; snap", "C15|snap owned=hongKong starter=hongKong source=keychainFreeMap locked=1 bundle=0 pending=- revoked=allRegionsBundle saves=taiwan:existingSavePlayableNewGameLocked,hongKong:playable,kyushuYamaguchi:existingSavePlayableNewGameLocked,kansai:existingSavePlayableNewGameLocked rejected=0 conflicts=0|restore=noPurchasesFound|snap owned=hongKong starter=hongKong source=keychainFreeMap locked=1 bundle=0 pending=- revoked=allRegionsBundle saves=taiwan:existingSavePlayableNewGameLocked,hongKong:playable,kyushuYamaguchi:existingSavePlayableNewGameLocked,kansai:existingSavePlayableNewGameLocked rejected=0 conflicts=0|snap owned=taiwan,hongKong,kyushuYamaguchi,kansai starter=hongKong source=keychainFreeMap locked=1 bundle=1 pending=- revoked=allRegionsBundle saves=taiwan:playable,hongKong:playable,kyushuYamaguchi:playable,kansai:playable rejected=0 conflicts=0"),
        IapStandardCase("C16", "兩筆首區取最早、時鐘倒退與寬限期外仍可玩、同鍵異品拒收", "ev 1002 1100 starterFreeRegion.taiwan verifiedActive; ev 1001 1050 starterFreeRegion.kyushuYamaguchi verifiedActive; ev 4001 4000 allRegionsBundle verifiedActive; ev 4001 4000 starterFreeRegion.hongKong verifiedActive; verified 10000; access offline 5000; access offline 3153610001; access online 3153620000; snap", "C16|offline=cachedPlayable days=0 regions=kyushuYamaguchi|offline=cachedPlayableReverifyWhenOnline days=36500 regions=kyushuYamaguchi|online=verifiedOnline days=36500 regions=kyushuYamaguchi|snap owned=kyushuYamaguchi starter=kyushuYamaguchi source=keychainFreeMap locked=1 bundle=0 pending=- revoked=- saves=kyushuYamaguchi:playable rejected=0 conflicts=1"),
    )

    /** FNV-1a 64 of every expected line joined by "\n" (UTF-8): iOS `standardCasesDigestFNV1a64`. */
    const val STANDARD_CASES_DIGEST_FNV1A64: ULong = 0x1f79_ddca_b9e3_6764uL
}

/** The deterministic engine (iOS `AppStoreIAPEntitlementEngine`). */
object IapEntitlementEngine {
    // Five-layer starter fallback

    fun resolveStarter(input: IapStarterFallbackInput): IapStarterResolution {
        input.launcherPreferencesFreeMap?.let { return IapStarterResolution(it, IapStarterRegionSource.LAUNCHER_PREFERENCES_FREE_MAP) }
        input.keychainFreeMap?.let { return IapStarterResolution(it, IapStarterRegionSource.KEYCHAIN_FREE_MAP) }
        input.airRoutesOpenedFirst?.let { return IapStarterResolution(it, IapStarterRegionSource.AIR_ROUTES_OPENED_FIRST) }
        input.earliestRealWorldSave?.let { return IapStarterResolution(it, IapStarterRegionSource.EARLIEST_REAL_WORLD_SAVE) }
        return IapStarterResolution(null, IapStarterRegionSource.UNSELECTED_FIRST_LAUNCH)
    }

    // Merge

    /**
     * Merge precedence: the higher rank wins for one key, whatever the order of
     * delivery, so a merge is a maximum and replays change nothing. Unverified
     * deliveries are dropped before the maximum: a forged revocation cannot revoke.
     */
    fun stateRank(state: IapTransactionState): Int = when (state) {
        IapTransactionState.UNVERIFIED_SIGNATURE_REJECTED -> 0
        IapTransactionState.PENDING_ASK_TO_BUY -> 1
        IapTransactionState.VERIFIED_ACTIVE -> 2
        IapTransactionState.REVOKED_REFUNDED -> 3
    }

    fun merge(events: List<IapTransactionEvent>): IapMergeResult {
        val groups = LinkedHashMap<IapTransactionKey, MutableList<IapTransactionEvent>>()
        for (event in events) groups.getOrPut(event.key) { ArrayList() }.add(event)
        val records = ArrayList<IapMergedRecord>()
        var rejected = 0
        var conflicts = 0
        for (key in groups.keys.sorted()) {
            val trusted = groups.getValue(key).filter {
                it.state != IapTransactionState.UNVERIFIED_SIGNATURE_REJECTED && it.key.isWellFormed && it.product.isWellFormed
            }
            val first = trusted.firstOrNull()
            if (first == null) {
                rejected += 1
                continue
            }
            if (trusted.any { it.product != first.product }) {
                conflicts += 1
                continue
            }
            var state = first.state
            for (event in trusted) if (stateRank(event.state) > stateRank(state)) state = event.state
            records.add(IapMergedRecord(key, first.product, state))
        }
        return IapMergeResult(records, rejected, conflicts)
    }

    // Entitlements

    fun snapshot(ledger: IapLedger): IapEntitlementSnapshot {
        val merged = merge(ledger.events)
        val records = merged.records

        // Decision 1862 (iOS decision 1856): a family share that ended was never
        // this account's purchase, so it is no refund and costs no free pick.
        fun isEndedFamilyShare(record: IapMergedRecord): Boolean =
            record.state == IapTransactionState.REVOKED_REFUNDED && record.product.isStoreProduct &&
                record.key.originalTransactionId in ledger.familySharedOriginalIds

        val fallback = resolveStarter(ledger.starterFallback)
        val paidStore = records.filter {
            it.product.isStoreProduct &&
                (it.state == IapTransactionState.VERIFIED_ACTIVE || it.state == IapTransactionState.REVOKED_REFUNDED) &&
                !isEndedFamilyShare(it)
        }
        val starters = records.filter { it.product.kind == IapProductKind.STARTER_FREE_REGION }
        val effectiveStarterEvent = starters
            .filter { starter ->
                starter.state == IapTransactionState.VERIFIED_ACTIVE &&
                    paidStore.none { paid -> paid.key.purchaseTimestampSec <= starter.key.purchaseTimestampSec }
            }
            .minWithOrNull(compareBy({ it.key.purchaseTimestampSec }, { it.key.originalTransactionId }))
        val legacyStarterRegion = effectiveStarterEvent?.product?.region
        val starterRegion: IapRegion?
        val starterSource: IapStarterRegionSource
        when {
            fallback.region != null -> {
                starterRegion = fallback.region
                starterSource = fallback.source
            }
            legacyStarterRegion != null -> {
                starterRegion = legacyStarterRegion
                starterSource = IapStarterRegionSource.KEYCHAIN_FREE_MAP
            }
            else -> {
                starterRegion = null
                starterSource = IapStarterRegionSource.UNSELECTED_FIRST_LAUNCH
            }
        }
        val starterLocked = fallback.isLocked ||
            effectiveStarterEvent != null ||
            starters.any { it.state == IapTransactionState.REVOKED_REFUNDED }

        val activeStore = records.filter { it.state == IapTransactionState.VERIFIED_ACTIVE && it.product.isStoreProduct }
        val bundleActive = activeStore.any { it.product.kind == IapProductKind.ALL_REGIONS_BUNDLE }

        val ownership = IapRegion.entries.map { region ->
            IapRegionOwnership(region, viaStarter = starterRegion == region, viaBundle = bundleActive)
        }
        val owned = ownership.filter { it.isOwned }.map { it.region }
        val ownedSet = owned.toSet()

        val withdrawnRecords = records.filter { it.state == IapTransactionState.REVOKED_REFUNDED }
        val revokedRecords = withdrawnRecords.filter { !isEndedFamilyShare(it) }
        // Refunded or no longer shared, what was played goes on (4A).
        val withdrawnRegions = HashSet<IapRegion>()
        for (record in withdrawnRecords) {
            if (record.product.region != null) withdrawnRegions.add(record.product.region) else withdrawnRegions.addAll(IapRegion.entries)
        }
        val saves = IapRegion.entries.map { region ->
            val status = when {
                region in ownedSet -> IapSaveStatus.PLAYABLE
                region in withdrawnRegions -> IapSaveStatus.EXISTING_SAVE_PLAYABLE_NEW_GAME_LOCKED
                else -> IapSaveStatus.NOT_OWNED
            }
            IapRegionSave(region, status, IapSaveFileAction.KEEP_UNTOUCHED)
        }

        val pending = records
            .filter { it.state == IapTransactionState.PENDING_ASK_TO_BUY }
            .map { it.product }
            .filter { !isOwned(it, ownedSet) }
        return IapEntitlementSnapshot(
            ownedRegions = owned,
            ownership = ownership,
            starterRegion = starterRegion,
            starterSource = starterSource,
            starterRegionLocked = starterLocked,
            bundleActive = bundleActive,
            pendingProducts = sortedUnique(pending),
            revokedProducts = sortedUnique(revokedRecords.map { it.product }),
            saves = saves,
            rejectedKeyCount = merged.rejectedKeyCount,
            conflictingKeyCount = merged.conflictingKeyCount,
            verifiedActiveCount = activeStore.size,
        )
    }

    /** A starter is owned when its region is; the bundle when every launch region is. */
    internal fun isOwned(product: IapProduct, owned: Set<IapRegion>): Boolean =
        if (product.region != null) product.region in owned else owned.size == IapRegion.entries.size

    internal fun sortedUnique(products: List<IapProduct>): List<IapProduct> =
        products.toSet().sortedBy { it.sortIndex }

    /**
     * What a map can do now. [mapKey] is a free region's or a paid region's
     * wire name; a free region is always [IapSaveStatus.PLAYABLE], an unknown
     * map [IapSaveStatus.NOT_OWNED].
     */
    fun mapStatus(mapKey: String, snapshot: IapEntitlementSnapshot): IapSaveStatus {
        if (IapFreeRegion.fromRaw(mapKey) != null) return IapSaveStatus.PLAYABLE
        val region = IapRegion.fromRaw(mapKey) ?: return IapSaveStatus.NOT_OWNED
        return snapshot.saveStatus(region)
    }

    // Purchase guard

    /** Decided before the store is asked to charge anything. */
    fun evaluatePurchase(product: IapProduct, ledger: IapLedger): IapPurchaseDecision {
        val snap = snapshot(ledger)
        val owned = snap.ownedRegions.toSet()
        fun blocked(verdict: IapPurchaseVerdict) = IapPurchaseDecision(product, verdict, 0)
        if (!product.isWellFormed || !product.isStoreProduct) return blocked(IapPurchaseVerdict.NOT_PURCHASABLE)
        if (isOwned(product, owned)) return blocked(IapPurchaseVerdict.ALREADY_OWNED_BLOCKED)
        if (product in snap.pendingProducts) return blocked(IapPurchaseVerdict.AWAITING_APPROVAL_BLOCKED)
        return IapPurchaseDecision(
            product,
            IapPurchaseVerdict.ALLOWED_PURCHASE,
            IapEntitlementRegistry.ALL_REGIONS_BUNDLE_PRICE_MINOR_UNITS,
        )
    }

    /**
     * The free first region. Already owned: blocked (the pick is not spent).
     * Covered by a refunded grant: [IapPurchaseVerdict.REFUNDED_REGION_NOT_ELIGIBLE].
     * Already chosen in any layer: blocked. Otherwise written to layers 1 and 2,
     * never as a store transaction.
     */
    fun claimStarter(region: IapRegion, ledger: IapLedger): IapStarterClaimResult {
        val snap = snapshot(ledger)
        if (region in snap.ownedRegions) return IapStarterClaimResult(IapPurchaseVerdict.ALREADY_OWNED_BLOCKED, ledger)
        if (region in snap.revokedRegions) return IapStarterClaimResult(IapPurchaseVerdict.REFUNDED_REGION_NOT_ELIGIBLE, ledger)
        if (snap.starterRegionLocked) return IapStarterClaimResult(IapPurchaseVerdict.STARTER_ALREADY_LOCKED_BLOCKED, ledger)
        val updated = ledger.copy(
            starterFallback = ledger.starterFallback.copy(launcherPreferencesFreeMap = region, keychainFreeMap = region),
        )
        return IapStarterClaimResult(IapPurchaseVerdict.ALLOWED_FREE_CLAIM, updated)
    }

    // Restore and offline

    /**
     * Offline: nothing is cleared. Online: the store's transactions join the
     * cache, and the count is of verified, non-revoked store purchases.
     */
    fun restorePurchases(
        ledger: IapLedger,
        network: IapNetwork,
        fetched: List<IapTransactionEvent>,
        nowSec: Long,
    ): IapRestoreResult {
        if (network != IapNetwork.ONLINE) return IapRestoreResult(IapRestoreOutcome.NetworkUnavailableKeptLocalCache, ledger)
        val restored = merge(fetched).records.count {
            it.state == IapTransactionState.VERIFIED_ACTIVE && it.product.isStoreProduct
        }
        val updated = ledger.copy(
            events = ledger.events + fetched,
            lastVerifiedAtUnixSec = maxOf(ledger.lastVerifiedAtUnixSec, nowSec),
        )
        val outcome = if (restored > 0) IapRestoreOutcome.RestoredCount(restored) else IapRestoreOutcome.NoPurchasesFound
        return IapRestoreResult(outcome, updated)
    }

    /** Restore through a [PlayUnlockStoreProviding]; a `null` answer is the offline outcome. */
    suspend fun restorePurchases(ledger: IapLedger, store: PlayUnlockStoreProviding, nowSec: Long): IapRestoreResult {
        val fetched = store.queryTransactions()
            ?: return restorePurchases(ledger, IapNetwork.OFFLINE, emptyList(), nowSec)
        return restorePurchases(ledger, IapNetwork.ONLINE, fetched, nowSec)
    }

    /** Owned regions stay playable in every branch; only the label changes. */
    fun evaluateAccess(ledger: IapLedger, network: IapNetwork, nowSec: Long): IapAccessResult {
        val last = ledger.lastVerifiedAtUnixSec
        val difference = nowSec - last
        val overflow = ((nowSec xor last) and (nowSec xor difference)) < 0
        val elapsed = if (overflow) {
            if (nowSec < last) 0L else Long.MAX_VALUE
        } else {
            maxOf(0L, difference)
        }
        val days = elapsed / IapEntitlementRegistry.SECONDS_PER_DAY
        val regions = snapshot(ledger).ownedRegions
        return when (network) {
            IapNetwork.ONLINE -> IapAccessResult(
                network,
                IapOfflineAccess.VERIFIED_ONLINE,
                days,
                regions,
                ledger.copy(lastVerifiedAtUnixSec = maxOf(last, nowSec)),
            )
            IapNetwork.OFFLINE -> IapAccessResult(
                network,
                if (elapsed <= IapEntitlementRegistry.OFFLINE_GRACE_SECONDS) {
                    IapOfflineAccess.CACHED_PLAYABLE
                } else {
                    IapOfflineAccess.CACHED_PLAYABLE_REVERIFY_WHEN_ONLINE
                },
                days,
                regions,
                ledger,
            )
        }
    }

    // Standard cases

    private fun list(items: List<String>): String = if (items.isEmpty()) "-" else items.joinToString(",")

    /** The one-line form the standard cases pin. */
    fun format(snap: IapEntitlementSnapshot): String {
        val saves = snap.saves.filter { it.status != IapSaveStatus.NOT_OWNED }.map { "${it.region.rawValue}:${it.status.rawValue}" }
        return "snap owned=${list(snap.ownedRegions.map { it.rawValue })}" +
            " starter=${snap.starterRegion?.rawValue ?: "-"}" +
            " source=${snap.starterSource.rawValue}" +
            " locked=${if (snap.starterRegionLocked) 1 else 0}" +
            " bundle=${if (snap.bundleActive) 1 else 0}" +
            " pending=${list(snap.pendingProducts.map { it.key })}" +
            " revoked=${list(snap.revokedProducts.map { it.key })}" +
            " saves=${list(saves)}" +
            " rejected=${snap.rejectedKeyCount}" +
            " conflicts=${snap.conflictingKeyCount}"
    }

    fun format(decision: IapPurchaseDecision): String =
        "buy ${decision.product.key}=${decision.verdict.rawValue} charge=${decision.chargeMinorUnits}"

    fun format(result: IapAccessResult): String =
        "${result.network.rawValue}=${result.access.rawValue} days=${result.elapsedDays} regions=${list(result.playableRegions.map { it.rawValue })}"

    /**
     * Runs a standard-case script (commands split by ";"): `ev ID SEC PRODUCT
     * STATE`, `fetch ID SEC PRODUCT STATE`, `verified SEC`, `fallback
     * prefs|keychain|airroute|save REGION`, `claim REGION`, `buy PRODUCT`,
     * `restore online|offline SEC`, `access online|offline SEC`, `replay`, `snap`.
     */
    fun run(caseId: String, script: String): String {
        var ledger = IapLedger()
        var fetched = ArrayList<IapTransactionEvent>()
        val output = arrayListOf(caseId)
        for (command in script.split(";")) {
            val words = command.split(" ").filter { it.isNotEmpty() }
            val verb = words.firstOrNull() ?: continue
            val args = words.drop(1)
            fun bad(): Nothing = throw IapScriptException("bad arguments: $command")
            when (verb) {
                "ev", "fetch" -> {
                    if (args.size != 4) bad()
                    val id = args[0].toLongOrNull() ?: bad()
                    val sec = args[1].toLongOrNull() ?: bad()
                    val product = IapProduct.fromKey(args[2]) ?: bad()
                    val state = IapTransactionState.fromRaw(args[3]) ?: bad()
                    val event = IapTransactionEvent(id, sec, product, state)
                    if (verb == "ev") ledger = ledger.copy(events = ledger.events + event) else fetched.add(event)
                }
                "verified" -> {
                    if (args.size != 1) bad()
                    ledger = ledger.copy(lastVerifiedAtUnixSec = args[0].toLongOrNull() ?: bad())
                }
                "fallback" -> {
                    if (args.size != 2) bad()
                    val region = IapRegion.fromRaw(args[1]) ?: bad()
                    val f = ledger.starterFallback
                    ledger = ledger.copy(
                        starterFallback = when (args[0]) {
                            "prefs" -> f.copy(launcherPreferencesFreeMap = region)
                            "keychain" -> f.copy(keychainFreeMap = region)
                            "airroute" -> f.copy(airRoutesOpenedFirst = region)
                            "save" -> f.copy(earliestRealWorldSave = region)
                            else -> bad()
                        },
                    )
                }
                "claim" -> {
                    if (args.size != 1) bad()
                    val region = IapRegion.fromRaw(args[0]) ?: bad()
                    val result = claimStarter(region, ledger)
                    ledger = result.ledger
                    output.add("claim ${region.rawValue}=${result.verdict.rawValue}")
                }
                "buy" -> {
                    if (args.size != 1) bad()
                    val product = IapProduct.fromKey(args[0]) ?: bad()
                    output.add(format(evaluatePurchase(product, ledger)))
                }
                "restore" -> {
                    if (args.size != 2) bad()
                    val network = IapNetwork.fromRaw(args[0]) ?: bad()
                    val sec = args[1].toLongOrNull() ?: bad()
                    val result = restorePurchases(ledger, network, fetched, sec)
                    ledger = result.ledger
                    fetched = ArrayList()
                    output.add("restore=${result.outcome.label}")
                }
                "access" -> {
                    if (args.size != 2) bad()
                    val network = IapNetwork.fromRaw(args[0]) ?: bad()
                    val sec = args[1].toLongOrNull() ?: bad()
                    val result = evaluateAccess(ledger, network, sec)
                    ledger = result.ledger
                    output.add(format(result))
                }
                "replay" -> {
                    if (args.isNotEmpty()) bad()
                    val before = snapshot(ledger)
                    ledger = ledger.copy(events = ledger.events + ledger.events.reversed())
                    output.add(if (snapshot(ledger) == before) "replay=stable" else "replay=diverged")
                }
                "snap" -> {
                    if (args.isNotEmpty()) bad()
                    output.add(format(snapshot(ledger)))
                }
                else -> throw IapScriptException("unknown command: $verb")
            }
        }
        return output.joinToString("|")
    }

    /** Every standard case's output, in registry order. */
    fun standardCaseLines(): List<String> = IapEntitlementRegistry.standardCases.map { run(it.id, it.script) }

    /** FNV-1a 64 over UTF-8 bytes. */
    fun fnv1a64(text: String): ULong {
        var hash = 0xcbf2_9ce4_8422_2325uL
        for (byte in text.toByteArray(Charsets.UTF_8)) {
            hash = hash xor byte.toUByte().toULong()
            hash *= 0x0000_0100_0000_01b3uL
        }
        return hash
    }

    /** The ids of standard cases whose output differs from the expected line (empty: all match). */
    fun selfCheck(): List<String> = IapEntitlementRegistry.standardCases.mapNotNull { item ->
        val line = runCatching { run(item.id, item.script) }.getOrNull()
        if (line == item.expected) null else item.id
    }
}
