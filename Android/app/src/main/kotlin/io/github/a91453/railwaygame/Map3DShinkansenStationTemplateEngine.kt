package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ShinkansenPartTag.CANOPY_COLUMN
import io.github.a91453.railwaygame.ShinkansenPartTag.CANOPY_LIGHT
import io.github.a91453.railwaygame.ShinkansenPartTag.CANOPY_ROOF
import io.github.a91453.railwaygame.ShinkansenPartTag.CATENARY_BEAM
import io.github.a91453.railwaygame.ShinkansenPartTag.CATENARY_MAST
import io.github.a91453.railwaygame.ShinkansenPartTag.CONCOURSE
import io.github.a91453.railwaygame.ShinkansenPartTag.CONCOURSE_BAND
import io.github.a91453.railwaygame.ShinkansenPartTag.CONCOURSE_WINDOW
import io.github.a91453.railwaygame.ShinkansenPartTag.CONTACT_WIRE
import io.github.a91453.railwaygame.ShinkansenPartTag.NAME_BOARD
import io.github.a91453.railwaygame.ShinkansenPartTag.NAME_BOARD_BAND
import io.github.a91453.railwaygame.ShinkansenPartTag.PLATFORM_FENCE
import io.github.a91453.railwaygame.ShinkansenPartTag.PLATFORM_SLAB
import io.github.a91453.railwaygame.ShinkansenPartTag.RAIL
import io.github.a91453.railwaygame.ShinkansenPartTag.SOUND_BARRIER
import io.github.a91453.railwaygame.ShinkansenPartTag.TICKET_GATE
import io.github.a91453.railwaygame.ShinkansenPartTag.TRACK_SLAB
import io.github.a91453.railwaygame.ShinkansenPartTag.TUNNEL_ABUTMENT
import io.github.a91453.railwaygame.ShinkansenPartTag.TUNNEL_HILLSIDE
import io.github.a91453.railwaygame.ShinkansenPartTag.TUNNEL_PORTAL_LINTEL
import io.github.a91453.railwaygame.ShinkansenPartTag.TUNNEL_PORTAL_PILLAR
import io.github.a91453.railwaygame.ShinkansenPartTag.VIADUCT_DECK
import io.github.a91453.railwaygame.ShinkansenPartTag.VIADUCT_GIRDER
import io.github.a91453.railwaygame.ShinkansenPartTag.VIADUCT_PIER
import io.github.a91453.railwaygame.ShinkansenPartTag.WARNING_STRIP
import io.github.a91453.railwaygame.ShinkansenPlatformKind.ISLAND
import io.github.a91453.railwaygame.ShinkansenPlatformKind.SIDE
import io.github.a91453.railwaygame.ShinkansenTrackRole.PASS_THROUGH
import io.github.a91453.railwaygame.ShinkansenTrackRole.STOPPING
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.sign
import kotlin.math.truncate

/*
 * Decision 2078: the Android copy of iOS's decision 1482
 * (Sources/GamePresentation/Map3DShinkansenStationGeometryBuilder.swift): the
 * track layout, the heights and the boxes of a [ShinkansenStationTemplateEntry],
 * and the checks on them. No randomness, no rendering, no state: the same entry
 * gives the same boxes every time, to the last bit of every number as on iOS, so
 * each sum is written in Swift's order. Types, fields and functions have their
 * Swift names. Nothing draws the boxes yet, on iOS or here.
 */

/**
 * Which version of a station: the near one, or the far one that keeps only the
 * viaduct, the roofs' outline, the concourse, the sound barriers and a tunnel's
 * hillside.
 */
internal enum class ShinkansenLOD(val rawValue: String) {
    NEAR("near"),
    FAR("far"),
}

/** What a box is part of. */
internal enum class ShinkansenPartTag(val rawValue: String) {
    VIADUCT_DECK("viaductDeck"),
    VIADUCT_GIRDER("viaductGirder"),
    VIADUCT_PIER("viaductPier"),
    SOUND_BARRIER("soundBarrier"),
    TRACK_SLAB("trackSlab"),
    RAIL("rail"),
    CONTACT_WIRE("contactWire"),
    CATENARY_MAST("catenaryMast"),
    CATENARY_BEAM("catenaryBeam"),
    PLATFORM_SLAB("platformSlab"),
    WARNING_STRIP("warningStrip"),
    PLATFORM_FENCE("platformFence"),
    CANOPY_ROOF("canopyRoof"),
    CANOPY_COLUMN("canopyColumn"),
    CANOPY_LIGHT("canopyLight"),
    CONCOURSE("concourse"),
    CONCOURSE_WINDOW("concourseWindow"),
    CONCOURSE_BAND("concourseBand"),
    TICKET_GATE("ticketGate"),
    NAME_BOARD("nameBoard"),
    NAME_BOARD_BAND("nameBoardBand"),
    TUNNEL_ABUTMENT("tunnelAbutment"),
    TUNNEL_PORTAL_PILLAR("tunnelPortalPillar"),
    TUNNEL_PORTAL_LINTEL("tunnelPortalLintel"),
    TUNNEL_HILLSIDE("tunnelHillside"),
    ;

    /** Whether the part belongs to a tunnel portal. */
    val isTunnelPortal: Boolean
        get() = when (this) {
            TUNNEL_ABUTMENT, TUNNEL_PORTAL_PILLAR, TUNNEL_PORTAL_LINTEL, TUNNEL_HILLSIDE -> true
            else -> false
        }
}

// Swift's `min` and `max`. Kotlin's answer differently about NaN and about -0.0
// beside 0.0; these two choose as Swift does.
private fun lesser(x: Double, y: Double): Double = if (y < x) y else x

private fun greater(x: Double, y: Double): Double = if (y >= x) y else x

/** Swift's `Sequence.min()`, or 0 for an empty list. */
private fun least(values: List<Double>): Double = values.reduceOrNull { result, value -> if (value < result) value else result } ?: 0.0

/** Swift's `Sequence.max()`, or 0 for an empty list. */
private fun most(values: List<Double>): Double = values.reduceOrNull { result, value -> if (result < value) value else result } ?: 0.0

/**
 * Every multiple of [spacing] from the middle out, as far as [limit] either way.
 * A negative or endless reach is refused; Swift stops the program there.
 */
private fun multiples(limit: Double, spacing: Double): List<Double> {
    val reach = floor(limit / spacing)
    require(reach >= 0 && reach <= Int.MAX_VALUE) { "nothing fits: $limit m at every $spacing m" }
    return (-reach.toInt()..reach.toInt()).map { it.toDouble() * spacing }
}

/**
 * One axis-aligned box: its middle and size in metres in the station's space, its
 * ARGB colour, whether it glows at night, and which version it was built for.
 */
internal data class ShinkansenBoxPrimitive(
    val partTag: ShinkansenPartTag,
    val centerX: Double,
    val centerY: Double,
    val centerZ: Double,
    val sizeX: Double,
    val sizeY: Double,
    val sizeZ: Double,
    val colorHex: UInt,
    val emissiveNight: Boolean,
    val lod: ShinkansenLOD,
) {
    val minX: Double get() = centerX - sizeX / 2
    val maxX: Double get() = centerX + sizeX / 2
    val minY: Double get() = centerY - sizeY / 2
    val maxY: Double get() = centerY + sizeY / 2
    val minZ: Double get() = centerZ - sizeZ / 2
    val maxZ: Double get() = centerZ + sizeZ / 2

    /** The low side on [axis] (0 x, 1 y, 2 z). */
    fun minimum(axis: Int): Double = when (axis) {
        0 -> minX
        1 -> minY
        else -> minZ
    }

    /** The high side on [axis] (0 x, 1 y, 2 z). */
    fun maximum(axis: Int): Double = when (axis) {
        0 -> maxX
        1 -> maxY
        else -> maxZ
    }

    /** Whether the two boxes share a volume deeper than [margin] on every axis. */
    fun intersects(other: ShinkansenBoxPrimitive, margin: Double = 1e-6): Boolean {
        for (axis in 0 until 3) {
            if (lesser(maximum(axis), other.maximum(axis)) - greater(minimum(axis), other.minimum(axis)) <= margin) return false
        }
        return true
    }

    companion object {
        /** A box drawn with flat faces: 6 faces of 2 triangles, 4 corners each. */
        const val TRIANGLES_PER_BOX = 12
        const val VERTICES_PER_BOX = 24
    }
}

/** A box count of one part. */
internal data class ShinkansenPartCount(val tag: ShinkansenPartTag, val count: Int)

/**
 * Two boxes whose faces of the same direction lie closer than the minimum offset
 * and overlap: they would flicker (Z-fighting). [toString] reads as Swift prints it.
 */
internal data class ShinkansenCoplanarConflict(
    val firstIndex: Int,
    val secondIndex: Int,
    val firstTag: ShinkansenPartTag,
    val secondTag: ShinkansenPartTag,
    /** 0 x, 1 y, 2 z. */
    val axis: Int,
    /** Whether the faces look towards +axis. */
    val positiveFace: Boolean,
    val offset: Double,
) {
    override fun toString() = "ShinkansenCoplanarConflict(firstIndex: $firstIndex, secondIndex: $secondIndex, " +
        "firstTag: GamePresentation.ShinkansenPartTag.${firstTag.rawValue}, " +
        "secondTag: GamePresentation.ShinkansenPartTag.${secondTag.rawValue}, " +
        "axis: $axis, positiveFace: $positiveFace, offset: ${swiftDescription(offset)})"
}

// Track layout

internal enum class ShinkansenTrackRole(val rawValue: String) {
    STOPPING("stopping"),
    PASS_THROUGH("passThrough"),
}

internal enum class ShinkansenPlatformKind(val rawValue: String) {
    SIDE("side"),
    ISLAND("island"),
}

/**
 * Where each track and platform lies across the station (y, metres), from a
 * topology and its dimensions. Tracks are numbered from −y.
 */
internal data class ShinkansenTrackLayout(val tracks: List<Track>, val platforms: List<Platform>) {
    data class Track(val index: Int, val centerY: Double, val role: ShinkansenTrackRole)

    data class Platform(
        val index: Int,
        val kind: ShinkansenPlatformKind,
        val minY: Double,
        val maxY: Double,
        val servedTrackIndices: List<Int>,
    ) {
        val width: Double get() = maxY - minY
        val centerY: Double get() = (minY + maxY) / 2

        /** How far [toTrackAt] lies outside the platform (0 inside it). */
        fun distance(toTrackAt: Double): Double {
            if (toTrackAt < minY) return minY - toTrackAt
            if (toTrackAt > maxY) return toTrackAt - maxY
            return 0.0
        }

        /** The platform edge facing a track at [facing]. */
        fun edgeY(facing: Double): Double = if (facing < centerY) minY else maxY
    }

    val trackCenterYs: List<Double> get() = tracks.map { it.centerY }
    val stoppingTrackCount: Int get() = tracks.count { it.role == STOPPING }
    val passThroughTrackCount: Int get() = tracks.count { it.role == PASS_THROUGH }

    /** For each stopping track, from −y, the distance from its centre to the edge of the platform that serves it. */
    fun stoppingEdgeClearances(): List<Double> = tracks.filter { it.role == STOPPING }.mapNotNull { track ->
        platforms.firstOrNull { track.index in it.servedTrackIndices }?.distance(toTrackAt = track.centerY)
    }

    /**
     * What is wrong with the layout against [dimensions]: a track inside the
     * structure gauge of a platform, a stopping track whose platform edge is not
     * 1.70…1.75 m away (too close or a gap), a through track beside a platform,
     * tracks closer than 4.30 m. Empty when sound.
     */
    fun clearanceProblems(dimensions: ShinkansenStationDimensions): List<String> {
        val tolerance = 1e-9
        val lowerBound = ShinkansenStationDimensions.STRUCTURE_GAUGE_HALF_WIDTH_RANGE.start
        val upperBound = ShinkansenStationDimensions.STRUCTURE_GAUGE_HALF_WIDTH_RANGE.endInclusive
        val minimumSpacing = ShinkansenStationDimensions.MINIMUM_TRACK_CENTER_SPACING
        val found = mutableListOf<String>()
        fun text(value: Double) = swiftDescription(value)
        for (track in tracks) {
            val served = platforms.filter { track.index in it.servedTrackIndices }
            for (platform in platforms) {
                val distance = platform.distance(toTrackAt = track.centerY)
                if (distance < lowerBound - tolerance) {
                    found += "track ${track.index} is ${text(distance)} m from platform ${platform.index}, inside the structure gauge"
                }
            }
            when (track.role) {
                STOPPING -> {
                    if (served.size != 1) found += "stopping track ${track.index} is served by ${served.size} platforms"
                    for (platform in served) {
                        val distance = platform.distance(toTrackAt = track.centerY)
                        if (distance < lowerBound - tolerance || distance > upperBound + tolerance) {
                            found += "stopping track ${track.index} is ${text(distance)} m from its platform edge, not 1.70…1.75"
                        }
                    }
                }
                PASS_THROUGH -> {
                    if (served.isNotEmpty()) found += "through track ${track.index} has a platform"
                    for (platform in platforms) {
                        if (platform.distance(toTrackAt = track.centerY) <= upperBound + tolerance) {
                            found += "through track ${track.index} runs along platform ${platform.index}"
                        }
                    }
                }
            }
        }
        for ((first, second) in tracks.zipWithNext()) {
            val gap = second.centerY - first.centerY
            if (gap < minimumSpacing - tolerance) {
                found += "tracks ${first.index} and ${second.index} are ${text(gap)} m apart, below 4.30"
            }
        }
        val trackIndices = tracks.map { it.index }.toSet()
        for (platform in platforms) {
            if (!platform.servedTrackIndices.all { it in trackIndices }) {
                found += "platform ${platform.index} serves a track that does not exist"
            }
            val allowed = if (platform.kind == SIDE) {
                ShinkansenStationDimensions.SIDE_PLATFORM_WIDTH_RANGE
            } else {
                ShinkansenStationDimensions.ISLAND_PLATFORM_WIDTH_RANGE
            }
            if (platform.width < allowed.start - tolerance || platform.width > allowed.endInclusive + tolerance) {
                found += "a ${platform.kind.rawValue} platform ${text(platform.width)} m wide"
            }
        }
        if (dimensions.trackCenterSpacing < minimumSpacing - tolerance) {
            found += "main lines ${text(dimensions.trackCenterSpacing)} m apart, below 4.30"
        }
        return found
    }

    companion object {
        /**
         * The layout of [topology] with [dimensions]: through tracks
         * `trackCenterSpacing` apart, a stopping track `passToStopTrackSpacing`
         * beyond a through track (or `trackCenterSpacing` from the other main
         * line), every platform edge `structureGaugeHalfWidth` from the track it
         * serves.
         */
        fun make(topology: ShinkansenStationTopology, dimensions: ShinkansenStationDimensions): ShinkansenTrackLayout {
            val gauge = dimensions.structureGaugeHalfWidth
            val spacing = dimensions.trackCenterSpacing
            val side = dimensions.sidePlatformWidth
            val island = dimensions.islandPlatformWidth
            return when (topology) {
                ShinkansenStationTopology.TWO_SIDE_TWO_PASS_THROUGH -> {
                    val pass = spacing / 2
                    val stop = pass + dimensions.passToStopTrackSpacing
                    ShinkansenTrackLayout(
                        tracks = listOf(
                            Track(0, -stop, STOPPING),
                            Track(1, -pass, PASS_THROUGH),
                            Track(2, pass, PASS_THROUGH),
                            Track(3, stop, STOPPING),
                        ),
                        platforms = listOf(
                            Platform(0, SIDE, minY = -(stop + gauge + side), maxY = -(stop + gauge), servedTrackIndices = listOf(0)),
                            Platform(1, SIDE, minY = stop + gauge, maxY = stop + gauge + side, servedTrackIndices = listOf(3)),
                        ),
                    )
                }
                ShinkansenStationTopology.TWO_SIDE_TUNNEL_BRACKETED_ALL_STOP -> {
                    val stop = spacing / 2
                    ShinkansenTrackLayout(
                        tracks = listOf(Track(0, -stop, STOPPING), Track(1, stop, STOPPING)),
                        platforms = listOf(
                            Platform(0, SIDE, minY = -(stop + gauge + side), maxY = -(stop + gauge), servedTrackIndices = listOf(0)),
                            Platform(1, SIDE, minY = stop + gauge, maxY = stop + gauge + side, servedTrackIndices = listOf(1)),
                        ),
                    )
                }
                ShinkansenStationTopology.MIXED_ISLAND_SIDE_THREE_TRACK_TWO_PASS_THROUGH -> {
                    val pass = spacing / 2
                    val stop = pass + dimensions.passToStopTrackSpacing
                    val islandMin = stop + gauge
                    val islandMax = islandMin + island
                    val outer = islandMax + gauge
                    ShinkansenTrackLayout(
                        tracks = listOf(
                            Track(0, -stop, STOPPING),
                            Track(1, -pass, PASS_THROUGH),
                            Track(2, pass, PASS_THROUGH),
                            Track(3, stop, STOPPING),
                            Track(4, outer, STOPPING),
                        ),
                        platforms = listOf(
                            Platform(0, SIDE, minY = -(stop + gauge + side), maxY = -(stop + gauge), servedTrackIndices = listOf(0)),
                            Platform(1, ISLAND, minY = islandMin, maxY = islandMax, servedTrackIndices = listOf(3, 4)),
                        ),
                    )
                }
                ShinkansenStationTopology.TWO_ISLAND_FOUR_TRACK_ALL_STOP -> {
                    val inner = spacing / 2
                    val islandInner = inner + gauge
                    val islandOuter = islandInner + island
                    val outer = islandOuter + gauge
                    ShinkansenTrackLayout(
                        tracks = listOf(
                            Track(0, -outer, STOPPING),
                            Track(1, -inner, STOPPING),
                            Track(2, inner, STOPPING),
                            Track(3, outer, STOPPING),
                        ),
                        platforms = listOf(
                            Platform(0, ISLAND, minY = -islandOuter, maxY = -islandInner, servedTrackIndices = listOf(0, 1)),
                            Platform(1, ISLAND, minY = islandInner, maxY = islandOuter, servedTrackIndices = listOf(2, 3)),
                        ),
                    )
                }
            }
        }
    }
}

// Frame

/** The heights and extents every part of a station is placed from. */
internal data class ShinkansenStationFrame(
    /** The viaduct deck's top. */
    val deckTopZ: Double,
    /** The deck slab's underside (the box girder below it). */
    val deckSlabBottomZ: Double,
    /** The box girder's underside (the piers' top). */
    val girderBottomZ: Double,
    val railTopZ: Double,
    val platformTopZ: Double,
    /** The underside of the platform roofs (a butterfly roof's gutter). */
    val canopyBaseZ: Double,
    val concourseTopZ: Double,
    /** Half the viaduct's length: the deck runs −this…+this along x. */
    val deckHalfLength: Double,
    val deckMinY: Double,
    val deckMaxY: Double,
    /** Where a tunnel portal's middle stands, |x| (0 without portals). */
    val portalCenterX: Double,
) {
    val deckWidth: Double get() = deckMaxY - deckMinY
    val deckCenterY: Double get() = (deckMinY + deckMaxY) / 2
}

// Geometry

/** A station built from its template: the frame, the track layout, the boxes and their summary. */
internal data class ShinkansenStationGeometry(
    val entryID: String,
    val lod: ShinkansenLOD,
    val frame: ShinkansenStationFrame,
    val layout: ShinkansenTrackLayout,
    val primitives: List<ShinkansenBoxPrimitive>,
    val summary: ShinkansenStationGeometrySummary,
) {
    fun boxes(tagged: ShinkansenPartTag): List<ShinkansenBoxPrimitive> = primitives.filter { it.partTag == tagged }

    /** Faces of the same direction closer than 0.015 m that overlap; empty when nothing would flicker. */
    fun validateNoCoplanarOverlap(): List<ShinkansenCoplanarConflict> =
        Map3DShinkansenStationGeometryBuilder.validateNoCoplanarOverlap(primitives)
}

/** What a built station adds up to. */
internal data class ShinkansenStationGeometrySummary(
    val boxCount: Int,
    val triangleCount: Int,
    val vertexCount: Int,
    val boundsMinX: Double,
    val boundsMinY: Double,
    val boundsMinZ: Double,
    val boundsMaxX: Double,
    val boundsMaxY: Double,
    val boundsMaxZ: Double,
    /** Each part's box count, in [ShinkansenPartTag] order, parts with no box left out. */
    val partCounts: List<ShinkansenPartCount>,
    val trackCenterYs: List<Double>,
    val stoppingTrackCount: Int,
    val passThroughTrackCount: Int,
    /** For each stopping track, from −y, its distance to its platform edge. */
    val platformEdgeClearances: List<Double>,
    val clearanceProblems: List<String>,
    val nightEmissiveCount: Int,
) {
    val clearanceOK: Boolean get() = clearanceProblems.isEmpty()

    fun count(of: ShinkansenPartTag): Int = partCounts.firstOrNull { it.tag == of }?.count ?: 0
}

// Builder

/** Builds a [ShinkansenStationTemplateEntry] into boxes, the same boxes every time. */
internal object Map3DShinkansenStationGeometryBuilder {
    /** The most triangles a middle station may take, near and far. */
    const val NEAR_TRIANGLE_BUDGET = 4_500
    const val FAR_TRIANGLE_BUDGET = 650

    const val DECK_SLAB_DEPTH = 0.6
    const val GIRDER_DEPTH = 2.0

    /** The girder's and the piers' width, a share of the deck's. */
    const val GIRDER_WIDTH_SHARE = 0.6
    const val PIER_THICKNESS = 2.0

    /** Beside the outermost track or platform, for the masts and barriers. */
    const val WALKWAY_WIDTH = 1.5

    /** Beyond a track slab's edge before the walkway. */
    const val TRACK_SHOULDER = 0.5
    const val BARRIER_THICKNESS = 0.3
    const val BARRIER_INSET = 0.05
    const val MAST_SIZE = 0.4
    const val BEAM_THICKNESS = 0.3
    const val BEAM_DEPTH = 0.5

    /** The portal beam's underside over the rail top. */
    const val BEAM_CLEARANCE = 6.05
    const val MAST_TOP_OVER_RAIL = 6.75

    /** A flat or butterfly roof's underside over the platform top. */
    const val CANOPY_CLEARANCE = 4.0

    /** A full-span vault's eaves over the rail top: clear of the portal beams. */
    const val VAULT_CLEARANCE_OVER_RAIL = 7.0
    const val ROOF_THICKNESS = 0.3
    const val CANOPY_END_INSET = 10.0
    const val CANOPY_COLUMN_SPACING = 20.0
    const val CANOPY_COLUMN_SIZE = 0.4
    const val COLUMN_INSET = 0.8
    const val GUTTER_WIDTH = 1.0
    const val CAR_COUNT = 16
    const val CAR_LENGTH = 25.0

    /** A fence panel along one car, open at the doors near its ends. */
    const val FENCE_PANEL_LENGTH = 19.0
    const val FENCE_HEIGHT = 1.3
    const val FENCE_INSET = 0.2
    const val FENCE_THICKNESS = 0.1
    const val STRIP_INSET = 0.9
    const val STRIP_WIDTH = 0.3

    /** The concourse's top below the girder. */
    const val CONCOURSE_HEADROOM = 0.5
    const val GATE_DEPTH = 3.0
    const val GATE_HALF_WIDTH = 7.0
    const val GATE_HEIGHT = 3.0
    const val WINDOW_BOTTOM_Z = 3.4
    const val PORTAL_THICKNESS = 2.0
    const val PORTAL_PILLAR_WIDTH = 2.0
    const val PORTAL_OPENING_OVER_RAIL = 7.2
    const val PORTAL_LINTEL_DEPTH = 1.8
    const val HILLSIDE_DEPTH = 30.0
    const val HILLSIDE_MARGIN = 12.0
    const val HILLSIDE_OVER_RAIL = 15.0

    /** The station of [entry] as [lod]. */
    fun build(entry: ShinkansenStationTemplateEntry, lod: ShinkansenLOD): ShinkansenStationGeometry {
        val layout = ShinkansenTrackLayout.make(entry.topology, entry.dimensions)
        val frame = frame(entry, layout)
        val emitter = ShinkansenBoxEmitter(lod)
        val near = lod == ShinkansenLOD.NEAR
        val palette = entry.livery
        val dimensions = entry.dimensions
        val deckHalf = frame.deckHalfLength
        val girderHalfWidth = frame.deckWidth * GIRDER_WIDTH_SHARE / 2

        // The viaduct: deck slab, box girder, piers.
        emitter.add(
            VIADUCT_DECK, x = -deckHalf to deckHalf, y = frame.deckMinY to frame.deckMaxY,
            z = frame.deckSlabBottomZ to frame.deckTopZ, color = palette.viaductConcrete,
        )
        emitter.add(
            VIADUCT_GIRDER, x = -deckHalf to deckHalf, y = frame.deckCenterY - girderHalfWidth to frame.deckCenterY + girderHalfWidth,
            z = frame.girderBottomZ to frame.deckSlabBottomZ, color = palette.viaductConcrete,
        )
        val piers = pierPositions(entry, frame)
        for (x in if (near) piers else farPierPositions(piers, dimensions.pierSpacing)) {
            emitter.add(
                VIADUCT_PIER, x = x - PIER_THICKNESS / 2 to x + PIER_THICKNESS / 2,
                y = frame.deckCenterY - girderHalfWidth to frame.deckCenterY + girderHalfWidth,
                z = 0.0 to frame.girderBottomZ, color = palette.viaductConcrete,
            )
        }

        // The sound barriers along both deck edges.
        for (y in listOf(
            frame.deckMinY + BARRIER_INSET to frame.deckMinY + BARRIER_INSET + BARRIER_THICKNESS,
            frame.deckMaxY - BARRIER_INSET - BARRIER_THICKNESS to frame.deckMaxY - BARRIER_INSET,
        )) {
            emitter.add(
                SOUND_BARRIER, x = -deckHalf to deckHalf, y = y,
                z = frame.deckTopZ to frame.deckTopZ + dimensions.soundBarrierHeight, color = palette.soundBarrier,
            )
        }

        if (near) {
            addTracks(emitter, entry, layout, frame)
            addPlatforms(emitter, entry, layout, frame)
        }

        // The platform roofs.
        addCanopies(emitter, entry, layout, frame, near)

        // The concourse under the viaduct, its windows, band and gates.
        val concourseHalf = dimensions.concourseLength / 2
        val concourseMinY = frame.deckCenterY - dimensions.concourseDepth / 2
        emitter.add(
            CONCOURSE, x = -concourseHalf to concourseHalf, y = concourseMinY to concourseMinY + dimensions.concourseDepth,
            z = 0.0 to frame.concourseTopZ, color = palette.concourseWall,
        )
        if (near) {
            emitter.add(
                CONCOURSE_WINDOW, x = -(concourseHalf - 2) to concourseHalf - 2, y = concourseMinY - 0.05 to concourseMinY,
                z = WINDOW_BOTTOM_Z to frame.concourseTopZ - 0.5, color = palette.concourseGlassNight, emissive = true,
            )
            emitter.add(
                CONCOURSE_BAND, x = -(concourseHalf - 1) to concourseHalf - 1, y = concourseMinY - 0.08 to concourseMinY,
                z = frame.concourseTopZ - 0.4 to frame.concourseTopZ - 0.1, color = palette.corridorBand,
            )
            emitter.add(
                TICKET_GATE, x = -GATE_HALF_WIDTH to GATE_HALF_WIDTH, y = concourseMinY - GATE_DEPTH to concourseMinY,
                z = 0.0 to GATE_HEIGHT, color = palette.concourseWall,
            )
        }

        // The tunnel portals beyond the platform ends.
        if (entry.tunnelPortals.hasPortals) {
            for (side in listOf(-1.0, 1.0)) {
                val inner = frame.portalCenterX - PORTAL_THICKNESS / 2
                val outer = frame.portalCenterX + PORTAL_THICKNESS / 2
                val x = side * inner to side * outer
                val wideLow = frame.deckMinY - PORTAL_PILLAR_WIDTH
                val wideHigh = frame.deckMaxY + PORTAL_PILLAR_WIDTH
                emitter.add(TUNNEL_ABUTMENT, x = x, y = wideLow to wideHigh, z = 0.0 to frame.deckTopZ, color = palette.portalConcrete)
                if (near) {
                    val openingTop = frame.railTopZ + PORTAL_OPENING_OVER_RAIL
                    val opening = frame.deckTopZ to openingTop
                    emitter.add(TUNNEL_PORTAL_PILLAR, x = x, y = wideLow to frame.deckMinY, z = opening, color = palette.portalConcrete)
                    emitter.add(TUNNEL_PORTAL_PILLAR, x = x, y = frame.deckMaxY to wideHigh, z = opening, color = palette.portalConcrete)
                    emitter.add(
                        TUNNEL_PORTAL_LINTEL, x = x, y = wideLow to wideHigh, z = openingTop to openingTop + PORTAL_LINTEL_DEPTH,
                        color = palette.portalConcrete,
                    )
                }
                emitter.add(
                    TUNNEL_HILLSIDE, x = side * outer to side * (outer + HILLSIDE_DEPTH),
                    y = frame.deckMinY - HILLSIDE_MARGIN to frame.deckMaxY + HILLSIDE_MARGIN,
                    z = 0.0 to frame.railTopZ + HILLSIDE_OVER_RAIL, color = palette.hillside,
                )
            }
        }

        val boxes = emitter.boxes
        return ShinkansenStationGeometry(entry.id, lod, frame, layout, boxes, summarize(boxes, layout, dimensions))
    }

    /** Track slabs, rails, contact wires, and the AC 25 kV portal frames over them. */
    private fun addTracks(
        emitter: ShinkansenBoxEmitter, entry: ShinkansenStationTemplateEntry, layout: ShinkansenTrackLayout, frame: ShinkansenStationFrame,
    ) {
        val palette = entry.livery
        val dimensions = entry.dimensions
        val deckHalf = frame.deckHalfLength
        val slabTop = frame.deckTopZ + dimensions.trackSlabThickness
        for (track in layout.tracks) {
            emitter.add(
                TRACK_SLAB, x = -deckHalf to deckHalf,
                y = track.centerY - dimensions.trackSlabHalfWidth to track.centerY + dimensions.trackSlabHalfWidth,
                z = frame.deckTopZ to slabTop, color = palette.trackSlab,
            )
            for (side in listOf(-1.0, 1.0)) {
                val railY = track.centerY + side * dimensions.trackGauge / 2
                emitter.add(
                    RAIL, x = -deckHalf to deckHalf, y = railY - 0.035 to railY + 0.035,
                    z = slabTop to frame.railTopZ, color = palette.rail,
                )
            }
            val wireZ = frame.railTopZ + dimensions.contactWireHeight
            emitter.add(
                CONTACT_WIRE, x = -deckHalf to deckHalf, y = track.centerY - 0.02 to track.centerY + 0.02,
                z = wireZ - 0.02 to wireZ + 0.02, color = palette.contactWire,
            )
        }

        // A mast in each walkway, a beam between.
        val leftMast = frame.deckMinY + WALKWAY_WIDTH / 2
        val rightMast = frame.deckMaxY - WALKWAY_WIDTH / 2
        for (x in catenaryPortalPositions(entry, frame)) {
            for (mast in listOf(leftMast, rightMast)) {
                emitter.add(
                    CATENARY_MAST, x = x - MAST_SIZE / 2 to x + MAST_SIZE / 2, y = mast - MAST_SIZE / 2 to mast + MAST_SIZE / 2,
                    z = frame.deckTopZ to frame.railTopZ + MAST_TOP_OVER_RAIL, color = palette.catenarySteel,
                )
            }
            emitter.add(
                CATENARY_BEAM, x = x - BEAM_THICKNESS / 2 to x + BEAM_THICKNESS / 2,
                y = leftMast + MAST_SIZE / 2 to rightMast - MAST_SIZE / 2,
                z = frame.railTopZ + BEAM_CLEARANCE to frame.railTopZ + BEAM_CLEARANCE + BEAM_DEPTH, color = palette.catenarySteel,
            )
        }
    }

    /** Platforms, warning strips, fences, name boards. */
    private fun addPlatforms(
        emitter: ShinkansenBoxEmitter, entry: ShinkansenStationTemplateEntry, layout: ShinkansenTrackLayout, frame: ShinkansenStationFrame,
    ) {
        val palette = entry.livery
        val halfPlatform = entry.platformLengthMeters / 2
        for (platform in layout.platforms) {
            emitter.add(
                PLATFORM_SLAB, x = -halfPlatform to halfPlatform, y = platform.minY to platform.maxY,
                z = frame.deckTopZ to frame.platformTopZ, color = palette.platformSurface,
            )
            for (index in platform.servedTrackIndices) {
                val track = layout.tracks.firstOrNull { it.index == index } ?: continue
                val edge = platform.edgeY(facing = track.centerY)
                val inward = if (edge == platform.minY) 1.0 else -1.0
                emitter.add(
                    WARNING_STRIP, x = -(halfPlatform - 1) to halfPlatform - 1,
                    y = edge + inward * STRIP_INSET to edge + inward * (STRIP_INSET + STRIP_WIDTH),
                    z = frame.platformTopZ to frame.platformTopZ + entry.dimensions.warningStripLift, color = palette.warningStrip,
                )
                for (car in 0 until CAR_COUNT) {
                    val middle = -CAR_COUNT.toDouble() * CAR_LENGTH / 2 + CAR_LENGTH * (car.toDouble() + 0.5)
                    emitter.add(
                        PLATFORM_FENCE, x = middle - FENCE_PANEL_LENGTH / 2 to middle + FENCE_PANEL_LENGTH / 2,
                        y = edge + inward * FENCE_INSET to edge + inward * (FENCE_INSET + FENCE_THICKNESS),
                        z = frame.platformTopZ to frame.platformTopZ + FENCE_HEIGHT, color = palette.platformFence,
                    )
                }
            }
            for (x in listOf(-entry.platformLengthMeters / 4, entry.platformLengthMeters / 4)) {
                val y = platform.centerY
                emitter.add(
                    NAME_BOARD, x = x - 1.5 to x + 1.5, y = y - 0.06 to y + 0.06,
                    z = frame.platformTopZ + 2.4 to frame.platformTopZ + 3.0, color = palette.nameBoard,
                )
                emitter.add(
                    NAME_BOARD_BAND, x = x - 1.4 to x + 1.4, y = y - 0.08 to y + 0.08,
                    z = frame.platformTopZ + 2.5 to frame.platformTopZ + 2.7, color = palette.corridorBand,
                )
            }
        }
    }

    /** The heights and extents of [entry]'s station. */
    fun frame(entry: ShinkansenStationTemplateEntry, layout: ShinkansenTrackLayout): ShinkansenStationFrame {
        val dimensions = entry.dimensions
        val deckTop = entry.viaductHeightMeters
        val railTop = deckTop + dimensions.trackSlabThickness + dimensions.railHeight
        val platformTop = railTop + dimensions.platformHeightAboveRail
        var low = Double.POSITIVE_INFINITY
        var high = Double.NEGATIVE_INFINITY
        for (track in layout.tracks) {
            low = lesser(low, track.centerY - dimensions.trackSlabHalfWidth - TRACK_SHOULDER)
            high = greater(high, track.centerY + dimensions.trackSlabHalfWidth + TRACK_SHOULDER)
        }
        for (platform in layout.platforms) {
            low = lesser(low, platform.minY)
            high = greater(high, platform.maxY)
        }
        val halfPlatform = entry.platformLengthMeters / 2
        val portals = entry.tunnelPortals.hasPortals
        val deckHalf = halfPlatform + (if (portals) dimensions.portalOffset - PORTAL_THICKNESS / 2 else dimensions.approachLength)
        val canopyBase = if (entry.canopyStyle == ShinkansenCanopyStyle.FULL_SPAN_VAULT) {
            railTop + VAULT_CLEARANCE_OVER_RAIL
        } else {
            platformTop + CANOPY_CLEARANCE
        }
        return ShinkansenStationFrame(
            deckTopZ = deckTop,
            deckSlabBottomZ = deckTop - DECK_SLAB_DEPTH,
            girderBottomZ = deckTop - GIRDER_DEPTH,
            railTopZ = railTop,
            platformTopZ = platformTop,
            canopyBaseZ = canopyBase,
            concourseTopZ = deckTop - GIRDER_DEPTH - CONCOURSE_HEADROOM,
            deckHalfLength = deckHalf,
            deckMinY = low - WALKWAY_WIDTH,
            deckMaxY = high + WALKWAY_WIDTH,
            portalCenterX = if (portals) halfPlatform + dimensions.portalOffset else 0.0,
        )
    }

    /**
     * The piers' x: every `pierSpacing` from the middle, within the deck, none in
     * or within a metre of the concourse.
     */
    fun pierPositions(entry: ShinkansenStationTemplateEntry, frame: ShinkansenStationFrame): List<Double> {
        val clear = entry.dimensions.concourseLength / 2 + PIER_THICKNESS
        return multiples(frame.deckHalfLength - PIER_THICKNESS, entry.dimensions.pierSpacing).filter { abs(it) >= clear }
    }

    /** The far version's piers: every other one. */
    fun farPierPositions(positions: List<Double>, spacing: Double): List<Double> = positions.filter {
        // Swift's `rounded()`: a half goes away from zero.
        val steps = it / spacing
        val whole = truncate(steps)
        (if (abs(steps - whole) >= 0.5) whole + sign(steps) else whole) % 2 == 0.0
    }

    /** The portal frames' x: every `catenaryPortalSpacing` from the middle, at least 40 m inside the deck's ends. */
    fun catenaryPortalPositions(entry: ShinkansenStationTemplateEntry, frame: ShinkansenStationFrame): List<Double> =
        multiples(frame.deckHalfLength - 40, entry.dimensions.catenaryPortalSpacing)

    private fun addCanopies(
        emitter: ShinkansenBoxEmitter, entry: ShinkansenStationTemplateEntry, layout: ShinkansenTrackLayout,
        frame: ShinkansenStationFrame, near: Boolean,
    ) {
        val palette = entry.livery
        val roofHalf = entry.platformLengthMeters / 2 - CANOPY_END_INSET
        val base = frame.canopyBaseZ
        val columnXs = multiples(roofHalf - 5, CANOPY_COLUMN_SPACING)

        fun roof(low: Double, high: Double, bottom: Double, top: Double, color: UInt = palette.canopyRoof) =
            emitter.add(CANOPY_ROOF, x = -roofHalf to roofHalf, y = low to high, z = bottom to top, color = color)

        fun columns(y: Double) {
            if (!near) return
            for (x in columnXs) {
                emitter.add(
                    CANOPY_COLUMN, x = x - CANOPY_COLUMN_SIZE / 2 to x + CANOPY_COLUMN_SIZE / 2,
                    y = y - CANOPY_COLUMN_SIZE / 2 to y + CANOPY_COLUMN_SIZE / 2, z = frame.platformTopZ to base, color = palette.canopySteel,
                )
            }
        }

        /**
         * A strip down a side platform's middle and each half of an island's; down
         * each wing of a butterfly roof (clear of its gutter).
         */
        fun lights(platform: ShinkansenTrackLayout.Platform, underside: Double, wings: Boolean = false) {
            if (!near) return
            val ys = if (platform.kind == SIDE && !wings) {
                listOf(platform.centerY)
            } else {
                listOf(platform.centerY - platform.width / 4, platform.centerY + platform.width / 4)
            }
            for (y in ys) {
                emitter.add(
                    CANOPY_LIGHT, x = -(roofHalf - 2) to roofHalf - 2, y = y - 0.2 to y + 0.2,
                    z = underside - 0.10 to underside - 0.04, color = palette.canopyLightNight, emissive = true,
                )
            }
        }

        /** A side platform's back (away from its track), or an island's middle. */
        fun columnY(platform: ShinkansenTrackLayout.Platform): Double {
            if (platform.kind != SIDE) return platform.centerY
            val served = platform.servedTrackIndices.firstOrNull() ?: return platform.centerY
            val track = layout.tracks.firstOrNull { it.index == served } ?: return platform.centerY
            return if (platform.edgeY(facing = track.centerY) == platform.minY) platform.maxY - COLUMN_INSET else platform.minY + COLUMN_INSET
        }

        when (entry.canopyStyle) {
            ShinkansenCanopyStyle.CANTILEVER -> for (platform in layout.platforms) {
                roof(platform.minY, platform.maxY, base, base + ROOF_THICKNESS)
                columns(columnY(platform))
                lights(platform, base)
            }
            ShinkansenCanopyStyle.BUTTERFLY -> {
                val wingBottom = base + ROOF_THICKNESS + 0.05
                val wingTop = wingBottom + 0.25
                for (platform in layout.platforms) {
                    if (near) {
                        val middle = platform.centerY
                        roof(middle - GUTTER_WIDTH / 2, middle + GUTTER_WIDTH / 2, base, base + ROOF_THICKNESS, color = palette.canopySteel)
                        roof(platform.minY, middle - GUTTER_WIDTH / 2, wingBottom, wingTop)
                        roof(middle + GUTTER_WIDTH / 2, platform.maxY, wingBottom, wingTop)
                    } else {
                        roof(platform.minY, platform.maxY, wingBottom, wingTop)
                    }
                    columns(platform.centerY)
                    lights(platform, wingBottom, wings = true)
                }
            }
            ShinkansenCanopyStyle.FULL_SPAN_VAULT -> {
                val low = least(layout.platforms.map { it.minY })
                val high = most(layout.platforms.map { it.maxY })
                val third = (high - low) / 3
                if (near) {
                    roof(low, low + third, base, base + ROOF_THICKNESS)
                    roof(low + third, high - third, base + 0.6, base + 0.6 + ROOF_THICKNESS)
                    roof(high - third, high, base, base + ROOF_THICKNESS)
                } else {
                    roof(low, high, base, base + 0.6 + ROOF_THICKNESS)
                }
                for (platform in layout.platforms) {
                    columns(columnY(platform))
                    lights(platform, base)
                }
            }
        }
    }

    private fun summarize(
        boxes: List<ShinkansenBoxPrimitive>, layout: ShinkansenTrackLayout, dimensions: ShinkansenStationDimensions,
    ): ShinkansenStationGeometrySummary {
        val counts = boxes.groupingBy { it.partTag }.eachCount()
        return ShinkansenStationGeometrySummary(
            boxCount = boxes.size,
            triangleCount = boxes.size * ShinkansenBoxPrimitive.TRIANGLES_PER_BOX,
            vertexCount = boxes.size * ShinkansenBoxPrimitive.VERTICES_PER_BOX,
            boundsMinX = least(boxes.map { it.minX }),
            boundsMinY = least(boxes.map { it.minY }),
            boundsMinZ = least(boxes.map { it.minZ }),
            boundsMaxX = most(boxes.map { it.maxX }),
            boundsMaxY = most(boxes.map { it.maxY }),
            boundsMaxZ = most(boxes.map { it.maxZ }),
            partCounts = ShinkansenPartTag.entries.mapNotNull { tag -> counts[tag]?.let { ShinkansenPartCount(tag, it) } },
            trackCenterYs = layout.trackCenterYs,
            stoppingTrackCount = layout.stoppingTrackCount,
            passThroughTrackCount = layout.passThroughTrackCount,
            platformEdgeClearances = layout.stoppingEdgeClearances(),
            clearanceProblems = layout.clearanceProblems(dimensions),
            nightEmissiveCount = boxes.count { it.emissiveNight },
        )
    }

    // Checks

    /**
     * Every pair of boxes with faces of the same direction less than
     * [minimumOffset] apart that overlap with an area: they would flicker. Faces
     * that only touch along an edge, and faces of opposite directions (a box
     * standing on another), are fine.
     */
    fun validateNoCoplanarOverlap(
        boxes: List<ShinkansenBoxPrimitive>, minimumOffset: Double = ShinkansenStationDimensions.MINIMUM_COPLANAR_OFFSET,
    ): List<ShinkansenCoplanarConflict> {
        val areaEpsilon = 1e-6
        val conflicts = mutableListOf<ShinkansenCoplanarConflict>()
        for (first in boxes.indices) {
            for (second in first + 1 until boxes.size) {
                val a = boxes[first]
                val b = boxes[second]
                for (axis in 0 until 3) {
                    val u = (axis + 1) % 3
                    val v = (axis + 2) % 3
                    val overlapU = lesser(a.maximum(u), b.maximum(u)) - greater(a.minimum(u), b.minimum(u))
                    val overlapV = lesser(a.maximum(v), b.maximum(v)) - greater(a.minimum(v), b.minimum(v))
                    if (!(overlapU > areaEpsilon && overlapV > areaEpsilon)) continue
                    for (positive in listOf(false, true)) {
                        val offset = if (positive) abs(a.maximum(axis) - b.maximum(axis)) else abs(a.minimum(axis) - b.minimum(axis))
                        if (offset < minimumOffset - 1e-9) {
                            conflicts += ShinkansenCoplanarConflict(first, second, a.partTag, b.partTag, axis, positive, offset)
                        }
                    }
                }
            }
        }
        return conflicts
    }

    /** Over the near or far triangle budget. */
    fun budgetProblems(geometry: ShinkansenStationGeometry): List<String> {
        val budget = if (geometry.lod == ShinkansenLOD.NEAR) NEAR_TRIANGLE_BUDGET else FAR_TRIANGLE_BUDGET
        val triangles = geometry.summary.triangleCount
        return if (triangles > budget) listOf("${geometry.entryID} ${geometry.lod.rawValue}: $triangles triangles, over $budget") else emptyList()
    }

    /**
     * Everything wrong with a built station: the budget, the clearances,
     * flickering faces, a warning strip not lifted, a portal reaching a platform,
     * a pier in the concourse, a concourse wider than the deck.
     */
    fun problems(geometry: ShinkansenStationGeometry, entry: ShinkansenStationTemplateEntry): List<String> {
        val id = geometry.entryID
        val found = budgetProblems(geometry).toMutableList()
        geometry.summary.clearanceProblems.mapTo(found) { "$id: $it" }
        val conflicts = geometry.validateNoCoplanarOverlap()
        if (conflicts.isNotEmpty()) {
            found += "$id ${geometry.lod.rawValue}: ${conflicts.size} coplanar overlaps, first ${conflicts[0]}"
        }
        val platforms = geometry.boxes(tagged = PLATFORM_SLAB)
        val platformTop = geometry.frame.platformTopZ
        for (strip in geometry.boxes(tagged = WARNING_STRIP)) {
            if (strip.maxZ - platformTop < ShinkansenStationDimensions.MINIMUM_WARNING_STRIP_LIFT - 1e-9) {
                found += "$id: a warning strip ${swiftDescription(strip.maxZ - platformTop)} m over the platform"
            }
        }
        val halfPlatform = entry.platformLengthMeters / 2
        for (portal in geometry.primitives.filter { it.partTag.isTunnelPortal }) {
            if (lesser(abs(portal.minX), abs(portal.maxX)) <= halfPlatform || platforms.any { it.intersects(portal) }) {
                found += "$id: a tunnel portal reaches a platform"
            }
        }
        val concourses = geometry.boxes(tagged = CONCOURSE)
        for (pier in geometry.boxes(tagged = VIADUCT_PIER)) {
            if (concourses.any { it.intersects(pier) }) found += "$id: a pier inside the concourse"
        }
        if (entry.dimensions.concourseDepth > geometry.frame.deckWidth - 2) {
            found += "$id: the concourse is wider than the deck"
        }
        return found
    }
}

/** Collects boxes from their extents on each axis (either order). */
private class ShinkansenBoxEmitter(private val lod: ShinkansenLOD) {
    val boxes = mutableListOf<ShinkansenBoxPrimitive>()

    fun add(
        tag: ShinkansenPartTag, x: Pair<Double, Double>, y: Pair<Double, Double>, z: Pair<Double, Double>,
        color: UInt, emissive: Boolean = false,
    ) {
        val x0 = lesser(x.first, x.second)
        val x1 = greater(x.first, x.second)
        val y0 = lesser(y.first, y.second)
        val y1 = greater(y.first, y.second)
        val z0 = lesser(z.first, z.second)
        val z1 = greater(z.first, z.second)
        boxes += ShinkansenBoxPrimitive(
            partTag = tag,
            centerX = (x0 + x1) / 2, centerY = (y0 + y1) / 2, centerZ = (z0 + z1) / 2,
            sizeX = x1 - x0, sizeY = y1 - y0, sizeZ = z1 - z0,
            colorHex = color, emissiveNight = emissive, lod = lod,
        )
    }
}
