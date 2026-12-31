package io.github.a91453.railwaygame

// Decision 2120: a 1:1 Android port of
// `Sources/GamePresentation/AppStoreIAPEntitlementSpec.swift` (iOS decision
// 1522, aligned by decisions 1649 and 1656, family shares by decision 1856):
// the App Store 1.0 region-unlock entitlement contract (IAP-0 options
// 1A/2A/4A and the five-layer local/Keychain free-starter fallback). Pure
// values only: the four launch real-world 4-pick-1 regions, the single
// non-consumable `allRegionsBundle` plus the non-store `starterFreeRegion`
// record, the five-layer starter fallback, the four transaction states, the
// offline grace constant, the early-bird and future expansion step-up pricing
// constants, twelve App Review / player scenarios and sixteen standard cases
// whose verbatim output [AppStoreIAPEntitlementEngine],
// the iOS engine and `tools/ui-checks/iap_entitlement_restore_audit.py` all
// recompute.
//
// The type names keep the iOS names behind an `AppStore` prefix
// (`IAPRegion` -> [AppStoreIAPRegion]): decision 1672's port in
// `EntitlementContract.kt` already declares `IapRegion`, `IapLedger` and the
// rest, and two class files whose names differ only in case cannot live in
// one package on a case-insensitive disk. Enum constants are Kotlin-style;
// the iOS strings stay in `rawValue`.
//
// Nothing here talks to a store, and nothing reads it yet. Every quantity is
// an integer: seconds, days and minor currency units.

/**
 * One launch real-world 4-pick-1 map region (iOS `IAPRegion`). Rovaniemi is
 * always playable and excluded; unlaunched expansion regions are added only
 * when their map packs ship.
 */
enum class AppStoreIAPRegion(val rawValue: String) {
    TAIWAN("taiwan"),
    HONG_KONG("hongKong"),
    KYUSHU_YAMAGUCHI("kyushuYamaguchi"),
    KANSAI("kansai"),
    ;

    /** Position in [entries]; every list the engine prints follows it. */
    val order: Int
        get() = when (this) {
            TAIWAN -> 0
            HONG_KONG -> 1
            KYUSHU_YAMAGUCHI -> 2
            KANSAI -> 3
        }

    companion object {
        fun fromRaw(raw: String): AppStoreIAPRegion? = entries.firstOrNull { it.rawValue == raw }
    }
}

/**
 * Product kinds recognized by the entitlement contract (iOS `IAPProductKind`;
 * IAP-0 option 1A: a single non-consumable bundle, no single-region packs, no
 * company-branded train packs).
 */
enum class AppStoreIAPProductKind(val rawValue: String) {
    /**
     * The one real-world region the player picks for free on first launch,
     * kept by the five-layer local/Keychain fallback, never a zero-price store
     * product.
     */
    STARTER_FREE_REGION("starterFreeRegion"),

    /** The single non-consumable store product ("Unlock All Maps"). */
    ALL_REGIONS_BUNDLE("allRegionsBundle"),
    ;

    /** Only [ALL_REGIONS_BUNDLE] is registered and sold in the store. */
    val isStoreKitProduct: Boolean get() = this == ALL_REGIONS_BUNDLE

    companion object {
        fun fromRaw(raw: String): AppStoreIAPProductKind? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** A product: a kind and, for a starter record, its region (iOS `IAPProduct`). */
data class AppStoreIAPProduct(val kind: AppStoreIAPProductKind, val region: AppStoreIAPRegion?) {
    /** A starter record needs a region; the bundle must not have one. */
    val isWellFormed: Boolean
        get() = when (kind) {
            AppStoreIAPProductKind.STARTER_FREE_REGION -> region != null
            AppStoreIAPProductKind.ALL_REGIONS_BUNDLE -> region == null
        }

    /** Whether this product belongs to the store (paid non-consumable). */
    val isStoreKitProduct: Boolean get() = kind.isStoreKitProduct

    /**
     * `starterFreeRegion.taiwan` or `allRegionsBundle`. Not a store product
     * identifier: that waits for the store console setup.
     */
    val key: String get() = if (region != null) "${kind.rawValue}.${region.rawValue}" else kind.rawValue

    /** Starters 0–3, the bundle 4. */
    val sortIndex: Int
        get() = when (kind) {
            AppStoreIAPProductKind.STARTER_FREE_REGION -> region?.order ?: 0
            AppStoreIAPProductKind.ALL_REGIONS_BUNDLE -> AppStoreIAPRegion.entries.size
        }

    companion object {
        fun starter(region: AppStoreIAPRegion): AppStoreIAPProduct =
            AppStoreIAPProduct(AppStoreIAPProductKind.STARTER_FREE_REGION, region)

        val bundle: AppStoreIAPProduct = AppStoreIAPProduct(AppStoreIAPProductKind.ALL_REGIONS_BUNDLE, null)

        /** Reads [key] back; `null` for anything else (including retired single-region packs). */
        fun fromKey(key: String): AppStoreIAPProduct? {
            if (key == AppStoreIAPProductKind.ALL_REGIONS_BUNDLE.rawValue) return bundle
            val parts = key.split(".")
            if (parts.size != 2 || parts[0] != AppStoreIAPProductKind.STARTER_FREE_REGION.rawValue) return null
            val region = AppStoreIAPRegion.fromRaw(parts[1]) ?: return null
            return AppStoreIAPProduct(AppStoreIAPProductKind.STARTER_FREE_REGION, region)
        }
    }
}

/** Five-layer fallback source order for the free starter region (iOS `IAPStarterRegionSource`). */
enum class AppStoreIAPStarterRegionSource(val rawValue: String) {
    /** Layer 1: device-local launcher preferences (not cloud-synced). */
    LAUNCHER_PREFERENCES_FREE_MAP("launcherPreferencesFreeMap"),

    /** Layer 2: the keystore copy (survives reinstall). */
    KEYCHAIN_FREE_MAP("keychainFreeMap"),

    /** Layer 3: first eligible launch region among the air routes opened (pre-IAP upgrade). */
    AIR_ROUTES_OPENED_FIRST("airRoutesOpenedFirst"),

    /** Layer 4: earliest real-world save by creation time (first 3 saves scanned). */
    EARLIEST_REAL_WORLD_SAVE("earliestRealWorldSave"),

    /** Layer 5: none found yet; the player picks freely on the first real-world new game. */
    UNSELECTED_FIRST_LAUNCH("unselectedFirstLaunch"),
    ;

    companion object {
        fun fromRaw(raw: String): AppStoreIAPStarterRegionSource? = entries.firstOrNull { it.rawValue == raw }
    }
}

/**
 * Pure-value inputs for the five-layer free starter region fallback (iOS
 * `IAPStarterFallbackInput`). Callers map Rovaniemi, sandbox or unknown map
 * identifiers to `null`.
 */
data class AppStoreIAPStarterFallbackInput(
    val launcherPreferencesFreeMap: AppStoreIAPRegion? = null,
    val keychainFreeMap: AppStoreIAPRegion? = null,
    val airRoutesOpenedFirst: AppStoreIAPRegion? = null,
    val earliestRealWorldSave: AppStoreIAPRegion? = null,
)

/** Resolved free starter region and the layer that provided it (iOS `IAPStarterResolution`). */
data class AppStoreIAPStarterResolution(val region: AppStoreIAPRegion?, val source: AppStoreIAPStarterRegionSource) {
    val isLocked: Boolean get() = region != null
}

/** The state the store reports for one transaction, as the engine sees it (iOS `IAPTransactionState`). */
enum class AppStoreIAPTransactionState(val rawValue: String) {
    /** Signed by the store and not revoked: grants its product. */
    VERIFIED_ACTIVE("verifiedActive"),

    /** Ask to Buy: waiting for a parent. Grants nothing, charges nothing, no second request. */
    PENDING_ASK_TO_BUY("pendingAskToBuy"),

    /**
     * Refunded or revoked: the paid grant is withdrawn; existing saves stay
     * readable, playable and saveable, while new games in non-free regions are
     * locked until repurchased (IAP-0 option 4A).
     */
    REVOKED_REFUNDED("revokedRefunded"),

    /** Failed signature verification: never trusted, neither to grant nor to revoke. */
    UNVERIFIED_SIGNATURE_REJECTED("unverifiedSignatureRejected"),
    ;

    companion object {
        fun fromRaw(raw: String): AppStoreIAPTransactionState? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** The identity a replayed transaction is merged by (iOS `IAPTransactionKey`). */
data class AppStoreIAPTransactionKey(
    val originalTransactionID: Long,
    val purchaseTimestampSec: Long,
) : Comparable<AppStoreIAPTransactionKey> {
    /** A positive id and a timestamp not before 1970. */
    val isWellFormed: Boolean get() = originalTransactionID > 0 && purchaseTimestampSec >= 0

    override fun compareTo(other: AppStoreIAPTransactionKey): Int {
        if (originalTransactionID != other.originalTransactionID) {
            return originalTransactionID.compareTo(other.originalTransactionID)
        }
        return purchaseTimestampSec.compareTo(other.purchaseTimestampSec)
    }
}

/** One delivery of a transaction: a purchase, an update, a restore, a replay (iOS `IAPTransactionEvent`). */
data class AppStoreIAPTransactionEvent(
    val key: AppStoreIAPTransactionKey,
    val product: AppStoreIAPProduct,
    val state: AppStoreIAPTransactionState,
) {
    constructor(id: Long, at: Long, product: AppStoreIAPProduct, state: AppStoreIAPTransactionState) :
        this(AppStoreIAPTransactionKey(id, at), product, state)
}

/** The verdict before a purchase or a free claim is started (iOS `IAPPurchaseVerdict`). */
enum class AppStoreIAPPurchaseVerdict(val rawValue: String) {
    /** Go ahead and charge. */
    ALLOWED_PURCHASE("allowedPurchase"),

    /** Record the free starter region locally and in the keystore (no charge). */
    ALLOWED_FREE_CLAIM("allowedFreeClaim"),

    /** The player already owns this: never charge twice. */
    ALREADY_OWNED_BLOCKED("alreadyOwnedBlocked"),

    /** The same product is waiting for a parent's approval. */
    AWAITING_APPROVAL_BLOCKED("awaitingApprovalBlocked"),

    /** The region was covered by a refunded grant and cannot be claimed for free (decisions 1649 §5 / 1656). */
    REFUNDED_REGION_NOT_ELIGIBLE("refundedRegionNotEligible"),

    /** The free starter region was already chosen once. */
    STARTER_ALREADY_LOCKED_BLOCKED("starterAlreadyLockedBlocked"),

    /** The product cannot be bought through the store (starter pick, malformed product). */
    NOT_PURCHASABLE("notPurchasable"),
    ;

    companion object {
        fun fromRaw(raw: String): AppStoreIAPPurchaseVerdict? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** What a region's existing saves and new-game entry can do now (iOS `IAPSaveStatus`, option 4A). */
enum class AppStoreIAPSaveStatus(val rawValue: String) {
    /** Entitled (free starter or active bundle): existing saves and new games both allowed. */
    PLAYABLE("playable"),

    /**
     * The paid grant was revoked or refunded: existing saves stay readable,
     * playable and saveable (never read-only, never deleted); only a new game
     * in this non-free region is locked until the bundle is bought again.
     */
    EXISTING_SAVE_PLAYABLE_NEW_GAME_LOCKED("existingSavePlayableNewGameLocked"),

    /** Not owned and no revoked grant on record: new games locked. */
    NOT_OWNED("notOwned"),
    ;

    val canLoadAndPlayExistingSave: Boolean get() = this != NOT_OWNED
    val canSaveExistingGame: Boolean get() = this != NOT_OWNED
    val canStartNewGame: Boolean get() = this == PLAYABLE

    companion object {
        fun fromRaw(raw: String): AppStoreIAPSaveStatus? = entries.firstOrNull { it.rawValue == raw }
    }
}

/**
 * What the entitlement engine may do to a save file (iOS `IAPSaveFileAction`).
 * One case on purpose: no entitlement change ever deletes or rewrites a save.
 */
enum class AppStoreIAPSaveFileAction(val rawValue: String) {
    KEEP_UNTOUCHED("keepUntouched"),
    ;

    companion object {
        fun fromRaw(raw: String): AppStoreIAPSaveFileAction? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** Whether the store can be reached (iOS `IAPNetwork`). */
enum class AppStoreIAPNetwork(val rawValue: String) {
    ONLINE("online"),
    OFFLINE("offline"),
    ;

    companion object {
        fun fromRaw(raw: String): AppStoreIAPNetwork? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** What the owned regions can do when the game starts (iOS `IAPOfflineAccess`). */
enum class AppStoreIAPOfflineAccess(val rawValue: String) {
    /** Online: the cache is confirmed in the background, silently. */
    VERIFIED_ONLINE("verifiedOnline"),

    /** Offline inside the grace: play the cached regions. */
    CACHED_PLAYABLE("cachedPlayable"),

    /** Offline past the grace: still playable; confirm quietly when online next. */
    CACHED_PLAYABLE_REVERIFY_WHEN_ONLINE("cachedPlayableReverifyWhenOnline"),
    ;

    companion object {
        fun fromRaw(raw: String): AppStoreIAPOfflineAccess? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** The result of the Restore Purchases button (iOS `IAPRestoreOutcome`): exactly three outcomes. */
sealed interface AppStoreIAPRestoreOutcome {
    /** `restoredCount(1)`, `noPurchasesFound`, `networkUnavailableKeptLocalCache`. */
    val label: String

    /** N verified store purchases were found and unlocked. */
    data class RestoredCount(val count: Int) : AppStoreIAPRestoreOutcome {
        override val label: String get() = "restoredCount($count)"
    }

    /** The store answered and this account has no paid purchases: a plain message, not an error. */
    data object NoPurchasesFound : AppStoreIAPRestoreOutcome {
        override val label: String get() = "noPurchasesFound"
    }

    /** No network: the regions already verified on this device stay unlocked. */
    data object NetworkUnavailableKeptLocalCache : AppStoreIAPRestoreOutcome {
        override val label: String get() = "networkUnavailableKeptLocalCache"
    }
}

/**
 * The device's cache of store transactions plus the five-layer starter inputs
 * (iOS `IAPLedger`). Everything else is derived from it.
 */
data class AppStoreIAPLedger(
    val events: List<AppStoreIAPTransactionEvent> = emptyList(),
    /** Five-layer local/keystore inputs for the free starter region. */
    val starterFallback: AppStoreIAPStarterFallbackInput = AppStoreIAPStarterFallbackInput(),
    /** When the store last confirmed the cache (0: never). */
    val lastVerifiedAtUnixSec: Long = 0,
    /**
     * The original transactions a family member shared rather than this
     * account bought (iOS decision 1856): a revoked one of these is a family
     * share that ended, not a refund.
     */
    val familySharedOriginalIDs: Set<Long> = emptySet(),
)

/** An owner decision ratified in decision 1649 (IAP-0) (iOS `IAPResolvedOwnerDecision`). */
data class AppStoreIAPResolvedOwnerDecision(val key: String, val option: String, val value: String, val note: String)

/** A value still waiting for store console / release setup (iOS `IAPPendingOwnerDecision`). */
data class AppStoreIAPPendingOwnerDecision(val key: String, val gameDefault: String, val note: String)

/** An App Review or real-player situation and the standard case that plays it (iOS `IAPReviewScenario`). */
data class AppStoreIAPReviewScenario(val id: String, val title: String, val caseID: String)

/** A script and the one line it must print, verbatim (iOS `IAPStandardCase`). */
data class AppStoreIAPStandardCase(val id: String, val title: String, val script: String, val expected: String)

/** The constants, tables and standard cases (iOS `AppStoreIAPEntitlementRegistry`). */
object AppStoreIAPEntitlementRegistry {
    /** This port. */
    const val ANDROID_DECISION_NUMBER = 2120
    const val DECISION_NUMBER = 1522
    const val ALIGNED_DECISION_NUMBER = 1649

    /** A bought non-consumable stays playable offline for a hundred years. */
    const val OFFLINE_GRACE_DAYS: Long = 36500
    const val SECONDS_PER_DAY: Long = 86400
    const val OFFLINE_GRACE_SECONDS: Long = OFFLINE_GRACE_DAYS * SECONDS_PER_DAY

    /** IAP-0 (2A) 1.0 launch early-bird price: TWD 150 (15000 minor units). */
    const val ALL_REGIONS_BUNDLE_EARLY_BIRD_PRICE_MINOR_UNITS: Long = 15000

    /** IAP-0 (2A) later price for new buyers once the first expansion region ships: TWD 220. */
    const val ALL_REGIONS_BUNDLE_EXPANSION_PRICE_MINOR_UNITS: Long = 22000

    /** The 1.0 launch price the purchase guard charges. */
    const val ALL_REGIONS_BUNDLE_PRICE_MINOR_UNITS: Long = 15000

    /** How many save files the engine deletes, in every case: none. */
    const val SAVE_FILES_DELETED_BY_ENGINE = 0

    val regions: List<AppStoreIAPRegion> = AppStoreIAPRegion.entries.toList()
    val productKinds: List<AppStoreIAPProductKind> = AppStoreIAPProductKind.entries.toList()
    val storeKitProductKinds: List<AppStoreIAPProductKind> = AppStoreIAPProductKind.entries.filter { it.isStoreKitProduct }
    val starterRegionSources: List<AppStoreIAPStarterRegionSource> = AppStoreIAPStarterRegionSource.entries.toList()
    val transactionStates: List<AppStoreIAPTransactionState> = AppStoreIAPTransactionState.entries.toList()

    val resolvedOwnerDecisions: List<AppStoreIAPResolvedOwnerDecision> = listOf(
        AppStoreIAPResolvedOwnerDecision(key = "productLineup", option = "1A", value = "singleAllRegionsBundle", note = "單一非消耗性全地圖解鎖，不賣五個單區包或消耗性貨幣"),
        AppStoreIAPResolvedOwnerDecision(key = "allRegionsBundlePriceMinorUnits", option = "2A", value = "15000", note = "1.0 早鳥價 TWD 150／USD 4.99 級距（15000 最小單位）；未來首個新大區上架僅對新買家調升至 22000，已買者免費取得所有新區"),
        AppStoreIAPResolvedOwnerDecision(key = "trainCatalogAndTrademarkPolicy", option = "3A+5A", value = "presentationAppearanceMenuNoCompanyPacks", note = "不動 GameCore 與存檔，於表現層提供外觀選單；不賣任何公司名列車包"),
        AppStoreIAPResolvedOwnerDecision(key = "revokedSavePolicy", option = "4A", value = "existingSavePlayableNewGameLocked", note = "退款或離開家人共享後舊存檔照讀照玩照存、絕不刪檔，僅鎖定非免費區開新局並顯示一次提示"),
        AppStoreIAPResolvedOwnerDecision(key = "starterRegionChoice", option = "1A+107", value = "anyOfFourLocalKeychainFallback", note = "台灣／香港／九州山口／京阪神四選一免費鎖定（羅瓦涅米隨時可玩不列），採五層本機偏好與鑰匙圈回推，不依賴 0 元內購商品"),
    )

    val pendingOwnerDecisions: List<AppStoreIAPPendingOwnerDecision> = listOf(
        AppStoreIAPPendingOwnerDecision(key = "appStoreProductIdentifiers", gameDefault = "none", note = "App Store Connect 正式單一非消耗性商品 ID，待作者在 App Store Connect 建立"),
        AppStoreIAPPendingOwnerDecision(key = "familySharingEnrollment", gameDefault = "ownerConfirmInASC", note = "是否於 App Store Connect 開啟全地圖解鎖家人共享（開啟後不可關閉），待作者設定"),
        AppStoreIAPPendingOwnerDecision(key = "legacyFreeUpgradeFirstLockedBuild", gameDefault = "unassigned", note = "早期正式版老玩家免費升級截止 build 號，待發版前確認是否有既有公開版本"),
    )

    val reviewScenarios: List<AppStoreIAPReviewScenario> = listOf(
        AppStoreIAPReviewScenario(id = "S01", title = "首次安裝任選台灣為免費首區（寫入本機與鑰匙圈，不依賴 0 元內購）", caseID = "C01"),
        AppStoreIAPReviewScenario(id = "S02", title = "重複領取台灣、改選他區與購買首區皆遭攔截", caseID = "C02"),
        AppStoreIAPReviewScenario(id = "S03", title = "選完首區後以早鳥價購買單一全地圖解鎖全部 4 區並擋重複購買", caseID = "C03"),
        AppStoreIAPReviewScenario(id = "S04", title = "已擁全地圖解鎖再點購買與領首區皆攔截", caseID = "C04"),
        AppStoreIAPReviewScenario(id = "S05", title = "小孩帳號購買全地圖解鎖觸發 pendingAskToBuy 與核准解鎖", caseID = "C05"),
        AppStoreIAPReviewScenario(id = "S06", title = "全地圖解鎖退款依 4A 維持舊存檔可玩可存僅鎖開新局、禁轉免費並可重買恢復", caseID = "C06"),
        AppStoreIAPReviewScenario(id = "S07", title = "未選首區買斷全地圖退款不可轉免費領回，新交易仍受聯集保護", caseID = "C07"),
        AppStoreIAPReviewScenario(id = "S08", title = "驗簽失敗不授信也不撤銷有效全地圖解鎖", caseID = "C08"),
        AppStoreIAPReviewScenario(id = "S09", title = "換新裝置恢復全地圖解鎖並以鑰匙圈回推免費首區", caseID = "C09"),
        AppStoreIAPReviewScenario(id = "S10", title = "無網路飛航模式玩已買 4 區不掉鎖", caseID = "C10"),
        AppStoreIAPReviewScenario(id = "S11", title = "離線按恢復購買保留本機快取與免費首區", caseID = "C11"),
        AppStoreIAPReviewScenario(id = "S12", title = "交易事件亂序重播冪等性與 4A 狀態穩定", caseID = "C12"),
    )

    val standardCases: List<AppStoreIAPStandardCase> = listOf(
        AppStoreIAPStandardCase(id = "C01", title = "首次安裝選台灣為免費首區（本機偏好與鑰匙圈）", script = "claim taiwan; snap", expected = "C01|claim taiwan=allowedFreeClaim|snap owned=taiwan starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=0 pending=- revoked=- saves=taiwan:playable rejected=0 conflicts=0"),
        AppStoreIAPStandardCase(id = "C02", title = "重複領取台灣、改選京阪神與買首區皆攔截", script = "claim taiwan; claim taiwan; claim kansai; buy starterFreeRegion.taiwan; snap", expected = "C02|claim taiwan=allowedFreeClaim|claim taiwan=alreadyOwnedBlocked|claim kansai=starterAlreadyLockedBlocked|buy starterFreeRegion.taiwan=notPurchasable charge=0|snap owned=taiwan starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=0 pending=- revoked=- saves=taiwan:playable rejected=0 conflicts=0"),
        AppStoreIAPStandardCase(id = "C03", title = "首區後以早鳥價買單一全地圖解鎖全部 4 區", script = "claim taiwan; buy allRegionsBundle; ev 3001 3000 allRegionsBundle verifiedActive; buy allRegionsBundle; snap", expected = "C03|claim taiwan=allowedFreeClaim|buy allRegionsBundle=allowedPurchase charge=15000|buy allRegionsBundle=alreadyOwnedBlocked charge=0|snap owned=taiwan,hongKong,kyushuYamaguchi,kansai starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=1 pending=- revoked=- saves=taiwan:playable,hongKong:playable,kyushuYamaguchi:playable,kansai:playable rejected=0 conflicts=0"),
        AppStoreIAPStandardCase(id = "C04", title = "已有全地圖解鎖再點購買與領首區皆攔截", script = "ev 3001 3000 allRegionsBundle verifiedActive; buy allRegionsBundle; claim hongKong; snap", expected = "C04|buy allRegionsBundle=alreadyOwnedBlocked charge=0|claim hongKong=alreadyOwnedBlocked|snap owned=taiwan,hongKong,kyushuYamaguchi,kansai starter=- source=unselectedFirstLaunch locked=0 bundle=1 pending=- revoked=- saves=taiwan:playable,hongKong:playable,kyushuYamaguchi:playable,kansai:playable rejected=0 conflicts=0"),
        AppStoreIAPStandardCase(id = "C05", title = "小孩帳號購買全地圖解鎖等待家長同意並核准", script = "claim taiwan; ev 2001 2000 allRegionsBundle pendingAskToBuy; buy allRegionsBundle; snap; ev 2001 2000 allRegionsBundle verifiedActive; snap", expected = "C05|claim taiwan=allowedFreeClaim|buy allRegionsBundle=awaitingApprovalBlocked charge=0|snap owned=taiwan starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=0 pending=allRegionsBundle revoked=- saves=taiwan:playable rejected=0 conflicts=0|snap owned=taiwan,hongKong,kyushuYamaguchi,kansai starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=1 pending=- revoked=- saves=taiwan:playable,hongKong:playable,kyushuYamaguchi:playable,kansai:playable rejected=0 conflicts=0"),
        AppStoreIAPStandardCase(id = "C06", title = "4A 全地圖退款：舊存檔照玩照存僅鎖非免費區開新局、他區禁免費領回，重買恢復", script = "claim taiwan; ev 3001 3000 allRegionsBundle verifiedActive; ev 3001 3000 allRegionsBundle revokedRefunded; snap; claim hongKong; buy allRegionsBundle; ev 3002 5000 allRegionsBundle verifiedActive; snap", expected = "C06|claim taiwan=allowedFreeClaim|snap owned=taiwan starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=0 pending=- revoked=allRegionsBundle saves=taiwan:playable,hongKong:existingSavePlayableNewGameLocked,kyushuYamaguchi:existingSavePlayableNewGameLocked,kansai:existingSavePlayableNewGameLocked rejected=0 conflicts=0|claim hongKong=refundedRegionNotEligible|buy allRegionsBundle=allowedPurchase charge=15000|snap owned=taiwan,hongKong,kyushuYamaguchi,kansai starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=1 pending=- revoked=allRegionsBundle saves=taiwan:playable,hongKong:playable,kyushuYamaguchi:playable,kansai:playable rejected=0 conflicts=0"),
        AppStoreIAPStandardCase(id = "C07", title = "未選首區全地圖退款禁轉免費首區，新交易聯集保護仍有效", script = "ev 3001 2000 allRegionsBundle verifiedActive; ev 3001 2000 allRegionsBundle revokedRefunded; claim kansai; ev 3002 3000 allRegionsBundle verifiedActive; snap", expected = "C07|claim kansai=refundedRegionNotEligible|snap owned=taiwan,hongKong,kyushuYamaguchi,kansai starter=- source=unselectedFirstLaunch locked=0 bundle=1 pending=- revoked=allRegionsBundle saves=taiwan:playable,hongKong:playable,kyushuYamaguchi:playable,kansai:playable rejected=0 conflicts=0"),
        AppStoreIAPStandardCase(id = "C08", title = "驗簽失敗不授信也不撤銷有效全地圖解鎖", script = "claim taiwan; ev 3001 2000 allRegionsBundle unverifiedSignatureRejected; buy allRegionsBundle; ev 3002 3000 allRegionsBundle verifiedActive; ev 3002 3000 allRegionsBundle unverifiedSignatureRejected; snap", expected = "C08|claim taiwan=allowedFreeClaim|buy allRegionsBundle=allowedPurchase charge=15000|snap owned=taiwan,hongKong,kyushuYamaguchi,kansai starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=1 pending=- revoked=- saves=taiwan:playable,hongKong:playable,kyushuYamaguchi:playable,kansai:playable rejected=1 conflicts=0"),
        AppStoreIAPStandardCase(id = "C09", title = "換新裝置恢復購買還原全地圖解鎖並以鑰匙圈回推首區", script = "fallback keychain hongKong; fetch 3001 3000 allRegionsBundle verifiedActive; restore online 90000; snap; claim kansai", expected = "C09|restore=restoredCount(1)|snap owned=taiwan,hongKong,kyushuYamaguchi,kansai starter=hongKong source=keychainFreeMap locked=1 bundle=1 pending=- revoked=- saves=taiwan:playable,hongKong:playable,kyushuYamaguchi:playable,kansai:playable rejected=0 conflicts=0|claim kansai=alreadyOwnedBlocked"),
        AppStoreIAPStandardCase(id = "C10", title = "飛航模式玩已買 4 區不掉鎖", script = "claim taiwan; ev 3001 2000 allRegionsBundle verifiedActive; verified 10000; access offline 269205; snap", expected = "C10|claim taiwan=allowedFreeClaim|offline=cachedPlayable days=3 regions=taiwan,hongKong,kyushuYamaguchi,kansai|snap owned=taiwan,hongKong,kyushuYamaguchi,kansai starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=1 pending=- revoked=- saves=taiwan:playable,hongKong:playable,kyushuYamaguchi:playable,kansai:playable rejected=0 conflicts=0"),
        AppStoreIAPStandardCase(id = "C11", title = "離線按恢復購買保留快取與免費首區", script = "claim hongKong; verified 10000; fetch 3001 3000 allRegionsBundle verifiedActive; restore offline 20000; snap; access offline 20000", expected = "C11|claim hongKong=allowedFreeClaim|restore=networkUnavailableKeptLocalCache|snap owned=hongKong starter=hongKong source=launcherPreferencesFreeMap locked=1 bundle=0 pending=- revoked=- saves=hongKong:playable rejected=0 conflicts=0|offline=cachedPlayable days=0 regions=hongKong"),
        AppStoreIAPStandardCase(id = "C12", title = "交易亂序重播冪等與 4A 狀態穩定", script = "claim kyushuYamaguchi; ev 3001 2000 allRegionsBundle revokedRefunded; ev 3001 2000 allRegionsBundle verifiedActive; ev 3002 2100 allRegionsBundle pendingAskToBuy; ev 3001 2000 allRegionsBundle pendingAskToBuy; snap; replay; snap", expected = "C12|claim kyushuYamaguchi=allowedFreeClaim|snap owned=kyushuYamaguchi starter=kyushuYamaguchi source=launcherPreferencesFreeMap locked=1 bundle=0 pending=allRegionsBundle revoked=allRegionsBundle saves=taiwan:existingSavePlayableNewGameLocked,hongKong:existingSavePlayableNewGameLocked,kyushuYamaguchi:playable,kansai:existingSavePlayableNewGameLocked rejected=0 conflicts=0|replay=stable|snap owned=kyushuYamaguchi starter=kyushuYamaguchi source=launcherPreferencesFreeMap locked=1 bundle=0 pending=allRegionsBundle revoked=allRegionsBundle saves=taiwan:existingSavePlayableNewGameLocked,hongKong:existingSavePlayableNewGameLocked,kyushuYamaguchi:playable,kansai:existingSavePlayableNewGameLocked rejected=0 conflicts=0"),
        AppStoreIAPStandardCase(id = "C13", title = "五層免費首區回推優先序與鎖定驗證", script = "fallback save kansai; snap; fallback airroute kyushuYamaguchi; snap; fallback keychain hongKong; snap; fallback prefs taiwan; snap; claim kansai", expected = "C13|snap owned=kansai starter=kansai source=earliestRealWorldSave locked=1 bundle=0 pending=- revoked=- saves=kansai:playable rejected=0 conflicts=0|snap owned=kyushuYamaguchi starter=kyushuYamaguchi source=airRoutesOpenedFirst locked=1 bundle=0 pending=- revoked=- saves=kyushuYamaguchi:playable rejected=0 conflicts=0|snap owned=hongKong starter=hongKong source=keychainFreeMap locked=1 bundle=0 pending=- revoked=- saves=hongKong:playable rejected=0 conflicts=0|snap owned=taiwan starter=taiwan source=launcherPreferencesFreeMap locked=1 bundle=0 pending=- revoked=- saves=taiwan:playable rejected=0 conflicts=0|claim kansai=starterAlreadyLockedBlocked"),
        AppStoreIAPStandardCase(id = "C14", title = "恢復購買查無紀錄後選京阪神首區並查全地圖早鳥價", script = "restore online 50000; snap; claim kansai; buy allRegionsBundle; snap", expected = "C14|restore=noPurchasesFound|snap owned=- starter=- source=unselectedFirstLaunch locked=0 bundle=0 pending=- revoked=- saves=- rejected=0 conflicts=0|claim kansai=allowedFreeClaim|buy allRegionsBundle=allowedPurchase charge=15000|snap owned=kansai starter=kansai source=launcherPreferencesFreeMap locked=1 bundle=0 pending=- revoked=- saves=kansai:playable rejected=0 conflicts=0"),
        AppStoreIAPStandardCase(id = "C15", title = "全地圖退款 4A 保留、恢復購買不計 0 元首區紀錄、重買恢復", script = "fallback keychain hongKong; ev 3001 3000 allRegionsBundle verifiedActive; ev 3001 3000 allRegionsBundle revokedRefunded; snap; fetch 1001 1000 starterFreeRegion.hongKong verifiedActive; restore online 6000; snap; ev 3002 8000 allRegionsBundle verifiedActive; snap", expected = "C15|snap owned=hongKong starter=hongKong source=keychainFreeMap locked=1 bundle=0 pending=- revoked=allRegionsBundle saves=taiwan:existingSavePlayableNewGameLocked,hongKong:playable,kyushuYamaguchi:existingSavePlayableNewGameLocked,kansai:existingSavePlayableNewGameLocked rejected=0 conflicts=0|restore=noPurchasesFound|snap owned=hongKong starter=hongKong source=keychainFreeMap locked=1 bundle=0 pending=- revoked=allRegionsBundle saves=taiwan:existingSavePlayableNewGameLocked,hongKong:playable,kyushuYamaguchi:existingSavePlayableNewGameLocked,kansai:existingSavePlayableNewGameLocked rejected=0 conflicts=0|snap owned=taiwan,hongKong,kyushuYamaguchi,kansai starter=hongKong source=keychainFreeMap locked=1 bundle=1 pending=- revoked=allRegionsBundle saves=taiwan:playable,hongKong:playable,kyushuYamaguchi:playable,kansai:playable rejected=0 conflicts=0"),
        AppStoreIAPStandardCase(id = "C16", title = "兩筆首區取最早、時鐘倒退與寬限期外仍可玩、同鍵異品拒收", script = "ev 1002 1100 starterFreeRegion.taiwan verifiedActive; ev 1001 1050 starterFreeRegion.kyushuYamaguchi verifiedActive; ev 4001 4000 allRegionsBundle verifiedActive; ev 4001 4000 starterFreeRegion.hongKong verifiedActive; verified 10000; access offline 5000; access offline 3153610001; access online 3153620000; snap", expected = "C16|offline=cachedPlayable days=0 regions=kyushuYamaguchi|offline=cachedPlayableReverifyWhenOnline days=36500 regions=kyushuYamaguchi|online=verifiedOnline days=36500 regions=kyushuYamaguchi|snap owned=kyushuYamaguchi starter=kyushuYamaguchi source=keychainFreeMap locked=1 bundle=0 pending=- revoked=- saves=kyushuYamaguchi:playable rejected=0 conflicts=1"),
    )

    /**
     * FNV-1a 64 of every `expected` line joined by "\n" (UTF-8). The iOS
     * registry and the Python audit pin the same number.
     */
    const val STANDARD_CASES_DIGEST_FNV1A64: ULong = 0x1f79_ddca_b9e3_6764uL
}
