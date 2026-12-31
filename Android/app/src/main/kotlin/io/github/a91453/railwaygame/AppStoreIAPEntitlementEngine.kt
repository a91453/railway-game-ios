package io.github.a91453.railwaygame

// Decision 2120: a 1:1 Android port of
// `Sources/GamePresentation/AppStoreIAPEntitlementEngine.swift` (iOS decision
// 1522, aligned by decisions 1649 and 1656, family shares by decision 1856):
// the deterministic engine behind [AppStoreIAPEntitlementRegistry]. It
// resolves the five-layer local/keystore free-starter fallback (without a
// zero-price store product), merges store transactions (idempotent,
// order-free, signatures filtered, refunds applied), derives what the player
// owns under the single-bundle 1A lineup, guards purchases against charging
// twice and blocks reclaiming refunded regions as free starters, keeps
// refunded regions' existing saves playable and saveable while locking only
// non-free new games (4A, zero save deletion), decides offline play and the
// Restore Purchases result, and runs the sixteen standard cases.
//
// [AppStoreIAPEntitlementCodec] stands in for Swift's `Codable`: the same JSON
// keys, the same optional-key rules and the same ledger bytes, read with
// [MiniJson].
//
// No store, no clock, no randomness: the caller passes every transaction,
// fallback input and timestamp. Integer arithmetic only.

/** One transaction after every delivery of it was merged (iOS `IAPMergedRecord`). */
data class AppStoreIAPMergedRecord(
    val key: AppStoreIAPTransactionKey,
    val product: AppStoreIAPProduct,
    val state: AppStoreIAPTransactionState,
)

/** iOS `IAPMergeResult`. */
data class AppStoreIAPMergeResult(
    /** Sorted by key. */
    val records: List<AppStoreIAPMergedRecord>,
    /** Keys whose every delivery failed verification or was malformed. */
    val rejectedKeyCount: Int,
    /** Keys whose verified deliveries named different products: none is trusted. */
    val conflictingKeyCount: Int,
)

/** Where a region's ownership comes from; ownership is the union (iOS `IAPRegionOwnership`). */
data class AppStoreIAPRegionOwnership(val region: AppStoreIAPRegion, val viaStarter: Boolean, val viaBundle: Boolean) {
    val isOwned: Boolean get() = viaStarter || viaBundle
}

/** iOS `IAPRegionSave`. */
data class AppStoreIAPRegionSave(
    val region: AppStoreIAPRegion,
    val status: AppStoreIAPSaveStatus,
    /** Always [AppStoreIAPSaveFileAction.KEEP_UNTOUCHED]. */
    val fileAction: AppStoreIAPSaveFileAction,
)

/** Everything the game reads about purchases, derived from a ledger (iOS `IAPEntitlementSnapshot`). */
data class AppStoreIAPEntitlementSnapshot(
    /** In [AppStoreIAPRegion] order. */
    val ownedRegions: List<AppStoreIAPRegion>,
    val ownership: List<AppStoreIAPRegionOwnership>,
    /** The free starter region in force (five-layer fallback, then the earliest verified local starter record). */
    val starterRegion: AppStoreIAPRegion?,
    /** Which fallback layer supplied [starterRegion] (or [AppStoreIAPStarterRegionSource.UNSELECTED_FIRST_LAUNCH]). */
    val starterSource: AppStoreIAPStarterRegionSource,
    /** Once resolved from any layer or verified starter record, no second free pick. */
    val starterRegionLocked: Boolean,
    val bundleActive: Boolean,
    /** Waiting for a parent, and not otherwise owned: show the hint, keep locked. */
    val pendingProducts: List<AppStoreIAPProduct>,
    /** Bought by this account, then refunded. A family share that ended is not one (iOS decision 1856). */
    val revokedProducts: List<AppStoreIAPProduct>,
    /** Every region, in order. */
    val saves: List<AppStoreIAPRegionSave>,
    val rejectedKeyCount: Int,
    val conflictingKeyCount: Int,
    /** Verified, non-revoked paid store purchases (what a restore brings back). */
    val verifiedActiveCount: Int,
) {
    /** Regions covered by any revoked or refunded product, in [AppStoreIAPRegion] order. */
    val revokedRegions: List<AppStoreIAPRegion>
        get() {
            val covered = HashSet<AppStoreIAPRegion>()
            for (product in revokedProducts) {
                val region = product.region
                if (region != null) covered.add(region) else covered.addAll(AppStoreIAPRegion.entries)
            }
            return AppStoreIAPRegion.entries.filter { it in covered }
        }
}

/** iOS `IAPPurchaseDecision`. */
data class AppStoreIAPPurchaseDecision(
    val product: AppStoreIAPProduct,
    val verdict: AppStoreIAPPurchaseVerdict,
    /** What starting this purchase may charge; 0 whenever it is blocked or free. */
    val chargeMinorUnits: Long,
)

/** iOS `IAPStarterClaimResult`. */
data class AppStoreIAPStarterClaimResult(val verdict: AppStoreIAPPurchaseVerdict, val ledger: AppStoreIAPLedger)

/** iOS `IAPRestoreResult`. */
data class AppStoreIAPRestoreResult(val outcome: AppStoreIAPRestoreOutcome, val ledger: AppStoreIAPLedger)

/** iOS `IAPAccessResult`. */
data class AppStoreIAPAccessResult(
    val network: AppStoreIAPNetwork,
    val access: AppStoreIAPOfflineAccess,
    /** Whole days since the last confirmation (0 if the clock went backwards). */
    val elapsedDays: Long,
    /** Every owned region stays playable, online or offline. */
    val playableRegions: List<AppStoreIAPRegion>,
    val ledger: AppStoreIAPLedger,
)

/** iOS `IAPScriptError`: what a standard-case script got wrong. */
sealed class AppStoreIAPScriptError(message: String) : IllegalArgumentException(message) {
    data class UnknownCommand(val command: String) : AppStoreIAPScriptError("unknown command: $command")

    data class BadArguments(val command: String) : AppStoreIAPScriptError("bad arguments: $command")
}

/** The deterministic engine (iOS `AppStoreIAPEntitlementEngine`). */
object AppStoreIAPEntitlementEngine {
    // region Five-layer starter fallback

    /**
     * Resolves the free starter region strictly by the five-layer order:
     * launcher preferences, keystore copy, first air route opened, earliest
     * real-world save, none yet.
     */
    fun resolveStarter(input: AppStoreIAPStarterFallbackInput): AppStoreIAPStarterResolution {
        input.launcherPreferencesFreeMap?.let {
            return AppStoreIAPStarterResolution(it, AppStoreIAPStarterRegionSource.LAUNCHER_PREFERENCES_FREE_MAP)
        }
        input.keychainFreeMap?.let {
            return AppStoreIAPStarterResolution(it, AppStoreIAPStarterRegionSource.KEYCHAIN_FREE_MAP)
        }
        input.airRoutesOpenedFirst?.let {
            return AppStoreIAPStarterResolution(it, AppStoreIAPStarterRegionSource.AIR_ROUTES_OPENED_FIRST)
        }
        input.earliestRealWorldSave?.let {
            return AppStoreIAPStarterResolution(it, AppStoreIAPStarterRegionSource.EARLIEST_REAL_WORLD_SAVE)
        }
        return AppStoreIAPStarterResolution(null, AppStoreIAPStarterRegionSource.UNSELECTED_FIRST_LAUNCH)
    }

    // endregion
    // region Merge

    /**
     * Merge precedence: the higher rank wins for one key, whatever the order of
     * delivery, so a merge is a maximum and replays change nothing. An
     * unverified delivery has the lowest rank and is dropped before the maximum
     * is taken: a forged revocation cannot revoke either.
     */
    fun stateRank(state: AppStoreIAPTransactionState): Int = when (state) {
        AppStoreIAPTransactionState.UNVERIFIED_SIGNATURE_REJECTED -> 0
        AppStoreIAPTransactionState.PENDING_ASK_TO_BUY -> 1
        AppStoreIAPTransactionState.VERIFIED_ACTIVE -> 2
        AppStoreIAPTransactionState.REVOKED_REFUNDED -> 3
    }

    fun merge(events: List<AppStoreIAPTransactionEvent>): AppStoreIAPMergeResult {
        val groups = HashMap<AppStoreIAPTransactionKey, MutableList<AppStoreIAPTransactionEvent>>()
        for (event in events) groups.getOrPut(event.key) { ArrayList() }.add(event)
        val records = ArrayList<AppStoreIAPMergedRecord>()
        var rejected = 0
        var conflicts = 0
        for (key in groups.keys.sorted()) {
            val trusted = groups.getValue(key).filter {
                it.state != AppStoreIAPTransactionState.UNVERIFIED_SIGNATURE_REJECTED &&
                    it.key.isWellFormed && it.product.isWellFormed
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
            records.add(AppStoreIAPMergedRecord(key, first.product, state))
        }
        return AppStoreIAPMergeResult(records, rejected, conflicts)
    }

    // endregion
    // region Entitlements

    fun snapshot(ledger: AppStoreIAPLedger): AppStoreIAPEntitlementSnapshot {
        val merged = merge(ledger.events)
        val records = merged.records

        // iOS decision 1856: a family share that ended was never this
        // account's purchase, so it is no refund and costs no free pick.
        fun isEndedFamilyShare(record: AppStoreIAPMergedRecord): Boolean =
            record.state == AppStoreIAPTransactionState.REVOKED_REFUNDED && record.product.isStoreKitProduct &&
                record.key.originalTransactionID in ledger.familySharedOriginalIDs

        val fallback = resolveStarter(ledger.starterFallback)
        val paidStoreKit = records.filter {
            it.product.isStoreKitProduct &&
                (it.state == AppStoreIAPTransactionState.VERIFIED_ACTIVE || it.state == AppStoreIAPTransactionState.REVOKED_REFUNDED) &&
                !isEndedFamilyShare(it)
        }
        val starters = records.filter { it.product.kind == AppStoreIAPProductKind.STARTER_FREE_REGION }
        val effectiveStarterEvent = starters
            .filter { starter ->
                starter.state == AppStoreIAPTransactionState.VERIFIED_ACTIVE &&
                    paidStoreKit.none { paid -> paid.key.purchaseTimestampSec <= starter.key.purchaseTimestampSec }
            }
            .minWithOrNull(compareBy({ it.key.purchaseTimestampSec }, { it.key.originalTransactionID }))
        val fallbackRegion = fallback.region
        val legacyRegion = effectiveStarterEvent?.product?.region
        val starterRegion: AppStoreIAPRegion?
        val starterSource: AppStoreIAPStarterRegionSource
        if (fallbackRegion != null) {
            starterRegion = fallbackRegion
            starterSource = fallback.source
        } else if (legacyRegion != null) {
            starterRegion = legacyRegion
            starterSource = AppStoreIAPStarterRegionSource.KEYCHAIN_FREE_MAP
        } else {
            starterRegion = null
            starterSource = AppStoreIAPStarterRegionSource.UNSELECTED_FIRST_LAUNCH
        }
        val starterLocked = fallback.isLocked ||
            effectiveStarterEvent != null ||
            starters.any { it.state == AppStoreIAPTransactionState.REVOKED_REFUNDED }

        val active = records.filter { it.state == AppStoreIAPTransactionState.VERIFIED_ACTIVE }
        val activeStoreKit = active.filter { it.product.isStoreKitProduct }
        val bundleActive = activeStoreKit.any { it.product.kind == AppStoreIAPProductKind.ALL_REGIONS_BUNDLE }

        val ownership = AppStoreIAPRegion.entries.map { region ->
            AppStoreIAPRegionOwnership(region = region, viaStarter = starterRegion == region, viaBundle = bundleActive)
        }
        val owned = ownership.filter { it.isOwned }.map { it.region }
        val ownedSet = owned.toSet()

        val withdrawnRecords = records.filter { it.state == AppStoreIAPTransactionState.REVOKED_REFUNDED }
        val revokedRecords = withdrawnRecords.filter { !isEndedFamilyShare(it) }
        // Refunded or no longer shared, what was played goes on (4A).
        val withdrawnRegions = HashSet<AppStoreIAPRegion>()
        for (record in withdrawnRecords) {
            val region = record.product.region
            if (region != null) withdrawnRegions.add(region) else withdrawnRegions.addAll(AppStoreIAPRegion.entries)
        }
        val saves = AppStoreIAPRegion.entries.map { region ->
            val status = when (region) {
                in ownedSet -> AppStoreIAPSaveStatus.PLAYABLE
                in withdrawnRegions -> AppStoreIAPSaveStatus.EXISTING_SAVE_PLAYABLE_NEW_GAME_LOCKED
                else -> AppStoreIAPSaveStatus.NOT_OWNED
            }
            AppStoreIAPRegionSave(region, status, AppStoreIAPSaveFileAction.KEEP_UNTOUCHED)
        }

        val pending = records
            .filter { it.state == AppStoreIAPTransactionState.PENDING_ASK_TO_BUY }
            .map { it.product }
            .filter { !isOwned(it, ownedSet) }
        return AppStoreIAPEntitlementSnapshot(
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
            verifiedActiveCount = activeStoreKit.size,
        )
    }

    /** A starter is owned when its region is; the bundle when all launch regions are. */
    internal fun isOwned(product: AppStoreIAPProduct, owned: Set<AppStoreIAPRegion>): Boolean {
        val region = product.region
        return if (region != null) region in owned else owned.size == AppStoreIAPRegion.entries.size
    }

    internal fun sortedUnique(products: List<AppStoreIAPProduct>): List<AppStoreIAPProduct> =
        products.toSet().sortedBy { it.sortIndex }

    // endregion
    // region Purchase guard

    /** Decided before the store is asked to charge anything. */
    fun evaluatePurchase(product: AppStoreIAPProduct, ledger: AppStoreIAPLedger): AppStoreIAPPurchaseDecision {
        val snap = snapshot(ledger)
        val owned = snap.ownedRegions.toSet()
        fun blocked(verdict: AppStoreIAPPurchaseVerdict) = AppStoreIAPPurchaseDecision(product, verdict, 0)
        if (!product.isWellFormed || !product.isStoreKitProduct) return blocked(AppStoreIAPPurchaseVerdict.NOT_PURCHASABLE)
        if (isOwned(product, owned)) return blocked(AppStoreIAPPurchaseVerdict.ALREADY_OWNED_BLOCKED)
        if (product in snap.pendingProducts) return blocked(AppStoreIAPPurchaseVerdict.AWAITING_APPROVAL_BLOCKED)
        return AppStoreIAPPurchaseDecision(
            product = product,
            verdict = AppStoreIAPPurchaseVerdict.ALLOWED_PURCHASE,
            chargeMinorUnits = AppStoreIAPEntitlementRegistry.ALL_REGIONS_BUNDLE_PRICE_MINOR_UNITS,
        )
    }

    /**
     * The free first region (IAP-0 / 107 / decision 1649 §5 / decision 1656).
     * Already owned: blocked (the pick is not spent). Covered by a refunded
     * grant, the all-regions bundle included:
     * [AppStoreIAPPurchaseVerdict.REFUNDED_REGION_NOT_ELIGIBLE]; a family share
     * that ended blocks nothing (iOS decision 1856). Already chosen through any
     * layer: blocked. Otherwise written to layers 1 and 2, never as a store
     * transaction.
     */
    fun claimStarter(region: AppStoreIAPRegion, ledger: AppStoreIAPLedger): AppStoreIAPStarterClaimResult {
        val snap = snapshot(ledger)
        if (region in snap.ownedRegions) {
            return AppStoreIAPStarterClaimResult(AppStoreIAPPurchaseVerdict.ALREADY_OWNED_BLOCKED, ledger)
        }
        if (region in snap.revokedRegions) {
            return AppStoreIAPStarterClaimResult(AppStoreIAPPurchaseVerdict.REFUNDED_REGION_NOT_ELIGIBLE, ledger)
        }
        if (snap.starterRegionLocked) {
            return AppStoreIAPStarterClaimResult(AppStoreIAPPurchaseVerdict.STARTER_ALREADY_LOCKED_BLOCKED, ledger)
        }
        val updated = ledger.copy(
            starterFallback = ledger.starterFallback.copy(launcherPreferencesFreeMap = region, keychainFreeMap = region),
        )
        return AppStoreIAPStarterClaimResult(AppStoreIAPPurchaseVerdict.ALLOWED_FREE_CLAIM, updated)
    }

    // endregion
    // region Restore and offline

    /**
     * Offline: nothing is cleared. Online: the store's transactions join the
     * cache, and N counts verified, non-revoked paid store purchases (the
     * bundle); free starter picks are never store transactions.
     */
    fun restorePurchases(
        ledger: AppStoreIAPLedger,
        network: AppStoreIAPNetwork,
        fetched: List<AppStoreIAPTransactionEvent>,
        nowSec: Long,
    ): AppStoreIAPRestoreResult {
        if (network != AppStoreIAPNetwork.ONLINE) {
            return AppStoreIAPRestoreResult(AppStoreIAPRestoreOutcome.NetworkUnavailableKeptLocalCache, ledger)
        }
        val restored = merge(fetched).records.count {
            it.state == AppStoreIAPTransactionState.VERIFIED_ACTIVE && it.product.isStoreKitProduct
        }
        val updated = ledger.copy(
            events = ledger.events + fetched,
            lastVerifiedAtUnixSec = maxOf(ledger.lastVerifiedAtUnixSec, nowSec),
        )
        val outcome = if (restored > 0) AppStoreIAPRestoreOutcome.RestoredCount(restored) else AppStoreIAPRestoreOutcome.NoPurchasesFound
        return AppStoreIAPRestoreResult(outcome, updated)
    }

    /** Owned regions stay playable in every branch; only the label changes. */
    fun evaluateAccess(ledger: AppStoreIAPLedger, network: AppStoreIAPNetwork, nowSec: Long): AppStoreIAPAccessResult {
        val last = ledger.lastVerifiedAtUnixSec
        val difference = nowSec - last
        // Swift's `subtractingReportingOverflow`: the signs of the operands
        // differ and the result's sign differs from the minuend's.
        val overflow = ((nowSec xor last) and (nowSec xor difference)) < 0
        val elapsed = if (overflow) {
            if (nowSec < last) 0L else Long.MAX_VALUE
        } else {
            maxOf(0L, difference)
        }
        val days = elapsed / AppStoreIAPEntitlementRegistry.SECONDS_PER_DAY
        val regions = snapshot(ledger).ownedRegions
        return when (network) {
            AppStoreIAPNetwork.ONLINE -> AppStoreIAPAccessResult(
                network = network,
                access = AppStoreIAPOfflineAccess.VERIFIED_ONLINE,
                elapsedDays = days,
                playableRegions = regions,
                ledger = ledger.copy(lastVerifiedAtUnixSec = maxOf(last, nowSec)),
            )
            AppStoreIAPNetwork.OFFLINE -> AppStoreIAPAccessResult(
                network = network,
                access = if (elapsed <= AppStoreIAPEntitlementRegistry.OFFLINE_GRACE_SECONDS) {
                    AppStoreIAPOfflineAccess.CACHED_PLAYABLE
                } else {
                    AppStoreIAPOfflineAccess.CACHED_PLAYABLE_REVERIFY_WHEN_ONLINE
                },
                elapsedDays = days,
                playableRegions = regions,
                ledger = ledger,
            )
        }
    }

    // endregion
    // region Standard cases

    internal fun list(items: List<String>): String = if (items.isEmpty()) "-" else items.joinToString(",")

    /** The one-line form the standard cases pin. */
    fun format(snap: AppStoreIAPEntitlementSnapshot): String {
        val saves = snap.saves
            .filter { it.status != AppStoreIAPSaveStatus.NOT_OWNED }
            .map { "${it.region.rawValue}:${it.status.rawValue}" }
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

    fun format(decision: AppStoreIAPPurchaseDecision): String =
        "buy ${decision.product.key}=${decision.verdict.rawValue} charge=${decision.chargeMinorUnits}"

    fun format(result: AppStoreIAPAccessResult): String =
        "${result.network.rawValue}=${result.access.rawValue} days=${result.elapsedDays} " +
            "regions=${list(result.playableRegions.map { it.rawValue })}"

    /**
     * Runs a standard-case script (commands split by ";"):
     * `ev ID SEC PRODUCT STATE`, `fetch ID SEC PRODUCT STATE`, `verified SEC`,
     * `fallback prefs|keychain|airroute|save REGION`, `claim REGION`,
     * `buy PRODUCT`, `restore online|offline SEC`, `access online|offline SEC`,
     * `replay`, `snap`. Throws [AppStoreIAPScriptError].
     */
    fun run(caseID: String, script: String): String {
        var ledger = AppStoreIAPLedger()
        var fetched = ArrayList<AppStoreIAPTransactionEvent>()
        val output = arrayListOf(caseID)
        // Swift's `split(separator:)` drops the empty pieces.
        for (command in script.split(";").filter { it.isNotEmpty() }) {
            val words = command.split(" ").filter { it.isNotEmpty() }
            val verb = words.firstOrNull() ?: continue
            val args = words.drop(1)
            fun bad(): Nothing = throw AppStoreIAPScriptError.BadArguments(command)
            when (verb) {
                "ev", "fetch" -> {
                    if (args.size != 4) bad()
                    val id = args[0].toLongOrNull() ?: bad()
                    val sec = args[1].toLongOrNull() ?: bad()
                    val product = AppStoreIAPProduct.fromKey(args[2]) ?: bad()
                    val state = AppStoreIAPTransactionState.fromRaw(args[3]) ?: bad()
                    val event = AppStoreIAPTransactionEvent(id, sec, product, state)
                    if (verb == "ev") ledger = ledger.copy(events = ledger.events + event) else fetched.add(event)
                }
                "verified" -> {
                    if (args.size != 1) bad()
                    val sec = args[0].toLongOrNull() ?: bad()
                    ledger = ledger.copy(lastVerifiedAtUnixSec = sec)
                }
                "fallback" -> {
                    if (args.size != 2) bad()
                    val region = AppStoreIAPRegion.fromRaw(args[1]) ?: bad()
                    val f = ledger.starterFallback
                    val updated = when (args[0]) {
                        "prefs" -> f.copy(launcherPreferencesFreeMap = region)
                        "keychain" -> f.copy(keychainFreeMap = region)
                        "airroute" -> f.copy(airRoutesOpenedFirst = region)
                        "save" -> f.copy(earliestRealWorldSave = region)
                        else -> bad()
                    }
                    ledger = ledger.copy(starterFallback = updated)
                }
                "claim" -> {
                    if (args.size != 1) bad()
                    val region = AppStoreIAPRegion.fromRaw(args[0]) ?: bad()
                    val result = claimStarter(region, ledger)
                    ledger = result.ledger
                    output.add("claim ${region.rawValue}=${result.verdict.rawValue}")
                }
                "buy" -> {
                    if (args.size != 1) bad()
                    val product = AppStoreIAPProduct.fromKey(args[0]) ?: bad()
                    output.add(format(evaluatePurchase(product, ledger)))
                }
                "restore" -> {
                    if (args.size != 2) bad()
                    val network = AppStoreIAPNetwork.fromRaw(args[0]) ?: bad()
                    val sec = args[1].toLongOrNull() ?: bad()
                    val result = restorePurchases(ledger, network, fetched, sec)
                    ledger = result.ledger
                    fetched = ArrayList()
                    output.add("restore=${result.outcome.label}")
                }
                "access" -> {
                    if (args.size != 2) bad()
                    val network = AppStoreIAPNetwork.fromRaw(args[0]) ?: bad()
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
                else -> throw AppStoreIAPScriptError.UnknownCommand(verb)
            }
        }
        return output.joinToString("|")
    }

    /** Every standard case's output, in registry order. */
    fun standardCaseLines(): List<String> =
        AppStoreIAPEntitlementRegistry.standardCases.map { run(it.id, it.script) }

    /** FNV-1a 64 over UTF-8 bytes. */
    fun fnv1a64(text: String): ULong {
        var hash = 0xcbf2_9ce4_8422_2325uL
        for (byte in text.toByteArray(Charsets.UTF_8)) {
            hash = hash xor byte.toUByte().toULong()
            hash *= 0x0000_0100_0000_01b3uL
        }
        return hash
    }

    /** The ids of standard cases whose output differs from `expected` (empty: all match). */
    fun selfCheck(): List<String> = AppStoreIAPEntitlementRegistry.standardCases.mapNotNull { item ->
        val line = try {
            run(item.id, item.script)
        } catch (_: AppStoreIAPScriptError) {
            null
        }
        if (line == item.expected) null else item.id
    }

    // endregion
}

/**
 * The JSON form of the contract's values, as Swift's synthesized `Codable`
 * writes and reads it: the same keys, an optional left out when it is `null`,
 * the ledger's `familySharedOriginalIDs` written only when there is one and
 * sorted (iOS decision 1856), and an associated-value enum case as
 * `{"restoredCount":{"_0":1}}`. Encoding sorts the keys (Swift's
 * `.sortedKeys`). A decode returns `null` for anything Swift would refuse.
 */
object AppStoreIAPEntitlementCodec {
    fun encode(ledger: AppStoreIAPLedger): String = write(ledgerValue(ledger))

    fun decodeLedger(text: String): AppStoreIAPLedger? = read(text) { ledger(it) }

    fun encode(snapshot: AppStoreIAPEntitlementSnapshot): String = write(snapshotValue(snapshot))

    fun decodeSnapshot(text: String): AppStoreIAPEntitlementSnapshot? = read(text) { snapshot(it) }

    fun encode(outcome: AppStoreIAPRestoreOutcome): String = write(outcomeValue(outcome))

    fun decodeRestoreOutcome(text: String): AppStoreIAPRestoreOutcome? = read(text) { outcome(it) }

    fun encode(cases: List<AppStoreIAPStandardCase>): String = write(JsonValue.Array(cases.map(::caseValue)))

    fun decodeStandardCases(text: String): List<AppStoreIAPStandardCase>? =
        read(text) { value -> array(value).map(::standardCase) }

    // region Values to JSON

    private fun obj(vararg pairs: Pair<String, JsonValue?>): JsonValue.Object =
        JsonValue.Object(pairs.mapNotNull { (key, value) -> value?.let { key to it } }.toMap())

    private fun text(value: String?): JsonValue? = value?.let { JsonValue.Text(it) }

    private fun number(value: Long): JsonValue = JsonValue.Number(value)

    private fun productValue(product: AppStoreIAPProduct) =
        obj("kind" to text(product.kind.rawValue), "region" to text(product.region?.rawValue))

    private fun eventValue(event: AppStoreIAPTransactionEvent) = obj(
        "key" to obj(
            "originalTransactionID" to number(event.key.originalTransactionID),
            "purchaseTimestampSec" to number(event.key.purchaseTimestampSec),
        ),
        "product" to productValue(event.product),
        "state" to text(event.state.rawValue),
    )

    private fun ledgerValue(ledger: AppStoreIAPLedger): JsonValue {
        val fallback = ledger.starterFallback
        return obj(
            "events" to JsonValue.Array(ledger.events.map(::eventValue)),
            "starterFallback" to obj(
                "launcherPreferencesFreeMap" to text(fallback.launcherPreferencesFreeMap?.rawValue),
                "keychainFreeMap" to text(fallback.keychainFreeMap?.rawValue),
                "airRoutesOpenedFirst" to text(fallback.airRoutesOpenedFirst?.rawValue),
                "earliestRealWorldSave" to text(fallback.earliestRealWorldSave?.rawValue),
            ),
            "lastVerifiedAtUnixSec" to number(ledger.lastVerifiedAtUnixSec),
            "familySharedOriginalIDs" to ledger.familySharedOriginalIDs.takeIf { it.isNotEmpty() }
                ?.let { ids -> JsonValue.Array(ids.sorted().map(::number)) },
        )
    }

    private fun snapshotValue(snap: AppStoreIAPEntitlementSnapshot) = obj(
        "ownedRegions" to JsonValue.Array(snap.ownedRegions.map { JsonValue.Text(it.rawValue) }),
        "ownership" to JsonValue.Array(
            snap.ownership.map {
                obj(
                    "region" to text(it.region.rawValue),
                    "viaStarter" to JsonValue.Bool(it.viaStarter),
                    "viaBundle" to JsonValue.Bool(it.viaBundle),
                )
            },
        ),
        "starterRegion" to text(snap.starterRegion?.rawValue),
        "starterSource" to text(snap.starterSource.rawValue),
        "starterRegionLocked" to JsonValue.Bool(snap.starterRegionLocked),
        "bundleActive" to JsonValue.Bool(snap.bundleActive),
        "pendingProducts" to JsonValue.Array(snap.pendingProducts.map(::productValue)),
        "revokedProducts" to JsonValue.Array(snap.revokedProducts.map(::productValue)),
        "saves" to JsonValue.Array(
            snap.saves.map {
                obj(
                    "region" to text(it.region.rawValue),
                    "status" to text(it.status.rawValue),
                    "fileAction" to text(it.fileAction.rawValue),
                )
            },
        ),
        "rejectedKeyCount" to number(snap.rejectedKeyCount.toLong()),
        "conflictingKeyCount" to number(snap.conflictingKeyCount.toLong()),
        "verifiedActiveCount" to number(snap.verifiedActiveCount.toLong()),
    )

    private fun outcomeValue(outcome: AppStoreIAPRestoreOutcome): JsonValue = when (outcome) {
        is AppStoreIAPRestoreOutcome.RestoredCount -> obj("restoredCount" to obj("_0" to number(outcome.count.toLong())))
        AppStoreIAPRestoreOutcome.NoPurchasesFound -> obj("noPurchasesFound" to obj())
        AppStoreIAPRestoreOutcome.NetworkUnavailableKeptLocalCache -> obj("networkUnavailableKeptLocalCache" to obj())
    }

    private fun caseValue(item: AppStoreIAPStandardCase) = obj(
        "id" to text(item.id),
        "title" to text(item.title),
        "script" to text(item.script),
        "expected" to text(item.expected),
    )

    /** Compact JSON with sorted keys; "/" escaped as Swift's encoder does. */
    internal fun write(value: JsonValue): String = StringBuilder().also { write(value, it) }.toString()

    private fun write(value: JsonValue, out: StringBuilder) {
        when (value) {
            JsonValue.Null -> out.append("null")
            is JsonValue.Bool -> out.append(if (value.value) "true" else "false")
            is JsonValue.Number -> out.append(value.value)
            is JsonValue.Text -> writeString(value.value, out)
            is JsonValue.Array -> {
                out.append('[')
                value.items.forEachIndexed { index, item ->
                    if (index > 0) out.append(',')
                    write(item, out)
                }
                out.append(']')
            }
            is JsonValue.Object -> {
                out.append('{')
                value.members.keys.sorted().forEachIndexed { index, key ->
                    if (index > 0) out.append(',')
                    writeString(key, out)
                    out.append(':')
                    write(value.members.getValue(key), out)
                }
                out.append('}')
            }
        }
    }

    private const val HEX = "0123456789abcdef"

    private fun writeString(text: String, out: StringBuilder) {
        out.append('"')
        for (char in text) {
            when (char) {
                '"' -> out.append("\\\"")
                '\\' -> out.append("\\\\")
                '/' -> out.append("\\/")
                '\n' -> out.append("\\n")
                '\r' -> out.append("\\r")
                '\t' -> out.append("\\t")
                '\b' -> out.append("\\b")
                '\u000C' -> out.append("\\f")
                else -> if (char < ' ') {
                    out.append("\\u00").append(HEX[char.code shr 4]).append(HEX[char.code and 0xF])
                } else {
                    out.append(char)
                }
            }
        }
        out.append('"')
    }

    // endregion
    // region JSON to values

    private class Refused : Exception() {
        override fun fillInStackTrace(): Throwable = this
    }

    private fun refuse(): Nothing = throw Refused()

    private fun <T> read(text: String, decode: (JsonValue) -> T): T? {
        val value = MiniJson.parse(text) ?: return null
        return try {
            decode(value)
        } catch (_: Refused) {
            null
        }
    }

    private fun objectOf(value: JsonValue?): JsonValue.Object = value as? JsonValue.Object ?: refuse()

    private fun array(value: JsonValue?): List<JsonValue> = (value as? JsonValue.Array)?.items ?: refuse()

    private fun string(value: JsonValue?): String = (value as? JsonValue.Text)?.value ?: refuse()

    private fun long(value: JsonValue?): Long = (value as? JsonValue.Number)?.value ?: refuse()

    private fun int(value: JsonValue?): Int = long(value).takeIf { it in Int.MIN_VALUE..Int.MAX_VALUE }?.toInt() ?: refuse()

    private fun bool(value: JsonValue?): Boolean = (value as? JsonValue.Bool)?.value ?: refuse()

    /** Swift's `decodeIfPresent`: absent or `null` is `null`; anything else must decode. */
    private fun <T> optional(value: JsonValue?, decode: (JsonValue) -> T): T? =
        if (value == null || value == JsonValue.Null) null else decode(value)

    private fun region(value: JsonValue): AppStoreIAPRegion = AppStoreIAPRegion.fromRaw(string(value)) ?: refuse()

    private fun product(value: JsonValue): AppStoreIAPProduct {
        val o = objectOf(value)
        val kind = AppStoreIAPProductKind.fromRaw(string(o.members["kind"])) ?: refuse()
        return AppStoreIAPProduct(kind, optional(o.members["region"], ::region))
    }

    private fun event(value: JsonValue): AppStoreIAPTransactionEvent {
        val o = objectOf(value)
        val key = objectOf(o.members["key"])
        return AppStoreIAPTransactionEvent(
            key = AppStoreIAPTransactionKey(long(key.members["originalTransactionID"]), long(key.members["purchaseTimestampSec"])),
            product = product(o.members["product"] ?: refuse()),
            state = AppStoreIAPTransactionState.fromRaw(string(o.members["state"])) ?: refuse(),
        )
    }

    private fun ledger(value: JsonValue): AppStoreIAPLedger {
        val o = objectOf(value)
        val f = objectOf(o.members["starterFallback"])
        return AppStoreIAPLedger(
            events = array(o.members["events"]).map(::event),
            starterFallback = AppStoreIAPStarterFallbackInput(
                launcherPreferencesFreeMap = optional(f.members["launcherPreferencesFreeMap"], ::region),
                keychainFreeMap = optional(f.members["keychainFreeMap"], ::region),
                airRoutesOpenedFirst = optional(f.members["airRoutesOpenedFirst"], ::region),
                earliestRealWorldSave = optional(f.members["earliestRealWorldSave"], ::region),
            ),
            lastVerifiedAtUnixSec = long(o.members["lastVerifiedAtUnixSec"]),
            familySharedOriginalIDs = optional(o.members["familySharedOriginalIDs"]) { ids -> array(ids).map(::long).toSet() }
                ?: emptySet(),
        )
    }

    private fun snapshot(value: JsonValue): AppStoreIAPEntitlementSnapshot {
        val o = objectOf(value)
        return AppStoreIAPEntitlementSnapshot(
            ownedRegions = array(o.members["ownedRegions"]).map(::region),
            ownership = array(o.members["ownership"]).map { item ->
                val r = objectOf(item)
                AppStoreIAPRegionOwnership(region(r.members["region"] ?: refuse()), bool(r.members["viaStarter"]), bool(r.members["viaBundle"]))
            },
            starterRegion = optional(o.members["starterRegion"], ::region),
            starterSource = AppStoreIAPStarterRegionSource.fromRaw(string(o.members["starterSource"])) ?: refuse(),
            starterRegionLocked = bool(o.members["starterRegionLocked"]),
            bundleActive = bool(o.members["bundleActive"]),
            pendingProducts = array(o.members["pendingProducts"]).map(::product),
            revokedProducts = array(o.members["revokedProducts"]).map(::product),
            saves = array(o.members["saves"]).map { item ->
                val s = objectOf(item)
                AppStoreIAPRegionSave(
                    region = region(s.members["region"] ?: refuse()),
                    status = AppStoreIAPSaveStatus.fromRaw(string(s.members["status"])) ?: refuse(),
                    fileAction = AppStoreIAPSaveFileAction.fromRaw(string(s.members["fileAction"])) ?: refuse(),
                )
            },
            rejectedKeyCount = int(o.members["rejectedKeyCount"]),
            conflictingKeyCount = int(o.members["conflictingKeyCount"]),
            verifiedActiveCount = int(o.members["verifiedActiveCount"]),
        )
    }

    private fun outcome(value: JsonValue): AppStoreIAPRestoreOutcome {
        val o = objectOf(value)
        if (o.members.size != 1) refuse()
        val (case, payload) = o.members.entries.first()
        val fields = objectOf(payload)
        return when (case) {
            "restoredCount" -> AppStoreIAPRestoreOutcome.RestoredCount(int(fields.members["_0"]))
            "noPurchasesFound" -> AppStoreIAPRestoreOutcome.NoPurchasesFound
            "networkUnavailableKeptLocalCache" -> AppStoreIAPRestoreOutcome.NetworkUnavailableKeptLocalCache
            else -> refuse()
        }
    }

    private fun standardCase(value: JsonValue): AppStoreIAPStandardCase {
        val o = objectOf(value)
        return AppStoreIAPStandardCase(
            id = string(o.members["id"]),
            title = string(o.members["title"]),
            script = string(o.members["script"]),
            expected = string(o.members["expected"]),
        )
    }

    // endregion
}
