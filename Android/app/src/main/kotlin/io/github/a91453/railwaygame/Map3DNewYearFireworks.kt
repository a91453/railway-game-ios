package io.github.a91453.railwaygame

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/*
 * Decision 2014, beside iOS's decision 2013: the New Year fireworks over the 3D
 * map's real landmarks. When they go up, where, and where every spark is at each
 * moment.
 *
 * Plain Kotlin with no state, no random number and nothing saved: the same
 * moment, places and eye give the same sparks, bit for bit. It is a picture
 * only; no rule of the game reads it. Nothing here draws or plays a sound.
 */

/** What is on. */
internal enum class FireworkMode {
    OFF,

    /** A shell or two now and then, near the camera, on the days round the New Year. */
    SURPRISE,

    /** The New Year show: two to four shells every ten seconds or so. */
    GALA,
}

/** What decides, beside the device's clock, whether there are any. */
internal data class FireworkConditions(
    /** The player's "Festive decorations" switch (iOS `WinterEvent.decorationsKey`). */
    val festiveDecorationsEnabled: Boolean,
    /** The system's Reduce Motion: none at all, as with the sleigh. */
    val reduceMotion: Boolean,
    /** Whether the map's sky is dark ([Map3DNewYearFireworks.isNight]). */
    val isNight: Boolean,
    /** Whether a photo is being taken with the night sky chosen for it. */
    val photoNight: Boolean = false,
    /** The world's clock ([WorldFrame.seconds]); `null` without a world. */
    val gameSeconds: Long? = null,
)

/** How a shell opens. */
internal enum class FireworkPattern(
    /** How far the sparks fly out, metres. */
    val reach: Double,
    /** How fast the air stops them, a second. */
    val drag: Double,
    /** The speed they fall at in the end, m/s. */
    val fall: Double,
    val lifeMillis: Long,
) {
    /** A round ball. */
    PEONY(62.0, 2.6, 5.0, 2_400L),

    /** Golden branches that hang and come down slowly, each with its tail. */
    WILLOW(52.0, 2.0, 9.0, 4_200L),

    /** Two rings, one in the other, tilted their own ways. */
    RING(58.0, 2.6, 5.0, 2_200L),

    /** Taipei 101's own: jets from the tower's sides, floor by floor upwards, falling like water. */
    TOWER_CASCADE(38.0, 1.8, 16.0, 3_400L),
}

/** The colours a spark may have, sRGB. */
internal enum class FireworkColour(val rgb: Int) {
    GOLD(0xFFC95C),
    RED(0xFF5A4F),
    GREEN(0x6BE38A),
    BLUE(0x5AA8FF),
    VIOLET(0xB98CFF),
    PINK(0xFF8FC0),
    ICE(0xBFE8FF),

    // Decision 2223: the opening's own, beside its gold, red and blue.
    CREAM(0xFFE2A6),
    ORANGE(0xF06A2A),
    ;

    val red: Float get() = (rgb shr 16 and 0xFF) / 255f
    val green: Float get() = (rgb shr 8 and 0xFF) / 255f
    val blue: Float get() = (rgb and 0xFF) / 255f
}

/** A place on the Earth, degrees. */
internal data class FireworkPlace(val latitude: Double, val longitude: Double)

/** One place's fireworks: on [map], from [places] in turn, in [colours]. */
internal enum class FireworkShow(
    val map: CameraMapRegion,
    val places: List<FireworkPlace>,
    val colours: List<FireworkColour>,
    /** The axis of the tower that has jets on its sides; `null` for every show but Taipei 101's. */
    val tower: FireworkPlace? = null,
) {
    /**
     * The jets stand on the drawn tower's own axis (decision 1899: its spire is
     * 25.7 m east and 30.8 m south of the model's origin, as OpenStreetMap's).
     * The launch point itself is some 45 m north-west of it.
     */
    TAIPEI_101(
        CameraMapRegion.TAIWAN, listOf(FireworkPlace(25.03396, 121.56447)), TAIWAN_COLOURS,
        tower = FireworkPlace(25.033668, 121.564810),
    ),
    DADAOCHENG(CameraMapRegion.TAIWAN, listOf(FireworkPlace(25.0568, 121.5078)), TAIWAN_COLOURS),
    TAMSUI_RIVER_MOUTH(CameraMapRegion.TAIWAN, listOf(FireworkPlace(25.1825, 121.4105)), TAIWAN_COLOURS),
    KAOHSIUNG_HARBOUR(CameraMapRegion.TAIWAN, listOf(FireworkPlace(22.6175, 120.2815)), TAIWAN_COLOURS),
    KAOHSIUNG_DREAM_MALL(CameraMapRegion.TAIWAN, listOf(FireworkPlace(22.5951, 120.3069)), TAIWAN_COLOURS),
    KAOHSIUNG_EDA(CameraMapRegion.TAIWAN, listOf(FireworkPlace(22.7301, 120.4063)), TAIWAN_COLOURS),
    TAICHUNG_THEATRE(CameraMapRegion.TAIWAN, listOf(FireworkPlace(24.1631, 120.6403)), TAIWAN_COLOURS),
    TAICHUNG_CENTRAL_PARK(CameraMapRegion.TAIWAN, listOf(FireworkPlace(24.1866, 120.6540)), TAIWAN_COLOURS),
    TAINAN_YONGHUA(CameraMapRegion.TAIWAN, listOf(FireworkPlace(22.9917, 120.1849)), TAIWAN_COLOURS),
    /** Two piers on Sun Moon Lake, one show: they answer each other. */
    SUN_MOON_LAKE(
        CameraMapRegion.TAIWAN, listOf(FireworkPlace(23.8647, 120.9136), FireworkPlace(23.8482, 120.9317)),
        TAIWAN_COLOURS,
    ),
    HUALIEN_COAST(CameraMapRegion.TAIWAN, listOf(FireworkPlace(23.9739, 121.6175)), TAIWAN_COLOURS),

    /** Two barges, one show: they answer each other. */
    VICTORIA_HARBOUR(
        CameraMapRegion.HONG_KONG, listOf(FireworkPlace(22.2895, 114.1685), FireworkPlace(22.2885, 114.1810)),
        HONG_KONG_COLOURS,
    ),
    LANTAU_PENNYS_BAY(CameraMapRegion.HONG_KONG, listOf(FireworkPlace(22.3130, 114.0413)), HONG_KONG_COLOURS),
    KOBE_PORT(CameraMapRegion.KANSAI, listOf(FireworkPlace(34.6795, 135.1885)), JAPAN_COLOURS),
    TEMPOZAN(CameraMapRegion.KANSAI, listOf(FireworkPlace(34.6545, 135.4280)), JAPAN_COLOURS),
    OSAKA_SAKURAJIMA(CameraMapRegion.KANSAI, listOf(FireworkPlace(34.6654, 135.4323)), JAPAN_COLOURS),
    KYOTO_TOWER_SOUTH(CameraMapRegion.KANSAI, listOf(FireworkPlace(34.9858, 135.7590)), JAPAN_COLOURS),
    MOMOCHIHAMA(CameraMapRegion.KYUSHU, listOf(FireworkPlace(33.5960, 130.3515)), JAPAN_COLOURS),
    KANMON_STRAIT(CameraMapRegion.KYUSHU, listOf(FireworkPlace(33.9540, 130.9610)), JAPAN_COLOURS),
    NAGASAKI_PORT(CameraMapRegion.KYUSHU, listOf(FireworkPlace(32.7425, 129.8685)), JAPAN_COLOURS),
    HUIS_TEN_BOSCH(CameraMapRegion.KYUSHU, listOf(FireworkPlace(33.0863, 129.7875)), JAPAN_COLOURS),
    KEMIJOKI(CameraMapRegion.ROVANIEMI, listOf(FireworkPlace(66.5018, 25.7365)), ROVANIEMI_COLOURS),
    ARCTIC_CIRCLE(CameraMapRegion.ROVANIEMI, listOf(FireworkPlace(66.5436, 25.8472)), ROVANIEMI_COLOURS),
}

private val TAIWAN_COLOURS = listOf(FireworkColour.RED, FireworkColour.GOLD, FireworkColour.GREEN, FireworkColour.VIOLET)
private val HONG_KONG_COLOURS = listOf(FireworkColour.GOLD, FireworkColour.RED, FireworkColour.VIOLET, FireworkColour.BLUE)
private val JAPAN_COLOURS = listOf(FireworkColour.RED, FireworkColour.BLUE, FireworkColour.GOLD, FireworkColour.PINK)
private val ROVANIEMI_COLOURS = listOf(FireworkColour.ICE, FireworkColour.GREEN, FireworkColour.VIOLET, FireworkColour.GOLD)

/** A point of the scene, metres: x east, y up, z south. */
internal data class FireworkPoint(val x: Double, val y: Double, val z: Double) {
    fun distanceTo(other: FireworkPoint): Double {
        val east = x - other.x
        val up = y - other.y
        val south = z - other.z
        return sqrt(east * east + up * up + south * south)
    }
}

/** A show set in the scene: its launch points and its tower's foot, on the ground. */
internal class FireworkStage(val show: FireworkShow, val points: List<FireworkPoint>, val tower: FireworkPoint?) {
    /** The middle of its sky: how far off the show is, is measured to here. */
    val centre = if (points.isEmpty()) {
        val base = tower ?: FireworkPoint(0.0, 0.0, 0.0)
        FireworkPoint(
            base.x,
            base.y + (Map3DNewYearFireworks.LOWEST_BLOOM + Map3DNewYearFireworks.HIGHEST_BLOOM) / 2,
            base.z,
        )
    } else {
        FireworkPoint(
            points.sumOf { it.x } / points.size,
            points.sumOf { it.y } / points.size + (Map3DNewYearFireworks.LOWEST_BLOOM + Map3DNewYearFireworks.HIGHEST_BLOOM) / 2,
            points.sumOf { it.z } / points.size,
        )
    }
}

/** One shell, from its launch to its last spark. */
internal data class FireworkShell(
    /** `null` for one of an opening celebration ([FireworkCelebration]). */
    val show: FireworkShow?,
    /** Which salvo it is of, and which shell of that salvo. */
    val salvo: Long,
    val index: Int,
    val pattern: FireworkPattern,
    val launchMillis: Long,
    val bloomMillis: Long,
    /** The ground it goes up from; for the tower's jets, the tower's foot. */
    val foot: FireworkPoint,
    /** Where it opens; for the tower's jets, the middle of them. */
    val bloom: FireworkPoint,
    val first: FireworkColour,
    val second: FireworkColour,
    val seed: Long,
    /** How large it is beside its [pattern]'s own size: how far it flies, and falls. */
    val scale: Double = 1.0,
) {
    val endMillis: Long get() = bloomMillis + pattern.lifeMillis
}

/**
 * Decision 2223, iOS's `Map3DOpeningShow` (decision 2173): the opening's
 * fireworks, ten seconds over the place the camera looked at as they began, by
 * day too. The flowers are the New Year's, drawn the same way; which go up, where
 * and in what colours is written here, so every show is the same one.
 */
internal class FireworkCelebration(
    /** When it began, by the device's clock. */
    val beganMillis: Long,
    /** The ground it goes up from. */
    val base: FireworkPoint,
    /** How large it is: the farther the camera, the larger, so it fills the same share of the picture. */
    val scale: Double,
) {
    val shells: List<FireworkShell> = ROWS.mapIndexed { index, row ->
        val launch = beganMillis + row.waits
        val foot = FireworkPoint(base.x + row.east * scale, base.y, base.z + row.south * scale)
        FireworkShell(
            show = null, salvo = beganMillis, index = index, pattern = row.pattern,
            launchMillis = launch, bloomMillis = launch + row.climbs,
            foot = foot, bloom = foot.copy(y = foot.y + row.height * scale),
            first = row.first, second = row.second, seed = Map3DNewYearFireworks.mix(SEED + index),
            scale = row.radius / row.pattern.reach * scale,
        )
    }

    /** Whether every spark is out at [epochMillis]; so it is when the clock was put back to before it began. */
    fun isOver(epochMillis: Long): Boolean = epochMillis - beganMillis !in 0 until MILLIS

    /** The shells in the air at [epochMillis]. */
    fun shellsAt(epochMillis: Long): List<FireworkShell> =
        if (isOver(epochMillis)) emptyList() else shells.filter { epochMillis >= it.launchMillis && epochMillis < it.endMillis }

    private class Row(
        val pattern: FireworkPattern, val waits: Long, val climbs: Long,
        val east: Double, val south: Double, val height: Double,
        val first: FireworkColour, val second: FireworkColour,
    ) {
        val radius: Double get() = min(height * 0.5, 115.0) * if (pattern == FireworkPattern.WILLOW) 0.85 else 1.0
    }

    companion object {
        /** How long it lasts: the last spark is out by then. */
        const val MILLIS = 10_000L

        /** The most of its shells in the air at once: each has that share of a frame's sparks. */
        const val MOST_SHELLS = 6

        /** The camera's distance at which it is its own size, and the smallest it is, metres and times. */
        const val OWN_SIZE_DISTANCE = 1_000.0
        const val LEAST_SCALE = 0.15

        /** Seen from beside a train, nearer than the first of these, it goes up this far ahead, this large. */
        const val CLOSE_BY = 220.0
        const val AHEAD = 450.0
        const val AHEAD_SCALE = 0.55

        /** How bright it is by day; at night 1. */
        const val DAY_LIGHT = 0.9

        private const val SEED = 0x2173L

        /**
         * What goes up: when and how long it climbs, where from the middle and how
         * high (metres at its own size), and its colours. The second willow is a
         * tenth of a second before iOS's: a willow hangs longer here, and it too
         * is out by the end.
         */
        private val ROWS = listOf(
            Row(FireworkPattern.PEONY, 0, 1_000, 0.0, 0.0, 200.0, FireworkColour.GOLD, FireworkColour.RED),
            Row(FireworkPattern.RING, 900, 1_000, -80.0, 20.0, 170.0, FireworkColour.RED, FireworkColour.CREAM),
            Row(FireworkPattern.PEONY, 1_600, 1_000, 85.0, -15.0, 185.0, FireworkColour.BLUE, FireworkColour.CREAM),
            Row(FireworkPattern.RING, 2_500, 1_000, 15.0, 40.0, 235.0, FireworkColour.GOLD, FireworkColour.RED),
            Row(FireworkPattern.PEONY, 3_100, 1_000, -95.0, -25.0, 210.0, FireworkColour.RED, FireworkColour.GOLD),
            Row(FireworkPattern.WILLOW, 3_800, 1_100, 60.0, 25.0, 250.0, FireworkColour.GOLD, FireworkColour.GOLD),
            Row(FireworkPattern.PEONY, 4_600, 1_000, -20.0, -40.0, 165.0, FireworkColour.ORANGE, FireworkColour.BLUE),
            Row(FireworkPattern.WILLOW, 4_700, 1_100, -65.0, 10.0, 240.0, FireworkColour.GOLD, FireworkColour.GOLD),
            // The last three together.
            Row(FireworkPattern.PEONY, 6_400, 900, -90.0, 0.0, 190.0, FireworkColour.RED, FireworkColour.GOLD),
            Row(FireworkPattern.PEONY, 6_600, 900, 90.0, 0.0, 190.0, FireworkColour.BLUE, FireworkColour.CREAM),
            Row(FireworkPattern.PEONY, 6_700, 900, 0.0, 0.0, 245.0, FireworkColour.GOLD, FireworkColour.CREAM),
        )

        /**
         * One that begins at [epochMillis] where a camera at [eye] looks, at
         * [target]. [ground] is the height at a scene point, NaN where it is not
         * known, and [fallbackGround] stands in for it.
         */
        fun beginning(
            epochMillis: Long, eye: FireworkPoint, target: FireworkPoint, fallbackGround: Double, ground: (Double, Double) -> Double,
        ): FireworkCelebration {
            val east = target.x - eye.x
            val south = target.z - eye.z
            val reach = sqrt(east * east + south * south)
            val distance = target.distanceTo(eye)
            // Nearly level and close by, as when following a train: ahead.
            val isAhead = distance < CLOSE_BY && reach > abs(eye.y - target.y)
            val x = if (isAhead) eye.x + east * (AHEAD / reach) else target.x
            val z = if (isAhead) eye.z + south * (AHEAD / reach) else target.z
            val height = ground(x, z)
            return FireworkCelebration(
                epochMillis, FireworkPoint(x, if (height.isFinite()) height else fallbackGround, z),
                if (isAhead) AHEAD_SCALE else max(distance / OWN_SIZE_DISTANCE, LEAST_SCALE),
            )
        }
    }
}

/** The far, soft boom of a shell: the light comes first, the sound [delaySeconds] after it. */
internal data class FireworkBoomCue(
    /** From the bloom ([bloomMillis]) to when the sound reaches the camera. */
    val delaySeconds: Double,
    /** 0 to 1, before the player's own volume. */
    val gain: Float,
    /** When the shell opened, by the clock given: a caller late by some frames takes that off the delay. */
    val bloomMillis: Long,
)

internal object Map3DNewYearFireworks {
    // region When

    /** The show, by the device's clock: from this hour on 31 December to the end of 1 January. */
    const val GALA_HOUR = 18

    /** The show by the world's own clock: from this hour on its 31 December to that one on its 1 January. */
    const val GAME_GALA_FROM_HOUR = 20
    const val GAME_GALA_TO_HOUR = 2

    /** The surprises' first day in December and last in January. */
    const val FIRST_DAY = 26
    const val LAST_DAY = 6

    /** How much of the lamps are lit ([WorldFrame.lighting3d]'s fourth number) once the map draws its full night. */
    const val NIGHT_LIGHTS = 0.6f

    fun isNight(lights: Float): Boolean = lights >= NIGHT_LIGHTS

    /** From this much of the lamps lit on, the sky begins to be dark ([darkness]). */
    private const val DARK_FROM = 0.35f

    /** What is on at [epochMillis] by the calendar of [zone]. By day, with Reduce Motion or switched off: nothing. */
    fun mode(epochMillis: Long, zone: ZoneId, conditions: FireworkConditions): FireworkMode {
        if (!conditions.festiveDecorationsEnabled || conditions.reduceMotion) return FireworkMode.OFF
        if (!conditions.isNight && !conditions.photoNight) return FireworkMode.OFF
        if (conditions.gameSeconds?.let(::isGameNewYear) == true) return FireworkMode.GALA
        val local = Instant.ofEpochMilli(epochMillis).atZone(zone)
        val day = local.dayOfMonth
        return when (local.monthValue) {
            12 -> when {
                day == 31 && local.hour >= GALA_HOUR -> FireworkMode.GALA
                day >= FIRST_DAY -> FireworkMode.SURPRISE
                else -> FireworkMode.OFF
            }
            1 -> when {
                day == 1 -> FireworkMode.GALA
                day <= LAST_DAY -> FireworkMode.SURPRISE
                else -> FireworkMode.OFF
            }
            else -> FireworkMode.OFF
        }
    }

    /**
     * Decision 2419: how long before midnight the sky is left empty, and how long
     * after it the finale lasts.
     */
    const val QUIET_MILLIS = 10_000L
    const val FINALE_MILLIS = 60_000L

    /**
     * Decision 2419: the moment the new year begins by the clock of [zone], for
     * an [epochMillis] near enough to it that the quiet before it or the finale
     * after it matters; `null` otherwise. By the device's clock alone: a night of
     * the world's goes by in moments, so its New Year has no count.
     */
    fun newYear(epochMillis: Long, zone: ZoneId): Long? {
        val day = Instant.ofEpochMilli(epochMillis).atZone(zone).toLocalDate()
        val year = when {
            day.monthValue == 12 && day.dayOfMonth == 31 -> day.year + 1
            day.dayOfYear == 1 -> day.year
            else -> return null
        }
        val begins = LocalDate.of(year, 1, 1).atStartOfDay(zone).toInstant().toEpochMilli()
        return begins.takeIf { epochMillis - it in -NEAR_NEW_YEAR..FINALE_MILLIS + NEAR_NEW_YEAR }
    }

    private const val NEAR_NEW_YEAR = 60_000L

    private fun isGameNewYear(gameSeconds: Long): Boolean {
        val date = GameHolidayCalendar.dateOfDay(Math.floorDiv(gameSeconds, DAY_SECONDS))
        val hour = Math.floorMod(gameSeconds, DAY_SECONDS) / 3_600L
        return (date.month == 12 && date.day == 31 && hour >= GAME_GALA_FROM_HOUR) ||
            (date.month == 1 && date.day == 1 && hour < GAME_GALA_TO_HOUR)
    }

    // endregion
    // region Where

    /** The heights over the ground a shell opens at, metres. */
    const val LOWEST_BLOOM = 120.0
    const val HIGHEST_BLOOM = 260.0

    /** The heights of the tower's lowest and highest jets, metres. */
    const val LOWEST_JET = 180.0
    const val HIGHEST_JET = 510.0

    /**
     * The camera sees no fireworks farther off than this, metres (decision 2419:
     * across a whole city, twice as far as before); a surprise comes no farther
     * off than the other.
     */
    const val DRAW_RANGE = 12_000.0
    const val SURPRISE_RANGE = 4_500.0

    /**
     * The shows of the map [region], set in the scene by [frame]. [ground] is
     * the height at a scene point, NaN where it is not known, and
     * [fallbackGround] stands in for it. To be asked again when any of them
     * changes, not every frame. Empty for a map with no place on the Earth.
     */
    fun stages(
        region: CameraMapRegion, frame: SceneGeoFrame?, fallbackGround: Double, ground: (Double, Double) -> Double,
    ): List<FireworkStage> {
        if (frame == null) return emptyList()
        fun set(place: FireworkPlace): FireworkPoint {
            val x = frame.sceneX(place.longitude)
            val z = frame.sceneZ(place.latitude)
            val height = ground(x, z)
            return FireworkPoint(x, if (height.isFinite()) height else fallbackGround, z)
        }
        return FireworkShow.entries.filter { it.map == region }
            .map { show -> FireworkStage(show, show.places.map(::set), show.tower?.let(::set)) }
    }

    /** The shows that play for a camera at [eye]: every one in sight in the gala, else only the nearest, if near enough. */
    fun playing(mode: FireworkMode, stages: List<FireworkStage>, eye: FireworkPoint): List<FireworkStage> = when (mode) {
        FireworkMode.OFF -> emptyList()
        FireworkMode.GALA -> stages.filter { it.centre.distanceTo(eye) <= DRAW_RANGE }
        FireworkMode.SURPRISE -> stages.filter { it.centre.distanceTo(eye) <= SURPRISE_RANGE }
            .minByOrNull { it.centre.distanceTo(eye) }.let(::listOfNotNull)
    }

    // endregion
    // region The salvos

    /**
     * A salvo of the gala begins every 10 s, up to a second early or late: 8 to
     * 12 s apart. A surprise every 52.5 s, up to 3.75 s off: 45 to 60 s apart.
     */
    const val GALA_EVERY = 10_000L
    const val GALA_DRIFT = 1_000L
    const val SURPRISE_EVERY = 52_500L
    const val SURPRISE_DRIFT = 3_750L

    /** From a shell's launch to its bloom. The tower's jets have none. */
    const val RISE_MILLIS = 1_500L

    /** How many shells a salvo of the gala has at most. */
    const val MOST_SHELLS = 4

    /** The gala's rhythm: when each shell of a salvo goes up, in ms from its beginning. */
    enum class Beat(vararg val launches: Long) {
        /** All at once. The first, so that it falls on midnight in every zone a whole or half hour off UTC. */
        CLIMAX(0L, 120L, 240L, 360L),

        /** Golden willows only, and the longest quiet after them. */
        BREATH(0L, 500L),

        /** One alone, then its answer. */
        OVERTURE(0L, 1_900L),

        /** Left, right, left. */
        STAGGER(0L, 700L, 1_400L),
    }

    /** The beat of the gala's salvo [salvo], counted from the epoch. */
    fun beat(salvo: Long): Beat = Beat.entries[Math.floorMod(salvo, Beat.entries.size.toLong()).toInt()]

    /** When salvo [salvo] of [show] begins, by the device's clock. */
    fun salvoStart(mode: FireworkMode, show: FireworkShow, salvo: Long): Long {
        val drift = drift(mode)
        return salvo * every(mode) - drift + Math.floorMod(hash(show, salvo, 0, DRIFT), 2 * drift + 1)
    }

    /** The shells of salvo [salvo] at [stage], in the order they go up. */
    fun salvo(mode: FireworkMode, stage: FireworkStage, salvo: Long): List<FireworkShell> {
        if (stage.points.isEmpty() && stage.tower == null) return emptyList()
        val show = stage.show
        val beat = beat(salvo)
        val launches = when (mode) {
            FireworkMode.OFF -> return emptyList()
            FireworkMode.GALA -> beat.launches
            FireworkMode.SURPRISE -> SURPRISE_LAUNCHES.copyOf(1 + Math.floorMod(hash(show, salvo, 0, COUNT), 2L).toInt())
        }
        val start = salvoStart(mode, show, salvo)
        return launches.mapIndexed { index, after ->
            val launch = start + after + if (index == 0) 0L else Math.floorMod(hash(show, salvo, index, LATE), LATEST + 1)
            val slot = Math.floorMod(hash(show, salvo, index, COLOUR), show.colours.size.toLong()).toInt()
            val first = show.colours[slot]
            val second = show.colours[(slot + 1) % show.colours.size]
            val seed = hash(show, salvo, index, SEED)
            if (index == 0 && stage.tower != null) {
                val middle = stage.tower.copy(y = stage.tower.y + (LOWEST_JET + HIGHEST_JET) / 2)
                return@mapIndexed FireworkShell(
                    show, salvo, index, FireworkPattern.TOWER_CASCADE, launch, launch, stage.tower, middle, first, second, seed,
                )
            }
            val pattern = when {
                mode == FireworkMode.GALA && beat == Beat.BREATH -> FireworkPattern.WILLOW
                else -> AERIAL[Math.floorMod(hash(show, salvo, index, PATTERN), AERIAL.size.toLong()).toInt()]
            }
            // Left and right of the salvo's own line in turn, the later ones farther out; clear of a tower.
            val from = stage.tower ?: stage.points[index % stage.points.size]
            val line = 2 * PI * unit(hash(show, salvo, 0, LINE)) + if (index % 2 == 0) 0.0 else PI
            val out = (if (stage.tower != null) TOWER_CLEAR else SPREAD) + SPREAD * (index / 2) + SPREAD / 2 * unit(hash(show, salvo, index, OUT))
            val foot = FireworkPoint(from.x + out * StrictMath.cos(line), from.y, from.z + out * StrictMath.sin(line))
            val height = LOWEST_BLOOM + (HIGHEST_BLOOM - LOWEST_BLOOM) * unit(hash(show, salvo, index, HEIGHT))
            FireworkShell(
                show, salvo, index, pattern, launch, launch + RISE_MILLIS, foot, foot.copy(y = foot.y + height),
                if (pattern == FireworkPattern.WILLOW) FireworkColour.GOLD else first, second, seed,
            )
        }
    }

    /**
     * The shells in the air at [epochMillis] over [stage]. [newYear] is what
     * [newYear] gives for the moment: `null` away from midnight.
     */
    fun shells(mode: FireworkMode, stage: FireworkStage, epochMillis: Long, newYear: Long? = null): List<FireworkShell> =
        shellsBetween(mode, stage, epochMillis, epochMillis, newYear)
            .filter { epochMillis >= it.launchMillis && epochMillis < it.endMillis }

    /**
     * Every shell of a salvo that may be on at some moment from [from] to
     * [until]. A salvo is over within 8 s, before the clock comes to the next
     * one's number, so none before [from]'s own is still on.
     */
    private fun shellsBetween(mode: FireworkMode, stage: FireworkStage, from: Long, until: Long, newYear: Long? = null): List<FireworkShell> {
        if (mode == FireworkMode.OFF) return emptyList()
        val every = every(mode)
        val salvos = (Math.floorDiv(from, every)..Math.floorDiv(until + drift(mode), every))
            .flatMap { salvo(mode, stage, it) }
        if (mode != FireworkMode.GALA || newYear == null) return salvos
        // None of them still up in the year's last seconds, nor before the finale is over.
        return salvos.filter { it.endMillis <= newYear - QUIET_MILLIS || it.launchMillis >= newYear + FINALE_MILLIS } +
            finale(stage, newYear, from, until)
    }

    /**
     * Decision 2419, iOS's rounds: one every 1.25 s from midnight on, the last so
     * that all is dark again as the finale ends. Two shells each; the first of
     * every fourteenth a great willow high over the others (three in the first
     * round), and at Taipei 101 one of every fourth the tower's own jets.
     */
    const val FINALE_EVERY = 1_250L
    const val FINALE_ROUNDS = 44
    const val CROWN_EVERY = 14
    private const val CASCADE_EVERY = 4

    /** The shares of a frame's sparks the finale's shells in the air take at most: a great willow two, any other one. */
    const val FINALE_SHARES = 10

    /** How much larger than another a great willow is, and the height it opens at, metres. */
    const val CROWN_SCALE = 2.6
    const val CROWN_HEIGHT = 340.0
    const val CROWN_HEIGHT_TOWER = 600.0

    /** The finale's salvos are numbered from here: no other's number, for the boom each shell gives once. */
    private const val FINALE_SALVO = -1_000L

    /** The finale's shells at [stage] that may be on at some moment from [from] to [until]. */
    fun finale(stage: FireworkStage, newYear: Long, from: Long = newYear, until: Long = newYear + FINALE_MILLIS): List<FireworkShell> {
        if (stage.points.isEmpty() && stage.tower == null) return emptyList()
        val show = stage.show
        // None is on for longer than a great willow.
        val longest = RISE_MILLIS + FireworkPattern.WILLOW.lifeMillis + LATEST
        val firstRound = Math.floorDiv(from - newYear - longest, FINALE_EVERY).coerceAtLeast(0L).toInt()
        val lastRound = Math.floorDiv(until - newYear, FINALE_EVERY).coerceAtMost(FINALE_ROUNDS - 1L).toInt()
        return (firstRound..lastRound).flatMap { round ->
            val salvo = FINALE_SALVO + round
            val hasCrown = round % CROWN_EVERY == 0
            (0 until if (round == 0) 3 else 2).map { index ->
                val launch = newYear + round * FINALE_EVERY +
                    if (round == 0) 0L else Math.floorMod(hash(show, salvo, index, LATE), LATEST + 1)
                val slot = Math.floorMod(hash(show, salvo, index, COLOUR), show.colours.size.toLong()).toInt()
                val first = show.colours[slot]
                val second = show.colours[(slot + 1) % show.colours.size]
                val seed = hash(show, salvo, index, SEED)
                if (stage.tower != null && round % CASCADE_EVERY == 0 && index == (if (hasCrown) 1 else 0)) {
                    val middle = stage.tower.copy(y = stage.tower.y + (LOWEST_JET + HIGHEST_JET) / 2)
                    return@map FireworkShell(
                        show, salvo, index, FireworkPattern.TOWER_CASCADE, launch, launch, stage.tower, middle, first, second, seed,
                    )
                }
                val isCrown = hasCrown && index == 0
                // From each of its points in turn, left and right of the round's own line; clear of a tower.
                val place = stage.tower ?: stage.points[(round + index) % stage.points.size]
                val line = 2 * PI * unit(hash(show, salvo, 0, LINE)) + if (index % 2 == 0) 0.0 else PI
                val out = when {
                    !isCrown -> (if (stage.tower != null) TOWER_CLEAR else SPREAD) + 2 * SPREAD * unit(hash(show, salvo, index, OUT))
                    stage.tower != null -> TOWER_CLEAR
                    else -> 0.0
                }
                val foot = FireworkPoint(place.x + out * StrictMath.cos(line), place.y, place.z + out * StrictMath.sin(line))
                val height = when {
                    !isCrown -> LOWEST_BLOOM + 20 + (HIGHEST_BLOOM - LOWEST_BLOOM) * unit(hash(show, salvo, index, HEIGHT))
                    stage.tower != null -> CROWN_HEIGHT_TOWER
                    else -> CROWN_HEIGHT
                }
                FireworkShell(
                    show, salvo, index,
                    when {
                        isCrown -> FireworkPattern.WILLOW
                        unit(hash(show, salvo, index, PATTERN)) < 0.65 -> FireworkPattern.PEONY
                        else -> FireworkPattern.RING
                    },
                    launch, launch + RISE_MILLIS, foot, foot.copy(y = foot.y + height),
                    if (isCrown) FireworkColour.GOLD else first, second, seed, if (isCrown) CROWN_SCALE else 1.0,
                )
            }
        }
    }

    private fun every(mode: FireworkMode): Long = if (mode == FireworkMode.GALA) GALA_EVERY else SURPRISE_EVERY
    private fun drift(mode: FireworkMode): Long = if (mode == FireworkMode.GALA) GALA_DRIFT else SURPRISE_DRIFT

    // endregion
    // region The sparks

    /** The most sparks drawn at once, and on [Map3DRideTier.LIGHT]. */
    const val MOST_SPARKS = 768
    const val MOST_SPARKS_LIGHT = 384

    /** Floats a spark takes: x, y, z, its size (scene metres), then red, green, blue (sRGB) and how bright, 0 to 1. */
    const val SPARK_FLOATS = 8

    /** A spark's size close by, metres; and at the least against its distance, about a pixel and a half on a phone. */
    const val SPARK_SIZE = 2.4
    const val SPARK_SIZE_FAR = 0.0011

    /** [tier] is `null` while the camera follows nothing. */
    fun mostSparks(tier: Map3DRideTier?): Int = if (tier == Map3DRideTier.LIGHT) MOST_SPARKS_LIGHT else MOST_SPARKS

    /**
     * Writes every spark a camera at [eye] sees at [epochMillis] into [into],
     * [SPARK_FLOATS] each, and gives how many. Never more than [mostSparks] or
     * than [into] holds: each shell has its share, which only a show coming into
     * sight changes, so none loses sparks as another one opens. Decision 2419: a
     * show farther off than [NEAR_RANGE] has a quarter of a nearer one's, and
     * [newYear] is what [newYear] gives for the moment.
     */
    fun write(
        mode: FireworkMode, stages: List<FireworkStage>, eye: FireworkPoint, epochMillis: Long,
        tier: Map3DRideTier?, into: FloatArray, newYear: Long? = null,
    ): Int {
        val playing = playing(mode, stages, eye)
        if (playing.isEmpty()) return 0
        val isFinale = mode == FireworkMode.GALA && newYear != null && epochMillis - newYear in 0 until FINALE_MILLIS
        fun weight(stage: FireworkStage) = if (stage.centre.distanceTo(eye) <= NEAR_RANGE) 4 else 1
        val whole = playing.sumOf(::weight) * if (isFinale) FINALE_SHARES else MOST_SHELLS
        val sparks = Sparks(into)
        for (stage in playing) {
            val share = min(MOST_SPARKS / MOST_SHELLS, min(mostSparks(tier), into.size / SPARK_FLOATS) * weight(stage) / whole)
            for (shell in shells(mode, stage, epochMillis, newYear)) {
                draw(shell, epochMillis, eye, if (isFinale && shell.scale > 1) 2 * share else share, sparks)
            }
        }
        return sparks.count
    }

    /** Decision 2419: a show farther off than this has fewer sparks when a nearer one plays too, metres. */
    const val NEAR_RANGE = 6_000.0

    /**
     * [write] for an opening's celebration (decision 2223). [lights] is how much of
     * the lamps are lit: by day the sparks are a little dimmer.
     */
    fun writeCelebration(
        celebration: FireworkCelebration, eye: FireworkPoint, epochMillis: Long, lights: Float,
        tier: Map3DRideTier?, into: FloatArray,
    ): Int {
        val share = min(mostSparks(tier), into.size / SPARK_FLOATS) / FireworkCelebration.MOST_SHELLS
        val sparks = Sparks(into, FireworkCelebration.DAY_LIGHT + (1 - FireworkCelebration.DAY_LIGHT) * darkness(lights), celebration.scale)
        for (shell in celebration.shellsAt(epochMillis)) draw(shell, epochMillis, eye, share, sparks)
        return sparks.count
    }

    /** 0 while the map's sky is light, 1 once it is dark, as iOS's (`Map3DNewYearFireworks.darkness`). */
    fun darkness(lights: Float): Double {
        // `!`: a light that is not known is day's.
        if (!(lights > DARK_FROM)) return 0.0
        val way = ((lights.toDouble() - DARK_FROM) / (NIGHT_LIGHTS - DARK_FROM)).coerceIn(0.0, 1.0)
        return way * way * (3 - 2 * way)
    }

    private fun draw(shell: FireworkShell, epochMillis: Long, eye: FireworkPoint, share: Int, sparks: Sparks) {
        sparks.size = max(SPARK_SIZE * sparks.scale, shell.bloom.distanceTo(eye) * SPARK_SIZE_FAR)
        val age = (epochMillis - shell.bloomMillis) / 1_000.0
        when {
            age < 0.0 -> rise(shell, age + shell.riseSeconds, share, sparks)
            shell.pattern == FireworkPattern.PEONY -> peony(shell, age, share, sparks)
            shell.pattern == FireworkPattern.WILLOW -> willow(shell, age, share, sparks)
            shell.pattern == FireworkPattern.RING -> ring(shell, age, share, sparks)
            else -> cascade(shell, age, share, sparks)
        }
    }

    private val FireworkShell.riseSeconds: Double get() = (bloomMillis - launchMillis) / 1_000.0

    private class Sparks(
        private val into: FloatArray,
        /** How bright they all are, and how large beside [SPARK_SIZE]. */
        private val shown: Double = 1.0,
        val scale: Double = 1.0,
    ) {
        var count = 0
            private set
        var size = SPARK_SIZE

        fun add(x: Double, y: Double, z: Double, colour: FireworkColour, light: Double) {
            val at = count * SPARK_FLOATS
            into[at] = x.toFloat(); into[at + 1] = y.toFloat(); into[at + 2] = z.toFloat(); into[at + 3] = size.toFloat()
            into[at + 4] = colour.red; into[at + 5] = colour.green; into[at + 6] = colour.blue; into[at + 7] = (light * shown).toFloat()
            count += 1
        }
    }

    /** How far out a spark [age] seconds old is, of its whole reach: the air has it stopped in the end. */
    private fun outAt(pattern: FireworkPattern, age: Double): Double = 1 - StrictMath.exp(-pattern.drag * age)

    /** How far it has fallen by then, metres: slowly at first, then at [FireworkPattern.fall]. */
    private fun fallenAt(pattern: FireworkPattern, age: Double): Double =
        pattern.fall * (age - outAt(pattern, age) / pattern.drag)

    /** Full for the first half of its life, then going out. It only ever dims: nothing flickers. */
    private fun lightAt(pattern: FireworkPattern, age: Double): Double {
        val left = ((1 - age * 1_000 / pattern.lifeMillis) / 0.5).coerceIn(0.0, 1.0)
        return left * left
    }

    /** The shell on its way up, slowing: a short tail of gold. */
    private fun rise(shell: FireworkShell, age: Double, share: Int, sparks: Sparks) {
        for (step in 0 until min(RISE_TAIL, share)) {
            val then = age - step / 25.0
            if (then < 0.0) return
            val left = 1 - then / shell.riseSeconds
            val y = shell.foot.y + (shell.bloom.y - shell.foot.y) * (1 - left * left)
            sparks.add(shell.foot.x, y, shell.foot.z, FireworkColour.GOLD, 0.7 * (1 - step.toDouble() / RISE_TAIL))
        }
    }

    private fun peony(shell: FireworkShell, age: Double, share: Int, sparks: Sparks) {
        val pattern = shell.pattern
        val out = pattern.reach * shell.scale * outAt(pattern, age)
        val fallen = fallenAt(pattern, age) * shell.scale
        val light = lightAt(pattern, age)
        val turn = Turn(2 * PI * unit(shell.seed))
        for (spark in 0 until share) {
            val up = 1 - (2 * spark + 1.0) / share
            val flat = sqrt(1 - up * up)
            // Not a perfect ball: each flies 85 to 100 % of the way.
            val far = out * (0.85 + 0.15 * unit(mix(shell.seed + spark)))
            val east = flat * turn.cos(GOLDEN_COS[spark], GOLDEN_SIN[spark])
            val south = flat * turn.sin(GOLDEN_COS[spark], GOLDEN_SIN[spark])
            sparks.add(
                shell.bloom.x + far * east, shell.bloom.y + far * up - fallen, shell.bloom.z + far * south,
                if (spark % 4 == 3) shell.second else shell.first, light,
            )
        }
    }

    private fun willow(shell: FireworkShell, age: Double, share: Int, sparks: Sparks) {
        val pattern = shell.pattern
        val branches = share / WILLOW_TAIL
        val turn = Turn(2 * PI * unit(shell.seed))
        val light = lightAt(pattern, age)
        for (step in 0 until WILLOW_TAIL) {
            val then = age - step * 4 / 25.0
            if (then < 0.0) return
            val out = pattern.reach * shell.scale * outAt(pattern, then)
            val fallen = fallenAt(pattern, then) * shell.scale
            for (branch in 0 until branches) {
                // The upper two thirds of a ball: the branches go up and out, and hang.
                val up = 1 - 4.0 / 3 * (branch + 0.5) / branches
                val flat = sqrt(1 - up * up)
                val east = flat * turn.cos(GOLDEN_COS[branch], GOLDEN_SIN[branch])
                val south = flat * turn.sin(GOLDEN_COS[branch], GOLDEN_SIN[branch])
                sparks.add(
                    shell.bloom.x + out * east, shell.bloom.y + out * up - fallen, shell.bloom.z + out * south,
                    shell.first, light * (1 - 0.22 * step),
                )
            }
        }
    }

    private fun ring(shell: FireworkShell, age: Double, share: Int, sparks: Sparks) {
        val pattern = shell.pattern
        val fallen = fallenAt(pattern, age) * shell.scale
        val light = lightAt(pattern, age)
        val outer = share * 5 / 8
        for (circle in 0..1) {
            val number = if (circle == 0) outer else share - outer
            val out = pattern.reach * shell.scale * (if (circle == 0) 1.0 else 0.55) * outAt(pattern, age)
            val seed = mix(shell.seed + circle)
            val turn = Turn(2 * PI * unit(seed))
            // Tilted 20° to 70° from lying flat, so it is a ring from anywhere on the ground.
            val tilt = Turn(PI / 180 * (20 + 50 * unit(mix(seed))))
            for (spark in 0 until number) {
                val about = Turn(2 * PI * spark / number)
                val along = about.sin * tilt.cos
                sparks.add(
                    shell.bloom.x + out * turn.cos(about.cos, along),
                    shell.bloom.y + out * about.sin * tilt.sin - fallen,
                    shell.bloom.z + out * turn.sin(about.cos, along),
                    if (circle == 0) shell.first else shell.second, light,
                )
            }
        }
    }

    private fun cascade(shell: FireworkShell, age: Double, share: Int, sparks: Sparks) {
        val pattern = shell.pattern
        val turn = Turn(2 * PI * unit(shell.seed))
        val light = lightAt(pattern, age)
        for (jet in 0 until JETS) {
            // From the lowest up, the last one alight 0.7 s after the first.
            val then = age - jet / 10.0
            if (then < 0.0) return
            val height = LOWEST_JET + (HIGHEST_JET - LOWEST_JET) * jet / (JETS - 1)
            val out = towerRadius(height) + pattern.reach * outAt(pattern, then)
            val y = shell.foot.y + height - fallenAt(pattern, then)
            for (spark in jet until share step JETS) {
                // Even round the tower for each jet by itself, and each a little on from the one below.
                val about = spark / JETS + jet
                val far = out * (0.9 + 0.1 * unit(mix(shell.seed + spark)))
                sparks.add(
                    shell.bloom.x + far * turn.cos(GOLDEN_COS[about], GOLDEN_SIN[about]), y,
                    shell.bloom.z + far * turn.sin(GOLDEN_COS[about], GOLDEN_SIN[about]),
                    if (jet % 2 == 0) shell.first else shell.second, light,
                )
            }
        }
    }

    /** How far out the jets stand at [height]: outside the eight sections up to 390 m, then in to the spire. */
    private fun towerRadius(height: Double): Double = 36 - 30 * ((height - 390) / (HIGHEST_JET - 390)).coerceIn(0.0, 1.0)

    /** A turn about one axis. */
    private class Turn(angle: Double) {
        val cos = StrictMath.cos(angle)
        val sin = StrictMath.sin(angle)
        fun cos(x: Double, y: Double): Double = x * cos - y * sin
        fun sin(x: Double, y: Double): Double = x * sin + y * cos
    }

    // endregion
    // region The sound

    const val SPEED_OF_SOUND = 343.0

    /** No boom is heard from farther off than this, metres. */
    const val BOOM_RANGE = 2_500.0

    /** How loud it is close by, and at what distance half as loud, metres. */
    const val BOOM_GAIN = 0.6
    const val BOOM_HALF = 400.0

    /** A caller that has not asked for longer than this has been away: what opened meanwhile is not made up for. */
    const val BOOM_MEMORY = 1_000L

    /**
     * The booms of the shells that opened after [afterMillis] and by
     * [untilMillis], near enough to [eye] to be heard: asked each frame from the
     * last one's moment to this one's, each is given once. [newYear] as in [shells].
     */
    fun booms(
        mode: FireworkMode, stages: List<FireworkStage>, eye: FireworkPoint, afterMillis: Long, untilMillis: Long, newYear: Long? = null,
    ): List<FireworkBoomCue> {
        val after = max(afterMillis, untilMillis - BOOM_MEMORY)
        return playing(mode, stages, eye)
            .flatMap { shellsBetween(mode, it, after, untilMillis, newYear) }
            .filter { it.bloomMillis > after && it.bloomMillis <= untilMillis }
            .mapNotNull { shell ->
                val metres = shell.bloom.distanceTo(eye)
                if (metres > BOOM_RANGE) return@mapNotNull null
                FireworkBoomCue(metres / SPEED_OF_SOUND, (BOOM_GAIN * BOOM_HALF / (BOOM_HALF + metres)).toFloat(), shell.bloomMillis)
            }
            .sortedBy { it.bloomMillis + it.delaySeconds * 1_000 }
    }

    // endregion
    // region The dice that always fall the same

    /** SplitMix64's last step (Steele, Lea and Flood 2014; public domain). */
    fun mix(value: Long): Long {
        var z = value + -0x61c8864680b583ebL
        z = (z xor (z ushr 30)) * -0x40a7b892e31b1a47L
        z = (z xor (z ushr 27)) * -0x6b2fb644ecceee15L
        return z xor (z ushr 31)
    }

    private fun hash(show: FireworkShow, salvo: Long, index: Int, what: Int): Long =
        mix(mix(mix(show.name.hashCode().toLong()) + salvo) + index * 16L + what)

    /** 0 up to, not with, 1. */
    private fun unit(hash: Long): Double = (hash ushr 11) * (1.0 / (1L shl 53))

    // What [hash] is asked for.
    private const val DRIFT = 0
    private const val COUNT = 1
    private const val LATE = 2
    private const val COLOUR = 3
    private const val SEED = 4
    private const val PATTERN = 5
    private const val LINE = 6
    private const val OUT = 7
    private const val HEIGHT = 8

    // endregion

    private const val DAY_SECONDS = 86_400L

    /** The most a shell after the first is late, ms. */
    private const val LATEST = 150L
    private const val RISE_TAIL = 8
    private const val WILLOW_TAIL = 4
    private const val JETS = 8

    /** How far from its point a shell goes up, metres, and from the tower's axis: no bloom touches the tower. */
    private const val SPREAD = 40.0
    private const val TOWER_CLEAR = 140.0

    private val SURPRISE_LAUNCHES = longArrayOf(0L, 900L)
    private val AERIAL = arrayOf(FireworkPattern.PEONY, FireworkPattern.PEONY, FireworkPattern.RING, FireworkPattern.WILLOW)

    /** The golden angle's turns, one a spark: even over a ball for any number of them. */
    private val GOLDEN_COS = DoubleArray(MOST_SPARKS / MOST_SHELLS) { StrictMath.cos(it * GOLDEN_ANGLE) }
    private val GOLDEN_SIN = DoubleArray(MOST_SPARKS / MOST_SHELLS) { StrictMath.sin(it * GOLDEN_ANGLE) }
    private const val GOLDEN_ANGLE = 2.399963229728653
}
