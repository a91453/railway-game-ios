package io.github.a91453.railwaygame

import java.text.Normalizer
import io.github.a91453.railwaygame.AppStoreStoreKitFamilyRevocationSpec as Spec
import io.github.a91453.railwaygame.StoreKitFamilyRevocationGrant as Grant
import io.github.a91453.railwaygame.StoreKitFamilyRevocationLedger as Ledger
import io.github.a91453.railwaygame.StoreKitFamilyRevocationOrigin as Origin
import io.github.a91453.railwaygame.StoreKitFamilyRevocationPickVerdict as Verdict
import io.github.a91453.railwaygame.StoreKitFamilyRevocationReason as Reason
import io.github.a91453.railwaygame.StoreKitFamilyRevocationRejection as Rejection
import io.github.a91453.railwaygame.StoreKitFamilyRevocationRevocation as Revocation
import io.github.a91453.railwaygame.StoreKitFamilyRevocationScope as Scope
import io.github.a91453.railwaygame.StoreKitFamilyRevocationScriptError as ScriptError
import io.github.a91453.railwaygame.StoreKitFamilyRevocationSnapshot as Snapshot

// Decision 2107: the Android copy of iOS decision 1569 as aligned by decision
// 1649, `Sources/GamePresentation/AppStoreStoreKitFamilyRevocationEngine.swift`.
// Every answer is derived from a [StoreKitFamilyRevocationLedger] alone:
// deliveries are validated, merged by transaction (in any order, any number of
// times), cut down to the signed-in account and turned into a snapshot. The same
// ledger always gives the same snapshot. Integers only; the time is passed in.

/** A malformed standard-case script (never a player-facing error). */
sealed class StoreKitFamilyRevocationScriptError(message: String) : IllegalArgumentException(message) {
    class UnknownCommand(command: String) : ScriptError("unknown command: $command")
    class WrongArgumentCount(command: String) : ScriptError("wrong argument count: $command")
    class NotAnInteger(token: String) : ScriptError("not an integer: $token")
    class UnknownToken(token: String) : ScriptError("unknown token: $token")
    class UnknownCase(id: String) : ScriptError("unknown case: $id")
}

/** Deliveries after validation and merging. */
data class StoreKitFamilyRevocationMergeResult(
    /** One grant per trusted transaction ID, with its earliest verification. */
    val grants: Map<String, Grant>,
    /** The winning revocation per transaction ID: earliest time, then reason order. */
    val revocations: Map<String, Revocation>,
    /** Sorted by id, then reason. */
    val rejected: List<StoreKitFamilyRevocationRejectedRecord>,
)

object AppStoreStoreKitFamilyRevocationEngine {
    private const val BLANK_TOKEN = "<blank>"

    // Texts, compared as Swift compares them

    /**
     * Swift's strings are equal when their canonical forms are ("é" in one
     * character or in two), Kotlin's only when their characters are: ids, accounts
     * and devices are brought to one form before anything is compared.
     */
    private fun canonical(text: String): String =
        if (text.all { it.code < 0x80 }) text else Normalizer.normalize(text, Normalizer.Form.NFC)

    /** Swift's order, by code point. Kotlin's goes by UTF-16 unit and puts U+10000 and above before U+E000–U+FFFF. */
    private val textOrder = Comparator<String> { a, b ->
        var i = 0
        while (i < a.length && i < b.length && a[i] == b[i]) i++
        if (i == a.length || i == b.length) return@Comparator a.length.compareTo(b.length)
        // Past a shared high surrogate the low ones already are in code point order.
        a.codePointAt(i).compareTo(b.codePointAt(i))
    }

    private fun isBlank(text: String): Boolean = text.all { it == ' ' }

    private fun shownID(transactionID: String): String = if (isBlank(transactionID)) BLANK_TOKEN else transactionID

    // Validation and merging

    /** Why a delivery is not trusted, or null. */
    fun validate(grant: Grant): Rejection? = when {
        isBlank(grant.transactionID) -> Rejection.EMPTY_TRANSACTION_ID
        isBlank(grant.accountToken) -> Rejection.EMPTY_ACCOUNT_TOKEN
        grant.purchasedAtSec < 0 || grant.verifiedAtSec < 0 -> Rejection.NEGATIVE_TIMESTAMP
        grant.verifiedAtSec < grant.purchasedAtSec -> Rejection.VERIFIED_BEFORE_PURCHASE
        else -> when (grant.origin) {
            Origin.FREE_STARTER_PICK -> Rejection.SCOPE_MISMATCH.takeIf { grant.scope == Scope.AllRegions }
            Origin.BUNDLE_ALL_REGIONS, Origin.FAMILY_SHARED -> Rejection.SCOPE_MISMATCH.takeIf { grant.scope != Scope.AllRegions }
            Origin.PROMO_OR_TEST_FLIGHT -> null
        }
    }

    /**
     * Validates every delivery, merges repeats of one transaction and keeps the
     * earliest revocation. The result does not depend on the order of delivery.
     */
    fun merge(grants: List<Grant>, revocations: List<Revocation>): StoreKitFamilyRevocationMergeResult {
        val rejected = mutableListOf<StoreKitFamilyRevocationRejectedRecord>()
        fun reject(id: String, reason: Rejection) {
            rejected += StoreKitFamilyRevocationRejectedRecord(id, reason)
        }

        val groups = LinkedHashMap<String, MutableList<Grant>>()
        for (delivery in grants) {
            val grant = delivery.copy(
                transactionID = canonical(delivery.transactionID),
                accountToken = canonical(delivery.accountToken),
                deviceID = canonical(delivery.deviceID),
            )
            val reason = validate(grant)
            if (reason != null) reject(shownID(grant.transactionID), reason) else groups.getOrPut(grant.transactionID) { mutableListOf() } += grant
        }
        val merged = LinkedHashMap<String, Grant>()
        for ((transactionID, items) in groups) {
            val earliest = items.minOf { it.verifiedAtSec }
            // Repeats of one transaction differ in nothing but when they were verified.
            val same = items.map { it.copy(verifiedAtSec = earliest) }.distinct()
            if (same.size > 1) reject(transactionID, Rejection.CONFLICTING_DUPLICATE) else merged[transactionID] = same.single()
        }

        val winning = LinkedHashMap<String, Revocation>()
        for (delivery in revocations) {
            val revocation = delivery.copy(transactionID = canonical(delivery.transactionID))
            val transactionID = revocation.transactionID
            val grant = merged[transactionID]
            val reason = when {
                isBlank(transactionID) -> Rejection.EMPTY_TRANSACTION_ID
                revocation.revokedAtSec < 0 -> Rejection.NEGATIVE_TIMESTAMP
                grant == null -> Rejection.UNKNOWN_TRANSACTION
                revocation.revokedAtSec < grant.purchasedAtSec -> Rejection.REVOCATION_BEFORE_PURCHASE
                else -> null
            }
            if (reason != null) {
                reject("revoke." + shownID(transactionID), reason)
                continue
            }
            val held = winning[transactionID]
            if (held == null || compareValuesBy(revocation, held, { it.revokedAtSec }, { it.reason }) < 0) winning[transactionID] = revocation
        }
        rejected.sortWith(compareBy<StoreKitFamilyRevocationRejectedRecord, String>(textOrder) { it.id }.thenBy { it.reason.rawValue })
        return StoreKitFamilyRevocationMergeResult(merged, winning, rejected)
    }

    // Snapshot

    /** The merged view of one ledger with the questions every rule asks. */
    private class LedgerView(ledger: Ledger) {
        val merged = merge(ledger.grants, ledger.revocations)
        val now = ledger.effectiveNowSec
        val account = canonical(ledger.accountToken)

        /** The signed-in account's trusted grants, by transaction ID. */
        val current = merged.grants.values.filter { it.accountToken == account }.sortedWith(compareBy(textOrder) { it.transactionID })

        val active = current.filter { !isRevoked(it) }

        private val paid = current.filter { it.origin.isOwnPaid }

        fun isRevoked(grant: Grant): Boolean = grant.transactionID in merged.revocations

        fun revokedAt(grant: Grant): Long? = merged.revocations[grant.transactionID]?.revokedAtSec

        /** Paid by this account at or before [at], refunded or not. */
        fun everPaid(region: StoreKitFamilyRevocationRegion, at: Long): Boolean =
            paid.any { it.scope.covers(region) && it.verifiedAtSec <= at }

        /** Paid by this account and not yet revoked at [at]. */
        fun activePaid(region: StoreKitFamilyRevocationRegion, at: Long): Boolean = paid.any { grant ->
            val revoked = revokedAt(grant)
            grant.scope.covers(region) && grant.verifiedAtSec <= at && (revoked == null || at < revoked)
        }

        /** Paid by this account and not revoked at all. */
        fun activePaidNow(region: StoreKitFamilyRevocationRegion): Boolean = paid.any { it.scope.covers(region) && !isRevoked(it) }
    }

    /** The region of a free pick; null for a grant of every region, which [validate] never lets a pick be. */
    private fun regionOf(grant: Grant): StoreKitFamilyRevocationRegion? = (grant.scope as? Scope.Region)?.region

    /**
     * Settles every device's free picks: the earliest verified one holds the slot;
     * a pick of a region already paid is released; a holder whose region became
     * paid is released while it is paid and returns when the bundle is refunded.
     */
    private fun resolvePicks(view: LedgerView): Pair<StoreKitFamilyRevocationRegion?, List<StoreKitFamilyRevocationPickRecord>> {
        val picks = view.active.filter { it.origin == Origin.FREE_STARTER_PICK }
            .sortedWith(compareBy<Grant> { it.verifiedAtSec }.thenBy(textOrder) { it.deviceID }.thenBy(textOrder) { it.transactionID })
            .mapNotNull { pick -> regionOf(pick)?.let { pick to it } }
        val verdicts = HashMap<String, Verdict>()
        var holder: Pair<Grant, StoreKitFamilyRevocationRegion>? = null
        for (candidate in picks) {
            val (pick, region) = candidate
            val held = holder
            verdicts[pick.transactionID] = when {
                view.everPaid(region, at = pick.verifiedAtSec) -> Verdict.RELEASED
                held == null -> Verdict.WINNER
                view.activePaid(held.second, at = pick.verifiedAtSec) -> {
                    verdicts[held.first.transactionID] = Verdict.RELEASED
                    Verdict.WINNER
                }
                pick.verifiedAtSec - held.first.verifiedAtSec <= Spec.FREE_PICK_CONFLICT_WINDOW_SEC -> Verdict.CONCURRENT_LOST
                else -> Verdict.LATE_DUPLICATE
            }
            if (verdicts[pick.transactionID] == Verdict.WINNER) holder = candidate
        }
        val last = holder
        if (last != null && view.activePaidNow(last.second)) {
            verdicts[last.first.transactionID] = Verdict.RELEASED
            holder = null
        }
        val records = picks.map { (pick, region) ->
            StoreKitFamilyRevocationPickRecord(pick.transactionID, region, pick.deviceID, pick.verifiedAtSec, verdicts.getValue(pick.transactionID))
        }
        return holder?.second to records
    }

    /** What the player has now. Pure: the same ledger always gives the same snapshot. */
    fun snapshot(of: Ledger): Snapshot = snapshot(of, LedgerView(of))

    private fun snapshot(ledger: Ledger, view: LedgerView): Snapshot {
        val (holder, picks) = resolvePicks(view)

        val regions = StoreKitFamilyRevocationRegion.entries.map { region ->
            val granted = view.active.filter { it.origin != Origin.FREE_STARTER_PICK && it.scope.covers(region) }.mapTo(HashSet()) { it.origin }
            if (holder == region) granted += Origin.FREE_STARTER_PICK
            val origins = Origin.entries.filter { it in granted }
            val status = when {
                origins.isNotEmpty() -> StoreKitFamilyRevocationRegionStatus.PLAYABLE
                region in ledger.savesWithContent -> StoreKitFamilyRevocationRegionStatus.EXISTING_SAVE_PLAYABLE_NEW_GAME_LOCKED
                else -> StoreKitFamilyRevocationRegionStatus.LOCKED
            }
            val notice = status != StoreKitFamilyRevocationRegionStatus.PLAYABLE && view.current.any { grant ->
                val revoked = view.revokedAt(grant)
                grant.origin != Origin.FREE_STARTER_PICK && grant.scope.covers(region) &&
                    revoked != null && view.now - revoked < Spec.FAMILY_EXIT_COOLDOWN_SEC
            }
            StoreKitFamilyRevocationRegionState(region, status, origins, notice)
        }

        val asks = ledger.asks.filter { canonical(it.accountToken) == view.account }
            .sortedWith(compareBy({ it.submittedAtSec }, { it.scope.token }))
            .map { ask ->
                val approved = view.active.any { grant ->
                    grant.origin.isOwnPaid && grant.verifiedAtSec >= ask.submittedAtSec && when (val scope = ask.scope) {
                        Scope.AllRegions -> grant.scope == Scope.AllRegions
                        is Scope.Region -> grant.scope.covers(scope.region)
                    }
                }
                val state = when {
                    approved -> StoreKitFamilyRevocationAskState.APPROVED
                    view.now - ask.submittedAtSec < Spec.ASK_TO_BUY_HOLD_WINDOW_SEC -> StoreKitFamilyRevocationAskState.AWAITING_PARENT
                    else -> StoreKitFamilyRevocationAskState.EXPIRED
                }
                StoreKitFamilyRevocationAskRecord(ask.scope, ask.submittedAtSec, state)
            }

        val revoked = view.current.mapNotNull { grant ->
            view.merged.revocations[grant.transactionID]?.let {
                StoreKitFamilyRevocationRevokedRecord(grant.transactionID, it.reason, it.revokedAtSec)
            }
        }
        return Snapshot(
            nowSec = view.now, accountToken = view.account, regions = regions, pickHolder = holder, picks = picks, asks = asks,
            revoked = revoked, rejected = view.merged.rejected,
            isolatedTransactionCount = view.merged.grants.size - view.current.size,
        )
    }

    // Gates

    /**
     * Before asking the store to buy. Single-region packs are not offered. The
     * bundle is not sold again to who has it, bought or shared by the family; a
     * promotion does not stop the purchase; a parent is not asked twice.
     */
    fun purchaseGate(scope: Scope, ledger: Ledger): StoreKitFamilyRevocationPurchaseGate {
        if (scope != Scope.AllRegions) return StoreKitFamilyRevocationPurchaseGate.SINGLE_REGION_PACK_NOT_OFFERED
        val snapshot = snapshot(of = ledger)
        return when {
            snapshot.regions.all { Origin.BUNDLE_ALL_REGIONS in it.origins || Origin.FAMILY_SHARED in it.origins } ->
                StoreKitFamilyRevocationPurchaseGate.ALREADY_ENTITLED
            snapshot.asks.any { it.scope == Scope.AllRegions && it.state == StoreKitFamilyRevocationAskState.AWAITING_PARENT } ->
                StoreKitFamilyRevocationPurchaseGate.AWAITING_PARENT_BLOCKED
            else -> StoreKitFamilyRevocationPurchaseGate.ALLOWED
        }
    }

    /** Before choosing the free region now. */
    fun pickGate(region: StoreKitFamilyRevocationRegion, ledger: Ledger): StoreKitFamilyRevocationPickGate {
        val view = LedgerView(ledger)
        val snapshot = snapshot(ledger, view)
        return when {
            snapshot.state(of = region)?.primaryOrigin != null -> StoreKitFamilyRevocationPickGate.ALREADY_ENTITLED
            view.everPaid(region, at = view.now) -> StoreKitFamilyRevocationPickGate.REFUNDED_REGION_NOT_ELIGIBLE
            snapshot.pickHolder != null -> StoreKitFamilyRevocationPickGate.SLOT_LOCKED
            else -> StoreKitFamilyRevocationPickGate.ALLOWED
        }
    }

    /** What the player is told after the store answers a purchase. */
    fun notice(outcome: StoreKitFamilyRevocationPurchaseOutcome): StoreKitFamilyRevocationNotice = when (outcome) {
        StoreKitFamilyRevocationPurchaseOutcome.SUCCESS -> StoreKitFamilyRevocationNotice.UNLOCKED
        StoreKitFamilyRevocationPurchaseOutcome.PENDING -> StoreKitFamilyRevocationNotice.AWAITING_PARENT_APPROVAL
        StoreKitFamilyRevocationPurchaseOutcome.USER_CANCELLED -> StoreKitFamilyRevocationNotice.NONE
        StoreKitFamilyRevocationPurchaseOutcome.FAILED -> StoreKitFamilyRevocationNotice.RETRY_LATER
    }

    // Ledger changes

    /** Moves time forward only; a negative input is refused and changes nothing. */
    fun advance(ledger: Ledger, to: Long): Pair<Ledger, Rejection?> =
        if (to < 0) ledger to Rejection.NEGATIVE_TIMESTAMP else ledger.copy(effectiveNowSec = maxOf(ledger.effectiveNowSec, to)) to null

    /** Sends an Ask to Buy request when the purchase gate allows it. */
    fun submitAsk(ledger: Ledger, scope: Scope): Pair<Ledger, StoreKitFamilyRevocationPurchaseGate> {
        val gate = purchaseGate(scope, ledger)
        if (gate != StoreKitFamilyRevocationPurchaseGate.ALLOWED) return ledger to gate
        val ask = StoreKitFamilyRevocationAskRequest(ledger.accountToken, scope, ledger.effectiveNowSec)
        return ledger.copy(asks = ledger.asks + ask) to gate
    }

    /** Records this device's free pick when the pick gate allows it. */
    fun pickFree(ledger: Ledger, region: StoreKitFamilyRevocationRegion, deviceID: String): Pair<Ledger, StoreKitFamilyRevocationPickGate> {
        val gate = pickGate(region, ledger)
        if (gate != StoreKitFamilyRevocationPickGate.ALLOWED) return ledger to gate
        val now = ledger.effectiveNowSec
        val pick = Grant("pick.$deviceID.$now", ledger.accountToken, Origin.FREE_STARTER_PICK, Scope.Region(region), now, now, deviceID)
        return ledger.copy(grants = ledger.grants + pick) to gate
    }

    private fun reversed(ledger: Ledger): Ledger =
        ledger.copy(grants = ledger.grants.reversed(), revocations = ledger.revocations.reversed(), asks = ledger.asks.reversed())

    // Invariants

    /** Every rule a snapshot breaks, by name; empty when it keeps them all. */
    fun invariantViolations(of: Snapshot, ledger: Ledger): List<String> {
        val found = mutableListOf<String>()
        val view = LedgerView(ledger)
        val playableStatus = StoreKitFamilyRevocationRegionStatus.PLAYABLE
        val freeShown = of.regions.filter { it.primaryOrigin == Origin.FREE_STARTER_PICK }
        if (freeShown.size > 1) found += "singleFreeHolder"
        if (freeShown.isNotEmpty() && freeShown.first().region != of.pickHolder) found += "holderMismatch"
        for (entry in of.regions) {
            val name = entry.region.rawValue
            val status = entry.status
            val hasSave = entry.region in ledger.savesWithContent
            if (view.activePaidNow(entry.region) && (status != playableStatus || Origin.FREE_STARTER_PICK in entry.origins)) {
                found += "paidRegionNeverRevertsToFree:$name"
            }
            if (hasSave) {
                val canContinue = status.canOpenSave && status.canOperateExistingLines && status.canSaveExistingGame &&
                    status.canBuyNewLine && status.canBuyNewTrain && status.canExpandNetwork
                if (status == StoreKitFamilyRevocationRegionStatus.LOCKED || !canContinue) found += "saveFilesNeverDeleted:$name"
            }
            if (status == StoreKitFamilyRevocationRegionStatus.EXISTING_SAVE_PLAYABLE_NEW_GAME_LOCKED && (!hasSave || status.canStartNewGame)) {
                found += "existingSaveStatusMismatch:$name"
            }
            if ((status == playableStatus) == entry.origins.isEmpty()) found += "entitlementUnion:$name"
            if (status.canStartNewGame != (status == playableStatus)) found += "newGameGateMismatch:$name"
            if (entry.revocationNoticeWindowActive && status == playableStatus) found += "noticeOnPlayable:$name"
        }
        val union = StoreKitFamilyRevocationRegion.entries.filter { region ->
            region == of.pickHolder || view.active.any { it.origin != Origin.FREE_STARTER_PICK && it.scope.covers(region) }
        }.toSet()
        if (union != of.regions.filter { it.status == playableStatus }.map { it.region }.toSet()) found += "entitlementUnion"
        if (of.nowSec != ledger.effectiveNowSec || of.nowSec < 0) found += "monotonicEffectiveTime"
        if (of.saveFilesDeletedByEngine != 0) found += "saveFilesDeletedByEngine"
        if (of != snapshot(of = reversed(ledger))) found += "orderIndependence"
        return found
    }

    // Printed lines

    private fun <T> joined(items: List<T>, text: (T) -> String): String = if (items.isEmpty()) "-" else items.joinToString(",", transform = text)

    /** The one-line form the standard cases pin. */
    fun format(snapshot: Snapshot): String {
        val regions = snapshot.regions
        return listOf(
            "snap",
            "now=${snapshot.nowSec}",
            "acct=${snapshot.accountToken}",
            "play=" + joined(regions.filter { it.status == StoreKitFamilyRevocationRegionStatus.PLAYABLE }) {
                "${it.region.rawValue}/${it.primaryOrigin?.rawValue ?: "-"}"
            },
            "existingSave=" + joined(
                regions.filter { it.status == StoreKitFamilyRevocationRegionStatus.EXISTING_SAVE_PLAYABLE_NEW_GAME_LOCKED },
            ) { it.region.rawValue },
            "notice=" + joined(regions.filter { it.revocationNoticeWindowActive }) { it.region.rawValue },
            "pick=" + (snapshot.pickHolder?.let { "held:" + it.rawValue } ?: "open"),
            "picks=" + joined(snapshot.picks) { "${it.transactionID}:${it.verdict.rawValue}" },
            "asks=" + joined(snapshot.asks) { "${it.scope.token}:${it.state.rawValue}" },
            "revoked=" + joined(snapshot.revoked) { "${it.transactionID}:${it.reason.rawValue}" },
            "rejected=" + joined(snapshot.rejected) { "${it.id}:${it.reason.rawValue}" },
            "isolated=${snapshot.isolatedTransactionCount}",
            "deleted=${snapshot.saveFilesDeletedByEngine}",
        ).joinToString(" ")
    }

    // Scripts

    private val integerPattern = Regex("-?[0-9]+")

    private fun integer(token: String): Long =
        token.takeIf(integerPattern::matches)?.toLongOrNull() ?: throw ScriptError.NotAnInteger(token)

    private fun regionToken(token: String): StoreKitFamilyRevocationRegion =
        StoreKitFamilyRevocationRegion.fromRaw(token) ?: throw ScriptError.UnknownToken(token)

    private fun scopeToken(token: String): Scope = Scope.fromToken(token) ?: throw ScriptError.UnknownToken(token)

    private fun text(token: String): String = if (token == BLANK_TOKEN) "" else token

    private val arity = mapOf(
        "acct" to 1, "now" to 1, "grant" to 7, "revoke" to 3, "save" to 1, "ask" to 1, "buy" to 1, "pick" to 2,
        "outcome" to 1, "snap" to 0, "replay" to 0,
    )

    /** Runs one script and returns the ledger after every command. */
    fun ledgers(afterEachCommandOf: String): List<Ledger> = execute(afterEachCommandOf).second

    /** Runs one standard-case script: `caseID|output|output…`. */
    fun run(caseID: String, script: String): String = (listOf(caseID) + execute(script).first).joinToString("|")

    private fun execute(script: String): Pair<List<String>, List<Ledger>> {
        var ledger = Ledger(accountToken = "A")
        val output = mutableListOf<String>()
        val ledgers = mutableListOf<Ledger>()
        for (command in script.split("; ")) {
            val parts = command.split(" ")
            val name = parts[0]
            val args = parts.drop(1)
            val expected = arity[name] ?: throw ScriptError.UnknownCommand(name)
            if (args.size != expected) throw ScriptError.WrongArgumentCount(command)
            when (name) {
                "acct" -> {
                    if (isBlank(text(args[0]))) throw ScriptError.UnknownToken(args[0])
                    ledger = ledger.copy(accountToken = args[0])
                }
                "now" -> {
                    val (next, rejection) = advance(ledger, to = integer(args[0]))
                    ledger = next
                    if (rejection != null) output += "now=rejected:${rejection.rawValue}"
                }
                "grant" -> {
                    val origin = Origin.entries.firstOrNull { it.rawValue == args[2] } ?: throw ScriptError.UnknownToken(args[2])
                    val grant = Grant(
                        transactionID = text(args[0]), accountToken = text(args[1]), origin = origin, scope = scopeToken(args[3]),
                        purchasedAtSec = integer(args[4]), verifiedAtSec = integer(args[5]), deviceID = if (args[6] == "-") "" else args[6],
                    )
                    ledger = ledger.copy(grants = ledger.grants + grant)
                }
                "revoke" -> {
                    val reason = Reason.entries.firstOrNull { it.rawValue == args[2] } ?: throw ScriptError.UnknownToken(args[2])
                    ledger = ledger.copy(revocations = ledger.revocations + Revocation(text(args[0]), integer(args[1]), reason))
                }
                "save" -> ledger = ledger.copy(savesWithContent = ledger.savesWithContent + regionToken(args[0]))
                "ask" -> {
                    val (next, gate) = submitAsk(ledger, scopeToken(args[0]))
                    ledger = next
                    val asked = gate == StoreKitFamilyRevocationPurchaseGate.ALLOWED
                    output += "ask ${args[0]}=" + if (asked) "awaitingParent error=0" else gate.rawValue
                }
                "buy" -> output += "buy ${args[0]}=${purchaseGate(scopeToken(args[0]), ledger).rawValue}"
                "pick" -> {
                    val region = regionToken(args[0])
                    if (args[1] == "-") throw ScriptError.UnknownToken(args[1])
                    val (next, gate) = pickFree(ledger, region, deviceID = args[1])
                    ledger = next
                    output += "pick ${region.rawValue}=${gate.rawValue}"
                }
                "outcome" -> {
                    val outcome = StoreKitFamilyRevocationPurchaseOutcome.entries.firstOrNull { it.rawValue == args[0] }
                        ?: throw ScriptError.UnknownToken(args[0])
                    val shown = notice(outcome)
                    output += "outcome ${args[0]}=${shown.rawValue} error=${if (shown.isError) 1 else 0}"
                }
                "snap" -> output += format(snapshot(of = ledger))
                else -> {
                    val stable = format(snapshot(of = ledger)) == format(snapshot(of = reversed(ledger)))
                    output += "replay=" + if (stable) "stable" else "unstable"
                }
            }
            ledgers += ledger
        }
        return output to ledgers
    }

    /** The sixteen standard cases recomputed, in registry order. */
    fun standardCaseLines(): List<String> = Spec.standardCases.map { run(it.id, it.script) }

    /** Runs one standard case by ID. */
    fun run(caseID: String): String {
        val entry = Spec.standardCases.firstOrNull { it.id == caseID } ?: throw ScriptError.UnknownCase(caseID)
        return run(entry.id, entry.script)
    }

    fun fnv1a64(text: String): ULong = IapEntitlementEngine.fnv1a64(text)
}
