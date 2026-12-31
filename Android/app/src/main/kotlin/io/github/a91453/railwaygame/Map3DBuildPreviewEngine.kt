package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.DisplayTextEngine.DisplayLanguage
import io.github.a91453.railwaygame.Map3DBuildingInspectionEngine.BusRoads
import io.github.a91453.railwaygame.Map3DBuildingInspectionEngine.Card
import io.github.a91453.railwaygame.Map3DBuildingInspectionEngine.Category
import io.github.a91453.railwaygame.Map3DBuildingInspectionEngine.Ground
import io.github.a91453.railwaygame.Map3DBuildingInspectionEngine.RealBuses
import io.github.a91453.railwaygame.Map3DBuildingInspectionEngine.Vertex
import io.github.a91453.railwaygame.Map3DFollowEngine.Camera
import io.github.a91453.railwaygame.Map3DFollowEngine.PI_FLOAT
import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import io.github.a91453.railwaygame.Map3DFollowEngine.Space
import io.github.a91453.railwaygame.Map3DFollowEngine.cosf
import io.github.a91453.railwaygame.Map3DFollowEngine.least
import io.github.a91453.railwaygame.Map3DFollowEngine.most
import io.github.a91453.railwaygame.Map3DFollowEngine.rounded
import io.github.a91453.railwaygame.Map3DFollowEngine.sinf
import io.github.a91453.railwaygame.Map3DFollowEngine.sqrtf

/*
 * Decision 2218 (Android 1:1 port of `Sources/GamePresentation/Map3DBuildPreview.swift`,
 * Swift 6.4.4): what the 3D map draws over the ground while the
 * player builds. The ring a station's riders walk from, the ghost of a track, a
 * platform and a building, what was just built until the scene has it, the cards
 * of a ferry's pier and a cable car's station, and the pins over every stop.
 *
 * It answers triangles, lines and words, drawn elsewhere. What a draft reads of
 * the build tools ([TrackDraft], [BuildingDraft]) and the layout of a new
 * station are the engine's own, since Android's do not hold all of it yet. It
 * changes no world. Nothing in the app reads this yet. Every type lives inside
 * the object. Change iOS first: the tests lock the Swift source.
 */
internal object Map3DBuildPreviewEngine {
    // region Meshes

    /** How a station's ring looks. */
    enum class CatchmentStyle { PLACEMENT_VALID, PLACEMENT_INVALID, SELECTED_STATION }

    /** Triangles and lines, three and two vertices each: those seen, and those behind something. */
    data class Mesh(
        val visibleTriangles: List<Vertex> = emptyList(),
        val occludedTriangles: List<Vertex> = emptyList(),
        val visibleLines: List<Vertex> = emptyList(),
        val occludedLines: List<Vertex> = emptyList(),
    ) {
        val isEmpty: Boolean
            get() = visibleTriangles.isEmpty() && occludedTriangles.isEmpty() && visibleLines.isEmpty() && occludedLines.isEmpty()

        companion object {
            val EMPTY = Mesh()

            fun merging(meshes: List<Mesh>): Mesh = Mesh(
                meshes.flatMap { it.visibleTriangles },
                meshes.flatMap { it.occludedTriangles },
                meshes.flatMap { it.visibleLines },
                meshes.flatMap { it.occludedLines },
            )
        }
    }

    /** The segments of a ring's circle. */
    const val CATCHMENT_SEGMENTS: Int = 64

    /** A ghost track's width, single and double, metres. */
    const val SINGLE_TRACK_WIDTH: Float = 4.4f
    const val DOUBLE_TRACK_WIDTH: Float = 8.6f

    /** How far apart a ghost track's sleepers and a viaduct's piers are, metres. */
    const val SLEEPER_SPACING_METRES: Float = 10f
    const val PIER_SPACING_METRES: Float = 28f

    /**
     * Decision 2454: how far apart the corners of track just built are at least,
     * metres; the same past [PENDING_NEAR] from what the camera looks at, as far
     * as which it has its sleepers and piers; and the most triangles what was
     * just built is drawn with, in both passes.
     */
    const val PENDING_STEP: Float = 8f
    const val PENDING_FAR_STEP: Float = 64f
    const val PENDING_NEAR: Float = 3_000f
    const val PENDING_MOST: Int = 60_000

    /** `Map3DScene.railLift`: how far over the ground the rails are drawn, metres. */
    const val RAIL_LIFT: Float = 0.85f

    /** How far a platform's roof is over its deck, metres. */
    private const val CANOPY_HEIGHT: Float = 3.8f

    /** World units in a metre. */
    private const val METRE: Float = 64f

    /** `Land.catchmentRadius`, metres. */
    private val CATCHMENT_METRES: Float = (CityLand.CATCHMENT_RADIUS.toDouble() / Map3DFollowEngine.METRE).toFloat()

    /** [hex] (`0xRRGGBB`) as a vertex's colour: alpha, blue, green, red. */
    internal fun rgba(hex: UInt, alpha: UInt): UInt =
        ((hex shr 16) and 0xFFu) or (((hex shr 8) and 0xFFu) shl 8) or ((hex and 0xFFu) shl 16) or (minOf(alpha, 255u) shl 24)

    private val UP = Point(0f, 1f, 0f)

    /** A colour as it is seen, and behind something. */
    private class Paint(val visible: UInt, val occluded: UInt)

    private fun paint(hex: UInt, visible: UInt, occluded: UInt): Paint = Paint(rgba(hex, visible), rgba(hex, occluded))

    /** A mesh being made; every shape is added twice, as seen and as behind something. */
    private class Builder {
        val visibleTriangles = ArrayList<Vertex>()
        val occludedTriangles = ArrayList<Vertex>()
        val visibleLines = ArrayList<Vertex>()
        val occludedLines = ArrayList<Vertex>()

        fun line(a: Point, b: Point, paint: Paint) {
            visibleLine(a, b, paint)
            occludedLines.add(Vertex(a, UP, paint.occluded))
            occludedLines.add(Vertex(b, UP, paint.occluded))
        }

        fun visibleLine(a: Point, b: Point, paint: Paint) {
            visibleLines.add(Vertex(a, UP, paint.visible))
            visibleLines.add(Vertex(b, UP, paint.visible))
        }

        fun triangle(a: Point, b: Point, c: Point, paint: Paint) {
            for (point in listOf(a, b, c)) {
                visibleTriangles.add(Vertex(point, UP, paint.visible))
                occludedTriangles.add(Vertex(point, UP, paint.occluded))
            }
        }

        fun quad(a: Point, b: Point, c: Point, d: Point, paint: Paint) {
            triangle(a, b, c, paint)
            triangle(a, c, d, paint)
        }

        /** The sides of a ring of points, the last back to the first. */
        fun loop(points: List<Point>, paint: Paint) {
            for (i in points.indices) line(points[i], points[(i + 1) % points.size], paint)
        }

        fun mesh(): Mesh = Mesh(visibleTriangles, occludedTriangles, visibleLines, occludedLines)
    }

    private fun flat(space: Space, x: Long, y: Long): Point = space.point(WorldCoordinate(x, y))

    private fun raised(point: Point, by: Float): Point = Point(point.x, point.y + by, point.z)

    // endregion

    // region A station's ring

    /** The ground within [radiusMetres] of [centre], lying on the terrain: a disc, its bright rim, and half as far a dashed ring. */
    fun catchmentRing(
        centre: CatalogPlanPoint,
        space: Space,
        ground: Ground,
        style: CatchmentStyle,
        radiusMetres: Float = CATCHMENT_METRES,
        segments: Int = CATCHMENT_SEGMENTS,
    ): Mesh {
        if (!(radiusMetres.isFinite() && radiusMetres > 1f && segments >= 12)) return Mesh.EMPTY
        val base = flat(space, centre.x, centre.y)
        val discLift = 0.55f
        val ringLift = 0.85f
        val fill: Paint
        val rim: Paint
        val outer: Paint
        val inner: Paint
        when (style) {
            CatchmentStyle.PLACEMENT_VALID -> {
                fill = paint(0x28E0A8u, 46u, 18u)
                rim = paint(0x32F5B8u, 152u, 56u)
                outer = paint(0x32F5B8u, 245u, 110u)
                inner = paint(0x74F8D2u, 145u, 52u)
            }
            CatchmentStyle.PLACEMENT_INVALID -> {
                fill = paint(0xFF4D3Du, 52u, 22u)
                rim = paint(0xFF5A47u, 152u, 56u)
                outer = paint(0xFF5A47u, 245u, 115u)
                inner = paint(0xFF8A7Au, 145u, 52u)
            }
            CatchmentStyle.SELECTED_STATION -> {
                fill = paint(0x4FD1FFu, 28u, 10u)
                rim = paint(0x5EE0FFu, 108u, 36u)
                outer = paint(0x5EE0FFu, 215u, 78u)
                inner = paint(0x8BE9FFu, 96u, 36u)
            }
        }
        val middle = Point(base.x, ground.height(base.x, base.z) + discLift, base.z)
        val step = PI_FLOAT * 2f / segments.toFloat()
        // The ground under the circle of a radius.
        fun circle(radius: Float): List<Point> = List(segments) { i ->
            val angle = i.toFloat() * step
            val x = base.x + cosf(angle) * radius
            val z = base.z + sinf(angle) * radius
            Point(x, ground.height(x, z), z)
        }
        val half = circle(radiusMetres * 0.5f)
        val band = circle(most(radiusMetres - 4f, radiusMetres * 0.94f)).map { raised(it, ringLift) }
        val whole = circle(radiusMetres)
        val halfDisc = half.map { raised(it, discLift) }
        val halfRing = half.map { raised(it, ringLift) }
        val disc = whole.map { raised(it, discLift) }
        val ring = whole.map { raised(it, ringLift) }
        val out = Builder()
        for (i in 0 until segments) {
            val j = (i + 1) % segments
            out.triangle(middle, halfDisc[i], halfDisc[j], fill)
            out.quad(halfDisc[i], disc[i], disc[j], halfDisc[j], fill)
            out.quad(band[i], ring[i], ring[j], band[j], rim)
            out.line(ring[i], ring[j], outer)
            if (i % 2 == 0) out.line(halfRing[i], halfRing[j], inner)
        }
        return out.mesh()
    }

    // endregion

    // region A station being placed

    /** A band beside the track's middle line, metres. */
    data class Band(val from: Float, val to: Float)

    /** The platforms and tracks of a new station (`StationLayout`), as bands from the picked track's middle line. */
    enum class StationLayout(val rawValue: String, val platforms: List<Band>, val loops: List<Band>) {
        SINGLE_SIDE("singleSide", listOf(Band(-4.6f, 4.6f)), emptyList()),
        SINGLE_ISLAND("singleIsland", listOf(Band(-4.4f, 4.4f)), listOf(Band(-7.8f, -5.0f), Band(5.0f, 7.8f))),
        DOUBLE_SIDE("doubleSide", listOf(Band(-9.4f, -4.8f), Band(4.8f, 9.4f)), listOf(Band(-4.2f, 4.2f))),
        DOUBLE_ISLAND("doubleIsland", listOf(Band(-4.6f, 4.6f)), listOf(Band(-8.6f, -5.2f), Band(5.2f, 8.6f))),
        DOUBLE_TWO_ISLANDS(
            "doubleTwoIslands",
            listOf(Band(-10.0f, -4.8f), Band(4.8f, 10.0f)),
            listOf(Band(-13.6f, -10.6f), Band(-4.2f, 4.2f), Band(10.6f, 13.6f)),
        ),
    }

    /** A stretch of an edge, in world units along it. */
    data class Stretch(val edge: TrackEdgeID, val start: Long, val end: Long)

    /** The ring of a station at [site] and the ghost of its platforms and tracks along [stretch]. */
    fun stationPlacement(
        stretch: Stretch,
        site: CatalogPlanPoint,
        world: GameWorldEngine.GameWorld,
        space: Space,
        ground: Ground,
        canBuild: Boolean = true,
        layout: StationLayout = StationLayout.SINGLE_SIDE,
    ): Mesh {
        val ring = catchmentRing(site, space, ground, if (canBuild) CatchmentStyle.PLACEMENT_VALID else CatchmentStyle.PLACEMENT_INVALID)
        val geometry = world.network.geometry(stretch.edge) ?: return ring
        val points = deckLine(geometry, stretch.start, stretch.end, space)
        val deck = if (canBuild) paint(0x2CF0B5u, 132u, 52u) else paint(0xFF4D3Du, 132u, 52u)
        val loop = if (canBuild) paint(0x4FD1FFu, 84u, 32u) else paint(0xFF4D3Du, 72u, 28u)
        val deckLine = if (canBuild) paint(0x88FFE0u, 250u, 110u) else paint(0xFF8A7Au, 250u, 110u)
        val loopLine = if (canBuild) paint(0x8BE9FFu, 215u, 84u) else paint(0xFF8A7Au, 215u, 84u)
        val out = Builder()
        for (band in layout.platforms) addSlab(out, points, band, true, deck, deckLine)
        for (band in layout.loops) addSlab(out, points, band, false, loop, loopLine)
        return Mesh.merging(listOf(ring, out.mesh()))
    }

    /** The deck's middle line from [start] to [end] along an edge: a point every 12 m or so, 4 to 16 of them. */
    private fun deckSamples(start: Long, end: Long): Int =
        maxOf(4L, minOf(16L, (end - start) / (12L * WorldCoordinate.UNITS_PER_METRE) + 2L)).toInt()

    private fun deckLine(geometry: TrackGeometry, start: Long, end: Long, space: Space): List<Point> {
        val samples = deckSamples(start, end)
        return List(samples) { i ->
            val share = i.toDouble() / (samples - 1).toDouble()
            val at = geometry.location(start + DisplayTextEngine.swiftRoundedToLong((end - start).toDouble() * share)).position
            val flat = flat(space, at.x, at.y)
            Point(flat.x, at.z.toFloat() / METRE + RAIL_LIFT + 0.35f, flat.z)
        }
    }

    private fun addSlab(out: Builder, points: List<Point>, band: Band, hasCanopy: Boolean, fill: Paint, edge: Paint) {
        val (left, right) = offsetBand(points, band.from, band.to)
        for (i in 0 until points.size - 1) {
            out.quad(left[i], right[i], right[i + 1], left[i + 1], fill)
            out.line(left[i], left[i + 1], edge)
            out.line(right[i], right[i + 1], edge)
            if (hasCanopy) {
                out.line(raised(left[i], CANOPY_HEIGHT), raised(left[i + 1], CANOPY_HEIGHT), edge)
                out.line(raised(right[i], CANOPY_HEIGHT), raised(right[i + 1], CANOPY_HEIGHT), edge)
            }
        }
        for ((l, r) in listOf(left.first() to right.first(), left.last() to right.last())) {
            out.line(l, r, edge)
            if (hasCanopy) {
                val leftTop = raised(l, CANOPY_HEIGHT)
                val rightTop = raised(r, CANOPY_HEIGHT)
                out.line(leftTop, rightTop, edge)
                out.visibleLine(l, leftTop, edge)
                out.visibleLine(r, rightTop, edge)
            }
        }
    }

    // endregion

    // region A building being placed

    /** What of `BuildingPreview` this reads: [isRefused] when it has a problem, [cleared] the city's cells it buys out. */
    data class BuildingDraft(
        val kind: CityPlacedBuildingKind,
        val centre: CatalogPlanPoint,
        val isRefused: Boolean,
        val cleared: List<LandBlockPosition> = emptyList(),
    )

    /** The building's volume, the city buildings bought out for it, and round a park, a school or a hospital the land it lifts. */
    fun buildingPlacement(draft: BuildingDraft, world: GameWorldEngine.GameWorld, space: Space, ground: Ground): Mesh {
        val side = draft.kind.side.toFloat() / METRE
        if (!(side.isFinite() && side > 1f)) return Mesh.EMPTY
        val meshes = ArrayList<Mesh>()
        val reach = when (draft.kind) {
            CityPlacedBuildingKind.PARK -> LandValueRules.PARK_REACH
            CityPlacedBuildingKind.SCHOOL, CityPlacedBuildingKind.HOSPITAL -> LandValueRules.CIVIC_REACH
            else -> null
        }
        if (reach != null) {
            val style = if (draft.isRefused) CatchmentStyle.PLACEMENT_INVALID else CatchmentStyle.SELECTED_STATION
            meshes.add(catchmentRing(draft.centre, space, ground, style, reach.toFloat() / METRE))
        }
        meshes.add(buildingVolume(draft.kind, draft.centre, space, ground, if (draft.isRefused) VolumeStyle.INVALID else VolumeStyle.VALID))
        if (draft.cleared.isNotEmpty()) {
            val out = Builder()
            val fill = paint(0xFFA834u, 96u, 36u)
            val line = paint(0xFFD27Du, 240u, 100u)
            for (cell in draft.cleared) {
                val lot = cityBuilding(world, cell).map { corner ->
                    val at = flat(space, corner.x, corner.y)
                    Point(at.x, ground.height(at.x, at.z) + 0.65f, at.z)
                }
                out.quad(lot[0], lot[1], lot[2], lot[3], fill)
                out.loop(lot, line)
            }
            meshes.add(out.mesh())
        }
        return Mesh.merging(meshes)
    }

    /** The corners of the square the city building of [cell] stands on (`PlanRect.cityBuilding(row:column:in:)`). */
    internal fun cityBuilding(world: GameWorldEngine.GameWorld, cell: LandBlockPosition): List<CatalogPlanPoint> {
        val side = cityBuildingSide(world, cell)
        val inset = (LandBlocksEngine.CELL_LENGTH - side) / 2L
        val minX = cell.column * LandBlocksEngine.CELL_LENGTH + inset
        val minY = cell.row * LandBlocksEngine.CELL_LENGTH + inset
        return listOf(
            CatalogPlanPoint(minX, minY),
            CatalogPlanPoint(minX + side, minY),
            CatalogPlanPoint(minX + side, minY + side),
            CatalogPlanPoint(minX, minY + side),
        )
    }

    /** `GameWorld.cityBuildingSide(row:column:)`: by its density, or the one the city would put up there. */
    private fun cityBuildingSide(world: GameWorldEngine.GameWorld, cell: LandBlockPosition): Long {
        if (!world.cityFootprints) return CompanyBldgRules.CITY_BUILDING_SIDE
        val density = world.buildings.building(cell.row, cell.column)?.density
            ?: world.land.cell(cell.row, cell.column)?.let { land ->
                val use = CityBuildingUse.entries.first { it.rawValue == land.use.rawValue }
                CityBuilding.fitting(CityBuildingLandCell(land.row, land.column, use, land.residents, land.jobs), 1L).density
            }
            ?: CityBuildingDensity.D1
        return CompanyBldgRules.cityBuildingSide(BuildingSaleBuildingDensity.entries[density.ordinal])
    }

    private enum class VolumeStyle(val wall: Paint, val roof: Paint, val line: Paint, val storey: Paint) {
        VALID(paint(0x2CF0B5u, 84u, 30u), paint(0x2CF0B5u, 132u, 46u), paint(0x88FFE0u, 248u, 105u), paint(0x88FFE0u, 135u, 48u)),
        INVALID(paint(0xFF4D3Du, 88u, 34u), paint(0xFF4D3Du, 138u, 50u), paint(0xFF8A7Au, 248u, 110u), paint(0xFF8A7Au, 135u, 48u)),
        JUST_BUILT(paint(0x78C8DCu, 156u, 48u), paint(0x8FD8EAu, 196u, 62u), paint(0xD8F8FFu, 245u, 92u), paint(0xD8F8FFu, 135u, 48u)),
    }

    private fun estimatedHeight(kind: CityPlacedBuildingKind): Float = when (kind) {
        CityPlacedBuildingKind.PARK, CityPlacedBuildingKind.AMUSEMENT_PARK, CityPlacedBuildingKind.LEISURE_FARM -> 3f
        CityPlacedBuildingKind.NIGHT_MARKET, CityPlacedBuildingKind.MORNING_MARKET -> 4.2f
        else -> most(4.5f, kind.floors.toFloat() * 3.4f)
    }

    private fun buildingVolume(kind: CityPlacedBuildingKind, centre: CatalogPlanPoint, space: Space, ground: Ground, style: VolumeStyle): Mesh {
        val base = flat(space, centre.x, centre.y)
        val half = kind.side.toFloat() / METRE * 0.5f
        val height = estimatedHeight(kind)
        val x0 = base.x - half
        val x1 = base.x + half
        val z0 = base.z - half
        val z1 = base.z + half
        val lowest = least(
            least(ground.height(x0, z0), ground.height(x1, z0)),
            least(ground.height(x1, z1), ground.height(x0, z1)),
        )
        val foot = most(ground.height(base.x, base.z), lowest) + 0.35f
        fun square(y: Float): List<Point> = listOf(Point(x0, y, z0), Point(x1, y, z0), Point(x1, y, z1), Point(x0, y, z1))
        val bottom = square(foot)
        val top = square(foot + height)
        val out = Builder()
        out.quad(bottom[0], bottom[1], bottom[2], bottom[3], style.roof)
        out.quad(top[0], top[1], top[2], top[3], style.roof)
        for (i in 0 until 4) {
            val j = (i + 1) % 4
            out.quad(bottom[i], bottom[j], top[j], top[i], style.wall)
        }
        out.loop(bottom, style.line)
        out.loop(top, style.line)
        for (i in 0 until 4) out.line(bottom[i], top[i], style.line)
        // A band every two storeys, or three from ten on, so its height reads.
        val floors = kind.floors.toInt()
        if (floors >= 4) {
            val step = if (floors >= 10) 3 else 2
            for (floor in step until floors step step) out.loop(square(foot + height * (floor.toFloat() / floors.toFloat())), style.storey)
        }
        return out.mesh()
    }

    // endregion

    // region What was just built

    /**
     * The tracks, platforms and buildings of [world] that the drawn [renderedWorld]
     * does not have yet. Decision 2454: a line bought is hundreds of kilometres at
     * once, so its track has a corner every [PENDING_STEP] round [centre] (what the
     * camera looks at), every [PENDING_FAR_STEP] past [PENDING_NEAR], without
     * sleepers and piers there, and at most [most] triangles in all, the
     * nearest first.
     */
    fun pendingBuilt(
        world: GameWorldEngine.GameWorld,
        renderedWorld: GameWorldEngine.GameWorld,
        centre: CatalogPlanPoint,
        space: Space,
        ground: Ground,
        most: Int = PENDING_MOST,
    ): Mesh {
        val drawnEdges = renderedWorld.network.edges.mapTo(LinkedHashSet()) { it.id }
        val drawnPlatforms = LinkedHashSet(renderedWorld.network.platforms)
        val drawnBuildings = renderedWorld.placedBuildings.mapTo(LinkedHashSet()) { it.id }
        val edges = world.network.edges.filter { it.id !in drawnEdges }
        val platforms = world.network.platforms.filter { it !in drawnPlatforms }

        fun away(id: TrackEdgeID): Double? {
            val edge = world.network.edge(id) ?: return null
            val from = world.network.node(edge.from) ?: return null
            val to = world.network.node(edge.to) ?: return null
            return distance(centre, from.position, to.position)
        }

        // The nearest first, while there is room; an edge before a platform as near.
        class Waiting(val index: Int, val away: Double, val isPlatform: Boolean)
        val waiting = edges.mapIndexedNotNull { i, edge -> away(edge.id)?.let { Waiting(i, it, false) } } +
            platforms.mapIndexedNotNull { i, platform -> away(platform.edge)?.let { Waiting(i, it, true) } }
        val tracks = java.util.TreeMap<Int, Pair<List<WorldCoordinate>, Boolean>>()
        val decks = java.util.TreeSet<Int>()
        var triangles = 0
        for (item in waiting.sortedWith(compareBy({ it.away }, { it.isPlatform }, { it.index }))) {
            val taken: Int
            if (item.isPlatform) {
                taken = (platforms[item.index].let { deckSamples(it.start, it.end) } - 1) * 4
                if (triangles + taken > most) break
                decks.add(item.index)
            } else {
                val points = world.network.geometry(edges[item.index].id)?.points ?: continue
                if (points.size < 2) continue
                val isNear = item.away <= PENDING_NEAR.toDouble()
                val corners = thinned(points, if (isNear) PENDING_STEP else PENDING_FAR_STEP)
                taken = (corners.size - 1) * 4
                if (triangles + taken > most) break
                tracks[item.index] = corners to isNear
            }
            triangles += taken
        }

        val meshes = ArrayList<Mesh>()
        for ((points, isNear) in tracks.values) {
            meshes.add(trackRibbon(points, SINGLE_TRACK_WIDTH, true, space, ground, isNear, isNear, RibbonStyle.JUST_BUILT))
        }
        val deck = paint(0x78C8DCu, 185u, 60u)
        val line = paint(0xD8F8FFu, 245u, 96u)
        for (platform in decks.map { platforms[it] }) {
            val geometry = world.network.geometry(platform.edge) ?: continue
            val points = deckLine(geometry, platform.start, platform.end, space)
            val (left, right) = offsetBand(points, -4.6f, 4.6f)
            val out = Builder()
            for (i in 0 until points.size - 1) {
                out.quad(left[i], right[i], right[i + 1], left[i + 1], deck)
                out.line(left[i], left[i + 1], line)
                out.line(right[i], right[i + 1], line)
                out.visibleLine(raised(left[i], CANOPY_HEIGHT), raised(left[i + 1], CANOPY_HEIGHT), line)
                out.visibleLine(raised(right[i], CANOPY_HEIGHT), raised(right[i + 1], CANOPY_HEIGHT), line)
            }
            meshes.add(out.mesh())
        }
        for (building in world.placedBuildings) {
            if (building.id in drawnBuildings) continue
            meshes.add(buildingVolume(building.kind, building.centre, space, ground, VolumeStyle.JUST_BUILT))
        }
        return Mesh.merging(meshes)
    }

    /** [points] without those nearer than [step] metres to the last one kept; both ends stay. */
    internal fun thinned(points: List<WorldCoordinate>, step: Float): List<WorldCoordinate> {
        if (points.size <= 2) return points
        val least = step.toLong() * WorldCoordinate.UNITS_PER_METRE
        val kept = arrayListOf(points.first())
        for (point in points.subList(1, points.size - 1)) {
            val dx = point.x - kept.last().x
            val dy = point.y - kept.last().y
            if (dx * dx + dy * dy >= least * least) kept.add(point)
        }
        kept.add(points.last())
        return kept
    }

    /** How far [centre] is, seen from above in metres, from the straight line between [from] and [to]. */
    internal fun distance(centre: CatalogPlanPoint, from: WorldCoordinate, to: WorldCoordinate): Double {
        val ax = (from.x - centre.x).toDouble()
        val ay = (from.y - centre.y).toDouble()
        val dx = (to.x - from.x).toDouble()
        val dy = (to.y - from.y).toDouble()
        val square = dx * dx + dy * dy
        val share = if (square > 0) minOf(1.0, maxOf(0.0, -(ax * dx + ay * dy) / square)) else 0.0
        val x = ax + dx * share
        val y = ay + dy * share
        return kotlin.math.sqrt(x * x + y * y) / WorldCoordinate.UNITS_PER_METRE.toDouble()
    }

    // endregion

    // region A track being laid

    /** What of `NetworkPreview` this reads. */
    data class TrackDraft(
        val points: List<WorldCoordinate>,
        val problem: String? = null,
        val cost: Money? = null,
        /** Whether a traced stretch is laid double; `null` for one not traced. */
        val tracedDouble: Boolean? = null,
        val crossovers: List<List<WorldCoordinate>> = emptyList(),
        /** The rest of a traced stretch that would not be built. */
        val unbuilt: List<WorldCoordinate> = emptyList(),
    )

    /** The guide between two picked ends until the draft is worked out. */
    fun pendingGuide(start: WorldCoordinate, end: WorldCoordinate, space: Space, ground: Ground): Mesh = Mesh.merging(
        listOf(
            trackRibbon(listOf(start, end), SINGLE_TRACK_WIDTH * 0.75f, true, space, ground, false),
            trackBeacon(start, space, ground),
            trackBeacon(end, space, ground),
        ),
    )

    /** The halo and the upright beacon at an end of a stretch. */
    fun trackBeacon(coordinate: WorldCoordinate, space: Space, ground: Ground, isValid: Boolean = true): Mesh {
        val flat = flat(space, coordinate.x, coordinate.y)
        val groundY = ground.height(flat.x, flat.z)
        val railY = most(coordinate.z.toFloat() / METRE + RAIL_LIFT, groundY + 0.45f)
        val hex = if (isValid) 0x36E8FFu else 0xFF5A47u
        val line = paint(hex, 245u, 115u)
        val fill = paint(hex, 96u, 40u)
        val out = Builder()
        out.line(Point(flat.x, least(groundY, railY), flat.z), Point(flat.x, railY + 14f, flat.z), line)
        val segments = 24
        val step = PI_FLOAT * 2f / segments.toFloat()
        fun circle(radius: Float): List<Point> = List(segments) { i ->
            val angle = i.toFloat() * step
            Point(flat.x + cosf(angle) * radius, railY + 0.25f, flat.z + sinf(angle) * radius)
        }
        val middle = Point(flat.x, railY + 0.25f, flat.z)
        val inner = circle(4.5f)
        val outer = circle(9f)
        for (i in 0 until segments) {
            val j = (i + 1) % segments
            out.triangle(middle, inner[i], inner[j], fill)
            out.line(inner[i], inner[j], line)
            out.line(outer[i], outer[j], line)
        }
        return out.mesh()
    }

    /** The whole ghost of a track: its ribbon, its crossovers, the rest that would not be built, and a beacon at each end. */
    fun trackPreview(draft: TrackDraft, space: Space, ground: Ground, isDouble: Boolean = false): Mesh {
        if (draft.points.size < 2) return Mesh.EMPTY
        val isValid = draft.problem == null && draft.cost != null
        val width = if (draft.tracedDouble ?: isDouble) DOUBLE_TRACK_WIDTH else SINGLE_TRACK_WIDTH
        val meshes = arrayListOf(trackRibbon(draft.points, width, isValid, space, ground, true))
        for (crossover in draft.crossovers) {
            if (crossover.size >= 2) meshes.add(trackRibbon(crossover, SINGLE_TRACK_WIDTH * 0.85f, isValid, space, ground, false))
        }
        if (draft.unbuilt.size >= 2) meshes.add(trackRibbon(draft.unbuilt, SINGLE_TRACK_WIDTH, false, space, ground, false))
        meshes.add(trackBeacon(draft.points.first(), space, ground, isValid))
        meshes.add(trackBeacon(draft.points.last(), space, ground, isValid))
        return Mesh.merging(meshes)
    }

    internal enum class RibbonStyle { GHOST, JUST_BUILT }

    internal fun trackRibbon(
        coordinates: List<WorldCoordinate>,
        width: Float,
        isValid: Boolean,
        space: Space,
        ground: Ground,
        drawsPiers: Boolean,
        drawsSleepers: Boolean = true,
        style: RibbonStyle = RibbonStyle.GHOST,
    ): Mesh {
        val points = coordinates.map { coordinate ->
            val flat = flat(space, coordinate.x, coordinate.y)
            Point(flat.x, coordinate.z.toFloat() / METRE + RAIL_LIFT + 0.25f, flat.z)
        }
        return ribbon(points, width, isValid, ground, drawsPiers, drawsSleepers, style)
    }

    /**
     * The ribbon itself through scene points: a track's, and without sleepers a
     * road's, a boat's or a cable car's. A tunnel shows more through the
     * ground; a viaduct has piers down to it.
     */
    internal fun ribbon(
        points: List<Point>,
        width: Float,
        isValid: Boolean,
        ground: Ground,
        drawsPiers: Boolean,
        drawsSleepers: Boolean = true,
        style: RibbonStyle = RibbonStyle.GHOST,
    ): Mesh {
        if (points.size < 2) return Mesh.EMPTY
        val (left, right) = offsetBand(points, -(width * 0.5f), width * 0.5f)
        val isJustBuilt = style == RibbonStyle.JUST_BUILT
        val fillHex = if (isJustBuilt) 0x6BBED0u else if (isValid) 0x2CE6A8u else 0xFF4D3Du
        val lineHex = if (isJustBuilt) 0xE2FAFFu else if (isValid) 0x7EFFE0u else 0xFF8A7Au
        val pier = paint(if (isJustBuilt) 0xA8C4D0u else if (isValid) 0x4FD1FFu else 0xFF6B57u, 220u, 80u)
        var travelled = 0f
        var nextSleeper = SLEEPER_SPACING_METRES * 0.5f
        var nextPier = PIER_SPACING_METRES * 0.5f
        val out = Builder()
        for (i in 0 until points.size - 1) {
            val p0 = points[i]
            val p1 = points[i + 1]
            val middleY = (p0.y + p1.y) * 0.5f
            val groundY = ground.height((p0.x + p1.x) * 0.5f, (p0.z + p1.z) * 0.5f)
            val isTunnel = middleY < groundY - 1.5f
            val isElevated = middleY > groundY + 2.5f
            val alpha = if (isJustBuilt) (if (isTunnel) 96u else 196u) else if (isTunnel) 86u else 124u
            val line = paint(lineHex, 245u, if (isTunnel) 168u else 96u)
            out.quad(left[i], right[i], right[i + 1], left[i + 1], paint(fillHex, alpha, if (isTunnel) 96u else 44u))
            out.line(left[i], left[i + 1], line)
            out.line(right[i], right[i + 1], line)
            val dx = p1.x - p0.x
            val dz = p1.z - p0.z
            val length = sqrtf(dx * dx + dz * dz)
            if (!(length > 0.01f)) continue
            while (drawsSleepers && nextSleeper <= travelled + length) {
                val t = (nextSleeper - travelled) / length
                out.line(raised(between(left[i], left[i + 1], t), 0.05f), raised(between(right[i], right[i + 1], t), 0.05f), line)
                nextSleeper += SLEEPER_SPACING_METRES
            }
            while (nextPier <= travelled + length) {
                if (drawsPiers && isElevated) {
                    val top = between(p0, p1, (nextPier - travelled) / length)
                    val foot = ground.height(top.x, top.z)
                    if (top.y > foot + 2f) out.line(top, Point(top.x, foot, top.z), pier)
                }
                nextPier += PIER_SPACING_METRES
            }
            travelled += length
        }
        return out.mesh()
    }

    private fun between(a: Point, b: Point, t: Float): Point = Point(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, a.z + (b.z - a.z) * t)

    /** The lines [to] metres to one side of [points] and [from] metres to it, square to the way through each point's neighbours. */
    private fun offsetBand(points: List<Point>, from: Float, to: Float): Pair<List<Point>, List<Point>> {
        val left = ArrayList<Point>(points.size)
        val right = ArrayList<Point>(points.size)
        for ((i, p) in points.withIndex()) {
            val before = points[maxOf(0, i - 1)]
            val after = points[minOf(points.size - 1, i + 1)]
            val dx = after.x - before.x
            val dz = after.z - before.z
            val length = sqrtf(dx * dx + dz * dz)
            val hasWay = length > 1e-4f
            val nx = if (hasWay) -dz / length else 1f
            val nz = if (hasWay) dx / length else 0f
            left.add(Point(p.x + nx * to, p.y, p.z + nz * to))
            right.add(Point(p.x + nx * from, p.y, p.z + nz * from))
        }
        return left to right
    }

    // endregion

    // region The cards of a pier and of a cable car's station

    /** `FerryText.name(_:in:)`. */
    internal fun ferryName(route: Long, language: DisplayLanguage): String = language.pick("Ferry $route", "渡輪 $route", "フェリー $route")

    /** `CablewayText.name(_:in:)`. */
    internal fun cablewayName(cableway: CablewayEngine.Cableway, language: DisplayLanguage): String =
        if (cableway.kind == CablewayEngine.Kind.FUNICULAR) {
            language.pick("Funicular ${cableway.id}", "纜索鐵路 ${cableway.id}", "ケーブルカー${cableway.id}")
        } else {
            language.pick("Cable car ${cableway.id}", "纜車 ${cableway.id}", "ロープウェイ${cableway.id}")
        }

    /** `BusService.averageMinutes`: the planned minutes between boats; a schedule's at the daytime peak. */
    internal fun averageMinutes(service: BusRouteEngine.BusService): Long =
        if (service is BusRouteEngine.BusService.Schedule) service.peak else service.minutesApart

    private fun transferText(world: GameWorldEngine.GameWorld, station: StationID?, language: DisplayLanguage): String? =
        station?.let { GameWorldEngine.station(world, it) }?.let {
            language.pick("Transfer: ${it.name}", "轉乘：${it.name}", "乗り換え：${it.name}")
        }

    /** The card of a tapped pier of [route]. */
    fun inspectFerryPier(
        route: FerryEngine.FerryRoute,
        pier: CatalogPlanPoint,
        world: GameWorldEngine.GameWorld,
        space: Space,
        ground: Ground,
        language: DisplayLanguage,
    ): Card {
        val minutes = averageMinutes(route.service)
        val piers = route.piers.size
        return stopCard(
            id = "ferry-pier-${route.id}-${pier.x}-${pier.y}",
            title = ferryName(route.id, language),
            label = language.pick("Ferry Pier", "渡輪碼頭", "フェリー乗り場"),
            metrics = language.pick(
                "$piers piers · every $minutes min · ${route.boats} boats",
                "$piers 座碼頭 · 每 $minutes 分 · ${route.boats} 艘船",
                "乗り場${piers}か所 · ${minutes}分間隔 · ${route.boats}隻",
            ),
            floors = 1,
            height = 4.5f,
            side = 10f,
            at = flat(space, pier.x, pier.y),
            ground = ground,
            station = route.transfer?.let { StationID(it.station) },
            world = world,
            language = language,
        )
    }

    /** The card of a tapped station of [cableway]. */
    fun inspectCablewayStop(
        cableway: CablewayEngine.Cableway,
        stop: CatalogPlanPoint,
        world: GameWorldEngine.GameWorld,
        space: Space,
        ground: Ground,
        language: DisplayLanguage,
    ): Card {
        val boarding = cableway.stops.count { it.boards }
        val kind = if (cableway.kind == CablewayEngine.Kind.AERIAL) {
            language.pick("Gondola", "空中纜車", "ゴンドラ")
        } else {
            language.pick("Funicular", "登山纜車", "ケーブルカー")
        }
        return stopCard(
            id = "cableway-stop-${cableway.id}-${stop.x}-${stop.y}",
            title = cablewayName(cableway, language),
            label = language.pick("Cableway", "纜車站", "ロープウェイ"),
            metrics = language.pick("$kind · $boarding stations", "$kind · $boarding 座車站", "$kind · ${boarding}駅"),
            floors = 2,
            height = 6.5f,
            side = 12f,
            at = flat(space, stop.x, stop.y),
            ground = ground,
            station = cableway.transfer?.let { StationID(it.station) },
            world = world,
            language = language,
        )
    }

    private fun stopCard(
        id: String,
        title: String,
        label: String,
        metrics: String,
        floors: Int,
        height: Float,
        side: Float,
        at: Point,
        ground: Ground,
        station: StationID?,
        world: GameWorldEngine.GameWorld,
        language: DisplayLanguage,
    ): Card {
        val y = ground.height(at.x, at.z)
        return Card(
            id = id,
            title = title,
            category = Category.TRANSPORT,
            categoryLabel = label,
            floors = floors,
            floorsEstimated = false,
            heightMetres = height,
            metricsText = metrics,
            subtitle = transferText(world, station, language),
            anchor = Point(at.x, y + height, at.z),
            wireframe = Map3DBuildingInspectionEngine.buildWireframe(
                Map3DBuildingInspectionEngine.rectangleFootprint(at.x, at.z, side, side),
                y,
                height,
            ),
            linkedStationID = station,
        )
    }

    // endregion

    // region The pins over the stops (`Map3DTransitMarks`)

    /** What a pin stands for. Of two on one spot the lower [priority] is shown. */
    sealed interface Target {
        val priority: Int

        data class RailStation(val station: StationID) : Target {
            override val priority: Int get() = 0
        }

        data class BusStop(val route: Long, val point: CatalogPlanPoint) : Target {
            override val priority: Int get() = 3
        }

        data class FerryPier(val route: Long, val point: CatalogPlanPoint) : Target {
            override val priority: Int get() = 1
        }

        data class CablewayStop(val cableway: Long, val point: CatalogPlanPoint) : Target {
            override val priority: Int get() = 2
        }
    }

    data class Anchor(val id: String, val target: Target, val label: String, val lineID: GameWorldEngine.LineID?, val position: Point)

    /** A pin on the screen; [named] shows its name beside it. */
    data class Placed(val anchor: Anchor, val x: Float, val y: Float, val named: Boolean) {
        val id: String get() = anchor.id
    }

    /** The most pins at once, in all and of each kind. */
    const val MAX_TOTAL_VISIBLE: Int = 16
    const val MAX_RAIL_VISIBLE: Int = 8
    const val MAX_BUS_VISIBLE: Int = 10
    const val MAX_FERRY_VISIBLE: Int = 6
    const val MAX_CABLEWAY_VISIBLE: Int = 6

    /** The least between two pins, points. */
    const val MIN_SEPARATION_POINTS: Float = 26f

    /** From how near and how far of the eye each is shown, and named, metres; a station's not close up, where its platforms are seen. */
    const val RAIL_MIN_DISTANCE: Float = 550f
    const val RAIL_NAMED_MAX_DISTANCE: Float = 2_400f
    const val RAIL_MAX_DISTANCE: Float = 3_600f
    const val BUS_NAMED_MAX_DISTANCE: Float = 650f
    const val BUS_MAX_DISTANCE: Float = 1_800f
    const val FERRY_NAMED_MAX_DISTANCE: Float = 1_100f
    const val FERRY_MAX_DISTANCE: Float = 2_600f
    const val CABLEWAY_NAMED_MAX_DISTANCE: Float = 1_100f
    const val CABLEWAY_MAX_DISTANCE: Float = 2_600f

    /** A pin over every station, bus stop, pier and cable car's station of the player's. */
    fun anchors(
        world: GameWorldEngine.GameWorld,
        space: Space,
        ground: Ground,
        busRoads: BusRoads? = null,
        realBuses: RealBuses? = null,
        language: DisplayLanguage,
    ): List<Anchor> {
        val result = ArrayList<Anchor>()
        val isReal = Map3DBuildingInspectionEngine.frame(world) != null
        fun line(station: StationID?): GameWorldEngine.LineID? =
            station?.let { id -> world.lines.firstOrNull { id in it.stops }?.id }
        fun add(id: String, target: Target, label: String, line: GameWorldEngine.LineID?, at: CatalogPlanPoint, lift: Float) {
            val flat = flat(space, at.x, at.y)
            result.add(Anchor(id, target, label, line, Point(flat.x, ground.height(flat.x, flat.z) + lift, flat.z)))
        }
        for (station in world.stations) {
            if (station.isDepot) continue
            add("rail-${station.id.rawValue}", Target.RailStation(station.id), station.name, line(station.id), station.location, 18f)
        }
        for (record in world.busRoutes) {
            val route = BusRouteEngine.BusRoute.fromJson(record.raw)
            val line = line(route.station?.let { StationID(it) })
            val fallback = Map3DBuildingInspectionEngine.routeName(route.id, route.station == null, language)
            Map3DBuildingInspectionEngine.stopPoints(route, world, busRoads).forEachIndexed { index, stop ->
                val realName = if (isReal) realBuses?.nearestStopName(stop, 80.0) else null
                add("bus-${route.id}-$index", Target.BusStop(route.id, stop), realName ?: "$fallback #${index + 1}", line, stop, 8f)
            }
        }
        for (record in world.ferryRoutes) {
            val route = FerryEngine.FerryRoute.fromJson(record.raw)
            val name = ferryName(route.id, language)
            val line = line(route.transfer?.let { StationID(it.station) })
            route.piers.forEachIndexed { index, pier ->
                val point = BusRouteEditorEngine.middle(pier)
                val label = if (route.piers.size > 1) "$name #${index + 1}" else name
                add("ferry-${route.id}-$index", Target.FerryPier(route.id, point), label, line, point, 11f)
            }
        }
        for (record in world.cableways) {
            val cableway = CablewayEngine.Cableway.fromJson(record.raw)
            val name = cablewayName(cableway, language)
            val line = line(cableway.transfer?.let { StationID(it.station) })
            // An angle station boards no one.
            cableway.stops.filter { it.boards }.forEachIndexed { index, stop ->
                val point = BusRouteEditorEngine.middle(stop.cell)
                add("cable-${cableway.id}-${index + 1}", Target.CablewayStop(cableway.id, point), "$name #${index + 1}", line, point, 14f)
            }
        }
        return result
    }

    /** From how near to how far a kind of pin is shown, to where it is named, and the most of it. */
    private class Reach(val from: Float, val to: Float, val namedTo: Float, val most: Int)

    private fun reach(target: Target): Reach = when (target) {
        is Target.RailStation -> Reach(RAIL_MIN_DISTANCE, RAIL_MAX_DISTANCE, RAIL_NAMED_MAX_DISTANCE, MAX_RAIL_VISIBLE)
        is Target.BusStop -> Reach(0f, BUS_MAX_DISTANCE, BUS_NAMED_MAX_DISTANCE, MAX_BUS_VISIBLE)
        is Target.FerryPier -> Reach(0f, FERRY_MAX_DISTANCE, FERRY_NAMED_MAX_DISTANCE, MAX_FERRY_VISIBLE)
        is Target.CablewayStop -> Reach(0f, CABLEWAY_MAX_DISTANCE, CABLEWAY_NAMED_MAX_DISTANCE, MAX_CABLEWAY_VISIBLE)
    }

    /** The pins [camera] shows: by kind, then the nearest first, each clear of those before it. */
    fun layout(
        anchors: List<Anchor>,
        camera: Camera,
        clearTop: Float = 96f,
        clearBottom: Float = 76f,
        clearLeading: Float = 18f,
        clearTrailing: Float = 18f,
        totalLimit: Int = MAX_TOTAL_VISIBLE,
    ): List<Placed> {
        if (anchors.isEmpty() || totalLimit <= 0 || !(camera.viewport.width > 0f && camera.viewport.height > 0f)) return emptyList()
        val matrix = camera.viewProjection
        val eye = camera.eye
        val maxX = camera.viewport.width - clearTrailing
        val maxY = camera.viewport.height - clearBottom
        val candidates = anchors.mapNotNull { anchor ->
            val distance = (anchor.position - eye).length
            val reach = reach(anchor.target)
            if (!(distance >= reach.from && distance <= reach.to)) return@mapNotNull null
            val at = camera.screenPoint(anchor.position, matrix) ?: return@mapNotNull null
            if (!(at.x >= clearLeading && at.x <= maxX && at.y >= clearTop && at.y <= maxY)) return@mapNotNull null
            distance to Placed(anchor, rounded(at.x), rounded(at.y), distance <= reach.namedTo)
        }.sortedWith(compareBy<Pair<Float, Placed>> { it.second.anchor.target.priority }.thenBy { it.first })
        val placed = ArrayList<Placed>()
        val counts = IntArray(4)
        for ((_, pin) in candidates) {
            if (placed.size >= totalLimit) break
            val target = pin.anchor.target
            if (counts[target.priority] >= reach(target).most) continue
            val overlaps = placed.any { other ->
                val dx = other.x - pin.x
                val dy = other.y - pin.y
                dx * dx + dy * dy < MIN_SEPARATION_POINTS * MIN_SEPARATION_POINTS
            }
            if (overlaps) continue
            placed.add(pin)
            counts[target.priority] += 1
        }
        return placed
    }

    // endregion
}
