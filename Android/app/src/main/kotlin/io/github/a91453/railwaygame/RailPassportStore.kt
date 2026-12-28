package io.github.a91453.railwaygame

import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption

/**
 * Decision 2323: the railway passport's file, as iOS keeps it (decision 2322,
 * `Sources/GamePresentation/RailPassportStore.swift`): a small JSON file beside the saves and no part
 * of one. It is kept as the districts' pages are ([StationPassportJournalStore]): what the file holds
 * is read again and added to before a write, a file of a newer version is never written over, and a
 * damaged one is moved aside first. Every call says what it did.
 */
internal class RailPassportStore(val file: File) {
    /** Where a damaged file is moved: one, the latest. */
    val damagedFile: File get() = File(file.path + ".damaged")

    sealed interface LoadStatus {
        /** There is no file yet. */
        data object Missing : LoadStatus
        data object Loaded : LoadStatus

        /** Written by a newer version, whose number this is. Read only: it is left as it is. */
        data class NewerVersion(val version: Long) : LoadStatus

        /** It was damaged and is now at [damagedFile]. */
        data object DamagedMovedAside : LoadStatus

        /** It was damaged and could not be moved. Read only. */
        data object DamagedInPlace : LoadStatus

        /** It is there and cannot be opened now. Read only. */
        data object Unreadable : LoadStatus
    }

    data class LoadResult(
        /** Empty unless [status] is [LoadStatus.Loaded]. */
        val progress: RailPassportProgress,
        val status: LoadStatus,
    ) {
        /** Whether [save] leaves the file alone. */
        val isReadOnly: Boolean
            get() = when (status) {
                LoadStatus.Missing, LoadStatus.Loaded, LoadStatus.DamagedMovedAside -> false
                is LoadStatus.NewerVersion, LoadStatus.DamagedInPlace, LoadStatus.Unreadable -> true
            }
    }

    sealed interface SaveStatus {
        data object Written : SaveStatus

        /** The file held it all already. */
        data object Unchanged : SaveStatus

        /** Nothing was written, for the [reason] [load] gives. */
        data class ReadOnly(val reason: LoadStatus) : SaveStatus

        /** The file could not be written; the one there is as it was. */
        data object Failed : SaveStatus
    }

    data class SaveResult(
        /** What was asked for and what the file held, merged. Keep this one. */
        val progress: RailPassportProgress,
        val status: SaveStatus,
        /**
         * What the file had not held, in the order to celebrate it; none where nothing can be kept,
         * or it would be told again every time.
         */
        val events: List<RailPassportEvent>,
    )

    /** Reads the file. Only a damaged one is touched. */
    fun load(): LoadResult = synchronized(turn) { read() }

    private fun read(): LoadResult {
        val empty = RailPassportProgress.EMPTY
        if (!file.exists()) return LoadResult(empty, LoadStatus.Missing)
        val bytes = try {
            file.readBytes()
        } catch (_: IOException) {
            return LoadResult(empty, LoadStatus.Unreadable)
        }
        // The version first: a newer file need not read as this one's.
        val version = version(bytes)
        if (version != null && version >= 1) {
            if (version > CURRENT_SCHEMA_VERSION) return LoadResult(empty, LoadStatus.NewerVersion(version))
            progress(bytes)?.let { return LoadResult(it, LoadStatus.Loaded) }
        }
        return try {
            Files.move(file.toPath(), damagedFile.toPath(), StandardCopyOption.REPLACE_EXISTING)
            LoadResult(empty, LoadStatus.DamagedMovedAside)
        } catch (_: IOException) {
            LoadResult(empty, LoadStatus.DamagedInPlace)
        }
    }

    /** Adds [progress] to what the file holds now, and writes it whole or not at all. */
    fun save(progress: RailPassportProgress): SaveResult = synchronized(turn) {
        val held = read()
        val merged = held.progress.merging(progress)
        when {
            held.isReadOnly -> SaveResult(merged, SaveStatus.ReadOnly(held.status), emptyList())
            merged == held.progress -> SaveResult(merged, SaveStatus.Unchanged, emptyList())
            else -> try {
                file.writeWhole(encode(merged))
                SaveResult(merged, SaveStatus.Written, RailPassportEngine.events(held.progress, merged))
            } catch (_: IOException) {
                SaveResult(merged, SaveStatus.Failed, emptyList())
            }
        }
    }

    // region For a screen

    /** Something the player should know about the file. */
    enum class Notice {
        /** A newer version of the game wrote it; it is left as it is. */
        NEWER_VERSION,

        /** It cannot be read now, and is left as it is. */
        UNREADABLE,

        /** It was damaged and is moved aside; a new one is begun. */
        STARTED_AGAIN,

        /** What is shown could not be written. */
        NOT_SAVED,
    }

    data class Opened(
        /** What the file holds and what was added, whether or not it was written. */
        val progress: RailPassportProgress,
        val notice: Notice? = null,
        /** What is new in the file ([SaveResult.events]). */
        val events: List<RailPassportEvent> = emptyList(),
    )

    /** Reads the file and adds [progress] to it. */
    fun open(progress: RailPassportProgress = RailPassportProgress.EMPTY): Opened {
        val held = load()
        val all = held.progress.merging(progress)
        val notice = when (held.status) {
            is LoadStatus.NewerVersion -> return Opened(all, Notice.NEWER_VERSION)
            LoadStatus.DamagedInPlace, LoadStatus.Unreadable -> return Opened(all, Notice.UNREADABLE)
            LoadStatus.DamagedMovedAside -> Notice.STARTED_AGAIN
            LoadStatus.Missing, LoadStatus.Loaded -> null
        }
        if (all == held.progress) return Opened(all, notice)
        val saved = save(progress)
        return when (saved.status) {
            SaveStatus.Written, SaveStatus.Unchanged -> Opened(saved.progress, notice, saved.events)
            is SaveStatus.ReadOnly, SaveStatus.Failed -> Opened(saved.progress, Notice.NOT_SAVED)
        }
    }

    // endregion

    companion object {
        const val FILE_NAME = "rail-passport.data"

        /** Raised when a file can no longer be read as this version's. */
        const val CURRENT_SCHEMA_VERSION = 1L

        /**
         * A stop and a postcard kept meanwhile each read the file, add to it and write it: one after
         * the other, or the later would write over the earlier's.
         */
        private val turn = Any()

        /** As iOS's `JSONEncoder` with sorted keys writes it: the same progress, the same text. */
        fun encode(progress: RailPassportProgress): String = MultiRegionJson.encode(
            MultiRegionJson.obj("schemaVersion" to MultiRegionJson.number(CURRENT_SCHEMA_VERSION), "progress" to progress.json()),
        )

        /** Whatever else a newer version's file holds, numbers with a point too. */
        private fun version(bytes: ByteArray): Long? = try {
            RealRailwayJson.read(bytes) {
                var version: Long? = null
                members { if (it == "schemaVersion") version = long() else skip() }
                version
            }
        } catch (_: RealRailwayFileException) {
            null
        }

        /** `null` for one that is not a passport. */
        private fun progress(bytes: ByteArray): RailPassportProgress? = try {
            (MultiRegionJson.parse(bytes.decodeToString()) as? JsonValue.Object)?.members?.get("progress")?.let(RailPassportProgress::decoded)
        } catch (_: MultiRegionDecodingException) {
            null
        }
    }
}
