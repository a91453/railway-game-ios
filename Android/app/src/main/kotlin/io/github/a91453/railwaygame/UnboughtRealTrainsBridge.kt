package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import io.github.a91453.railwaygame.Map3DFollowEngine.RealTrainID
import io.github.a91453.railwaygame.RealTrainMotionEngine.Coordinate
import io.github.a91453.railwaygame.RealTrainMotionEngine.RGB
import io.github.a91453.railwaygame.RealTrainMotionEngine.RailwayOperations
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealServiceDay
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealTrainClock
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealTrainRun
import io.github.a91453.railwaygame.RealTrainMotionEngine.RealTrainTraffic
import io.github.a91453.railwaygame.RealTrainMotionEngine.WeekTimetable
import io.github.a91453.railwaygame.RealTrainMotionEngine.WorldFrame
import io.github.a91453.railwaygame.RealTrainMotionEngine.WorldRegion
import kotlin.math.abs

/*
 * Decision 2488 (`[G-03]`): pure-Kotlin runtime bridge connecting Android's
 * existing [RealTrainMotionEngine] and [Map3DRealTrainsEngine] engines with
 * [DynamicConsistSizing], [CarPose3DV1], and [Map3DFollowEngine].
 *
 * Responsibilities:
 * 1. Deterministic acquired-line deduplication (including Alishan zigzag
 *    expansion via [RealForestRailwayEngine.realLines] and bidirectional
 *    site-system <-> operations-system alias normalization such as
 *    `thsr_sched:THSR` <-> `thsr:THSR`, `mrt:*` <-> `trtc:*`), so bought real
 *    lines immediately hand over to player trains with zero double rendering.
 * 2. Unified 2D map-marker and 3D Filament consist frame projection with
 *    strict finite-coordinate / zero-length-polyline guards, Y-south / Z-south
 *    right-handed coordinate fidelity, and Filament-native car transforms
 *    (`+X` forward, `+Y` up, `+Z` right — matching `AndroidScene3DPack.swift`
 *    and [writeCarPoseTransform] rather than iOS Metal's `+Y` left / `+Z` up).
 * 3. Sticky [IdleFollowTargetSelector] matching iOS idle-follow UX: holds the
 *    currently followed unbought real train until it goes offline or its route
 *    is acquired, then smoothly switches to the nearest active unbought train
 *    with deterministic lexicographical tie-breaking (or safely `null` when
 *    none remain).
 *
 * Pure Kotlin (zero `android.*` / `androidx.*` imports, zero non-null assertions).
 */

/** 2D canvas / MapLibre marker for one unbought ambient real train. */
internal data class UnboughtTrain2DMarker(
    /** Stable key `"$system|$lineId|$placeKey"` (matches [RealTrainMotionEngine.RealTrainDot.id]). */
    val trainKey: String,
    /** Structured identifier compatible with [Map3DFollowEngine.Subject.RealTrain]. */
    val realTrainId: RealTrainID,
    /** Canonical line key `"$system:$lineId"`. */
    val lineKey: String,
    val system: String,
    val lineId: String,
    val lineName: String,
    val color: RGB,
    /** Packed 24-bit `0xRRGGBB` colour. */
    val colorRgb: Int,
    /** World coordinate east (`+X`, 64 units/m). */
    val worldX: Double,
    /** World coordinate south (`+Y`, 64 units/m). */
    val worldY: Double,
    /** WGS-84 latitude in degrees. */
    val latitude: Double,
    /** WGS-84 longitude in degrees. */
    val longitude: Double,
    /** Unit heading vector east component (`+X`). */
    val headingX: Double,
    /** Unit heading vector south component (`+Y`). */
    val headingY: Double,
    /** Radians in `(-π, π]`: `0` east, `+π/2` south, `±π` west, `-π/2` north. */
    val yawRadians: Double,
    /** Compass bearing in `[0.0, 360.0)` degrees clockwise from north (matches `GameCoreC/WorldFrame`). */
    val bearingDegrees: Double,
    /** Whether the train is currently stopped / dwelling at a station. */
    val isDwelling: Boolean,
) {
    fun toIdleFollowCandidate(): IdleFollowCandidate = IdleFollowCandidate(
        trainKey = trainKey,
        realTrainId = realTrainId,
        lineKey = lineKey,
        x = worldX,
        y = worldY,
        isDwelling = isDwelling,
        isInTunnel = false,
    )
}

/**
 * Filament-native 3D pose for one car in an unbought ambient real train.
 *
 * Right-handed scene coordinates in metres: `+X` east, `+Y` up, `+Z` south.
 * [filamentMatrix] is a column-major 4×4 transform matching [writeCarPoseTransform]
 * and `AndroidScene3DPack.swift` (`+X` forward, `+Y` up, `+Z` right, `det = +1`).
 */
internal data class UnboughtTrain3DCarPose(
    val carIndex: Int,
    val totalCars: Int,
    val role: WornTrainModels.Car,
    val carRole: CarRole,
    val frontX: Float,
    val frontY: Float,
    val frontZ: Float,
    val backX: Float,
    val backY: Float,
    val backZ: Float,
    val centerX: Float,
    val centerY: Float,
    val centerZ: Float,
    val lengthMetres: Float,
    /** `atan2(frontZ - backZ, frontX - backX)` in radians (`0` east, `+π/2` south). */
    val yawRadians: Float,
    /** Grade angle in radians, positive climbing toward front. */
    val pitchRadians: Float,
    /** True when the model is rotated 180° about its own up axis (rear cab without own tail). */
    val isFlipped: Boolean,
    /** Tunnel immersion blend in `[0f, 1f]` (`0` open air, `1` deep in tunnel). */
    val tunnelImmersion: Float,
    val tunnelVisibility: TunnelVisibility,
    /** Column-major 4×4 Filament transform matrix (length 16, strictly finite, `det ≈ +1`). */
    val filamentMatrix: FloatArray,
) {
    /** Converts this car pose into a [CarPose3DV1] directly consumable by `FilamentMap3D`. */
    fun toCarPose3DV1(
        syntheticTrainId: Int,
        modelClass: Int = CarPose3DV1.PROXY_MODEL_CLASS,
        isProxyModel: Boolean = false,
    ): CarPose3DV1 {
        val flags = (if (isFlipped) CarPose3DV1.FLAG_MODEL_FLIPPED else 0) or
            (if (isProxyModel) CarPose3DV1.FLAG_PROXY_MODEL else 0)
        return CarPose3DV1(
            trainId = syntheticTrainId,
            carIndex = carIndex,
            carRoleRaw = carRole.rawValue,
            tunnelVisibilityRaw = tunnelVisibility.rawValue,
            modelClass = modelClass,
            flags = flags,
            frontX = frontX,
            frontY = frontY,
            frontZ = frontZ,
            backX = backX,
            backY = backY,
            backZ = backZ,
        )
    }

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is UnboughtTrain3DCarPose) return false
        return carIndex == other.carIndex &&
            totalCars == other.totalCars &&
            role == other.role &&
            carRole == other.carRole &&
            frontX == other.frontX &&
            frontY == other.frontY &&
            frontZ == other.frontZ &&
            backX == other.backX &&
            backY == other.backY &&
            backZ == other.backZ &&
            centerX == other.centerX &&
            centerY == other.centerY &&
            centerZ == other.centerZ &&
            lengthMetres == other.lengthMetres &&
            yawRadians == other.yawRadians &&
            pitchRadians == other.pitchRadians &&
            isFlipped == other.isFlipped &&
            tunnelImmersion == other.tunnelImmersion &&
            tunnelVisibility == other.tunnelVisibility &&
            filamentMatrix.contentEquals(other.filamentMatrix)
    }

    override fun hashCode(): Int {
        var result = carIndex
        result = 31 * result + totalCars
        result = 31 * result + role.hashCode()
        result = 31 * result + carRole.hashCode()
        result = 31 * result + frontX.hashCode()
        result = 31 * result + frontY.hashCode()
        result = 31 * result + frontZ.hashCode()
        result = 31 * result + backX.hashCode()
        result = 31 * result + backY.hashCode()
        result = 31 * result + backZ.hashCode()
        result = 31 * result + centerX.hashCode()
        result = 31 * result + centerY.hashCode()
        result = 31 * result + centerZ.hashCode()
        result = 31 * result + lengthMetres.hashCode()
        result = 31 * result + yawRadians.hashCode()
        result = 31 * result + pitchRadians.hashCode()
        result = 31 * result + isFlipped.hashCode()
        result = 31 * result + tunnelImmersion.hashCode()
        result = 31 * result + tunnelVisibility.hashCode()
        result = 31 * result + filamentMatrix.contentHashCode()
        return result
    }
}

/** 3D Filament-ready consist snapshot for one unbought ambient real train (1–16 cars). */
internal data class UnboughtTrain3DConsist(
    val trainKey: String,
    val realTrainId: RealTrainID,
    val lineKey: String,
    val system: String,
    val lineId: String,
    val lineName: String,
    /** Formation / worn train-set key from [Map3DRealTrainsEngine.formation]. */
    val formationKey: String,
    /** Fallback bundled Android model variant when the regional worn mesh is absent. */
    val fallbackVariant: TrainModelVariant,
    /** Target consist car count clamped through [DynamicConsistSizing.desiredCars] to `1..16`. */
    val desiredCarCount: Int,
    val color: RGB,
    val colorRgb: Int,
    val stripeColorAbgr: UInt,
    val headX: Float,
    val headY: Float,
    val headZ: Float,
    val centerX: Float,
    val centerY: Float,
    val centerZ: Float,
    val forwardX: Float,
    val forwardY: Float,
    val forwardZ: Float,
    /** Radians (`atan2(forwardZ, forwardX)`): `0` east, `+π/2` south. */
    val yawRadians: Float,
    /** Compass bearing in `[0.0, 360.0)` degrees clockwise from north. */
    val bearingDegrees: Double,
    val totalLengthMetres: Float,
    val speedMps: Float,
    val isDwelling: Boolean,
    /** Decision 2463: locomotive pushes from the rear (Alishan Forest Railway). */
    val isPushed: Boolean,
    /** Placed visible cars in travel order from leading car (`1..16` entries). */
    val cars: List<UnboughtTrain3DCarPose>,
) {
    /** True when every placed car in this consist is fully concealed inside a tunnel. */
    val isFullyInTunnel: Boolean
        get() = cars.isNotEmpty() && cars.all { it.tunnelVisibility == TunnelVisibility.HIDDEN }

    fun toIdleFollowCandidate(): IdleFollowCandidate = IdleFollowCandidate(
        trainKey = trainKey,
        realTrainId = realTrainId,
        lineKey = lineKey,
        x = centerX.toDouble(),
        y = centerZ.toDouble(),
        isDwelling = isDwelling,
        isInTunnel = isFullyInTunnel,
    )

    /**
     * Converts this consist to [Map3DFollowEngine.Pose] (mirrors iOS
     * `Map3DRealTrains.pose(of:...)` in `AmbientRealTrains.swift`) so the 3D
     * follow camera can track it directly.
     */
    fun toFollowPose(): Map3DFollowEngine.Pose? {
        val lead = cars.firstOrNull() ?: return null
        val forward = Point(forwardX, 0f, forwardZ).normalized ?: return null
        val nose = Point(lead.frontX, lead.frontY, lead.frontZ)
        val rail = Point(lead.centerX, lead.centerY, lead.centerZ)
        val middle = Point(centerX, centerY, centerZ)
        val curvature = if (cars.size >= 2) {
            val second = cars[1]
            val leadHoriz = Point(lead.frontX - lead.backX, 0f, lead.frontZ - lead.backZ)
            val secondHoriz = Point(second.frontX - second.backX, 0f, second.frontZ - second.backZ)
            val span = (leadHoriz.length + secondHoriz.length) * 0.5f
            val secondForward = secondHoriz.normalized
            if (span > 1f && secondForward != null) {
                val turn = Map3DFollowEngine.Camera.turnFromNorth(
                    Map3DFollowEngine.heading(forward) - Map3DFollowEngine.heading(secondForward),
                )
                val value = turn / span
                if (value.isFinite()) value else null
            } else {
                null
            }
        } else {
            null
        }
        val poseCars = cars.map { car ->
            Map3DFollowEngine.Pose.Car(
                front = Point(car.frontX, car.frontY, car.frontZ),
                back = Point(car.backX, car.backY, car.backZ),
                ground = null,
                inTunnel = car.tunnelVisibility == TunnelVisibility.HIDDEN,
            )
        }
        return Map3DFollowEngine.Pose(
            forward = forward,
            nose = nose,
            rail = rail,
            middle = middle,
            length = totalLengthMetres,
            ground = null,
            inTunnel = lead.tunnelVisibility == TunnelVisibility.HIDDEN,
            speed = speedMps,
            curvature = curvature,
            cars = poseCars,
        )
    }
}

/** Unified per-frame output containing both 2D markers and 3D Filament consists. */
internal data class UnboughtRealTrainsFrameSnapshot(
    val secondOfDay: Double,
    val suppressedLineKeys: Set<String>,
    val markers2D: List<UnboughtTrain2DMarker>,
    val consists3D: List<UnboughtTrain3DConsist>,
    val activeLineCount: Int,
)

/** Minimal candidate record consumed by [IdleFollowTargetSelector]. */
internal data class IdleFollowCandidate(
    val trainKey: String,
    val realTrainId: RealTrainID,
    val lineKey: String,
    val x: Double,
    val y: Double,
    val isDwelling: Boolean = false,
    val isInTunnel: Boolean = false,
)

/** Why [IdleFollowTargetSelector] returned a given target on this tick. */
internal enum class IdleFollowSelectionReason {
    /** No target was previously locked; selected the nearest unbought real train. */
    INITIAL_PICK,

    /** Kept locking the currently tracked train smoothly without jumping. */
    KEPT_CURRENT,

    /** Previous train's line was acquired by the player; switched to the nearest remaining unbought train. */
    SWITCHED_TARGET_ACQUIRED,

    /** Previous train went offline / left bounds; switched to the nearest remaining unbought train. */
    SWITCHED_TARGET_OFFLINE,
}

/** Result of one [IdleFollowTargetSelector.select] evaluation. */
internal data class IdleFollowSelection(
    val candidate: IdleFollowCandidate,
    val reason: IdleFollowSelectionReason,
    val distanceToFocus: Double,
)

/**
 * Sticky idle-follow selector for unbought ambient real trains (decision 2488).
 *
 * Keeps locking the current real train across frames so the camera never jumps
 * erratically as other trains pass closer to the focus point. As soon as the
 * locked train goes offline or its real line is acquired by the player, it
 * switches immediately to the active unbought real train closest to
 * `(focusX, focusY)`, breaking exact distance ties deterministically by
 * lexicographical `trainKey` order. Returns `null` safely when no eligible
 * unbought real train exists.
 */
internal class IdleFollowTargetSelector {
    var currentTargetKey: String? = null
        private set

    var currentLineKey: String? = null
        private set

    fun lockTarget(trainKey: String, lineKey: String) {
        if (trainKey.isBlank()) {
            reset()
            return
        }
        currentTargetKey = trainKey
        currentLineKey = lineKey
    }

    fun reset() {
        currentTargetKey = null
        currentLineKey = null
    }

    fun select(
        candidates: List<IdleFollowCandidate>,
        focusX: Double,
        focusY: Double,
        acquiredRealLineIds: Set<String> = emptySet(),
        quietLineIds: Set<String> = emptySet(),
        quadPreviewLineIds: Set<String> = emptySet(),
        excludeInTunnel: Boolean = false,
    ): IdleFollowSelection? {
        val suppressed = UnboughtRealTrainsBridge.expandAcquiredLineKeys(
            acquiredRealLineIds = acquiredRealLineIds,
            quietLineIds = quietLineIds,
            quadPreviewLineIds = quadPreviewLineIds,
        )
        val eligible = ArrayList<IdleFollowCandidate>(candidates.size)
        for (candidate in candidates) {
            if (candidate.trainKey.isBlank()) continue
            if (!candidate.x.isFinite() || !candidate.y.isFinite()) continue
            if (excludeInTunnel && candidate.isInTunnel) continue
            if (UnboughtRealTrainsBridge.isLineKeySuppressed(candidate.lineKey, suppressed)) continue
            if (UnboughtRealTrainsBridge.isLineSuppressed(candidate.realTrainId.system, candidate.realTrainId.line, suppressed)) {
                continue
            }
            eligible.add(candidate)
        }
        if (eligible.isEmpty()) {
            reset()
            return null
        }

        val hasFiniteFocus = focusX.isFinite() && focusY.isFinite()
        fun distanceOf(candidate: IdleFollowCandidate): Double =
            if (hasFiniteFocus) StrictMath.hypot(candidate.x - focusX, candidate.y - focusY) else 0.0

        val lockedKey = currentTargetKey
        if (lockedKey != null) {
            val stillRunning = eligible.firstOrNull { it.trainKey == lockedKey }
            if (stillRunning != null) {
                currentLineKey = stillRunning.lineKey
                return IdleFollowSelection(
                    candidate = stillRunning,
                    reason = IdleFollowSelectionReason.KEPT_CURRENT,
                    distanceToFocus = distanceOf(stillRunning),
                )
            }
        }

        val reason = when {
            lockedKey == null -> IdleFollowSelectionReason.INITIAL_PICK
            currentLineKey?.let { UnboughtRealTrainsBridge.isLineKeySuppressed(it, suppressed) } == true ->
                IdleFollowSelectionReason.SWITCHED_TARGET_ACQUIRED
            else -> IdleFollowSelectionReason.SWITCHED_TARGET_OFFLINE
        }

        var best = eligible[0]
        var bestDist = distanceOf(best)
        for (index in 1 until eligible.size) {
            val candidate = eligible[index]
            val dist = distanceOf(candidate)
            if (dist < bestDist || (dist == bestDist && candidate.trainKey < best.trainKey)) {
                best = candidate
                bestDist = dist
            }
        }
        currentTargetKey = best.trainKey
        currentLineKey = best.lineKey
        return IdleFollowSelection(
            candidate = best,
            reason = reason,
            distanceToFocus = bestDist,
        )
    }

    fun selectFrom2D(
        markers: List<UnboughtTrain2DMarker>,
        focusWorldX: Double,
        focusWorldY: Double,
        acquiredRealLineIds: Set<String> = emptySet(),
        quietLineIds: Set<String> = emptySet(),
        quadPreviewLineIds: Set<String> = emptySet(),
    ): IdleFollowSelection? = select(
        candidates = markers.map { it.toIdleFollowCandidate() },
        focusX = focusWorldX,
        focusY = focusWorldY,
        acquiredRealLineIds = acquiredRealLineIds,
        quietLineIds = quietLineIds,
        quadPreviewLineIds = quadPreviewLineIds,
        excludeInTunnel = false,
    )

    fun selectFrom3D(
        consists: List<UnboughtTrain3DConsist>,
        focusSceneX: Double,
        focusSceneZ: Double,
        acquiredRealLineIds: Set<String> = emptySet(),
        quietLineIds: Set<String> = emptySet(),
        quadPreviewLineIds: Set<String> = emptySet(),
        excludeInTunnel: Boolean = true,
    ): IdleFollowSelection? = select(
        candidates = consists.map { it.toIdleFollowCandidate() },
        focusX = focusSceneX,
        focusY = focusSceneZ,
        acquiredRealLineIds = acquiredRealLineIds,
        quietLineIds = quietLineIds,
        quadPreviewLineIds = quadPreviewLineIds,
        excludeInTunnel = excludeInTunnel,
    )
}

/**
 * Runtime bridge connecting [RealTrainMotionEngine] and [Map3DRealTrainsEngine]
 * for Android's 2D map, 3D Filament renderer, and idle-follow camera (decision 2488).
 */
internal object UnboughtRealTrainsBridge {
    /** Minimum horizontal/3D car span in metres matching iOS `Map3DRealTrains.swift` (`along > 1`). */
    const val MIN_CAR_SPAN_METRES: Float = 1.0f

    /** Maximum ambient real trains projected in one frame (matches [RealTrainMotionEngine.MOST_DRAWN]). */
    const val MAX_DRAWN_TRAINS: Int = RealTrainMotionEngine.MOST_DRAWN

    /** Safe Web Mercator latitude bound preventing `log(0)` singularities near ±90°. */
    const val MAX_MERCATOR_LATITUDE: Double = 85.0

    /** Lookahead along the line shape in km for 2D heading computation (matches [RealTrainMotionEngine]). */
    const val HEADING_LOOKAHEAD_KM: Double = 0.05

    /** Reverse map of [RealTrainMotionEngine.SITE_SYSTEMS] (`siteSystem -> operationsSystem`). */
    private val OPERATIONS_SYSTEM_BY_SITE: Map<String, String> = buildMap {
        for ((opsSystem, siteSystem) in RealTrainMotionEngine.SITE_SYSTEMS) {
            put(siteSystem, opsSystem)
        }
    }

    private val HIGH_SPEED_SYSTEMS: Set<String> = setOf(
        "thsr",
        "thsr_sched",
        "kyushushinkansen",
        "sanyoshinkansen",
        "tokaidoshinkansen",
        "hokurikushinkansen",
    )

    private val INTERCITY_FORMATION_KEYS: Set<String> = setOf(
        "highSpeed",
        "n700s",
        "n700a",
        "n700st",
        "n700sKamome",
        "kyushuN700",
        "kyushu800",
        "shinkansen500",
        "emu3000",
        "taroko",
        "puyuma",
        "pushPull",
        "pushPullE1000",
        "dieselExpress",
        "E200CK",
        "BLUE",
        "kyushu885",
        "kyushu883",
        "kyushu787",
        "kyushu783",
        "jrWest281",
        "jrWest271",
        "nankai50000",
        "finlandIntercity",
        "finlandIntercitySr3",
        "finlandNight",
        "finlandNightSr3",
        "ALISHAN",
        "alishanEvi",
    )

    private val EXPRESS_FORMATION_KEYS: Set<String> = setOf(
        Map3DRealTrainsEngine.TAOYUAN_AIRPORT_2000_KEY,
        "mtrAirportExpress",
        "keihan8000",
        "keihan3000",
        "hankyu2300",
        "nankai12000",
        "kyushuAsoboy",
        "kyushuKawasemiYamasemi",
    )

    // region Keys & acquired-line deduplication

    fun canonicalLineKey(system: String, lineId: String): String = "$system:$lineId"

    fun canonicalTrainKey(system: String, lineId: String, placeKey: String): String = "$system|$lineId|$placeKey"

    fun parseTrainKey(trainKey: String): RealTrainID? {
        val first = trainKey.indexOf('|')
        if (first <= 0) return null
        val second = trainKey.indexOf('|', startIndex = first + 1)
        if (second <= first + 1 || second >= trainKey.length - 1) return null
        return RealTrainID(
            system = trainKey.substring(0, first),
            line = trainKey.substring(first + 1, second),
            place = trainKey.substring(second + 1),
        )
    }

    /**
     * Expands player-acquired, quiet-yielded, and quad-preview real line IDs into
     * a deterministic canonical suppression set.
     *
     * Handles:
     * - Trimming / blank filtering;
     * - Bidirectional operations-system <-> site-system alias normalization
     *   (e.g. `thsr_sched:THSR` <-> `thsr:THSR`, `mrt:BL` <-> `trtc:BL`,
     *   `tra_sched:PINGXI` <-> `tra:PINGXI`, `afr_sched:AFR_ALISHAN` <-> `afr:AFR_ALISHAN`);
     * - Alishan Forest Railway compound line expansion (`afr:AFR_ALISHAN` ->
     *   `afr:AFR_MAIN`, `afr:AFR_SHENMU` and their site-system aliases).
     */
    fun expandAcquiredLineKeys(
        acquiredRealLineIds: Set<String>,
        quietLineIds: Set<String> = emptySet(),
        quadPreviewLineIds: Set<String> = emptySet(),
    ): Set<String> {
        if (acquiredRealLineIds.isEmpty() && quietLineIds.isEmpty() && quadPreviewLineIds.isEmpty()) {
            return emptySet()
        }
        val normalized = LinkedHashSet<String>()
        fun addWithAliases(raw: String) {
            val trimmed = raw.trim()
            if (trimmed.isEmpty()) return
            normalized.add(trimmed)
            val colon = trimmed.indexOf(':')
            if (colon <= 0 || colon >= trimmed.length - 1) return
            val sys = trimmed.substring(0, colon)
            val line = trimmed.substring(colon + 1)
            RealTrainMotionEngine.SITE_SYSTEMS[sys]?.let { siteSys ->
                normalized.add("$siteSys:$line")
            }
            OPERATIONS_SYSTEM_BY_SITE[sys]?.let { opsSys ->
                normalized.add("$opsSys:$line")
            }
        }
        for (id in acquiredRealLineIds) addWithAliases(id)
        for (id in quietLineIds) addWithAliases(id)
        for (id in quadPreviewLineIds) addWithAliases(id)

        val expandedForest = RealForestRailwayEngine.realLines(normalized)
        val result = LinkedHashSet<String>(expandedForest.size * 2)
        for (id in expandedForest) {
            result.add(id)
            val colon = id.indexOf(':')
            if (colon > 0 && colon < id.length - 1) {
                val sys = id.substring(0, colon)
                val line = id.substring(colon + 1)
                RealTrainMotionEngine.SITE_SYSTEMS[sys]?.let { siteSys ->
                    result.add("$siteSys:$line")
                }
                OPERATIONS_SYSTEM_BY_SITE[sys]?.let { opsSys ->
                    result.add("$opsSys:$line")
                }
            }
        }
        return result
    }

    /**
     * Checks whether `(system, lineId)` is suppressed by [suppressedKeys]
     * (either directly or via [QuadVehiclePoseEngine.activeSource] semantics).
     */
    fun isLineSuppressed(system: String, lineId: String, suppressedKeys: Set<String>): Boolean {
        if (suppressedKeys.isEmpty()) return false
        val opsKey = canonicalLineKey(system, lineId)
        if (QuadVehiclePoseEngine.activeSource(opsKey, suppressedKeys) != QuadVehiclePoseEngine.VehicleSource.BACKGROUND_REAL) {
            return true
        }
        val siteSys = RealTrainMotionEngine.SITE_SYSTEMS[system]
        if (siteSys != null && canonicalLineKey(siteSys, lineId) in suppressedKeys) return true
        val mappedOps = OPERATIONS_SYSTEM_BY_SITE[system]
        if (mappedOps != null && canonicalLineKey(mappedOps, lineId) in suppressedKeys) return true
        return false
    }

    /** Checks whether a `"system:lineId"` key is suppressed by [suppressedKeys]. */
    fun isLineKeySuppressed(lineKey: String, suppressedKeys: Set<String>): Boolean {
        if (suppressedKeys.isEmpty() || lineKey.isBlank()) return false
        val trimmed = lineKey.trim()
        if (trimmed in suppressedKeys) return true
        val colon = trimmed.indexOf(':')
        if (colon <= 0 || colon >= trimmed.length - 1) return false
        return isLineSuppressed(trimmed.substring(0, colon), trimmed.substring(colon + 1), suppressedKeys)
    }

    /**
     * Instantly filters an existing [RealTrainTraffic] instance to drop any line
     * owned by the player (or suppressed by quiet/quad rules), without reparsing
     * timetables.
     */
    fun filterUnboughtTraffic(
        traffic: RealTrainTraffic,
        acquiredRealLineIds: Set<String>,
        quietLineIds: Set<String> = emptySet(),
        quadPreviewLineIds: Set<String> = emptySet(),
    ): RealTrainTraffic {
        val suppressed = expandAcquiredLineKeys(acquiredRealLineIds, quietLineIds, quadPreviewLineIds)
        if (suppressed.isEmpty()) return traffic
        val kept = traffic.lines.filter { line -> !isLineSuppressed(line.system, line.line.id, suppressed) }
        return if (kept.size == traffic.lines.size) traffic else RealTrainTraffic(kept)
    }

    /**
     * Builds a map-wide [RealTrainTraffic] via [RealTrainMotionEngine] after
     * expanding [acquiredRealLineIds] with site/operations aliases and Alishan
     * zigzag coverage.
     */
    fun buildUnboughtTraffic(
        operations: RailwayOperations,
        frame: WorldFrame,
        bounds: CatalogWorldBounds,
        acquiredRealLineIds: Set<String> = emptySet(),
        quietLineIds: Set<String> = emptySet(),
        quadPreviewLineIds: Set<String> = emptySet(),
        marginMetres: Double = 2_000.0,
    ): RealTrainTraffic {
        val safeMargin = if (marginMetres.isFinite() && marginMetres >= 0.0) marginMetres else 2_000.0
        val suppressed = expandAcquiredLineKeys(acquiredRealLineIds, quietLineIds, quadPreviewLineIds)
        return RealTrainTraffic.create(
            operations = operations,
            frame = frame,
            bounds = bounds,
            bought = suppressed,
            marginMetres = safeMargin,
        )
    }

    /** Zoom visibility gate mirroring [RealTrainTraffic.isShown], safe against `NaN`. */
    fun isShownAtReferenceSize(referenceSize: Double): Boolean =
        referenceSize.isFinite() && RealTrainTraffic.isShown(referenceSize)

    // endregion

    // region Coordinate, angle, matrix & formation math

    /**
     * Yaw in radians from a world/scene horizontal heading `(headingX, headingY)`
     * (`+X` east, `+Y`/`+Z` south): `0` east, `+π/2` south, `±π` west, `-π/2` north.
     */
    fun yawRadiansFromHeading(headingX: Double, headingY: Double): Double {
        if (!headingX.isFinite() || !headingY.isFinite()) return 0.0
        if (headingX == 0.0 && headingY == 0.0) return 0.0
        return StrictMath.atan2(headingY, headingX)
    }

    /**
     * Compass bearing in `[0.0, 360.0)` degrees clockwise from north for a heading
     * in Y-south world space (`+X` east, `+Y` south). Exact match to
     * `Sources/GameCoreC/WorldFrame.swift` (`atan2(dx, -dy)`):
     * north `(0, -1)` -> `0°`, east `(1, 0)` -> `90°`, south `(0, 1)` -> `180°`,
     * west `(-1, 0)` -> `270°`.
     */
    fun bearingDegreesFromHeading(headingX: Double, headingY: Double): Double {
        if (!headingX.isFinite() || !headingY.isFinite()) return 0.0
        if (headingX == 0.0 && headingY == 0.0) return 0.0
        val deg = StrictMath.atan2(headingX, -headingY) * 180.0 / Math.PI
        return normalizeBearingDegrees(deg)
    }

    /** Converts Filament / 2D-canvas `yawRadians` (`0` east, `+π/2` south) to compass bearing `[0, 360)`. */
    fun bearingDegreesFromYaw(yawRadians: Double): Double {
        if (!yawRadians.isFinite()) return 0.0
        return normalizeBearingDegrees(yawRadians * 180.0 / Math.PI + 90.0)
    }

    private fun normalizeBearingDegrees(degrees: Double): Double {
        if (!degrees.isFinite()) return 0.0
        val mod = ((degrees % 360.0) + 360.0) % 360.0
        return if (mod == 360.0 || mod == -0.0) 0.0 else mod
    }

    /**
     * Builds a right-handed column-major 4×4 Filament car transform matrix from
     * scene-metre endpoints `(back -> front)` (`+X` east, `+Y` up, `+Z` south).
     *
     * Matches [writeCarPoseTransform] (`CarPose3DPlacement.kt`) and
     * `AndroidScene3DPack.swift` (`+X` forward, `+Y` up, `+Z` right, `det = +1`):
     * - col 0 = `s * (cosP*cosY, sinP, cosP*sinY, 0)`
     * - col 1 = `(-sinP*cosY, cosP, -sinP*sinY, 0)`
     * - col 2 = `s * (-sinY, 0, cosY, 0)`
     * - col 3 = `(centerX, centerY, centerZ, 1)`
     *
     * Returns `null` if any coordinate is non-finite or the horizontal/3D span
     * is degenerate (`<= MIN_CAR_SPAN_METRES` or near-vertical with zero heading).
     */
    fun buildFilamentCarMatrix(
        frontX: Float,
        frontY: Float,
        frontZ: Float,
        backX: Float,
        backY: Float,
        backZ: Float,
        flipped: Boolean,
    ): FloatArray? {
        if (!frontX.isFinite() || !frontY.isFinite() || !frontZ.isFinite() ||
            !backX.isFinite() || !backY.isFinite() || !backZ.isFinite()
        ) {
            return null
        }
        val dx = frontX.toDouble() - backX.toDouble()
        val dy = frontY.toDouble() - backY.toDouble()
        val dz = frontZ.toDouble() - backZ.toDouble()
        val horiz = StrictMath.hypot(dx, dz)
        val total = StrictMath.hypot(horiz, dy)
        if (!total.isFinite() || total <= MIN_CAR_SPAN_METRES.toDouble() || horiz <= 1e-4) {
            return null
        }
        val yaw = StrictMath.atan2(dz, dx)
        val pitch = StrictMath.atan2(dy, horiz)
        val cy = StrictMath.cos(yaw).toFloat()
        val sy = StrictMath.sin(yaw).toFloat()
        val cp = StrictMath.cos(pitch).toFloat()
        val sp = StrictMath.sin(pitch).toFloat()
        val s = if (flipped) -1f else 1f
        val cx = (frontX + backX) * 0.5f
        val cyPos = (frontY + backY) * 0.5f
        val cz = (frontZ + backZ) * 0.5f
        val matrix = floatArrayOf(
            s * cp * cy, s * sp, s * cp * sy, 0f,
            -sp * cy, cp, -sp * sy, 0f,
            -s * sy, 0f, s * cy, 0f,
            cx, cyPos, cz, 1f,
        )
        return if (isFiniteMatrix(matrix)) matrix else null
    }

    /**
     * Converts an iOS Metal [Map3DRealTrainsEngine.CarInstance.transform]
     * (`+X` forward, `+Y` left, `+Z` up) to an Android Filament `.m3da`
     * transform (`+X` forward, `+Y` up, `+Z` right), matching the vertex
     * swizzle `(x, z, -y)` performed by `AndroidScene3DPack.swift`.
     *
     * Preserves right-handedness (`det > 0`) and rejects non-finite or
     * degenerate zero-column matrices.
     */
    fun convertMetalInstanceMatrixToFilament(metalMatrix: FloatArray): FloatArray? {
        if (metalMatrix.size < 16 || !isFiniteMatrix(metalMatrix)) return null
        val c0Len = StrictMath.hypot(
            StrictMath.hypot(metalMatrix[0].toDouble(), metalMatrix[1].toDouble()),
            metalMatrix[2].toDouble(),
        )
        val c1Len = StrictMath.hypot(
            StrictMath.hypot(metalMatrix[4].toDouble(), metalMatrix[5].toDouble()),
            metalMatrix[6].toDouble(),
        )
        val c2Len = StrictMath.hypot(
            StrictMath.hypot(metalMatrix[8].toDouble(), metalMatrix[9].toDouble()),
            metalMatrix[10].toDouble(),
        )
        if (!(c0Len > 1e-4 && c1Len > 1e-4 && c2Len > 1e-4)) return null
        return floatArrayOf(
            // col0: forward (unchanged)
            metalMatrix[0], metalMatrix[1], metalMatrix[2], 0f,
            // col1: up (was Metal col2)
            metalMatrix[8], metalMatrix[9], metalMatrix[10], 0f,
            // col2: right = -left (was -Metal col1)
            -metalMatrix[4], -metalMatrix[5], -metalMatrix[6], 0f,
            // col3: translation
            metalMatrix[12], metalMatrix[13], metalMatrix[14], 1f,
        )
    }

    /** Resolves an unbought real train's formation and clamps cars to `1..16` via [DynamicConsistSizing]. */
    fun resolveFormation(
        lineFormation: Map3DRealTrainsEngine.Formation,
        system: String,
        placeKey: String,
        trainName: String? = null,
        locked: Set<String> = emptySet(),
    ): Map3DRealTrainsEngine.Formation {
        val raw = Map3DRealTrainsEngine.formation(
            line = lineFormation,
            system = system,
            place = placeKey,
            train = trainName,
            locked = locked,
        )
        val clampedCars = DynamicConsistSizing.desiredCars(posesCount = 0, frameCars = raw.cars.toFloat())
        return if (clampedCars == raw.cars) raw else raw.copy(cars = clampedCars)
    }

    /** Resolves the bundled 3D fallback [TrainModelVariant] when a regional worn mesh is absent. */
    fun fallbackVariantFor(
        system: String,
        formationKey: String,
        lineName: String,
        cars: Int,
    ): TrainModelVariant {
        if (system in HIGH_SPEED_SYSTEMS || formationKey in INTERCITY_FORMATION_KEYS) {
            return TrainModelVariant.INTERCITY
        }
        if (formationKey in EXPRESS_FORMATION_KEYS) {
            return TrainModelVariant.EXPRESS
        }
        return TrainVariantResolver.fromLine(name = lineName, code = system, isHighSpeed = false, isFreight = false)
            ?: TrainVariantResolver.fromCars(cars)
    }

    // endregion

    // region Timetable dwell & speed inspection

    /**
     * Returns whether the train identified by `(line, placeKey)` is dwelling at a
     * station at [atSecond], using the same stop binary search as
     * [RealTrainRun.place]. Safe against non-finite time and missing runs.
     */
    fun isTrainDwelling(
        line: RealTrainTraffic.Line,
        placeKey: String,
        atSecond: Double,
        day: RealServiceDay,
        dayBefore: RealServiceDay,
    ): Boolean {
        if (!atSecond.isFinite()) return true
        val earlier = placeKey.startsWith("-")
        val stripped = if (earlier) placeKey.substring(1) else placeKey
        val evalTime = if (earlier) atSecond + 86_400.0 else atSecond
        return when (val schedule = line.schedule) {
            is RealTrainTraffic.Schedule.Sets -> {
                val hash = stripped.indexOf('#')
                if (hash <= 0 || hash >= stripped.length - 1) return false
                val setName = stripped.substring(0, hash)
                val expectedSet = schedule.timetable.setName(if (earlier) dayBefore else day)
                if (expectedSet != setName) return false
                val runs = schedule.sets[setName] ?: return false
                val runKey = stripped.substring(hash + 1)
                isRunDwellingIn(runs, runKey, evalTime)
            }
            is RealTrainTraffic.Schedule.Daily -> isRunDwellingIn(schedule.runs, stripped, evalTime)
            is RealTrainTraffic.Schedule.Week -> {
                val bit = WeekTimetable.bit(if (earlier) dayBefore else day)
                val runs = schedule.days.getOrNull(bit) ?: return false
                isRunDwellingIn(runs, stripped, evalTime)
            }
            is RealTrainTraffic.Schedule.Headway -> {
                if (!stripped.startsWith("h")) return false
                val k = stripped.substring(1).toIntOrNull() ?: return false
                val secInt = atSecond.toInt()
                val headway = if (RealTrainMotionEngine.isPeakSecond(secInt)) {
                    line.line.peakHeadwaySec ?: line.line.offpeakHeadwaySec
                } else {
                    line.line.offpeakHeadwaySec ?: line.line.peakHeadwaySec
                }
                if (secInt !in RealTrainMotionEngine.HEADWAY_HOURS || schedule.period <= 0 || headway == null || headway <= 0) {
                    return false
                }
                val periodDouble = schedule.period.toDouble()
                val count = maxOf(1, swiftRoundToInt(periodDouble / headway.toDouble()))
                if (k !in 0 until count) return false
                val localTime = ((atSecond + k.toDouble() * periodDouble / count.toDouble()) % periodDouble + periodDouble) % periodDouble
                isRunDwellingAt(schedule.round, localTime)
            }
        }
    }

    private fun isRunDwellingIn(runs: RealTrainTraffic.Runs, runKey: String, evalTime: Double): Boolean {
        for (index in runs.running(evalTime)) {
            if (runs.key(index) == runKey) {
                return isRunDwellingAt(runs.runs[index], evalTime)
            }
        }
        return false
    }

    private fun isRunDwellingAt(run: RealTrainRun, atSecond: Double): Boolean {
        val stops = run.stops
        if (stops.size < 2) return true
        if (!(atSecond >= run.start.toDouble()) || !(atSecond <= run.end.toDouble())) return false
        var lo = 0
        var hi = stops.size - 1
        while (lo < hi) {
            val mid = (lo + hi + 1) / 2
            if (stops[mid].arrival.toDouble() <= atSecond) lo = mid else hi = mid - 1
        }
        if (lo + 1 >= stops.size) return true
        val stop = stops[lo]
        val next = stops[lo + 1]
        if (atSecond <= stop.departure.toDouble()) return true
        return stop.km == next.km || next.arrival <= stop.departure
    }

    private fun swiftRoundToInt(value: Double): Int {
        if (!value.isFinite()) return 1
        val size = abs(value)
        val whole = StrictMath.floor(size)
        val rounded = StrictMath.copySign(if (size - whole >= 0.5) whole + 1.0 else whole, value)
        return rounded.toInt()
    }

    // endregion

    // region 2D marker projection

    /**
     * Evaluates unbought real trains into finite, Y-south-accurate 2D map markers.
     *
     * Guards against `NaN`/`±Infinity` coordinates (including the Web Mercator
     * pole singularity and inverted `NaN < min` range slips), degenerate
     * zero-length polylines, and acquired-line overlaps.
     */
    fun project2DMarkers(
        traffic: RealTrainTraffic,
        atSecond: Double,
        day: RealServiceDay,
        dayBefore: RealServiceDay,
        frame: WorldFrame,
        acquiredRealLineIds: Set<String> = emptySet(),
        quietLineIds: Set<String> = emptySet(),
        quadPreviewLineIds: Set<String> = emptySet(),
        visibleRegion: WorldRegion? = null,
        referenceSize: Double? = null,
        maxDrawn: Int = MAX_DRAWN_TRAINS,
    ): List<UnboughtTrain2DMarker> {
        if (!atSecond.isFinite() || maxDrawn <= 0) return emptyList()
        if (referenceSize != null && !isShownAtReferenceSize(referenceSize)) return emptyList()
        if (visibleRegion != null && !isValidRegion(visibleRegion)) return emptyList()

        val suppressed = expandAcquiredLineKeys(acquiredRealLineIds, quietLineIds, quadPreviewLineIds)
        val out = ArrayList<UnboughtTrain2DMarker>()
        for (line in traffic.lines) {
            if (out.size >= maxDrawn) break
            if (isLineSuppressed(line.system, line.line.id, suppressed)) continue
            if (!(line.shape.lengthKm > 0.0) || !line.shape.lengthKm.isFinite()) continue
            val shortName = RealTrainMotionEngine.shortName(line.line.name)
            val lineKey = canonicalLineKey(line.system, line.line.id)
            val colorRgb = packRgb24(line.color)

            for (place in traffic.places(line, atSecond, day, dayBefore)) {
                if (out.size >= maxDrawn) break
                if (!place.km.isFinite() || !place.towardKm.isFinite()) continue
                val here = line.shape.coordinate(place.km)
                if (!isValidGeoCoordinate(here)) continue
                val point = frame.worldPosition(here.latitude, here.longitude)
                if (!point.x.isFinite() || !point.y.isFinite()) continue
                if (visibleRegion != null && !containsPoint(visibleRegion, point.x, point.y)) continue

                val (ux, uy) = compute2DHeading(line, place.km, place.towardKm, point, frame)
                val yaw = yawRadiansFromHeading(ux, uy)
                val bearing = bearingDegreesFromHeading(ux, uy)
                val dwelling = isTrainDwelling(line, place.key, atSecond, day, dayBefore)
                out.add(
                    UnboughtTrain2DMarker(
                        trainKey = canonicalTrainKey(line.system, line.line.id, place.key),
                        realTrainId = RealTrainID(line.system, line.line.id, place.key),
                        lineKey = lineKey,
                        system = line.system,
                        lineId = line.line.id,
                        lineName = shortName,
                        color = line.color,
                        colorRgb = colorRgb,
                        worldX = point.x,
                        worldY = point.y,
                        latitude = here.latitude,
                        longitude = here.longitude,
                        headingX = ux,
                        headingY = uy,
                        yawRadians = yaw,
                        bearingDegrees = bearing,
                        isDwelling = dwelling,
                    ),
                )
            }
        }
        return out
    }

    private fun compute2DHeading(
        line: RealTrainTraffic.Line,
        km: Double,
        towardKm: Double,
        point: RealTrainMotionEngine.WorldPoint,
        frame: WorldFrame,
    ): Pair<Double, Double> {
        val ring = line.ringKm
        val step = RealTrainRun.way(km, towardKm, ring)
        val lookahead = minOf(HEADING_LOOKAHEAD_KM, line.shape.lengthKm * 0.25)
        if (!(lookahead > 0.0)) return 1.0 to 0.0
        val delta = if (step >= 0.0) lookahead else -lookahead
        var aheadKm = km + delta
        if (ring != null && ring > 0.0) {
            aheadKm = ((aheadKm % ring) + ring) % ring
        }
        var dx = 0.0
        var dy = 0.0
        val useBehind = (aheadKm <= 0.0 || aheadKm >= line.shape.lengthKm) && ring == null
        if (!useBehind) {
            val ahead = line.shape.coordinate(aheadKm)
            if (isValidGeoCoordinate(ahead)) {
                val aheadPoint = frame.worldPosition(ahead.latitude, ahead.longitude)
                if (aheadPoint.x.isFinite() && aheadPoint.y.isFinite()) {
                    dx = aheadPoint.x - point.x
                    dy = aheadPoint.y - point.y
                }
            }
        }
        if (useBehind || !(StrictMath.hypot(dx, dy) > 1e-9)) {
            var behindKm = km - delta
            if (ring != null && ring > 0.0) {
                behindKm = ((behindKm % ring) + ring) % ring
            }
            val behind = line.shape.coordinate(behindKm)
            if (isValidGeoCoordinate(behind)) {
                val behindPoint = frame.worldPosition(behind.latitude, behind.longitude)
                if (behindPoint.x.isFinite() && behindPoint.y.isFinite()) {
                    dx = point.x - behindPoint.x
                    dy = point.y - behindPoint.y
                }
            }
        }
        val length = StrictMath.hypot(dx, dy)
        return if (length.isFinite() && length > 1e-9) {
            (dx / length) to (dy / length)
        } else {
            1.0 to 0.0
        }
    }

    // endregion

    // region 3D Filament consist projection

    /**
     * Projects unbought real trains into 3D Filament consists using prebuilt
     * [Map3DRealTrainsEngine.RealTrains] (viaducts, tunnels, dual-track lanes,
     * dispatch legs, and Alishan pushed orientations).
     *
     * Re-checks [acquiredRealLineIds] per frame so newly bought lines vanish
     * immediately even before the 3D scene rebuild completes.
     */
    fun project3DConsistsFromRealTrains(
        realTrains: Map3DRealTrainsEngine.RealTrains,
        atSecond: Double,
        day: RealServiceDay,
        dayBefore: RealServiceDay,
        acquiredRealLineIds: Set<String> = emptySet(),
        quietLineIds: Set<String> = emptySet(),
        quadPreviewLineIds: Set<String> = emptySet(),
        models: Map3DRealTrainsEngine.ModelPack? = null,
        sight: Map3DRealTrainsEngine.Sight? = null,
        focusSceneX: Float = Float.NaN,
        focusSceneZ: Float = Float.NaN,
        maxDistanceMetres: Float = Float.POSITIVE_INFINITY,
        pace: Double = 1.0,
        maxDrawn: Int = MAX_DRAWN_TRAINS,
        hasOwnTailForSet: (String) -> Boolean = { false },
        hasMiddleForSet: (String) -> Boolean = { true },
    ): List<UnboughtTrain3DConsist> {
        if (!atSecond.isFinite() || maxDrawn <= 0) return emptyList()
        val suppressed = expandAcquiredLineKeys(acquiredRealLineIds, quietLineIds, quadPreviewLineIds)
        val traffic = realTrains.traffic
        val out = ArrayList<UnboughtTrain3DConsist>()

        for (index in traffic.lines.indices) {
            if (out.size >= maxDrawn) break
            val line = traffic.lines[index]
            if (isLineSuppressed(line.system, line.line.id, suppressed)) continue
            val lineTracks = realTrains.tracks.getOrNull(index).orEmpty()
            if (lineTracks.isEmpty()) continue
            if (!(line.shape.lengthKm > 0.0) || !line.shape.lengthKm.isFinite()) continue

            val lineFormation = realTrains.formations.getOrNull(index)
                ?: Map3DRealTrainsEngine.formation(line.system, line.line)
            val stripe = realTrains.stripes.getOrNull(index) ?: packStripeAbgr(line.color)
            val hasTrackTunnels = lineTracks.any { it.hasTunnels }
            val ring = line.ringKm ?: line.shape.lengthKm
            val isRing = line.ringKm != null
            val lineLegs = realTrains.legs.getOrNull(index).orEmpty()

            for (place in traffic.places(line, atSecond, day, dayBefore)) {
                if (out.size >= maxDrawn) break
                if (!place.km.isFinite() || !place.towardKm.isFinite()) continue
                val form = resolveFormation(
                    lineFormation = lineFormation,
                    system = line.system,
                    placeKey = place.key,
                    trainName = traffic.trainName(line, place.key),
                    locked = models?.locked.orEmpty(),
                )
                val hasModels = models?.hasModels(form.key) == true
                val way = if (RealTrainRun.way(place.km, place.towardKm, if (isRing) ring else null) >= 0.0) 1.0 else -1.0
                val (inOrder, lengthKm) = Map3DRealTrainsEngine.cars(form, hasModels, models)
                val pushed = Map3DRealTrainsEngine.isPushed(line, place.km, way)
                val laidCars = if (pushed) Map3DRealTrainsEngine.lastFirst(inOrder) else inOrder
                var frontKm = place.km + way * lengthKm / 2.0
                if (!isRing) frontKm = RealTrainMotionEngine.swiftMin(RealTrainMotionEngine.swiftMax(frontKm, 0.0), ring)
                val spanLo = RealTrainMotionEngine.swiftMin(frontKm, frontKm - way * lengthKm)
                val spanHi = RealTrainMotionEngine.swiftMax(frontKm, frontKm - way * lengthKm)
                if (!isRing && lineTracks.none { t -> t.shownKm?.let { it.start <= spanHi && it.endInclusive >= spanLo } == true }) {
                    continue
                }
                val boundKey = if (place.key.startsWith("-")) place.key.drop(1) else place.key
                val bound = lineLegs[boundKey]

                val consist = build3DConsist(
                    traffic = traffic,
                    line = line,
                    place = place,
                    form = form,
                    laidCars = laidCars,
                    lengthKm = lengthKm,
                    frontKm = frontKm,
                    way = way,
                    ring = ring,
                    isRing = isRing,
                    pushed = pushed,
                    stripe = stripe,
                    atSecond = atSecond,
                    day = day,
                    dayBefore = dayBefore,
                    pace = pace,
                    sight = sight,
                    focusSceneX = focusSceneX,
                    focusSceneZ = focusSceneZ,
                    maxDistanceMetres = maxDistanceMetres,
                    hasOwnTail = hasOwnTailForSet(form.key),
                    hasMiddle = hasMiddleForSet(form.key),
                    pointAtKm = { km -> realTrains.railPoint(index, km, way, if (isRing) ring else null, bound) },
                    tunnelImmersionOf = { carFrontKm, carBackKm ->
                        if (hasTrackTunnels) {
                            Map3DRealTrainsEngine.carTunnelImmersion(carFrontKm, carBackKm, way, ring, isRing) { sampleKm ->
                                realTrains.isInTunnel(index, sampleKm, way, if (isRing) ring else null, bound)
                            }
                        } else {
                            0f
                        }
                    },
                )
                if (consist != null) out.add(consist)
            }
        }
        return out
    }

    /**
     * Projects unbought real trains into 3D Filament consists directly from
     * [RealTrainTraffic] shapes and [groundHeightAt], for scenes without
     * prebuilt OSM [Map3DRealTrainsEngine.Track] geometry.
     *
     * Maps world `(x east, y south)` to right-handed Filament scene metres
     * `(sceneX = (x - originX) / 64, sceneY = groundHeight + RAIL_LIFT,
     * sceneZ = (y - originY) / 64)`.
     */
    fun project3DConsistsFromTraffic(
        traffic: RealTrainTraffic,
        atSecond: Double,
        day: RealServiceDay,
        dayBefore: RealServiceDay,
        frame: WorldFrame,
        originX: Double,
        originY: Double,
        groundHeightAt: (Float, Float) -> Float = { _, _ -> 0f },
        acquiredRealLineIds: Set<String> = emptySet(),
        quietLineIds: Set<String> = emptySet(),
        quadPreviewLineIds: Set<String> = emptySet(),
        models: Map3DRealTrainsEngine.ModelPack? = null,
        sight: Map3DRealTrainsEngine.Sight? = null,
        focusSceneX: Float = Float.NaN,
        focusSceneZ: Float = Float.NaN,
        maxDistanceMetres: Float = Float.POSITIVE_INFINITY,
        pace: Double = 1.0,
        maxDrawn: Int = MAX_DRAWN_TRAINS,
        hasOwnTailForSet: (String) -> Boolean = { false },
        hasMiddleForSet: (String) -> Boolean = { true },
    ): List<UnboughtTrain3DConsist> {
        if (!atSecond.isFinite() || !originX.isFinite() || !originY.isFinite() || maxDrawn <= 0) {
            return emptyList()
        }
        val suppressed = expandAcquiredLineKeys(acquiredRealLineIds, quietLineIds, quadPreviewLineIds)
        val out = ArrayList<UnboughtTrain3DConsist>()

        for (line in traffic.lines) {
            if (out.size >= maxDrawn) break
            if (isLineSuppressed(line.system, line.line.id, suppressed)) continue
            if (!(line.shape.lengthKm > 0.0) || !line.shape.lengthKm.isFinite()) continue

            val lineFormation = Map3DRealTrainsEngine.formation(line.system, line.line)
            val stripe = packStripeAbgr(line.color)
            val ring = line.ringKm ?: line.shape.lengthKm
            val isRing = line.ringKm != null

            for (place in traffic.places(line, atSecond, day, dayBefore)) {
                if (out.size >= maxDrawn) break
                if (!place.km.isFinite() || !place.towardKm.isFinite()) continue
                val form = resolveFormation(
                    lineFormation = lineFormation,
                    system = line.system,
                    placeKey = place.key,
                    trainName = traffic.trainName(line, place.key),
                    locked = models?.locked.orEmpty(),
                )
                val hasModels = models?.hasModels(form.key) == true
                val way = if (RealTrainRun.way(place.km, place.towardKm, if (isRing) ring else null) >= 0.0) 1.0 else -1.0
                val (inOrder, lengthKm) = Map3DRealTrainsEngine.cars(form, hasModels, models)
                val pushed = Map3DRealTrainsEngine.isPushed(line, place.km, way)
                val laidCars = if (pushed) Map3DRealTrainsEngine.lastFirst(inOrder) else inOrder

                val frontKm = computeShapeFrontKm(place.km, way, lengthKm, ring, isRing)
                val consist = build3DConsist(
                    traffic = traffic,
                    line = line,
                    place = place,
                    form = form,
                    laidCars = laidCars,
                    lengthKm = lengthKm,
                    frontKm = frontKm,
                    way = way,
                    ring = ring,
                    isRing = isRing,
                    pushed = pushed,
                    stripe = stripe,
                    atSecond = atSecond,
                    day = day,
                    dayBefore = dayBefore,
                    pace = pace,
                    sight = sight,
                    focusSceneX = focusSceneX,
                    focusSceneZ = focusSceneZ,
                    maxDistanceMetres = maxDistanceMetres,
                    hasOwnTail = hasOwnTailForSet(form.key),
                    hasMiddle = hasMiddleForSet(form.key),
                    pointAtKm = { rawKm ->
                        sampleShapePoint(line, rawKm, ring, isRing, frame, originX, originY, groundHeightAt)
                    },
                    tunnelImmersionOf = { _, _ -> 0f },
                )
                if (consist != null) out.add(consist)
            }
        }
        return out
    }

    private fun computeShapeFrontKm(
        centerKm: Double,
        way: Double,
        lengthKm: Double,
        ring: Double,
        isRing: Boolean,
    ): Double {
        if (isRing) return centerKm + way * lengthKm / 2.0
        val raw = centerKm + way * lengthKm / 2.0
        if (ring < lengthKm) return raw.coerceIn(0.0, ring)
        return if (way >= 0.0) {
            raw.coerceIn(lengthKm, ring)
        } else {
            raw.coerceIn(0.0, ring - lengthKm)
        }
    }

    private fun sampleShapePoint(
        line: RealTrainTraffic.Line,
        rawKm: Double,
        ring: Double,
        isRing: Boolean,
        frame: WorldFrame,
        originX: Double,
        originY: Double,
        groundHeightAt: (Float, Float) -> Float,
    ): Point? {
        if (!rawKm.isFinite()) return null
        val km = if (isRing) {
            if (!(ring > 0.0)) return null
            ((rawKm % ring) + ring) % ring
        } else {
            if (rawKm < -1e-6 || rawKm > ring + 1e-6) return null
            rawKm.coerceIn(0.0, ring)
        }
        val coord = line.shape.coordinate(km)
        if (!isValidGeoCoordinate(coord)) return null
        val wp = frame.worldPosition(coord.latitude, coord.longitude)
        if (!wp.x.isFinite() || !wp.y.isFinite()) return null
        val sceneX = ((wp.x - originX) / Map3DRealTrainsEngine.METRE).toFloat()
        val sceneZ = ((wp.y - originY) / Map3DRealTrainsEngine.METRE).toFloat()
        if (!sceneX.isFinite() || !sceneZ.isFinite()) return null
        val rawGround = groundHeightAt(sceneX, sceneZ)
        val ground = if (rawGround.isFinite()) rawGround else 0f
        val sceneY = ground + Map3DRealTrainsEngine.RAIL_LIFT
        return if (sceneY.isFinite()) Point(sceneX, sceneY, sceneZ) else null
    }

    private fun build3DConsist(
        traffic: RealTrainTraffic,
        line: RealTrainTraffic.Line,
        place: RealTrainMotionEngine.TrainPlace,
        form: Map3DRealTrainsEngine.Formation,
        laidCars: List<Map3DRealTrainsEngine.LaidCar>,
        lengthKm: Double,
        frontKm: Double,
        way: Double,
        ring: Double,
        isRing: Boolean,
        pushed: Boolean,
        stripe: UInt,
        atSecond: Double,
        day: RealServiceDay,
        dayBefore: RealServiceDay,
        pace: Double,
        sight: Map3DRealTrainsEngine.Sight?,
        focusSceneX: Float,
        focusSceneZ: Float,
        maxDistanceMetres: Float,
        hasOwnTail: Boolean,
        hasMiddle: Boolean,
        pointAtKm: (Double) -> Point?,
        tunnelImmersionOf: (Double, Double) -> Float,
    ): UnboughtTrain3DConsist? {
        val totalCarSlots = laidCars.size.coerceIn(MIN_LIVE_CONSIST_CARS, MAX_LIVE_CONSIST_CARS)
        val placed = ArrayList<UnboughtTrain3DCarPose>(totalCarSlots)
        var sightChecked = false
        val totalLengthMetres = (lengthKm * 1_000.0).toFloat()
        if (!totalLengthMetres.isFinite() || totalLengthMetres <= 0f) return null

        val checkRange = focusSceneX.isFinite() && focusSceneZ.isFinite() &&
            maxDistanceMetres.isFinite() && maxDistanceMetres >= 0f
        val maxDistSq = if (checkRange) maxDistanceMetres.toDouble() * maxDistanceMetres.toDouble() else Double.POSITIVE_INFINITY

        for (carIndex in 0 until totalCarSlots) {
            val laid = laidCars[carIndex]
            val carFrontKm = frontKm - way * laid.start
            val carBackKm = carFrontKm - way * laid.length
            val front = pointAtKm(carFrontKm) ?: continue
            val back = pointAtKm(carBackKm) ?: continue
            if (!isFinitePoint(front) || !isFinitePoint(back)) continue

            val span = (front - back).length
            if (!span.isFinite() || span <= MIN_CAR_SPAN_METRES) continue

            if (!sightChecked) {
                sightChecked = true
                if (sight != null && !sight.mayShow(front, totalLengthMetres)) return null
                if (checkRange) {
                    val dx = front.x.toDouble() - focusSceneX.toDouble()
                    val dz = front.z.toDouble() - focusSceneZ.toDouble()
                    val distSq = dx * dx + dz * dz
                    if (!(distSq <= maxDistSq)) return null
                }
            }

            val unitIndex = if (pushed) totalCarSlots - 1 - carIndex else carIndex
            val role = WornTrainModels.carAt(unitIndex, totalCarSlots, hasMiddle = hasMiddle, hasTail = hasOwnTail)
            val carRole = when {
                totalCarSlots == 1 -> CarRole.SINGLE
                carIndex == 0 -> CarRole.CAB_FRONT
                carIndex == totalCarSlots - 1 -> CarRole.CAB_REAR
                else -> CarRole.MIDDLE
            }
            val baseFlipped = DynamicConsistSizing.straightCarFlipped(unitIndex, totalCarSlots, hasOwnTail = hasOwnTail)
            val flipped = if (totalCarSlots == 1) false else (baseFlipped != pushed)

            val matrix = buildFilamentCarMatrix(
                frontX = front.x,
                frontY = front.y,
                frontZ = front.z,
                backX = back.x,
                backY = back.y,
                backZ = back.z,
                flipped = flipped,
            ) ?: continue

            val dx = front.x.toDouble() - back.x.toDouble()
            val dy = front.y.toDouble() - back.y.toDouble()
            val dz = front.z.toDouble() - back.z.toDouble()
            val horiz = StrictMath.hypot(dx, dz)
            val yaw = StrictMath.atan2(dz, dx).toFloat()
            val pitch = StrictMath.atan2(dy, horiz).toFloat()
            val rawImmersion = tunnelImmersionOf(carFrontKm, carBackKm)
            val immersion = if (rawImmersion.isFinite()) rawImmersion.coerceIn(0f, 1f) else 0f
            val visibility = when {
                immersion >= 0.999f -> TunnelVisibility.HIDDEN
                immersion > 0.001f -> TunnelVisibility.PARTIAL
                else -> TunnelVisibility.VISIBLE
            }

            placed.add(
                UnboughtTrain3DCarPose(
                    carIndex = carIndex,
                    totalCars = totalCarSlots,
                    role = role,
                    carRole = carRole,
                    frontX = front.x,
                    frontY = front.y,
                    frontZ = front.z,
                    backX = back.x,
                    backY = back.y,
                    backZ = back.z,
                    centerX = (front.x + back.x) * 0.5f,
                    centerY = (front.y + back.y) * 0.5f,
                    centerZ = (front.z + back.z) * 0.5f,
                    lengthMetres = span,
                    yawRadians = yaw,
                    pitchRadians = pitch,
                    isFlipped = flipped,
                    tunnelImmersion = immersion,
                    tunnelVisibility = visibility,
                    filamentMatrix = matrix,
                ),
            )
        }
        if (placed.isEmpty()) return null

        val lead = placed[0]
        val fwdHoriz = Point(lead.frontX - lead.backX, 0f, lead.frontZ - lead.backZ).normalized ?: return null
        var sumX = 0.0
        var sumY = 0.0
        var sumZ = 0.0
        for (car in placed) {
            sumX += car.centerX.toDouble()
            sumY += car.centerY.toDouble()
            sumZ += car.centerZ.toDouble()
        }
        val invCount = 1.0 / placed.size.toDouble()
        val centerX = (sumX * invCount).toFloat()
        val centerY = (sumY * invCount).toFloat()
        val centerZ = (sumZ * invCount).toFloat()
        if (!centerX.isFinite() || !centerY.isFinite() || !centerZ.isFinite()) return null

        val dwelling = isTrainDwelling(line, place.key, atSecond, day, dayBefore)
        val speedMps = if (dwelling) 0f else estimateSpeedMps(traffic, line, place, atSecond, day, dayBefore, isRing, ring, pace)
        val yaw = StrictMath.atan2(fwdHoriz.z.toDouble(), fwdHoriz.x.toDouble())
        val bearing = bearingDegreesFromHeading(fwdHoriz.x.toDouble(), fwdHoriz.z.toDouble())
        val shortName = RealTrainMotionEngine.shortName(line.line.name)

        return UnboughtTrain3DConsist(
            trainKey = canonicalTrainKey(line.system, line.line.id, place.key),
            realTrainId = RealTrainID(line.system, line.line.id, place.key),
            lineKey = canonicalLineKey(line.system, line.line.id),
            system = line.system,
            lineId = line.line.id,
            lineName = shortName,
            formationKey = form.key,
            fallbackVariant = fallbackVariantFor(line.system, form.key, shortName, form.cars),
            desiredCarCount = form.cars,
            color = line.color,
            colorRgb = packRgb24(line.color),
            stripeColorAbgr = stripe,
            headX = lead.frontX,
            headY = lead.frontY,
            headZ = lead.frontZ,
            centerX = centerX,
            centerY = centerY,
            centerZ = centerZ,
            forwardX = fwdHoriz.x,
            forwardY = 0f,
            forwardZ = fwdHoriz.z,
            yawRadians = yaw.toFloat(),
            bearingDegrees = bearing,
            totalLengthMetres = totalLengthMetres,
            speedMps = speedMps,
            isDwelling = dwelling,
            isPushed = pushed,
            cars = placed,
        )
    }

    private fun estimateSpeedMps(
        traffic: RealTrainTraffic,
        line: RealTrainTraffic.Line,
        place: RealTrainMotionEngine.TrainPlace,
        atSecond: Double,
        day: RealServiceDay,
        dayBefore: RealServiceDay,
        isRing: Boolean,
        ring: Double,
        pace: Double,
    ): Float {
        if (!pace.isFinite() || pace <= 0.0) return 0f
        val other = if (atSecond >= 1.0) atSecond - 1.0 else atSecond + 1.0
        val then = traffic.places(line, other, day, dayBefore).firstOrNull { it.key == place.key } ?: return 0f
        val deltaKm = abs(RealTrainRun.way(then.km, place.km, if (isRing) ring else null))
        val mps = (deltaKm * 1_000.0 * pace).toFloat()
        return if (mps.isFinite() && mps >= 0f) mps else 0f
    }

    // endregion

    // region Unified 2D + 3D frame snapshot

    /**
     * Generates a coherent 2D + 3D unbought real-train frame snapshot at [atSecond].
     *
     * Uses [realTrains] for 3D projection when provided (full viaduct/tunnel/lane
     * precision), or falls back to direct shape projection over [originX]/[originY]
     * and [groundHeightAt].
     */
    fun generateFrameSnapshot(
        traffic: RealTrainTraffic,
        atSecond: Double,
        day: RealServiceDay,
        dayBefore: RealServiceDay,
        frame: WorldFrame,
        acquiredRealLineIds: Set<String> = emptySet(),
        quietLineIds: Set<String> = emptySet(),
        quadPreviewLineIds: Set<String> = emptySet(),
        visibleRegion2D: WorldRegion? = null,
        referenceSize2D: Double? = null,
        realTrains3D: Map3DRealTrainsEngine.RealTrains? = null,
        originX: Double = frame.middleX,
        originY: Double = frame.middleY,
        groundHeightAt: (Float, Float) -> Float = { _, _ -> 0f },
        models3D: Map3DRealTrainsEngine.ModelPack? = null,
        sight3D: Map3DRealTrainsEngine.Sight? = null,
        focusSceneX: Float = Float.NaN,
        focusSceneZ: Float = Float.NaN,
        maxDistanceMetres3D: Float = Float.POSITIVE_INFINITY,
        pace: Double = 1.0,
        maxDrawn: Int = MAX_DRAWN_TRAINS,
        hasOwnTailForSet: (String) -> Boolean = { false },
        hasMiddleForSet: (String) -> Boolean = { true },
    ): UnboughtRealTrainsFrameSnapshot {
        val suppressed = expandAcquiredLineKeys(acquiredRealLineIds, quietLineIds, quadPreviewLineIds)
        val activeLines = traffic.lines.count { line ->
            !isLineSuppressed(line.system, line.line.id, suppressed) &&
                line.shape.lengthKm > 0.0 && line.shape.lengthKm.isFinite()
        }
        val markers = project2DMarkers(
            traffic = traffic,
            atSecond = atSecond,
            day = day,
            dayBefore = dayBefore,
            frame = frame,
            acquiredRealLineIds = acquiredRealLineIds,
            quietLineIds = quietLineIds,
            quadPreviewLineIds = quadPreviewLineIds,
            visibleRegion = visibleRegion2D,
            referenceSize = referenceSize2D,
            maxDrawn = maxDrawn,
        )
        val consists = if (realTrains3D != null) {
            project3DConsistsFromRealTrains(
                realTrains = realTrains3D,
                atSecond = atSecond,
                day = day,
                dayBefore = dayBefore,
                acquiredRealLineIds = acquiredRealLineIds,
                quietLineIds = quietLineIds,
                quadPreviewLineIds = quadPreviewLineIds,
                models = models3D,
                sight = sight3D,
                focusSceneX = focusSceneX,
                focusSceneZ = focusSceneZ,
                maxDistanceMetres = maxDistanceMetres3D,
                pace = pace,
                maxDrawn = maxDrawn,
                hasOwnTailForSet = hasOwnTailForSet,
                hasMiddleForSet = hasMiddleForSet,
            )
        } else {
            project3DConsistsFromTraffic(
                traffic = traffic,
                atSecond = atSecond,
                day = day,
                dayBefore = dayBefore,
                frame = frame,
                originX = originX,
                originY = originY,
                groundHeightAt = groundHeightAt,
                acquiredRealLineIds = acquiredRealLineIds,
                quietLineIds = quietLineIds,
                quadPreviewLineIds = quadPreviewLineIds,
                models = models3D,
                sight = sight3D,
                focusSceneX = focusSceneX,
                focusSceneZ = focusSceneZ,
                maxDistanceMetres = maxDistanceMetres3D,
                pace = pace,
                maxDrawn = maxDrawn,
                hasOwnTailForSet = hasOwnTailForSet,
                hasMiddleForSet = hasMiddleForSet,
            )
        }
        return UnboughtRealTrainsFrameSnapshot(
            secondOfDay = atSecond,
            suppressedLineKeys = suppressed,
            markers2D = markers,
            consists3D = consists,
            activeLineCount = activeLines,
        )
    }

    /** Convenience overload reading the gliding game second and pace from [RealTrainClock]. */
    fun generateFrameSnapshot(
        traffic: RealTrainTraffic,
        clock: RealTrainClock,
        atWallTimeSeconds: Double,
        glides: Boolean,
        frame: WorldFrame,
        acquiredRealLineIds: Set<String> = emptySet(),
        quietLineIds: Set<String> = emptySet(),
        quadPreviewLineIds: Set<String> = emptySet(),
        visibleRegion2D: WorldRegion? = null,
        referenceSize2D: Double? = null,
        realTrains3D: Map3DRealTrainsEngine.RealTrains? = null,
        originX: Double = frame.middleX,
        originY: Double = frame.middleY,
        groundHeightAt: (Float, Float) -> Float = { _, _ -> 0f },
        models3D: Map3DRealTrainsEngine.ModelPack? = null,
        sight3D: Map3DRealTrainsEngine.Sight? = null,
        focusSceneX: Float = Float.NaN,
        focusSceneZ: Float = Float.NaN,
        maxDistanceMetres3D: Float = Float.POSITIVE_INFINITY,
        maxDrawn: Int = MAX_DRAWN_TRAINS,
        hasOwnTailForSet: (String) -> Boolean = { false },
        hasMiddleForSet: (String) -> Boolean = { true },
    ): UnboughtRealTrainsFrameSnapshot = generateFrameSnapshot(
        traffic = traffic,
        atSecond = clock.second(atWallTimeSeconds, glides),
        day = clock.today,
        dayBefore = clock.dayBefore,
        frame = frame,
        acquiredRealLineIds = acquiredRealLineIds,
        quietLineIds = quietLineIds,
        quadPreviewLineIds = quadPreviewLineIds,
        visibleRegion2D = visibleRegion2D,
        referenceSize2D = referenceSize2D,
        realTrains3D = realTrains3D,
        originX = originX,
        originY = originY,
        groundHeightAt = groundHeightAt,
        models3D = models3D,
        sight3D = sight3D,
        focusSceneX = focusSceneX,
        focusSceneZ = focusSceneZ,
        maxDistanceMetres3D = maxDistanceMetres3D,
        pace = clock.pace(glides),
        maxDrawn = maxDrawn,
        hasOwnTailForSet = hasOwnTailForSet,
        hasMiddleForSet = hasMiddleForSet,
    )

    // endregion

    // region Internal safety helpers

    private fun packRgb24(color: RGB): Int =
        ((color.red and 0xFF) shl 16) or ((color.green and 0xFF) shl 8) or (color.blue and 0xFF)

    private fun packStripeAbgr(color: RGB): UInt =
        Map3DRealTrainsEngine.rgb(packRgb24(color).toUInt())

    private fun isValidGeoCoordinate(coord: Coordinate): Boolean =
        coord.latitude.isFinite() &&
            coord.longitude.isFinite() &&
            abs(coord.latitude) <= MAX_MERCATOR_LATITUDE &&
            abs(coord.longitude) <= 180.0

    private fun isValidRegion(region: WorldRegion): Boolean =
        region.minX.isFinite() &&
            region.minY.isFinite() &&
            region.maxX.isFinite() &&
            region.maxY.isFinite() &&
            region.minX <= region.maxX &&
            region.minY <= region.maxY

    private fun containsPoint(region: WorldRegion, x: Double, y: Double): Boolean =
        x >= region.minX && x <= region.maxX && y >= region.minY && y <= region.maxY

    private fun isFinitePoint(p: Point): Boolean = p.x.isFinite() && p.y.isFinite() && p.z.isFinite()

    private fun isFiniteMatrix(m: FloatArray): Boolean {
        for (i in 0 until 16) {
            if (!m[i].isFinite()) return false
        }
        return true
    }

    // endregion
}
