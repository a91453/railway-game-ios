package io.github.a91453.railwaygame

import android.content.Context
import android.content.SharedPreferences
import androidx.core.content.edit
import java.math.BigDecimal
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.CodingErrorAction
import java.nio.charset.StandardCharsets

/*
 * Decision 2090: the Android copy of iOS's decisions 1654 and 1796 engine
 * (Sources/GamePresentation/TrainAppearanceOverrideEngine.swift): deterministic
 * evaluation, application, resolution, safe fallback and auditing of the
 * appearance a player-built line wears, and the preference record's JSON codec
 * and stores.
 *
 * - A free single region allows a bought real line's appearance on the
 *   compatible custom lines of that region; lines not bought, other regions,
 *   the sandbox and Rovaniemi are locked.
 * - "Unlock All Maps" allows every compatible appearance on any map without a
 *   purchase of the real line in each world.
 * - A refund, leaving Family Sharing, another free region, a missing purchase,
 *   another train class or a retired id falls back to the default at display
 *   time WITHOUT deleting the stored choice; restoring access restores it.
 * - A payload of a newer schema is read-only: never overwritten or cleared.
 * - The game's rules and save format are never touched.
 *
 * Decision 2464: [SharedPreferencesTrainAppearancePreferenceStore] is iOS's
 * `UserDefaults` store, and [TrainAppearanceDesk] reads the live world's lines
 * (iOS `acquiredRealLineIDs(in:)` and `lineTargets(in:)`).
 *
 * Not ported, as Android has nothing they stand on: the save-library and
 * map-keyed store overloads, the world forms of `resolvedTrainSetKey` and
 * `lineSetKeys` (given here the targets and bought lines instead), and the 3D
 * model pack's worn layout.
 * [TrainAppearanceOverrideEngine.catalogIntegrityIssues] checks the 3D sets and
 * the real lines' stock only when given them, as Android has neither table.
 */

/** The effective appearance of one custom line at render or menu time. */
internal data class TrainAppearanceResolution(
    val lineID: Long,
    /** The appearance id recorded in preferences (`null` when unset). */
    val storedAppearanceID: String?,
    /** The active option when allowed (`null` means the default). */
    val effectiveOption: TrainAppearanceOption?,
    /** Gate verdict for the stored override (`null` when none is set). */
    val verdict: TrainAppearanceGateVerdict?,
    /** Set when a stored override fell back to the default. */
    val fallbackReason: TrainAppearanceFallbackReason?,
) {
    /** The 3D map's set key to draw this line with, `null` for the default. */
    val effectiveTrainSetKey: String? get() = effectiveOption?.trainSetKey

    val usesSystemDefault: Boolean get() = effectiveOption == null

    val didFallbackToSystemDefault: Boolean get() = verdict == TrainAppearanceGateVerdict.FALLBACK_TO_SYSTEM_DEFAULT_AFTER_REVOCATION
}

/** Outcome of putting an appearance on a custom line. */
internal data class TrainAppearanceApplyResult(
    val verdict: TrainAppearanceGateVerdict,
    val preferences: TrainAppearancePreferenceSnapshot,
    val appliedOption: TrainAppearanceOption?,
) {
    val didApply: Boolean get() = verdict.isAllowed && appliedOption != null
}

/** One stored override that fell back to the default (display only) or was pruned with its deleted line. */
internal data class TrainAppearanceFallbackEvent(
    val lineKey: String,
    val lineID: Long?,
    val previousAppearanceID: String,
    val reason: TrainAppearanceFallbackReason,
)

/**
 * Outcome of auditing a preference record. Decision 1796: only lines gone from
 * the world are pruned; every other fallback keeps its stored entry.
 */
internal data class TrainAppearanceSanitizationResult(
    val preferences: TrainAppearancePreferenceSnapshot,
    /** Line ids whose stored overrides remain in [preferences]. */
    val preservedLineIDs: List<Long>,
    /** Fallback and pruning diagnostics (display fallbacks keep their entries). */
    val revertedEntries: List<TrainAppearanceFallbackEvent>,
    /** Line keys actually removed from [preferences] (only lines not found). */
    val removedLineKeys: List<String> = emptyList(),
) {
    /** `true` only when stored entries were removed (deleted lines); a revocation alone changes nothing. */
    val didModifyPreferences: Boolean get() = removedLineKeys.isNotEmpty()
}

/** One row of the picker. */
internal data class TrainAppearanceMenuEntry(
    val option: TrainAppearanceOption,
    val verdict: TrainAppearanceGateVerdict,
    val isSelected: Boolean,
) {
    val id: String get() = option.id
    val isSelectable: Boolean get() = verdict.isAllowed
    val upsellProductKind: IapProductKind? get() = verdict.upsellProductKind

    fun statusText(language: AdvisorLanguage): String = verdict.message(language)
}

/** Everything the picker shows for one line. */
internal data class TrainAppearanceMenuSnapshot(
    val lineID: Long,
    val activeResolution: TrainAppearanceResolution,
    val availableOptions: List<TrainAppearanceMenuEntry>,
    val lockedOptions: List<TrainAppearanceMenuEntry>,
    val allOptions: List<TrainAppearanceMenuEntry>,
) {
    val showsAllRegionsUpsell: Boolean
        get() = lockedOptions.any { it.verdict == TrainAppearanceGateVerdict.LOCKED_REQUIRES_ALL_REGIONS_BUNDLE }

    /** Options compatible with the line (no structurally incompatible class, freight line or bought real line). */
    val compatibleOptions: List<TrainAppearanceMenuEntry>
        get() = allOptions.filter { it.verdict != TrainAppearanceGateVerdict.LOCKED_INCOMPATIBLE_LINE_OR_TRAIN_TYPE }

    /** Decision 1834: one region's rows of the picker. */
    data class RegionGroup(val region: IapRegion, val entries: List<TrainAppearanceMenuEntry>) {
        val id: IapRegion get() = region
    }

    /** Decision 1834: [compatibleOptions] by region, in the menu's order (this map's first); a region with none is left out. */
    val regionGroups: List<RegionGroup>
        get() {
            val entries = LinkedHashMap<IapRegion, MutableList<TrainAppearanceMenuEntry>>()
            for (entry in compatibleOptions) entries.getOrPut(entry.option.region) { mutableListOf() } += entry
            return entries.map { (region, rows) -> RegionGroup(region, rows) }
        }

    val storeUpsellProductTitle: TrainAppearanceLocalizedText get() = TrainAppearanceOverrideRegistry.STORE_PRODUCT_TITLE
}

// Preference codec & storage

/** Thrown when asked to serialize a read-only future-schema record. */
internal sealed class TrainAppearancePreferenceCodecError(message: String) : Exception(message) {
    data class UnsupportedFutureSchemaVersion(val version: Long) :
        TrainAppearancePreferenceCodecError("unsupportedFutureSchemaVersion($version)")
}

/**
 * Deterministic JSON codec for [TrainAppearancePreferenceSnapshot], byte for
 * byte Swift's `JSONEncoder` with sorted keys: keys in code-point order, `/`
 * written `\/`, control characters `\u00xx`, other characters as UTF-8. Reading
 * is Swift's `JSONDecoder`: a whole-valued number reads as an integer, the
 * first of two equal keys wins.
 */
internal object TrainAppearancePreferenceCodec {
    /** Only `schemaVersion` of serialized bytes, even if a newer schema changed or added other fields. */
    fun schemaVersion(data: ByteArray): Long? {
        if (data.isEmpty()) return null
        val root = TrainAppearanceJson.parseOrNull(data) as? Map<*, *> ?: return null
        return TrainAppearanceJson.integer(root["schemaVersion"])
    }

    /** `true` when [data] carries a `schemaVersion` newer than this build supports. */
    fun isFutureSchemaPayload(data: ByteArray): Boolean {
        val version = schemaVersion(data) ?: return false
        return version > TrainAppearancePreferenceSnapshot.CURRENT_SCHEMA_VERSION
    }

    fun encode(snapshot: TrainAppearancePreferenceSnapshot): ByteArray {
        if (snapshot.schemaVersion > TrainAppearancePreferenceSnapshot.CURRENT_SCHEMA_VERSION) {
            throw TrainAppearancePreferenceCodecError.UnsupportedFutureSchemaVersion(snapshot.schemaVersion)
        }
        val normalized = TrainAppearancePreferenceSnapshot(
            TrainAppearancePreferenceSnapshot.CURRENT_SCHEMA_VERSION, snapshot.overridesByLineKey,
        )
        val out = StringBuilder("{\"overridesByLineKey\":{")
        normalized.overridesByLineKey.entries.sortedWith { a, b -> TrainAppearanceJson.compareKeys(a.key, b.key) }
            .forEachIndexed { index, (key, value) ->
                if (index > 0) out.append(',')
                TrainAppearanceJson.writeString(out, key)
                out.append(':')
                TrainAppearanceJson.writeString(out, value)
            }
        out.append("},\"schemaVersion\":").append(normalized.schemaVersion).append('}')
        return out.toString().toByteArray(StandardCharsets.UTF_8)
    }

    /**
     * Empty bytes are `Empty`; a newer schema is read-only
     * `UnsupportedFutureSchemaVersion`, keeping the bytes and the version; an
     * older or invalid schema and corrupt JSON recover to empty; a valid current
     * schema is `Loaded`, keeping non-empty keys (non-integer ones untouched,
     * ignored by the typed line-id view).
     */
    fun decode(data: ByteArray): TrainAppearancePreferenceLoadResult {
        if (data.isEmpty()) {
            return TrainAppearancePreferenceLoadResult(TrainAppearancePreferenceSnapshot.EMPTY, TrainAppearancePreferenceLoadStatus.Empty)
        }
        val version = schemaVersion(data)
        if (version != null) {
            if (version > TrainAppearancePreferenceSnapshot.CURRENT_SCHEMA_VERSION) {
                return TrainAppearancePreferenceLoadResult(
                    TrainAppearancePreferenceSnapshot(version, emptyMap()),
                    TrainAppearancePreferenceLoadStatus.UnsupportedFutureSchemaVersion(version),
                    data.copyOf(),
                )
            }
            if (version < TrainAppearancePreferenceSnapshot.CURRENT_SCHEMA_VERSION) {
                return TrainAppearancePreferenceLoadResult(
                    TrainAppearancePreferenceSnapshot.EMPTY,
                    TrainAppearancePreferenceLoadStatus.RecoveredUnsupportedSchemaVersion(version),
                )
            }
        }
        val overrides = decodeOverrides(data) ?: return TrainAppearancePreferenceLoadResult(
            TrainAppearancePreferenceSnapshot.EMPTY, TrainAppearancePreferenceLoadStatus.RecoveredCorruptPayload,
        )
        val snapshot = TrainAppearancePreferenceSnapshot(TrainAppearancePreferenceSnapshot.CURRENT_SCHEMA_VERSION, overrides)
        return TrainAppearancePreferenceLoadResult(snapshot, TrainAppearancePreferenceLoadStatus.Loaded)
    }

    fun decodeSnapshotOrEmpty(data: ByteArray): TrainAppearancePreferenceSnapshot = decode(data).snapshot

    /** The whole record as Swift's synthesized decoder reads it: both fields, an integer and strings. */
    private fun decodeOverrides(data: ByteArray): Map<String, String>? {
        val root = TrainAppearanceJson.parseOrNull(data) as? Map<*, *> ?: return null
        TrainAppearanceJson.integer(root["schemaVersion"]) ?: return null
        val overrides = root["overridesByLineKey"] as? Map<*, *> ?: return null
        val result = LinkedHashMap<String, String>()
        for ((key, value) in overrides) result[key as String] = value as? String ?: return null
        return result
    }
}

/** The small JSON reader and writer the codec needs (no JSON library ships with the app's JVM tests). */
private object TrainAppearanceJson {
    /** JSON's `null`, told apart from a missing key. */
    object Null

    private class Malformed : Exception()

    /** Objects as maps, arrays as lists, numbers as [BigDecimal]; `null` when not JSON or not UTF-8. */
    fun parseOrNull(bytes: ByteArray): Any? = try {
        val text = StandardCharsets.UTF_8.newDecoder()
            .onMalformedInput(CodingErrorAction.REPORT)
            .onUnmappableCharacter(CodingErrorAction.REPORT)
            .decode(ByteBuffer.wrap(bytes)).toString()
        Parser(text).document()
    } catch (_: CharacterCodingException) {
        null
    } catch (_: Malformed) {
        null
    }

    /** A number Swift's decoder reads as an `Int`, else `null`. */
    fun integer(value: Any?): Long? {
        if (value !is BigDecimal) return null
        val whole = try {
            value.toBigIntegerExact()
        } catch (_: ArithmeticException) {
            return null
        }
        return if (whole.bitLength() < 64) whole.toLong() else null
    }

    fun compareKeys(a: String, b: String): Int {
        val left = a.codePoints().toArray()
        val right = b.codePoints().toArray()
        for (i in 0 until minOf(left.size, right.size)) if (left[i] != right[i]) return left[i].compareTo(right[i])
        return left.size.compareTo(right.size)
    }

    fun writeString(out: StringBuilder, text: String) {
        out.append('"')
        for (c in text) {
            when (c) {
                '"' -> out.append("\\\"")
                '\\' -> out.append("\\\\")
                '/' -> out.append("\\/")
                '\b' -> out.append("\\b")
                '\u000C' -> out.append("\\f")
                '\n' -> out.append("\\n")
                '\r' -> out.append("\\r")
                '\t' -> out.append("\\t")
                else -> if (c.code < 0x20) out.append("\\u").append(c.code.toString(16).padStart(4, '0')) else out.append(c)
            }
        }
        out.append('"')
    }

    private class Parser(private val s: String) {
        private var i = 0

        /** How deep the arrays and objects open now; Swift's decoder refuses more than 512. */
        private var depth = 0

        private fun enter() {
            if (++depth > 512) throw Malformed()
        }

        fun document(): Any {
            space()
            val value = value()
            space()
            if (i != s.length) throw Malformed()
            return value
        }

        private fun space() {
            while (i < s.length && (s[i] == ' ' || s[i] == '\t' || s[i] == '\n' || s[i] == '\r')) i++
        }

        private fun value(): Any {
            if (i >= s.length) throw Malformed()
            return when (s[i]) {
                '{' -> obj()
                '[' -> array()
                '"' -> string()
                't' -> literal("true", true)
                'f' -> literal("false", false)
                'n' -> literal("null", Null)
                else -> number()
            }
        }

        private fun literal(word: String, value: Any): Any {
            if (!s.startsWith(word, i)) throw Malformed()
            i += word.length
            return value
        }

        private fun obj(): Map<String, Any> {
            i++
            enter()
            val result = LinkedHashMap<String, Any>()
            space()
            if (i < s.length && s[i] == '}') {
                i++
                depth--
                return result
            }
            while (true) {
                space()
                if (i >= s.length || s[i] != '"') throw Malformed()
                val key = string()
                space()
                if (i >= s.length || s[i] != ':') throw Malformed()
                i++
                space()
                val value = value()
                if (key !in result) result[key] = value
                space()
                if (i >= s.length) throw Malformed()
                when (s[i++]) {
                    ',' -> continue
                    '}' -> {
                        depth--
                        return result
                    }
                    else -> throw Malformed()
                }
            }
        }

        private fun array(): List<Any> {
            i++
            enter()
            val result = mutableListOf<Any>()
            space()
            if (i < s.length && s[i] == ']') {
                i++
                depth--
                return result
            }
            while (true) {
                space()
                result += value()
                space()
                if (i >= s.length) throw Malformed()
                when (s[i++]) {
                    ',' -> continue
                    ']' -> {
                        depth--
                        return result
                    }
                    else -> throw Malformed()
                }
            }
        }

        private fun string(): String {
            i++
            val out = StringBuilder()
            while (true) {
                if (i >= s.length) throw Malformed()
                val c = s[i++]
                when {
                    c == '"' -> return out.toString()
                    c == '\\' -> {
                        if (i >= s.length) throw Malformed()
                        when (s[i++]) {
                            '"' -> out.append('"')
                            '\\' -> out.append('\\')
                            '/' -> out.append('/')
                            'b' -> out.append('\b')
                            'f' -> out.append('\u000C')
                            'n' -> out.append('\n')
                            'r' -> out.append('\r')
                            't' -> out.append('\t')
                            'u' -> {
                                if (i + 4 > s.length) throw Malformed()
                                val code = s.substring(i, i + 4).toIntOrNull(16) ?: throw Malformed()
                                out.append(code.toChar())
                                i += 4
                            }
                            else -> throw Malformed()
                        }
                    }
                    c.code < 0x20 -> throw Malformed()
                    else -> out.append(c)
                }
            }
        }

        private fun number(): BigDecimal {
            val match = NUMBER.matchAt(s, i) ?: throw Malformed()
            i += match.value.length
            return BigDecimal(match.value)
        }
    }

    private val NUMBER = Regex("""-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?""")
}

/** Persistence of the appearance overrides beside the game's saves, never in them. */
internal interface TrainAppearancePreferenceStore {
    fun load(storageKey: String): TrainAppearancePreferenceLoadResult

    fun save(snapshot: TrainAppearancePreferenceSnapshot, storageKey: String)

    fun clear(storageKey: String)

    fun load(): TrainAppearancePreferenceLoadResult = load(TrainAppearanceOverrideRegistry.DEFAULT_STORAGE_KEY)

    fun save(snapshot: TrainAppearancePreferenceSnapshot) = save(snapshot, TrainAppearanceOverrideRegistry.DEFAULT_STORAGE_KEY)

    fun clear() = clear(TrainAppearanceOverrideRegistry.DEFAULT_STORAGE_KEY)

    /** Swift's `load(forSaveRow:)`: `Empty` for a missing or blank row, so an unsaved game never reads another's. */
    fun loadForSaveRow(gameRow: String?): TrainAppearancePreferenceLoadResult {
        val key = saveRowStorageKey(gameRow)
            ?: return TrainAppearancePreferenceLoadResult(TrainAppearancePreferenceSnapshot.EMPTY, TrainAppearancePreferenceLoadStatus.Empty)
        return load(key)
    }

    /** Swift's `save(_:forSaveRow:)`: nothing for a missing or blank row. */
    fun saveForSaveRow(snapshot: TrainAppearancePreferenceSnapshot, gameRow: String?) {
        val key = saveRowStorageKey(gameRow) ?: return
        save(snapshot, key)
    }

    /** Swift's `clear(forSaveRow:)`: nothing for a missing or blank row. */
    fun clearForSaveRow(gameRow: String?) {
        val key = saveRowStorageKey(gameRow) ?: return
        clear(key)
    }

    companion object {
        /**
         * Decision 1801: the save row's storage key (`row:<gameRow>`), so
         * separate saves on the same map never share or prune each other's
         * overrides; `null` for a missing or blank row.
         */
        fun saveRowStorageKey(gameRow: String?): String? {
            val trimmed = gameRow?.let(::trainAppearanceTrimmed)
            if (trimmed.isNullOrEmpty()) return null
            return if (trimmed.startsWith("row:")) trimmed else "row:$trimmed"
        }
    }
}

/** Encoded payloads kept by [TrainAppearanceOverrideRegistry.userDefaultsKey], wherever they lie; an implementation only reads and writes them. */
internal abstract class PayloadTrainAppearancePreferenceStore : TrainAppearancePreferenceStore {
    protected abstract fun read(key: String): ByteArray?

    /** `null` takes the payload away. */
    protected abstract fun write(key: String, payload: ByteArray?)

    @Synchronized
    override fun load(storageKey: String): TrainAppearancePreferenceLoadResult {
        val data = read(TrainAppearanceOverrideRegistry.userDefaultsKey(storageKey))
            ?: return TrainAppearancePreferenceLoadResult(TrainAppearancePreferenceSnapshot.EMPTY, TrainAppearancePreferenceLoadStatus.Empty)
        return TrainAppearancePreferenceCodec.decode(data)
    }

    @Synchronized
    override fun save(snapshot: TrainAppearancePreferenceSnapshot, storageKey: String) {
        if (snapshot.schemaVersion > TrainAppearancePreferenceSnapshot.CURRENT_SCHEMA_VERSION) return
        val key = TrainAppearanceOverrideRegistry.userDefaultsKey(storageKey)
        val encoded = if (snapshot.isEmpty) {
            null
        } else {
            try {
                TrainAppearancePreferenceCodec.encode(snapshot)
            } catch (_: TrainAppearancePreferenceCodecError) {
                return
            }
        }
        val existing = read(key)
        if (existing != null && TrainAppearancePreferenceCodec.isFutureSchemaPayload(existing)) return
        write(key, encoded)
    }

    @Synchronized
    override fun clear(storageKey: String) = write(TrainAppearanceOverrideRegistry.userDefaultsKey(storageKey), null)
}

/** A thread-safe in-memory store of encoded payloads, for deterministic side-effect-free tests. */
internal class InMemoryTrainAppearancePreferenceStore : PayloadTrainAppearancePreferenceStore() {
    private val payloads = HashMap<String, ByteArray>()

    override fun read(key: String): ByteArray? = payloads[key]

    override fun write(key: String, payload: ByteArray?) {
        if (payload != null) payloads[key] = payload else payloads.remove(key)
    }

    /** The raw serialized bytes, for tests. */
    @Synchronized
    fun rawPayload(storageKey: String = TrainAppearanceOverrideRegistry.DEFAULT_STORAGE_KEY): ByteArray? =
        payloads[TrainAppearanceOverrideRegistry.userDefaultsKey(storageKey)]?.copyOf()

    /** Puts raw bytes in directly (corrupt JSON, a future schema), for tests. */
    @Synchronized
    fun setRawPayload(data: ByteArray?, storageKey: String = TrainAppearanceOverrideRegistry.DEFAULT_STORAGE_KEY) {
        val key = TrainAppearanceOverrideRegistry.userDefaultsKey(storageKey)
        if (data != null) payloads[key] = data.copyOf() else payloads.remove(key)
    }
}

/**
 * Decision 2464: the device's own record, iOS's `UserDefaults` store: the same
 * JSON under the same keys, in a preference file of its own. Nothing of it is
 * in a save.
 */
internal class SharedPreferencesTrainAppearancePreferenceStore(
    private val prefs: SharedPreferences,
) : PayloadTrainAppearancePreferenceStore() {
    constructor(context: Context) : this(context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE))

    override fun read(key: String): ByteArray? = try {
        prefs.getString(key, null)?.encodeToByteArray()
    } catch (_: ClassCastException) {
        // Not a text: nothing this class wrote.
        null
    }

    override fun write(key: String, payload: ByteArray?) = prefs.edit {
        if (payload != null) putString(key, payload.decodeToString()) else remove(key)
    }

    companion object {
        const val PREFS_NAME = "along_the_line_train_appearance"
    }
}

// The engine

/** Evaluates, applies, queries, resolves and audits custom-line real-train appearance overrides. */
internal object TrainAppearanceOverrideEngine {
    // Built-in catalogue lookups (decision 1851)

    /** The built-in catalogue in each region's menu order, made once; `null` is a map of no region. */
    private val menuOrders: Map<IapRegion?, List<TrainAppearanceOption>> by lazy {
        val catalog = TrainAppearanceOverrideRegistry.CATALOG
        buildMap { for (region in listOf<IapRegion?>(null) + IapRegion.entries) put(region, sortedForMenu(catalog, region)) }
    }

    /** Whether [catalog] is the built-in one itself, told by its identity and not its contents. */
    private fun isBuiltIn(catalog: List<TrainAppearanceOption>): Boolean = catalog === TrainAppearanceOverrideRegistry.CATALOG

    /** The option [id] of [catalog]: looked up in the built-in one, searched for in any other. */
    private fun option(id: String, catalog: List<TrainAppearanceOption>): TrainAppearanceOption? =
        if (isBuiltIn(catalog)) TrainAppearanceOverrideRegistry.CATALOG_BY_ID[id] else catalog.firstOrNull { it.id == id }

    /** [catalog] with [region]'s options first, then by region, else in its own order. */
    private fun menuOrder(catalog: List<TrainAppearanceOption>, region: IapRegion?): List<TrainAppearanceOption> =
        if (isBuiltIn(catalog)) menuOrders.getValue(region) else sortedForMenu(catalog, region)

    private fun sortedForMenu(catalog: List<TrainAppearanceOption>, region: IapRegion?): List<TrainAppearanceOption> =
        catalog.sortedWith(compareBy<TrainAppearanceOption>({ if (it.region == region) 0 else 1 }, { it.region.order }))

    // Gate evaluation

    /**
     * Whether [option] can go on [target] (decision 1796, in this order):
     * structural compatibility first (never an upsell for an incompatible
     * class, a freight line or a bought real line, unless the option's rule
     * allows one, decision 2450); with the unlock, allowed
     * with no purchase check, same region or mixed (also on maps of no region);
     * without it, a map of no region, another region or an unentitled one needs
     * the unlock; the same entitled region needs the real line (or one of its
     * alternates) bought in this world; otherwise allowed.
     */
    fun evaluateOption(
        option: TrainAppearanceOption,
        target: TrainAppearanceLineTarget,
        entitlement: TrainAppearanceEntitlementContext,
        acquiredRealLineIDs: Set<String>,
    ): TrainAppearanceGateVerdict {
        if (target.isFreightLine) return TrainAppearanceGateVerdict.LOCKED_INCOMPATIBLE_LINE_OR_TRAIN_TYPE
        if (!option.compatibility.isCompatible(target)) return TrainAppearanceGateVerdict.LOCKED_INCOMPATIBLE_LINE_OR_TRAIN_TYPE

        val isSameRegion = target.region == option.region
        if (entitlement.allRegionsBundleActive) {
            return if (isSameRegion) TrainAppearanceGateVerdict.ALLOWED_SAME_REGION else TrainAppearanceGateVerdict.ALLOWED_CROSS_REGION_MIX
        }
        val targetRegion = target.region
        if (targetRegion == null || targetRegion != option.region || option.region !in entitlement.entitledRegions) {
            return TrainAppearanceGateVerdict.LOCKED_REQUIRES_ALL_REGIONS_BUNDLE
        }
        if (!option.isUnlocked(acquiredRealLineIDs)) return TrainAppearanceGateVerdict.LOCKED_REQUIRES_REAL_LINE_ACQUISITION
        return TrainAppearanceGateVerdict.ALLOWED_SAME_REGION
    }

    // Apply & clear

    /** Sets [appearanceID] on the line; a locked or unknown option leaves [preferences] as they were. */
    fun applyOverride(
        appearanceID: String,
        target: TrainAppearanceLineTarget,
        preferences: TrainAppearancePreferenceSnapshot,
        entitlement: TrainAppearanceEntitlementContext,
        acquiredRealLineIDs: Set<String>,
        catalog: List<TrainAppearanceOption> = TrainAppearanceOverrideRegistry.CATALOG,
    ): TrainAppearanceApplyResult {
        val option = option(trainAppearanceTrimmed(appearanceID), catalog)
            ?: return TrainAppearanceApplyResult(TrainAppearanceGateVerdict.FALLBACK_TO_SYSTEM_DEFAULT_AFTER_REVOCATION, preferences, null)
        val verdict = evaluateOption(option, target, entitlement, acquiredRealLineIDs)
        if (!verdict.isAllowed) return TrainAppearanceApplyResult(verdict, preferences, null)
        return TrainAppearanceApplyResult(verdict, preferences.settingOverride(option.id, target.lineID), option)
    }

    /** Removes the line's stored override (back to the default). */
    fun clearOverride(lineID: Long, preferences: TrainAppearancePreferenceSnapshot): TrainAppearancePreferenceSnapshot =
        preferences.clearingOverride(lineID)

    // Resolution & safe fallback

    /** The line's effective appearance; anything no longer allowed falls back to the default without failing. */
    fun resolvedAppearance(
        target: TrainAppearanceLineTarget,
        preferences: TrainAppearancePreferenceSnapshot,
        entitlement: TrainAppearanceEntitlementContext,
        acquiredRealLineIDs: Set<String>,
        catalog: List<TrainAppearanceOption> = TrainAppearanceOverrideRegistry.CATALOG,
    ): TrainAppearanceResolution {
        val storedID = preferences.overrideID(target.lineID)
            ?: return TrainAppearanceResolution(target.lineID, null, null, null, null)
        val option = option(storedID, catalog) ?: return TrainAppearanceResolution(
            target.lineID, storedID, null,
            TrainAppearanceGateVerdict.FALLBACK_TO_SYSTEM_DEFAULT_AFTER_REVOCATION,
            TrainAppearanceFallbackReason.UNKNOWN_OR_RETIRED_APPEARANCE_ID,
        )
        val verdict = evaluateOption(option, target, entitlement, acquiredRealLineIDs)
        if (verdict.isAllowed) return TrainAppearanceResolution(target.lineID, storedID, option, verdict, null)

        val reason = when (verdict) {
            TrainAppearanceGateVerdict.LOCKED_REQUIRES_ALL_REGIONS_BUNDLE -> if (entitlement.hasRevocation) {
                TrainAppearanceFallbackReason.ENTITLEMENT_REVOKED_OR_DOWNGRADED
            } else {
                TrainAppearanceFallbackReason.CROSS_REGION_REQUIRES_ALL_REGIONS_BUNDLE
            }
            TrainAppearanceGateVerdict.LOCKED_REQUIRES_REAL_LINE_ACQUISITION -> TrainAppearanceFallbackReason.SOURCE_REAL_LINE_NOT_ACQUIRED
            TrainAppearanceGateVerdict.LOCKED_INCOMPATIBLE_LINE_OR_TRAIN_TYPE -> TrainAppearanceFallbackReason.INCOMPATIBLE_LINE_OR_TRAIN_TYPE
            TrainAppearanceGateVerdict.FALLBACK_TO_SYSTEM_DEFAULT_AFTER_REVOCATION,
            TrainAppearanceGateVerdict.ALLOWED_SAME_REGION,
            TrainAppearanceGateVerdict.ALLOWED_CROSS_REGION_MIX,
            -> TrainAppearanceFallbackReason.ENTITLEMENT_REVOKED_OR_DOWNGRADED
        }
        return TrainAppearanceResolution(
            target.lineID, storedID, null, TrainAppearanceGateVerdict.FALLBACK_TO_SYSTEM_DEFAULT_AFTER_REVOCATION, reason,
        )
    }

    /**
     * Removes ONLY integer line keys whose lines are gone from [existingLineKeys];
     * revocation, a missing purchase, another class, a retired id and
     * non-integer keys all stay, so restoring access restores every override.
     */
    fun prunedPreferences(
        preferences: TrainAppearancePreferenceSnapshot,
        existingLineKeys: Set<String>,
    ): TrainAppearancePreferenceSnapshot {
        val kept = LinkedHashMap<String, String>()
        for ((lineKey, appearanceID) in preferences.overridesByLineKey) {
            if (trainAppearanceLineID(lineKey) != null && lineKey !in existingLineKeys) continue
            kept[lineKey] = appearanceID
        }
        return TrainAppearancePreferenceSnapshot(preferences.schemaVersion, kept)
    }

    /** Typed line-id form of [prunedPreferences]. */
    fun prunedPreferencesForLineIDs(
        preferences: TrainAppearancePreferenceSnapshot,
        existingLineIDs: Set<Long>,
    ): TrainAppearancePreferenceSnapshot = prunedPreferences(preferences, existingLineIDs.map { it.toString() }.toSet())

    /**
     * Audits stored overrides against each line's [targets]: only integer keys
     * of lines no longer there are pruned ([TrainAppearanceSanitizationResult.removedLineKeys]);
     * display-only fallbacks stay stored and are reported for diagnostics.
     */
    fun sanitizedPreferences(
        preferences: TrainAppearancePreferenceSnapshot,
        targets: Map<Long, TrainAppearanceLineTarget>,
        entitlement: TrainAppearanceEntitlementContext,
        acquiredRealLineIDs: Set<String>,
        catalog: List<TrainAppearanceOption> = TrainAppearanceOverrideRegistry.CATALOG,
    ): TrainAppearanceSanitizationResult {
        val kept = LinkedHashMap<String, String>()
        val preserved = mutableListOf<Long>()
        val reverted = mutableListOf<TrainAppearanceFallbackEvent>()
        val removed = mutableListOf<String>()

        for (lineKey in preferences.overridesByLineKey.keys.sorted()) {
            val appearanceID = preferences.overridesByLineKey.getValue(lineKey)
            val lineID = trainAppearanceLineID(lineKey)
            if (lineID == null) {
                kept[lineKey] = appearanceID
                reverted += TrainAppearanceFallbackEvent(lineKey, null, appearanceID, TrainAppearanceFallbackReason.INVALID_LINE_KEY)
                continue
            }
            val target = targets[lineID]
            if (target == null) {
                removed += lineKey
                reverted += TrainAppearanceFallbackEvent(lineKey, lineID, appearanceID, TrainAppearanceFallbackReason.LINE_NOT_FOUND)
                continue
            }
            // Kept whatever the entitlement, purchase, class or catalogue says now.
            kept[lineKey] = appearanceID
            preserved += lineID
            val resolution = resolvedAppearance(target, preferences, entitlement, acquiredRealLineIDs, catalog)
            if (resolution.effectiveOption == null) {
                reverted += TrainAppearanceFallbackEvent(
                    lineKey, lineID, appearanceID,
                    resolution.fallbackReason ?: TrainAppearanceFallbackReason.ENTITLEMENT_REVOKED_OR_DOWNGRADED,
                )
            }
        }
        return TrainAppearanceSanitizationResult(
            TrainAppearancePreferenceSnapshot(preferences.schemaVersion, kept), preserved.sorted(), reverted, removed,
        )
    }

    /**
     * The region-level audit for an entitlement change before each line's
     * target is known: never deletes a stored entry, reports display-only
     * fallbacks.
     */
    fun sanitizedPreferences(
        preferences: TrainAppearancePreferenceSnapshot,
        currentRegion: IapRegion?,
        entitlement: TrainAppearanceEntitlementContext,
        acquiredRealLineIDs: Set<String>,
        catalog: List<TrainAppearanceOption> = TrainAppearanceOverrideRegistry.CATALOG,
    ): TrainAppearanceSanitizationResult {
        val byID = if (isBuiltIn(catalog)) TrainAppearanceOverrideRegistry.CATALOG_BY_ID else catalog.associateBy { it.id }
        val kept = LinkedHashMap<String, String>()
        val preserved = mutableListOf<Long>()
        val reverted = mutableListOf<TrainAppearanceFallbackEvent>()

        for (lineKey in preferences.overridesByLineKey.keys.sorted()) {
            val appearanceID = preferences.overridesByLineKey.getValue(lineKey)
            kept[lineKey] = appearanceID
            val lineID = trainAppearanceLineID(lineKey)
            if (lineID == null) {
                reverted += TrainAppearanceFallbackEvent(lineKey, null, appearanceID, TrainAppearanceFallbackReason.INVALID_LINE_KEY)
                continue
            }
            preserved += lineID
            val option = byID[appearanceID]
            if (option == null) {
                reverted += TrainAppearanceFallbackEvent(
                    lineKey, lineID, appearanceID, TrainAppearanceFallbackReason.UNKNOWN_OR_RETIRED_APPEARANCE_ID,
                )
                continue
            }
            if (!entitlement.allRegionsBundleActive) {
                val isSameEntitledRegion = currentRegion == option.region && option.region in entitlement.entitledRegions
                if (!isSameEntitledRegion) {
                    val reason = if (entitlement.hasRevocation) {
                        TrainAppearanceFallbackReason.ENTITLEMENT_REVOKED_OR_DOWNGRADED
                    } else {
                        TrainAppearanceFallbackReason.CROSS_REGION_REQUIRES_ALL_REGIONS_BUNDLE
                    }
                    reverted += TrainAppearanceFallbackEvent(lineKey, lineID, appearanceID, reason)
                    continue
                }
                if (!option.isUnlocked(acquiredRealLineIDs)) {
                    reverted += TrainAppearanceFallbackEvent(
                        lineKey, lineID, appearanceID, TrainAppearanceFallbackReason.SOURCE_REAL_LINE_NOT_ACQUIRED,
                    )
                }
            }
        }
        return TrainAppearanceSanitizationResult(
            TrainAppearancePreferenceSnapshot(preferences.schemaVersion, kept), preserved.sorted(), reverted, emptyList(),
        )
    }

    // Queries

    /** The picker for [target], this map's region first, each region in catalogue order. */
    fun menuSnapshot(
        target: TrainAppearanceLineTarget,
        preferences: TrainAppearancePreferenceSnapshot,
        entitlement: TrainAppearanceEntitlementContext,
        acquiredRealLineIDs: Set<String>,
        catalog: List<TrainAppearanceOption> = TrainAppearanceOverrideRegistry.CATALOG,
    ): TrainAppearanceMenuSnapshot {
        val resolution = resolvedAppearance(target, preferences, entitlement, acquiredRealLineIDs, catalog)
        val activeID = resolution.effectiveOption?.id
        val available = mutableListOf<TrainAppearanceMenuEntry>()
        val locked = mutableListOf<TrainAppearanceMenuEntry>()
        val all = mutableListOf<TrainAppearanceMenuEntry>()
        for (option in menuOrder(catalog, target.region)) {
            val verdict = evaluateOption(option, target, entitlement, acquiredRealLineIDs)
            val entry = TrainAppearanceMenuEntry(option, verdict, activeID == option.id)
            all += entry
            if (verdict.isAllowed) available += entry else locked += entry
        }
        return TrainAppearanceMenuSnapshot(target.lineID, resolution, available, locked, all)
    }

    fun availableOptions(
        target: TrainAppearanceLineTarget,
        entitlement: TrainAppearanceEntitlementContext,
        acquiredRealLineIDs: Set<String>,
        catalog: List<TrainAppearanceOption> = TrainAppearanceOverrideRegistry.CATALOG,
    ): List<TrainAppearanceMenuEntry> =
        menuSnapshot(target, TrainAppearancePreferenceSnapshot.EMPTY, entitlement, acquiredRealLineIDs, catalog).availableOptions

    fun lockedOptions(
        target: TrainAppearanceLineTarget,
        entitlement: TrainAppearanceEntitlementContext,
        acquiredRealLineIDs: Set<String>,
        catalog: List<TrainAppearanceOption> = TrainAppearanceOverrideRegistry.CATALOG,
    ): List<TrainAppearanceMenuEntry> =
        menuSnapshot(target, TrainAppearancePreferenceSnapshot.EMPTY, entitlement, acquiredRealLineIDs, catalog).lockedOptions

    // The world forms, given the line's target and the bought lines

    /**
     * Swift's `resolvedTrainSetKey(for:in:region:preferences:entitlement:)` with
     * the line's [target] (`null`: no such line) and the world's bought real
     * lines given: the set key to draw it with, `null` for its default.
     */
    fun resolvedTrainSetKey(
        lineID: Long,
        target: TrainAppearanceLineTarget?,
        acquiredRealLineIDs: Set<String>,
        preferences: TrainAppearancePreferenceSnapshot,
        entitlement: TrainAppearanceEntitlementContext,
        catalog: List<TrainAppearanceOption> = TrainAppearanceOverrideRegistry.CATALOG,
    ): String? {
        if (preferences.overrideID(lineID) == null || target == null) return null
        val acquired = if (entitlement.allRegionsBundleActive) emptySet() else acquiredRealLineIDs
        return resolvedAppearance(target, preferences, entitlement, acquired, catalog).effectiveTrainSetKey
    }

    /**
     * Swift's `lineSetKeys(in:region:chosen:entitlement:)` with every line's
     * [targets] and the bought real lines given: the effective set key of each
     * chosen line that may wear it.
     */
    fun lineSetKeys(
        targets: Map<Long, TrainAppearanceLineTarget>,
        acquiredRealLineIDs: Set<String>,
        chosen: Map<Long, String>,
        entitlement: TrainAppearanceEntitlementContext,
        catalog: List<TrainAppearanceOption> = TrainAppearanceOverrideRegistry.CATALOG,
    ): Map<Long, String> {
        if (chosen.isEmpty()) return emptyMap()
        val preferences = TrainAppearancePreferenceSnapshot.of(chosen)
        val resolved = LinkedHashMap<Long, String>()
        for ((lineID, target) in targets) {
            if (preferences.overrideID(lineID) == null) continue
            val key = resolvedAppearance(target, preferences, entitlement, acquiredRealLineIDs, catalog).effectiveTrainSetKey
            if (key != null) resolved[lineID] = key
        }
        return resolved
    }

    // Trademark & catalogue audits

    /** Every forbidden operator or brand mark (3A + 5A, decision 1110 §7) found in [text]. */
    fun trademarkViolations(text: String): List<String> {
        val lowered = text.lowercase()
        val violations = mutableListOf<String>()
        for (term in TrainAppearanceOverrideRegistry.FORBIDDEN_TRADEMARK_SUBSTRINGS) {
            if (term.lowercase() in lowered) violations += term
        }
        val scalars = lowered.codePoints().toArray()
        for (acronym in TrainAppearanceOverrideRegistry.FORBIDDEN_TRADEMARK_ACRONYMS) {
            val needle = acronym.lowercase().codePoints().toArray()
            if (needle.isEmpty() || scalars.size < needle.size) continue
            var matched = false
            for (start in 0..(scalars.size - needle.size)) {
                val end = start + needle.size
                if (!needle.indices.all { scalars[start + it] == needle[it] }) continue
                val leftIsLetter = start > 0 && isASCIILetter(scalars[start - 1])
                val rightIsLetter = end < scalars.size && isASCIILetter(scalars[end])
                if (!leftIsLetter && !rightIsLetter) {
                    matched = true
                    break
                }
            }
            if (matched) violations += acronym
        }
        return violations
    }

    /**
     * The catalogue's completeness, uniqueness and trademark hygiene; empty
     * when it passes. iOS also checks each set key against its 3D sets and each
     * real line's own stock: here those are checked only when [trainSetKeyExists]
     * and [realLineSetKeys] (primary key first) are given.
     */
    fun catalogIntegrityIssues(
        catalog: List<TrainAppearanceOption> = TrainAppearanceOverrideRegistry.CATALOG,
        trainSetKeyExists: ((String) -> Boolean)? = null,
        realLineSetKeys: ((String) -> List<String>)? = null,
    ): List<String> {
        val issues = mutableListOf<String>()
        val seenIDs = HashSet<String>()
        val seenDisplayKeys = HashSet<String>()
        val represented = HashSet<IapRegion>()

        for (option in catalog) {
            if (option.id.isEmpty()) {
                issues += "Empty option ID"
            } else if (!seenIDs.add(option.id)) {
                issues += "Duplicate option ID: ${option.id}"
            }
            if (option.displayKey.isEmpty()) {
                issues += "Empty displayKey for ${option.id}"
            } else if (!seenDisplayKeys.add(option.displayKey)) {
                issues += "Duplicate displayKey: ${option.displayKey}"
            }
            represented += option.region

            if (trainSetKeyExists != null && !trainSetKeyExists(option.trainSetKey)) {
                issues += "Unknown Map3DTrainSet key '${option.trainSetKey}' on ${option.id}"
            }
            if (realLineSetKeys != null) {
                for (realLineID in option.allSourceRealLineIDs) {
                    val validKeys = realLineSetKeys(realLineID)
                    if (option.trainSetKey !in validKeys) {
                        issues += "RealLineStock mismatch for ${option.id} / $realLineID: expected '${option.trainSetKey}', " +
                            "got '${validKeys.firstOrNull() ?: "nil"}'"
                    }
                }
            }

            val checked = listOf(
                "id" to option.id,
                "displayKey" to option.displayKey,
                "title.en" to option.title.english,
                "title.zhHant" to option.title.traditionalChinese,
                "title.ja" to option.title.japanese,
                "formation.en" to option.formationSummary(AdvisorLanguage.ENGLISH),
                "formation.zhHant" to option.formationSummary(AdvisorLanguage.TRADITIONAL_CHINESE),
                "formation.ja" to option.formationSummary(AdvisorLanguage.JAPANESE),
            )
            for ((field, value) in checked) {
                val hits = trademarkViolations(value)
                if (hits.isNotEmpty()) issues += "Trademark violation in ${option.id}.$field: ${hits.joinToString(", ")}"
            }
        }
        for (region in IapRegion.entries) {
            if (region !in represented) issues += "Missing catalog options for region ${region.rawValue}"
        }
        return issues
    }

    private fun isASCIILetter(scalar: Int): Boolean = scalar in 65..90 || scalar in 97..122
}
