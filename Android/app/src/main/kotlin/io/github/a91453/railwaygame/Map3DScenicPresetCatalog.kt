package io.github.a91453.railwaygame

import java.util.Locale
import kotlin.math.PI
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

// Decision 2108: Android 1:1 pure-Kotlin port of iOS Decision 1661
// (`Sources/GamePresentation/Map3DScenicPresetCatalog.swift`).
// Curated 3D scenic camera presets catalog for 3D Photo Mode and guided map
// tours. Pure immutable value layer: zero Android/Compose/Filament imports,
// zero GameCore or save mutations.

/** Geographic bounding box in degrees (mirrors iOS `MapPack.Extent`). */
internal data class Map3DScenicExtent(
    val north: Double,
    val south: Double,
    val west: Double,
    val east: Double,
) {
    /** Whether `(latitude, longitude)` lies inside the closed box. */
    fun holds(latitude: Double, longitude: Double): Boolean =
        south <= latitude && latitude <= north && west <= longitude && longitude <= east
}

/** WGS-84 geographic focus point (mirrors iOS `RealRailways.Coordinate`). */
internal data class Map3DScenicCoordinate(
    val latitude: Double,
    val longitude: Double,
)

/** 3D scene point in metres (mirrors iOS `Map3DPoint`). */
internal data class Map3DScenicPoint(
    val x: Float,
    val y: Float,
    val z: Float,
)

/**
 * Pure-value 3D camera snapshot built from a clamped scenic pose (mirrors iOS
 * `Map3DCamera` framing properties and eye computation).
 */
internal data class Map3DScenicCamera(
    val target: Map3DScenicPoint,
    val distance: Float,
    val heading: Float,
    val pitch: Float,
    val lean: Float = 0f,
    val roll: Float = 0f,
    val viewportWidth: Float = 390f,
    val viewportHeight: Float = 844f,
) {
    /** Level forward unit vector in scene metres (`+x` east, `-z` north). */
    val forward: Map3DScenicPoint
        get() = Map3DScenicPoint(sin(heading), 0f, -cos(heading))

    /** Eye position in scene metres (mirrors iOS `Map3DCamera.eye`). */
    val eye: Map3DScenicPoint
        get() {
            val fwd = forward
            val horiz = distance * sin(pitch)
            return Map3DScenicPoint(
                x = target.x - fwd.x * horiz,
                y = target.y + distance * cos(pitch),
                z = target.z - fwd.z * horiz,
            )
        }
}

/** Clamped camera bookmark spot (mirrors iOS `CameraSpot`). */
internal data class Map3DScenicCameraSpot(
    val name: String,
    val worldX: Double,
    val worldY: Double,
    val targetElevation: Double,
    val distance: Double,
    val heading: Double,
    val pitch: Double,
    val lean: Double,
    val savedIn3D: Boolean,
)

/** Equivalent 3D Photo Mode lighting selection (mirrors iOS `PhotoModeLook.Light`). */
internal enum class Map3DScenicPhotoLight(val rawValue: String) {
    NOON("noon"),
    DAWN("dawn"),
    DUSK("dusk"),
    BLUE_HOUR("blueHour"),
    NIGHT("night"),
}

/** Weather choice paired with curated showcase lighting (mirrors iOS `Map3DWeather.clear`). */
internal enum class Map3DScenicWeather(val rawValue: String) {
    CLEAR("clear"),
}

/**
 * Overseas real-world map identifiers (mirrors iOS `OverseasMap` and
 * `OverseasMaps.open`, including Decision 1855's unlaunched `TOKYO`).
 */
internal enum class Map3DScenicOverseasMap(
    val rawValue: String,
    val packFolder: String,
    val isOpen: Boolean,
) {
    HONG_KONG("hongKong", "hongkong", true),
    ROVANIEMI("rovaniemi", "rovaniemi", true),
    FUKUOKA("fukuoka", "fukuoka", true),
    KANSAI("kansai", "kansai", true),
    TOKYO("tokyo", "tokyo", false),
    ;

    companion object {
        val open: Set<Map3DScenicOverseasMap> = entries.filterTo(linkedSetOf()) { it.isOpen }
    }
}

/**
 * Identifier of one of the five currently shipped real-world maps.
 *
 * Covers Taiwan and every map in [Map3DScenicOverseasMap.open] (`hongKong`,
 * `fukuoka`, `kansai`, `rovaniemi`). Unlaunched expansion regions are
 * intentionally excluded.
 */
internal enum class Map3DScenicMapID(
    val rawValue: String,
    val sortOrder: Int,
    val labelKey: String,
    val overseasMap: Map3DScenicOverseasMap?,
    val discoveryRegion: AdvisorRailRegion,
    val iapRegion: IapRegion?,
    val coordinateExtent: Map3DScenicExtent,
    private val titleZH: String,
    private val titleEN: String,
    private val titleJA: String,
) {
    TAIWAN(
        rawValue = "taiwan",
        sortOrder = 0,
        labelKey = "scenic.map.taiwan",
        overseasMap = null,
        discoveryRegion = AdvisorRailRegion.TAIWAN,
        iapRegion = IapRegion.TAIWAN,
        coordinateExtent = Map3DScenicExtent(north = 25.35, south = 21.85, west = 119.25, east = 122.05),
        titleZH = "台灣",
        titleEN = "Taiwan",
        titleJA = "台湾",
    ),
    HONG_KONG(
        rawValue = "hongKong",
        sortOrder = 1,
        labelKey = "scenic.map.hong_kong",
        overseasMap = Map3DScenicOverseasMap.HONG_KONG,
        discoveryRegion = AdvisorRailRegion.HONG_KONG,
        iapRegion = IapRegion.HONG_KONG,
        coordinateExtent = Map3DScenicExtent(north = 22.5584, south = 22.15, west = 113.8333, east = 114.4417),
        titleZH = "香港",
        titleEN = "Hong Kong",
        titleJA = "香港",
    ),
    FUKUOKA(
        rawValue = "fukuoka",
        sortOrder = 2,
        labelKey = "scenic.map.fukuoka",
        overseasMap = Map3DScenicOverseasMap.FUKUOKA,
        discoveryRegion = AdvisorRailRegion.KYUSHU,
        iapRegion = IapRegion.KYUSHU_YAMAGUCHI,
        coordinateExtent = Map3DScenicExtent(north = 34.7, south = 30.98, west = 129.34, east = 132.25),
        titleZH = "九州・山口",
        titleEN = "Kyushu & Yamaguchi",
        titleJA = "九州・山口",
    ),
    KANSAI(
        rawValue = "kansai",
        sortOrder = 3,
        labelKey = "scenic.map.kansai",
        overseasMap = Map3DScenicOverseasMap.KANSAI,
        discoveryRegion = AdvisorRailRegion.KANSAI,
        iapRegion = IapRegion.KANSAI,
        coordinateExtent = Map3DScenicExtent(north = 35.8, south = 34.15, west = 135.0, east = 136.46),
        titleZH = "京阪神",
        titleEN = "Kansai",
        titleJA = "関西",
    ),
    ROVANIEMI(
        rawValue = "rovaniemi",
        sortOrder = 4,
        labelKey = "scenic.map.rovaniemi",
        overseasMap = Map3DScenicOverseasMap.ROVANIEMI,
        discoveryRegion = AdvisorRailRegion.ROVANIEMI,
        iapRegion = null,
        coordinateExtent = Map3DScenicExtent(north = 66.8, south = 66.3, west = 25.2, east = 27.6),
        titleZH = "羅瓦涅米",
        titleEN = "Rovaniemi",
        titleJA = "ロヴァニエミ",
    ),
    ;

    val id: String get() = rawValue

    val airMapID: String get() = rawValue

    /** Whether `(latitude, longitude)` is finite and lies inside [coordinateExtent]. */
    fun contains(latitude: Double, longitude: Double): Boolean =
        latitude.isFinite() && longitude.isFinite() && coordinateExtent.holds(latitude, longitude)

    /** Pure-data trilingual map display label. */
    fun title(language: AdvisorLanguage): String = when (language) {
        AdvisorLanguage.TRADITIONAL_CHINESE -> titleZH
        AdvisorLanguage.ENGLISH -> titleEN
        AdvisorLanguage.JAPANESE -> titleJA
    }

    companion object {
        /** `null` for an overseas map not open yet (Decision 1855). */
        fun fromOverseas(overseasMap: Map3DScenicOverseasMap): Map3DScenicMapID? = when (overseasMap) {
            Map3DScenicOverseasMap.HONG_KONG -> HONG_KONG
            Map3DScenicOverseasMap.FUKUOKA -> FUKUOKA
            Map3DScenicOverseasMap.KANSAI -> KANSAI
            Map3DScenicOverseasMap.ROVANIEMI -> ROVANIEMI
            Map3DScenicOverseasMap.TOKYO -> null
        }

        /** Maps an [AdvisorRailRegion] to its shipped [Map3DScenicMapID]. */
        fun fromDiscoveryRegion(region: AdvisorRailRegion): Map3DScenicMapID = when (region) {
            AdvisorRailRegion.TAIWAN -> TAIWAN
            AdvisorRailRegion.HONG_KONG -> HONG_KONG
            AdvisorRailRegion.KYUSHU -> FUKUOKA
            AdvisorRailRegion.KANSAI -> KANSAI
            AdvisorRailRegion.ROVANIEMI -> ROVANIEMI
        }

        /** Resolves common canonical and alias map keys (case-insensitive). */
        fun fromMapKey(mapKey: String): Map3DScenicMapID? = when (mapKey.trim().lowercase(Locale.ROOT)) {
            "taiwan", "tw" -> TAIWAN
            "hongkong", "hong_kong", "hk" -> HONG_KONG
            "fukuoka", "kyushu", "kyushuyamaguchi", "kyushu_yamaguchi" -> FUKUOKA
            "kansai" -> KANSAI
            "rovaniemi", "fi" -> ROVANIEMI
            else -> null
        }

        /** Detects the shipped map ID covering `(latitude, longitude)`, or `null` outside them. */
        fun detect(latitude: Double, longitude: Double): Map3DScenicMapID? =
            entries.firstOrNull { it.contains(latitude, longitude) }
    }
}

/** Suggested lighting mood / time of day for framing a 3D scenic preset. */
internal enum class Map3DScenicTimeOfDay(
    val rawValue: String,
    val labelKey: String,
    val photoLookLight: Map3DScenicPhotoLight,
    private val titleZH: String,
    private val titleEN: String,
    private val titleJA: String,
) {
    CLEAR_DAY("clearDay", "scenic.time.clear_day", Map3DScenicPhotoLight.NOON, "白天晴天", "Clear Day", "快晴の日中"),
    DAWN("dawn", "scenic.time.dawn", Map3DScenicPhotoLight.DAWN, "晨曦", "Dawn", "朝焼け"),
    DUSK("dusk", "scenic.time.dusk", Map3DScenicPhotoLight.DUSK, "黃昏", "Golden Hour", "夕暮れ"),
    BLUE_HOUR("blueHour", "scenic.time.blue_hour", Map3DScenicPhotoLight.BLUE_HOUR, "藍調時刻", "Blue Hour", "ブルーアワー"),
    NIGHT("night", "scenic.time.night", Map3DScenicPhotoLight.NIGHT, "夜景", "Night Lights", "夜景"),
    ;

    val id: String get() = rawValue

    val preferredWeather: Map3DScenicWeather get() = Map3DScenicWeather.CLEAR

    /** Pure-data trilingual label. */
    fun title(language: AdvisorLanguage): String = when (language) {
        AdvisorLanguage.TRADITIONAL_CHINESE -> titleZH
        AdvisorLanguage.ENGLISH -> titleEN
        AdvisorLanguage.JAPANESE -> titleJA
    }
}

/** Railway landscape category tagging each curated 3D scenic preset. */
internal enum class Map3DScenicCategory(
    val rawValue: String,
    val sortOrder: Int,
    val labelKey: String,
    val symbolName: String,
    private val titleZH: String,
    private val titleEN: String,
    private val titleJA: String,
) {
    URBAN_ELEVATED("urbanElevated", 0, "scenic.category.urban_elevated", "building.2.fill", "都會高架", "Urban Elevated", "都市高架"),
    HIGH_SPEED_RAIL("highSpeedRail", 1, "scenic.category.high_speed_rail", "bolt.horizontal.fill", "高速鐵道", "High-Speed Rail", "高速鉄道"),
    DEPOT_YARD("depotYard", 2, "scenic.category.depot_yard", "square.grid.3x3.fill", "機廠基地", "Depot & Yard", "車両基地"),
    HERITAGE_LANDMARK("heritageLandmark", 3, "scenic.category.heritage_landmark", "building.columns.fill", "古蹟地標", "Heritage & Landmarks", "歴史・名所"),
    MOUNTAIN_VALLEY("mountainValley", 4, "scenic.category.mountain_valley", "mountain.2.fill", "山谷支線", "Mountain Valley", "山間渓谷"),
    HARBOR_AND_SNOW("harborAndSnow", 5, "scenic.category.harbor_and_snow", "snowflake", "海港雪原", "Harbor & Snow", "港湾・雪原"),
    ;

    val id: String get() = rawValue

    /** Pure-data trilingual label. */
    fun title(language: AdvisorLanguage): String = when (language) {
        AdvisorLanguage.TRADITIONAL_CHINESE -> titleZH
        AdvisorLanguage.ENGLISH -> titleEN
        AdvisorLanguage.JAPANESE -> titleJA
    }
}

/**
 * Safe, clamped 3D camera framing pose for scenic presets.
 *
 * Always clamps inputs at construction:
 * - [distanceMeters] into [SAFE_DISTANCE_RANGE] (60–12,000 m),
 * - [bearingDegrees] clockwise from geographic north into `[0, 360)`,
 * - [pitchDegrees] from straight down into [SAFE_PITCH_DEGREES_RANGE] (`0°..60°`).
 */
internal class Map3DScenicCameraPose(
    distanceMeters: Double,
    bearingDegrees: Double,
    pitchDegrees: Double,
) {
    val distanceMeters: Double = clampDistance(distanceMeters)
    val bearingDegrees: Double = normalizeBearing(bearingDegrees)
    val pitchDegrees: Double = clampPitch(pitchDegrees)

    /** Clockwise bearing from geographic north in radians (`0..<2π`). */
    val bearingRadians: Double get() = bearingDegrees * PI / 180.0

    /** Pitch tilt from straight down in radians (`0..π/3`). */
    val pitchRadians: Double get() = pitchDegrees * PI / 180.0

    /** Vertical height of the eye above the target point, in metres. */
    val eyeAltitudeAboveTargetMeters: Double get() = distanceMeters * cos(pitchRadians)

    /** Horizontal offset of the eye behind the target point, in metres. */
    val horizontalOffsetMeters: Double get() = distanceMeters * sin(pitchRadians)

    /** Formats this pose as `"distance,bearing,pitch"` matching iOS `Map3DScreenshotView`. */
    val screenshotViewArgument: String
        get() = "${swiftRoundToInt(distanceMeters)},${swiftRoundToInt(bearingDegrees)},${swiftRoundToInt(pitchDegrees)}"

    /**
     * Builds a [Map3DScenicCamera] looking at [lookingAt] using this clamped pose.
     *
     * When [ground] is provided, lifts `lookingAt.y` onto terrain if below it and
     * steps `pitch` toward straight down in `2°` increments until the eye stands
     * at least [minimumEyeClearance] metres above `ground(eye.x, eye.z)`.
     */
    fun camera(
        lookingAt: Map3DScenicPoint,
        viewportWidth: Float = 390f,
        viewportHeight: Float = 844f,
        minimumEyeClearance: Float = SKYLINE_CLEARANCE_METERS,
        ground: ((x: Float, z: Float) -> Float)? = null,
    ): Map3DScenicCamera {
        val safeTargetX = if (lookingAt.x.isFinite()) lookingAt.x else 0f
        var safeTargetY = if (lookingAt.y.isFinite()) lookingAt.y else 0f
        val safeTargetZ = if (lookingAt.z.isFinite()) lookingAt.z else 0f
        val safeWidth = if (viewportWidth.isFinite() && viewportWidth > 0f) viewportWidth else 390f
        val safeHeight = if (viewportHeight.isFinite() && viewportHeight > 0f) viewportHeight else 844f
        val clearance = if (minimumEyeClearance.isFinite() && minimumEyeClearance >= 0f) {
            minimumEyeClearance
        } else {
            SKYLINE_CLEARANCE_METERS
        }

        if (ground != null) {
            val groundAtTarget = ground(safeTargetX, safeTargetZ)
            if (groundAtTarget.isFinite()) {
                safeTargetY = max(safeTargetY, groundAtTarget)
            }
        }

        val resolvedTarget = Map3DScenicPoint(safeTargetX, safeTargetY, safeTargetZ)
        var distance = min(max(distanceMeters.toFloat(), CAMERA_NEAREST_METERS.toFloat()), CAMERA_FARTHEST_METERS.toFloat())
        val heading = bearingRadians.toFloat()
        var tilt = pitchRadians.toFloat()

        fun buildCamera() = Map3DScenicCamera(
            target = resolvedTarget,
            distance = distance,
            heading = heading,
            pitch = tilt,
            lean = 0f,
            roll = 0f,
            viewportWidth = safeWidth,
            viewportHeight = safeHeight,
        )

        var camera = buildCamera()
        if (ground != null) {
            val step = (2.0 * PI / 180.0).toFloat()
            while (tilt > 0f) {
                val eye = camera.eye
                val groundUnderEye = ground(eye.x, eye.z)
                if (!groundUnderEye.isFinite() || eye.y >= groundUnderEye + clearance) {
                    break
                }
                tilt = max(tilt - step, 0f)
                camera = buildCamera()
            }
            val eye = camera.eye
            val groundUnderEye = ground(eye.x, eye.z)
            if (groundUnderEye.isFinite() && eye.y < groundUnderEye + clearance) {
                val needed = (groundUnderEye + clearance) - camera.target.y
                distance = min(max(needed, CAMERA_NEAREST_METERS.toFloat()), CAMERA_FARTHEST_METERS.toFloat())
                camera = buildCamera()
            }
        }
        return camera
    }

    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is Map3DScenicCameraPose) return false
        return distanceMeters == other.distanceMeters &&
            bearingDegrees == other.bearingDegrees &&
            pitchDegrees == other.pitchDegrees
    }

    override fun hashCode(): Int {
        var result = distanceMeters.hashCode()
        result = 31 * result + bearingDegrees.hashCode()
        result = 31 * result + pitchDegrees.hashCode()
        return result
    }

    override fun toString(): String =
        "Map3DScenicCameraPose(distanceMeters=$distanceMeters, bearingDegrees=$bearingDegrees, pitchDegrees=$pitchDegrees)"

    companion object {
        const val DEFAULT_DISTANCE_METERS: Double = 450.0
        const val DEFAULT_BEARING_DEGREES: Double = 0.0
        const val DEFAULT_PITCH_DEGREES: Double = 38.0

        /** Mirrors iOS `Map3DCamera.nearest` (60 m) and `Map3DCamera.farthest` (12,000 m). */
        const val CAMERA_NEAREST_METERS: Double = 60.0
        const val CAMERA_FARTHEST_METERS: Double = 12_000.0

        /** Mirrors iOS `PhotoSpots.skylineClearance` (30 m). */
        const val SKYLINE_CLEARANCE_METERS: Float = 30f

        val SAFE_DISTANCE_RANGE: ClosedFloatingPointRange<Double> = CAMERA_NEAREST_METERS..CAMERA_FARTHEST_METERS
        val SAFE_PITCH_DEGREES_RANGE: ClosedFloatingPointRange<Double> = 0.0..60.0

        /** Guaranteed minimum eye elevation above the target point after clamping: `60 * cos(60°) = 30 m`. */
        val MINIMUM_SAFE_EYE_ALTITUDE_METERS: Double =
            SAFE_DISTANCE_RANGE.start * cos(SAFE_PITCH_DEGREES_RANGE.endInclusive * PI / 180.0)

        fun clamped(
            distanceMeters: Double,
            bearingDegrees: Double,
            pitchDegrees: Double,
        ): Map3DScenicCameraPose = Map3DScenicCameraPose(distanceMeters, bearingDegrees, pitchDegrees)

        fun clampDistance(meters: Double): Double {
            if (meters.isNaN()) return DEFAULT_DISTANCE_METERS
            return min(max(meters, SAFE_DISTANCE_RANGE.start), SAFE_DISTANCE_RANGE.endInclusive)
        }

        fun normalizeBearing(degrees: Double): Double {
            if (!degrees.isFinite()) return DEFAULT_BEARING_DEGREES
            var wrapped = degrees % 360.0
            if (wrapped < 0.0) wrapped += 360.0
            if (wrapped >= 360.0 || wrapped == 0.0) wrapped = 0.0
            return wrapped
        }

        fun clampPitch(degrees: Double): Double {
            if (degrees.isNaN()) return DEFAULT_PITCH_DEGREES
            return min(max(degrees, SAFE_PITCH_DEGREES_RANGE.start), SAFE_PITCH_DEGREES_RANGE.endInclusive)
        }

        /** Swift `Double.rounded()` (`.toNearestOrAwayFromZero`). */
        private fun swiftRoundToInt(value: Double): Int =
            if (value >= 0.0) {
                val f = floor(value)
                if (value - f >= 0.5) (f + 1.0).toInt() else f.toInt()
            } else {
                val c = ceil(value)
                if (c - value >= 0.5) (c - 1.0).toInt() else c.toInt()
            }
    }
}

/**
 * Curated 3D real-world scenic camera preset (mirrors iOS Decision 1661
 * `Map3DScenicPreset`).
 */
internal data class Map3DScenicPreset(
    val id: String,
    val mapID: Map3DScenicMapID,
    val sortOrder: Int,
    val latitude: Double,
    val longitude: Double,
    val distanceMeters: Double,
    val bearingDegrees: Double,
    val pitchDegrees: Double,
    val suggestedTimeOfDay: Map3DScenicTimeOfDay,
    val showsMinimapByDefault: Boolean,
    val titleKey: String,
    val descriptionKey: String,
    val category: Map3DScenicCategory,
    val titleZH: String,
    val titleEN: String,
    val titleJA: String,
    val descriptionZH: String,
    val descriptionEN: String,
    val descriptionJA: String,
) {
    val coordinate: Map3DScenicCoordinate
        get() = Map3DScenicCoordinate(latitude = latitude, longitude = longitude)

    val clampedCameraPose: Map3DScenicCameraPose
        get() = Map3DScenicCameraPose.clamped(
            distanceMeters = distanceMeters,
            bearingDegrees = bearingDegrees,
            pitchDegrees = pitchDegrees,
        )

    val isWithinMapExtent: Boolean
        get() = mapID.contains(latitude, longitude)

    val isCameraSafe: Boolean
        get() = distanceMeters.isFinite() &&
            distanceMeters in Map3DScenicCameraPose.SAFE_DISTANCE_RANGE &&
            bearingDegrees.isFinite() &&
            bearingDegrees >= 0.0 &&
            bearingDegrees < 360.0 &&
            pitchDegrees.isFinite() &&
            pitchDegrees in Map3DScenicCameraPose.SAFE_PITCH_DEGREES_RANGE

    fun clamped(): Map3DScenicPreset {
        val pose = clampedCameraPose
        return copy(
            distanceMeters = pose.distanceMeters,
            bearingDegrees = pose.bearingDegrees,
            pitchDegrees = pose.pitchDegrees,
        )
    }

    fun title(language: AdvisorLanguage): String = when (language) {
        AdvisorLanguage.TRADITIONAL_CHINESE -> titleZH
        AdvisorLanguage.ENGLISH -> titleEN
        AdvisorLanguage.JAPANESE -> titleJA
    }

    fun description(language: AdvisorLanguage): String = when (language) {
        AdvisorLanguage.TRADITIONAL_CHINESE -> descriptionZH
        AdvisorLanguage.ENGLISH -> descriptionEN
        AdvisorLanguage.JAPANESE -> descriptionJA
    }

    fun cameraSpot(worldX: Double, worldY: Double, language: AdvisorLanguage): Map3DScenicCameraSpot {
        val pose = clampedCameraPose
        return Map3DScenicCameraSpot(
            name = title(language),
            worldX = worldX,
            worldY = worldY,
            targetElevation = 0.0,
            distance = pose.distanceMeters,
            heading = pose.bearingRadians,
            pitch = pose.pitchRadians,
            lean = 0.0,
            savedIn3D = true,
        )
    }

    fun camera(
        lookingAt: Map3DScenicPoint,
        viewportWidth: Float = 390f,
        viewportHeight: Float = 844f,
        minimumEyeClearance: Float = Map3DScenicCameraPose.SKYLINE_CLEARANCE_METERS,
        ground: ((x: Float, z: Float) -> Float)? = null,
    ): Map3DScenicCamera = clampedCameraPose.camera(
        lookingAt = lookingAt,
        viewportWidth = viewportWidth,
        viewportHeight = viewportHeight,
        minimumEyeClearance = minimumEyeClearance,
        ground = ground,
    )
}

/**
 * Official catalog of curated 3D real-world scenic camera presets
 * (Android 1:1 port of iOS Decision 1661).
 */
internal object Map3DScenicPresetCatalog {
    /** Deterministic ordering keys for [sorted]. */
    enum class SortOrder(val rawValue: String) {
        CANONICAL("canonical"),
        IDENTIFIER("identifier"),
        DISTANCE_ASCENDING("distanceAscending"),
        LATITUDE_DESCENDING("latitudeDescending"),
        CATEGORY("category"),
    }

    /** Complete official catalog of 12 curated 3D scenic camera presets in canonical order. */
    val all: List<Map3DScenicPreset> = listOf(
        // Taiwan (6)
        Map3DScenicPreset(
            id = "tw-taipei-elevated",
            mapID = Map3DScenicMapID.TAIWAN,
            sortOrder = 10,
            latitude = 25.04804,
            longitude = 121.51703,
            distanceMeters = 600.0,
            bearingDegrees = 215.0,
            pitchDegrees = 40.0,
            suggestedTimeOfDay = Map3DScenicTimeOfDay.CLEAR_DAY,
            showsMinimapByDefault = true,
            titleKey = "scenic.preset.tw_taipei_elevated.title",
            descriptionKey = "scenic.preset.tw_taipei_elevated.description",
            category = Map3DScenicCategory.URBAN_ELEVATED,
            titleZH = "臺北都會高架走廊",
            titleEN = "Taipei Urban Elevated Corridor",
            titleJA = "台北都市高架回廊",
            descriptionZH = "從高空斜角俯瞰臺北都會核心高架與站場廊道，呈現多線匯流與城市天際線層次。",
            descriptionEN = "Oblique aerial overview of Taipei's central urban rail corridor, framing dense multi-track junctions and city blocks.",
            descriptionJA = "台北都心の高架回廊と多線駅構内を斜め上空から一望し、都市の街並みと線路網を捉えます。",
        ),
        Map3DScenicPreset(
            id = "tw-zuoying-high-speed",
            mapID = Map3DScenicMapID.TAIWAN,
            sortOrder = 20,
            latitude = 22.68721,
            longitude = 120.30767,
            distanceMeters = 340.0,
            bearingDegrees = 210.0,
            pitchDegrees = 34.0,
            suggestedTimeOfDay = Map3DScenicTimeOfDay.CLEAR_DAY,
            showsMinimapByDefault = false,
            titleKey = "scenic.preset.tw_zuoying_high_speed.title",
            descriptionKey = "scenic.preset.tw_zuoying_high_speed.description",
            category = Map3DScenicCategory.HIGH_SPEED_RAIL,
            titleZH = "左營高速鐵道都會廊道",
            titleEN = "Zuoying High-Speed Rail Corridor",
            titleJA = "左営高速鉄道回廊",
            descriptionZH = "俯瞰左營南段高速鐵道高架橋匯入都會街區，遠方山陵與寬闊站場一次入鏡。",
            descriptionEN = "High-angle view of the southern high-speed viaduct curving into Zuoying's urban basin against coastal hills.",
            descriptionJA = "左営南側の高速鉄道高架が都市部へ合流する景観を、背後の山並みとともに俯瞰します。",
        ),
        Map3DScenicPreset(
            id = "tw-pingtung-viaduct",
            mapID = Map3DScenicMapID.TAIWAN,
            sortOrder = 30,
            latitude = 22.66888,
            longitude = 120.48613,
            distanceMeters = 260.0,
            bearingDegrees = 145.0,
            pitchDegrees = 36.0,
            suggestedTimeOfDay = Map3DScenicTimeOfDay.CLEAR_DAY,
            showsMinimapByDefault = false,
            titleKey = "scenic.preset.tw_pingtung_viaduct.title",
            descriptionKey = "scenic.preset.tw_pingtung_viaduct.description",
            category = Map3DScenicCategory.URBAN_ELEVATED,
            titleZH = "屏東高架站場與市鎮",
            titleEN = "Pingtung Elevated Station & Town",
            titleJA = "屏東高架駅と市街",
            descriptionZH = "貼近屏東高架站場與市鎮街廓，捕捉雙線高架月台交會與南國城鎮風貌。",
            descriptionEN = "Mid-range elevated view over Pingtung's viaduct station, framing double-track platforms above town rooftops.",
            descriptionJA = "屏東の高架駅と市街地を中景で捉え、複線高架ホームと南国の街並みを見渡します。",
        ),
        Map3DScenicPreset(
            id = "tw-chaozhou-depot",
            mapID = Map3DScenicMapID.TAIWAN,
            sortOrder = 40,
            latitude = 22.56984,
            longitude = 120.53806,
            distanceMeters = 450.0,
            bearingDegrees = 110.0,
            pitchDegrees = 42.0,
            suggestedTimeOfDay = Map3DScenicTimeOfDay.CLEAR_DAY,
            showsMinimapByDefault = false,
            titleKey = "scenic.preset.tw_chaozhou_depot.title",
            descriptionKey = "scenic.preset.tw_chaozhou_depot.description",
            category = Map3DScenicCategory.DEPOT_YARD,
            titleZH = "潮州車站與十二股車輛基地",
            titleEN = "Chaozhou Station & 12-Track Depot",
            titleJA = "潮州駅と12線車両基地",
            descriptionZH = "鳥瞰潮州站以北岔口與十二股並列車輛基地全貌，清晰展現進出庫與調度配線。",
            descriptionEN = "Overview spanning the Chaozhou turnout junction and its 12-track stabling yard, highlighting depot leads and switches.",
            descriptionJA = "潮州駅北側の分岐部と12線並列の車両基地全景を見渡し、出入庫配線を明瞭に捉えます。",
        ),
        Map3DScenicPreset(
            id = "tw-changhua-roundhouse",
            mapID = Map3DScenicMapID.TAIWAN,
            sortOrder = 50,
            latitude = 24.08580,
            longitude = 120.53840,
            distanceMeters = 220.0,
            bearingDegrees = 210.0,
            pitchDegrees = 42.0,
            suggestedTimeOfDay = Map3DScenicTimeOfDay.DUSK,
            showsMinimapByDefault = false,
            titleKey = "scenic.preset.tw_changhua_roundhouse.title",
            descriptionKey = "scenic.preset.tw_changhua_roundhouse.description",
            category = Map3DScenicCategory.HERITAGE_LANDMARK,
            titleZH = "彰化扇形車庫與轉車盤",
            titleEN = "Changhua Roundhouse & Turntable",
            titleJA = "彰化扇形庫と転車台",
            descriptionZH = "黃昏斜光映照彰化扇形車庫與放射狀轉車盤股道，呈現經典機務古蹟構圖。",
            descriptionEN = "Golden-hour view over Changhua's radial roundhouse bays and central turntable tracks.",
            descriptionJA = "夕暮れの斜光に映える彰化扇形庫と放射状の転車台線路を捉える歴史的名景です。",
        ),
        Map3DScenicPreset(
            id = "tw-pingxi-mountain",
            mapID = Map3DScenicMapID.TAIWAN,
            sortOrder = 60,
            latitude = 25.04111,
            longitude = 121.77514,
            distanceMeters = 380.0,
            bearingDegrees = 120.0,
            pitchDegrees = 44.0,
            suggestedTimeOfDay = Map3DScenicTimeOfDay.CLEAR_DAY,
            showsMinimapByDefault = false,
            titleKey = "scenic.preset.tw_pingxi_mountain.title",
            descriptionKey = "scenic.preset.tw_pingxi_mountain.description",
            category = Map3DScenicCategory.MOUNTAIN_VALLEY,
            titleZH = "平溪十分山線河谷",
            titleEN = "Pingxi Shifen Mountain Valley",
            titleJA = "平渓・十分渓谷山線",
            descriptionZH = "沿基隆河谷俯瞰平溪十分山線鐵道，單線軌道貼著山城屋簷與溪谷緩行。",
            descriptionEN = "Mountain-valley framing along the Pingxi single-track corridor winding past riverside rooftops in Shifen.",
            descriptionJA = "基隆河渓谷に沿って走る平渓・十分の単線山岳回廊と山間の家並みを俯瞰します。",
        ),
        // Hong Kong (1)
        Map3DScenicPreset(
            id = "hk-victoria-harbour",
            mapID = Map3DScenicMapID.HONG_KONG,
            sortOrder = 10,
            latitude = 22.30490,
            longitude = 114.16150,
            distanceMeters = 1100.0,
            bearingDegrees = 165.0,
            pitchDegrees = 38.0,
            suggestedTimeOfDay = Map3DScenicTimeOfDay.NIGHT,
            showsMinimapByDefault = true,
            titleKey = "scenic.preset.hk_victoria_harbour.title",
            descriptionKey = "scenic.preset.hk_victoria_harbour.description",
            category = Map3DScenicCategory.HARBOR_AND_SNOW,
            titleZH = "九龍與維多利亞港岸線",
            titleEN = "Kowloon & Victoria Harbour Shoreline",
            titleJA = "九龍・ビクトリア港沿岸",
            descriptionZH = "由九龍南望維多利亞港兩岸立體摩天樓與跨海軌道岸線，適合展現都會夜色全景。",
            descriptionEN = "Wide harbor panorama from Kowloon across Victoria Harbour's vertical skyline and cross-harbor rail shoreline.",
            descriptionJA = "九龍からビクトリア港両岸の高層ビル群と沿岸鉄道網を一望する夜景パノラマです。",
        ),
        // Kyushu & Yamaguchi (2)
        Map3DScenicPreset(
            id = "kyushu-hakata-corridor",
            mapID = Map3DScenicMapID.FUKUOKA,
            sortOrder = 10,
            latitude = 33.58970,
            longitude = 130.42070,
            distanceMeters = 540.0,
            bearingDegrees = 20.0,
            pitchDegrees = 40.0,
            suggestedTimeOfDay = Map3DScenicTimeOfDay.DUSK,
            showsMinimapByDefault = true,
            titleKey = "scenic.preset.kyushu_hakata_corridor.title",
            descriptionKey = "scenic.preset.kyushu_hakata_corridor.description",
            category = Map3DScenicCategory.HIGH_SPEED_RAIL,
            titleZH = "博多高速鐵道都會樞紐",
            titleEN = "Hakata High-Speed Rail Hub",
            titleJA = "博多高速鉄道ターミナル",
            descriptionZH = "俯瞰博多高速鐵道與都會幹線匯流廊道，黃昏暖光襯托九州玄關多層次股道。",
            descriptionEN = "Dusk overview of Hakata's high-speed and regional rail hub, framing multi-level tracks across the city center.",
            descriptionJA = "博多の高速鉄道と都市幹線が集う多層線路網を、夕暮れの光の中で見渡す俯瞰アングルです。",
        ),
        Map3DScenicPreset(
            id = "kyushu-kumamoto-station",
            mapID = Map3DScenicMapID.FUKUOKA,
            sortOrder = 20,
            latitude = 32.78990,
            longitude = 130.68850,
            distanceMeters = 150.0,
            bearingDegrees = 215.0,
            pitchDegrees = 35.0,
            suggestedTimeOfDay = Map3DScenicTimeOfDay.CLEAR_DAY,
            showsMinimapByDefault = false,
            titleKey = "scenic.preset.kyushu_kumamoto_station.title",
            descriptionKey = "scenic.preset.kyushu_kumamoto_station.description",
            category = Map3DScenicCategory.HERITAGE_LANDMARK,
            titleZH = "熊本站前與城下路面電車",
            titleEN = "Kumamoto Station & Castle Tramway",
            titleJA = "熊本駅前と城下路面電車",
            descriptionZH = "以近中景斜角欣賞熊本站房立面、月台停靠列車與站前城下路面電車街景。",
            descriptionEN = "Three-quarter front framing of Kumamoto Station, platform tracks, and streetcars along the castle-town avenue.",
            descriptionJA = "熊本駅舎正面とホームの列車、駅前の城下町を走る路面電車を斜め前方の近中景で捉えます。",
        ),
        // Kansai (2)
        Map3DScenicPreset(
            id = "kansai-osaka-umeda",
            mapID = Map3DScenicMapID.KANSAI,
            sortOrder = 10,
            latitude = 34.70190,
            longitude = 135.49590,
            distanceMeters = 520.0,
            bearingDegrees = 35.0,
            pitchDegrees = 42.0,
            suggestedTimeOfDay = Map3DScenicTimeOfDay.CLEAR_DAY,
            showsMinimapByDefault = true,
            titleKey = "scenic.preset.kansai_osaka_umeda.title",
            descriptionKey = "scenic.preset.kansai_osaka_umeda.description",
            category = Map3DScenicCategory.URBAN_ELEVATED,
            titleZH = "大阪梅田都會高架廊道",
            titleEN = "Osaka Umeda Elevated Corridor",
            titleJA = "大阪・梅田都市高架回廊",
            descriptionZH = "晴空鳥瞰大阪梅田多線高架與都會核心路網，適合搭配角落小地圖展現全景巡航。",
            descriptionEN = "Clear daylight overview of Osaka's Umeda elevated rail corridor and dense downtown network.",
            descriptionJA = "大阪・梅田の多線高架回廊と都心ネットワークを快晴の俯瞰アングルで一望します。",
        ),
        Map3DScenicPreset(
            id = "kansai-kyoto-toji",
            mapID = Map3DScenicMapID.KANSAI,
            sortOrder = 20,
            latitude = 34.97987,
            longitude = 135.74872,
            distanceMeters = 360.0,
            bearingDegrees = 195.0,
            pitchDegrees = 38.0,
            suggestedTimeOfDay = Map3DScenicTimeOfDay.DUSK,
            showsMinimapByDefault = false,
            titleKey = "scenic.preset.kansai_kyoto_toji.title",
            descriptionKey = "scenic.preset.kansai_kyoto_toji.description",
            category = Map3DScenicCategory.HERITAGE_LANDMARK,
            titleZH = "京都東寺五重塔鐵道走廊",
            titleEN = "Kyoto Toji Five-Story Pagoda Corridor",
            titleJA = "京都・東寺五重塔沿線",
            descriptionZH = "黃昏暖光下取景京都東寺五重塔與周邊東西向鐵道廊道，古剎剪影與現代軌道相映。",
            descriptionEN = "Warm sunset framing pairing Kyoto's five-storied pagoda at Toji with the adjacent east-west railway corridor.",
            descriptionJA = "夕陽に浮かぶ京都・東寺五重塔のシルエットと隣接する東西鉄道回廊を収める構図です。",
        ),
        // Rovaniemi (1)
        Map3DScenicPreset(
            id = "fi-rovaniemi-snowfield",
            mapID = Map3DScenicMapID.ROVANIEMI,
            sortOrder = 10,
            latitude = 66.49720,
            longitude = 25.70640,
            distanceMeters = 420.0,
            bearingDegrees = 45.0,
            pitchDegrees = 38.0,
            suggestedTimeOfDay = Map3DScenicTimeOfDay.CLEAR_DAY,
            showsMinimapByDefault = false,
            titleKey = "scenic.preset.fi_rovaniemi_snowfield.title",
            descriptionKey = "scenic.preset.fi_rovaniemi_snowfield.description",
            category = Map3DScenicCategory.HARBOR_AND_SNOW,
            titleZH = "羅瓦涅米極圈雪原與鐵橋",
            titleEN = "Rovaniemi Arctic Snowfield & Bridge",
            titleJA = "ロヴァニエミ北極圏雪原と鉄橋",
            descriptionZH = "北極圈拉普蘭雪白站場與跨河鐵橋全景，展現極地針葉林與遼闊單線鐵道風光。",
            descriptionEN = "Crisp Lapland overview of Rovaniemi's snow-covered yard, conifer forest, and river rail bridge near the Arctic Circle.",
            descriptionJA = "北極圏ラップランドの雪に覆われたロヴァニエミ駅構内と針葉樹林・鉄橋を一望します。",
        ),
    )

    private val byID: Map<String, Map3DScenicPreset> = all.associateBy { it.id }

    /** Shipped real-world map IDs covered by [all], in canonical order. */
    val coveredMapIDs: List<Map3DScenicMapID>
        get() {
            val covered = all.mapTo(hashSetOf()) { it.mapID }
            return Map3DScenicMapID.entries.filter { it in covered }
        }

    fun preset(id: String): Map3DScenicPreset? = byID[id]

    fun presets(
        mapID: Map3DScenicMapID,
        category: Map3DScenicCategory? = null,
        timeOfDay: Map3DScenicTimeOfDay? = null,
        minimapOnly: Boolean = false,
    ): List<Map3DScenicPreset> {
        val filtered = all.filter { preset ->
            preset.mapID == mapID &&
                (category == null || preset.category == category) &&
                (timeOfDay == null || preset.suggestedTimeOfDay == timeOfDay) &&
                (!minimapOnly || preset.showsMinimapByDefault)
        }
        return sorted(filtered, by = SortOrder.CANONICAL)
    }

    fun presetsForMapKey(
        mapKey: String,
        category: Map3DScenicCategory? = null,
        timeOfDay: Map3DScenicTimeOfDay? = null,
        minimapOnly: Boolean = false,
    ): List<Map3DScenicPreset> {
        val mapID = Map3DScenicMapID.fromMapKey(mapKey) ?: return emptyList()
        return presets(mapID = mapID, category = category, timeOfDay = timeOfDay, minimapOnly = minimapOnly)
    }

    fun presetsForOverseas(
        overseasMap: Map3DScenicOverseasMap,
        category: Map3DScenicCategory? = null,
        timeOfDay: Map3DScenicTimeOfDay? = null,
        minimapOnly: Boolean = false,
    ): List<Map3DScenicPreset> {
        val mapID = Map3DScenicMapID.fromOverseas(overseasMap) ?: return emptyList()
        return presets(mapID = mapID, category = category, timeOfDay = timeOfDay, minimapOnly = minimapOnly)
    }

    /**
     * Pure-rule mirror of iOS `presets(for world:category:withinWorldBoundsOnly:)`:
     * prioritizes presets whose coordinates fall inside the active world's bounds
     * (or restricts strictly to them when [withinWorldBoundsOnly] is true).
     */
    fun presetsForDetectedMap(
        mapID: Map3DScenicMapID?,
        category: Map3DScenicCategory? = null,
        withinBounds: (Map3DScenicPreset) -> Boolean,
        withinWorldBoundsOnly: Boolean = false,
    ): List<Map3DScenicPreset> {
        if (mapID == null) return emptyList()
        val matching = presets(mapID = mapID, category = category)
        val onMap = matching.filter(withinBounds)
        if (withinWorldBoundsOnly) return onMap
        val offMap = matching.filterNot(withinBounds)
        return onMap + offMap
    }

    fun presetsInCategory(category: Map3DScenicCategory): List<Map3DScenicPreset> =
        sorted(all.filter { it.category == category }, by = SortOrder.CANONICAL)

    /** Deterministically sorts [presets] with total tie-breaking ending on `id`. */
    fun sorted(
        presets: List<Map3DScenicPreset>,
        by: SortOrder = SortOrder.CANONICAL,
    ): List<Map3DScenicPreset> = presets.sortedWith { lhs, rhs ->
        when (by) {
            SortOrder.CANONICAL -> canonicalCompare(lhs, rhs)
            SortOrder.IDENTIFIER -> lhs.id.compareTo(rhs.id)
            SortOrder.DISTANCE_ASCENDING -> {
                val ld = lhs.clampedCameraPose.distanceMeters
                val rd = rhs.clampedCameraPose.distanceMeters
                if (ld != rd) ld.compareTo(rd) else canonicalCompare(lhs, rhs)
            }
            SortOrder.LATITUDE_DESCENDING -> {
                if (lhs.latitude != rhs.latitude) {
                    rhs.latitude.compareTo(lhs.latitude)
                } else if (lhs.longitude != rhs.longitude) {
                    lhs.longitude.compareTo(rhs.longitude)
                } else {
                    lhs.id.compareTo(rhs.id)
                }
            }
            SortOrder.CATEGORY -> {
                if (lhs.category.sortOrder != rhs.category.sortOrder) {
                    lhs.category.sortOrder.compareTo(rhs.category.sortOrder)
                } else {
                    canonicalCompare(lhs, rhs)
                }
            }
        }
    }

    fun clampedPose(
        distanceMeters: Double,
        bearingDegrees: Double,
        pitchDegrees: Double,
    ): Map3DScenicCameraPose = Map3DScenicCameraPose.clamped(distanceMeters, bearingDegrees, pitchDegrees)

    fun clampedPreset(preset: Map3DScenicPreset): Map3DScenicPreset = preset.clamped()

    fun clampedCamera(
        preset: Map3DScenicPreset,
        target: Map3DScenicPoint,
        viewportWidth: Float = 390f,
        viewportHeight: Float = 844f,
        minimumEyeClearance: Float = Map3DScenicCameraPose.SKYLINE_CLEARANCE_METERS,
        ground: ((x: Float, z: Float) -> Float)? = null,
    ): Map3DScenicCamera = preset.camera(
        lookingAt = target,
        viewportWidth = viewportWidth,
        viewportHeight = viewportHeight,
        minimumEyeClearance = minimumEyeClearance,
        ground = ground,
    )

    private fun canonicalCompare(lhs: Map3DScenicPreset, rhs: Map3DScenicPreset): Int {
        if (lhs.mapID.sortOrder != rhs.mapID.sortOrder) {
            return lhs.mapID.sortOrder.compareTo(rhs.mapID.sortOrder)
        }
        if (lhs.sortOrder != rhs.sortOrder) {
            return lhs.sortOrder.compareTo(rhs.sortOrder)
        }
        return lhs.id.compareTo(rhs.id)
    }
}
