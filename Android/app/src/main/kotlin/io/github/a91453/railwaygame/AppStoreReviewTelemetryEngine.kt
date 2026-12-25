package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.AppStoreReviewTelemetryRegistry as Registry

/*
 * Decision 2106: the Android 1:1 counterpart of iOS decision 1526
 * (`Sources/GamePresentation/AppStoreReviewTelemetryEngine.swift`).
 *
 * The review-request judge, the consent state machine and its send queue, the
 * personal-data firewall, JSON round-trip codec (reusing [MiniJson]), and the
 * 16 reference lines. Integers, flags and UTF-8 bytes only; every limit is read
 * from [AppStoreReviewTelemetryRegistry].
 */

sealed class AppStoreReviewTelemetryError(message: String) : IllegalArgumentException(message) {
    class InvalidContext(val detail: String) : AppStoreReviewTelemetryError("invalidContext($detail)") {
        override fun equals(other: Any?): Boolean = other is InvalidContext && detail == other.detail
        override fun hashCode(): Int = detail.hashCode()
    }

    class InvalidScript(val detail: String) : AppStoreReviewTelemetryError("invalidScript($detail)") {
        override fun equals(other: Any?): Boolean = other is InvalidScript && detail == other.detail
        override fun hashCode(): Int = detail.hashCode()
    }
}

/**
 * The consent state and the queue of events waiting to be sent. Nothing enters
 * the queue unless consent is `optedIn`, and withdrawing consent empties it at
 * once (`purged`).
 */
class AppStoreReviewTelemetryQueue(
    consent: AppStoreReviewTelemetryConsentState = AppStoreReviewTelemetryConsentState.UNDECIDED,
    noticeShown: Boolean = false,
    pending: List<QueuedEvent> = emptyList(),
    transmitted: Long = 0,
    transmittedBytes: Long = 0,
    batches: Long = 0,
    droppedNoConsent: Long = 0,
    rejectedPII: Long = 0,
    rejectedUnlisted: Long = 0,
    rejectedInvalid: Long = 0,
    droppedCap: Long = 0,
    purged: Long = 0,
    dayIndex: Long? = null,
    dailyEvents: Long = 0,
    dailyBytes: Long = 0,
    lastOutcome: AppStoreReviewTelemetryOutcome? = null,
) {
    data class QueuedEvent(
        val event: AppStoreReviewTelemetryEvent,
        val bytes: Long,
    )

    var consent: AppStoreReviewTelemetryConsentState = consent
        private set
    var noticeShown: Boolean = noticeShown
        private set
    private val _pending: MutableList<QueuedEvent> = pending.toMutableList()
    val pending: List<QueuedEvent> get() = _pending.toList()
    var transmitted: Long = transmitted
        private set
    var transmittedBytes: Long = transmittedBytes
        private set
    var batches: Long = batches
        private set
    var droppedNoConsent: Long = droppedNoConsent
        private set
    var rejectedPII: Long = rejectedPII
        private set
    var rejectedUnlisted: Long = rejectedUnlisted
        private set
    var rejectedInvalid: Long = rejectedInvalid
        private set
    var droppedCap: Long = droppedCap
        private set
    var purged: Long = purged
        private set
    var dayIndex: Long? = dayIndex
        private set
    var dailyEvents: Long = dailyEvents
        private set
    var dailyBytes: Long = dailyBytes
        private set
    var lastOutcome: AppStoreReviewTelemetryOutcome? = lastOutcome
        private set

    /**
     * Applies a consent action; false when it does not apply (accepting before
     * the notice was shown, withdrawing what was never given).
     */
    fun apply(action: AppStoreReviewTelemetryConsentAction): Boolean = when (action) {
        AppStoreReviewTelemetryConsentAction.PRESENT_NOTICE -> {
            noticeShown = true
            true
        }
        AppStoreReviewTelemetryConsentAction.ACCEPT -> {
            if (!noticeShown) {
                false
            } else {
                consent = AppStoreReviewTelemetryConsentState.OPTED_IN
                true
            }
        }
        AppStoreReviewTelemetryConsentAction.DECLINE -> {
            if (consent == AppStoreReviewTelemetryConsentState.OPTED_IN) {
                withdraw()
            } else {
                consent = AppStoreReviewTelemetryConsentState.DECLINED
                noticeShown = false
            }
            true
        }
        AppStoreReviewTelemetryConsentAction.REVOKE -> {
            if (consent != AppStoreReviewTelemetryConsentState.OPTED_IN) {
                false
            } else {
                withdraw()
                true
            }
        }
    }

    private fun withdraw() {
        purged += _pending.size.toLong()
        _pending.clear()
        consent = AppStoreReviewTelemetryConsentState.REVOKED
        noticeShown = false
    }

    /** Offers one event at [atSeconds] (never negative). Without consent it is dropped before it is even read. */
    fun submit(event: AppStoreReviewTelemetryEvent, atSeconds: Long): AppStoreReviewTelemetryOutcome {
        val outcome = admit(event, maxOf(0L, atSeconds))
        lastOutcome = outcome
        return outcome
    }

    private fun admit(event: AppStoreReviewTelemetryEvent, atSeconds: Long): AppStoreReviewTelemetryOutcome {
        if (consent != AppStoreReviewTelemetryConsentState.OPTED_IN) {
            droppedNoConsent += 1
            return AppStoreReviewTelemetryOutcome.DroppedNoConsent
        }
        val refusal = AppStoreReviewTelemetryEngine.inspect(event)
        if (refusal != null) {
            when (refusal) {
                is AppStoreReviewTelemetryOutcome.RejectedPII -> rejectedPII += 1
                AppStoreReviewTelemetryOutcome.RejectedUnlistedEvent,
                is AppStoreReviewTelemetryOutcome.RejectedUnlistedField,
                -> rejectedUnlisted += 1
                else -> rejectedInvalid += 1
            }
            return refusal
        }
        val bytes = AppStoreReviewTelemetryEngine.encodedBytes(event)
        val day = atSeconds / Registry.SECONDS_PER_DAY
        if (dayIndex != day) {
            dayIndex = day
            dailyEvents = 0
            dailyBytes = 0
        }
        if (dailyEvents + 1 > Registry.MAX_EVENTS_PER_DAY) {
            droppedCap += 1
            return AppStoreReviewTelemetryOutcome.DroppedDailyEventCap
        }
        if (dailyBytes + bytes > Registry.MAX_BYTES_PER_DAY) {
            droppedCap += 1
            return AppStoreReviewTelemetryOutcome.DroppedDailyByteCap
        }
        dailyEvents += 1
        dailyBytes += bytes
        _pending.add(QueuedEvent(event, bytes))
        return AppStoreReviewTelemetryOutcome.Queued
    }

    /** Takes the next batch to send; empty unless consent is `optedIn`. */
    fun flush(): List<AppStoreReviewTelemetryEvent> {
        if (consent != AppStoreReviewTelemetryConsentState.OPTED_IN || _pending.isEmpty()) return emptyList()
        val count = minOf(_pending.size, Registry.TELEMETRY_BATCH_SIZE.toInt())
        val batch = _pending.subList(0, count).toList()
        _pending.subList(0, count).clear()
        transmitted += batch.size.toLong()
        transmittedBytes += batch.sumOf { it.bytes }
        batches += 1
        return batch.map { it.event }
    }

    fun copy(): AppStoreReviewTelemetryQueue = AppStoreReviewTelemetryQueue(
        consent = consent,
        noticeShown = noticeShown,
        pending = _pending.toList(),
        transmitted = transmitted,
        transmittedBytes = transmittedBytes,
        batches = batches,
        droppedNoConsent = droppedNoConsent,
        rejectedPII = rejectedPII,
        rejectedUnlisted = rejectedUnlisted,
        rejectedInvalid = rejectedInvalid,
        droppedCap = droppedCap,
        purged = purged,
        dayIndex = dayIndex,
        dailyEvents = dailyEvents,
        dailyBytes = dailyBytes,
        lastOutcome = lastOutcome,
    )

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is AppStoreReviewTelemetryQueue) return false
        return consent == other.consent &&
            noticeShown == other.noticeShown &&
            _pending == other._pending &&
            transmitted == other.transmitted &&
            transmittedBytes == other.transmittedBytes &&
            batches == other.batches &&
            droppedNoConsent == other.droppedNoConsent &&
            rejectedPII == other.rejectedPII &&
            rejectedUnlisted == other.rejectedUnlisted &&
            rejectedInvalid == other.rejectedInvalid &&
            droppedCap == other.droppedCap &&
            purged == other.purged &&
            dayIndex == other.dayIndex &&
            dailyEvents == other.dailyEvents &&
            dailyBytes == other.dailyBytes &&
            lastOutcome == other.lastOutcome
    }

    override fun hashCode(): Int {
        var result = consent.hashCode()
        result = 31 * result + noticeShown.hashCode()
        result = 31 * result + _pending.hashCode()
        result = 31 * result + transmitted.hashCode()
        result = 31 * result + transmittedBytes.hashCode()
        result = 31 * result + batches.hashCode()
        result = 31 * result + droppedNoConsent.hashCode()
        result = 31 * result + rejectedPII.hashCode()
        result = 31 * result + rejectedUnlisted.hashCode()
        result = 31 * result + rejectedInvalid.hashCode()
        result = 31 * result + droppedCap.hashCode()
        result = 31 * result + purged.hashCode()
        result = 31 * result + (dayIndex?.hashCode() ?: 0)
        result = 31 * result + dailyEvents.hashCode()
        result = 31 * result + dailyBytes.hashCode()
        result = 31 * result + (lastOutcome?.hashCode() ?: 0)
        return result
    }

    override fun toString(): String =
        "AppStoreReviewTelemetryQueue(consent=$consent, noticeShown=$noticeShown, pending=${_pending.size}, " +
            "transmitted=$transmitted, transmittedBytes=$transmittedBytes, batches=$batches, " +
            "droppedNoConsent=$droppedNoConsent, rejectedPII=$rejectedPII, rejectedUnlisted=$rejectedUnlisted, " +
            "rejectedInvalid=$rejectedInvalid, droppedCap=$droppedCap, purged=$purged, dayIndex=$dayIndex, " +
            "dailyEvents=$dailyEvents, dailyBytes=$dailyBytes, lastOutcome=$lastOutcome)"
}

object AppStoreReviewTelemetryEngine {
    // The review-request judge

    /** Guards first (never ask a player in a bad moment), then the frequency limits, then the good moment. */
    fun evaluatePrompt(context: AppStoreReviewPromptContext): AppStoreReviewPromptDecision {
        validate(context)
        val now = context.nowSeconds
        val yearWindow = Registry.ROLLING_YEAR_DAYS * Registry.SECONDS_PER_DAY
        val yearPrompts = context.history.count { now - it.atSeconds < yearWindow }.toLong()
        val versionPrompts = context.history.count { it.appMajorVersion == context.appMajorVersion }.toLong()
        val lastPrompt = context.history.maxOfOrNull { it.atSeconds }
        val daysSinceLast = lastPrompt?.let { (now - it) / Registry.SECONDS_PER_DAY }
        val hoursSinceCrash = context.lastCrashOrRescueAtSeconds?.let { (now - it) / Registry.SECONDS_PER_HOUR }

        val (verdict, reason) = judge(context, yearPrompts, versionPrompts, lastPrompt)
        return AppStoreReviewPromptDecision(
            verdict = verdict,
            reason = reason,
            yearPrompts = yearPrompts,
            versionPrompts = versionPrompts,
            daysSinceLast = daysSinceLast,
            hoursSinceCrash = hoursSinceCrash,
        )
    }

    private fun judge(
        context: AppStoreReviewPromptContext,
        yearPrompts: Long,
        versionPrompts: Long,
        lastPrompt: Long?,
    ): Pair<AppStoreReviewPromptVerdict, AppStoreReviewPromptReason> {
        val now = context.nowSeconds
        when (context.tutorial) {
            AppStoreReviewTutorialState.IN_PROGRESS ->
                return AppStoreReviewPromptVerdict.SUPPRESSED to AppStoreReviewPromptReason.TUTORIAL_INCOMPLETE
            AppStoreReviewTutorialState.SKIPPED ->
                if (context.arrivalsSinceTutorialSkip < Registry.TUTORIAL_SKIP_WARMUP_ARRIVALS) {
                    return AppStoreReviewPromptVerdict.SUPPRESSED to AppStoreReviewPromptReason.TUTORIAL_SKIP_WARMUP
                }
            AppStoreReviewTutorialState.COMPLETED -> Unit
        }
        val crash = context.lastCrashOrRescueAtSeconds
        if (crash != null && now - crash < Registry.RECENT_CRASH_WITHIN_HOURS * Registry.SECONDS_PER_HOUR) {
            return AppStoreReviewPromptVerdict.SUPPRESSED to AppStoreReviewPromptReason.RECENT_CRASH
        }
        if (context.activeDeadlockCount > 0) {
            return AppStoreReviewPromptVerdict.SUPPRESSED to AppStoreReviewPromptReason.ACTIVE_DEADLOCK
        }
        if (context.balanceBelowZero) {
            return AppStoreReviewPromptVerdict.SUPPRESSED to AppStoreReviewPromptReason.NEGATIVE_BALANCE
        }
        if (yearPrompts >= Registry.MAX_PROMPTS_PER_ROLLING_YEAR) {
            return AppStoreReviewPromptVerdict.BLOCKED to AppStoreReviewPromptReason.ROLLING_YEAR_QUOTA
        }
        if (versionPrompts >= Registry.MAX_PROMPTS_PER_APP_VERSION) {
            return AppStoreReviewPromptVerdict.BLOCKED to AppStoreReviewPromptReason.APP_VERSION_LIMIT
        }
        if (lastPrompt != null && now - lastPrompt < Registry.MIN_COOLDOWN_DAYS_BETWEEN_PROMPTS * Registry.SECONDS_PER_DAY) {
            return AppStoreReviewPromptVerdict.BLOCKED to AppStoreReviewPromptReason.COOLDOWN
        }
        if (context.playedMinutes < Registry.MIN_PLAY_MINUTES_BEFORE_PROMPT) {
            return AppStoreReviewPromptVerdict.NOT_YET to AppStoreReviewPromptReason.PLAY_TIME_BELOW_MINIMUM
        }
        val moment = context.moment
            ?: return AppStoreReviewPromptVerdict.NOT_YET to AppStoreReviewPromptReason.NO_POSITIVE_MOMENT
        if (!momentMeetsThreshold(moment)) {
            return AppStoreReviewPromptVerdict.NOT_YET to AppStoreReviewPromptReason.MOMENT_BELOW_THRESHOLD
        }
        return AppStoreReviewPromptVerdict.PROMPT to AppStoreReviewPromptReason.NONE
    }

    fun momentMeetsThreshold(moment: AppStoreReviewPositiveMoment): Boolean = when (moment.kind) {
        AppStoreReviewPositiveMomentKind.ON_TIME_BREAKTHROUGH -> moment.value >= Registry.ON_TIME_BREAKTHROUGH_PERMILLE
        AppStoreReviewPositiveMomentKind.REGION_MILESTONE -> moment.value >= Registry.REGION_MILESTONE_MINIMUM_TIER
        AppStoreReviewPositiveMomentKind.STABLE_NO_DEADLOCK -> moment.value >= Registry.STABLE_NO_DEADLOCK_SECONDS
    }

    private fun validate(context: AppStoreReviewPromptContext) {
        val now = context.nowSeconds
        if (now < 0) throw AppStoreReviewTelemetryError.InvalidContext("negativeNow")
        if (context.appMajorVersion < 1) throw AppStoreReviewTelemetryError.InvalidContext("appMajorVersion")
        for (record in context.history) {
            if (record.atSeconds < 0 || record.atSeconds > now) {
                throw AppStoreReviewTelemetryError.InvalidContext("historyOutsideClock")
            }
            if (record.appMajorVersion < 1) {
                throw AppStoreReviewTelemetryError.InvalidContext("appMajorVersion")
            }
        }
        val crash = context.lastCrashOrRescueAtSeconds
        if (crash != null && (crash < 0 || crash > now)) {
            throw AppStoreReviewTelemetryError.InvalidContext("crashOutsideClock")
        }
        if (context.arrivalsSinceTutorialSkip < 0 || context.activeDeadlockCount < 0 || context.playedMinutes < 0) {
            throw AppStoreReviewTelemetryError.InvalidContext("negativeCount")
        }
        val moment = context.moment
        if (moment != null && moment.value < 0) {
            throw AppStoreReviewTelemetryError.InvalidContext("negativeMoment")
        }
    }

    // The firewall

    /**
     * Null when the event may be queued; otherwise why the whole packet is
     * dropped. Personal data is looked for first, in every key and value, so it
     * is counted as such even when the field is also unlisted.
     */
    fun inspect(event: AppStoreReviewTelemetryEvent): AppStoreReviewTelemetryOutcome? {
        for (field in event.fields) {
            val rule = piiRule(field.key, field.value)
            if (rule != null) {
                return AppStoreReviewTelemetryOutcome.RejectedPII(displayKey(field.key), rule)
            }
        }
        if (event.fields.size > Registry.MAX_FIELDS_PER_EVENT) {
            return AppStoreReviewTelemetryOutcome.RejectedOversized
        }
        val eventRule = Registry.eventRule(event.name)
            ?: return AppStoreReviewTelemetryOutcome.RejectedUnlistedEvent
        val seen = HashSet<String>()
        for (field in event.fields) {
            val fieldRule = if (field.key in eventRule.fields) Registry.fieldRule(field.key) else null
            if (fieldRule == null) {
                return AppStoreReviewTelemetryOutcome.RejectedUnlistedField(displayKey(field.key))
            }
            if (!seen.add(field.key) || !isValid(field.value, fieldRule.rule)) {
                return AppStoreReviewTelemetryOutcome.RejectedInvalid(field.key)
            }
        }
        return null
    }

    /**
     * The first personal-data rule a field breaks, in [AppStoreReviewPIIRule]
     * order: the key, then patterns in the key, then patterns in the value.
     */
    fun piiRule(key: String, value: String): AppStoreReviewPIIRule? {
        val keyBytes = key.encodeToByteArray()
        val lowered = ByteArray(keyBytes.size) { index -> lowerASCII(keyBytes[index]) }
        val compact = ArrayList<Byte>(lowered.size)
        for (byte in lowered) {
            if (byte !in keySeparators) compact.add(byte)
        }
        if (compact in forbiddenCompactKeys) {
            return AppStoreReviewPIIRule.FORBIDDEN_KEY
        }
        val segments = splitBytes(lowered, omittingEmpty = true) { !isLowerAlphanumeric(it) }
        if (segments.any { it in forbiddenSegments }) {
            return AppStoreReviewPIIRule.FORBIDDEN_KEY
        }
        return patternRule(keyBytes) ?: patternRule(value.encodeToByteArray())
    }

    fun patternRule(bytes: ByteArray): AppStoreReviewPIIRule? {
        if (AT in bytes) return AppStoreReviewPIIRule.EMAIL_LIKE
        if (looksLikeIPv4(bytes)) return AppStoreReviewPIIRule.IPV4_LIKE
        if (looksLikeUUID(bytes)) return AppStoreReviewPIIRule.UUID_LIKE
        if (looksLikeCoordinate(bytes)) return AppStoreReviewPIIRule.COORDINATE_LIKE
        if (longestDigitRun(bytes) >= Registry.LONG_DIGIT_RUN_MINIMUM) return AppStoreReviewPIIRule.LONG_DIGIT_RUN
        return null
    }

    fun looksLikeIPv4(bytes: ByteArray): Boolean {
        val octets = Registry.IPV4_OCTETS.toInt()
        val tokens = splitBytes(bytes, omittingEmpty = true) { !isDigit(it) && it != DOT }
        for (token in tokens) {
            val parts = splitBytes(token, omittingEmpty = false) { it == DOT }
            if (parts.size < octets) continue
            for (start in 0..(parts.size - octets)) {
                var allOctets = true
                for (offset in 0 until octets) {
                    if (!isOctet(parts[start + offset])) {
                        allOctets = false
                        break
                    }
                }
                if (allOctets) return true
            }
        }
        return false
    }

    private fun isOctet(part: List<Byte>): Boolean {
        if (part.isEmpty() || part.size > Registry.IPV4_OCTET_MAX_DIGITS || !part.all(::isDigit)) return false
        return decimal(part) <= Registry.IPV4_OCTET_MAXIMUM
    }

    fun looksLikeUUID(bytes: ByteArray): Boolean {
        val uuidLength = Registry.UUID_LENGTH.toInt()
        if (bytes.size < uuidLength) return false
        for (start in 0..(bytes.size - uuidLength)) {
            var matches = true
            for (position in 0 until uuidLength) {
                val byte = bytes[start + position]
                if (if (position in uuidHyphenPositions) byte != HYPHEN else !isHex(byte)) {
                    matches = false
                    break
                }
            }
            if (matches) return true
        }
        return false
    }

    fun looksLikeCoordinate(bytes: ByteArray): Boolean {
        for (index in bytes.indices) {
            if (bytes[index] != DOT) continue
            val before = index > 0 && isDigit(bytes[index - 1])
            var after = 0L
            var cursor = index + 1
            while (cursor < bytes.size && isDigit(bytes[cursor])) {
                after += 1
                cursor += 1
            }
            if (before && after >= Registry.COORDINATE_FRACTION_DIGITS) return true
        }
        return false
    }

    fun longestDigitRun(bytes: ByteArray): Long {
        var longest = 0L
        var run = 0L
        for (byte in bytes) {
            run = if (isDigit(byte)) run + 1 else 0
            if (run > longest) longest = run
        }
        return longest
    }

    fun isValid(value: String, rule: AppStoreReviewTelemetryValueRule): Boolean {
        val bytes = value.encodeToByteArray()
        if (bytes.isEmpty() || bytes.size > Registry.MAX_VALUE_BYTES) return false
        return when (rule) {
            AppStoreReviewTelemetryValueRule.Slug ->
                isLowerLetter(bytes[0]) && bytes.all { isLowerAlphanumeric(it) || it == HYPHEN }
            is AppStoreReviewTelemetryValueRule.IntegerRange -> {
                if (!bytes.all(::isDigit) || bytes.size >= Registry.LONG_DIGIT_RUN_MINIMUM) return false
                if (bytes.size != 1 && bytes[0] == ZERO) return false
                val number = decimal(bytes)
                number >= rule.low && number <= rule.high
            }
            is AppStoreReviewTelemetryValueRule.OneOf -> value in rule.choices
            AppStoreReviewTelemetryValueRule.Version -> {
                val parts = splitBytes(bytes, omittingEmpty = false) { it == DOT }
                if (parts.size > Registry.VERSION_MAX_PARTS) return false
                parts.all { it.isNotEmpty() && it.size <= Registry.VERSION_PART_MAX_DIGITS && it.all(::isDigit) }
            }
        }
    }

    /** The key as the log may repeat it: plain lower-case keys only. */
    fun displayKey(key: String): String {
        val bytes = key.encodeToByteArray()
        val plain = bytes.isNotEmpty() && bytes.size <= Registry.MAX_PLAIN_KEY_BYTES &&
            bytes.all { isLowerAlphanumeric(it) || it == UNDERSCORE }
        return if (plain) key else "redacted"
    }

    /** The size an event counts against the daily byte cap: its name, and for each field the key, value and two separator bytes. */
    fun encodedBytes(event: AppStoreReviewTelemetryEvent): Long =
        event.name.encodeToByteArray().size.toLong() + event.fields.sumOf {
            it.key.encodeToByteArray().size.toLong() +
                it.value.encodeToByteArray().size.toLong() +
                Registry.FIELD_SEPARATOR_BYTES
        }

    // ASCII

    private const val AT: Byte = '@'.code.toByte()
    private const val DOT: Byte = '.'.code.toByte()
    private const val HYPHEN: Byte = '-'.code.toByte()
    private const val UNDERSCORE: Byte = '_'.code.toByte()
    private const val SPACE: Byte = ' '.code.toByte()
    private const val ZERO: Byte = '0'.code.toByte()
    private const val NINE: Byte = '9'.code.toByte()
    private const val UPPER_A: Byte = 'A'.code.toByte()
    private const val UPPER_F: Byte = 'F'.code.toByte()
    private const val UPPER_Z: Byte = 'Z'.code.toByte()
    private const val LOWER_A: Byte = 'a'.code.toByte()
    private const val LOWER_F: Byte = 'f'.code.toByte()
    private const val LOWER_Z: Byte = 'z'.code.toByte()

    private val keySeparators: Set<Byte> = setOf(UNDERSCORE, HYPHEN, DOT, SPACE)

    private val uuidHyphenPositions: Set<Int> = buildSet {
        var offset = 0
        for (length in Registry.uuidGroupLengths.dropLast(1)) {
            offset += length
            add(offset)
            offset += 1
        }
    }

    private val forbiddenCompactKeys: Set<List<Byte>> = Registry.forbiddenKeys.map { key ->
        key.encodeToByteArray().map(::lowerASCII).filter { it !in keySeparators }
    }.toSet()

    private val forbiddenSegments: Set<List<Byte>> = Registry.forbiddenKeySegments.map { segment ->
        segment.encodeToByteArray().toList()
    }.toSet()

    private fun lowerASCII(byte: Byte): Byte =
        if (byte in UPPER_A..UPPER_Z) (byte - UPPER_A + LOWER_A).toByte() else byte

    private fun isDigit(byte: Byte): Boolean = byte in ZERO..NINE

    private fun isLowerLetter(byte: Byte): Boolean = byte in LOWER_A..LOWER_Z

    private fun isLowerAlphanumeric(byte: Byte): Boolean = isDigit(byte) || isLowerLetter(byte)

    private fun isHex(byte: Byte): Boolean =
        isDigit(byte) || byte in LOWER_A..LOWER_F || byte in UPPER_A..UPPER_F

    private fun decimal(digits: List<Byte>): Long =
        digits.fold(0L) { acc, byte -> acc * 10L + (byte - ZERO).toLong() }

    private fun decimal(digits: ByteArray): Long {
        var value = 0L
        for (byte in digits) value = value * 10L + (byte - ZERO).toLong()
        return value
    }

    private inline fun splitBytes(bytes: ByteArray, omittingEmpty: Boolean, isSeparator: (Byte) -> Boolean): List<List<Byte>> {
        val result = ArrayList<List<Byte>>()
        var current = ArrayList<Byte>()
        for (byte in bytes) {
            if (isSeparator(byte)) {
                if (!omittingEmpty || current.isNotEmpty()) {
                    result.add(current)
                    current = ArrayList()
                }
            } else {
                current.add(byte)
            }
        }
        if (!omittingEmpty || current.isNotEmpty()) {
            result.add(current)
        }
        return result
    }

    private inline fun splitBytes(bytes: List<Byte>, omittingEmpty: Boolean, isSeparator: (Byte) -> Boolean): List<List<Byte>> {
        val result = ArrayList<List<Byte>>()
        var current = ArrayList<Byte>()
        for (byte in bytes) {
            if (isSeparator(byte)) {
                if (!omittingEmpty || current.isNotEmpty()) {
                    result.add(current)
                    current = ArrayList()
                }
            } else {
                current.add(byte)
            }
        }
        if (!omittingEmpty || current.isNotEmpty()) {
            result.add(current)
        }
        return result
    }

    // Scripts

    private val consentActions: Map<String, AppStoreReviewTelemetryConsentAction> = mapOf(
        "notice" to AppStoreReviewTelemetryConsentAction.PRESENT_NOTICE,
        "accept" to AppStoreReviewTelemetryConsentAction.ACCEPT,
        "decline" to AppStoreReviewTelemetryConsentAction.DECLINE,
        "revoke" to AppStoreReviewTelemetryConsentAction.REVOKE,
    )

    /** Runs a reference script (see [AppStoreReviewTelemetryReferenceCase]). */
    fun runScript(script: String): AppStoreReviewTelemetryQueue {
        val queue = AppStoreReviewTelemetryQueue()
        var clock = 0L
        for (step in script.split(';')) {
            val tokens = step.split(' ')
            val op = tokens[0]
            when (op) {
                "notice", "accept", "decline", "revoke" -> {
                    val action = consentActions[op]
                    if (tokens.size != 1 || action == null) {
                        throw AppStoreReviewTelemetryError.InvalidScript(step)
                    }
                    queue.apply(action)
                }
                "flush" -> {
                    if (tokens.size != 1) throw AppStoreReviewTelemetryError.InvalidScript(step)
                    queue.flush()
                }
                "clock" -> {
                    val seconds = if (tokens.size == 2) tokens[1].toLongOrNull() else null
                    if (seconds == null || seconds < 0) throw AppStoreReviewTelemetryError.InvalidScript(step)
                    clock = seconds
                }
                else -> {
                    val (repeats, event) = parseSend(tokens, step)
                    repeat(repeats) {
                        queue.submit(event, atSeconds = clock)
                    }
                }
            }
        }
        return queue
    }

    private fun parseSend(tokens: List<String>, step: String): Pair<Int, AppStoreReviewTelemetryEvent> {
        val op = tokens[0]
        val repeats = when {
            op == "send" -> 1
            op.startsWith("send*") -> {
                val count = op.removePrefix("send*").toIntOrNull()
                if (count == null || count < 1) throw AppStoreReviewTelemetryError.InvalidScript(step)
                count
            }
            else -> throw AppStoreReviewTelemetryError.InvalidScript(step)
        }
        if (tokens.size < 2 || tokens[1].isEmpty()) throw AppStoreReviewTelemetryError.InvalidScript(step)
        val fields = ArrayList<AppStoreReviewTelemetryField>()
        for (token in tokens.drop(2)) {
            val equals = token.indexOf('=')
            if (equals <= 0) throw AppStoreReviewTelemetryError.InvalidScript(step)
            fields.add(AppStoreReviewTelemetryField(token.substring(0, equals), token.substring(equals + 1)))
        }
        return repeats to AppStoreReviewTelemetryEvent(tokens[1], fields)
    }

    // The 16 reference lines

    fun promptLine(reference: AppStoreReviewPromptReferenceCase): String {
        val context = reference.context
        val decision = evaluatePrompt(context)
        val moment = context.moment?.let { "${it.kind.rawValue}:${it.value}" } ?: "none"
        return listOf(
            reference.id,
            "verdict=${decision.verdict.rawValue}",
            "reason=${decision.reason.rawValue}",
            "tutorial=${context.tutorial.rawValue}",
            "arrivals=${context.arrivalsSinceTutorialSkip}",
            "crashHours=${decision.hoursSinceCrash?.toString() ?: "none"}",
            "deadlocks=${context.activeDeadlockCount}",
            "negative=${context.balanceBelowZero}",
            "yearPrompts=${decision.yearPrompts}",
            "versionPrompts=${decision.versionPrompts}",
            "daysSinceLast=${decision.daysSinceLast?.toString() ?: "none"}",
            "minutes=${context.playedMinutes}",
            "moment=$moment",
        ).joinToString(" ")
    }

    fun telemetryLine(reference: AppStoreReviewTelemetryReferenceCase): String {
        val queue = runScript(reference.script)
        return listOf(
            reference.id,
            "consent=${queue.consent.rawValue}",
            "notice=${queue.noticeShown}",
            "queued=${queue.pending.size}",
            "transmitted=${queue.transmitted}",
            "transmittedBytes=${queue.transmittedBytes}",
            "batches=${queue.batches}",
            "droppedNoConsent=${queue.droppedNoConsent}",
            "rejectedPII=${queue.rejectedPII}",
            "rejectedUnlisted=${queue.rejectedUnlisted}",
            "rejectedInvalid=${queue.rejectedInvalid}",
            "droppedCap=${queue.droppedCap}",
            "purged=${queue.purged}",
            "last=${queue.lastOutcome?.text ?: "none"}",
        ).joinToString(" ")
    }

    /** The 16 lines, prompt cases first, recomputed. */
    fun referenceLines(): List<String> =
        Registry.promptCases.map(::promptLine) + Registry.telemetryCases.map(::telemetryLine)

    /** The 16 lines as the registry writes them. */
    fun expectedReferenceLines(): List<String> =
        Registry.promptCases.map { "${it.id} ${it.expected}" } + Registry.telemetryCases.map { "${it.id} ${it.expected}" }

    /**
     * Everything the registry must agree with: each constant's table value
     * against its const val, the whitelist against the forbidden keys, the
     * scenarios against the cases, and the 16 recomputed lines.
     */
    fun selfCheckProblems(): List<String> {
        val problems = ArrayList<String>()
        for (constant in Registry.constants) {
            val live = liveValues[constant.id]
            if (live == null) {
                problems.add("constant ${constant.id} has no static let")
                continue
            }
            if (live != constant.value) {
                problems.add("constant ${constant.id}: table ${constant.value}, static let $live")
            }
        }
        if (Registry.constants.map { it.id }.toSet().size != Registry.constants.size) {
            problems.add("duplicate constant")
        }
        if (liveValues.keys != Registry.constants.map { it.id }.toSet()) {
            problems.add("constants table and static lets differ")
        }
        for (rule in Registry.fieldRules) {
            if (piiRule(rule.key, "") != null) {
                problems.add("whitelisted field ${rule.key} is a forbidden key")
            }
        }
        for (rule in Registry.eventRules) {
            for (key in rule.fields) {
                if (Registry.fieldRule(key) == null) {
                    problems.add("event ${rule.name} lists unknown field $key")
                }
            }
        }
        val caseIDs = Registry.referenceCaseIDs
        if (caseIDs.toSet().size != caseIDs.size) problems.add("duplicate reference case")
        val covered = Registry.scenarios.flatMap { it.caseIDs }.toSet()
        for (id in caseIDs) {
            if (id !in covered) problems.add("case $id belongs to no scenario")
        }
        for (id in covered) {
            if (id !in caseIDs) problems.add("scenario cites unknown case $id")
        }
        try {
            val lines = referenceLines()
            for ((line, expected) in lines.zip(expectedReferenceLines())) {
                if (line != expected) problems.add("expected $expected got $line")
            }
        } catch (error: Exception) {
            problems.add("reference cases failed: $error")
        }
        return problems
    }

    private val liveValues: Map<String, Long> = mapOf(
        "secondsPerHour" to Registry.SECONDS_PER_HOUR,
        "secondsPerDay" to Registry.SECONDS_PER_DAY,
        "rollingYearDays" to Registry.ROLLING_YEAR_DAYS,
        "maxPromptsPerRollingYear" to Registry.MAX_PROMPTS_PER_ROLLING_YEAR,
        "maxPromptsPerAppVersion" to Registry.MAX_PROMPTS_PER_APP_VERSION,
        "minCooldownDaysBetweenPrompts" to Registry.MIN_COOLDOWN_DAYS_BETWEEN_PROMPTS,
        "recentCrashWithinHours" to Registry.RECENT_CRASH_WITHIN_HOURS,
        "tutorialSkipWarmupArrivals" to Registry.TUTORIAL_SKIP_WARMUP_ARRIVALS,
        "minPlayMinutesBeforePrompt" to Registry.MIN_PLAY_MINUTES_BEFORE_PROMPT,
        "onTimeBreakthroughPermille" to Registry.ON_TIME_BREAKTHROUGH_PERMILLE,
        "regionMilestoneMinimumTier" to Registry.REGION_MILESTONE_MINIMUM_TIER,
        "stableNoDeadlockSeconds" to Registry.STABLE_NO_DEADLOCK_SECONDS,
        "telemetryBatchSize" to Registry.TELEMETRY_BATCH_SIZE,
        "maxEventsPerDay" to Registry.MAX_EVENTS_PER_DAY,
        "maxBytesPerDay" to Registry.MAX_BYTES_PER_DAY,
        "maxFieldsPerEvent" to Registry.MAX_FIELDS_PER_EVENT,
        "maxValueBytes" to Registry.MAX_VALUE_BYTES,
        "maxPlainKeyBytes" to Registry.MAX_PLAIN_KEY_BYTES,
        "fieldSeparatorBytes" to Registry.FIELD_SEPARATOR_BYTES,
        "versionMaxParts" to Registry.VERSION_MAX_PARTS,
        "versionPartMaxDigits" to Registry.VERSION_PART_MAX_DIGITS,
        "ipv4Octets" to Registry.IPV4_OCTETS,
        "ipv4OctetMaximum" to Registry.IPV4_OCTET_MAXIMUM,
        "ipv4OctetMaxDigits" to Registry.IPV4_OCTET_MAX_DIGITS,
        "uuidLength" to Registry.UUID_LENGTH,
        "coordinateFractionDigits" to Registry.COORDINATE_FRACTION_DIGITS,
        "longDigitRunMinimum" to Registry.LONG_DIGIT_RUN_MINIMUM,
    )
}

/**
 * Pure Kotlin JSON codec for [AppStoreReviewTelemetryQueue] and
 * [AppStoreReviewTelemetryOutcome], reusing [MiniJson].
 */
object AppStoreReviewTelemetryCodec {
    fun encodeOutcome(outcome: AppStoreReviewTelemetryOutcome): String = buildString {
        append('{')
        when (outcome) {
            AppStoreReviewTelemetryOutcome.Queued -> append("\"kind\":\"queued\"")
            AppStoreReviewTelemetryOutcome.DroppedNoConsent -> append("\"kind\":\"droppedNoConsent\"")
            is AppStoreReviewTelemetryOutcome.RejectedPII -> {
                append("\"kind\":\"rejectedPII\",\"key\":")
                appendJsonString(outcome.key)
                append(",\"rule\":")
                appendJsonString(outcome.rule.rawValue)
            }
            AppStoreReviewTelemetryOutcome.RejectedUnlistedEvent -> append("\"kind\":\"rejectedUnlistedEvent\"")
            is AppStoreReviewTelemetryOutcome.RejectedUnlistedField -> {
                append("\"kind\":\"rejectedUnlistedField\",\"key\":")
                appendJsonString(outcome.key)
            }
            is AppStoreReviewTelemetryOutcome.RejectedInvalid -> {
                append("\"kind\":\"rejectedInvalid\",\"key\":")
                appendJsonString(outcome.key)
            }
            AppStoreReviewTelemetryOutcome.RejectedOversized -> append("\"kind\":\"rejectedOversized\"")
            AppStoreReviewTelemetryOutcome.DroppedDailyEventCap -> append("\"kind\":\"droppedDailyEventCap\"")
            AppStoreReviewTelemetryOutcome.DroppedDailyByteCap -> append("\"kind\":\"droppedDailyByteCap\"")
        }
        append('}')
    }

    fun decodeOutcome(text: String): AppStoreReviewTelemetryOutcome? =
        decodeOutcomeObject(MiniJson.parseObject(text) ?: return null)

    fun encodeQueue(queue: AppStoreReviewTelemetryQueue): String = buildString {
        append("{\"consent\":")
        appendJsonString(queue.consent.rawValue)
        append(",\"noticeShown\":").append(queue.noticeShown)
        append(",\"pending\":[")
        queue.pending.forEachIndexed { index, item ->
            if (index > 0) append(',')
            append("{\"bytes\":").append(item.bytes)
            append(",\"event\":{\"name\":")
            appendJsonString(item.event.name)
            append(",\"fields\":[")
            item.event.fields.forEachIndexed { fieldIndex, field ->
                if (fieldIndex > 0) append(',')
                append("{\"key\":")
                appendJsonString(field.key)
                append(",\"value\":")
                appendJsonString(field.value)
                append('}')
            }
            append("]}}")
        }
        append(']')
        append(",\"transmitted\":").append(queue.transmitted)
        append(",\"transmittedBytes\":").append(queue.transmittedBytes)
        append(",\"batches\":").append(queue.batches)
        append(",\"droppedNoConsent\":").append(queue.droppedNoConsent)
        append(",\"rejectedPII\":").append(queue.rejectedPII)
        append(",\"rejectedUnlisted\":").append(queue.rejectedUnlisted)
        append(",\"rejectedInvalid\":").append(queue.rejectedInvalid)
        append(",\"droppedCap\":").append(queue.droppedCap)
        append(",\"purged\":").append(queue.purged)
        append(",\"dayIndex\":").append(queue.dayIndex)
        append(",\"dailyEvents\":").append(queue.dailyEvents)
        append(",\"dailyBytes\":").append(queue.dailyBytes)
        append(",\"lastOutcome\":")
        val last = queue.lastOutcome
        if (last == null) append("null") else append(encodeOutcome(last))
        append('}')
    }

    fun decodeQueue(text: String): AppStoreReviewTelemetryQueue? {
        val root = MiniJson.parseObject(text) ?: return null
        val consent = root.string("consent")?.let(AppStoreReviewTelemetryConsentState::fromRaw) ?: return null
        val noticeShown = root.bool("noticeShown") ?: return null
        val pendingObjects = root.objects("pending") ?: return null
        val pending = ArrayList<AppStoreReviewTelemetryQueue.QueuedEvent>(pendingObjects.size)
        for (item in pendingObjects) {
            val bytes = item.long("bytes") ?: return null
            val eventObj = item.obj("event") ?: return null
            val name = eventObj.string("name") ?: return null
            val fieldObjects = eventObj.objects("fields") ?: return null
            val fields = ArrayList<AppStoreReviewTelemetryField>(fieldObjects.size)
            for (fieldObj in fieldObjects) {
                val key = fieldObj.string("key") ?: return null
                val value = fieldObj.string("value") ?: return null
                fields.add(AppStoreReviewTelemetryField(key, value))
            }
            pending.add(AppStoreReviewTelemetryQueue.QueuedEvent(AppStoreReviewTelemetryEvent(name, fields), bytes))
        }
        val transmitted = root.long("transmitted") ?: return null
        val transmittedBytes = root.long("transmittedBytes") ?: return null
        val batches = root.long("batches") ?: return null
        val droppedNoConsent = root.long("droppedNoConsent") ?: return null
        val rejectedPII = root.long("rejectedPII") ?: return null
        val rejectedUnlisted = root.long("rejectedUnlisted") ?: return null
        val rejectedInvalid = root.long("rejectedInvalid") ?: return null
        val droppedCap = root.long("droppedCap") ?: return null
        val purged = root.long("purged") ?: return null
        val dayIndex = when (val rawDay = root.members["dayIndex"]) {
            null, JsonValue.Null -> null
            is JsonValue.Number -> rawDay.value
            else -> return null
        }
        val dailyEvents = root.long("dailyEvents") ?: return null
        val dailyBytes = root.long("dailyBytes") ?: return null
        val lastOutcome = when (val rawLast = root.members["lastOutcome"]) {
            null, JsonValue.Null -> null
            is JsonValue.Object -> decodeOutcomeObject(rawLast) ?: return null
            else -> return null
        }
        return AppStoreReviewTelemetryQueue(
            consent = consent,
            noticeShown = noticeShown,
            pending = pending,
            transmitted = transmitted,
            transmittedBytes = transmittedBytes,
            batches = batches,
            droppedNoConsent = droppedNoConsent,
            rejectedPII = rejectedPII,
            rejectedUnlisted = rejectedUnlisted,
            rejectedInvalid = rejectedInvalid,
            droppedCap = droppedCap,
            purged = purged,
            dayIndex = dayIndex,
            dailyEvents = dailyEvents,
            dailyBytes = dailyBytes,
            lastOutcome = lastOutcome,
        )
    }

    private fun decodeOutcomeObject(obj: JsonValue.Object): AppStoreReviewTelemetryOutcome? = when (obj.string("kind")) {
        "queued" -> AppStoreReviewTelemetryOutcome.Queued
        "droppedNoConsent" -> AppStoreReviewTelemetryOutcome.DroppedNoConsent
        "rejectedPII" -> {
            val key = obj.string("key") ?: return null
            val rule = obj.string("rule")?.let(AppStoreReviewPIIRule::fromRaw) ?: return null
            AppStoreReviewTelemetryOutcome.RejectedPII(key, rule)
        }
        "rejectedUnlistedEvent" -> AppStoreReviewTelemetryOutcome.RejectedUnlistedEvent
        "rejectedUnlistedField" -> AppStoreReviewTelemetryOutcome.RejectedUnlistedField(obj.string("key") ?: return null)
        "rejectedInvalid" -> AppStoreReviewTelemetryOutcome.RejectedInvalid(obj.string("key") ?: return null)
        "rejectedOversized" -> AppStoreReviewTelemetryOutcome.RejectedOversized
        "droppedDailyEventCap" -> AppStoreReviewTelemetryOutcome.DroppedDailyEventCap
        "droppedDailyByteCap" -> AppStoreReviewTelemetryOutcome.DroppedDailyByteCap
        else -> null
    }

    private fun StringBuilder.appendJsonString(value: String) {
        append('"')
        for (ch in value) {
            when (ch) {
                '"' -> append("\\\"")
                '\\' -> append("\\\\")
                '\b' -> append("\\b")
                '\u000C' -> append("\\f")
                '\n' -> append("\\n")
                '\r' -> append("\\r")
                '\t' -> append("\\t")
                else -> if (ch < ' ') {
                    append("\\u").append(ch.code.toString(16).padStart(4, '0'))
                } else {
                    append(ch)
                }
            }
        }
        append('"')
    }
}
