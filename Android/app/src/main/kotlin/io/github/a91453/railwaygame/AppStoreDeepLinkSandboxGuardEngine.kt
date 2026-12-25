package io.github.a91453.railwaygame

import kotlin.math.abs
import io.github.a91453.railwaygame.AppStoreDeepLinkSandboxGuardRegistry as Registry

/*
 * Decision 2104: Android 1:1 deterministic engine of iOS Decision 1565
 * (aligned by Decision 1653, `Sources/GamePresentation/AppStoreDeepLinkSandboxGuardEngine.swift`).
 *
 * Deep-link sanitizer, execution-environment isolation state machine, and
 * share-card redactor. Pure 64-bit integer and scalar ASCII rules only, zero
 * floating point and zero Android/Java platform dependencies.
 */

/** A malformed audit script (a contract error, not a player's input). */
internal class DeepLinkSandboxScriptException(
    val kind: Kind,
    val detail: String,
) : IllegalArgumentException("${kind.name}: $detail") {
    enum class Kind {
        BAD_COMMAND,
        BAD_INPUT,
    }
}

internal object AppStoreDeepLinkSandboxGuardEngine {
    private val linkPunctuationScalars: Set<Int> = scalars("-._~/?=&").toSet()

    // ASCII and Unicode scalar helpers (pure Kotlin, scalar-by-scalar, no canonical equivalence)

    internal fun scalars(text: String): IntArray {
        val out = ArrayList<Int>(text.length)
        var i = 0
        while (i < text.length) {
            val c = text[i]
            if (c.isHighSurrogate() && i + 1 < text.length && text[i + 1].isLowSurrogate()) {
                val hi = c.code - 0xD800
                val lo = text[i + 1].code - 0xDC00
                out.add(0x10000 + (hi shl 10) + lo)
                i += 2
            } else {
                out.add(c.code)
                i += 1
            }
        }
        return IntArray(out.size) { out[it] }
    }

    internal fun string(slice: IntArray, start: Int = 0, endExclusive: Int = slice.size): String {
        val sb = StringBuilder(endExclusive - start)
        for (i in start until endExclusive) {
            val cp = slice[i]
            if (cp <= 0xFFFF) {
                sb.append(cp.toChar())
            } else {
                val v = cp - 0x10000
                sb.append((0xD800 + (v ushr 10)).toChar())
                sb.append((0xDC00 + (v and 0x3FF)).toChar())
            }
        }
        return sb.toString()
    }

    internal fun lower(scalar: Int): Int =
        if (scalar in 65..90) scalar + 32 else scalar

    internal fun asciiLowercased(text: String): String {
        val sc = scalars(text)
        for (i in sc.indices) {
            sc[i] = lower(sc[i])
        }
        return string(sc)
    }

    internal fun isDigit(scalar: Int): Boolean = scalar in 48..57
    internal fun isLowerLetter(scalar: Int): Boolean = scalar in 97..122
    internal fun isUpperLetter(scalar: Int): Boolean = scalar in 65..90
    internal fun isHex(scalar: Int): Boolean =
        isDigit(scalar) || scalar in 97..102 || scalar in 65..70

    /**
     * The characters a link may hold after its scheme: unreserved ASCII,
     * `/`, `?`, `=` and `&`.
     */
    internal fun isLinkCharacter(scalar: Int): Boolean =
        isDigit(scalar) || isLowerLetter(scalar) || isUpperLetter(scalar) || scalar in linkPunctuationScalars

    internal fun charCount(text: String): Long = scalars(text).size.toLong()

    /**
     * The first index of [needle] in [haystack], compared scalar by scalar
     * (never by canonical equivalence, matching Swift and Python).
     */
    internal fun find(needle: IntArray, haystack: IntArray): Int? {
        if (needle.isEmpty() || haystack.size < needle.size) return null
        val lastStart = haystack.size - needle.size
        for (start in 0..lastStart) {
            var matched = true
            for (offset in needle.indices) {
                if (haystack[start + offset] != needle[offset]) {
                    matched = false
                    break
                }
            }
            if (matched) return start
        }
        return null
    }

    internal fun hasPrefix(haystack: IntArray, prefix: String): Boolean {
        val needle = scalars(prefix)
        if (haystack.size < needle.size) return false
        for (i in needle.indices) {
            if (haystack[i] != needle[i]) return false
        }
        return true
    }

    internal fun same(left: IntArray, right: String): Boolean =
        sameSlice(left, 0, left.size, right)

    private fun sameSlice(left: IntArray, start: Int, endExclusive: Int, right: String): Boolean {
        val rightScalars = scalars(right)
        if (endExclusive - start != rightScalars.size) return false
        for (i in rightScalars.indices) {
            if (left[start + i] != rightScalars[i]) return false
        }
        return true
    }

    // Deep links

    /**
     * Sanitizes a raw deep link. Checks run in the fixed order of
     * [DeepLinkSandboxRejection]; the first failure is the answer.
     */
    fun sanitize(raw: String, todayDayIndex: Long): DeepLinkSandboxLinkVerdict {
        val all = scalars(raw)
        if (all.isEmpty()) return DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.EMPTY_INPUT)
        if (all.size.toLong() > Registry.MAX_URL_CHARS) {
            return DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.URL_TOO_LONG)
        }

        val separator = find(scalars("://"), all)
            ?: return DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.UNKNOWN_SCHEME)
        val scheme = IntArray(separator) { lower(all[it]) }
        val isCustom = same(scheme, Registry.CUSTOM_SCHEME)
        if (!isCustom && !same(scheme, Registry.UNIVERSAL_LINK_SCHEME)) {
            return DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.UNKNOWN_SCHEME)
        }
        val tailStart = separator + 3
        val tail = IntArray(all.size - tailStart) { all[tailStart + it] }

        val lowered = IntArray(tail.size) { lower(tail[it]) }
        for (marker in Registry.traversalMarkers) {
            if (find(scalars(marker), lowered) != null) {
                return DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.PATH_TRAVERSAL)
            }
        }
        for (scalar in tail) {
            if (!isLinkCharacter(scalar)) {
                return DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.DISALLOWED_CHARACTER)
            }
        }

        // From here on the text is printable ASCII.
        val remainder = string(tail)

        val questionIndex = remainder.indexOf('?')
        val pathPart: String
        val queryPart: String?
        if (questionIndex >= 0) {
            pathPart = remainder.substring(0, questionIndex)
            queryPart = remainder.substring(questionIndex + 1)
        } else {
            pathPart = remainder
            queryPart = null
        }

        val slashIndex = pathPart.indexOf('/')
        val authority: String
        val path: String
        if (slashIndex >= 0) {
            authority = pathPart.substring(0, slashIndex)
            path = pathPart.substring(slashIndex)
        } else {
            authority = pathPart
            path = ""
        }

        val actionName: String
        if (isCustom) {
            actionName = authority
            if (path.isNotEmpty() && path != "/") {
                return DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.UNKNOWN_PATH)
            }
        } else {
            if (asciiLowercased(authority) != Registry.UNIVERSAL_LINK_HOST) {
                return DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.UNKNOWN_HOST)
            }
            if (!path.startsWith(Registry.UNIVERSAL_LINK_PATH_PREFIX)) {
                return DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.UNKNOWN_PATH)
            }
            val rest = path.removePrefix(Registry.UNIVERSAL_LINK_PATH_PREFIX)
            if (rest.isEmpty() || rest.contains('/')) {
                return DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.UNKNOWN_PATH)
            }
            actionName = rest
        }

        val action = DeepLinkSandboxAction.fromRaw(actionName)
            ?: return DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.UNKNOWN_ACTION)

        // Query items.
        val items = ArrayList<Pair<DeepLinkSandboxParameter, String>>()
        if (!queryPart.isNullOrEmpty()) {
            if (queryPart.contains('?')) {
                return DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.MALFORMED_QUERY)
            }
            val pieces = queryPart.split('&')
            if (pieces.size.toLong() > Registry.MAX_QUERY_ITEMS) {
                return DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.TOO_MANY_PARAMETERS)
            }
            val allowed = Registry.requiredParameters(action) + Registry.optionalParameters(action)
            for (piece in pieces) {
                val parts = piece.split('=')
                if (parts.size != 2 || parts[0].isEmpty() || parts[1].isEmpty()) {
                    return DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.MALFORMED_QUERY)
                }
                val key = parts[0]
                val value = parts[1]
                if (charCount(value) > Registry.MAX_QUERY_VALUE_CHARS) {
                    return DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.VALUE_TOO_LONG)
                }
                if (asciiLowercased(key) in Registry.forbiddenSideEffectKeys) {
                    return DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.FORBIDDEN_SIDE_EFFECT)
                }
                val parameter = DeepLinkSandboxParameter.fromRaw(key)
                if (parameter == null || parameter !in allowed) {
                    return DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.UNKNOWN_PARAMETER)
                }
                if (items.any { it.first == parameter }) {
                    return DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.DUPLICATE_PARAMETER)
                }
                items.add(parameter to value)
            }
        }
        for (required in Registry.requiredParameters(action)) {
            if (items.none { it.first == required }) {
                return DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.MISSING_PARAMETER)
            }
        }

        // Values, in the parameters' declared order.
        val normalized = ArrayList<DeepLinkSandboxRouteParameter>()
        val clamped = ArrayList<DeepLinkSandboxParameter>()
        for (parameter in DeepLinkSandboxParameter.entries) {
            val value = items.firstOrNull { it.first == parameter }?.second ?: continue
            when (parameter) {
                DeepLinkSandboxParameter.REGION -> {
                    if (value !in Registry.allowedRegionIDs) {
                        return DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.INVALID_VALUE)
                    }
                    normalized.add(DeepLinkSandboxRouteParameter(DeepLinkSandboxParameter.REGION, value))
                }
                DeepLinkSandboxParameter.LINE -> {
                    if (!isLineSlug(value)) {
                        return DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.INVALID_VALUE)
                    }
                    normalized.add(DeepLinkSandboxRouteParameter(DeepLinkSandboxParameter.LINE, value))
                }
                DeepLinkSandboxParameter.PACK -> {
                    if (value !in Registry.allowedPackIDs) {
                        return DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.INVALID_VALUE)
                    }
                    normalized.add(DeepLinkSandboxRouteParameter(DeepLinkSandboxParameter.PACK, value))
                }
                DeepLinkSandboxParameter.ZOOM -> {
                    val number = parseNumber(value)
                        ?: return DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.INVALID_VALUE)
                    val kept = minOf(maxOf(number, Registry.MIN_ZOOM_LEVEL), Registry.MAX_ZOOM_LEVEL)
                    if (kept != number) clamped.add(DeepLinkSandboxParameter.ZOOM)
                    normalized.add(DeepLinkSandboxRouteParameter(DeepLinkSandboxParameter.ZOOM, kept.toString()))
                }
                DeepLinkSandboxParameter.DAY -> {
                    val number = parseNumber(value)
                        ?: return DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.INVALID_VALUE)
                    val earliest = todayDayIndex - (Registry.DAILY_CHALLENGE_ARCHIVE_DAYS - 1L)
                    val kept = minOf(maxOf(number, earliest), todayDayIndex)
                    if (kept != number) clamped.add(DeepLinkSandboxParameter.DAY)
                    normalized.add(DeepLinkSandboxRouteParameter(DeepLinkSandboxParameter.DAY, kept.toString()))
                }
                DeepLinkSandboxParameter.SEED -> {
                    val number = parseNumber(value)
                        ?: return DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.INVALID_VALUE)
                    if (number > Registry.SEED_MAXIMUM) {
                        return DeepLinkSandboxLinkVerdict.Rejected(DeepLinkSandboxRejection.OUT_OF_RANGE)
                    }
                    normalized.add(DeepLinkSandboxRouteParameter(DeepLinkSandboxParameter.SEED, number.toString()))
                }
            }
        }
        if (action == DeepLinkSandboxAction.OPEN_DAILY_CHALLENGE && normalized.none { it.parameter == DeepLinkSandboxParameter.DAY }) {
            normalized.add(DeepLinkSandboxRouteParameter(DeepLinkSandboxParameter.DAY, todayDayIndex.toString()))
        }
        normalized.sortBy { it.parameter.rawValue }
        clamped.sortBy { it.rawValue }
        return DeepLinkSandboxLinkVerdict.Accepted(
            DeepLinkSandboxRoute(
                action = action,
                parameters = normalized,
                clampedParameters = clamped,
                landing = Registry.landing(action),
                purchaseTriggered = false,
                saveSlotWritten = false,
            ),
        )
    }

    /**
     * A line slug: a lower-case letter, then lower-case letters, digits or
     * `-`, at most [Registry.MAX_LINE_ID_CHARS] long.
     */
    internal fun isLineSlug(value: String): Boolean {
        val sc = scalars(value)
        if (sc.isEmpty() || !isLowerLetter(sc[0]) || sc.size.toLong() > Registry.MAX_LINE_ID_CHARS) return false
        return sc.all { isLowerLetter(it) || isDigit(it) || it == '-'.code }
    }

    /** A non-negative decimal of 1 to [Registry.MAX_NUMBER_DIGITS] digits, no leading zero. */
    internal fun parseNumber(value: String): Long? {
        val sc = scalars(value)
        if (sc.isEmpty() || sc.size.toLong() > Registry.MAX_NUMBER_DIGITS || !sc.all { isDigit(it) }) return null
        if (sc.size > 1 && sc[0] == '0'.code) return null
        var number = 0L
        for (scalar in sc) {
            number = number * 10L + (scalar - 48).toLong()
        }
        return number
    }

    // Environments

    /**
     * Resolves the environment from the launch signals. A demo request is
     * honoured only in a Release build outside production.
     */
    fun resolveEnvironment(signals: DeepLinkSandboxLaunchSignals): DeepLinkSandboxEnvironment {
        if (signals.storeEnvironment == DeepLinkSandboxStoreEnvironment.PRODUCTION) {
            return DeepLinkSandboxEnvironment.PRODUCTION_APP_STORE
        }
        if (signals.reviewDemoRequested && signals.buildChannel == DeepLinkSandboxBuildChannel.APP_STORE_RELEASE) {
            return DeepLinkSandboxEnvironment.APP_REVIEW_DEMO
        }
        if (signals.buildChannel == DeepLinkSandboxBuildChannel.TEST_FLIGHT_BETA) {
            return DeepLinkSandboxEnvironment.TEST_FLIGHT_BETA
        }
        return DeepLinkSandboxEnvironment.STORE_KIT_SANDBOX
    }

    /**
     * The policy of an environment; before launch (`null`) the most
     * restrictive one, the sandbox's.
     */
    fun policy(environment: DeepLinkSandboxEnvironment?): DeepLinkSandboxIsolationPolicy =
        when (environment ?: DeepLinkSandboxEnvironment.STORE_KIT_SANDBOX) {
            DeepLinkSandboxEnvironment.PRODUCTION_APP_STORE -> DeepLinkSandboxIsolationPolicy(
                environment = DeepLinkSandboxEnvironment.PRODUCTION_APP_STORE,
                revenueAnalyticsAllowed = true,
                leaderboardUploadAllowed = true,
                saveTarget = DeepLinkSandboxSaveTarget.MAIN_SAVE,
                demoShowcaseUnlocked = false,
                exportableToMainSave = true,
            )
            DeepLinkSandboxEnvironment.TEST_FLIGHT_BETA -> DeepLinkSandboxIsolationPolicy(
                environment = DeepLinkSandboxEnvironment.TEST_FLIGHT_BETA,
                revenueAnalyticsAllowed = false,
                leaderboardUploadAllowed = false,
                saveTarget = DeepLinkSandboxSaveTarget.MAIN_SAVE,
                demoShowcaseUnlocked = false,
                exportableToMainSave = true,
            )
            DeepLinkSandboxEnvironment.STORE_KIT_SANDBOX -> DeepLinkSandboxIsolationPolicy(
                environment = DeepLinkSandboxEnvironment.STORE_KIT_SANDBOX,
                revenueAnalyticsAllowed = false,
                leaderboardUploadAllowed = false,
                saveTarget = DeepLinkSandboxSaveTarget.PREVIEW_SLOT,
                demoShowcaseUnlocked = false,
                exportableToMainSave = false,
            )
            DeepLinkSandboxEnvironment.APP_REVIEW_DEMO -> DeepLinkSandboxIsolationPolicy(
                environment = DeepLinkSandboxEnvironment.APP_REVIEW_DEMO,
                revenueAnalyticsAllowed = false,
                leaderboardUploadAllowed = false,
                saveTarget = DeepLinkSandboxSaveTarget.PREVIEW_SLOT,
                demoShowcaseUnlocked = true,
                exportableToMainSave = false,
            )
        }

    /**
     * Applies one event. The environment latches at the first launch; a
     * later launch never changes it.
     */
    fun apply(
        event: DeepLinkSandboxIsolationEvent,
        ledger: DeepLinkSandboxIsolationLedger,
    ): DeepLinkSandboxIsolationLedger {
        val current = policy(ledger.environment)
        return when (event) {
            is DeepLinkSandboxIsolationEvent.Launch -> {
                if (ledger.environment != null) {
                    ledger.copy(relatchRejected = ledger.relatchRejected + 1L)
                } else {
                    val resolved = resolveEnvironment(event.signals)
                    val demoIgnored = if (event.signals.reviewDemoRequested && resolved != DeepLinkSandboxEnvironment.APP_REVIEW_DEMO) 1L else 0L
                    ledger.copy(
                        environment = resolved,
                        demoRequestsIgnored = ledger.demoRequestsIgnored + demoIgnored,
                    )
                }
            }
            DeepLinkSandboxIsolationEvent.SaveWrite -> {
                if (current.saveTarget == DeepLinkSandboxSaveTarget.MAIN_SAVE) {
                    ledger.copy(mainSaveWrites = ledger.mainSaveWrites + 1L)
                } else {
                    ledger.copy(previewWrites = ledger.previewWrites + 1L)
                }
            }
            DeepLinkSandboxIsolationEvent.RevenueEvent -> {
                if (current.revenueAnalyticsAllowed) {
                    ledger.copy(revenueSent = ledger.revenueSent + 1L)
                } else {
                    ledger.copy(revenueBlocked = ledger.revenueBlocked + 1L)
                }
            }
            DeepLinkSandboxIsolationEvent.LeaderboardUpload -> {
                if (current.leaderboardUploadAllowed) {
                    ledger.copy(leaderboardSent = ledger.leaderboardSent + 1L)
                } else {
                    ledger.copy(leaderboardBlocked = ledger.leaderboardBlocked + 1L)
                }
            }
            DeepLinkSandboxIsolationEvent.ExportToMainSave -> {
                if (current.exportableToMainSave) {
                    ledger.copy(exports = ledger.exports + 1L)
                } else {
                    ledger.copy(exportsRejected = ledger.exportsRejected + 1L)
                }
            }
        }
    }

    // Share cards

    /**
     * Redacts a share card: each space-separated token is checked for a
     * local path, an e-mail, a device identifier, a position and a build
     * word, in that order; the coordinate becomes the region name or a
     * whole-degree area, never the raw value.
     */
    fun redact(card: DeepLinkSandboxShareCardInput): DeepLinkSandboxShareCardResult {
        val counts = LinkedHashMap<DeepLinkSandboxRedactionKind, Long>()
        val tokens = card.text.split(' ')
        val out = ArrayList<String>(tokens.size)
        for (token in tokens) {
            val kind = redactionKind(token)
            if (kind != null) {
                counts[kind] = (counts[kind] ?: 0L) + 1L
                out.add("[${kind.rawValue}]")
            } else {
                out.add(token)
            }
        }
        var joined = out.joinToString(" ")
        val joinedScalars = scalars(joined)
        if (joinedScalars.size.toLong() > Registry.MAX_SHARE_TEXT_CHARS) {
            joined = string(joinedScalars, 0, Registry.MAX_SHARE_TEXT_CHARS.toInt())
        }

        val area: String
        val handling: DeepLinkSandboxCoordinateHandling
        val hasCoordinate = card.latitudeMicroDegrees != null || card.longitudeMicroDegrees != null
        val lat = card.latitudeMicroDegrees
        val lon = card.longitudeMicroDegrees
        if (card.regionName.isNotEmpty()) {
            area = card.regionName
            handling = if (hasCoordinate) {
                DeepLinkSandboxCoordinateHandling.DROPPED_FOR_REGION_NAME
            } else {
                DeepLinkSandboxCoordinateHandling.NONE
            }
        } else if (
            lat != null && lon != null &&
            lat >= -Registry.LATITUDE_LIMIT_MICRO_DEGREES && lat <= Registry.LATITUDE_LIMIT_MICRO_DEGREES &&
            lon >= -Registry.LONGITUDE_LIMIT_MICRO_DEGREES && lon <= Registry.LONGITUDE_LIMIT_MICRO_DEGREES
        ) {
            val latDegrees = abs(lat) / Registry.MICRO_DEGREES_PER_DEGREE
            val lonDegrees = abs(lon) / Registry.MICRO_DEGREES_PER_DEGREE
            area = "~$latDegrees${if (lat < 0L) "S" else "N"}$lonDegrees${if (lon < 0L) "W" else "E"}"
            handling = DeepLinkSandboxCoordinateHandling.COARSENED
        } else {
            area = "none"
            handling = if (hasCoordinate) {
                DeepLinkSandboxCoordinateHandling.INVALID_DROPPED
            } else {
                DeepLinkSandboxCoordinateHandling.NONE
            }
        }
        return DeepLinkSandboxShareCardResult(
            text = joined,
            area = area,
            coordinate = handling,
            pathCount = counts[DeepLinkSandboxRedactionKind.PATH] ?: 0L,
            emailCount = counts[DeepLinkSandboxRedactionKind.EMAIL] ?: 0L,
            idCount = counts[DeepLinkSandboxRedactionKind.ID] ?: 0L,
            locCount = counts[DeepLinkSandboxRedactionKind.LOC] ?: 0L,
            wordCount = counts[DeepLinkSandboxRedactionKind.WORD] ?: 0L,
        )
    }

    internal fun redactionKind(token: String): DeepLinkSandboxRedactionKind? {
        val rawScalars = scalars(token)
        val lowered = IntArray(rawScalars.size) { lower(rawScalars[it]) }
        val slashes = lowered.count { it == '/'.code }
        if (hasPrefix(lowered, "~/") || hasPrefix(lowered, "file:") || (hasPrefix(lowered, "/") && slashes >= 2)) {
            return DeepLinkSandboxRedactionKind.PATH
        }
        if (lowered.any { it == '@'.code }) return DeepLinkSandboxRedactionKind.EMAIL
        val equalsIdx = lowered.indexOf('='.code)
        if (equalsIdx >= 0 && Registry.deviceKeys.any { key -> sameSlice(lowered, 0, equalsIdx, key) }) {
            return DeepLinkSandboxRedactionKind.ID
        }
        if (containsUUID(lowered) || containsHexRun(lowered)) return DeepLinkSandboxRedactionKind.ID
        if (containsCoordinateDecimal(lowered)) return DeepLinkSandboxRedactionKind.LOC
        if (Registry.forbiddenShareMarkers.any { marker -> find(scalars(marker), lowered) != null }) {
            return DeepLinkSandboxRedactionKind.WORD
        }
        return null
    }

    internal fun containsUUID(sc: IntArray): Boolean {
        val length = Registry.UUID_LENGTH.toInt()
        if (sc.size < length) return false
        for (start in 0..(sc.size - length)) {
            var ok = true
            for (offset in 0 until length) {
                val scalar = sc[start + offset]
                val hyphen = offset == 8 || offset == 13 || offset == 18 || offset == 23
                if (if (hyphen) scalar != '-'.code else !isHex(scalar)) {
                    ok = false
                    break
                }
            }
            if (ok) return true
        }
        return false
    }

    /** A run of at least [Registry.DEVICE_HEX_RUN_MINIMUM] hex digits with a digit in it. */
    internal fun containsHexRun(sc: IntArray): Boolean {
        var run = 0L
        var hasDigit = false
        for (scalar in sc) {
            if (isHex(scalar)) {
                run += 1L
                if (isDigit(scalar)) hasDigit = true
                if (run >= Registry.DEVICE_HEX_RUN_MINIMUM && hasDigit) return true
            } else {
                run = 0L
                hasDigit = false
            }
        }
        return false
    }

    /** A digit, a `.`, then at least [Registry.COORDINATE_FRACTION_DIGITS] digits. */
    internal fun containsCoordinateDecimal(sc: IntArray): Boolean {
        val need = Registry.COORDINATE_FRACTION_DIGITS.toInt()
        for (index in sc.indices) {
            if (sc[index] == '.'.code && index > 0 && isDigit(sc[index - 1])) {
                var digits = 0
                var cursor = index + 1
                while (cursor < sc.size && isDigit(sc[cursor])) {
                    digits += 1
                    cursor += 1
                }
                if (digits >= need) return true
            }
        }
        return false
    }

    // Reference lines

    fun format(verdict: DeepLinkSandboxLinkVerdict, id: String, raw: String): String {
        val chars = "chars=${charCount(raw)}"
        return when (verdict) {
            is DeepLinkSandboxLinkVerdict.Rejected -> listOf(
                id,
                "verdict=rejected",
                "reason=${verdict.reason.rawValue}",
                "action=none",
                "params=none",
                "clamped=none",
                "landing=none",
                "purchase=false",
                "saveWrite=false",
                chars,
            ).joinToString(" ")
            is DeepLinkSandboxLinkVerdict.Accepted -> {
                val route = verdict.route
                val params = route.parameters.joinToString(",") { "${it.parameter.rawValue}:${it.value}" }
                val clamped = if (route.clampedParameters.isEmpty()) {
                    "none"
                } else {
                    route.clampedParameters.joinToString(",") { it.rawValue }
                }
                listOf(
                    id,
                    "verdict=accepted",
                    "reason=none",
                    "action=${route.action.rawValue}",
                    "params=${params.ifEmpty { "none" }}",
                    "clamped=$clamped",
                    "landing=${route.landing.rawValue}",
                    "purchase=${route.purchaseTriggered}",
                    "saveWrite=${route.saveSlotWritten}",
                    chars,
                ).joinToString(" ")
            }
        }
    }

    fun format(ledger: DeepLinkSandboxIsolationLedger, id: String): String {
        val current = policy(ledger.environment)
        return listOf(
            id,
            "env=${ledger.environment?.rawValue ?: "unresolved"}",
            "save=${current.saveTarget.rawValue}",
            "mainWrites=${ledger.mainSaveWrites}",
            "previewWrites=${ledger.previewWrites}",
            "revenueSent=${ledger.revenueSent}",
            "revenueBlocked=${ledger.revenueBlocked}",
            "boardSent=${ledger.leaderboardSent}",
            "boardBlocked=${ledger.leaderboardBlocked}",
            "demoUnlock=${current.demoShowcaseUnlocked}",
            "exportable=${current.exportableToMainSave}",
            "exports=${ledger.exports}",
            "exportsRejected=${ledger.exportsRejected}",
            "relatchRejected=${ledger.relatchRejected}",
            "demoIgnored=${ledger.demoRequestsIgnored}",
        ).joinToString(" ")
    }

    fun format(result: DeepLinkSandboxShareCardResult, id: String): String = listOf(
        id,
        "redactions=${result.totalRedactions}",
        "path=${result.pathCount}",
        "email=${result.emailCount}",
        "id=${result.idCount}",
        "loc=${result.locCount}",
        "word=${result.wordCount}",
        "area=${result.area}",
        "coord=${result.coordinate.rawValue}",
        "chars=${charCount(result.text)}",
        "after=\"${result.text}\"",
    ).joinToString(" ")

    /**
     * Runs a sandbox script: `launch <channel> <store> <0|1>`, `save`,
     * `revenue`, `board`, `export`, each verb optionally `*N`, split by `;`.
     */
    fun runSandboxScript(script: String): DeepLinkSandboxIsolationLedger {
        var ledger = DeepLinkSandboxIsolationLedger()
        for (step in script.split(';').filter { it.isNotEmpty() }) {
            val words = step.split(' ').filter { it.isNotEmpty() }
            val head = words.firstOrNull()
                ?: throw DeepLinkSandboxScriptException(DeepLinkSandboxScriptException.Kind.BAD_COMMAND, step)
            val verbParts = head.split('*').filter { it.isNotEmpty() }
            var repeats = 1L
            if (verbParts.size == 2) {
                val count = parseNumber(verbParts[1])
                if (count == null || count <= 0L) {
                    throw DeepLinkSandboxScriptException(DeepLinkSandboxScriptException.Kind.BAD_COMMAND, step)
                }
                repeats = count
            } else if (verbParts.size != 1) {
                throw DeepLinkSandboxScriptException(DeepLinkSandboxScriptException.Kind.BAD_COMMAND, step)
            }
            val event: DeepLinkSandboxIsolationEvent = when (verbParts[0]) {
                "launch" -> {
                    if (words.size != 4) {
                        throw DeepLinkSandboxScriptException(DeepLinkSandboxScriptException.Kind.BAD_COMMAND, step)
                    }
                    val channel = DeepLinkSandboxBuildChannel.fromRaw(words[1])
                        ?: throw DeepLinkSandboxScriptException(DeepLinkSandboxScriptException.Kind.BAD_COMMAND, step)
                    val store = DeepLinkSandboxStoreEnvironment.fromRaw(words[2])
                        ?: throw DeepLinkSandboxScriptException(DeepLinkSandboxScriptException.Kind.BAD_COMMAND, step)
                    if (words[3] != "0" && words[3] != "1") {
                        throw DeepLinkSandboxScriptException(DeepLinkSandboxScriptException.Kind.BAD_COMMAND, step)
                    }
                    DeepLinkSandboxIsolationEvent.Launch(
                        DeepLinkSandboxLaunchSignals(
                            buildChannel = channel,
                            storeEnvironment = store,
                            reviewDemoRequested = words[3] == "1",
                        ),
                    )
                }
                "save" -> DeepLinkSandboxIsolationEvent.SaveWrite
                "revenue" -> DeepLinkSandboxIsolationEvent.RevenueEvent
                "board" -> DeepLinkSandboxIsolationEvent.LeaderboardUpload
                "export" -> DeepLinkSandboxIsolationEvent.ExportToMainSave
                else -> throw DeepLinkSandboxScriptException(DeepLinkSandboxScriptException.Kind.BAD_COMMAND, step)
            }
            if (verbParts[0] != "launch" && words.size != 1) {
                throw DeepLinkSandboxScriptException(DeepLinkSandboxScriptException.Kind.BAD_COMMAND, step)
            }
            var remaining = repeats
            while (remaining > 0L) {
                ledger = apply(event, ledger)
                remaining -= 1L
            }
        }
        return ledger
    }

    /**
     * Reads a share script: `region=...;lat=...;lon=...;text=...`, `text=` last
     * (the text runs to the end and may hold `;`).
     */
    fun parseShareScript(script: String): DeepLinkSandboxShareCardInput {
        var region = ""
        var lat: Long? = null
        var lon: Long? = null
        var rest = script
        while (rest.isNotEmpty()) {
            if (rest.startsWith("text=")) {
                return DeepLinkSandboxShareCardInput(
                    text = rest.substring(5),
                    regionName = region,
                    latitudeMicroDegrees = lat,
                    longitudeMicroDegrees = lon,
                )
            }
            val semicolon = rest.indexOf(';')
            if (semicolon < 0) {
                throw DeepLinkSandboxScriptException(DeepLinkSandboxScriptException.Kind.BAD_INPUT, script)
            }
            val field = rest.substring(0, semicolon)
            rest = rest.substring(semicolon + 1)
            when {
                field.startsWith("region=") -> region = field.substring(7)
                field.startsWith("lat=") -> lat = signedNumber(field.substring(4))
                field.startsWith("lon=") -> lon = signedNumber(field.substring(4))
                else -> throw DeepLinkSandboxScriptException(DeepLinkSandboxScriptException.Kind.BAD_INPUT, field)
            }
        }
        throw DeepLinkSandboxScriptException(DeepLinkSandboxScriptException.Kind.BAD_INPUT, script)
    }

    internal fun signedNumber(text: String): Long {
        if (text.startsWith("-")) {
            parseNumber(text.substring(1))?.let { return -it }
        }
        parseNumber(text)?.let { return it }
        throw DeepLinkSandboxScriptException(DeepLinkSandboxScriptException.Kind.BAD_INPUT, text)
    }

    fun runCase(item: DeepLinkSandboxAuditCase): String = when (item.kind) {
        DeepLinkSandboxCaseKind.DEEP_LINK -> format(
            sanitize(item.input, todayDayIndex = Registry.REFERENCE_TODAY_DAY_INDEX),
            id = item.id,
            raw = item.input,
        )
        DeepLinkSandboxCaseKind.SANDBOX -> format(runSandboxScript(item.input), id = item.id)
        DeepLinkSandboxCaseKind.SHARE -> format(redact(parseShareScript(item.input)), id = item.id)
    }

    fun referenceLines(): List<String> = Registry.standardAuditCases.map { runCase(it) }

    fun fnv1a64(text: String): ULong {
        var hash = 0xCBF2_9CE4_8422_2325uL
        for (byte in text.encodeToByteArray()) {
            hash = (hash xor (byte.toInt() and 0xFF).toULong()) * 0x0000_0100_0000_01B3uL
        }
        return hash
    }

    fun hex16Lower(value: ULong): String = value.toString(16).lowercase().padStart(16, '0')

    /** Every contract property the engine can check on itself; empty when sound. */
    fun selfCheck(): List<String> {
        val problems = ArrayList<String>()
        if (Registry.standardScenarios.size != 12) problems.add("scenarios")
        if (Registry.standardAuditCases.size != 18) problems.add("cases")
        if (Registry.allowedRegionIDs != IapEntitlementRegistry.regions.map { it.rawValue }) {
            problems.add("allowedRegionIDs drift")
        }
        if (Registry.allowedPackIDs != IapEntitlementRegistry.storeProductKinds.map { it.rawValue }) {
            problems.add("allowedPackIDs drift")
        }
        for (packID in Registry.allowedPackIDs) {
            val product = IapProduct.fromKey(packID)
            if (product == null || !product.isWellFormed || !product.isStoreProduct) {
                problems.add("non-storekit pack $packID")
            }
        }
        val ids = Registry.standardAuditCases.map { it.id }
        if (ids.toSet().size != ids.size) problems.add("duplicate case id")
        for (scenario in Registry.standardScenarios) {
            for (caseID in scenario.caseIDs) {
                if (caseID !in ids) problems.add("scenario ${scenario.id} names $caseID")
            }
        }
        val covered = Registry.standardScenarios.flatMap { it.caseIDs }.toSet()
        for (id in ids) {
            if (id !in covered) problems.add("case $id in no scenario")
        }
        try {
            val lines = referenceLines()
            for ((line, item) in lines.zip(Registry.standardAuditCases)) {
                if (line != item.expected) problems.add("line ${item.id}")
            }
            if (fnv1a64(lines.joinToString("\n")) != Registry.STANDARD_CASES_DIGEST_FNV1A64) {
                problems.add("digest")
            }
        } catch (_: DeepLinkSandboxScriptException) {
            problems.add("script error")
        }
        for (item in Registry.standardAuditCases) {
            if (item.kind != DeepLinkSandboxCaseKind.DEEP_LINK) continue
            val verdict = sanitize(item.input, todayDayIndex = Registry.REFERENCE_TODAY_DAY_INDEX)
            if (verdict.purchaseTriggered || verdict.saveSlotWritten) {
                problems.add("side effect ${item.id}")
            }
            if (verdict is DeepLinkSandboxLinkVerdict.Rejected) {
                if (verdict.landing != null || verdict.rejectedFallback != DeepLinkSandboxRejectedFallback.IGNORE_SILENTLY) {
                    problems.add("fallback ${item.id}")
                }
            }
        }
        for (environment in DeepLinkSandboxEnvironment.entries) {
            val rule = policy(environment)
            val isolated = environment == DeepLinkSandboxEnvironment.STORE_KIT_SANDBOX ||
                environment == DeepLinkSandboxEnvironment.APP_REVIEW_DEMO
            if (isolated && (
                    rule.revenueAnalyticsAllowed ||
                        rule.leaderboardUploadAllowed ||
                        rule.saveTarget != DeepLinkSandboxSaveTarget.PREVIEW_SLOT ||
                        rule.exportableToMainSave
                    )
            ) {
                problems.add("isolation ${environment.rawValue}")
            }
            if (rule.demoShowcaseUnlocked != (environment == DeepLinkSandboxEnvironment.APP_REVIEW_DEMO)) {
                problems.add("demo unlock ${environment.rawValue}")
            }
        }
        return problems
    }
}
