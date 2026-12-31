package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ui.panels.NetworkExtremesPresentation
import io.github.a91453.railwaygame.ui.panels.NetworkPostcardInput
import io.github.a91453.railwaygame.ui.panels.postcardLineCode
import java.io.File
import java.io.IOException
import java.io.OutputStream
import kotlin.coroutines.cancellation.CancellationException
import kotlin.math.hypot
import kotlin.math.roundToLong

// Decision 2034: the way from the running game to the network's records
// (decisions 2023 and 2028) and its postcard (decision 2030), as on iOS
// (decisions 2011 and 215): what is read of the game at the moment one of them
// is opened, which page is behind which, where a record is on the map, and the
// picture handed to other apps. Pure Kotlin, JVM-testable.

/** The network at the moment its records or its postcard were opened; the game running on changes neither. */
class NetworkSnapshot(
    val map: WorldMap,
    val region: WorldRegionInfo?,
    /** Since the game's first midnight. */
    val seconds: Long,
    val economy: WorldEconomySummary?,
    val lines: List<Line>,
) {
    class Line(
        val summary: LineSummary,
        /** Its stops in order, by [StationPlace.index]. */
        val stationIndices: List<Int>,
        /** The way its trains go, once along it (a ring's whole lap); 0 where they have none. */
        val lengthMetres: Long,
    )

    companion object {
        /**
         * Reads each of [lines] once, on the GameCore thread: [stopsOf] and
         * [capacityOf] are [GameCoreNative.lineStops] and
         * [GameCoreNative.lineCapacityJson] by a line's index. A line GameCore
         * says nothing of keeps no stops or no length, and holds no record for it.
         */
        fun read(
            map: WorldMap,
            region: WorldRegionInfo?,
            seconds: Long,
            economy: WorldEconomySummary?,
            lines: List<LineSummary>,
            stopsOf: (Int) -> LongArray?,
            capacityOf: (Int) -> ByteArray?,
        ): NetworkSnapshot = NetworkSnapshot(
            map, region, seconds, economy,
            lines.map { line ->
                Line(
                    line,
                    stationIndices = stationIndices(safely { stopsOf(line.index) }),
                    lengthMetres = lengthMetres(AdvisorTelemetryJson.lineCapacity(safely { capacityOf(line.index) })),
                )
            },
        )

        private fun stationIndices(stops: LongArray?): List<Int> {
            if (stops == null) return emptyList()
            return (0 until stops.size / GameCoreNative.LINE_STOP_STRIDE)
                .map { stops[it * GameCoreNative.LINE_STOP_STRIDE].toInt() }
                .filter { it >= 0 }
        }

        /** Every stretch, each told once; none unless the length of each is known, so no line is told shorter than it is. */
        private fun lengthMetres(line: LineCapacityTelemetry?): Long {
            val legs = line?.legs ?: return 0
            return legs.sumOf { it.lengthMetres ?: return 0 }
        }

        /** An older library without the function, or one that refuses, costs that figure and not the game. */
        private inline fun <Answer> safely(ask: () -> Answer?): Answer? = try {
            ask()
        } catch (_: LinkageError) {
            null
        } catch (_: RuntimeException) {
            null
        }
    }
}

/** What the records and the postcard say, worked out of a [snapshot] once for both. */
class NetworkRecords private constructor(
    val snapshot: NetworkSnapshot,
    val extremes: NetworkExtremes,
    /** All the track there is, each of two side by side, as iOS counts it. */
    val trackMetres: Double,
) {
    /** A line's own colour by its ID; a line with none is left out. */
    val lineColors: Map<Long, Int> = snapshot.lines.map { it.summary }.filter { it.colorRgb in 0..0xFFFFFF }.associate { it.id to it.colorRgb }

    private val poster = lazy { PostcardSchematicPoster.of(schematicInput(), hasLegend = snapshot.lines.isNotEmpty()) }

    /** Decision 2353: the postcard's route map, once [workOutPoster] has; `null` until then. */
    val posterOrNull: PostcardSchematicPoster? get() = if (poster.isInitialized()) poster.value else null

    /** Works the route map out the first time, a while on a large network: off the main thread. */
    fun workOutPoster(): PostcardSchematicPoster = poster.value

    @Volatile private var geographic: PostcardGeographicPoster? = null

    /** Decision 2413: the postcard's map of [style], once it was worked out; `null` until then. */
    fun mapOrNull(style: PostcardMapStyle): PostcardPosterMap? = when (style) {
        PostcardMapStyle.SCHEMATIC -> posterOrNull
        PostcardMapStyle.GEOGRAPHIC -> geographic
    }

    /**
     * Works out the map of the lines where they run the first time, a while on a
     * large network: off the main thread. [readWater] is asked for the water of the
     * game's region then, and not again.
     */
    @Synchronized
    fun workOutGeographic(readWater: (WorldRegionInfo) -> NetworkOverviewWater?): PostcardGeographicPoster = geographic ?: run {
        val geo = SceneGeoFrame.of(snapshot.region, snapshot.map.stations)
        val water = if (geo == null) null else snapshot.region?.let(readWater)
        PostcardGeographicPoster.of(schematicInput(), trackPieces(snapshot), geo, water, hasLegend = snapshot.lines.isNotEmpty())
    }.also { geographic = it }

    /**
     * The stations and lines the route map is drawn from. A station's place in
     * GameCore's list stands in for its ID, which it is in the order of; the
     * scene's x runs east and its z south, in metres, as the drawing's do.
     */
    internal fun schematicInput() = PostcardSchematicInput(
        stations = snapshot.map.stations.map {
            PostcardSchematicInput.Station(it.index.toLong(), it.name, it.sceneX.toDouble(), it.sceneZ.toDouble(), it.isDepot)
        },
        lines = snapshot.lines.map { line ->
            val summary = line.summary
            PostcardSchematicInput.Line(
                id = summary.id,
                code = postcardLineCode(summary.id, summary.code.ifBlank { summary.automaticCode.orEmpty() }),
                rgb = LineBadge.colorOf(summary.id, summary.colorRgb),
                isRing = summary.isRing,
                stops = line.stationIndices.map { it.toLong() },
            )
        },
    )

    /** What the postcard is written from. */
    fun postcardInput(companyName: String, mapName: String, gameName: String, credit: String): NetworkPostcardInput = NetworkPostcardInput(
        companyName = companyName,
        mapName = mapName,
        day = Math.floorDiv(snapshot.seconds, SECONDS_PER_DAY) + 1,
        yesterdayRiders = snapshot.economy?.yesterdayFareTrips ?: 0,
        // GameCore tells of today and yesterday only: no figure rather than one made up.
        totalRiders = 0,
        trackMetres = trackMetres,
        stations = snapshot.economy?.passengerStationCount?.toLong() ?: 0,
        trains = snapshot.economy?.trainCount?.toLong() ?: 0,
        lines = snapshot.lines.map { line ->
            NetworkPostcardInput.Line(line.summary.id, line.summary.name, line.summary.code.ifBlank { line.summary.automaticCode.orEmpty() }, LineBadge.colorOf(line.summary.id, line.summary.colorRgb))
        },
        extremes = extremes,
        gameName = gameName,
        credit = credit,
    )

    companion object {
        private const val SECONDS_PER_DAY = 86_400L

        /** Compares every two stations and measures every track: off the main thread. */
        fun of(snapshot: NetworkSnapshot): NetworkRecords = NetworkRecords(
            snapshot,
            NetworkExtremesEngine.compute(stationInputs(snapshot.map.stations), snapshot.lines.map(::lineInput)),
            trackMetres(snapshot),
        )

        /**
         * GameCore keeps its stations in the order of their IDs, so a station's
         * index settles a tie as its ID would, and says which station to go to.
         */
        private fun stationInputs(stations: List<StationPlace>) = stations
            .filter { it.sceneX.isFinite() && it.sceneZ.isFinite() }
            .map { station ->
                NetworkExtremesEngine.StationInput(
                    id = station.index.toLong(),
                    name = station.name,
                    worldX = (station.sceneX * NetworkExtremesEngine.WORLD_UNITS_PER_METRE).roundToLong(),
                    worldY = (station.sceneZ * NetworkExtremesEngine.WORLD_UNITS_PER_METRE).roundToLong(),
                    latitude = station.latitude,
                    longitude = station.longitude,
                    isDepot = station.isDepot,
                )
            }

        private fun lineInput(line: NetworkSnapshot.Line) = NetworkExtremesEngine.LineInput(
            id = line.summary.id,
            name = line.summary.name,
            stopIds = line.stationIndices.map { it.toLong() },
            lengthMetres = line.lengthMetres,
            yesterdayRiders = line.summary.yesterdayBoardings,
            isFreight = line.summary.isFreight,
            // Buying is the only way to a line on Android, and one bought counts from the start.
            isOpenedOrBought = true,
        )

        /** Every piece of track in the scene's metres, as x, y pairs. */
        private fun trackPieces(snapshot: NetworkSnapshot): List<DoubleArray> {
            val map = snapshot.map
            return NetworkOverviewMap.from(map, SceneGeoFrame.of(snapshot.region, map.stations), water = null)?.tracks.orEmpty()
        }

        private fun trackMetres(snapshot: NetworkSnapshot): Double = trackPieces(snapshot).sumOf { piece ->
            (2 until piece.size step 2).sumOf { hypot(piece[it] - piece[it - 2], piece[it + 1] - piece[it - 1]) }
        }
    }
}

/** Whether the panel tells of a [NetworkSnapshot]. */
internal val HudPanel.showsNetworkRecords: Boolean get() = this == HudPanel.RECORDS || this == HudPanel.POSTCARD

/** The records and the postcard among the HUD's panels: iOS has the records on a sheet over the postcard's. */
internal data class NetworkRecordsPages(
    val panel: HudPanel = HudPanel.NONE,
    /** The records were opened from the postcard and go back to it. */
    val recordsOverPostcard: Boolean = false,
) {
    fun postcardOpened() = NetworkRecordsPages(HudPanel.POSTCARD)

    fun recordsOpened() = NetworkRecordsPages(HudPanel.RECORDS, recordsOverPostcard = panel == HudPanel.POSTCARD)

    /** The close button and the back gesture alike. */
    fun closed() = if (panel == HudPanel.RECORDS && recordsOverPostcard) postcardOpened() else NetworkRecordsPages()
}

/** Where a tap on a record goes. */
internal sealed interface NetworkRecordPlace {
    data class Station(val station: StationPlace) : NetworkRecordPlace
    data class Line(val line: LineSummary) : NetworkRecordPlace
}

/**
 * The station or the line of a record as the game has it now; `null` when it
 * is gone, for the game ran on since the records were read.
 */
internal fun networkRecordPlace(
    target: NetworkExtremesPresentation.Target,
    stations: List<StationPlace>,
    lines: List<LineSummary>,
): NetworkRecordPlace? = when (target) {
    is NetworkExtremesPresentation.Target.Station ->
        stations.firstOrNull { it.index.toLong() == target.stationId && it.name == target.name && it.sceneX.isFinite() && it.sceneZ.isFinite() }
            ?.let(NetworkRecordPlace::Station)
    is NetworkExtremesPresentation.Target.Line -> lines.firstOrNull { it.id == target.lineId }?.let(NetworkRecordPlace::Line)
}

/** The postcard as a picture for other apps. */
internal object PostcardPicture {
    /** iOS's width (`PostcardLayout.scale`): the same on every device, whatever the card's on the screen. */
    const val WIDTH_PX = 1_200

    /** With very large text the card grows tall; past this the picture is made smaller, not cut. */
    const val LONGEST_PX = 4_096

    const val MIME_TYPE = "image/png"

    /** The folder in the app's cache, and the only one `res/xml/shared_files.xml` lets another app read of. */
    const val FOLDER = "postcards"

    /** Another app may still be reading the one shared before. */
    const val KEPT = 3

    private const val PREFIX = "network-postcard-"
    private const val SUFFIX = ".png"

    /** How much larger than on the screen a card of [width] by [height] pixels is drawn; 1 for one not laid out yet. */
    fun scale(width: Float, height: Float): Float =
        if (width > 0f && height > 0f) minOf(WIDTH_PX / width, LONGEST_PX / height) else 1f

    /**
     * The picture [encode] writes, as a file of its own named by [stamp];
     * `null` where it cannot be written, with nothing half-written left.
     */
    fun write(cacheDir: File, stamp: Long, encode: (OutputStream) -> Boolean): File? {
        val folder = File(cacheDir, FOLDER)
        if (!folder.isDirectory && !folder.mkdirs()) return null
        val written = File(folder, "$PREFIX$stamp.tmp")
        val picture = File(folder, "$PREFIX$stamp$SUFFIX")
        val isWhole = try {
            written.outputStream().use(encode)
        } catch (_: IOException) {
            false
        }
        if (!isWhole || !written.renameTo(picture)) {
            written.delete()
            return null
        }
        pictures(folder).dropLast(KEPT).forEach { it.delete() }
        return picture
    }

    /** The oldest first. */
    private fun pictures(folder: File): List<File> = folder.listFiles().orEmpty()
        .mapNotNull { file -> file.name.removeSurrounding(PREFIX, SUFFIX).toLongOrNull()?.let { it to file } }
        .sortedBy { it.first }.map { it.second }

    /** Makes the picture and hands it on; `false` when either fails, for the player to be told, and never a crash. */
    suspend fun share(make: suspend () -> File?, handOn: (File) -> Unit): Boolean = try {
        make()?.let(handOn) != null
    } catch (cancelled: CancellationException) {
        throw cancelled
    } catch (_: IOException) {
        false
    } catch (_: RuntimeException) {
        // No app takes a picture, the provider refuses the file, or the card was not drawn yet.
        false
    }
}
