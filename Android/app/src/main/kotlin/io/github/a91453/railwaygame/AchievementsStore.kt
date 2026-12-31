package io.github.a91453.railwaygame

import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.nio.file.AtomicMoveNotSupportedException
import java.nio.file.Files
import java.nio.file.StandardCopyOption

/**
 * Decision 2480: permanent device-local persistence for unlocked achievements
 * (`achievements.json`), modeled on `RailPassportStore.kt`,
 * `SaveSlotRepository.kt`, and iOS `AchievementRecords` (decision 181).
 *
 * Guarantees:
 * - Pure Kotlin (`0 android.*` / `androidx.*` imports) with injectable
 *   [AchievementsPersistence] for deterministic JVM unit tests.
 * - Atomic writes (`.tmp` + `fsync` + `ATOMIC_MOVE` with `REPLACE_EXISTING`
 *   fallback, cleaning up leftover `.tmp` on failure).
 * - Monotonic merge: re-reads current storage before writing, preserves the
 *   earliest unlock timestamp per ID, and keeps unknown IDs from newer builds.
 * - Safe degradation on corrupted/unreadable/newer-version JSON without ever
 *   crashing or overwriting a newer schema version.
 */

/** Immutable snapshot of unlocked achievements (`id -> unlockedAtEpochSeconds`). */
internal data class AchievementRecordsSnapshot(
    val unlocked: Map<String, Long> = emptyMap(),
) {
    /** Monotonic merge: union of unlocked IDs, preserving the earliest timestamp for each ID. */
    fun merging(other: AchievementRecordsSnapshot): AchievementRecordsSnapshot {
        if (other.unlocked.isEmpty()) return this
        if (unlocked.isEmpty()) return AchievementRecordsSnapshot(other.unlocked.mapValues { it.value.coerceAtLeast(0L) })
        val merged = LinkedHashMap<String, Long>(unlocked.size + other.unlocked.size)
        for ((id, ts) in unlocked) {
            merged[id] = ts.coerceAtLeast(0L)
        }
        for ((id, ts) in other.unlocked) {
            val safeTs = ts.coerceAtLeast(0L)
            val existing = merged[id]
            merged[id] = if (existing == null) safeTs else minOf(existing, safeTs)
        }
        return AchievementRecordsSnapshot(merged)
    }

    companion object {
        val EMPTY = AchievementRecordsSnapshot()
    }
}

/** Injectable persistence seam for [AchievementsStore]. */
internal interface AchievementsPersistence {
    fun exists(): Boolean

    @Throws(IOException::class)
    fun readText(): String

    @Throws(IOException::class)
    fun writeTextAtomically(text: String)

    /** Moves a damaged file aside (e.g. `achievements.json.damaged`); returns `true` if moved. */
    fun moveAsideDamaged(): Boolean
}

/** File-backed atomic persistence using `.tmp` + `fd.sync()` + atomic rename. */
internal class FileAchievementsPersistence(val file: File) : AchievementsPersistence {
    val damagedFile: File get() = File("${file.path}.damaged")

    override fun exists(): Boolean = file.exists()

    @Throws(IOException::class)
    override fun readText(): String = file.readText(Charsets.UTF_8)

    @Throws(IOException::class)
    override fun writeTextAtomically(text: String) {
        val parent = file.absoluteFile.parentFile
        if (parent != null && !parent.exists()) {
            parent.mkdirs()
        }
        val tmp = File("${file.path}.tmp")
        val bytes = text.encodeToByteArray()
        try {
            FileOutputStream(tmp).use { out ->
                out.write(bytes)
                out.flush()
                out.fd.sync()
            }
            if (tmp.length() != bytes.size.toLong()) {
                throw IOException("Short write of ${tmp.name}")
            }
            try {
                Files.move(tmp.toPath(), file.toPath(), StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING)
            } catch (_: AtomicMoveNotSupportedException) {
                Files.move(tmp.toPath(), file.toPath(), StandardCopyOption.REPLACE_EXISTING)
            }
        } catch (failure: IOException) {
            tmp.delete()
            throw failure
        }
    }

    override fun moveAsideDamaged(): Boolean = try {
        Files.move(file.toPath(), damagedFile.toPath(), StandardCopyOption.REPLACE_EXISTING)
        true
    } catch (_: IOException) {
        false
    }
}

internal class AchievementsStore(
    private val persistence: AchievementsPersistence,
) {
    constructor(file: File) : this(FileAchievementsPersistence(file))

    private val lock = Any()

    sealed interface LoadStatus {
        data object Missing : LoadStatus
        data object Loaded : LoadStatus
        data class NewerVersion(val version: Long) : LoadStatus
        data object DamagedMovedAside : LoadStatus
        data object DamagedInPlace : LoadStatus
        data object Unreadable : LoadStatus
    }

    enum class Notice {
        NEWER_VERSION,
        DAMAGED_RESET,
        UNREADABLE,
        WRITE_FAILED,
    }

    data class LoadResult(
        val snapshot: AchievementRecordsSnapshot,
        val status: LoadStatus,
    ) {
        val isReadOnly: Boolean
            get() = when (status) {
                LoadStatus.Missing, LoadStatus.Loaded, LoadStatus.DamagedMovedAside -> false
                is LoadStatus.NewerVersion, LoadStatus.DamagedInPlace, LoadStatus.Unreadable -> true
            }

        val notice: Notice?
            get() = when (status) {
                is LoadStatus.NewerVersion -> Notice.NEWER_VERSION
                LoadStatus.DamagedMovedAside -> Notice.DAMAGED_RESET
                LoadStatus.DamagedInPlace, LoadStatus.Unreadable -> Notice.UNREADABLE
                LoadStatus.Missing, LoadStatus.Loaded -> null
            }
    }

    sealed interface SaveStatus {
        data object Written : SaveStatus
        data object Unchanged : SaveStatus
        data class ReadOnly(val reason: LoadStatus) : SaveStatus
        data object Failed : SaveStatus
    }

    data class SaveResult(
        val snapshot: AchievementRecordsSnapshot,
        val status: SaveStatus,
        val notice: Notice?,
    )

    data class EvaluationSaveResult(
        val evaluation: AchievementsEvaluation,
        val saveStatus: SaveStatus,
        val notice: Notice?,
    )

    /** Reads the current persistent records safely without throwing. */
    fun load(): LoadResult = synchronized(lock) { readLocked() }

    /** Monotonically merges [incoming] with what is currently stored and writes atomically when changed. */
    fun mergeAndSave(incoming: AchievementRecordsSnapshot): SaveResult = synchronized(lock) {
        val held = readLocked()
        val merged = held.snapshot.merging(incoming)
        when {
            held.isReadOnly -> SaveResult(merged, SaveStatus.ReadOnly(held.status), held.notice)
            merged == held.snapshot -> SaveResult(merged, SaveStatus.Unchanged, held.notice)
            else -> try {
                persistence.writeTextAtomically(encode(merged))
                SaveResult(merged, SaveStatus.Written, held.notice)
            } catch (_: IOException) {
                SaveResult(merged, SaveStatus.Failed, Notice.WRITE_FAILED)
            }
        }
    }

    /** Convenience helper to record a set of achievement IDs unlocked at [unlockedAtEpochSeconds]. */
    fun recordUnlocks(ids: Collection<String>, unlockedAtEpochSeconds: Long): SaveResult {
        val safeTs = unlockedAtEpochSeconds.coerceAtLeast(0L)
        val incoming = AchievementRecordsSnapshot(
            ids.filter { it.isNotBlank() }.associateWith { safeTs },
        )
        return mergeAndSave(incoming)
    }

    /**
     * Reads current records, evaluates [facts], monotonically merges any newly
     * unlocked achievements, and writes atomically when new unlocks occurred.
     */
    fun evaluateAndRecord(
        facts: AchievementFacts?,
        nowEpochSeconds: Long,
        allowedIds: Set<String>? = null,
    ): EvaluationSaveResult = synchronized(lock) {
        val held = readLocked()
        val eval = AchievementsEngine.evaluate(
            facts = facts,
            existingUnlocked = held.snapshot.unlocked,
            nowEpochSeconds = nowEpochSeconds,
            allowedIds = allowedIds,
        )
        val mergedSnapshot = AchievementRecordsSnapshot(eval.mergedUnlocked)
        if (eval.newlyUnlocked.isEmpty() || mergedSnapshot == held.snapshot) {
            return@synchronized EvaluationSaveResult(eval, SaveStatus.Unchanged, held.notice)
        }
        if (held.isReadOnly) {
            return@synchronized EvaluationSaveResult(eval, SaveStatus.ReadOnly(held.status), held.notice)
        }
        try {
            persistence.writeTextAtomically(encode(mergedSnapshot))
            EvaluationSaveResult(eval, SaveStatus.Written, held.notice)
        } catch (_: IOException) {
            EvaluationSaveResult(eval, SaveStatus.Failed, Notice.WRITE_FAILED)
        }
    }

    private fun readLocked(): LoadResult {
        if (!persistence.exists()) return LoadResult(AchievementRecordsSnapshot.EMPTY, LoadStatus.Missing)
        val text = try {
            persistence.readText()
        } catch (_: IOException) {
            return LoadResult(AchievementRecordsSnapshot.EMPTY, LoadStatus.Unreadable)
        }
        return when (val decoded = decode(text)) {
            is DecodeResult.Ok -> LoadResult(decoded.snapshot, LoadStatus.Loaded)
            is DecodeResult.NewerVersion -> LoadResult(AchievementRecordsSnapshot.EMPTY, LoadStatus.NewerVersion(decoded.version))
            DecodeResult.Damaged -> {
                val moved = persistence.moveAsideDamaged()
                LoadResult(
                    AchievementRecordsSnapshot.EMPTY,
                    if (moved) LoadStatus.DamagedMovedAside else LoadStatus.DamagedInPlace,
                )
            }
        }
    }

    internal sealed interface DecodeResult {
        data class Ok(val snapshot: AchievementRecordsSnapshot) : DecodeResult
        data class NewerVersion(val version: Long) : DecodeResult
        data object Damaged : DecodeResult
    }

    companion object {
        const val FILE_NAME: String = "achievements.json"
        const val CURRENT_VERSION: Long = 1L

        /** Deterministic sorted-key JSON encoding via [MultiRegionJson]. */
        fun encode(snapshot: AchievementRecordsSnapshot): String {
            val unlockedPairs = snapshot.unlocked.entries
                .sortedBy { it.key }
                .map { (id, ts) -> id to MultiRegionJson.number(ts.coerceAtLeast(0L)) }
                .toTypedArray()
            return MultiRegionJson.encode(
                MultiRegionJson.obj(
                    "version" to MultiRegionJson.number(CURRENT_VERSION),
                    "unlocked" to MultiRegionJson.obj(*unlockedPairs),
                ),
            )
        }

        fun decode(text: String): DecodeResult {
            val root = try {
                MultiRegionJson.parse(text) as? JsonValue.Object
            } catch (_: MultiRegionDecodingException) {
                null
            } ?: return DecodeResult.Damaged

            val versionValue = root.members["version"] ?: return DecodeResult.Damaged
            val version = try {
                MultiRegionJson.asLong(versionValue)
            } catch (_: MultiRegionDecodingException) {
                return DecodeResult.Damaged
            }
            if (version < 1L) return DecodeResult.Damaged
            if (version > CURRENT_VERSION) return DecodeResult.NewerVersion(version)

            val unlockedObj = root.members["unlocked"] as? JsonValue.Object ?: return DecodeResult.Damaged
            val unlocked = LinkedHashMap<String, Long>(unlockedObj.members.size)
            for ((key, value) in unlockedObj.members) {
                if (key.isBlank()) return DecodeResult.Damaged
                val ts = try {
                    MultiRegionJson.asLong(value)
                } catch (_: MultiRegionDecodingException) {
                    return DecodeResult.Damaged
                }
                if (ts < 0L) return DecodeResult.Damaged
                unlocked[key] = ts
            }
            return DecodeResult.Ok(AchievementRecordsSnapshot(unlocked))
        }
    }
}
