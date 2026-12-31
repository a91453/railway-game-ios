package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.AppStoreIAPRetryNotificationSpec as Spec

/*
 * Decision 2106: the Android 1:1 counterpart of iOS decision 1560
 * (`Sources/GamePresentation/AppStoreIAPRetryNotificationEngine.swift`).
 *
 * Pure integer engine of the offline purchase retry queue, local notification
 * quiet hours and rolling 24-hour budget, and permission gate. Every function
 * takes the time it needs as a 64-bit integer and reads no wall clock; every
 * refusal leaves its input unchanged. Reuses [IapEntitlementEngine.fnv1a64]
 * and [MiniJson].
 */

/** The purchases waiting for their receipts to verify, ordered by transaction key. */
class IAPRetryNotificationQueue {
    private val _entries: MutableList<IAPRetryNotificationQueueEntry>

    val entries: List<IAPRetryNotificationQueueEntry> get() = _entries.toList()

    constructor() {
        _entries = ArrayList()
    }

    constructor(entries: List<IAPRetryNotificationQueueEntry>) {
        if (!isValid(entries)) throw IAPRetryNotificationException(IAPRetryNotificationError.INVALID_QUEUE)
        _entries = entries.toMutableList()
    }

    fun entry(transactionKey: Long): IAPRetryNotificationQueueEntry? =
        _entries.firstOrNull { it.transactionKey == transactionKey }

    fun enqueue(
        transactionKey: Long,
        context: IAPRetryNotificationContext,
        nowSec: Long,
    ): IAPRetryNotificationQueueEntry {
        if (transactionKey <= 0) throw IAPRetryNotificationException(IAPRetryNotificationError.INVALID_TRANSACTION_KEY)
        if (nowSec < 0) throw IAPRetryNotificationException(IAPRetryNotificationError.NEGATIVE_TIME)
        if (entry(transactionKey) != null) throw IAPRetryNotificationException(IAPRetryNotificationError.DUPLICATE_ENTRY)
        val created = AppStoreIAPRetryNotificationEngine.enqueue(transactionKey, context, nowSec)
        val index = _entries.indexOfFirst { it.transactionKey > transactionKey }.let { if (it < 0) _entries.size else it }
        _entries.add(index, created)
        return created
    }

    fun recordFailure(
        transactionKey: Long,
        context: IAPRetryNotificationContext,
        nowSec: Long,
    ): IAPRetryNotificationQueueEntry = apply(transactionKey) { entry ->
        AppStoreIAPRetryNotificationEngine.recordFailure(entry, context, nowSec)
    }

    fun recordSuccess(transactionKey: Long, nowSec: Long): IAPRetryNotificationQueueEntry =
        apply(transactionKey) { entry ->
            AppStoreIAPRetryNotificationEngine.recordSuccess(entry, nowSec)
        }

    fun tick(transactionKey: Long, nowSec: Long): IAPRetryNotificationQueueEntry =
        apply(transactionKey) { entry ->
            AppStoreIAPRetryNotificationEngine.tick(entry, nowSec)
        }

    fun manualRestore(transactionKey: Long, nowSec: Long): IAPRetryNotificationQueueEntry =
        apply(transactionKey) { entry ->
            AppStoreIAPRetryNotificationEngine.manualRestore(entry, nowSec)
        }

    private inline fun apply(
        transactionKey: Long,
        change: (IAPRetryNotificationQueueEntry) -> IAPRetryNotificationQueueEntry,
    ): IAPRetryNotificationQueueEntry {
        val index = _entries.indexOfFirst { it.transactionKey == transactionKey }
        if (index < 0) throw IAPRetryNotificationException(IAPRetryNotificationError.UNKNOWN_ENTRY)
        val changed = change(_entries[index])
        _entries[index] = changed
        return changed
    }

    fun copy(): IAPRetryNotificationQueue = IAPRetryNotificationQueue(_entries.toList())

    override fun equals(other: Any?): Boolean =
        this === other || (other is IAPRetryNotificationQueue && _entries == other._entries)

    override fun hashCode(): Int = _entries.hashCode()

    override fun toString(): String = "IAPRetryNotificationQueue(entries=$_entries)"

    companion object {
        internal fun isValid(entries: List<IAPRetryNotificationQueueEntry>): Boolean {
            var previousKey = 0L
            for (entry in entries) {
                if (entry.transactionKey <= previousKey ||
                    entry.attemptsInWindow < 0L ||
                    entry.attemptsInWindow > Spec.MAX_RETRIES_PER_DAY ||
                    entry.windowStartSec < 0L ||
                    entry.lastEventSec < entry.windowStartSec ||
                    (entry.phase == IAPRetryNotificationRetryPhase.SCHEDULED) != (entry.nextAttemptAtSec != null)
                ) {
                    return false
                }
                if (entry.phase == IAPRetryNotificationRetryPhase.AWAITING_APPROVAL && entry.approvalDeadlineSec == null) {
                    return false
                }
                previousKey = entry.transactionKey
            }
            return true
        }

        /** Encodes [queue] to JSON with its `entries` array. */
        fun encodeJson(queue: IAPRetryNotificationQueue): String = buildString {
            append("{\"entries\":[")
            queue.entries.forEachIndexed { index, entry ->
                if (index > 0) append(',')
                append("{\"transactionKey\":").append(entry.transactionKey)
                append(",\"context\":\"").append(entry.context.rawValue).append('"')
                append(",\"phase\":\"").append(entry.phase.rawValue).append('"')
                append(",\"attemptsInWindow\":").append(entry.attemptsInWindow)
                append(",\"windowStartSec\":").append(entry.windowStartSec)
                append(",\"nextAttemptAtSec\":").append(entry.nextAttemptAtSec)
                append(",\"approvalDeadlineSec\":").append(entry.approvalDeadlineSec)
                append(",\"lastEventSec\":").append(entry.lastEventSec)
                append('}')
            }
            append("]}")
        }

        /**
         * Decodes a JSON queue encoded by [encodeJson] using [MiniJson],
         * rejecting malformed JSON or violated queue invariants with
         * [IAPRetryNotificationError.INVALID_QUEUE].
         */
        fun decodeJson(text: String): IAPRetryNotificationQueue {
            val root = MiniJson.parseObject(text)
                ?: throw IAPRetryNotificationException(IAPRetryNotificationError.INVALID_QUEUE)
            val entryObjects = root.objects("entries")
                ?: throw IAPRetryNotificationException(IAPRetryNotificationError.INVALID_QUEUE)
            val decoded = ArrayList<IAPRetryNotificationQueueEntry>(entryObjects.size)
            for (obj in entryObjects) {
                val transactionKey = obj.long("transactionKey")
                    ?: throw IAPRetryNotificationException(IAPRetryNotificationError.INVALID_QUEUE)
                val context = obj.string("context")?.let(IAPRetryNotificationContext::fromRaw)
                    ?: throw IAPRetryNotificationException(IAPRetryNotificationError.INVALID_QUEUE)
                val phase = obj.string("phase")?.let(IAPRetryNotificationRetryPhase::fromRaw)
                    ?: throw IAPRetryNotificationException(IAPRetryNotificationError.INVALID_QUEUE)
                val attemptsInWindow = obj.long("attemptsInWindow")
                    ?: throw IAPRetryNotificationException(IAPRetryNotificationError.INVALID_QUEUE)
                val windowStartSec = obj.long("windowStartSec")
                    ?: throw IAPRetryNotificationException(IAPRetryNotificationError.INVALID_QUEUE)
                val nextAttemptAtSec = optionalLong(obj, "nextAttemptAtSec")
                val approvalDeadlineSec = optionalLong(obj, "approvalDeadlineSec")
                val lastEventSec = obj.long("lastEventSec")
                    ?: throw IAPRetryNotificationException(IAPRetryNotificationError.INVALID_QUEUE)
                decoded.add(
                    IAPRetryNotificationQueueEntry(
                        transactionKey = transactionKey,
                        context = context,
                        phase = phase,
                        attemptsInWindow = attemptsInWindow,
                        windowStartSec = windowStartSec,
                        nextAttemptAtSec = nextAttemptAtSec,
                        approvalDeadlineSec = approvalDeadlineSec,
                        lastEventSec = lastEventSec,
                    ),
                )
            }
            return IAPRetryNotificationQueue(decoded)
        }

        private fun optionalLong(obj: JsonValue.Object, key: String): Long? = when (val value = obj.members[key]) {
            null, JsonValue.Null -> null
            is JsonValue.Number -> value.value
            else -> throw IAPRetryNotificationException(IAPRetryNotificationError.INVALID_QUEUE)
        }
    }
}

/** The pure functions of decision 1560 (Android port decision 2106). */
object AppStoreIAPRetryNotificationEngine {
    // Backoff and the retry queue

    /**
     * min(baseBackoffSec * 2^min(attempt, maxBackoffExponent), maxBackoffSec):
     * 15, 30, 60, 120, 240, 480, 960, then 1800 for every later attempt.
     */
    fun nextRetryDelaySec(attempt: Long): Long {
        if (attempt < 0) throw IAPRetryNotificationException(IAPRetryNotificationError.INVALID_ATTEMPT)
        val exponent = minOf(attempt, Spec.MAX_BACKOFF_EXPONENT).toInt()
        return minOf(Spec.BASE_BACKOFF_SEC * (1L shl exponent), Spec.MAX_BACKOFF_SEC)
    }

    val askToBuyGraceSec: Long get() = Spec.ASK_TO_BUY_GRACE_HOURS * Spec.SECONDS_PER_HOUR

    fun enqueue(
        transactionKey: Long,
        context: IAPRetryNotificationContext,
        nowSec: Long,
    ): IAPRetryNotificationQueueEntry {
        if (transactionKey <= 0) throw IAPRetryNotificationException(IAPRetryNotificationError.INVALID_TRANSACTION_KEY)
        if (nowSec < 0) throw IAPRetryNotificationException(IAPRetryNotificationError.NEGATIVE_TIME)
        return when (context) {
            IAPRetryNotificationContext.OFFLINE_CACHED_RECEIPT,
            IAPRetryNotificationContext.TRANSIENT_STORE_ERROR,
            -> IAPRetryNotificationQueueEntry(
                transactionKey = transactionKey,
                context = context,
                phase = IAPRetryNotificationRetryPhase.SCHEDULED,
                attemptsInWindow = 0,
                windowStartSec = nowSec,
                nextAttemptAtSec = nowSec + nextRetryDelaySec(attempt = 0),
                approvalDeadlineSec = null,
                lastEventSec = nowSec,
            )
            IAPRetryNotificationContext.PENDING_PARENT_APPROVAL -> IAPRetryNotificationQueueEntry(
                transactionKey = transactionKey,
                context = context,
                phase = IAPRetryNotificationRetryPhase.AWAITING_APPROVAL,
                attemptsInWindow = 0,
                windowStartSec = nowSec,
                nextAttemptAtSec = null,
                approvalDeadlineSec = nowSec + askToBuyGraceSec,
                lastEventSec = nowSec,
            )
            IAPRetryNotificationContext.PERMANENT_VERIFICATION_FAILURE -> IAPRetryNotificationQueueEntry(
                transactionKey = transactionKey,
                context = context,
                phase = IAPRetryNotificationRetryPhase.ABANDONED_PERMANENT_FAILURE,
                attemptsInWindow = 0,
                windowStartSec = nowSec,
                nextAttemptAtSec = null,
                approvalDeadlineSec = null,
                lastEventSec = nowSec,
            )
        }
    }

    /**
     * An automatic attempt failed. Offline and temporary errors back off; Ask
     * to Buy waits and is never counted as a failure; a permanent failure
     * stops. The eighth failure in a 24-hour window leaves no timer.
     */
    fun recordFailure(
        entry: IAPRetryNotificationQueueEntry,
        context: IAPRetryNotificationContext,
        nowSec: Long,
    ): IAPRetryNotificationQueueEntry {
        checkTime(entry, nowSec)
        return when (entry.phase) {
            IAPRetryNotificationRetryPhase.SCHEDULED -> when (context) {
                IAPRetryNotificationContext.PENDING_PARENT_APPROVAL -> entry.copy(
                    context = context,
                    phase = IAPRetryNotificationRetryPhase.AWAITING_APPROVAL,
                    nextAttemptAtSec = null,
                    approvalDeadlineSec = nowSec + askToBuyGraceSec,
                    lastEventSec = nowSec,
                )
                IAPRetryNotificationContext.PERMANENT_VERIFICATION_FAILURE -> entry.copy(
                    context = context,
                    phase = IAPRetryNotificationRetryPhase.ABANDONED_PERMANENT_FAILURE,
                    nextAttemptAtSec = null,
                    lastEventSec = nowSec,
                )
                IAPRetryNotificationContext.OFFLINE_CACHED_RECEIPT,
                IAPRetryNotificationContext.TRANSIENT_STORE_ERROR,
                -> {
                    var windowStart = entry.windowStartSec
                    var attempts = entry.attemptsInWindow
                    if (nowSec - windowStart >= Spec.SECONDS_PER_DAY) {
                        windowStart = nowSec
                        attempts = 0
                    }
                    attempts += 1
                    if (attempts >= Spec.MAX_RETRIES_PER_DAY) {
                        entry.copy(
                            context = context,
                            phase = IAPRetryNotificationRetryPhase.DORMANT_MANUAL_RESTORE,
                            attemptsInWindow = attempts,
                            windowStartSec = windowStart,
                            nextAttemptAtSec = null,
                            lastEventSec = nowSec,
                        )
                    } else {
                        entry.copy(
                            context = context,
                            attemptsInWindow = attempts,
                            windowStartSec = windowStart,
                            nextAttemptAtSec = nowSec + nextRetryDelaySec(attempt = attempts),
                            lastEventSec = nowSec,
                        )
                    }
                }
            }
            IAPRetryNotificationRetryPhase.AWAITING_APPROVAL -> {
                // No network or a store hiccup cannot answer a parent's decision: keep waiting.
                if (context == IAPRetryNotificationContext.PERMANENT_VERIFICATION_FAILURE) {
                    entry.copy(
                        context = context,
                        phase = IAPRetryNotificationRetryPhase.ABANDONED_PERMANENT_FAILURE,
                        lastEventSec = nowSec,
                    )
                } else {
                    entry.copy(lastEventSec = nowSec)
                }
            }
            IAPRetryNotificationRetryPhase.DORMANT_MANUAL_RESTORE,
            IAPRetryNotificationRetryPhase.ABANDONED_PERMANENT_FAILURE,
            IAPRetryNotificationRetryPhase.RESOLVED,
            IAPRetryNotificationRetryPhase.EXPIRED,
            -> throw IAPRetryNotificationException(IAPRetryNotificationError.INVALID_TRANSITION)
        }
    }

    /**
     * The store verified the purchase. A late Ask to Buy approval after the
     * grace still counts: the grace only bounds the waiting hint.
     */
    fun recordSuccess(entry: IAPRetryNotificationQueueEntry, nowSec: Long): IAPRetryNotificationQueueEntry {
        checkTime(entry, nowSec)
        if (entry.phase == IAPRetryNotificationRetryPhase.RESOLVED) {
            throw IAPRetryNotificationException(IAPRetryNotificationError.INVALID_TRANSITION)
        }
        return entry.copy(
            phase = IAPRetryNotificationRetryPhase.RESOLVED,
            nextAttemptAtSec = null,
            lastEventSec = nowSec,
        )
    }

    /** Time passes: only an Ask to Buy entry changes, when its grace ends. */
    fun tick(entry: IAPRetryNotificationQueueEntry, nowSec: Long): IAPRetryNotificationQueueEntry {
        checkTime(entry, nowSec)
        val deadline = entry.approvalDeadlineSec
        val nextPhase = if (
            entry.phase == IAPRetryNotificationRetryPhase.AWAITING_APPROVAL &&
            deadline != null &&
            nowSec >= deadline
        ) {
            IAPRetryNotificationRetryPhase.EXPIRED
        } else {
            entry.phase
        }
        return entry.copy(phase = nextPhase, lastEventSec = nowSec)
    }

    /**
     * The player tapped Restore Purchases: a dormant, abandoned or scheduled
     * entry starts a new window and tries at once. Ask to Buy keeps waiting.
     */
    fun manualRestore(entry: IAPRetryNotificationQueueEntry, nowSec: Long): IAPRetryNotificationQueueEntry {
        val waited = tick(entry, nowSec)
        return when (waited.phase) {
            IAPRetryNotificationRetryPhase.SCHEDULED,
            IAPRetryNotificationRetryPhase.DORMANT_MANUAL_RESTORE,
            IAPRetryNotificationRetryPhase.ABANDONED_PERMANENT_FAILURE,
            -> waited.copy(
                phase = IAPRetryNotificationRetryPhase.SCHEDULED,
                attemptsInWindow = 0,
                windowStartSec = nowSec,
                nextAttemptAtSec = nowSec,
            )
            IAPRetryNotificationRetryPhase.AWAITING_APPROVAL,
            IAPRetryNotificationRetryPhase.RESOLVED,
            IAPRetryNotificationRetryPhase.EXPIRED,
            -> waited
        }
    }

    private fun checkTime(entry: IAPRetryNotificationQueueEntry, nowSec: Long) {
        if (nowSec < 0) throw IAPRetryNotificationException(IAPRetryNotificationError.NEGATIVE_TIME)
        if (nowSec < entry.lastEventSec) throw IAPRetryNotificationException(IAPRetryNotificationError.TIME_WENT_BACKWARDS)
    }

    // Quiet hours and the notification budget

    /** Whole-hour quiet window; `startHour > endHour` crosses midnight. */
    fun isQuietHour(
        hour: Long,
        quietHours: IAPRetryNotificationQuietHours = IAPRetryNotificationQuietHours.standard,
    ): Boolean {
        if (hour !in 0L..23L || quietHours.startHour !in 0L..23L || quietHours.endHour !in 0L..23L) {
            throw IAPRetryNotificationException(IAPRetryNotificationError.INVALID_HOUR)
        }
        if (quietHours.startHour == quietHours.endHour) return false
        if (quietHours.startHour < quietHours.endHour) {
            return hour >= quietHours.startHour && hour < quietHours.endHour
        }
        return hour >= quietHours.startHour || hour < quietHours.endHour
    }

    /** Seconds from [localSecondOfDay] to endHour:05 local, wrapping past midnight. */
    fun secondsUntilQuietDelivery(
        localSecondOfDay: Long,
        quietHours: IAPRetryNotificationQuietHours = IAPRetryNotificationQuietHours.standard,
    ): Long {
        val target = quietHours.endHour * Spec.SECONDS_PER_HOUR + Spec.QUIET_DELIVERY_DELAY_MINUTES * Spec.SECONDS_PER_MINUTE
        return (target - localSecondOfDay + Spec.SECONDS_PER_DAY) % Spec.SECONDS_PER_DAY
    }

    fun expirySec(kind: IAPRetryNotificationKind): Long = when (kind) {
        IAPRetryNotificationKind.MAP_DOWNLOAD_COMPLETE -> Spec.MAP_DOWNLOAD_EXPIRY_HOURS * Spec.SECONDS_PER_HOUR
        IAPRetryNotificationKind.DAILY_CHALLENGE_REMINDER -> Spec.DAILY_CHALLENGE_EXPIRY_HOURS * Spec.SECONDS_PER_HOUR
        IAPRetryNotificationKind.PURCHASE_PROMOTION -> 0L
    }

    /**
     * The gate, in a fixed order: invalid input, purchase nudges, opt-in,
     * foreground, permission, quiet hours (defer or drop), then the rolling
     * 24-hour budget counted at the delivery time.
     */
    fun decideDelivery(context: IAPRetryNotificationDeliveryContext): IAPRetryNotificationDeliveryDecision {
        val quiet = context.quietHours
        val hoursValid = quiet.startHour in 0L..23L && quiet.endHour in 0L..23L
        if (context.nowSec < 0 ||
            context.localSecondOfDay !in 0L until Spec.SECONDS_PER_DAY ||
            !hoursValid ||
            !context.previousDeliveriesSec.all { sent -> sent in 0L..context.nowSec }
        ) {
            return IAPRetryNotificationDeliveryDecision(IAPRetryNotificationDeliveryOutcome.INVALID_INPUT, null)
        }

        if (context.kind == IAPRetryNotificationKind.PURCHASE_PROMOTION) {
            return IAPRetryNotificationDeliveryDecision(IAPRetryNotificationDeliveryOutcome.REJECTED_PROMOTIONAL, null)
        }
        if (!context.playerOptedIn) {
            return IAPRetryNotificationDeliveryDecision(IAPRetryNotificationDeliveryOutcome.REJECTED_NOT_OPTED_IN, null)
        }
        if (context.isForeground) {
            return IAPRetryNotificationDeliveryDecision(IAPRetryNotificationDeliveryOutcome.IN_APP_BANNER_ONLY, context.nowSec)
        }
        if (!context.systemAuthorized) {
            return IAPRetryNotificationDeliveryDecision(IAPRetryNotificationDeliveryOutcome.REJECTED_NOT_AUTHORIZED, null)
        }

        var deliverAt = context.nowSec
        var outcome = IAPRetryNotificationDeliveryOutcome.DELIVER_NOW
        val hour = context.localSecondOfDay / Spec.SECONDS_PER_HOUR
        if (isQuietHour(hour, quietHours = quiet)) {
            val delay = secondsUntilQuietDelivery(context.localSecondOfDay, quietHours = quiet)
            if (delay > expirySec(context.kind)) {
                return IAPRetryNotificationDeliveryDecision(IAPRetryNotificationDeliveryOutcome.DISCARDED_EXPIRED, null)
            }
            deliverAt = context.nowSec + delay
            outcome = IAPRetryNotificationDeliveryOutcome.DEFERRED_UNTIL_QUIET_END
        }

        val recent = context.previousDeliveriesSec.count { sent -> deliverAt - sent < Spec.SECONDS_PER_DAY }.toLong()
        if (recent >= Spec.MAX_NOTIFICATIONS_PER_ROLLING_24H) {
            return IAPRetryNotificationDeliveryDecision(IAPRetryNotificationDeliveryOutcome.REJECTED_ROLLING_CAP, null)
        }
        return IAPRetryNotificationDeliveryDecision(outcome, deliverAt)
    }

    // Permission gate

    /**
     * Never at launch: only after the player turned something on that needs a
     * notification, and not again within the cooldown after a "later".
     */
    fun evaluatePermission(context: IAPRetryNotificationPermissionContext): IAPRetryNotificationPermissionVerdict {
        if (context.nowSec < 0 || context.activeBackgroundMapDownloads < 0) {
            return IAPRetryNotificationPermissionVerdict.INVALID_INPUT
        }
        val declined = context.lastPrePromptDeclinedAtSec
        if (declined != null && (declined < 0 || declined > context.nowSec)) {
            return IAPRetryNotificationPermissionVerdict.INVALID_INPUT
        }
        when (context.systemStatus) {
            IAPRetryNotificationSystemStatus.AUTHORIZED -> return IAPRetryNotificationPermissionVerdict.ALREADY_AUTHORIZED
            IAPRetryNotificationSystemStatus.DENIED -> return IAPRetryNotificationPermissionVerdict.SYSTEM_DENIED_SETTINGS_HINT_ONLY
            IAPRetryNotificationSystemStatus.NOT_DETERMINED -> Unit
        }
        if (context.activeBackgroundMapDownloads < 1 && !context.reminderToggleOn) {
            return IAPRetryNotificationPermissionVerdict.NO_OPT_IN_YET
        }
        if (declined != null &&
            context.nowSec - declined < Spec.PERMISSION_PRE_PROMPT_COOLDOWN_DAYS * Spec.SECONDS_PER_DAY
        ) {
            return IAPRetryNotificationPermissionVerdict.PRE_PROMPT_COOLDOWN
        }
        return IAPRetryNotificationPermissionVerdict.ALLOW_PRE_PROMPT
    }

    // Standard cases

    /** Runs one case script and returns its verbatim line. */
    fun run(caseID: String, script: String): String {
        val queue = IAPRetryNotificationQueue()
        val parts = ArrayList<String>()
        parts.add(caseID)
        for (op in script.split(';').filter { it.isNotEmpty() }) {
            parts.add(runOp(op, queue))
        }
        return parts.joinToString("|")
    }

    /** The mismatches of the sixteen standard cases, the scenario links and the pin; empty when all hold. */
    fun auditStandardCases(): List<String> {
        val problems = ArrayList<String>()
        val cases = Spec.standardAuditCases
        if (cases.size != 16) problems.add("case count ${cases.size}")
        if (Spec.standardScenarios.size != 12) problems.add("scenario count ${Spec.standardScenarios.size}")
        for (auditCase in cases) {
            val line = run(auditCase.id, auditCase.script)
            if (line != auditCase.expected) problems.add("${auditCase.id}: $line")
        }
        val linked = Spec.standardScenarios.flatMap { it.caseIDs }.toSet()
        for (auditCase in cases) {
            if (auditCase.id !in linked) problems.add("${auditCase.id} has no scenario")
        }
        val joined = cases.joinToString("\n") { it.expected }
        val digest = fnv1a64(joined)
        if (digest != Spec.EXPECTED_LINES_FNV1A64) problems.add("pin ${digest.toString(16)}")
        return problems
    }

    /** FNV-1a 64 over UTF-8 bytes, reusing [IapEntitlementEngine.fnv1a64]. */
    fun fnv1a64(text: String): ULong = IapEntitlementEngine.fnv1a64(text)

    private fun runOp(op: String, queue: IAPRetryNotificationQueue): String {
        val words = op.split(' ').filter { it.isNotEmpty() }
        val name = words.firstOrNull() ?: return "err=invalidScript"
        val args = HashMap<String, String>()
        for (word in words.drop(1)) {
            val equals = word.indexOf('=')
            if (equals > 0 && equals < word.length - 1) {
                args[word.substring(0, equals)] = word.substring(equals + 1)
            }
        }
        fun num(key: String): Long = args[key]?.toLongOrNull() ?: -1L
        fun ctx(): IAPRetryNotificationContext =
            args["ctx"]?.let(IAPRetryNotificationContext::fromRaw) ?: IAPRetryNotificationContext.OFFLINE_CACHED_RECEIPT
        return try {
            when (name) {
                "backoff" -> "backoff a=${num("a")} delay=${nextRetryDelaySec(attempt = num("a"))}"
                "enq" -> "enq " + format(queue.enqueue(num("k"), ctx(), num("t")))
                "fail" -> "fail " + format(queue.recordFailure(num("k"), ctx(), num("t")))
                "failN" -> {
                    val times = ArrayList<String>()
                    var last: IAPRetryNotificationQueueEntry? = null
                    val count = maxOf(num("n"), 0L).toInt()
                    repeat(count) {
                        val at = queue.entry(num("k"))?.nextAttemptAtSec
                            ?: throw IAPRetryNotificationException(IAPRetryNotificationError.INVALID_TRANSITION)
                        times.add(at.toString())
                        last = queue.recordFailure(num("k"), ctx(), at)
                    }
                    val final = last ?: throw IAPRetryNotificationException(IAPRetryNotificationError.INVALID_ATTEMPT)
                    "failN at=${times.joinToString(",")} ${format(final)}"
                }
                "ok" -> "ok " + format(queue.recordSuccess(num("k"), num("t")))
                "tick" -> "tick " + format(queue.tick(num("k"), num("t")))
                "restore" -> "restore " + format(queue.manualRestore(num("k"), num("t")))
                "quiet" -> {
                    val hours = if (args["qs"] == null) {
                        IAPRetryNotificationQuietHours.standard
                    } else {
                        IAPRetryNotificationQuietHours(num("qs"), num("qe"))
                    }
                    "quiet h=${num("h")} q=${if (isQuietHour(num("h"), quietHours = hours)) 1 else 0}"
                }
                "notify" -> {
                    val kind = args["kind"]?.let(IAPRetryNotificationKind::fromRaw)
                        ?: IAPRetryNotificationKind.PURCHASE_PROMOTION
                    val sent = if (args["sent"] == "-") {
                        emptyList()
                    } else {
                        (args["sent"] ?: "").split(',').filter { it.isNotEmpty() }.map { it.toLongOrNull() ?: -1L }
                    }
                    val decision = decideDelivery(
                        IAPRetryNotificationDeliveryContext(
                            kind = kind,
                            nowSec = num("t"),
                            localSecondOfDay = num("sod"),
                            isForeground = num("fg") == 1L,
                            playerOptedIn = num("opt") == 1L,
                            systemAuthorized = num("auth") == 1L,
                            previousDeliveriesSec = sent,
                        ),
                    )
                    "notify kind=${kind.rawValue} outcome=${decision.outcome.rawValue} at=${optional(decision.deliverAtSec)}"
                }
                "perm" -> {
                    val status = args["sys"]?.let(IAPRetryNotificationSystemStatus::fromRaw)
                        ?: IAPRetryNotificationSystemStatus.NOT_DETERMINED
                    val declined = if (args["declined"] == "-") null else args["declined"]?.toLongOrNull()
                    val verdict = evaluatePermission(
                        IAPRetryNotificationPermissionContext(
                            systemStatus = status,
                            activeBackgroundMapDownloads = num("dl"),
                            reminderToggleOn = num("rem") == 1L,
                            lastPrePromptDeclinedAtSec = declined,
                            nowSec = num("t"),
                        ),
                    )
                    "perm ${verdict.rawValue}"
                }
                else -> "err=invalidScript"
            }
        } catch (exception: IAPRetryNotificationException) {
            "$name err=${exception.error.rawValue}"
        }
    }

    private fun format(entry: IAPRetryNotificationQueueEntry): String =
        "k=${entry.transactionKey} phase=${entry.phase.rawValue} ctx=${entry.context.rawValue} " +
            "tries=${entry.attemptsInWindow} next=${optional(entry.nextAttemptAtSec)} " +
            "deadline=${optional(entry.approvalDeadlineSec)} play=${if (entry.phase.blocksOfflinePlay) 0 else 1}"

    private fun optional(value: Long?): String = value?.toString() ?: "-"
}
