package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DFollowEngine.PI_FLOAT
import io.github.a91453.railwaygame.Map3DFollowEngine.most
import io.github.a91453.railwaygame.PhotoPostcardSightlineEngine as Sight
import kotlin.math.abs

/*
 * Decision 2320: the rules of the passport's city stamps and postcards, rule by rule the same as
 * iOS's decision 2318 (`Sources/GamePresentation/RailPassportEngine.swift`). The tables are in
 * RailPassportCatalogue.kt. Plain values: no Android, no file, no world. Decision 2323 added what
 * iOS's decision 2322 did: a picture as its camera measured it ([PostcardShot.Framing]), and which
 * events are more than one more of something. Change iOS first: the tests hold this file to its source.
 */

/**
 * What the player has done for the passport's city stamps. It is no part of a save: whoever keeps
 * it writes it where it likes. It only ever grows. [of] makes one.
 */
@ConsistentCopyVisibility
internal data class RailPassportProgress private constructor(
    /**
     * The stations passenger trains have called at, by the stamp of the city they are in. A station
     * goes by the name it keeps in every game, not by its number, which another game gives to
     * another station.
     */
    val stations: Map<String, Set<String>>,
    /** The landmarks whose postcards are taken ([PostcardSpot.id]). */
    val postcards: Set<String>,
) {
    /** As iOS's `JSONEncoder` with sorted keys writes it: the same progress, the same text. */
    fun encoded(): String = MultiRegionJson.encode(json())

    /** What [encoded] writes, to be part of a file. */
    fun json(): JsonValue.Object = MultiRegionJson.obj(
        "stations" to JsonValue.Object(stations.mapValues { (_, names) -> MultiRegionJson.texts(names.sortedWith(Sight.nameOrder)) }),
        "postcards" to MultiRegionJson.texts(postcards.sortedWith(Sight.nameOrder)),
    )

    /** With the postcard of [landmarkID]; the same progress for a landmark with none (decision 2322). */
    fun recording(landmarkID: String): RailPassportProgress =
        if (PostcardCatalogue.spot(landmarkID) == null) this else of(stations, postcards + landmarkID)

    /** What either holds. The order does not matter, nor does doing it again (decision 2322). */
    fun merging(other: RailPassportProgress): RailPassportProgress = of(
        (stations.keys + other.stations.keys).associateWith { stations[it].orEmpty() + other.stations[it].orEmpty() },
        postcards + other.postcards,
    )

    /** Whether it holds all that [other] does. */
    fun holds(other: RailPassportProgress): Boolean = merging(other) == this

    companion object {
        val EMPTY = RailPassportProgress(emptyMap(), emptySet())

        /**
         * Names of nothing but spaces are left out. One the catalogues do not have (a later
         * version's) is kept, and counts for nothing.
         */
        fun of(stations: Map<String, Set<String>> = emptyMap(), postcards: Set<String> = emptySet()): RailPassportProgress {
            fun named(names: Set<String>): Set<String> = names.filterNot(RailPassportEngine::isUnnamed).map(Sight::composed).toSet()
            val normalizedStations = LinkedHashMap<String, MutableSet<String>>()
            for ((rawStamp, rawNames) in stations) {
                if (RailPassportEngine.isUnnamed(rawStamp)) continue
                val cleaned = named(rawNames)
                if (cleaned.isEmpty()) continue
                normalizedStations.getOrPut(Sight.composed(rawStamp)) { LinkedHashSet() } += cleaned
            }
            return RailPassportProgress(
                normalizedStations.mapValues { (_, names) -> names.toSet() },
                named(postcards),
            )
        }

        /** Reads what [encoded] or iOS wrote. Throws [MultiRegionDecodingException] for a text that is no progress. */
        fun decoded(text: String): RailPassportProgress = decoded(MultiRegionJson.parse(text))

        /** Reads what [json] makes. */
        fun decoded(value: JsonValue): RailPassportProgress {
            val members = (value as? JsonValue.Object ?: throw MultiRegionDecodingException("A passport was expected.")).members
            fun names(value: JsonValue): Set<String> = MultiRegionJson.list(value, MultiRegionJson::asText).toSet()
            val stations = members["stations"]?.takeIf { it != JsonValue.Null }?.let {
                val byStamp = it as? JsonValue.Object ?: throw MultiRegionDecodingException("Stations by stamp were expected.")
                byStamp.members.mapValues { (_, value) -> names(value) }
            }
            val postcards = members["postcards"]?.takeIf { it != JsonValue.Null }?.let(::names)
            return of(stations.orEmpty(), postcards.orEmpty())
        }
    }
}

/** How far one city stamp is. */
internal data class RailPassportStampStatus(
    /** The stamp's ([RailPassportStamp.id]). */
    val id: String,
    /** Different stations called at, and postcards taken; they go on counting past what the stamp asks for. */
    val stationStops: Int,
    val requiredStationStops: Int,
    val postcards: Int,
    val requiredPostcards: Int,
) {
    /** Whether the stamp is in colour. */
    val isUnlocked: Boolean get() = stationStops >= requiredStationStops && postcards >= requiredPostcards
}

/**
 * How much of a region, or of a passport volume, is done. Decision 2586: an empty set
 * (`totalStamps + totalPostcards == 0`, such as an unpopulated volume or a region with no items in
 * a volume) is never complete and reports `0%` / `0.0` rather than `100%`.
 */
internal data class RailPassportCompletion(
    val unlockedStamps: Int,
    val totalStamps: Int,
    val postcards: Int,
    val totalPostcards: Int,
) {
    val isComplete: Boolean
        get() = (totalStamps + totalPostcards) > 0 && unlockedStamps == totalStamps && postcards == totalPostcards

    /** Stamps and postcards alike, from 0 to 1; 0 when the set is empty. */
    val share: Double
        get() {
            val total = totalStamps + totalPostcards
            return if (total > 0) (unlockedStamps + postcards).toDouble() / total else 0.0
        }

    /** Stamps and postcards alike, rounded down: 100 only when all are done; 0 when empty. */
    val percent: Int
        get() {
            val total = totalStamps + totalPostcards
            return if (total > 0) (unlockedStamps + postcards) * 100 / total else 0
        }
}

/** Something new in the passport, for the screen to celebrate. */
internal sealed interface RailPassportEvent {
    data class StationVisited(val stampID: String, val station: String) : RailPassportEvent
    data class PostcardTaken(val landmarkID: String) : RailPassportEvent
    data class StampUnlocked(val stampID: String) : RailPassportEvent

    /** Every stamp and every postcard of the region. */
    data class RegionCompleted(val region: StationPassportRegion) : RailPassportEvent
    data object PassportCompleted : RailPassportEvent

    /** Whether it is more than one more of something (decision 2322). */
    val isMilestone: Boolean
        get() = when (this) {
            is StationVisited, is PostcardTaken -> false
            is StampUnlocked, is RegionCompleted, PassportCompleted -> true
        }
}

/** A picture as it was taken. */
internal data class PostcardShot(
    /** What it is of; its `id` is the postcard's landmark. */
    val landmark: Sight.Landmark,
    val viewpoint: Sight.Viewpoint,
    /** Which way the camera faces, degrees from north through east. */
    val heading: Float,
    val lens: PhotoLensPreset,
    /** How wide the picture is for 1 tall. */
    val aspect: Float = Sight.DEFAULT_ASPECT,
    /** What stands about. */
    val occluders: List<Sight.Occluder> = emptyList(),
    /**
     * As a camera measured it; `null` to reckon it from [heading], [lens] and [aspect], whichever
     * way up or down the camera looks.
     */
    val framing: Framing? = null,
) {
    /** What a camera shows of the landmark, measured in its own picture, up and down as well as to the sides (decision 2322). */
    data class Framing(
        val isInPicture: Boolean,
        /** How much of the picture the landmark fills, the fuller of its height and width; over 1 it is cut off. */
        val share: Float,
    )
}

/** Whether a picture is a postcard, and if not, why. */
internal sealed interface PostcardVerdict {
    data object Accepted : PostcardVerdict

    /** The landmark has no postcard. */
    data object NoPostcard : PostcardVerdict

    /** Taken in a tunnel. */
    data object Underground : PostcardVerdict

    /** Farther than [RailPassportEngine.FARTHEST]. */
    data object TooFar : PostcardVerdict

    /** The camera faces another way. */
    data object NotInPicture : PostcardVerdict

    /** Too small in the picture: nearer, or a longer lens. */
    data object TooSmall : PostcardVerdict

    /** Cut off by the picture's edge: farther, or a wider lens. */
    data object CutOff : PostcardVerdict

    /** Something hides it, with the way round where there is one. */
    data class Hidden(val obstruction: Sight.Obstruction) : PostcardVerdict
}

/** Every function is pure and gives the same answer in whatever order things were done. */
internal object RailPassportEngine {
    /** The farthest a postcard is taken from, metres: beyond it the 3D map draws no shadows (decision 2315). */
    const val FARTHEST: Float = 4_000f

    /** The least of the picture the landmark fills, a third of what is comfortable. */
    const val LEAST_SHARE: Float = 0.2f

    // region Doing something

    /** The passport after something was done, and what is new in it. */
    data class Update(
        val progress: RailPassportProgress,
        /**
         * In the order to show them: the station or the postcard, the stamp, the region, the
         * passport. Empty when nothing is new.
         */
        val events: List<RailPassportEvent>,
    )

    data class PhotoResult(val verdict: PostcardVerdict, val update: Update)

    /**
     * A train called at [station] ([RailPassportProgress.stations]) in the city of [stampID]. One
     * that carries no passengers, a station already counted and a city with no stamp change nothing.
     */
    fun recordStop(station: String, stampID: String, carriesPassengers: Boolean, progress: RailPassportProgress): Update {
        if (!carriesPassengers || RailPassportStampCatalogue.stamp(stampID) == null || isUnnamed(station)) {
            return Update(progress, emptyList())
        }
        val visited = progress.stations[stampID].orEmpty() + station
        val after = RailPassportProgress.of(progress.stations + (stampID to visited), progress.postcards)
        return Update(after, events(progress, after))
    }

    /** [shot] was taken: its postcard is kept when the [verdict] accepts it. */
    fun recordPhoto(shot: PostcardShot, progress: RailPassportProgress): PhotoResult {
        val verdict = verdict(shot)
        if (verdict != PostcardVerdict.Accepted) return PhotoResult(verdict, Update(progress, emptyList()))
        val after = progress.recording(shot.landmark.id)
        return PhotoResult(verdict, Update(after, events(progress, after)))
    }

    // endregion

    // region The picture

    /**
     * Whether [shot] is its landmark's postcard. The lens, the hour and the exposure the postcard
     * recommends are advice: any that show the landmark well will do.
     */
    fun verdict(shot: PostcardShot): PostcardVerdict {
        val spot = PostcardCatalogue.spot(shot.landmark.id) ?: return PostcardVerdict.NoPostcard
        if (shot.viewpoint.place == Sight.Place.UNDERGROUND_TRACK) return PostcardVerdict.Underground
        val plan = Sight.plan(shot.landmark, shot.viewpoint, shot.aspect, shot.occluders)
        if (!(plan.distance <= FARTHEST)) return PostcardVerdict.TooFar
        if (!(shot.framing?.isInPicture ?: isInPicture(shot, plan))) return PostcardVerdict.NotInPicture
        // The plan's share is with its own lens; a picture's grows with the focal length.
        val share = shot.framing?.share ?: (plan.share * shot.lens.focalLength.toFloat() / plan.lens.focalLength.toFloat())
        if (!(share >= LEAST_SHARE)) return PostcardVerdict.TooSmall
        // A train's window cannot step back: from beside the line, the recommended lens is as much
        // of the landmark as there is to have.
        val isAsWideAsAdvised = spot.vantage == Sight.Mode.TRAIN_WINDOW && shot.lens.focalLength <= spot.recommendedLens.focalLength
        if (!(share <= 1f || isAsWideAsAdvised)) return PostcardVerdict.CutOff
        return plan.obstruction?.let(PostcardVerdict::Hidden) ?: PostcardVerdict.Accepted
    }

    /**
     * Whether the landmark's middle is between the picture's sides, or, from right beside it, the
     * camera faces some part of it. How far up or down the camera looks is not asked:
     * [PostcardShot.framing] does.
     */
    private fun isInPicture(shot: PostcardShot, plan: Sight.Plan): Boolean {
        if (!shot.heading.isFinite()) return false
        val turn = StrictMath.IEEEremainder((plan.bearing - shot.heading).toDouble(), 360.0).toFloat()
        val off = abs(turn) * PI_FLOAT / 180f
        val halfPicture = shot.lens.horizontalFieldOfView(shot.aspect) / 2f
        val halfWidth = shot.landmark.width / 2f
        val halfLandmark = if (plan.distance > halfWidth) StrictMath.asin((halfWidth / plan.distance).toDouble()).toFloat() else PI_FLOAT
        return off <= most(halfPicture, halfLandmark)
    }

    // endregion

    // region How far it is

    /** Decision 2586: every passport volume present in the catalogues, ascending. */
    val volumes: List<Int>
        get() = volumes(RailPassportStampCatalogue.stamps, PostcardCatalogue.spots)

    internal fun volumes(stamps: List<RailPassportStamp>, postcards: List<PostcardSpot>): List<Int> =
        (stamps.map { it.volume } + postcards.map { it.volume }).distinct().sorted()

    fun status(stamp: RailPassportStamp, progress: RailPassportProgress): RailPassportStampStatus = RailPassportStampStatus(
        id = stamp.id,
        stationStops = progress.stations[stamp.id]?.size ?: 0,
        requiredStationStops = stamp.requiredStationStops,
        postcards = PostcardCatalogue.spots(stamp.id, stamp.volume).count { it.id in progress.postcards },
        requiredPostcards = stamp.requiredPostcards,
    )

    internal fun status(
        stamp: RailPassportStamp,
        progress: RailPassportProgress,
        postcards: List<PostcardSpot>,
    ): RailPassportStampStatus = RailPassportStampStatus(
        id = stamp.id,
        stationStops = progress.stations[stamp.id]?.size ?: 0,
        requiredStationStops = stamp.requiredStationStops,
        postcards = postcards.count { it.stampID == stamp.id && it.volume == stamp.volume && it.id in progress.postcards },
        requiredPostcards = stamp.requiredPostcards,
    )

    /** Every stamp's, in the catalogue's order. */
    fun statuses(progress: RailPassportProgress): List<RailPassportStampStatus> =
        RailPassportStampCatalogue.stamps.map { status(it, progress) }

    /** Every stamp's in [volume], in the catalogue's order. */
    fun statuses(progress: RailPassportProgress, volume: Int): List<RailPassportStampStatus> =
        RailPassportStampCatalogue.stampsInVolume(volume).map { status(it, progress) }

    /**
     * How much of [region] in [volume] is done; of the whole [volume] for `null`. Defaults to
     * [RailPassportStampCatalogue.DEFAULT_VOLUME] (Vol. 1) so later volumes never lower an earlier
     * volume's completion denominator.
     */
    fun completion(
        progress: RailPassportProgress,
        region: StationPassportRegion? = null,
        volume: Int = RailPassportStampCatalogue.DEFAULT_VOLUME,
    ): RailPassportCompletion {
        val stamps = if (region == null) RailPassportStampCatalogue.stampsInVolume(volume) else RailPassportStampCatalogue.stamps(region, volume)
        val spots = if (region == null) PostcardCatalogue.spotsInVolume(volume) else PostcardCatalogue.spots(region, volume)
        return RailPassportCompletion(
            unlockedStamps = stamps.count { status(it, progress).isUnlocked },
            totalStamps = stamps.size,
            postcards = spots.count { it.id in progress.postcards },
            totalPostcards = spots.size,
        )
    }

    internal fun completion(
        progress: RailPassportProgress,
        region: StationPassportRegion? = null,
        volume: Int = RailPassportStampCatalogue.DEFAULT_VOLUME,
        stamps: List<RailPassportStamp>,
        postcards: List<PostcardSpot>,
    ): RailPassportCompletion {
        val volumeStamps = stamps.filter { it.volume == volume && (region == null || it.region == region) }
        val volumeSpots = postcards.filter { it.volume == volume && (region == null || it.region == region) }
        return RailPassportCompletion(
            unlockedStamps = volumeStamps.count { status(it, progress, postcards).isUnlocked },
            totalStamps = volumeStamps.size,
            postcards = volumeSpots.count { it.id in progress.postcards },
            totalPostcards = volumeSpots.size,
        )
    }

    /** Whether every stamp and postcard of [volume] is done. */
    fun isVolumeCompleted(volume: Int, progress: RailPassportProgress): Boolean =
        completion(progress, volume = volume).isComplete

    internal fun isVolumeCompleted(
        volume: Int,
        progress: RailPassportProgress,
        stamps: List<RailPassportStamp>,
        postcards: List<PostcardSpot>,
    ): Boolean = completion(progress, volume = volume, stamps = stamps, postcards = postcards).isComplete

    // endregion

    // region What is new

    /**
     * What [after] has that [before] had not, in the order to show it ([Update.events]), the stamps
     * and postcards in the catalogues'. Region and passport completions are evaluated per volume
     * (decision 2586) so adding a later volume neither regresses an earlier volume's completion nor
     * retriggers its celebration.
     */
    fun events(before: RailPassportProgress, after: RailPassportProgress): List<RailPassportEvent> =
        events(before, after, RailPassportStampCatalogue.stamps, PostcardCatalogue.spots)

    internal fun events(
        before: RailPassportProgress,
        after: RailPassportProgress,
        stamps: List<RailPassportStamp>,
        postcards: List<PostcardSpot>,
    ): List<RailPassportEvent> {
        if (before == after) return emptyList()
        val volumes = volumes(stamps, postcards)
        return buildList {
            for (stamp in stamps) {
                val new = after.stations[stamp.id].orEmpty() - before.stations[stamp.id].orEmpty()
                new.sortedWith(Sight.nameOrder).mapTo(this) { RailPassportEvent.StationVisited(stamp.id, it) }
            }
            for (spot in postcards) {
                if (spot.id in after.postcards && spot.id !in before.postcards) add(RailPassportEvent.PostcardTaken(spot.id))
            }
            for (stamp in stamps) {
                if (status(stamp, after, postcards).isUnlocked && !status(stamp, before, postcards).isUnlocked) {
                    add(RailPassportEvent.StampUnlocked(stamp.id))
                }
            }
            for (region in StationPassportRegion.entries) {
                if (volumes.any { volume ->
                        completion(after, region, volume, stamps, postcards).isComplete &&
                            !completion(before, region, volume, stamps, postcards).isComplete
                    }
                ) {
                    add(RailPassportEvent.RegionCompleted(region))
                }
            }
            if (volumes.any { volume ->
                    isVolumeCompleted(volume, after, stamps, postcards) &&
                        !isVolumeCompleted(volume, before, stamps, postcards)
                }
            ) {
                add(RailPassportEvent.PassportCompleted)
            }
        }
    }

    // endregion

    /** Whether [name] is nothing but white space, as Unicode counts it, or empty. */
    fun isUnnamed(name: String): Boolean = name.all {
        it in '\u0009'..'\u000D' || it == '\u0020' || it == '\u0085' || it == '\u00A0' || it == '\u1680' ||
            it in '\u2000'..'\u200A' || it == '\u2028' || it == '\u2029' || it == '\u202F' || it == '\u205F' || it == '\u3000'
    }
}
