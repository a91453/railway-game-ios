package io.github.a91453.railwaygame

import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.nio.file.AtomicMoveNotSupportedException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import io.github.a91453.railwaygame.DistrictStationPassportJournalSpec as Spec

/**
 * Decision 2314: the local-food passport's file, as iOS keeps it (`StationPassportJournalStore`):
 * a small JSON file beside the saves and no part of one. What the file holds is read again and
 * added to before a write, a file of a newer version is never written over, and a damaged one is
 * moved aside first.
 */
internal class StationPassportJournalStore(val file: File) {
    /** Where a damaged file is moved: one, the latest. */
    val damagedFile: File get() = File(file.path + ".damaged")

    /** Something the player should know about the file. */
    enum class Notice { NEWER_VERSION, UNREADABLE, STARTED_AGAIN, NOT_SAVED }

    private enum class Status { MISSING, LOADED, MOVED_ASIDE, NEWER_VERSION, UNREADABLE }

    data class Opened(val payload: PassportJournalSavePayload, val notice: Notice? = null)

    private fun load(): Pair<PassportJournalSavePayload, Status> {
        val empty = PassportJournalSavePayload()
        if (!file.exists()) return empty to Status.MISSING
        val bytes = try {
            file.readBytes()
        } catch (_: IOException) {
            return empty to Status.UNREADABLE
        }
        // The version first: a newer file need not read as this one's.
        val version = passportSchemaVersion(bytes)
        if (version != null && version >= 1) {
            if (version > Spec.CURRENT_SCHEMA_VERSION) return empty to Status.NEWER_VERSION
            (MiniJson.parse(bytes) as? JsonValue.Object)?.let { decode(it, version) }?.let { return it to Status.LOADED }
        }
        return try {
            Files.move(file.toPath(), damagedFile.toPath(), StandardCopyOption.REPLACE_EXISTING)
            empty to Status.MOVED_ASIDE
        } catch (_: IOException) {
            empty to Status.UNREADABLE
        }
    }

    /** Reads the file, adds what [adding] makes of it, and writes it where that changed something and it may be. */
    @Synchronized
    fun open(adding: (PassportJournalSavePayload) -> PassportJournalSavePayload = { it }): Opened {
        val (held, status) = load()
        val payload = DistrictStationPassportJournalEngine.merge(held, adding(held))
        val notice = when (status) {
            Status.NEWER_VERSION -> return Opened(payload, Notice.NEWER_VERSION)
            Status.UNREADABLE -> return Opened(payload, Notice.UNREADABLE)
            Status.MOVED_ASIDE -> Notice.STARTED_AGAIN
            Status.MISSING, Status.LOADED -> null
        }
        if (payload == held) return Opened(payload, notice)
        return try {
            file.writeWhole(encode(payload))
            Opened(payload, notice)
        } catch (_: IOException) {
            Opened(payload, Notice.NOT_SAVED)
        }
    }

    companion object {
        const val FILE_NAME = "station-passport-journal.data"

        /** As iOS's `JSONEncoder` with sorted keys writes it. */
        fun encode(payload: PassportJournalSavePayload): String = MultiRegionJson.encode(
            MultiRegionJson.obj(
                "schemaVersion" to MultiRegionJson.number(payload.schemaVersion),
                "records" to JsonValue.Array(
                    payload.records.map { record ->
                        MultiRegionJson.obj(
                            "entryID" to MultiRegionJson.text(record.entryID),
                            "openedAtEpochSec" to record.openedAtEpochSec?.let(MultiRegionJson::number),
                            "foodAtEpochSec" to record.foodAtEpochSec?.let(MultiRegionJson::number),
                            "colorAtEpochSec" to record.colorAtEpochSec?.let(MultiRegionJson::number),
                        )
                    },
                ),
            ),
        )

        /** `null` for one that is not a passport. */
        private fun decode(root: JsonValue.Object, version: Long): PassportJournalSavePayload? = try {
            val records = MultiRegionJson.list(root.members["records"] ?: return null) { item ->
                val members = (item as? JsonValue.Object ?: throw MultiRegionDecodingException("A record was expected.")).members
                fun time(key: String) = members[key]?.takeIf { it != JsonValue.Null }?.let(MultiRegionJson::asLong)
                PassportJournalRecord(
                    MultiRegionJson.asText(members["entryID"] ?: throw MultiRegionDecodingException("A record needs its page.")),
                    time("openedAtEpochSec"), time("foodAtEpochSec"), time("colorAtEpochSec"),
                )
            }
            PassportJournalSavePayload(records, version)
        } catch (_: MultiRegionDecodingException) {
            null
        }
    }
}

/**
 * The `schemaVersion` of a passport's file, whatever else a newer version's holds, numbers with a
 * point too; `null` for one that has none.
 */
internal fun passportSchemaVersion(bytes: ByteArray): Long? = try {
    RealRailwayJson.read(bytes) {
        var version: Long? = null
        members { if (it == "schemaVersion") version = long() else skip() }
        version
    }
} catch (_: RealRailwayFileException) {
    null
}

/** Writes [text] whole or not at all: beside the file first, then in its place. What fails leaves nothing beside it. */
@Throws(IOException::class)
internal fun File.writeWhole(text: String) {
    absoluteFile.parentFile?.mkdirs()
    val fresh = File("$path.tmp")
    try {
        FileOutputStream(fresh).use { out ->
            out.write(text.encodeToByteArray())
            out.fd.sync()
        }
        try {
            Files.move(fresh.toPath(), toPath(), StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING)
        } catch (_: AtomicMoveNotSupportedException) {
            Files.move(fresh.toPath(), toPath(), StandardCopyOption.REPLACE_EXISTING)
        }
    } catch (failure: IOException) {
        fresh.delete()
        throw failure
    }
}
