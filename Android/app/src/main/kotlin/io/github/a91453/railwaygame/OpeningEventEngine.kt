package io.github.a91453.railwaygame

import java.time.Instant
import java.time.ZoneId
import java.util.TreeMap
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/*
 * Decision 2223: iOS's opening festival (decision 2173, `OpeningEvent.swift`),
 * from 7 to 31 January by the device's own date. Three missions, none kept for a
 * week of its own, so all three can be done on the day the game is downloaded,
 * and a badge for each.
 *
 * Plain Kotlin with no Android in it. Nothing here is game state: the badges are
 * kept among the device's preferences ([OpeningEventStore]) and never in a save.
 */

/** The festival's calendar: `OpeningEvent`. */
internal object OpeningEventEngine {
    const val MONTH = 1
    const val FIRST_DAY = 7
    const val LAST_DAY = 31

    /** The festival's dates, every language alike. */
    const val PERIOD_TEXT = "1/7–1/31"

    /** Whether the festival is on at [epochMillis]: from the first moment of 7 January to the last of 31 January in [zone]. */
    fun isOn(epochMillis: Long, zone: ZoneId): Boolean {
        val day = Instant.ofEpochMilli(epochMillis).atZone(zone)
        return day.monthValue == MONTH && day.dayOfMonth in FIRST_DAY..LAST_DAY
    }

    /** Whether its decorations show: during the festival, unless the player switched the festive decorations off. */
    fun showsDecorations(epochMillis: Long, zone: ZoneId, switchedOn: Boolean): Boolean = switchedOn && isOn(epochMillis, zone)

    /**
     * The year to tell of at [epochMillis], when that year's festival has begun
     * and was not told of yet ([told], the year last told of): `OpeningStationMaster.announcement`.
     */
    fun announcement(epochMillis: Long, zone: ZoneId, told: String?): String? {
        if (!isOn(epochMillis, zone)) return null
        return Instant.ofEpochMilli(epochMillis).atZone(zone).year.toString().takeIf { it != told }
    }
}

/** Something the player just did that a mission waits for. */
internal enum class OpeningDeed {
    /** Took a train's handle (decision 2405). */
    DROVE,

    /** Followed a train on the 3D map. */
    RODE,

    /** Took a photo of a landmark on the 3D map. */
    PHOTOGRAPHED_LANDMARK,
}

/** What the three missions read. */
internal data class OpeningFacts(
    /** Whether a line has a train out that runs to time ([OnTimeTrainLook]). */
    val hasLineOnTime: Boolean = false,
    /** The station stamps in the passport. Android has no passport yet, so none. */
    val stamps: Long = 0,
    /** What the player just did, if anything. */
    val deed: OpeningDeed? = null,
)

/** How far a mission that counts has come. */
internal data class OpeningProgress(val now: Long, val need: Long)

/** One of the festival's missions, in iOS's order. [id] is iOS's own, and what the badge is kept by. */
internal enum class OpeningMission(val id: String) {
    FIRST_RUN("firstRun"),
    DRIVE("drive"),
    STAMPS("stamps"),
    ;

    fun isMetBy(facts: OpeningFacts): Boolean = when (this) {
        FIRST_RUN -> facts.hasLineOnTime
        DRIVE -> facts.deed == OpeningDeed.DROVE || facts.deed == OpeningDeed.RODE
        STAMPS -> facts.stamps >= STAMPS_NEEDED || facts.deed == OpeningDeed.PHOTOGRAPHED_LANDMARK
    }

    /** `null` for a mission with nothing to count. */
    fun progressOf(facts: OpeningFacts): OpeningProgress? =
        if (this == STAMPS) OpeningProgress(min(facts.stamps, STAMPS_NEEDED), STAMPS_NEEDED) else null

    /** Whether it also gives the opening livery, for good. */
    val unlocksLivery: Boolean get() = this == STAMPS

    /** Whether it also puts the opening's mark on the player's postcards. */
    val marksPostcards: Boolean get() = this == DRIVE

    companion object {
        const val STAMPS_NEEDED = 5L

        fun named(id: String): OpeningMission? = entries.firstOrNull { it.id == id }
    }
}

/** Where the badges are kept on the device: one text, and the year last told of. */
internal interface OpeningEventStore {
    fun readRecords(): String?

    fun writeRecords(text: String)

    /** Keeps [text], which cannot be read, apart from the records: what comes next does not write over it. */
    fun setAside(text: String)

    fun readToldYear(): String?

    fun writeToldYear(year: String)
}

/** An [OpeningEventStore] in memory, for tests and previews. */
internal class InMemoryOpeningEventStore(var records: String? = null, var toldYear: String? = null) : OpeningEventStore {
    var damaged: String? = null
        private set

    override fun readRecords(): String? = records

    override fun writeRecords(text: String) {
        records = text
    }

    override fun setAside(text: String) {
        damaged = text
    }

    override fun readToldYear(): String? = toldYear

    override fun writeToldYear(year: String) {
        toldYear = year
    }
}

/**
 * The badges the player earned: `OpeningEventRecords`. Not a save, so a new game
 * keeps them, and a text that cannot be read is none earned. Each is earned
 * once, for good. [earned] is when each was, in epoch milliseconds, by its mission's id.
 */
internal data class OpeningEventRecords(val earned: Map<String, Long> = emptyMap()) {
    /** What an [earn] came to: the records after it, and the badges it gave. */
    data class Earning(val records: OpeningEventRecords, val missions: List<OpeningMission>)

    fun hasEarned(mission: OpeningMission): Boolean = mission.id in earned

    /** The badges earned, in the missions' order. */
    val badges: List<OpeningMission> get() = OpeningMission.entries.filter(::hasEarned)

    val hasAllBadges: Boolean get() = badges.size == OpeningMission.entries.size

    /** Whether the opening livery is the player's: from its mission on, after the festival too. */
    val hasLivery: Boolean get() = badges.any { it.unlocksLivery }

    /** Whether the player's postcards may carry the opening's mark. */
    val hasPostcardMark: Boolean get() = badges.any { it.marksPostcards }

    /** Earns every badge [facts] meet that is not earned yet, while the festival is on at [epochMillis], and keeps it in [store]. */
    fun earn(facts: OpeningFacts, epochMillis: Long, zone: ZoneId, store: OpeningEventStore): Earning {
        if (hasAllBadges || !OpeningEventEngine.isOn(epochMillis, zone)) return Earning(this, emptyList())
        val new = OpeningMission.entries.filter { !hasEarned(it) && it.isMetBy(facts) }
        if (new.isEmpty()) return Earning(this, emptyList())
        return Earning(OpeningEventRecords(earned + new.associate { it.id to epochMillis }).saved(store), new)
    }

    /**
     * Writes these after adding what [store] holds now, the earlier moment where
     * both have one. What a newer version of the game wrote is left as it is.
     */
    private fun saved(store: OpeningEventStore): OpeningEventRecords {
        var all = this
        store.readRecords()?.let { text ->
            when (val decoded = decode(text)) {
                DecodeResult.Damaged -> store.setAside(text)
                is DecodeResult.NewerVersion -> return this
                is DecodeResult.Ok -> all = OpeningEventRecords(
                    (earned.keys + decoded.earned.keys).associateWith { id ->
                        min(earned[id] ?: Long.MAX_VALUE, decoded.earned[id] ?: Long.MAX_VALUE)
                    },
                )
            }
        }
        store.writeRecords(all.encoded())
        return all
    }

    private fun encoded(): String = MultiRegionJson.encode(
        MultiRegionJson.obj(
            "version" to MultiRegionJson.number(VERSION),
            "earned" to JsonValue.Object(TreeMap(earned).mapValues { MultiRegionJson.number(it.value) }),
        ),
    )

    internal sealed interface DecodeResult {
        data class Ok(val earned: Map<String, Long>) : DecodeResult

        data class NewerVersion(val version: Long) : DecodeResult

        data object Damaged : DecodeResult
    }

    companion object {
        const val VERSION = 1L

        fun read(store: OpeningEventStore): OpeningEventRecords {
            val text = store.readRecords() ?: return OpeningEventRecords()
            return when (val decoded = decode(text)) {
                is DecodeResult.Ok -> OpeningEventRecords(decoded.earned)
                is DecodeResult.NewerVersion, DecodeResult.Damaged -> OpeningEventRecords()
            }
        }

        /**
         * Decodes [text] by checking its `"version"` first so a newer version's
         * changed payload shape is recognized as [DecodeResult.NewerVersion]
         * rather than misclassified as [DecodeResult.Damaged] (decision 2591).
         */
        internal fun decode(text: String): DecodeResult {
            val all = MiniJson.parse(text) as? JsonValue.Object ?: return DecodeResult.Damaged
            val version = all.long("version") ?: return DecodeResult.Damaged
            if (version > VERSION) return DecodeResult.NewerVersion(version)
            if (version < 1L) return DecodeResult.Damaged
            val earned = all.obj("earned")?.members ?: return DecodeResult.Damaged
            val parsed = LinkedHashMap<String, Long>(earned.size)
            for ((key, value) in earned) {
                val number = value as? JsonValue.Number ?: return DecodeResult.Damaged
                parsed[key] = number.value
            }
            return DecodeResult.Ok(parsed)
        }
    }
}

/**
 * Whether any line has a train in service no later than one on time may be:
 * `OpeningFacts.hasLineOnTime`. A line's own summary counts a train late only from
 * five minutes on, so the trains themselves are asked, at most [perLook] a look;
 * the last one found is asked first, so the answer holds while it runs to time.
 */
internal class OnTimeTrainLook(private val perLook: Int = 64) {
    private var from = 0
    private var last: Long? = null

    fun clear() {
        from = 0
        last = null
    }

    /**
     * One look at the first [count] trains of [trains3d], those out on the track.
     * [latenessOf] is how many seconds late a train runs, `null` for one of no
     * line or without a service.
     */
    fun look(trains3d: FloatArray, count: Int, latenessOf: (Long) -> Double?): Boolean {
        fun isOnTime(id: Long) = latenessOf(id)?.let { it <= ON_TIME_SECONDS } == true
        val rows = FleetOverviewMath.rowCount(trains3d, count)
        last?.let { id -> if ((0 until rows).any { trainIdAt(trains3d, it) == id } && isOnTime(id)) return true }
        last = null
        if (rows == 0) return false
        val first = from % rows
        val asked = min(perLook, rows)
        for (step in 0 until asked) {
            val id = trainIdAt(trains3d, (first + step) % rows)
            if (!isOnTime(id)) continue
            last = id
            return true
        }
        from = (first + asked) % rows
        return false
    }

    companion object {
        /** `CompanyFigures.onTimeSeconds`. */
        const val ON_TIME_SECONDS = 120.0
    }
}

/** A landmark the map draws: where, how wide and how high, metres. */
internal data class OpeningLandmark(
    val name: String, val latitude: Double, val longitude: Double, val width: Double, val height: Double,
)

/** Whether the picture on the 3D map shows a landmark: `OpeningLandmarkPhoto`. */
internal object OpeningLandmarkPhoto {
    /** A landmark counts from this size in the picture on: its height or its width over its distance from the camera. */
    const val LEAST_SIZE = 0.04

    /** The height of the ground under a landmark, metres: the plain's, as the 3D pack's own where it knows none. */
    const val GROUND = 6.0

    /** The landmarks of the bundled Taipei pack: iOS's places, and the sizes they are drawn at. */
    val BUNDLED: List<OpeningLandmark> = listOf(
        OpeningLandmark("taipeiMainStation", 25.0477174, 121.51711425, 157.4, 48.0),
        OpeningLandmark("shinKongLifeTower", 25.04598631427511, 121.51531117744537, 85.0, 244.1),
        OpeningLandmark("tw-landmark-taipei-north-gate", 25.0477291, 121.5112235, 19.40, 14.05),
        OpeningLandmark("presidentialOffice", 25.0399911, 121.5119850, 132.6, 60.0),
        OpeningLandmark("ximenRedHouse", 25.0420801, 121.5065053, 94.2, 15.4),
        OpeningLandmark("chiangKaiShekMemorialHall", 25.0346856, 121.5217163, 147.6, 70.0),
        OpeningLandmark("libertySquareGate", 25.0366529, 121.5177174, 74.8, 30.0),
        OpeningLandmark("nationalTheater", 25.0353161, 121.5182223, 107.2, 37.0),
        OpeningLandmark("nationalConcertHall", 25.0369989, 121.5192192, 103.2, 37.0),
        OpeningLandmark("tw-landmark-taipei-east-gate", 25.03901608, 121.51768999, 29.40, 17.04),
        OpeningLandmark("tw-landmark-taipei-south-gate", 25.0351268, 121.5150213, 29.06, 17.26),
        OpeningLandmark("tw-landmark-taipei-small-south-gate", 25.0369095, 121.5080853, 20.74, 16.22),
        OpeningLandmark("taipei101", 25.033946307135494, 121.56455513294843, 146.8, 508.0),
        OpeningLandmark("sunYatSenMemorialHall", 25.0400042, 121.5602918, 126.0, 30.0),
    )

    /**
     * A downloaded region's landmarks by their anchors, those the map draws. Their
     * sizes are in the pack's meshes, not beside it, so each counts as large as
     * iOS takes Hong Kong's towers to be: 40 m wide and 60 m high.
     */
    fun ofAnchors(anchors: List<RegionalLandmarkAnchor>): List<OpeningLandmark> =
        anchors.filter { it.name !in LANDMARKS_NOT_DRAWN }
            .map { OpeningLandmark(it.name, it.latitude, it.longitude, 40.0, 60.0) }

    /** Whether [camera] sees one of [places] well enough, set in the scene by [frame]. */
    fun showsLandmark(places: List<OpeningLandmark>, frame: SceneGeoFrame?, camera: CameraOrbitalState, ground: Double = GROUND): Boolean {
        if (frame == null || camera.viewportWidth <= 0 || camera.viewportHeight <= 0) return false
        val yaw = Math.toRadians(camera.yawDeg)
        val pitch = Math.toRadians(camera.pitchDeg)
        val level = camera.distance * cos(pitch)
        val eyeX = camera.targetX - level * sin(yaw)
        val eyeY = camera.targetY + camera.distance * sin(pitch)
        val eyeZ = camera.targetZ + level * cos(yaw)
        return places.any { place ->
            val x = frame.sceneX(place.longitude)
            val z = frame.sceneZ(place.latitude)
            val up = ground + place.height / 2 - eyeY
            val away = sqrt((x - eyeX) * (x - eyeX) + up * up + (z - eyeZ) * (z - eyeZ))
            // `!`: a camera whose place is not a number sees nothing.
            if (!(max(place.height, place.width) >= away * LEAST_SIZE)) return@any false
            sees(camera, x, z, place.width / 4, ground + place.height * 0.25, ground + place.height * 0.75)
        }
    }

    /**
     * Whether the middle half of a landmark's box is in the picture, so an edge of
     * it is not a photo of it: false only when all its corners before the camera
     * are beyond one side.
     */
    private fun sees(camera: CameraOrbitalState, x: Double, z: Double, half: Double, bottom: Double, top: Double): Boolean {
        val corners = (0 until 8).mapNotNull { corner ->
            projectWorldPointToScreen(
                x + if (corner and 1 == 0) -half else half,
                if (corner and 2 == 0) bottom else top,
                z + if (corner and 4 == 0) -half else half,
                camera,
            )
        }
        return corners.any { it.x >= 0 } && corners.any { it.x <= camera.viewportWidth } &&
            corners.any { it.y >= 0 } && corners.any { it.y <= camera.viewportHeight }
    }
}

/**
 * The opening's fireworks over the 3D map, asked for: they go up when the map is
 * next drawn, which takes each request once (`GameSession.takeOpeningShow`).
 * Decision 2230: a stale request expires if the festival has already ended.
 */
internal class OpeningShowRequest(private val isFestivalOn: () -> Boolean = { true }) {
    @Volatile private var waits = false

    fun ask() {
        waits = true
    }

    fun take(): Boolean {
        if (!waits) return false
        waits = false
        return isFestivalOn()
    }
}
