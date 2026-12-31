package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RealTrainMotionEngine.Coordinate
import io.github.a91453.railwaygame.RealTrainMotionEngine.OperationLine
import io.github.a91453.railwaygame.RealTrainMotionEngine.OperationStation
import io.github.a91453.railwaygame.RealTrainMotionEngine.RGB
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealLineShape
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealServiceDay
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealTrainPerformance
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealTrainRun
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealTrainTraffic
import io.github.a91453.railwaygame.RealTrainMotionEngine.WorldFrame as MotionWorldFrame
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.withLock

/*
 * Decision 2491: pure-Kotlin runtime wiring connecting [UnboughtRealTrainsBridge],
 * [IdleFollowTargetSelector], [RealRailwayData], and Android's 2D/3D map layers
 * (zero `android.*` / `androidx.*` imports, zero non-null assertions).
 *
 * Responsibilities:
 * 1. [AcquiredRealLineIdsReader]: streams `acquisitions[*].realLine` from a
 *    GameCore save + owned catalog lines and expands aliases (`tra_sched:*` <->
 *    `tra:*`, `thsr_sched:THSR` <-> `thsr:THSR`, `mrt:*` <-> `trtc:*`, Alishan
 *    compound lines) so bought lines vanish instantaneously without double trains.
 * 2. [UnboughtRealTrainsDataLoader]: builds [RealTrainTraffic] directly from
 *    already-bundled [RealRailwayData] (`metro_runs.json`, `tra_branch_runs.json`,
 *    `track_stations.geojson`, `track_lines.geojson`) with zero extra APK bytes.
 * 3. [UnboughtRealTrainsRuntime]: maintains 2D markers, 3D Filament consists,
 *    and sticky [IdleFollowTargetSelector] state with a strict zero-overhead
 *    no-op fast path when no real-railway traffic source is active.
 * 4. [UnboughtConsist3DPlanner]: pure-Kotlin 3D draw budget & DynamicConsistSizing
 *    selector consumed by `FilamentMap3D`.
 */

/** Extracts canonical + alias-expanded acquired real line IDs from live GameCore snapshots. */
internal object AcquiredRealLineIdsReader {
    private val SAVED = JsonOutline.of(
        "world" to JsonOutline.of(
            "acquisitions" to JsonOutline.of(
                "kind" to JsonOutline.WHOLE,
                "realLine" to JsonOutline.WHOLE,
            ),
            "lines" to JsonOutline.of(
                "name" to JsonOutline.WHOLE,
                "code" to JsonOutline.WHOLE,
            ),
        ),
    )

    /**
     * Reads every owned real railway line ID from [save] (`world.acquisitions`
     * with `kind == "railway"` or omitted) unioned with owned [buyableLines]
     * (`isOwned == true`) and catalog-matched `(name, code)` lines, then expands
     * all site/operations aliases and Alishan compound lines via
     * [UnboughtRealTrainsBridge.expandAcquiredLineKeys].
     */
    fun read(
        save: ByteArray?,
        buyableLines: List<BuyableLineSummary> = emptyList(),
    ): Set<String> {
        val raw = LinkedHashSet<String>()
        for (line in buyableLines) {
            if (line.isOwned && line.key.isNotBlank()) {
                raw.add(line.key.trim())
            }
        }
        val world = (save?.let(SAVED::read) as? JsonValue.Object)?.obj("world")
        if (world != null) {
            val acquisitions = world.array("acquisitions").orEmpty().filterIsInstance<JsonValue.Object>()
            for (bought in acquisitions) {
                if ((bought.string("kind") ?: "railway") != "railway") continue
                val real = bought.string("realLine")?.trim()
                if (!real.isNullOrEmpty()) raw.add(real)
            }
            if (buyableLines.isNotEmpty()) {
                val soldByNameCode = HashMap<Pair<String, String>, String>(buyableLines.size)
                for (line in buyableLines) {
                    if (line.key.isNotBlank() && line.defaultName.isNotBlank() && line.code.isNotBlank()) {
                        soldByNameCode[line.defaultName to line.code] = line.key
                    }
                }
                val worldLines = world.array("lines").orEmpty().filterIsInstance<JsonValue.Object>()
                for (line in worldLines) {
                    val name = line.string("name").orEmpty()
                    val code = line.string("code").orEmpty()
                    soldByNameCode[name to code]?.let { raw.add(it) }
                }
            }
        }
        return UnboughtRealTrainsBridge.expandAcquiredLineKeys(raw)
    }
}

/**
 * Builds map-bounded [RealTrainTraffic] directly from Android's already-bundled
 * [RealRailwayData] (`metro_runs.json`, `tra_branch_runs.json`, `track_stations.geojson`,
 * `track_lines.geojson`) so live unbought real trains run across Taiwan and
 * installed overseas PAD packs with zero extra APK asset bloat.
 */
internal object UnboughtRealTrainsDataLoader {
    private const val DEFAULT_MARGIN_METRES: Double = 2_000.0
    private const val DEFAULT_COLOR_INT: Int = 0x5C6B8A

    /** Maps a [WorldRegionInfo] to its [RealRailwayMap], or `null` for blank/unknown maps. */
    fun mapFor(region: WorldRegionInfo?): RealRailwayMap? {
        if (region == null) return null
        return when (region.regionId?.trim()) {
            "taiwan" -> RealRailwayMap.TAIWAN
            "hongKong" -> RealRailwayMap.HONG_KONG
            "fukuoka" -> RealRailwayMap.KYUSHU
            "jp-kansai" -> RealRailwayMap.KANSAI
            "rovaniemi" -> RealRailwayMap.ROVANIEMI
            else -> null
        }
    }

    /** Builds a [MotionWorldFrame] matching GameCore's anchor and bounds, or `null` for blank maps. */
    fun worldFrameOf(region: WorldRegionInfo?): MotionWorldFrame? {
        if (region == null) return null
        if (region.anchorLatitudeE7 == 0L && region.anchorLongitudeE7 == 0L) return null
        if (region.boundsWidth <= 0L || region.boundsHeight <= 0L) return null
        val anchor = GeoAnchor.create(region.anchorLatitudeE7, region.anchorLongitudeE7) ?: return null
        val bounds = CatalogWorldBounds(region.boundsWidth, region.boundsHeight)
        return MotionWorldFrame.of(anchor, bounds)
    }

    /**
     * Computes Filament scene origin `(originX, originY)` in world units matching
     * `Scene3DBuilder.sceneOrigin` and `SceneGeoFrame.of`: anchored to station 0
     * when placed, else the map midpoint.
     */
    fun sceneOriginOf(frame: MotionWorldFrame, stations: List<StationPlace>): Pair<Double, Double> {
        val first = stations
            .filter {
                it.latitude.isFinite() && it.longitude.isFinite() &&
                    it.sceneX.isFinite() && it.sceneZ.isFinite()
            }
            .minByOrNull { it.index }
            ?: return frame.middleX to frame.middleY
        val wp = frame.worldPosition(first.latitude, first.longitude)
        if (!wp.x.isFinite() || !wp.y.isFinite()) return frame.middleX to frame.middleY
        val originX = wp.x - first.sceneX.toDouble() * Map3DRealTrainsEngine.METRE
        val originY = wp.y - first.sceneZ.toDouble() * Map3DRealTrainsEngine.METRE
        return if (originX.isFinite() && originY.isFinite()) {
            originX to originY
        } else {
            frame.middleX to frame.middleY
        }
    }

    /**
     * Converts [data] into a map-bounded [RealTrainTraffic] covering every urban,
     * overseas, and TRA branch/trunk line overlapping `(region.anchor, region.bounds)`.
     */
    fun buildTraffic(
        data: RealRailwayData,
        region: WorldRegionInfo,
        marginMetres: Double = DEFAULT_MARGIN_METRES,
    ): RealTrainTraffic {
        val frame = worldFrameOf(region) ?: return RealTrainTraffic(emptyList())
        val bounds = CatalogWorldBounds(region.boundsWidth, region.boundsHeight)
        val u = WorldCoordinate.UNITS_PER_METRE.toDouble()
        val c0World = frame.worldPositionFromMetres(
            east = -frame.middleX / u - marginMetres,
            south = -frame.middleY / u - marginMetres,
        )
        val c1World = frame.worldPositionFromMetres(
            east = (bounds.width.toDouble() - frame.middleX) / u + marginMetres,
            south = (bounds.height.toDouble() - frame.middleY) / u + marginMetres,
        )
        val minLat = minOf(frame.coordinate(c0World.x, c0World.y).latitude, frame.coordinate(c1World.x, c1World.y).latitude)
        val maxLat = maxOf(frame.coordinate(c0World.x, c0World.y).latitude, frame.coordinate(c1World.x, c1World.y).latitude)
        val minLon = minOf(frame.coordinate(c0World.x, c0World.y).longitude, frame.coordinate(c1World.x, c1World.y).longitude)
        val maxLon = maxOf(frame.coordinate(c0World.x, c0World.y).longitude, frame.coordinate(c1World.x, c1World.y).longitude)

        fun isNear(coord: Coordinate): Boolean =
            coord.latitude in minLat..maxLat && coord.longitude in minLon..maxLon

        val lines = ArrayList<RealTrainTraffic.Line>()

        // 1. Urban & overseas lines from metro_runs.json (skip split "after"/"through"/"to" variants).
        for ((key, lineRuns) in data.metroRuns) {
            if (' ' in key) continue
            val colon = key.indexOf(':')
            if (colon <= 0 || colon >= key.length - 1) continue
            val sys = key.substring(0, colon)
            val lineId = key.substring(colon + 1)
            val siteSys = RealTrainMotionEngine.SITE_SYSTEMS[sys] ?: sys
            buildTrafficLine(
                opsSystem = sys,
                siteSystem = siteSys,
                lineId = lineId,
                runs = lineRuns,
                data = data,
                isNear = ::isNear,
            )?.let { lines.add(it) }
        }

        // 2. Taiwan Railway branch & trunk lines from tra_branch_runs.json.
        for ((network, lineRuns) in data.branchRuns) {
            if (network.isBlank()) continue
            buildTrafficLine(
                opsSystem = "tra",
                siteSystem = "tra_sched",
                lineId = network,
                runs = lineRuns,
                data = data,
                isNear = ::isNear,
            )?.let { lines.add(it) }
        }

        return RealTrainTraffic(lines)
    }

    private fun buildTrafficLine(
        opsSystem: String,
        siteSystem: String,
        lineId: String,
        runs: RealLineRuns,
        data: RealRailwayData,
        isNear: (Coordinate) -> Boolean,
    ): RealTrainTraffic.Line? {
        if (runs.stops.size < 2 || runs.runs.isEmpty()) return null
        val stopKey = "$siteSystem|$lineId"
        val lineStopsMap = data.stops[stopKey].orEmpty()
        val coords = ArrayList<Coordinate>(runs.stops.size)
        val opStations = ArrayList<OperationStation>(runs.stops.size)
        for (stopName in runs.stops) {
            val geo = lineStopsMap[stopName] ?: data.stations["$siteSystem|$stopName"]?.point ?: return null
            if (!geo.latitude.isFinite() || !geo.longitude.isFinite()) return null
            coords.add(Coordinate(geo.latitude, geo.longitude))
            opStations.add(OperationStation(name = stopName, latitude = geo.latitude, longitude = geo.longitude))
        }
        if (coords.none(isNear)) return null
        val shapeCoords = if (runs.ring && coords.size >= 3) coords + coords.first() else coords
        val shape = RealLineShape.of(shapeCoords) ?: return null
        val stationKm = shape.cumulativeKm.take(runs.stops.size)
        val ringKm = if (runs.ring) shape.lengthKm else null
        val performance = RealTrainPerformance.of(opsSystem)
        val byBit = Array(8) { ArrayList<Triple<String, RealTrainRun, String?>>() }
        for ((runIndex, rawRun) in runs.runs.withIndex()) {
            if (rawRun.positioning || rawRun.at.size < 2) continue
            val runStops = ArrayList<RealTrainRun.Stop>(rawRun.at.size)
            var valid = true
            for (i in rawRun.at.indices) {
                val stopIdx = rawRun.at[i]
                if (stopIdx !in stationKm.indices) {
                    valid = false
                    break
                }
                val arr = rawRun.times.getOrNull(2 * i)?.toInt() ?: run {
                    valid = false
                    break
                }
                val dep = rawRun.times.getOrNull(2 * i + 1)?.toInt() ?: run {
                    valid = false
                    break
                }
                runStops.add(RealTrainRun.Stop(km = stationKm[stopIdx], arrival = arr, departure = dep))
            }
            if (!valid) continue
            val trainRun = RealTrainRun.of(runStops, performance) ?: continue
            val itemKey = "${rawRun.train}#$runIndex"
            val item = Triple(itemKey, trainRun, rawRun.train.takeIf { it.isNotBlank() })
            for (bit in 0 until 7) {
                if ((rawRun.days and (1 shl bit)) != 0) {
                    byBit[bit].add(item)
                }
            }
            // Mirror Sunday (bit 0) onto holiday (bit 7) so holiday days run Sunday service.
            if ((rawRun.days and 1) != 0) {
                byBit[7].add(item)
            }
        }
        if (byBit.all { it.isEmpty() }) return null
        val schedule = RealTrainTraffic.Schedule.Week(byBit.map { RealTrainTraffic.Runs.keyedNamed(it) })
        val colorInt = RealRailwayColours.of(siteSystem, stopKey)?.rgb ?: DEFAULT_COLOR_INT
        val rgb = RGB.fromInt(colorInt)
        val opLine = OperationLine(
            id = lineId,
            name = lineId,
            stations = opStations,
            isLoop = runs.ring,
            shape = shapeCoords,
        )
        return RealTrainTraffic.Line(
            system = opsSystem,
            line = opLine,
            color = rgb,
            shape = shape,
            stationKm = stationKm,
            ringKm = ringKm,
            schedule = schedule,
        )
    }
}

/**
 * Runtime state holder coordinating [UnboughtRealTrainsBridge] and
 * [IdleFollowTargetSelector] across 2D (`TrainMap`) and 3D (`FilamentMap3D`).
 *
 * Guarantees:
 * - Zero overhead / zero list allocations when no real-railway traffic is loaded.
 * - Instant acquired-line filtering when [setAcquiredRealLineIds] updates.
 * - Sticky idle follow that switches seamlessly when the tracked real line is
 *   acquired or the tracked train goes offline, and clears when a player train
 *   is followed or no unbought trains remain.
 */
internal class UnboughtRealTrainsRuntime {
    private val lock = ReentrantLock()
    private val idleFollowSelector = IdleFollowTargetSelector()

    private var traffic: RealTrainTraffic? = null
    private var acquiredIds: Set<String> = emptySet()
    private var lastEvaluatedSecond: Long = Long.MIN_VALUE
    private var lastOriginX: Double = Double.NaN
    private var lastOriginY: Double = Double.NaN
    private var dirty: Boolean = false

    private val _markers2D = MutableStateFlow<List<UnboughtTrain2DMarker>>(emptyList())
    val markers2D: StateFlow<List<UnboughtTrain2DMarker>> = _markers2D.asStateFlow()

    private val _consists3D = MutableStateFlow<List<UnboughtTrain3DConsist>>(emptyList())
    val consists3D: StateFlow<List<UnboughtTrain3DConsist>> = _consists3D.asStateFlow()

    private val _idleFollowSelection = MutableStateFlow<IdleFollowSelection?>(null)
    val idleFollowSelection: StateFlow<IdleFollowSelection?> = _idleFollowSelection.asStateFlow()

    private val _idleFollowConsist = MutableStateFlow<UnboughtTrain3DConsist?>(null)
    val idleFollowConsist: StateFlow<UnboughtTrain3DConsist?> = _idleFollowConsist.asStateFlow()

    val hasTraffic: Boolean get() = lock.withLock { traffic != null && traffic?.lines?.isNotEmpty() == true }

    /** Replaces the active map's real-train traffic source (or `null` for blank maps). */
    fun setTraffic(nextTraffic: RealTrainTraffic?) {
        val cleared = lock.withLock {
            traffic = nextTraffic
            dirty = true
            lastEvaluatedSecond = Long.MIN_VALUE
            if (nextTraffic == null || nextTraffic.lines.isEmpty()) {
                idleFollowSelector.reset()
                true
            } else {
                false
            }
        }
        if (cleared) {
            clearPublishedOutputs()
        }
    }

    /** Updates acquired real line IDs, immediately marking the next projection dirty. */
    fun setAcquiredRealLineIds(ids: Set<String>) {
        val expanded = UnboughtRealTrainsBridge.expandAcquiredLineKeys(ids)
        lock.withLock {
            if (expanded != acquiredIds) {
                acquiredIds = expanded
                dirty = true
            }
        }
    }

    /** Resets all ambient trains and idle-follow lock when switching worlds. */
    fun resetForWorldSwap() {
        lock.withLock {
            traffic = null
            acquiredIds = emptySet()
            idleFollowSelector.reset()
            lastEvaluatedSecond = Long.MIN_VALUE
            lastOriginX = Double.NaN
            lastOriginY = Double.NaN
            dirty = false
        }
        clearPublishedOutputs()
    }

    /** Clears sticky idle-follow selection (for example when the player follows their own train). */
    fun clearIdleFollow() {
        lock.withLock { idleFollowSelector.reset() }
        if (_idleFollowSelection.value != null) _idleFollowSelection.value = null
        if (_idleFollowConsist.value != null) _idleFollowConsist.value = null
    }

    /**
     * Evaluates one game tick's 2D markers, 3D consists, and optional idle-follow
     * target. Strict zero-allocation no-op when no traffic source is attached.
     */
    fun step(
        gameSeconds: Long,
        timeOfDaySeconds: Double,
        region: WorldRegionInfo?,
        stations: List<StationPlace>,
        idleFollowEnabled: Boolean,
        focusSceneX: Double = 0.0,
        focusSceneZ: Double = 0.0,
        groundHeightAt: (Float, Float) -> Float = { _, _ -> DEFAULT_GROUND_METRES },
        pace: Double = 1.0,
        maxDrawn: Int = UnboughtRealTrainsBridge.MAX_DRAWN_TRAINS,
    ): UnboughtRealTrainsFrameSnapshot? {
        val currentTraffic: RealTrainTraffic
        val currentAcquired: Set<String>
        val resolvedFrame: MotionWorldFrame
        val origin: Pair<Double, Double>
        val needsProject: Boolean

        val maybeFrame = UnboughtRealTrainsDataLoader.worldFrameOf(region)
        lock.withLock {
            val loaded = traffic
            if (loaded == null || loaded.lines.isEmpty() || maybeFrame == null) {
                if (_markers2D.value.isNotEmpty() || _consists3D.value.isNotEmpty() || _idleFollowSelection.value != null) {
                    idleFollowSelector.reset()
                    clearPublishedOutputs()
                }
                return null
            }
            resolvedFrame = maybeFrame
            origin = UnboughtRealTrainsDataLoader.sceneOriginOf(resolvedFrame, stations)
            needsProject = dirty ||
                gameSeconds != lastEvaluatedSecond ||
                origin.first != lastOriginX ||
                origin.second != lastOriginY
            currentTraffic = loaded
            currentAcquired = acquiredIds
            if (needsProject) {
                lastEvaluatedSecond = gameSeconds
                lastOriginX = origin.first
                lastOriginY = origin.second
                dirty = false
            }
        }

        val consistsNow: List<UnboughtTrain3DConsist>
        val snapshot: UnboughtRealTrainsFrameSnapshot?
        if (needsProject) {
            val gameDay = Math.floorDiv(gameSeconds, SECONDS_PER_DAY)
            val day = RealServiceDay.ofDay(gameDay, isHoliday = false)
            val dayBefore = RealServiceDay.ofDay(gameDay - 1L, isHoliday = false)
            val safeTod = if (timeOfDaySeconds.isFinite()) {
                ((timeOfDaySeconds % 86_400.0) + 86_400.0) % 86_400.0
            } else {
                Math.floorMod(gameSeconds, SECONDS_PER_DAY).toDouble()
            }
            val projected = UnboughtRealTrainsBridge.generateFrameSnapshot(
                traffic = currentTraffic,
                atSecond = safeTod,
                day = day,
                dayBefore = dayBefore,
                frame = resolvedFrame,
                acquiredRealLineIds = currentAcquired,
                originX = origin.first,
                originY = origin.second,
                groundHeightAt = groundHeightAt,
                pace = pace,
                maxDrawn = maxDrawn,
            )
            _markers2D.value = projected.markers2D
            _consists3D.value = projected.consists3D
            consistsNow = projected.consists3D
            snapshot = projected
        } else {
            consistsNow = _consists3D.value
            snapshot = null
        }

        updateIdleFollow(
            enabled = idleFollowEnabled,
            consists = consistsNow,
            focusSceneX = focusSceneX,
            focusSceneZ = focusSceneZ,
            acquiredRealLineIds = currentAcquired,
        )
        return snapshot
    }

    /** Re-runs [IdleFollowTargetSelector] against the latest 3D consists without re-projecting trajectories. */
    fun updateIdleFollow(
        enabled: Boolean,
        consists: List<UnboughtTrain3DConsist> = _consists3D.value,
        focusSceneX: Double = 0.0,
        focusSceneZ: Double = 0.0,
        acquiredRealLineIds: Set<String> = lock.withLock { acquiredIds },
    ): IdleFollowSelection? {
        if (!enabled || consists.isEmpty()) {
            clearIdleFollow()
            return null
        }
        val selection = lock.withLock {
            idleFollowSelector.selectFrom3D(
                consists = consists,
                focusSceneX = focusSceneX,
                focusSceneZ = focusSceneZ,
                acquiredRealLineIds = acquiredRealLineIds,
                excludeInTunnel = true,
            )
        }
        val matchedConsist = selection?.let { picked ->
            consists.firstOrNull { it.trainKey == picked.candidate.trainKey }
        }
        _idleFollowSelection.value = selection
        _idleFollowConsist.value = matchedConsist
        return selection
    }

    private fun clearPublishedOutputs() {
        if (_markers2D.value.isNotEmpty()) _markers2D.value = emptyList()
        if (_consists3D.value.isNotEmpty()) _consists3D.value = emptyList()
        if (_idleFollowSelection.value != null) _idleFollowSelection.value = null
        if (_idleFollowConsist.value != null) _idleFollowConsist.value = null
    }

    private companion object {
        const val SECONDS_PER_DAY = 86_400L
        const val DEFAULT_GROUND_METRES = 6.0f
    }
}

/**
 * Pure-Kotlin 3D draw-budget planner and [DynamicConsistSizing] binder for
 * rendering [UnboughtTrain3DConsist] instances in `FilamentMap3D`.
 */
internal object UnboughtConsist3DPlanner {
    /** Maximum simultaneous ambient unbought 3D consists rendered in one frame. */
    const val MAX_DRAWN_UNBOUGHT_TRAINS: Int = 32

    /** Per-frame Filament car-entity creation cap for ambient consists. */
    const val MAX_NEW_CAR_ENTITIES_PER_FRAME: Int = 32

    /** One selected ambient consist bound to a pooled Filament model kind and clamped 1..16 car count. */
    data class DrawSlot(
        val consistIndex: Int,
        val kind: Int,
        val syntheticTrainId: Long,
        val desiredCars: Int,
    )

    /**
     * Selects up to [maxDrawn] visible, non-tunneled [UnboughtTrain3DConsist]
     * instances within [maxRangeMetres] of `(focusX, focusZ)`, prioritizing
     * [idleFollowTrainKey] first and nearest distance next. Returns [emptyList]
     * with zero allocations when [consists] is empty.
     */
    fun select(
        consists: List<UnboughtTrain3DConsist>,
        idleFollowTrainKey: String?,
        focusX: Float,
        focusZ: Float,
        maxRangeMetres: Float,
        kindAvailable: (Int) -> Boolean,
        maxDrawn: Int = MAX_DRAWN_UNBOUGHT_TRAINS,
    ): List<DrawSlot> {
        if (consists.isEmpty() || maxDrawn <= 0) return emptyList()
        val hasFiniteFocus = focusX.isFinite() && focusZ.isFinite()
        val limitRange = hasFiniteFocus && maxRangeMetres.isFinite() && maxRangeMetres > 0f
        val maxRangeSq = if (limitRange) maxRangeMetres.toDouble() * maxRangeMetres.toDouble() else Double.POSITIVE_INFINITY

        val scored = ArrayList<Pair<Int, Double>>(minOf(consists.size, maxDrawn * 2))
        var pinnedIndex = -1
        for (index in consists.indices) {
            val consist = consists[index]
            if (consist.cars.isEmpty() || consist.isFullyInTunnel) continue
            if (!consist.centerX.isFinite() || !consist.centerZ.isFinite()) continue
            if (idleFollowTrainKey != null && consist.trainKey == idleFollowTrainKey) {
                pinnedIndex = index
                continue
            }
            val distSq = if (hasFiniteFocus) {
                val dx = consist.centerX.toDouble() - focusX.toDouble()
                val dz = consist.centerZ.toDouble() - focusZ.toDouble()
                dx * dx + dz * dz
            } else {
                0.0
            }
            if (limitRange && !(distSq <= maxRangeSq)) continue
            scored.add(index to distSq)
        }
        if (pinnedIndex < 0 && scored.isEmpty()) return emptyList()
        scored.sortWith(compareBy<Pair<Int, Double>> { it.second }.thenBy { consists[it.first].trainKey })

        val out = ArrayList<DrawSlot>(minOf(maxDrawn, scored.size + if (pinnedIndex >= 0) 1 else 0))
        fun append(index: Int) {
            if (out.size >= maxDrawn) return
            val consist = consists[index]
            val kind = resolveKind(consist, kindAvailable) ?: return
            val cars = DynamicConsistSizing.desiredCars(
                posesCount = consist.cars.size,
                frameCars = consist.desiredCarCount.toFloat(),
            )
            out.add(
                DrawSlot(
                    consistIndex = index,
                    kind = kind,
                    syntheticTrainId = syntheticTrainId(consist.trainKey),
                    desiredCars = cars,
                ),
            )
        }
        if (pinnedIndex >= 0) append(pinnedIndex)
        for ((index, _) in scored) {
            if (out.size >= maxDrawn) break
            append(index)
        }
        return out
    }

    /** Resolves a consist's mesh kind: exact worn formation first, then fallback variant, then any available bundled variant. */
    fun resolveKind(consist: UnboughtTrain3DConsist, kindAvailable: (Int) -> Boolean): Int? {
        val worn = WornTrainModels.kindOf(consist.formationKey)
        if (worn != null && kindAvailable(worn)) return worn
        val fallback = consist.fallbackVariant.ordinal
        if (kindAvailable(fallback)) return fallback
        for (variant in TrainModelVariant.entries) {
            if (kindAvailable(variant.ordinal)) return variant.ordinal
        }
        return null
    }

    /** Stable positive synthetic ID for [DynamicConsistPoolCoordinator] affinity matching (distinct from GameCore IDs via high bit). */
    fun syntheticTrainId(trainKey: String): Long {
        var hash = 0x811C_9DC5L
        for (ch in trainKey) {
            hash = (hash xor ch.code.toLong()) * 0x0100_0193L
            hash = hash and 0x7FFF_FFFFL
        }
        return 0x4000_0000_0000_0000L or hash
    }
}
