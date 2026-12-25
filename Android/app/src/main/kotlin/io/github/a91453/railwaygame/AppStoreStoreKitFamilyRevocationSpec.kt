package io.github.a91453.railwaygame

// Decision 2107: the Android copy of iOS decision 1569 as aligned by decision
// 1649, `Sources/GamePresentation/AppStoreStoreKitFamilyRevocationSpec.swift`.
// What a family share, a refund, the end of a promotion, an account switch, Ask
// to Buy and a free pick made on two devices do to the four launch regions:
// existing saves always stay readable, playable and saveable, and only new
// games in regions the player is not entitled to are locked (option 4A).
//
// Values and tables only. Names, order and texts are iOS's; each enum keeps the
// iOS case name in `rawValue`. AppStoreStoreKitFamilyRevocationEngineTest reads
// the Swift file and fails when the two differ. Nothing in the app calls this
// yet, and nothing here talks to a store or reads a clock.

/** The four launch regions are the ones [IapRegion] already lists, in the same order. */
typealias StoreKitFamilyRevocationRegion = IapRegion

/** An id, a title, a script and the line it must print: the shape [IapStandardCase] already has. */
typealias StoreKitFamilyRevocationStandardCase = IapStandardCase

/** Where an entitlement comes from, in hierarchy order: when several grant one region, the first is the one shown. */
enum class StoreKitFamilyRevocationOrigin(val rawValue: String) {
    /** "Unlock All Maps" bought by this account. */
    BUNDLE_ALL_REGIONS("bundleAllRegions"),
    /** "Unlock All Maps" shared by the family organizer. */
    FAMILY_SHARED("familyShared"),
    /** A promotion or a test build; may end. */
    PROMO_OR_TEST_FLIGHT("promoOrTestFlight"),
    /** The one region the player chose for free: a local record, never a store product. */
    FREE_STARTER_PICK("freeStarterPick"),
    ;

    /** Position in the hierarchy; lower wins. */
    val rank: Int get() = ordinal

    /** Only this account's own purchase supersedes the free pick: a share or a promotion can go away. */
    val isOwnPaid: Boolean get() = this == BUNDLE_ALL_REGIONS
}

/** What one grant covers. */
sealed interface StoreKitFamilyRevocationScope {
    data object AllRegions : StoreKitFamilyRevocationScope

    data class Region(val region: StoreKitFamilyRevocationRegion) : StoreKitFamilyRevocationScope

    fun covers(region: StoreKitFamilyRevocationRegion): Boolean = when (this) {
        AllRegions -> true
        is Region -> this.region == region
    }

    /** `all` or the region's name, as the scripts and the printed lines write it. */
    val token: String
        get() = when (this) {
            AllRegions -> "all"
            is Region -> region.rawValue
        }

    companion object {
        fun fromToken(token: String): StoreKitFamilyRevocationScope? =
            if (token == "all") AllRegions else StoreKitFamilyRevocationRegion.fromRaw(token)?.let(::Region)
    }
}

/** Why the store took an entitlement back. The order settles two revocations of the same second. */
enum class StoreKitFamilyRevocationReason(val rawValue: String) {
    REFUNDED("refunded"),
    /** The organizer stopped sharing, or this member left the family. */
    FAMILY_SHARING_EXITED("familySharingExited"),
    /** A promotion or a test build ended. */
    ENTITLEMENT_EXPIRED("entitlementExpired"),
}

/** Why a delivery was not trusted. A rejected delivery grants and revokes nothing. */
enum class StoreKitFamilyRevocationRejection(val rawValue: String) {
    EMPTY_TRANSACTION_ID("emptyTransactionID"),
    EMPTY_ACCOUNT_TOKEN("emptyAccountToken"),
    NEGATIVE_TIMESTAMP("negativeTimestamp"),
    VERIFIED_BEFORE_PURCHASE("verifiedBeforePurchase"),
    SCOPE_MISMATCH("scopeMismatch"),
    CONFLICTING_DUPLICATE("conflictingDuplicate"),
    UNKNOWN_TRANSACTION("unknownTransaction"),
    REVOCATION_BEFORE_PURCHASE("revocationBeforePurchase"),
}

/** What a region is to the player right now (option 4A). */
enum class StoreKitFamilyRevocationRegionStatus(val rawValue: String) {
    /** Entitled: existing saves and new games. */
    PLAYABLE("playable"),
    /** Not entitled, with a local save: the save opens, plays, builds and saves as before; only a new game is locked. */
    EXISTING_SAVE_PLAYABLE_NEW_GAME_LOCKED("existingSavePlayableNewGameLocked"),
    /** Not entitled and no local save here. */
    LOCKED("locked"),
    ;

    val canOpenSave: Boolean get() = this != LOCKED
    val canOperateExistingLines: Boolean get() = this != LOCKED
    val canSaveExistingGame: Boolean get() = this != LOCKED
    val keepsHistoryAndRecords: Boolean get() = true
    val canBuyNewLine: Boolean get() = this != LOCKED
    val canBuyNewTrain: Boolean get() = this != LOCKED
    val canExpandNetwork: Boolean get() = this != LOCKED
    val canStartNewGame: Boolean get() = this == PLAYABLE
}

/** How one free pick came out after every device's picks were merged. */
enum class StoreKitFamilyRevocationPickVerdict(val rawValue: String) {
    /** Holds the free slot. */
    WINNER("winner"),
    /** Its region is, or was when it was picked, paid by this account: it does not hold the slot. */
    RELEASED("released"),
    /** Another device picked first within the conflict window. */
    CONCURRENT_LOST("concurrentLost"),
    /** Picked after the window, when the slot was already held. */
    LATE_DUPLICATE("lateDuplicate"),
}

/** An Ask to Buy request as the player sees it. */
enum class StoreKitFamilyRevocationAskState(val rawValue: String) {
    /** Waiting for a parent: a quiet badge, never a failure. */
    AWAITING_PARENT("awaitingParent"),
    /** The approved purchase has arrived. */
    APPROVED("approved"),
    /** The hold window passed with no purchase: the badge goes away quietly. */
    EXPIRED("expired"),
}

/** The gate before asking the store to buy: only the all-regions bundle is sold. */
enum class StoreKitFamilyRevocationPurchaseGate(val rawValue: String) {
    ALLOWED("allowed"),
    ALREADY_ENTITLED("alreadyEntitled"),
    AWAITING_PARENT_BLOCKED("awaitingParentBlocked"),
    SINGLE_REGION_PACK_NOT_OFFERED("singleRegionPackNotOffered"),
}

/** The gate before choosing the free region. */
enum class StoreKitFamilyRevocationPickGate(val rawValue: String) {
    ALLOWED("allowed"),
    ALREADY_ENTITLED("alreadyEntitled"),
    REFUNDED_REGION_NOT_ELIGIBLE("refundedRegionNotEligible"),
    SLOT_LOCKED("slotLocked"),
}

/** What the store answered a purchase with. */
enum class StoreKitFamilyRevocationPurchaseOutcome(val rawValue: String) {
    SUCCESS("success"),
    PENDING("pending"),
    USER_CANCELLED("userCancelled"),
    FAILED("failed"),
}

/** What the player is told about a purchase outcome. */
enum class StoreKitFamilyRevocationNotice(val rawValue: String) {
    UNLOCKED("unlocked"),
    AWAITING_PARENT_APPROVAL("awaitingParentApproval"),
    NONE("none"),
    RETRY_LATER("retryLater"),
    ;

    /** Only a real failure is shown as an error; waiting for a parent never is. */
    val isError: Boolean get() = this == RETRY_LATER
}

/** One delivery of a store transaction, or of a synced free-pick record, as plain values. */
data class StoreKitFamilyRevocationGrant(
    val transactionID: String,
    /** The account the transaction belongs to. */
    val accountToken: String,
    val origin: StoreKitFamilyRevocationOrigin,
    val scope: StoreKitFamilyRevocationScope,
    val purchasedAtSec: Long,
    val verifiedAtSec: Long,
    /** The device that sent a free pick; empty for store grants. */
    val deviceID: String = "",
)

/** The store's word that one transaction was taken back. */
data class StoreKitFamilyRevocationRevocation(
    val transactionID: String,
    val revokedAtSec: Long,
    val reason: StoreKitFamilyRevocationReason,
)

/** An Ask to Buy request sent to a parent. */
data class StoreKitFamilyRevocationAskRequest(
    val accountToken: String,
    val scope: StoreKitFamilyRevocationScope,
    val submittedAtSec: Long,
)

/** Everything the device keeps. The engine derives every answer from this alone. */
data class StoreKitFamilyRevocationLedger(
    val accountToken: String,
    /** Never moves backward. */
    val effectiveNowSec: Long = 0,
    val grants: List<StoreKitFamilyRevocationGrant> = emptyList(),
    val revocations: List<StoreKitFamilyRevocationRevocation> = emptyList(),
    val asks: List<StoreKitFamilyRevocationAskRequest> = emptyList(),
    /** The regions a local save has built in. */
    val savesWithContent: Set<StoreKitFamilyRevocationRegion> = emptySet(),
)

/** One region in a snapshot. */
data class StoreKitFamilyRevocationRegionState(
    val region: StoreKitFamilyRevocationRegion,
    val status: StoreKitFamilyRevocationRegionStatus,
    /** Every origin granting it now, in hierarchy order; the first is the one shown. */
    val origins: List<StoreKitFamilyRevocationOrigin>,
    /** Recently revoked: time for the one notice that saves go on and new games are locked. */
    val revocationNoticeWindowActive: Boolean,
) {
    val primaryOrigin: StoreKitFamilyRevocationOrigin? get() = origins.firstOrNull()
}

/** One free pick and how it came out. */
data class StoreKitFamilyRevocationPickRecord(
    val transactionID: String,
    val region: StoreKitFamilyRevocationRegion,
    val deviceID: String,
    val verifiedAtSec: Long,
    val verdict: StoreKitFamilyRevocationPickVerdict,
)

/** One Ask to Buy request and its state now. */
data class StoreKitFamilyRevocationAskRecord(
    val scope: StoreKitFamilyRevocationScope,
    val submittedAtSec: Long,
    val state: StoreKitFamilyRevocationAskState,
)

/** One rejected delivery (`revoke.` before a revocation's transaction). */
data class StoreKitFamilyRevocationRejectedRecord(val id: String, val reason: StoreKitFamilyRevocationRejection)

/** One revoked transaction of the signed-in account. */
data class StoreKitFamilyRevocationRevokedRecord(
    val transactionID: String,
    val reason: StoreKitFamilyRevocationReason,
    val revokedAtSec: Long,
)

/** What the player has right now, derived from the ledger alone. */
data class StoreKitFamilyRevocationSnapshot(
    val nowSec: Long,
    val accountToken: String,
    val regions: List<StoreKitFamilyRevocationRegionState>,
    val pickHolder: StoreKitFamilyRevocationRegion?,
    val picks: List<StoreKitFamilyRevocationPickRecord>,
    val asks: List<StoreKitFamilyRevocationAskRecord>,
    val revoked: List<StoreKitFamilyRevocationRevokedRecord>,
    val rejected: List<StoreKitFamilyRevocationRejectedRecord>,
    /** Valid transactions of other accounts, kept apart and never counted. */
    val isolatedTransactionCount: Int,
) {
    /** The engine never deletes or rewrites a save file, whatever happens. */
    val saveFilesDeletedByEngine: Int get() = 0

    fun state(of: StoreKitFamilyRevocationRegion): StoreKitFamilyRevocationRegionState? = regions.firstOrNull { it.region == of }
}

/** Whether a rule is arithmetic, decided by the owner, or a default time window still to be tuned. */
enum class StoreKitFamilyRevocationValueBasis(val rawValue: String) {
    EXACT_MATH("exactMath"),
    OWNER_DECIDED("ownerDecided"),
    GAME_DEFAULT("gameDefault"),
}

data class StoreKitFamilyRevocationPendingAssumption(
    val key: String,
    val basis: StoreKitFamilyRevocationValueBasis,
    val value: String,
    val note: String,
)

data class StoreKitFamilyRevocationScenario(val id: String, val title: String, val caseIDs: List<String>)

/** The registry: constants, rules with their basis, scenarios and standard cases. */
object AppStoreStoreKitFamilyRevocationSpec {
    const val DECISION_NUMBER: Long = 1569
    const val ALIGNED_DECISION_NUMBER: Long = 1649

    const val SECONDS_PER_DAY: Long = 86_400

    // gameDefault
    const val ASK_TO_BUY_HOLD_WINDOW_SEC: Long = 86_400
    const val FAMILY_EXIT_COOLDOWN_SEC: Long = 259_200
    const val FREE_PICK_CONFLICT_WINDOW_SEC: Long = 600

    val pendingAssumptions: List<StoreKitFamilyRevocationPendingAssumption> = listOf(
        StoreKitFamilyRevocationPendingAssumption(key = "monotonicEffectiveTime", basis = StoreKitFamilyRevocationValueBasis.EXACT_MATH, value = "now' = max(now, input), input < 0 rejected", note = "A clock moved backward never reopens a notice window or un-expires an ask."),
        StoreKitFamilyRevocationPendingAssumption(key = "entitlementUnion", basis = StoreKitFamilyRevocationValueBasis.EXACT_MATH, value = "entitled = union(scope of active grants of the account) + pick holder", note = "Order and repetition of deliveries change nothing."),
        StoreKitFamilyRevocationPendingAssumption(key = "originHierarchy", basis = StoreKitFamilyRevocationValueBasis.EXACT_MATH, value = "bundleAllRegions < familyShared < promoOrTestFlight < freeStarterPick", note = "The first origin granting a region is the one shown."),
        StoreKitFamilyRevocationPendingAssumption(key = "earliestVerifiedPickWins", basis = StoreKitFamilyRevocationValueBasis.EXACT_MATH, value = "sort picks by (verifiedAtSec, deviceID, transactionID)", note = "Every device converges on the same holder."),
        StoreKitFamilyRevocationPendingAssumption(key = "singleFreeHolder", basis = StoreKitFamilyRevocationValueBasis.EXACT_MATH, value = "count(regions shown as freeStarterPick) <= 1", note = "Per account."),
        StoreKitFamilyRevocationPendingAssumption(key = "paidRegionNeverRevertsToFree", basis = StoreKitFamilyRevocationValueBasis.EXACT_MATH, value = "pick of a region paid at or before its time is released forever", note = "A refund never turns a bought region into the free one."),
        StoreKitFamilyRevocationPendingAssumption(key = "revocationEarliestSticky", basis = StoreKitFamilyRevocationValueBasis.EXACT_MATH, value = "revokedAt = min over deliveries, ties by reason order", note = "Once revoked, a transaction stays revoked."),
        StoreKitFamilyRevocationPendingAssumption(key = "saveFilesNeverDeleted", basis = StoreKitFamilyRevocationValueBasis.EXACT_MATH, value = "saveFilesDeletedByEngine = 0; existing saves stay playable and saveable", note = "IAP-0 4A: revocation locks only non-free new games, never existing saves."),
        StoreKitFamilyRevocationPendingAssumption(key = "productLineup", basis = StoreKitFamilyRevocationValueBasis.OWNER_DECIDED, value = "singleAllRegionsBundle", note = "IAP-0 1A: only the single non-consumable allRegions bundle is sold."),
        StoreKitFamilyRevocationPendingAssumption(key = "revokedSavePolicy", basis = StoreKitFamilyRevocationValueBasis.OWNER_DECIDED, value = "existingSavePlayableNewGameLocked", note = "IAP-0 4A: existing saves stay readable, playable and saveable; only new games lock."),
        StoreKitFamilyRevocationPendingAssumption(key = "starterRegionPersistence", basis = StoreKitFamilyRevocationValueBasis.OWNER_DECIDED, value = "fiveLayerLocalKeychainFallback", note = "IAP-0 / 107: free starter comes from 5-layer local/Keychain fallback, never a Price Tier 0 IAP."),
        StoreKitFamilyRevocationPendingAssumption(key = "askToBuyHoldWindowSec", basis = StoreKitFamilyRevocationValueBasis.GAME_DEFAULT, value = "86400", note = "How long an Ask to Buy badge waits for a parent."),
        StoreKitFamilyRevocationPendingAssumption(key = "familyExitCooldownSec", basis = StoreKitFamilyRevocationValueBasis.GAME_DEFAULT, value = "259200", note = "After a revocation or family exit, how long the one-time revocation notice window stays active; existing saves stay saveable forever."),
        StoreKitFamilyRevocationPendingAssumption(key = "freePickConflictWindowSec", basis = StoreKitFamilyRevocationValueBasis.GAME_DEFAULT, value = "600", note = "Two devices picking within this are a sync conflict, later is a duplicate."),
    )

    val scenarios: List<StoreKitFamilyRevocationScenario> = listOf(
        StoreKitFamilyRevocationScenario(id = "S01", title = "A family member inherits all four launch regions, leaves, and keeps Taiwan and Kansai saves playable and saveable while non-free new games lock", caseIDs = listOf("C01")),
        StoreKitFamilyRevocationScenario(id = "S02", title = "iPhone and iPad claim different free regions via Keychain sync at the same time", caseIDs = listOf("C02", "C03")),
        StoreKitFamilyRevocationScenario(id = "S03", title = "Buying the single all-regions bundle supersedes the free slot, blocks single-region packs, and restores the original starter if refunded", caseIDs = listOf("C04", "C05")),
        StoreKitFamilyRevocationScenario(id = "S04", title = "Own bundle refunded while family-shared bundle still keeps all four launch regions playable", caseIDs = listOf("C06")),
        StoreKitFamilyRevocationScenario(id = "S05", title = "Whole bundle revoked and the prior free starter returns while other saves stay playable and saveable", caseIDs = listOf("C07")),
        StoreKitFamilyRevocationScenario(id = "S06", title = "Ask to Buy on all-regions bundle before and after the parent approves", caseIDs = listOf("C08")),
        StoreKitFamilyRevocationScenario(id = "S07", title = "Ask to Buy runs out quietly and a clock moved back does not revive it", caseIDs = listOf("C09")),
        StoreKitFamilyRevocationScenario(id = "S08", title = "Switching Apple accounts isolates entitlement pools while existing saves stay playable and saveable", caseIDs = listOf("C10")),
        StoreKitFamilyRevocationScenario(id = "S09", title = "Negative times, early revocation, single-region bundle/family scope mismatch and blank deliveries are refused", caseIDs = listOf("C11")),
        StoreKitFamilyRevocationScenario(id = "S10", title = "Repeated and conflicting deliveries of one transaction", caseIDs = listOf("C12")),
        StoreKitFamilyRevocationScenario(id = "S11", title = "Leaving the family or a TestFlight build ending keeps own starter and existing saves playable", caseIDs = listOf("C13", "C14")),
        StoreKitFamilyRevocationScenario(id = "S12", title = "Notice window edge, monotonic clock and a refunded bundle preventing free-pick churn", caseIDs = listOf("C15", "C16")),
    )

    val standardCases: List<StoreKitFamilyRevocationStandardCase> = listOf(
        StoreKitFamilyRevocationStandardCase(
            id = "C01",
            title = "Family-shared bundle, then member leaves family (4A existing saves playable, new games locked)",
            script = "now 1000; grant f1 A familyShared all 100 100 -; save taiwan; save kansai; snap; revoke f1 2000 familySharingExited; now 2000; snap; now 300000; snap",
            expected = "C01|snap now=1000 acct=A play=taiwan/familyShared,hongKong/familyShared,kyushuYamaguchi/familyShared,kansai/familyShared existingSave=- notice=- pick=open picks=- asks=- revoked=- rejected=- isolated=0 deleted=0|snap now=2000 acct=A play=- existingSave=taiwan,kansai notice=taiwan,hongKong,kyushuYamaguchi,kansai pick=open picks=- asks=- revoked=f1:familySharingExited rejected=- isolated=0 deleted=0|snap now=300000 acct=A play=- existingSave=taiwan,kansai notice=- pick=open picks=- asks=- revoked=f1:familySharingExited rejected=- isolated=0 deleted=0",
        ),
        StoreKitFamilyRevocationStandardCase(
            id = "C02",
            title = "iPhone first by three seconds: Taiwan holds, iPad's Kansai save stays playable with new games locked",
            script = "now 1000; grant p1 A freeStarterPick taiwan 100 100 iPhone; grant p2 A freeStarterPick kansai 103 103 iPad; save kansai; snap; replay",
            expected = "C02|snap now=1000 acct=A play=taiwan/freeStarterPick existingSave=kansai notice=- pick=held:taiwan picks=p1:winner,p2:concurrentLost asks=- revoked=- rejected=- isolated=0 deleted=0|replay=stable",
        ),
        StoreKitFamilyRevocationStandardCase(
            id = "C03",
            title = "Equal times break by device; a pick past the window is a late duplicate",
            script = "now 1000; grant p1 A freeStarterPick taiwan 100 100 iPhone; grant p2 A freeStarterPick kansai 100 100 iPad; grant p3 A freeStarterPick hongKong 800 800 Mac; save taiwan; snap; pick kyushuYamaguchi iPhone",
            expected = "C03|snap now=1000 acct=A play=kansai/freeStarterPick existingSave=taiwan notice=- pick=held:kansai picks=p2:winner,p1:concurrentLost,p3:lateDuplicate asks=- revoked=- rejected=- isolated=0 deleted=0|pick kyushuYamaguchi=slotLocked",
        ),
        StoreKitFamilyRevocationStandardCase(
            id = "C04",
            title = "Single all-regions bundle releases the free Taiwan pick and single-region pack is not offered",
            script = "now 1000; grant p1 A freeStarterPick taiwan 100 100 iPhone; grant b1 A bundleAllRegions all 200 200 -; snap; pick hongKong iPhone; buy all; buy kansai",
            expected = "C04|snap now=1000 acct=A play=taiwan/bundleAllRegions,hongKong/bundleAllRegions,kyushuYamaguchi/bundleAllRegions,kansai/bundleAllRegions existingSave=- notice=- pick=open picks=p1:released asks=- revoked=- rejected=- isolated=0 deleted=0|pick hongKong=alreadyEntitled|buy all=alreadyEntitled|buy kansai=singleRegionPackNotOffered",
        ),
        StoreKitFamilyRevocationStandardCase(
            id = "C05",
            title = "Bundle refunded returns prior free Kansai pick while Kyushu-Yamaguchi save stays playable and ineligible as free",
            script = "now 300; grant p1 A freeStarterPick kansai 100 100 iPad; grant b1 A bundleAllRegions all 200 200 -; save kansai; save kyushuYamaguchi; snap; revoke b1 400 refunded; now 500; snap; pick kyushuYamaguchi iPhone",
            expected = "C05|snap now=300 acct=A play=taiwan/bundleAllRegions,hongKong/bundleAllRegions,kyushuYamaguchi/bundleAllRegions,kansai/bundleAllRegions existingSave=- notice=- pick=open picks=p1:released asks=- revoked=- rejected=- isolated=0 deleted=0|snap now=500 acct=A play=kansai/freeStarterPick existingSave=kyushuYamaguchi notice=taiwan,hongKong,kyushuYamaguchi pick=held:kansai picks=p1:winner asks=- revoked=b1:refunded rejected=- isolated=0 deleted=0|pick kyushuYamaguchi=refundedRegionNotEligible",
        ),
        StoreKitFamilyRevocationStandardCase(
            id = "C06",
            title = "Own bundle refunded while family-shared bundle still keeps all four launch regions playable",
            script = "now 1000; grant f1 A familyShared all 100 100 -; grant b1 A bundleAllRegions all 200 200 -; save taiwan; save kansai; save hongKong; snap; revoke b1 1000 refunded; snap",
            expected = "C06|snap now=1000 acct=A play=taiwan/bundleAllRegions,hongKong/bundleAllRegions,kyushuYamaguchi/bundleAllRegions,kansai/bundleAllRegions existingSave=- notice=- pick=open picks=- asks=- revoked=- rejected=- isolated=0 deleted=0|snap now=1000 acct=A play=taiwan/familyShared,hongKong/familyShared,kyushuYamaguchi/familyShared,kansai/familyShared existingSave=- notice=- pick=open picks=- asks=- revoked=b1:refunded rejected=- isolated=0 deleted=0",
        ),
        StoreKitFamilyRevocationStandardCase(
            id = "C07",
            title = "Whole bundle revoked: prior Taiwan free starter returns, Hong Kong save stays playable with new games locked",
            script = "now 1000; grant p1 A freeStarterPick taiwan 100 100 iPhone; grant b1 A bundleAllRegions all 200 200 -; save taiwan; save hongKong; snap; revoke b1 500 refunded; snap; replay",
            expected = "C07|snap now=1000 acct=A play=taiwan/bundleAllRegions,hongKong/bundleAllRegions,kyushuYamaguchi/bundleAllRegions,kansai/bundleAllRegions existingSave=- notice=- pick=open picks=p1:released asks=- revoked=- rejected=- isolated=0 deleted=0|snap now=1000 acct=A play=taiwan/freeStarterPick existingSave=hongKong notice=hongKong,kyushuYamaguchi,kansai pick=held:taiwan picks=p1:winner asks=- revoked=b1:refunded rejected=- isolated=0 deleted=0|replay=stable",
        ),
        StoreKitFamilyRevocationStandardCase(
            id = "C08",
            title = "Ask to Buy waits without an error, rejects single-region pack, then the approved bundle arrives",
            script = "acct kid; now 1000; grant p1 kid freeStarterPick taiwan 100 100 iPad; ask all; outcome pending; buy all; buy hongKong; snap; grant b1 kid bundleAllRegions all 5000 5000 -; now 5000; snap; buy all",
            expected = "C08|ask all=awaitingParent error=0|outcome pending=awaitingParentApproval error=0|buy all=awaitingParentBlocked|buy hongKong=singleRegionPackNotOffered|snap now=1000 acct=kid play=taiwan/freeStarterPick existingSave=- notice=- pick=held:taiwan picks=p1:winner asks=all:awaitingParent revoked=- rejected=- isolated=0 deleted=0|snap now=5000 acct=kid play=taiwan/bundleAllRegions,hongKong/bundleAllRegions,kyushuYamaguchi/bundleAllRegions,kansai/bundleAllRegions existingSave=- notice=- pick=open picks=p1:released asks=all:approved revoked=- rejected=- isolated=0 deleted=0|buy all=alreadyEntitled",
        ),
        StoreKitFamilyRevocationStandardCase(
            id = "C09",
            title = "Ask to Buy on all-regions bundle expires at window edge; clock moved back keeps it expired",
            script = "now 1000; ask all; now 87399; snap; now 87400; snap; buy all; now 2000; snap; outcome userCancelled; outcome failed",
            expected = "C09|ask all=awaitingParent error=0|snap now=87399 acct=A play=- existingSave=- notice=- pick=open picks=- asks=all:awaitingParent revoked=- rejected=- isolated=0 deleted=0|snap now=87400 acct=A play=- existingSave=- notice=- pick=open picks=- asks=all:expired revoked=- rejected=- isolated=0 deleted=0|buy all=allowed|snap now=87400 acct=A play=- existingSave=- notice=- pick=open picks=- asks=all:expired revoked=- rejected=- isolated=0 deleted=0|outcome userCancelled=none error=0|outcome failed=retryLater error=1",
        ),
        StoreKitFamilyRevocationStandardCase(
            id = "C10",
            title = "Account B sees none of account A's grants; A's existing saves stay playable with new games locked",
            script = "grant b1 A bundleAllRegions all 100 100 -; grant f1 A familyShared all 100 100 -; save taiwan; save hongKong; acct B; now 1000; snap; pick kyushuYamaguchi iPad; snap; acct A; snap",
            expected = "C10|snap now=1000 acct=B play=- existingSave=taiwan,hongKong notice=- pick=open picks=- asks=- revoked=- rejected=- isolated=2 deleted=0|pick kyushuYamaguchi=allowed|snap now=1000 acct=B play=kyushuYamaguchi/freeStarterPick existingSave=taiwan,hongKong notice=- pick=held:kyushuYamaguchi picks=pick.iPad.1000:winner asks=- revoked=- rejected=- isolated=2 deleted=0|snap now=1000 acct=A play=taiwan/bundleAllRegions,hongKong/bundleAllRegions,kyushuYamaguchi/bundleAllRegions,kansai/bundleAllRegions existingSave=- notice=- pick=open picks=- asks=- revoked=- rejected=- isolated=1 deleted=0",
        ),
        StoreKitFamilyRevocationStandardCase(
            id = "C11",
            title = "Blank, negative, early revocation, single-region bundle/family scope mismatch, early verification and unknown deliveries",
            script = "now 1000; grant <blank> A bundleAllRegions all 100 100 -; grant t2 A bundleAllRegions all -5 10 -; grant t3 A promoOrTestFlight hongKong 100 100 -; revoke t3 50 refunded; grant t4 A bundleAllRegions taiwan 100 100 -; grant t5 A familyShared kansai 100 100 -; grant t6 A bundleAllRegions all 300 200 -; grant t7 <blank> bundleAllRegions all 100 100 -; revoke t9 500 refunded; now -7; snap",
            expected = "C11|now=rejected:negativeTimestamp|snap now=1000 acct=A play=hongKong/promoOrTestFlight existingSave=- notice=- pick=open picks=- asks=- revoked=- rejected=<blank>:emptyTransactionID,revoke.t3:revocationBeforePurchase,revoke.t9:unknownTransaction,t2:negativeTimestamp,t4:scopeMismatch,t5:scopeMismatch,t6:verifiedBeforePurchase,t7:emptyAccountToken isolated=0 deleted=0",
        ),
        StoreKitFamilyRevocationStandardCase(
            id = "C12",
            title = "Redelivery merges, a conflicting duplicate is dropped, the earliest revocation wins",
            script = "grant b1 A bundleAllRegions all 100 150 -; grant b1 A bundleAllRegions all 100 100 -; grant p2 A freeStarterPick kyushuYamaguchi 100 100 iPhone; grant p2 A freeStarterPick hongKong 100 100 iPhone; revoke b1 300 refunded; revoke b1 200 familySharingExited; revoke b1 200 refunded; now 1000; save taiwan; save kyushuYamaguchi; snap; replay",
            expected = "C12|snap now=1000 acct=A play=- existingSave=taiwan,kyushuYamaguchi notice=taiwan,hongKong,kyushuYamaguchi,kansai pick=open picks=- asks=- revoked=b1:refunded rejected=p2:conflictingDuplicate isolated=0 deleted=0|replay=stable",
        ),
        StoreKitFamilyRevocationStandardCase(
            id = "C13",
            title = "Leaving the family keeps the free Taiwan starter and keeps existing Hong Kong and Kansai saves playable",
            script = "now 1000; grant p1 A freeStarterPick taiwan 100 100 iPhone; grant f1 A familyShared all 150 150 -; save taiwan; save hongKong; save kansai; snap; revoke f1 1000 familySharingExited; snap",
            expected = "C13|snap now=1000 acct=A play=taiwan/familyShared,hongKong/familyShared,kyushuYamaguchi/familyShared,kansai/familyShared existingSave=- notice=- pick=held:taiwan picks=p1:winner asks=- revoked=- rejected=- isolated=0 deleted=0|snap now=1000 acct=A play=taiwan/freeStarterPick existingSave=hongKong,kansai notice=hongKong,kyushuYamaguchi,kansai pick=held:taiwan picks=p1:winner asks=- revoked=f1:familySharingExited rejected=- isolated=0 deleted=0",
        ),
        StoreKitFamilyRevocationStandardCase(
            id = "C14",
            title = "A TestFlight grant allows buying all-regions; when it ends the free pick is still open and existing saves stay playable",
            script = "now 1000; grant tf1 A promoOrTestFlight all 100 100 -; save kyushuYamaguchi; snap; buy all; pick taiwan iPhone; revoke tf1 1000 entitlementExpired; snap; pick taiwan iPhone; snap",
            expected = "C14|snap now=1000 acct=A play=taiwan/promoOrTestFlight,hongKong/promoOrTestFlight,kyushuYamaguchi/promoOrTestFlight,kansai/promoOrTestFlight existingSave=- notice=- pick=open picks=- asks=- revoked=- rejected=- isolated=0 deleted=0|buy all=allowed|pick taiwan=alreadyEntitled|snap now=1000 acct=A play=- existingSave=kyushuYamaguchi notice=taiwan,hongKong,kyushuYamaguchi,kansai pick=open picks=- asks=- revoked=tf1:entitlementExpired rejected=- isolated=0 deleted=0|pick taiwan=allowed|snap now=1000 acct=A play=taiwan/freeStarterPick existingSave=kyushuYamaguchi notice=hongKong,kyushuYamaguchi,kansai pick=held:taiwan picks=pick.iPhone.1000:winner asks=- revoked=tf1:entitlementExpired rejected=- isolated=0 deleted=0",
        ),
        StoreKitFamilyRevocationStandardCase(
            id = "C15",
            title = "Revocation notice window edge and monotonic clock rollback while existing save remains playable forever",
            script = "grant b1 A bundleAllRegions all 100 100 -; save kansai; revoke b1 1000 refunded; now 260199; snap; now 260200; snap; now 5000; snap; now -3",
            expected = "C15|snap now=260199 acct=A play=- existingSave=kansai notice=taiwan,hongKong,kyushuYamaguchi,kansai pick=open picks=- asks=- revoked=b1:refunded rejected=- isolated=0 deleted=0|snap now=260200 acct=A play=- existingSave=kansai notice=- pick=open picks=- asks=- revoked=b1:refunded rejected=- isolated=0 deleted=0|snap now=260200 acct=A play=- existingSave=kansai notice=- pick=open picks=- asks=- revoked=b1:refunded rejected=- isolated=0 deleted=0|now=rejected:negativeTimestamp",
        ),
        StoreKitFamilyRevocationStandardCase(
            id = "C16",
            title = "A refunded bundle cannot be turned into a free pick; existing saves stay playable and re-buying all is allowed",
            script = "grant b1 A bundleAllRegions all 100 100 -; revoke b1 200 refunded; grant p9 A freeStarterPick kansai 250 250 iPad; now 300; save kansai; pick kansai iPhone; pick kyushuYamaguchi iPhone; snap; buy all; replay",
            expected = "C16|pick kansai=refundedRegionNotEligible|pick kyushuYamaguchi=refundedRegionNotEligible|snap now=300 acct=A play=- existingSave=kansai notice=taiwan,hongKong,kyushuYamaguchi,kansai pick=open picks=p9:released asks=- revoked=b1:refunded rejected=- isolated=0 deleted=0|buy all=allowed|replay=stable",
        ),
    )

    /** FNV-1a 64 of the sixteen expected lines joined with a line feed. */
    const val STANDARD_CASES_DIGEST_FNV1A64: ULong = 0x7f5a6d50c8e8b9b0uL
}
