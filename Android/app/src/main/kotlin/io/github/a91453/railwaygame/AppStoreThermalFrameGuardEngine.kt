package io.github.a91453.railwaygame

// Decision 2128: the Android copy of iOS decision 1520,
// `Sources/GamePresentation/AppStoreThermalFrameGuardEngine.swift`: the rules
// over [AppStoreThermalFrameGuardRegistry]'s tables. Whole numbers only: frame
// times in microseconds, memory in MiB, time in seconds, shares in thousandths;
// a share is compared by cross-multiplying, never divided first, so no rounding
// decides a grade. The same inputs always give the same output.
//
// Where Swift stops on an integer overflow, `Math.multiplyExact` throws here
// instead of wrapping round to a wrong grade.

// region Zero-PII diagnostics

/** One refused entry of a diagnostics export. */
data class ThermalFramePrivacyViolation(val key: String, val reason: ThermalFramePrivacyReason)

/** Whether a diagnostics export may be written. */
sealed interface ThermalFramePrivacyVerdict {
    data class Accepted(val fieldCount: Int) : ThermalFramePrivacyVerdict

    /** Every refused entry, in the order they came; [keys] names each refused key once. */
    data class RejectedPrivacyViolation(
        val keys: List<String>,
        val violations: List<ThermalFramePrivacyViolation>,
    ) : ThermalFramePrivacyVerdict

    val isAccepted: Boolean get() = this is Accepted
}

// endregion
// region Frame grading

/** A window of frame times, graded against a refresh target. */
data class ThermalFrameWindowGrade(
    val refresh: ThermalFrameRefreshTarget,
    val budgetUs: Long,
    val count: Int,
    val p50Us: Long,
    val p95Us: Long,
    val maxUs: Long,
    /** P95 against the budget, rounded down (for reading only: the grade itself compares exactly). */
    val p95Permille: Long,
    /** Frames of at least [AppStoreThermalFrameGuardRegistry.HITCH_FRAME_US]. */
    val hitches: Int,
    /** Frames of at least [AppStoreThermalFrameGuardRegistry.HANG_FRAME_US]. */
    val hangs: Int,
    val smoothness: ThermalFrameSmoothness,
)

/** Why a window was not graded; prints as Swift prints the case. */
sealed interface ThermalFrameGradeError {
    data object NoSamples : ThermalFrameGradeError {
        override fun toString(): String = "noSamples"
    }

    data class SampleOutOfRange(val index: Int, val us: Long) : ThermalFrameGradeError {
        override fun toString(): String = "sampleOutOfRange(index: $index, us: $us)"
    }
}

/** Swift's `Result<ThermalFrameWindowGrade, ThermalFrameGradeError>`. */
sealed interface ThermalFrameGradeResult {
    data class Success(val grade: ThermalFrameWindowGrade) : ThermalFrameGradeResult

    data class Failure(val error: ThermalFrameGradeError) : ThermalFrameGradeResult
}

/** A sliding window of the newest [AppStoreThermalFrameGuardRegistry.WINDOW_CAPACITY] frame times; not thread-safe. */
class ThermalFrameWindow {
    private val samples = ArrayDeque<Long>()

    /** A copy, oldest first. */
    val samplesUs: List<Long> get() = samples.toList()

    fun append(us: Long) {
        samples.addLast(us)
        while (samples.size > AppStoreThermalFrameGuardRegistry.WINDOW_CAPACITY) samples.removeFirst()
    }

    override fun equals(other: Any?): Boolean = other is ThermalFrameWindow && samplesUs == other.samplesUs

    override fun hashCode(): Int = samplesUs.hashCode()

    override fun toString(): String = "ThermalFrameWindow(samplesUs=$samplesUs)"
}

// endregion
// region Protection ladder

/** What the ladder did on one reading. */
enum class ThermalFrameGuardAction(val rawValue: String) {
    /** At full quality, nothing asks for protection. */
    STEADY("steady"),

    /** Stepped down to the tier asked for, on this very reading. */
    ESCALATED("escalated"),

    /** Something still asks for care: protection stays, the cooldown restarts. */
    HELD("held"),

    /** Calm, but not yet for [AppStoreThermalFrameGuardRegistry.RECOVERY_COOLDOWN_SEC]. */
    COOLING("cooling"),

    /** Calm for the whole cooldown: one tier back up. */
    RECOVERED("recovered"),
}

data class ThermalFrameGuardDecision(
    val tier: QualityProtectionTier,
    val requiredTier: QualityProtectionTier,
    val action: ThermalFrameGuardAction,
    /** Seconds still to wait, while [ThermalFrameGuardAction.COOLING]. */
    val remainingSec: Long?,
)

/** Why a reading was refused; prints as Swift prints the case. */
sealed interface ThermalFrameGuardError {
    data class NegativeTime(val sec: Long) : ThermalFrameGuardError {
        override fun toString(): String = "negativeTime(sec: $sec)"
    }

    data class TimeWentBackwards(val previous: Long, val sec: Long) : ThermalFrameGuardError {
        override fun toString(): String = "timeWentBackwards(previous: $previous, sec: $sec)"
    }

    data class NegativeMemory(val miB: Long) : ThermalFrameGuardError {
        override fun toString(): String = "negativeMemory(miB: $miB)"
    }

    data class HitchesOutOfRange(val count: Int) : ThermalFrameGuardError {
        override fun toString(): String = "hitchesOutOfRange(count: $count)"
    }
}

/** Swift's `Result<ThermalFrameGuardDecision, ThermalFrameGuardError>`. */
sealed interface ThermalFrameGuardStepResult {
    data class Success(val decision: ThermalFrameGuardDecision) : ThermalFrameGuardStepResult

    data class Failure(val error: ThermalFrameGuardError) : ThermalFrameGuardStepResult
}

/**
 * The ladder's state between readings. [AppStoreThermalFrameGuardEngine.step]
 * changes it in place, as Swift's `inout` does; keep a `copy()` to compare.
 */
data class ThermalFrameGuardState(
    val device: ThermalFrameDeviceClass,
    var tier: QualityProtectionTier = QualityProtectionTier.TIER0_FULL,
    /** When the current calm began, while protection is on. */
    var calmSinceSec: Long? = null,
    var lastSec: Long? = null,
)

// endregion

/** The deterministic engine (iOS `AppStoreThermalFrameGuardEngine`). */
object AppStoreThermalFrameGuardEngine {
    // region Zero-PII payload guard

    /**
     * Placeholder substituted for redacted sensitive tokens in exported
     * diagnostic reports (decision 2557).
     */
    const val REDACTION_PLACEHOLDER = "[REDACTED]"

    /**
     * Accepts an export only when every key is on the whitelist, every value is
     * one its field allows, no key comes twice, and neither key nor value looks
     * like an email, an IP address, a device identifier, a file path or a
     * precise coordinate.
     */
    fun validateDiagnosticPayload(entries: List<ThermalFrameDiagnosticEntry>): ThermalFramePrivacyVerdict {
        val seen = HashSet<String>()
        val keys = LinkedHashSet<String>()
        val violations = ArrayList<ThermalFramePrivacyViolation>()
        for (entry in entries) {
            violation(entry, seen)?.let { reason ->
                violations.add(ThermalFramePrivacyViolation(entry.key, reason))
                keys.add(entry.key)
            }
            seen.add(entry.key)
        }
        if (violations.isEmpty()) return ThermalFramePrivacyVerdict.Accepted(entries.size)
        return ThermalFramePrivacyVerdict.RejectedPrivacyViolation(keys.toList(), violations)
    }

    fun violation(entry: ThermalFrameDiagnosticEntry, seen: Set<String>): ThermalFramePrivacyReason? {
        (sensitivePattern(entry.key) ?: sensitivePattern(entry.value))?.let { return it }
        val field = AppStoreThermalFrameGuardRegistry.field(entry.key) ?: return ThermalFramePrivacyReason.UNLISTED_KEY
        if (!allows(field, entry.value)) return ThermalFramePrivacyReason.INVALID_VALUE
        if (entry.key in seen) return ThermalFramePrivacyReason.DUPLICATE_KEY
        return null
    }

    /**
     * The first sensitive pattern, in the registry's order, that [text] shows.
     * Every test reads UTF-16 units one by one, never user-visible characters,
     * so a combining mark after an `@`, a slash or a digit hides nothing.
     */
    fun sensitivePattern(text: String): ThermalFramePrivacyReason? {
        val pieces = tokens(text)
        return AppStoreThermalFrameGuardRegistry.sensitivePatternOrder.firstOrNull { reason ->
            when (reason) {
                ThermalFramePrivacyReason.EMAIL -> '@' in text
                ThermalFramePrivacyReason.IP_ADDRESS -> pieces.any { isIPv4(it) || isIPv6(it) }
                ThermalFramePrivacyReason.DEVICE_IDENTIFIER -> pieces.any(::isDeviceIdentifier)
                ThermalFramePrivacyReason.ABSOLUTE_PATH -> pieces.any(::isAbsolutePath)
                ThermalFramePrivacyReason.PRECISE_COORDINATE -> pieces.any(::isPreciseCoordinate)
                ThermalFramePrivacyReason.UNLISTED_KEY,
                ThermalFramePrivacyReason.INVALID_VALUE,
                ThermalFramePrivacyReason.DUPLICATE_KEY,
                -> false
            }
        }
    }

    /**
     * Decision 2557: scrubs sensitive tokens (absolute file paths such as
     * `/private/var/...` or `file:///...`, email addresses, IPv4/IPv6
     * addresses, device UUIDs, bearer/API tokens and precise coordinates) out
     * of exported diagnostic report text while leaving technical diagnostics
     * (versions, frame timings, clock timestamps and crash stack dSYM UUIDs)
     * intact. Deterministic and idempotent.
     *
     * Decision 2580: a path with spaces in it goes whole ([spacedPathEnd]).
     */
    fun sanitizeDiagnosticPayload(text: String): String {
        if (text.isEmpty()) return text
        val output = StringBuilder(text.length)
        val current = StringBuilder()
        var previousToken = ""
        var priorToken = ""
        val lastSeparator = StringBuilder()
        var redactNextValue = false

        fun flushToken() {
            if (current.isEmpty()) return
            val token = current.toString()
            current.setLength(0)
            val separatorText = lastSeparator.toString()
            lastSeparator.setLength(0)
            val isCrashFrameUUID = isHexAddress(priorToken) && isHexOffset(previousToken) && isUUIDToken(token)
            val sanitized: String
            if (redactNextValue) {
                if (isBearerKeyword(token)) {
                    sanitized = token
                    redactNextValue = true
                } else if (token == "REDACTED" && separatorText.lastOrNull() == '[') {
                    sanitized = token
                    redactNextValue = false
                } else {
                    sanitized = REDACTION_PLACEHOLDER
                    redactNextValue = false
                }
            } else {
                sanitized = sanitizeToken(token, preserveDSYMUUID = isCrashFrameUUID)
                if (isBearerKeyword(token) || isSensitiveHeaderPrefix(token)) {
                    redactNextValue = true
                }
            }
            output.append(sanitized)
            priorToken = previousToken
            previousToken = token
        }

        var index = 0
        while (index < text.length) {
            val char = text[index]
            if (isSanitizeSeparator(char)) {
                if (current.isNotEmpty()) {
                    val pendingKey = current.toString()
                    flushToken()
                    val pathEnd = spacedPathEnd(text, index - pendingKey.length, index)
                    if (pathEnd > index) {
                        index = pathEnd
                        continue
                    }
                    if (char == '=' && isSensitiveKeyName(pendingKey)) {
                        redactNextValue = true
                    }
                }
                if (char == '\n' || char == '\r' || char == ';' || char == ',') {
                    redactNextValue = false
                }
                output.append(char)
                lastSeparator.append(char)
            } else {
                current.append(char)
            }
            index++
        }
        flushToken()
        return output.toString()
    }

    /**
     * Most words after a path's last separator that may belong to its file's
     * name (`My Folder/night train 2.json`).
     */
    private const val SPACED_FILE_NAME_WORDS = 6

    /**
     * Decision 2580: where the path that begins with the token at
     * [start] until [end] ends, [end] when that token is no path or holds all
     * of it. Between two quotation marks everything is the path. Otherwise a
     * space belongs to it where a later word of the same stretch of text
     * still has a path separator, or ends a file's name; any other
     * separator, another path or address, or a word ending in a colon
     * (`pack.json: not found`) ends it. Where a word may be either the
     * path's or the report's it goes: hiding too much is the safe side.
     */
    private fun spacedPathEnd(text: String, start: Int, end: Int): Int {
        if (!startsPath(text.substring(start, end))) return end
        if (start > 0 && (text[start - 1] == '"' || text[start - 1] == '\'')) {
            var at = end
            while (at < text.length && text[at] != '\n' && text[at] != '\r') {
                // An apostrophe inside a name has a letter after it.
                if (text[at] == text[start - 1] && (at + 1 == text.length || !isASCIIAlphanumeric(text[at + 1]))) return at
                at++
            }
        }
        if (text[end - 1] == ':') return end
        var pathEnd = end
        var namesFile = endsInFileName(text.substring(start, end))
        var wordsSince = 0
        var at = end
        while (at < text.length && text[at] == ' ') {
            var from = at
            while (from < text.length && text[from] == ' ') from++
            var to = from
            while (to < text.length && !isSanitizeSeparator(text[to])) to++
            val next = text.substring(from, to)
            if (next.isEmpty() || startsPath(next) || "://" in next) break
            if ('/' in next || '\\' in next) {
                pathEnd = to
                namesFile = endsInFileName(next)
                wordsSince = 0
            } else if (!namesFile) {
                wordsSince++
                if (wordsSince <= SPACED_FILE_NAME_WORDS && endsInFileName(next)) {
                    pathEnd = to
                    namesFile = true
                }
            }
            if (text[to - 1] == ':') break
            at = to
        }
        return pathEnd
    }

    private fun isASCIIAlphanumeric(char: Char): Boolean = isLetter(char) || isDigit(char)

    /** Whether [token] is an absolute path, or a key with one (`path:/var/x`). */
    private fun startsPath(token: String): Boolean {
        if (isAbsolutePath(token)) return true
        val colon = token.indexOf(':')
        return !isHTTPURL(token) && colon >= 0 && isAbsolutePath(token.substring(colon + 1))
    }

    /**
     * Whether [token] ends as a file's name does: a point, then 1 to 8 ASCII
     * letters and digits, a letter among them (so `1.0.0` does not). A full
     * stop or a colon after it is the sentence's.
     */
    private fun endsInFileName(token: String): Boolean {
        val name = token.trimEnd('.', ':')
        val point = name.lastIndexOf('.')
        if (point < 0) return false
        val suffix = name.substring(point + 1)
        return suffix.length <= 8 && suffix.all(::isASCIIAlphanumeric) && suffix.any(::isLetter)
    }

    private val extraSanitizeSeparators: Set<Char> = setOf(
        '\uFF1A', '\uFF0C', '\u3002', '\u3001', '\uFF08', '\uFF09',
        '\uFF1B', '\u300C', '\u300D', '\u300E', '\u300F',
    )

    private fun isSanitizeSeparator(char: Char): Boolean =
        char in AppStoreThermalFrameGuardRegistry.tokenSeparators || char in extraSanitizeSeparators

    private fun sanitizeToken(token: String, preserveDSYMUUID: Boolean): String {
        if (token == REDACTION_PLACEHOLDER) return token
        if (isAbsolutePath(token)) return REDACTION_PLACEHOLDER
        if (isClockTimestamp(token)) return token
        if (isHTTPURL(token)) {
            return if (isSensitiveURL(token)) REDACTION_PLACEHOLDER else token
        }
        if (isSensitiveTokenValue(token, preserveDSYMUUID = preserveDSYMUUID)) {
            return REDACTION_PLACEHOLDER
        }
        // Handle `key:value` pairs such as `path:/private/var/...`, `email:a@b.c`,
        // `token:abc123`, or `192.168.1.20:8080` without breaking IPv6 or URLs.
        val colonIndex = token.indexOf(':')
        if (colonIndex >= 0) {
            val prefix = token.substring(0, colonIndex)
            val suffix = token.substring(colonIndex + 1)
            if (isIPv4(prefix) && suffix.isNotEmpty() && suffix.all(::isDigit)) {
                return REDACTION_PLACEHOLDER
            }
            if (suffix.isNotEmpty()) {
                if (isSensitiveKeyName(prefix)) {
                    return "$prefix:$REDACTION_PLACEHOLDER"
                }
                if (isAbsolutePath(suffix) || isSensitiveTokenValue(suffix, preserveDSYMUUID = false)) {
                    return "$prefix:$REDACTION_PLACEHOLDER"
                }
            }
        }
        return token
    }

    private fun isSensitiveTokenValue(token: String, preserveDSYMUUID: Boolean): Boolean {
        if ('@' in token) return true
        if (isIPv4(token)) return true
        if (!isClockTimestamp(token) && isIPv6(token)) return true
        if (!preserveDSYMUUID && isDeviceIdentifier(token)) return true
        if (isPreciseCoordinate(token)) return true
        if (isSecretToken(token)) return true
        return false
    }

    private fun isClockTimestamp(token: String): Boolean {
        val parts = token.split(':')
        if (parts.size != 3) return false
        if (!parts.all { it.length == 2 && it.all(::isDigit) }) return false
        fun twoDigits(part: String): Int = (part[0] - '0') * 10 + (part[1] - '0')
        val hour = twoDigits(parts[0])
        val minute = twoDigits(parts[1])
        val second = twoDigits(parts[2])
        return hour <= 23 && minute <= 59 && second <= 59
    }

    private fun isHexAddress(token: String): Boolean =
        token.length >= 3 && token[0] == '0' && token[1] == 'x' && (2 until token.length).all { isHex(token[it]) }

    private fun isHexOffset(token: String): Boolean =
        token.length >= 4 && token[0] == '+' && token[1] == '0' && token[2] == 'x' &&
            (3 until token.length).all { isHex(token[it]) }

    private fun isUUIDToken(token: String): Boolean =
        token.length == 36 && token.withIndex().all { (index, char) ->
            if (index == 8 || index == 13 || index == 18 || index == 23) char == '-' else isHex(char)
        }

    private fun isHTTPURL(token: String): Boolean {
        if (token.length >= 7 && asciiLowerString(token.substring(0, 7)) == "http://") return true
        if (token.length >= 8 && asciiLowerString(token.substring(0, 8)) == "https://") return true
        return false
    }

    private fun isSensitiveURL(token: String): Boolean {
        if ('@' in token) return true
        val schemeMarker = token.indexOf("://")
        if (schemeMarker < 0) return false
        val rest = token.substring(schemeMarker + 3)
        val authorityEnd = rest.indexOfFirst { it == '/' || it == '?' || it == '#' }.let { if (it < 0) rest.length else it }
        val authority = rest.substring(0, authorityEnd)
        val host = when {
            authority.startsWith('[') && authority.indexOf(']') >= 0 -> authority.substring(1, authority.indexOf(']'))
            authority.indexOf(':') >= 0 -> authority.substring(0, authority.indexOf(':'))
            else -> authority
        }
        if (isIPv4(host) || (!isClockTimestamp(host) && isIPv6(host))) return true
        val queryStart = rest.indexOf('?')
        if (queryStart >= 0) {
            val query = rest.substring(queryStart + 1)
            for (piece in query.split('&')) {
                val eq = piece.indexOf('=')
                if (eq >= 0) {
                    val key = piece.substring(0, eq)
                    val value = piece.substring(eq + 1)
                    if (isSensitiveKeyName(key) || isSensitiveTokenValue(value, preserveDSYMUUID = false)) {
                        return true
                    }
                }
            }
        }
        return false
    }

    private fun isSecretToken(token: String): Boolean {
        val utf8Size = token.encodeToByteArray().size
        // JWT: three dot-separated base64url segments starting with `eyJ`.
        if (utf8Size >= 20 && token.startsWith("eyJ")) {
            val parts = token.split('.')
            if (parts.size == 3 && parts.all { it.encodeToByteArray().size >= 4 }) return true
        }
        // Common API/access token prefixes.
        val prefixes = listOf(
            "ghp_", "gho_", "ghu_", "ghs_", "ghr_", "github_pat_",
            "sk-", "sk_live_", "sk_test_", "pk_live_", "pk_test_",
            "xoxb-", "xoxp-", "xoxa-", "AIza", "AKIA", "ASIA",
        )
        for (prefix in prefixes) {
            if (utf8Size >= prefix.length + 8 && token.startsWith(prefix)) {
                return true
            }
        }
        return false
    }

    private fun asciiLowerString(text: String): String =
        buildString(text.length) {
            for (char in text) append(asciiLower(char))
        }

    private fun isBearerKeyword(token: String): Boolean = asciiLowerString(token) == "bearer"

    private fun isSensitiveHeaderPrefix(token: String): Boolean {
        if (!token.endsWith(':')) return false
        return isSensitiveKeyName(token.dropLast(1))
    }

    private fun isSensitiveKeyName(token: String): Boolean {
        val queryIndex = token.lastIndexOf('?')
        val candidate = if (queryIndex >= 0) token.substring(queryIndex + 1) else token
        return when (asciiLowerString(candidate)) {
            "token", "access_token", "refresh_token", "id_token", "apikey", "api_key",
            "secret", "client_secret", "password", "passwd", "authorization", "auth",
            "session_id", "sessionid", "cookie", "idfa", "idfv", "udid", "email", "contactemail",
            -> true
            else -> false
        }
    }

    fun tokens(text: String): List<String> {
        val out = ArrayList<String>()
        var start = 0
        for (index in 0..text.length) {
            if (index == text.length || text[index] in AppStoreThermalFrameGuardRegistry.tokenSeparators) {
                if (index > start) out.add(text.substring(start, index))
                start = index + 1
            }
        }
        return out
    }

    fun allows(field: ThermalFrameDiagnosticField, value: String): Boolean {
        if (!field.isInteger) return value in field.allowedWords
        val number = plainInteger(value) ?: return false
        return number in field.minimum..field.maximum
    }

    /**
     * A whole number written with ASCII digits only, no sign, no leading zero
     * (but "0" itself), at most 12 digits.
     */
    fun plainInteger(text: String): Long? {
        if (text.isEmpty() || text.length > 12) return null
        if (text.length > 1 && text[0] == '0') return null
        var number = 0L
        for (char in text) {
            if (!isDigit(char)) return null
            number = number * 10 + (char - '0')
        }
        return number
    }

    /** ASCII only, unlike Kotlin's own `isDigit`. */
    fun isDigit(char: Char): Boolean = char in '0'..'9'

    fun isHex(char: Char): Boolean = isDigit(char) || char in 'a'..'f' || char in 'A'..'F'

    fun isIPv4(token: String): Boolean {
        val parts = token.split('.')
        return parts.size == 4 && parts.all { part ->
            part.length in 1..3 && part.all(::isDigit) && part.fold(0) { value, digit -> value * 10 + (digit - '0') } <= 255
        }
    }

    fun isIPv6(token: String): Boolean =
        token.count { it == ':' } >= 2 && token.all { isHex(it) || it == ':' } && token.any(::isHex)

    fun isDeviceIdentifier(token: String): Boolean {
        val isUuid = token.length == 36 && token.withIndex().all { (index, char) ->
            if (index == 8 || index == 13 || index == 18 || index == 23) char == '-' else isHex(char)
        }
        return isUuid || (token.length >= AppStoreThermalFrameGuardRegistry.IDENTIFIER_HEX_DIGITS && token.all(::isHex))
    }

    fun isAbsolutePath(token: String): Boolean {
        if (token.isEmpty()) return false
        if (token[0] == '/' && token.length >= 2) return true
        if (token.startsWith("~/")) return true
        if (token.length >= 5 && token.take(5).map(::asciiLower) == "file:".toList()) return true
        return token.length >= 3 && isLetter(token[0]) && token[1] == ':' && token[2] == '\\'
    }

    fun asciiLower(char: Char): Char = if (char in 'A'..'Z') char + 32 else char

    /** ASCII only, unlike Kotlin's own `isLetter`. */
    fun isLetter(char: Char): Boolean = char in 'a'..'z' || char in 'A'..'Z'

    /**
     * A signed decimal with at least
     * [AppStoreThermalFrameGuardRegistry.COORDINATE_FRACTION_DIGITS] digits
     * after the point.
     */
    fun isPreciseCoordinate(token: String): Boolean {
        val unsigned = if (token.startsWith('-') || token.startsWith('+')) token.substring(1) else token
        val point = unsigned.indexOf('.')
        if (point < 0) return false
        val whole = unsigned.substring(0, point)
        val fraction = unsigned.substring(point + 1)
        return whole.isNotEmpty() && whole.all(::isDigit) &&
            fraction.length >= AppStoreThermalFrameGuardRegistry.COORDINATE_FRACTION_DIGITS && fraction.all(::isDigit)
    }

    // endregion
    // region Frame budget and hitch classifier

    /** The nearest-rank percentile: the value at rank ceil(p × n / 100) of the sorted samples. */
    fun percentile(sortedUs: List<Long>, percent: Int): Long {
        val rank = maxOf(1L, (percent.toLong() * sortedUs.size + 99) / 100)
        return sortedUs[minOf(rank, sortedUs.size.toLong()).toInt() - 1]
    }

    fun grade(samplesUs: List<Long>, refresh: ThermalFrameRefreshTarget): ThermalFrameGradeResult {
        if (samplesUs.isEmpty()) return ThermalFrameGradeResult.Failure(ThermalFrameGradeError.NoSamples)
        samplesUs.forEachIndexed { index, us ->
            if (us <= 0 || us > AppStoreThermalFrameGuardRegistry.MAX_SAMPLE_US) {
                return ThermalFrameGradeResult.Failure(ThermalFrameGradeError.SampleOutOfRange(index, us))
            }
        }
        val budget = AppStoreThermalFrameGuardRegistry.budgetUs(refresh)
        val sorted = samplesUs.sorted()
        val p95 = percentile(sorted, 95)
        val longest = sorted[sorted.size - 1]
        return ThermalFrameGradeResult.Success(
            ThermalFrameWindowGrade(
                refresh = refresh,
                budgetUs = budget,
                count = sorted.size,
                p50Us = percentile(sorted, 50),
                p95Us = p95,
                maxUs = longest,
                p95Permille = p95 * AppStoreThermalFrameGuardRegistry.PERMILLE_WHOLE / budget,
                hitches = samplesUs.count { it >= AppStoreThermalFrameGuardRegistry.HITCH_FRAME_US },
                hangs = samplesUs.count { it >= AppStoreThermalFrameGuardRegistry.HANG_FRAME_US },
                smoothness = classify(p95Us = p95, maxUs = longest, budgetUs = budget),
            ),
        )
    }

    /**
     * The four grades, hang first: one frame of 250 ms is a hang; one of 100 ms,
     * or P95 above 1_350‰ of the budget, a hitch; P95 within 1_050‰ and no frame
     * of 50 ms is smooth; anything else minor jank.
     */
    fun classify(p95Us: Long, maxUs: Long, budgetUs: Long): ThermalFrameSmoothness {
        val p95Scaled = Math.multiplyExact(p95Us, AppStoreThermalFrameGuardRegistry.PERMILLE_WHOLE)
        if (maxUs >= AppStoreThermalFrameGuardRegistry.HANG_FRAME_US) return ThermalFrameSmoothness.HANG_ALERT
        if (maxUs >= AppStoreThermalFrameGuardRegistry.HITCH_FRAME_US ||
            p95Scaled > Math.multiplyExact(AppStoreThermalFrameGuardRegistry.MINOR_JANK_P95_PERMILLE, budgetUs)
        ) {
            return ThermalFrameSmoothness.HITCH_DETECTED
        }
        if (p95Scaled <= Math.multiplyExact(AppStoreThermalFrameGuardRegistry.SMOOTH_P95_PERMILLE, budgetUs) &&
            maxUs < AppStoreThermalFrameGuardRegistry.SMOOTH_MAX_US
        ) {
            return ThermalFrameSmoothness.SMOOTH
        }
        return ThermalFrameSmoothness.MINOR_JANK
    }

    // endregion
    // region Thermal and memory ladder with cooldown

    /** The tier memory alone asks for: at or over 800‰, 900‰ and 1_000‰ of the device's red line. */
    fun memoryTier(memoryMiB: Long, device: ThermalFrameDeviceClass): QualityProtectionTier {
        val scaled = Math.multiplyExact(memoryMiB, AppStoreThermalFrameGuardRegistry.PERMILLE_WHOLE)
        val redLine = AppStoreThermalFrameGuardRegistry.redLineMiB(device)
        return when {
            scaled >= AppStoreThermalFrameGuardRegistry.MEMORY_TIER3_PERMILLE * redLine ->
                QualityProtectionTier.TIER3_EMERGENCY_LOW_MEMORY_BOX_MODE
            scaled >= AppStoreThermalFrameGuardRegistry.MEMORY_TIER2_PERMILLE * redLine ->
                QualityProtectionTier.TIER2_REDUCE_LOD_AND_SHADOWS
            scaled >= AppStoreThermalFrameGuardRegistry.MEMORY_TIER1_PERMILLE * redLine ->
                QualityProtectionTier.TIER1_CAP_60HZ_TRIM_PARTICLES
            else -> QualityProtectionTier.TIER0_FULL
        }
    }

    fun hitchTier(hitches: Int): QualityProtectionTier = when {
        hitches >= AppStoreThermalFrameGuardRegistry.HITCH_TIER2_COUNT -> QualityProtectionTier.TIER2_REDUCE_LOD_AND_SHADOWS
        hitches >= AppStoreThermalFrameGuardRegistry.HITCH_TIER1_COUNT -> QualityProtectionTier.TIER1_CAP_60HZ_TRIM_PARTICLES
        else -> QualityProtectionTier.TIER0_FULL
    }

    fun requiredTier(tick: ThermalFrameGuardTick, device: ThermalFrameDeviceClass): QualityProtectionTier = maxOf(
        AppStoreThermalFrameGuardRegistry.requiredTier(tick.heat),
        memoryTier(tick.memoryMiB, device),
        hitchTier(tick.hitches),
    )

    /** Calm enough to climb back: heat at most fair, memory under 800‰ of the red line, and no hitch in the window. */
    fun isCalm(tick: ThermalFrameGuardTick, device: ThermalFrameDeviceClass): Boolean =
        tick.heat <= ThermalFrameHeat.FAIR &&
            Math.multiplyExact(tick.memoryMiB, AppStoreThermalFrameGuardRegistry.PERMILLE_WHOLE) <
            AppStoreThermalFrameGuardRegistry.MEMORY_TIER1_PERMILLE * AppStoreThermalFrameGuardRegistry.redLineMiB(device) &&
            tick.hitches == 0

    /**
     * One reading. Protection steps down at once (`ESCALATION_DELAY_SEC`, 0 s)
     * to whatever is asked for; it climbs back one tier at a time, each only
     * after `RECOVERY_COOLDOWN_SEC` of unbroken calm, and any reading that is
     * not calm restarts the wait. On failure the state is left as it was.
     */
    fun step(state: ThermalFrameGuardState, tick: ThermalFrameGuardTick): ThermalFrameGuardStepResult {
        refusal(state, tick)?.let { return ThermalFrameGuardStepResult.Failure(it) }

        // Before any write, so a throw on overflow leaves the state alone too.
        val required = requiredTier(tick, state.device)
        state.lastSec = tick.sec
        if (required > state.tier) {
            state.tier = required
            state.calmSinceSec = null
            return decided(state, required, ThermalFrameGuardAction.ESCALATED)
        }
        if (!isCalm(tick, state.device)) {
            state.calmSinceSec = null
            val atFull = state.tier == QualityProtectionTier.TIER0_FULL
            return decided(state, required, if (atFull) ThermalFrameGuardAction.STEADY else ThermalFrameGuardAction.HELD)
        }
        if (state.tier == QualityProtectionTier.TIER0_FULL) {
            state.calmSinceSec = null
            return decided(state, required, ThermalFrameGuardAction.STEADY)
        }
        val calmSince = state.calmSinceSec ?: tick.sec
        val calmFor = tick.sec - calmSince
        if (calmFor >= AppStoreThermalFrameGuardRegistry.RECOVERY_COOLDOWN_SEC) {
            state.tier = QualityProtectionTier.fromLevel(state.tier.level - 1) ?: QualityProtectionTier.TIER0_FULL
            state.calmSinceSec = if (state.tier == QualityProtectionTier.TIER0_FULL) null else tick.sec
            return decided(state, required, ThermalFrameGuardAction.RECOVERED)
        }
        state.calmSinceSec = calmSince
        return decided(
            state,
            required,
            ThermalFrameGuardAction.COOLING,
            remainingSec = AppStoreThermalFrameGuardRegistry.RECOVERY_COOLDOWN_SEC - calmFor,
        )
    }

    private fun refusal(state: ThermalFrameGuardState, tick: ThermalFrameGuardTick): ThermalFrameGuardError? {
        if (tick.sec < 0) return ThermalFrameGuardError.NegativeTime(tick.sec)
        val previous = state.lastSec
        if (previous != null && tick.sec < previous) return ThermalFrameGuardError.TimeWentBackwards(previous, tick.sec)
        if (tick.memoryMiB < 0) return ThermalFrameGuardError.NegativeMemory(tick.memoryMiB)
        if (tick.hitches !in 0..AppStoreThermalFrameGuardRegistry.WINDOW_CAPACITY) {
            return ThermalFrameGuardError.HitchesOutOfRange(tick.hitches)
        }
        return null
    }

    private fun decided(
        state: ThermalFrameGuardState,
        required: QualityProtectionTier,
        action: ThermalFrameGuardAction,
        remainingSec: Long? = null,
    ): ThermalFrameGuardStepResult =
        ThermalFrameGuardStepResult.Success(ThermalFrameGuardDecision(state.tier, required, action, remainingSec))

    // endregion
    // region Standard cases

    /** The line a standard case prints, or the error that stopped it. */
    fun line(standardCase: ThermalFrameStandardCase): String = when (val input = standardCase.input) {
        is ThermalFrameCaseInput.Frame -> frameLine(standardCase.id, input)
        is ThermalFrameCaseInput.GuardRun -> guardLine(standardCase.id, input)
        is ThermalFrameCaseInput.Privacy -> privacyLine(standardCase.id, input)
    }

    private fun frameLine(id: String, input: ThermalFrameCaseInput.Frame): String =
        when (val result = grade(input.samplesUs, input.refresh)) {
            is ThermalFrameGradeResult.Failure -> "$id frame error=${result.error}"
            is ThermalFrameGradeResult.Success -> with(result.grade) {
                "$id frame hz=${refresh.rawValue} budgetUs=$budgetUs n=$count p50Us=$p50Us p95Us=$p95Us maxUs=$maxUs " +
                    "p95Permille=$p95Permille hitches=$hitches hangs=$hangs class=${smoothness.rawValue}"
            }
        }

    private fun guardLine(id: String, input: ThermalFrameCaseInput.GuardRun): String {
        val state = ThermalFrameGuardState(input.device)
        val decisions = input.ticks.map { tick ->
            when (val result = step(state, tick)) {
                is ThermalFrameGuardStepResult.Failure -> return "$id guard error=${result.error}"
                is ThermalFrameGuardStepResult.Success -> result.decision
            }
        }
        val last = decisions.lastOrNull() ?: return "$id guard error=noTicks"
        return buildString {
            append("$id guard device=${input.device.rawValue}")
            append(" redLineMiB=${AppStoreThermalFrameGuardRegistry.redLineMiB(input.device)}")
            append(" trace=${decisions.joinToString(",") { it.tier.level.toString() }}")
            append(" final=${last.tier.rawValue} action=${last.action.rawValue}")
            if (last.action == ThermalFrameGuardAction.ESCALATED) {
                append(" delaySec=${AppStoreThermalFrameGuardRegistry.ESCALATION_DELAY_SEC}")
            }
            last.remainingSec?.let { append(" remainingSec=$it") }
        }
    }

    private fun privacyLine(id: String, input: ThermalFrameCaseInput.Privacy): String =
        when (val verdict = validateDiagnosticPayload(input.entries)) {
            is ThermalFramePrivacyVerdict.Accepted -> "$id privacy fields=${verdict.fieldCount} result=accepted"
            is ThermalFramePrivacyVerdict.RejectedPrivacyViolation ->
                "$id privacy fields=${input.entries.size} result=rejectedPrivacyViolation" +
                    " keys=${verdict.keys.joinToString(",")}" +
                    " reasons=${verdict.violations.joinToString(",") { "${it.key}:${it.reason.rawValue}" }}"
        }

    fun standardLines(): List<String> = AppStoreThermalFrameGuardRegistry.standardCases.map(::line)

    /** Every way the registry disagrees with itself or with the engine; empty when it holds. */
    fun selfCheck(): List<String> {
        val registry = AppStoreThermalFrameGuardRegistry
        val problems = ArrayList<String>()
        val ids = registry.standardCases.map { it.id }
        if (ids.size != 16) problems.add("standard cases: ${ids.size}, want 16")
        if (ids.toSet().size != ids.size) problems.add("standard case ids repeat")
        if (registry.scenarios.size != 12) problems.add("scenarios: ${registry.scenarios.size}, want 12")
        val covered = registry.scenarios.flatMap { it.caseIDs }
        for (id in covered) if (id !in ids) problems.add("scenario names unknown case $id")
        for (id in ids) if (id !in covered) problems.add("case $id is in no scenario")
        for (standardCase in registry.standardCases) {
            val actual = line(standardCase)
            if (actual != standardCase.expectedLine) problems.add("${standardCase.id}: got $actual")
        }
        val us = registry.MICROSECONDS_PER_SECOND
        for (refresh in ThermalFrameRefreshTarget.entries) {
            val hz = refresh.rawValue
            if (registry.budgetUs(refresh) != (us + hz / 2) / hz) {
                problems.add("budget of $hz Hz is not 1_000_000 / Hz rounded half up")
            }
        }
        if (registry.memoryRedLines.map { it.device }.toSet() != ThermalFrameDeviceClass.entries.toSet()) {
            problems.add("a device class has no red line")
        }
        if (registry.heatRules.map { it.heat }.toSet() != ThermalFrameHeat.entries.toSet()) {
            problems.add("a heat state has no rule")
        }
        registry.tiers.forEachIndexed { index, spec ->
            if (spec.level != index || spec.tier.level != index) problems.add("tier ${spec.tier.rawValue} is out of order")
        }
        if (registry.ESCALATION_DELAY_SEC != 0L) problems.add("escalation must take effect at once")
        return problems
    }

    // endregion
}

/**
 * The JSON Swift's synthesized `Codable` reads and writes for the two tables the
 * iOS tests round-trip: the standard cases and the tiers. Keys are sorted
 * (Swift's `.sortedKeys`); text that does not decode gives `null`.
 */
object AppStoreThermalFrameGuardCodec {
    fun encodeStandardCases(cases: List<ThermalFrameStandardCase>): String =
        AppStoreIAPEntitlementCodec.write(JsonValue.Array(cases.map(::caseValue)))

    fun decodeStandardCases(text: String): List<ThermalFrameStandardCase>? = read(text, ::standardCase)

    fun encodeTiers(tiers: List<ThermalFrameTierSpec>): String =
        AppStoreIAPEntitlementCodec.write(JsonValue.Array(tiers.map(::tierValue)))

    fun decodeTiers(text: String): List<ThermalFrameTierSpec>? = read(text, ::tier)

    // region Values to JSON

    private fun obj(vararg pairs: Pair<String, JsonValue>): JsonValue.Object = JsonValue.Object(mapOf(*pairs))

    private fun text(value: String): JsonValue = JsonValue.Text(value)

    private fun number(value: Long): JsonValue = JsonValue.Number(value)

    private fun number(value: Int): JsonValue = JsonValue.Number(value.toLong())

    private fun caseValue(item: ThermalFrameStandardCase): JsonValue =
        obj("id" to text(item.id), "input" to inputValue(item.input), "expectedLine" to text(item.expectedLine))

    private fun inputValue(input: ThermalFrameCaseInput): JsonValue = when (input) {
        is ThermalFrameCaseInput.Frame -> obj(
            "frame" to obj(
                "refresh" to number(input.refresh.rawValue),
                "samplesUs" to JsonValue.Array(input.samplesUs.map { number(it) }),
            ),
        )
        is ThermalFrameCaseInput.GuardRun -> obj(
            "guardRun" to obj(
                "device" to text(input.device.rawValue),
                "ticks" to JsonValue.Array(
                    input.ticks.map {
                        obj(
                            "sec" to number(it.sec),
                            "heat" to text(it.heat.rawValue),
                            "memoryMiB" to number(it.memoryMiB),
                            "hitches" to number(it.hitches),
                        )
                    },
                ),
            ),
        )
        is ThermalFrameCaseInput.Privacy -> obj(
            "privacy" to obj(
                "entries" to JsonValue.Array(input.entries.map { obj("key" to text(it.key), "value" to text(it.value)) }),
            ),
        )
    }

    private fun tierValue(spec: ThermalFrameTierSpec): JsonValue = obj(
        "tier" to text(spec.tier.rawValue),
        "level" to number(spec.level),
        "frameCapFps" to number(spec.frameCapFps),
        "particleKeepPermille" to number(spec.particleKeepPermille),
        "lodStepDown" to number(spec.lodStepDown),
        "shadows" to JsonValue.Bool(spec.shadows),
        "boxModeBuildings" to JsonValue.Bool(spec.boxModeBuildings),
    )

    // endregion
    // region JSON to values

    private class Refused : Exception() {
        override fun fillInStackTrace(): Throwable = this
    }

    private fun refuse(): Nothing = throw Refused()

    private fun <T> read(text: String, item: (JsonValue) -> T): List<T>? {
        val value = MiniJson.parse(text) ?: return null
        return try {
            array(value).map(item)
        } catch (_: Refused) {
            null
        }
    }

    private fun member(value: JsonValue, key: String): JsonValue = (value as? JsonValue.Object)?.members?.get(key) ?: refuse()

    private fun array(value: JsonValue): List<JsonValue> = (value as? JsonValue.Array)?.items ?: refuse()

    private fun string(value: JsonValue): String = (value as? JsonValue.Text)?.value ?: refuse()

    private fun long(value: JsonValue): Long = (value as? JsonValue.Number)?.value ?: refuse()

    private fun int(value: JsonValue): Int = long(value).takeIf { it in Int.MIN_VALUE..Int.MAX_VALUE }?.toInt() ?: refuse()

    private fun bool(value: JsonValue): Boolean = (value as? JsonValue.Bool)?.value ?: refuse()

    private fun standardCase(value: JsonValue): ThermalFrameStandardCase = ThermalFrameStandardCase(
        id = string(member(value, "id")),
        input = input(member(value, "input")),
        expectedLine = string(member(value, "expectedLine")),
    )

    /** Swift writes an enum with payloads as an object of exactly one key, the case's name. */
    private fun input(value: JsonValue): ThermalFrameCaseInput {
        val (name, payload) = (value as? JsonValue.Object)?.members?.entries?.singleOrNull() ?: refuse()
        return when (name) {
            "frame" -> ThermalFrameCaseInput.Frame(
                refresh = ThermalFrameRefreshTarget.fromRaw(long(member(payload, "refresh"))) ?: refuse(),
                samplesUs = array(member(payload, "samplesUs")).map(::long),
            )
            "guardRun" -> ThermalFrameCaseInput.GuardRun(
                device = ThermalFrameDeviceClass.fromRaw(string(member(payload, "device"))) ?: refuse(),
                ticks = array(member(payload, "ticks")).map { tick ->
                    ThermalFrameGuardTick(
                        sec = long(member(tick, "sec")),
                        heat = ThermalFrameHeat.fromRaw(string(member(tick, "heat"))) ?: refuse(),
                        memoryMiB = long(member(tick, "memoryMiB")),
                        hitches = int(member(tick, "hitches")),
                    )
                },
            )
            "privacy" -> ThermalFrameCaseInput.Privacy(
                entries = array(member(payload, "entries")).map { entry ->
                    ThermalFrameDiagnosticEntry(string(member(entry, "key")), string(member(entry, "value")))
                },
            )
            else -> refuse()
        }
    }

    private fun tier(value: JsonValue): ThermalFrameTierSpec = ThermalFrameTierSpec(
        tier = QualityProtectionTier.fromRaw(string(member(value, "tier"))) ?: refuse(),
        level = int(member(value, "level")),
        frameCapFps = int(member(value, "frameCapFps")),
        particleKeepPermille = int(member(value, "particleKeepPermille")),
        lodStepDown = int(member(value, "lodStepDown")),
        shadows = bool(member(value, "shadows")),
        boxModeBuildings = bool(member(value, "boxModeBuildings")),
    )

    // endregion
}
