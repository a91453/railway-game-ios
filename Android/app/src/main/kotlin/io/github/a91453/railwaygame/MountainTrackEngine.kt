package io.github.a91453.railwaygame

import java.math.BigInteger

/*
 * Decision 2159 (iOS decision 515): the rules of mountain track steeper than
 * 40 in 1000, up to 70 in 1000, on which only mountain trains run and no
 * faster than the grade allows. A 1:1 port of GameCore's
 * `Railway/MountainTrack.swift`.
 *
 * Pure values, whole numbers only: GameCore stays the one authority for a
 * world's track and lines; nothing in the app reads this yet. Change iOS
 * first: the tests lock the Swift source.
 */

/** What `MountainTrackEngine` reads of a track edge (`TrackEdge.mountain`). */
internal data class MountainTrkEdge(
    val id: Long,
    val mountain: Boolean = false,
)

/** What `MountainTrackEngine` reads of a line's driven journey (`LineJourney`). */
internal data class MountainTrkJourney(
    /** Edge of the journey's starting position when `onEdge`. */
    val startEdge: Long?,
    /** Edges traversed across every leg of the journey, in order. */
    val legEdges: List<Long>,
)

/** Key identifying one service and direction on a line (`service` 0 = line's own; `direction` INNER for non-ring). */
internal data class MountainTrkJourneyKey(
    val service: Int,
    val direction: EmptyRunPlatRingDirection = EmptyRunPlatRingDirection.INNER,
)

/** What `MountainTrackEngine` reads of a service line (`ServiceLine`). */
internal data class MountainTrkLine(
    val id: Long,
    val isRing: Boolean = false,
    val serviceCount: Int = 1,
    val journeys: Map<MountainTrkJourneyKey, MountainTrkJourney> = emptyMap(),
)

/** Snapshot of edges and lines read by [MountainTrackEngine.lineRunsOnMountainTrack]. */
internal data class MountainTrkWorld(
    val edges: List<MountainTrkEdge> = emptyList(),
    val lines: List<MountainTrkLine> = emptyList(),
) {
    private val edgesById: Map<Long, MountainTrkEdge> = edges.associateBy { it.id }
    private val linesById: Map<Long, MountainTrkLine> = lines.associateBy { it.id }

    fun edge(id: Long): MountainTrkEdge? = edgesById[id]

    fun line(id: Long): MountainTrkLine? = linesById[id]
}

/** The rules of mountain track (`MountainTrack`, decision 515). */
internal object MountainTrackEngine {
    /**
     * The speed a grade of nothing would allow, in km/h, from which each
     * thousandth of grade takes 1 km/h (`MountainTrack.levelSpeed`).
     */
    const val LEVEL_SPEED: Long = 85L

    /**
     * The speed limit, in km/h, on mountain track whose steepest grade is
     * [grade], up or down (`MountainTrack.speed(grade:)`).
     */
    fun speed(grade: TrackProfileGrade): Long {
        val riseMag = kotlin.math.abs(grade.rise).toULong()
        val runMag = grade.run.toULong()
        // Check 64-bit unsigned overflow of rise.magnitude * 1_000, matching Swift.
        if (riseMag > ULong.MAX_VALUE / 1_000uL) return CurveSpeedLimitEngine.LOWEST
        val permille = (BigInteger.valueOf(riseMag.toLong()).multiply(BigInteger.valueOf(1_000L))
            .add(BigInteger.valueOf(runMag.toLong() - 1L)))
            .divide(BigInteger.valueOf(runMag.toLong()))
        if (permille >= BigInteger.valueOf(LEVEL_SPEED)) return CurveSpeedLimitEngine.LOWEST
        val raw = LEVEL_SPEED - permille.longValueExact()
        return maxOf(CurveSpeedLimitEngine.LOWEST, raw / CurveSpeedLimitEngine.STEP * CurveSpeedLimitEngine.STEP)
    }

    /** The steepest grade anywhere on [geometry], matching `TrackGeometry.steepestGrade`. */
    fun steepestGrade(geometry: TrackClearanceGeometry): TrackProfileGrade {
        val rise = geometry.endHeight - geometry.startHeight
        if (rise == 0L) return TrackProfileGrade.LEVEL
        val steady = 2L * geometry.length - geometry.profile.startTransition - geometry.profile.endTransition
        return TrackProfileGrade(2L * rise, steady)
    }

    /**
     * The speed limits along an edge of [geometry] shaped by [curve]: its
     * curve limits and, on mountain track, its grade's limit over the whole of
     * it, merged (`MountainTrack.speedLimits(of:curve:mountain:)`).
     */
    fun speedLimits(
        geometry: TrackClearanceGeometry,
        curve: CurveSpeedCurve,
        mountain: Boolean,
    ): List<TrackSpeedLimit> {
        val start = CurveSpeedPlanPoint(geometry.points.first().x, geometry.points.first().y)
        val end = CurveSpeedPlanPoint(geometry.points.last().x, geometry.points.last().y)
        val curves = CurveSpeedLimitEngine.limits(start, end, curve, geometry.length)
        if (!mountain || geometry.length <= 0L) return curves
        val climb = TrackSpeedLimit(
            start = 0L,
            end = geometry.length,
            speed = speed(steepestGrade(geometry)),
        )
        return CurveSpeedLimitEngine.merged(curves + climb, within = geometry.length)
    }

    /**
     * Whether [line] runs on mountain track (`GameWorld.runsOnMountainTrack(_:)`):
     * one of its services' journeys (each way round a ring) starts on, runs
     * along or stops on a mountain edge.
     */
    fun runsOnMountainTrack(world: MountainTrkWorld, line: MountainTrkLine): Boolean {
        if (world.edges.none { it.mountain }) return false
        fun isMountain(edgeId: Long): Boolean = world.edge(edgeId)?.mountain == true
        val directions = if (line.isRing) {
            listOf(EmptyRunPlatRingDirection.INNER, EmptyRunPlatRingDirection.OUTER)
        } else {
            listOf(EmptyRunPlatRingDirection.INNER)
        }
        for (service in 0 until line.serviceCount) {
            for (direction in directions) {
                val journey = line.journeys[MountainTrkJourneyKey(service, direction)] ?: continue
                if (journey.startEdge != null && isMountain(journey.startEdge)) return true
                if (journey.legEdges.any(::isMountain)) return true
            }
        }
        return false
    }

    /**
     * Whether line [id] runs on mountain track (`GameWorld.lineRunsOnMountainTrack(_:)`),
     * `false` for a line the world does not have.
     */
    fun lineRunsOnMountainTrack(world: MountainTrkWorld, id: Long): Boolean =
        world.line(id)?.let { runsOnMountainTrack(world, it) } ?: false
}
