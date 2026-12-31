package io.github.a91453.railwaygame

import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption

/** Decision 2507: a real station's stamp (iOS's `StationStamp`, decision 348), and what the player's trains did there. */
internal data class StationStampRecord(
    val region: StationPassportRegion,
    /** [SeasonalTourismStationKey.stationKey] of its Chinese name: one stamp for every railway that calls there. */
    val key: String,
    val chinese: String,
    val english: String?,
    val japanese: String?,
    /** The railway it was first collected on. */
    val system: String,
    /** Kept, so that a stamp looks the same where its map is not on the device. */
    val kind: StationPassportKind,
    val earnedAtEpochSec: Long,
    /** The stops passenger trains made here on the days played to their end, in every game. */
    val stops: Long = 0,
    /** The people who got on or off on those days. */
    val passengers: Long = 0,
) {
    val place: Pair<StationPassportRegion, String> get() = region to key

    fun name(language: AdvisorLanguage): String {
        val english = english?.let(ExplorationBounty::shownStationName) ?: chinese
        return language.pick(english, chinese, japanese ?: english)
    }

    /** The earlier of two stamps of one station, with the larger counts of both. */
    fun merging(other: StationStampRecord): StationStampRecord {
        val first = if (other.earnedAtEpochSec < earnedAtEpochSec) other else this
        return first.copy(kind = maxOf(kind, other.kind), stops = maxOf(stops, other.stops), passengers = maxOf(passengers, other.passengers))
    }

    companion object {
        /** The railways whose every station is a high-speed one. */
        private val highSpeed = setOf("thsr_sched", "kyushushinkansen", "sanyoshinkansen", "tokaidoshinkansen")

        /** Where a line of the Arctic Circle's map ends. */
        private val arcticEnds = setOf("羅瓦涅米", "穆羅拉", "凱米耶爾維").mapTo(HashSet(), SeasonalTourismStationKey::stationKey)

        /**
         * The stamp of the real station called [name] at [point]; `null` where there is none: a
         * station of the player's own, whatever it is called.
         */
        fun of(name: String, point: RealLineDepotEngine.Geo, real: RealStationIndex, atEpochSec: Long): StationStampRecord? {
            val here = real.named(name, point)
            val station = here.firstOrNull() ?: return null
            val region = RailPassportStationMapper.region(station.system, station.chinese) ?: return null
            val key = SeasonalTourismStationKey.stationKey(station.chinese).ifEmpty { return null }
            val systems = here.mapTo(LinkedHashSet()) { it.system }
            val kind = when {
                systems.any { it in highSpeed } || region == StationPassportRegion.ROVANIEMI && key in arcticEnds -> StationPassportKind.SIGNATURE_TERMINUS
                systems.size > 1 -> StationPassportKind.INTERCHANGE_HUB
                else -> StationPassportKind.ORDINARY
            }
            return StationStampRecord(region, key, station.chinese, station.english, station.japanese, station.system, kind, atEpochSec)
        }
    }
}

/** What is kept of an exploration mission: the featured stations reached, and when it was completed. */
internal data class StationMissionRecord(val stops: Set<String> = emptySet(), val completedAtEpochSec: Long? = null) {
    fun merging(other: StationMissionRecord) = StationMissionRecord(
        (stops + other.stops).sorted().toSet(),
        listOfNotNull(completedAtEpochSec, other.completedAtEpochSec).minOrNull(),
    )
}

/** The stamps in the order collected, and the missions by their ids. */
internal data class StationStampRecords(
    val stamps: List<StationStampRecord> = emptyList(),
    val missions: Map<String, StationMissionRecord> = emptyMap(),
) {
    /** Both together. Nothing is ever lost by it, and the order of the two makes no difference. */
    fun merging(other: StationStampRecords): StationStampRecords = StationStampRecords(
        (stamps + other.stamps).groupBy { it.place }.values.map { same -> same.reduce(StationStampRecord::merging) }
            .sortedWith(compareBy({ it.earnedAtEpochSec }, { it.region }, { it.key })),
        (missions.keys + other.missions.keys).sorted().associateWith { id ->
            (missions[id] ?: StationMissionRecord()).merging(other.missions[id] ?: StationMissionRecord())
        },
    )

    /** With the stamps of [found] whose station has none yet. */
    fun collecting(found: List<StationStampRecord>): StationStampRecords {
        val held = stamps.mapTo(HashSet()) { it.place }
        val new = found.filter { held.add(it.place) }
        return if (new.isEmpty()) this else merging(StationStampRecords(new))
    }

    /** With a day's [counts] (stops, people) added to the stamps there are; a station without one is left out. */
    fun counting(counts: Map<Pair<StationPassportRegion, String>, Pair<Long, Long>>): StationStampRecords = copy(
        stamps = stamps.map { stamp ->
            val (stops, passengers) = counts[stamp.place] ?: return@map stamp
            stamp.copy(stops = sum(stamp.stops, stops), passengers = sum(stamp.passengers, passengers))
        },
    )

    private fun sum(a: Long, b: Long): Long = maxOf(0, b).let { if (a > Long.MAX_VALUE - it) Long.MAX_VALUE else a + it }
}

/**
 * Decision 2507: the station stamps' file, `station-stamps.json`: beside the saves and no part of
 * one, so every game on the device fills the same passport. Kept as the districts' pages are
 * ([StationPassportJournalStore]): read again and added to before a write, written whole or not at
 * all, a newer version's never written over, and a damaged one moved aside first.
 */
internal class StationStampRecordsStore(val file: File) {
    /** Where a damaged file is moved: one, the latest. */
    val damagedFile: File get() = File(file.path + ".damaged")

    data class Opened(
        /** What the file holds and what was added, whether or not it was written. */
        val records: StationStampRecords = StationStampRecords(),
        val notice: StationPassportJournalStore.Notice? = null,
    )

    private enum class Status { MISSING, LOADED, MOVED_ASIDE, NEWER_VERSION, UNREADABLE }

    private fun load(): Pair<StationStampRecords, Status> {
        val empty = StationStampRecords()
        if (!file.exists()) return empty to Status.MISSING
        val bytes = try {
            file.readBytes()
        } catch (_: IOException) {
            return empty to Status.UNREADABLE
        }
        val version = passportSchemaVersion(bytes)
        if (version != null && version >= 1) {
            if (version > SCHEMA_VERSION) return empty to Status.NEWER_VERSION
            decode(bytes)?.let { return it to Status.LOADED }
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
    fun open(adding: (StationStampRecords) -> StationStampRecords = { it }): Opened {
        val (held, status) = load()
        val records = held.merging(adding(held))
        val notice = when (status) {
            Status.NEWER_VERSION -> return Opened(records, StationPassportJournalStore.Notice.NEWER_VERSION)
            Status.UNREADABLE -> return Opened(records, StationPassportJournalStore.Notice.UNREADABLE)
            Status.MOVED_ASIDE -> StationPassportJournalStore.Notice.STARTED_AGAIN
            Status.MISSING, Status.LOADED -> null
        }
        if (records == held) return Opened(records, notice)
        return try {
            file.writeWhole(encode(records))
            Opened(records, notice)
        } catch (_: IOException) {
            Opened(records, StationPassportJournalStore.Notice.NOT_SAVED)
        }
    }

    companion object {
        const val FILE_NAME = "station-stamps.json"

        /** Raised when a file can no longer be read as this version's. */
        const val SCHEMA_VERSION = 1L

        /** The same records, the same text: keys sorted, what there is none of left out. */
        fun encode(records: StationStampRecords): String = MultiRegionJson.encode(
            MultiRegionJson.obj(
                "schemaVersion" to MultiRegionJson.number(SCHEMA_VERSION),
                "stamps" to JsonValue.Array(
                    records.stamps.map { stamp ->
                        MultiRegionJson.obj(
                            "region" to MultiRegionJson.text(stamp.region.rawValue),
                            "key" to MultiRegionJson.text(stamp.key),
                            "chinese" to MultiRegionJson.text(stamp.chinese),
                            "english" to stamp.english?.let(MultiRegionJson::text),
                            "japanese" to stamp.japanese?.let(MultiRegionJson::text),
                            "system" to MultiRegionJson.text(stamp.system),
                            "kind" to MultiRegionJson.number(stamp.kind.rawValue.toLong()),
                            "earnedAtEpochSec" to MultiRegionJson.number(stamp.earnedAtEpochSec),
                            "stops" to MultiRegionJson.number(stamp.stops),
                            "passengers" to MultiRegionJson.number(stamp.passengers),
                        )
                    },
                ),
                "missions" to JsonValue.Array(
                    records.missions.map { (id, mission) ->
                        MultiRegionJson.obj(
                            "id" to MultiRegionJson.text(id),
                            "stops" to MultiRegionJson.texts(mission.stops.toList()),
                            "completedAtEpochSec" to mission.completedAtEpochSec?.let(MultiRegionJson::number),
                        )
                    },
                ),
            ),
        )

        /** `null` for one that is not the stamps'. */
        private fun decode(bytes: ByteArray): StationStampRecords? = try {
            val root = members(MultiRegionJson.parse(bytes.decodeToString()))
            StationStampRecords(
                MultiRegionJson.list(root.need("stamps")) { item ->
                    val stamp = members(item)
                    val region = MultiRegionJson.asText(stamp.need("region"))
                    val kind = MultiRegionJson.asLong(stamp.need("kind"))
                    StationStampRecord(
                        region = StationPassportRegion.entries.firstOrNull { it.rawValue == region } ?: wrong("region"),
                        key = MultiRegionJson.asText(stamp.need("key")).ifEmpty { wrong("key") },
                        chinese = MultiRegionJson.asText(stamp.need("chinese")),
                        english = stamp["english"]?.let(MultiRegionJson::asText),
                        japanese = stamp["japanese"]?.let(MultiRegionJson::asText),
                        system = MultiRegionJson.asText(stamp.need("system")),
                        kind = StationPassportKind.entries.firstOrNull { it.rawValue.toLong() == kind } ?: wrong("kind"),
                        earnedAtEpochSec = MultiRegionJson.asLong(stamp.need("earnedAtEpochSec")),
                        stops = maxOf(0, MultiRegionJson.asLong(stamp.need("stops"))),
                        passengers = maxOf(0, MultiRegionJson.asLong(stamp.need("passengers"))),
                    )
                },
                MultiRegionJson.list(root.need("missions")) { item ->
                    val mission = members(item)
                    MultiRegionJson.asText(mission.need("id")) to StationMissionRecord(
                        MultiRegionJson.list(mission.need("stops"), MultiRegionJson::asText).toSet(),
                        mission["completedAtEpochSec"]?.let(MultiRegionJson::asLong),
                    )
                }.toMap(),
            ).merging(StationStampRecords())
        } catch (_: MultiRegionDecodingException) {
            null
        }

        private fun members(value: JsonValue) = (value as? JsonValue.Object ?: wrong("object")).members
        private fun Map<String, JsonValue>.need(key: String): JsonValue = this[key] ?: wrong(key)
        private fun wrong(what: String): Nothing = throw MultiRegionDecodingException("The stamps' $what is not one.")
    }
}
