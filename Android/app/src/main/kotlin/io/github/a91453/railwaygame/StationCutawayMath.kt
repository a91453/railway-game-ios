package io.github.a91453.railwaygame

import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

// Decision 1853 (Android port of decision 1825's `Map3DStationCutaway`): the
// rules of the station cutaway, a view that takes a station of several storeys
// apart: one storey alone, the storeys drawn apart, a cut through them, the
// walks through the station and its labels. Pure Kotlin values and functions
// (no Android, Compose or Filament types), so the JVM tests run them as they
// are; the numbers and the names are `Map3DStationCutaway.swift`'s. Nothing
// here is saved and nothing changes the game. The view uploads each piece's
// mesh once and asks [StationCutaway.Plan] what to draw, where and in which
// order: no switch, slider or cut builds geometry again.

/** The station cutaway's rules. Metres; x east, y up from the street, z south. */
object StationCutaway {

    /** A place, or a way. */
    data class Point(val x: Float, val y: Float, val z: Float) {
        operator fun plus(o: Point) = Point(x + o.x, y + o.y, z + o.z)
        operator fun minus(o: Point) = Point(x - o.x, y - o.y, z - o.z)
        operator fun times(k: Float) = Point(x * k, y * k, z * k)
        fun dot(o: Point): Float = x * o.x + y * o.y + z * o.z
        val length: Float get() = sqrt(dot(this))
        val normalized: Point? get() = length.let { if (it.isFinite() && it > 0f) times(1f / it) else null }
        fun raised(by: Float) = Point(x, y + by, z)
        internal val isPlace: Boolean get() = x.isFinite() && y.isFinite() && z.isFinite()
    }

    // region Storeys

    /** A storey by the code on its sign; a station may have others than these five. */
    @JvmInline
    value class StoreyID(val code: String) {
        companion object {
            /** The street: the exits' shelters. */
            val GROUND = StoreyID("GL")
            /** The hall that stands on the street. */
            val HALL = StoreyID("1F")
            val B1 = StoreyID("B1")
            val B2 = StoreyID("B2")
            val B3 = StoreyID("B3")
        }
    }

    /** An upright box. */
    class Bounds private constructor(val minimum: Point, val maximum: Point, @Suppress("UNUSED_PARAMETER") sorted: Unit) {
        /** The box between two opposite corners, in either order. */
        constructor(a: Point, b: Point) : this(
            Point(min(a.x, b.x), min(a.y, b.y), min(a.z, b.z)),
            Point(max(a.x, b.x), max(a.y, b.y), max(a.z, b.z)),
            Unit,
        )

        val centre: Point get() = (minimum + maximum) * 0.5f

        fun raised(by: Float) = Bounds(minimum.raised(by), maximum.raised(by))

        fun union(o: Bounds) = Bounds(
            Point(min(minimum.x, o.minimum.x), min(minimum.y, o.minimum.y), min(minimum.z, o.minimum.z)),
            Point(max(maximum.x, o.maximum.x), max(maximum.y, o.maximum.y), max(maximum.z, o.maximum.z)),
        )

        /** The least of [normal]·p over the box. */
        internal fun low(normal: Point): Float = normal.dot(
            Point(
                if (normal.x < 0) maximum.x else minimum.x,
                if (normal.y < 0) maximum.y else minimum.y,
                if (normal.z < 0) maximum.z else minimum.z,
            ),
        )

        /** The most of [normal]·p over the box. */
        internal fun high(normal: Point): Float = normal.dot(
            Point(
                if (normal.x < 0) minimum.x else maximum.x,
                if (normal.y < 0) minimum.y else maximum.y,
                if (normal.z < 0) minimum.z else maximum.z,
            ),
        )

        override fun equals(other: Any?) = other is Bounds && minimum == other.minimum && maximum == other.maximum
        override fun hashCode() = 31 * minimum.hashCode() + maximum.hashCode()
        override fun toString() = "Bounds($minimum, $maximum)"
    }

    /** One storey of a station. */
    class Storey(
        val id: StoreyID,
        /**
         * Its place from the top: the street 0, the first storey under it -1.
         * Storeys that stand beside each other share one, and move together
         * when the station is drawn apart.
         */
        val level: Int,
        /** Where people walk. */
        val floor: Float,
        /** Everything that belongs to it, its stairs up to the next storey included. */
        val bounds: Bounds,
        lift: Float = 0f,
    ) {
        /** How far it moves up when the station is fully apart. */
        val lift: Float = if (lift.isFinite()) lift else 0f

        fun lifted(lift: Float) = Storey(id, level, floor, bounds, lift)
    }

    // endregion

    // region Parts

    /** The five switches a player has over the parts. */
    enum class PartToggle {
        /** Ceilings and roofs. */
        COVERS,
        WALLS,
        COLUMNS,
        /** Stairs, escalators and lifts. */
        VERTICAL,
        SHOPS,
    }

    /**
     * What a piece of the station is. [toggle] is the switch that puts it
     * away, `null` for what always stays. The order breaks ties in
     * [Plan.drawOrder].
     */
    enum class Part(val toggle: PartToggle?) {
        SLAB(null),
        WALL(PartToggle.WALLS),
        COLUMN(PartToggle.COLUMNS),
        CEILING(PartToggle.COVERS),
        PLATFORM(null),
        VERTICAL(PartToggle.VERTICAL),
        GATE(null),
        ROOF(PartToggle.COVERS),
        ROOM(null),
        SIGN(null),
        MALL(PartToggle.SHOPS);

        /** Whether it covers a storey from above, and so is lifted off the one storey a player looks into. */
        val isCover: Boolean get() = toggle == PartToggle.COVERS

        companion object {
            /**
             * The part a station model's group belongs to, by the middle of
             * its `storey|part|material` name; `null` for what a view does not
             * take from the model (its trains, people, track, tunnels, ground).
             */
            fun ofModel(name: String): Part? = when (name) {
                "slab" -> SLAB
                "wall", "dwall" -> WALL
                "col" -> COLUMN
                "ceil", "mep" -> CEILING
                "plat" -> PLATFORM
                "vert" -> VERTICAL
                "gate" -> GATE
                "roof" -> ROOF
                "room", "furn", "pav" -> ROOM
                "sign" -> SIGN
                "mall" -> MALL
                else -> null
            }
        }
    }

    /**
     * One mesh of the station: a part of a storey, all opaque or all of one
     * opacity. A storey's glass that stands on two sides of it is best two
     * pieces, so that each is put in its own place in the order.
     */
    class Piece(
        val storey: StoreyID,
        val part: Part,
        /** Where it stands before anything moves. */
        val bounds: Bounds,
        opacity: Float = 1f,
    ) {
        /** 1 is opaque. One outside 0–1 counts as its nearest end, one that is not a number as opaque. */
        val opacity: Float = if (opacity.isNaN()) 1f else opacity.coerceIn(0f, 1f)
        val isTranslucent: Boolean get() = opacity < 1f
    }

    // endregion

    // region The cut

    /** A plane that cuts the station: what lies before it is not drawn. */
    data class ClipPlane(
        /** One metre long, towards what stays. */
        val normal: Point,
        val offset: Float,
    ) {
        enum class Side { KEPT, CROSSED, REMOVED }

        /** How far behind the plane [p] is; negative for what is cut away. */
        fun distance(p: Point): Float = normal.dot(p) - offset
        fun keeps(p: Point): Boolean = distance(p) >= 0f

        /** As the shader takes it: `dot(vector, (p, 1)) >= 0` stays. */
        val vector: FloatArray get() = floatArrayOf(normal.x, normal.y, normal.z, -offset)

        /** Whether the plane leaves [bounds] whole, cuts through it or takes it away. */
        fun side(bounds: Bounds): Side = when {
            bounds.low(normal) >= offset -> Side.KEPT
            bounds.high(normal) <= offset -> Side.REMOVED
            else -> Side.CROSSED
        }
    }

    /** Which way a cut goes through the station. */
    sealed interface ClipAxis {
        /** An upright cut, of the plan's [Plan.sections] by index. */
        data class Section(val index: Int) : ClipAxis
        /** A level cut, taking the station away from the top. */
        data object Height : ClipAxis
    }

    /** Where the player has the cut. */
    class Clip(val axis: ClipAxis, position: Float = 0f) {
        /**
         * -1 leaves the whole station, 1 takes all of it away. Outside that it
         * counts as the nearest end, and as -1 when not a number.
         */
        val position: Float = if (position.isNaN()) -1f else position.coerceIn(-1f, 1f)

        override fun equals(other: Any?) = other is Clip && axis == other.axis && position == other.position
        override fun hashCode() = 31 * axis.hashCode() + position.hashCode()
    }

    // endregion

    // region What the player chose

    /** How the player has the station: which of it shows and how. Not saved. */
    class State(
        /** The one storey shown alone, open from above; `null` for them all. */
        val solo: StoreyID? = null,
        /** The storeys switched off while they all show. */
        val hiddenStoreys: Set<StoreyID> = emptySet(),
        val hiddenParts: Set<PartToggle> = emptySet(),
        explode: Float = 0f,
        val clip: Clip? = null,
        /** The walk shown, of the plan's [Plan.routes] by index. */
        val route: Int? = null,
    ) {
        /**
         * How far apart the storeys are drawn, 0 as built to 1. Outside that it
         * counts as the nearest end, and as 0 when not a number.
         */
        val explode: Float = if (explode.isNaN()) 0f else explode.coerceIn(0f, 1f)

        private fun with(
            solo: StoreyID? = this.solo,
            hiddenStoreys: Set<StoreyID> = this.hiddenStoreys,
            hiddenParts: Set<PartToggle> = this.hiddenParts,
            explode: Float = this.explode,
            clip: Clip? = this.clip,
            route: Int? = this.route,
        ) = State(solo, hiddenStoreys, hiddenParts, explode, clip, route)

        fun exploded(explode: Float): State = with(explode = explode)
        fun clipped(clip: Clip?): State = with(clip = clip)

        /** Shows [storey] alone, or all of them again when it already is. */
        fun togglingSolo(storey: StoreyID): State = with(solo = if (solo == storey) null else storey)

        fun showingAllStoreys(): State = with(solo = null, hiddenStoreys = emptySet())

        /** Switches one storey on or off among them all. */
        fun toggling(storey: StoreyID): State = with(
            solo = null,
            hiddenStoreys = if (storey in hiddenStoreys) hiddenStoreys - storey else hiddenStoreys + storey,
        )

        fun toggling(part: PartToggle): State =
            with(hiddenParts = if (part in hiddenParts) hiddenParts - part else hiddenParts + part)

        /**
         * Shows a walk (`null` for none, the same one again puts it away): it
         * goes through several storeys, so they all show, and apart.
         */
        fun togglingRoute(index: Int?): State {
            val chosen = if (route == index) null else index
            if (chosen == null) return with(route = null)
            return with(
                route = chosen,
                solo = null,
                hiddenStoreys = emptySet(),
                explode = if (explode < 0.05f) EXPLODE_FOR_ROUTE else explode,
            )
        }

        fun shows(storey: StoreyID): Boolean = if (solo != null) solo == storey else storey !in hiddenStoreys

        fun shows(part: Part): Boolean {
            if (solo != null && part.isCover) return false
            return part.toggle == null || part.toggle !in hiddenParts
        }

        override fun equals(other: Any?) = other is State && solo == other.solo && hiddenStoreys == other.hiddenStoreys &&
            hiddenParts == other.hiddenParts && explode == other.explode && clip == other.clip && route == other.route

        override fun hashCode() =
            listOf(solo?.code, hiddenStoreys.map { it.code }.toSet(), hiddenParts, explode, clip, route).hashCode()
    }

    /**
     * How far apart the storeys are drawn for a walk chosen while they are
     * together: a walk between storeys drawn as built is hidden in them.
     */
    const val EXPLODE_FOR_ROUTE = 0.55f

    // endregion

    // region Moving

    /** The storeys' move when a button, not the player's finger on the slider, sets how far apart they are. */
    const val EXPLODE_SECONDS = 0.28

    /**
     * How far apart the storeys are [seconds] into a move [from] one opening
     * [to] another: quick at first, settling at the end, never past it. With
     * [reduceMotion] they are there at once.
     */
    fun explodeAt(seconds: Double, from: Float, to: Float, reduceMotion: Boolean): Float {
        if (reduceMotion || seconds.isNaN() || seconds >= EXPLODE_SECONDS) return to
        if (seconds <= 0) return from
        val left = 1.0 - seconds / EXPLODE_SECONDS
        return (from + (to - from) * (1.0 - left * left * left)).toFloat()
    }

    // endregion

    // region Walks

    /** A place on a walk. */
    data class Waypoint(
        val kind: Kind,
        /** On the floor. */
        val point: Point,
        val storey: StoreyID,
    ) {
        enum class Kind { EXIT, GATE, CONCOURSE, STAIRS, LIFT, PLATFORM }
    }

    /** A walk through the station. */
    class Route(
        val waypoints: List<Waypoint>,
        /** The exit it begins at, when it comes from the street. */
        val exit: Int? = null,
    ) {
        /** Whether it takes no stairs. */
        val isStepFree: Boolean get() = waypoints.none { it.kind == Waypoint.Kind.STAIRS }

        private val legs: List<Point> get() = waypoints.zipWithNext { from, to -> to.point - from.point }

        /** How far it goes on the level, as built. */
        val levelMetres: Float get() = legs.fold(0f) { sum, leg -> sum + Point(leg.x, 0f, leg.z).length }

        /** How far it goes up and down, as built. */
        val climbMetres: Float get() = legs.fold(0f) { sum, leg -> sum + abs(leg.y) }

        /** The walk on the level at 5 km/h, without its stairs and lifts. */
        val levelWalkSeconds: Float get() = levelMetres / (5_000f / 3_600f)
    }

    /** A line through points, with a place on it by share of its length. */
    data class Polyline(val points: List<Point>) {
        val length: Float get() = points.zipWithNext { from, to -> (to - from).length }.fold(0f, Float::plus)

        /** The place [share] (0–1) of the way along; `null` with no points. */
        fun pointAt(share: Float): Point? {
            val last = points.lastOrNull() ?: return null
            var left = (if (share.isNaN()) 0f else share.coerceIn(0f, 1f)) * length
            for (index in 0 until points.size - 1) {
                val from = points[index]
                val leg = (points[index + 1] - from).length
                if (left < leg) return from + (points[index + 1] - from) * (left / leg)
                left -= leg
            }
            return last
        }
    }

    /** The light that runs along a walk: one run, and the rest at its end. */
    const val ROUTE_RUN_SECONDS = 9.0
    const val ROUTE_REST_SECONDS = 1.2

    /**
     * How far along its walk the light is, [seconds] after it began. With
     * [reduceMotion] it does not run: it stands where the walk ends.
     */
    fun routeShare(seconds: Double, reduceMotion: Boolean = false): Float {
        if (reduceMotion) return 1f
        if (!seconds.isFinite() || seconds <= 0) return 0f
        val inRun = seconds % (ROUTE_RUN_SECONDS + ROUTE_REST_SECONDS)
        return min(inRun / ROUTE_RUN_SECONDS, 1.0).toFloat()
    }

    // endregion

    // region Labels

    /** A label's place on the station. Its text is a number or a code, the same in every language. */
    data class Label(val kind: Kind, val storey: StoreyID, val point: Point) {
        sealed interface Kind {
            data object Storey : Kind
            data class Exit(val number: Int, val isStepFree: Boolean) : Kind
        }

        val text: String
            get() = when (kind) {
                Kind.Storey -> storey.code
                is Kind.Exit -> kind.number.toString()
            }
    }

    /** A label where it is drawn in the station. */
    data class PlacedLabel(val label: Label, val point: Point)

    // endregion

    /** One piece to draw. */
    data class DrawItem(
        /** Its index in the pieces asked about. */
        val piece: Int,
        /** How far up it is moved. */
        val lift: Float,
        /** Drawn after everything opaque, testing the depth and not writing it. */
        val isTranslucent: Boolean,
        /** Whether the cut goes through it, so it needs the clip plane. */
        val isCut: Boolean,
    )

    /** A station's storeys, cuts, walks and labels. */
    class Plan(
        storeys: List<Storey>,
        sections: List<Point> = emptyList(),
        routes: List<Route> = emptyList(),
        labels: List<Label> = emptyList(),
    ) {
        /** From the top. The first of two storeys with the same code counts. */
        val storeys: List<Storey> = storeys.distinctBy { it.id }.sortedByDescending { it.level }

        /** The ways of its upright cuts: level, one metre long, towards what stays; one with no level way is left out. */
        val sections: List<Point> = sections.mapNotNull { Point(it.x, 0f, it.z).normalized }

        private val places: Map<StoreyID, Int> = this.storeys.withIndex().associate { it.value.id to it.index }

        val routes: List<Route> = routes.filter { route -> route.waypoints.all { it.storey in places } }
        val labels: List<Label> = labels.filter { it.storey in places }

        fun storey(id: StoreyID): Storey? = places[id]?.let(storeys::get)

        /** How far up [storey] is drawn from where it was built. */
        fun lift(storey: StoreyID, state: State): Float = (storey(storey)?.lift ?: 0f) * state.explode

        /** Where [storey] is drawn. */
        fun bounds(storey: StoreyID, state: State): Bounds? = storey(storey)?.let { it.bounds.raised(it.lift * state.explode) }

        /**
         * The plane of the player's cut; `null` with none, or for a section the
         * station does not have. It stands still as the storeys move apart:
         * only its slider moves it.
         */
        fun clipPlane(state: State): ClipPlane? {
            val clip = state.clip ?: return null
            if (storeys.isEmpty()) return null
            val normal = when (val axis = clip.axis) {
                is ClipAxis.Section -> sections.getOrNull(axis.index) ?: return null
                ClipAxis.Height -> Point(0f, -1f, 0f)
            }
            val whole = storeys.map { it.bounds.raised(it.lift * state.explode) }.reduce(Bounds::union)
            val low = whole.low(normal)
            return ClipPlane(normal, low + (clip.position + 1f) / 2f * (whole.high(normal) - low))
        }

        /**
         * What to draw of [pieces] and in which order: everything opaque, then
         * what is translucent from the furthest to the nearest as [eye] sees it.
         *
         * Storeys lie over one another, so of two at different heights the one
         * whose floor is further from the eye's height is behind wherever they
         * meet on the screen, however near its nearest wall is; pieces of one
         * level go by their middles' distance. Pieces that tie keep to one
         * order, whatever order they came in. An [eye] that is not a place
         * counts as far above.
         */
        fun drawOrder(pieces: List<Piece>, state: State, eye: Point): List<DrawItem> {
            class Placed(val item: DrawItem, val piece: Piece, val storey: Int, val levelGap: Float, val distance: Float)

            val sees = eye.isPlace
            val plane = clipPlane(state)
            val levelFloors = HashMap<Int, Float>()
            for (storey in storeys) {
                val floor = storey.floor + storey.lift * state.explode
                levelFloors[storey.level] = min(levelFloors[storey.level] ?: Float.POSITIVE_INFINITY, floor)
            }

            val placed = pieces.mapIndexedNotNull { index, piece ->
                val place = places[piece.storey] ?: return@mapIndexedNotNull null
                if (piece.opacity <= 0f || !state.shows(piece.storey) || !state.shows(piece.part)) return@mapIndexedNotNull null
                val storey = storeys[place]
                val lift = storey.lift * state.explode
                val bounds = piece.bounds.raised(lift)
                val side = plane?.side(bounds) ?: ClipPlane.Side.KEPT
                if (side == ClipPlane.Side.REMOVED) return@mapIndexedNotNull null
                Placed(
                    item = DrawItem(index, lift, piece.isTranslucent, side == ClipPlane.Side.CROSSED),
                    piece = piece,
                    storey = place,
                    levelGap = if (sees) abs(eye.y - (levelFloors[storey.level] ?: 0f)) else 0f,
                    distance = if (sees) (bounds.centre - eye).length else 0f,
                )
            }

            // The order of what ties, or need not be sorted by the eye.
            val settled = Comparator<Placed> { a, b ->
                if (a.storey != b.storey) return@Comparator b.storey.compareTo(a.storey)
                if (a.piece.part != b.piece.part) return@Comparator a.piece.part.compareTo(b.piece.part)
                val (one, other) = a.piece.bounds.numbers() to b.piece.bounds.numbers()
                for (i in one.indices) if (one[i] != other[i]) return@Comparator one[i].compareTo(other[i])
                if (a.piece.opacity != b.piece.opacity) return@Comparator b.piece.opacity.compareTo(a.piece.opacity)
                a.item.piece.compareTo(b.item.piece)
            }
            val furthestFirst = Comparator<Placed> { a, b ->
                val (one, other) = storeys[a.storey].level to storeys[b.storey].level
                when {
                    one != other -> if (a.levelGap != b.levelGap) b.levelGap.compareTo(a.levelGap) else one.compareTo(other)
                    a.distance != b.distance -> b.distance.compareTo(a.distance)
                    else -> settled.compare(a, b)
                }
            }
            val (glass, opaque) = placed.partition { it.item.isTranslucent }
            return (opaque.sortedWith(settled) + glass.sortedWith(furthestFirst)).map { it.item }
        }

        /**
         * The player's walk as drawn, each place moved with its own storey;
         * `null` with none chosen. It is drawn over everything, uncut.
         */
        fun routeLine(state: State): Polyline? {
            val route = state.route?.let(routes::getOrNull) ?: return null
            return Polyline(route.waypoints.map { it.point.raised(ROUTE_HEIGHT + lift(it.storey, state)) })
        }

        /**
         * The labels that show, where they are drawn, the first to keep its
         * place when two do not fit: the exit the player's walk begins at, the
         * storeys, the exits with no steps, then the others by number.
         */
        fun labels(state: State): List<PlacedLabel> {
            val plane = clipPlane(state)
            val exit = state.route?.let(routes::getOrNull)?.exit
            fun rank(label: Label): Int = when (val kind = label.kind) {
                is Label.Kind.Exit -> if (kind.number == exit) 0 else if (kind.isStepFree) 2 else 3
                Label.Kind.Storey -> 1
            }
            fun number(label: Label): Int = (label.kind as? Label.Kind.Exit)?.number ?: 0
            return labels
                .filter { state.shows(it.storey) }
                .map { PlacedLabel(it, it.point.raised(lift(it.storey, state))) }
                .filter { plane?.keeps(it.point) ?: true }
                .sortedWith(compareBy({ rank(it.label) }, { number(it.label) }))
        }

        companion object {
            /** How far over the floor a walk is drawn. */
            const val ROUTE_HEIGHT = 1f

            /**
             * [storeys] with the least lifts that leave [gap] metres between
             * every two levels when fully apart, stairs included; the level of
             * [anchor] (else the lowest) stays where it is.
             */
            fun spaced(storeys: List<Storey>, anchor: StoreyID? = null, gap: Float = 12f): List<Storey> {
                val space = if (gap.isFinite()) max(gap, 0f) else 0f
                val low = HashMap<Int, Float>()
                val high = HashMap<Int, Float>()
                for (storey in storeys) {
                    low[storey.level] = min(low[storey.level] ?: Float.POSITIVE_INFINITY, storey.bounds.minimum.y)
                    high[storey.level] = max(high[storey.level] ?: Float.NEGATIVE_INFINITY, storey.bounds.maximum.y)
                }
                val levels = low.keys.sorted()
                val lowest = levels.firstOrNull() ?: return emptyList()
                val still = storeys.firstOrNull { it.id == anchor }?.level ?: lowest
                val lifts = hashMapOf(still to 0f)
                for ((below, level) in levels.zipWithNext()) {
                    if (below < still) continue
                    val from = lifts.getValue(below)
                    lifts[level] = max(from, high.getValue(below) + from + space - low.getValue(level))
                }
                for ((level, above) in levels.zipWithNext().asReversed()) {
                    if (above > still) continue
                    val from = lifts.getValue(above)
                    lifts[level] = min(from, low.getValue(above) + from - space - high.getValue(level))
                }
                return storeys.map { it.lifted(lifts[it.level] ?: 0f) }
            }

            /**
             * Minquan West Road station, from the owner's own model of it: two
             * lines' islands crossing, a hall between them, ten exits. Every
             * number is `Map3DStationCutaway.Plan.minquanWest`'s (decision 1825).
             */
            val MINQUAN_WEST: Plan by lazy(::minquanWest)
        }
    }

    private fun Bounds.numbers() =
        floatArrayOf(minimum.x, minimum.y, minimum.z, maximum.x, maximum.y, maximum.z)

    // region The demonstration station

    private fun minquanWest(): Plan {
        val hall = 0.9f
        val redPlatform = -6f
        val transfer = -12f
        val orangePlatform = -18.3f

        fun box(x: Pair<Float, Float>, y: Pair<Float, Float>, z: Pair<Float, Float>) =
            Bounds(Point(x.first, y.first, z.first), Point(x.second, y.second, z.second))

        /** A place [along] the red island's middle line and [across] it. */
        fun red(along: Float, across: Float, y: Float) =
            Point(-19f + along * 0.35837f + across * 0.93358f, y, 15f + along * 0.93358f - across * 0.35837f)

        fun at(x: Float, z: Float, y: Float) = Point(x, y, z)

        val ground = StoreyID.GROUND
        val hall1F = StoreyID.HALL
        val b1 = StoreyID.B1
        val b2 = StoreyID.B2
        val b3 = StoreyID.B3
        fun exit(p: Point, s: StoreyID) = Waypoint(Waypoint.Kind.EXIT, p, s)
        fun gate(p: Point, s: StoreyID) = Waypoint(Waypoint.Kind.GATE, p, s)
        fun concourse(p: Point, s: StoreyID) = Waypoint(Waypoint.Kind.CONCOURSE, p, s)
        fun stairs(p: Point, s: StoreyID) = Waypoint(Waypoint.Kind.STAIRS, p, s)
        fun lift(p: Point, s: StoreyID) = Waypoint(Waypoint.Kind.LIFT, p, s)
        fun platform(p: Point, s: StoreyID) = Waypoint(Waypoint.Kind.PLATFORM, p, s)

        // The stairs and escalators the walks take, top then foot.
        val redToTransfer = listOf(stairs(at(-8.897f, 41.320f, redPlatform), b1), stairs(at(-12.621f, 31.618f, transfer), b2))
        val hallToTransfer = listOf(stairs(at(-11.805f, 80.624f, hall), hall1F), stairs(at(-19.812f, 59.764f, transfer), b2))
        val transferToOrange = listOf(stairs(at(-1.456f, -2f, transfer), b2), stairs(at(9.456f, -2f, orangePlatform), b3))

        val redToOrange = Route(
            listOf(
                platform(red(62f, 3.3f, redPlatform), b1),
                platform(red(36f, 3.3f, redPlatform), b1),
                platform(red(30f, 0f, redPlatform), b1),
            ) + redToTransfer + listOf(
                concourse(red(10f, 3.5f, transfer), b2),
                concourse(at(-9f, -2f, transfer), b2),
            ) + transferToOrange + listOf(
                platform(at(14f, -2f, orangePlatform), b3),
                platform(at(22f, -7.2f, orangePlatform), b3),
            ),
        )
        val exitToOrange = Route(
            listOf(
                exit(at(-20.075f, 12.199f, 0f), hall1F),
                concourse(red(4f, -2f, hall), hall1F),
                gate(red(26f, -4f, hall), hall1F),
                concourse(red(46f, -7f, hall), hall1F),
                concourse(red(67f, -11f, hall), hall1F),
                concourse(red(67f, -16.8f, hall), hall1F),
            ) + hallToTransfer + listOf(
                concourse(red(34f, -14f, transfer), b2),
                concourse(at(-21f, 4f, transfer), b2),
                concourse(at(-9f, -2f, transfer), b2),
            ) + transferToOrange + listOf(
                platform(at(14f, -2f, orangePlatform), b3),
                platform(at(20f, 3.2f, orangePlatform), b3),
            ),
            exit = 1,
        )
        val exitToRed = Route(
            listOf(
                exit(at(77f, -30f, 0f), ground),
                lift(at(77f, -26f, 0f), ground),
                lift(at(77f, -26f, transfer), b2),
                concourse(at(72f, -20f, transfer), b2),
                gate(at(66f, -10f, transfer), b2),
                concourse(at(56f, -9.5f, transfer), b2),
                concourse(at(14f, -6f, transfer), b2),
                concourse(at(-18f, -5f, transfer), b2),
                lift(at(-23.659f, 2.863f, transfer), b2),
                lift(at(-23.659f, 2.863f, redPlatform), b1),
                platform(red(-9f, 0f, redPlatform), b1),
                platform(red(0f, 3.4f, redPlatform), b1),
                platform(red(14f, 3.4f, redPlatform), b1),
            ),
            exit = 10,
        )

        fun exitLabel(number: Int, storey: StoreyID, x: Float, z: Float) = Label(
            Label.Kind.Exit(number, isStepFree = number == 1 || number == 10),
            storey,
            at(x, z, if (storey == hall1F) (if (number == 1) 11f else 7f) else 5.6f),
        )
        return Plan(
            storeys = listOf(
                Storey(ground, 0, 0f, box(-114.14f to 117.54f, 0f to 3.8f, -50.65f to 16.64f), lift = 46f),
                Storey(hall1F, 0, hall, box(-43.96f to 36.51f, 0f to 10.06f, 6.34f to 129.4f), lift = 46f),
                Storey(b1, -1, redPlatform, box(-114.4f to 38.94f, -8.6f to 4.1f, -50.05f to 145.42f), lift = 24f),
                Storey(b2, -2, transfer, box(-110f to 125f, -12.6f to 3.4f, -29.8f to 85f), lift = 0f),
                Storey(b3, -3, orangePlatform, box(-110f to 125f, -22f to -2.8f, -15f to 11f), lift = -24f),
            ),
            // Along the red island, seen from the west; along the orange one, seen from the south.
            sections = listOf(Point(0.93358f, 0f, -0.35837f), Point(0f, 0f, -1f)),
            routes = listOf(redToOrange, exitToOrange, exitToRed),
            labels = listOf(
                Label(Label.Kind.Storey, ground, at(-60f, -9f, 1f)),
                Label(Label.Kind.Storey, hall1F, red(50f, 0f, 4f)),
                Label(Label.Kind.Storey, b1, at(18.27f, 112.092f, -3f)),
                Label(Label.Kind.Storey, b2, at(0.653f, 43.875f, -9f)),
                Label(Label.Kind.Storey, b3, at(-62f, -2f, -15f)),
                exitLabel(1, hall1F, -20.075f, 12.199f),
                exitLabel(2, hall1F, 4.309f, 107.811f),
                exitLabel(3, hall1F, 26.230f, 127.246f),
                exitLabel(4, hall1F, 29.982f, 97.956f),
                exitLabel(5, ground, -112f, -50.652f),
                exitLabel(6, ground, -107.152f, 14.5f),
                exitLabel(7, ground, 58.456f, 14.5f),
                exitLabel(8, ground, 114.544f, 14.5f),
                exitLabel(9, ground, 117.544f, -26f),
                exitLabel(10, ground, 45.456f, -26f),
            ),
        )
    }

    // endregion
}

// region What the Android view adds

/** The four ways a piece is drawn: writing the depth or not, cut or not. */
enum class CutawayMaterial { OPAQUE, OPAQUE_CUT, GLASS, GLASS_CUT }

/**
 * One piece as Filament draws it. Everything goes through the one transparent
 * pass, in [priority] and then [blendOrder], and not by Filament's own guess
 * at the distance.
 */
data class CutawayDrawCommand(
    val piece: Int,
    val lift: Float,
    val material: CutawayMaterial,
    val priority: Int,
    val blendOrder: Int,
)

/** Filament's order of drawing, 0 first and 7 last. */
object CutawayPriority {
    const val OPAQUE = 2
    const val GLASS = 4
    /** The walk and its light, over everything. */
    const val ROUTE = 6
    /** Filament keeps 15 bits of a blend order. */
    const val MAX_BLEND_ORDER = 32_767
}

/** [items] ([StationCutaway.Plan.drawOrder]'s) as Filament is told them, in the same order. */
fun cutawayDrawCommands(items: List<StationCutaway.DrawItem>): List<CutawayDrawCommand> = items.mapIndexed { index, item ->
    CutawayDrawCommand(
        piece = item.piece,
        lift = item.lift,
        material = when {
            item.isTranslucent -> if (item.isCut) CutawayMaterial.GLASS_CUT else CutawayMaterial.GLASS
            else -> if (item.isCut) CutawayMaterial.OPAQUE_CUT else CutawayMaterial.OPAQUE
        },
        priority = if (item.isTranslucent) CutawayPriority.GLASS else CutawayPriority.OPAQUE,
        blendOrder = min(index, CutawayPriority.MAX_BLEND_ORDER),
    )
}

/**
 * The viewer's camera: around [target], as the 3D map's
 * ([projectWorldPointToScreen] draws the labels with the same numbers).
 */
data class CutawayCamera(
    val target: StationCutaway.Point = HOME_TARGET,
    val yawDeg: Double = HOME_YAW,
    val pitchDeg: Double = HOME_PITCH,
    val distance: Double = HOME_DISTANCE,
) {
    val eye: StationCutaway.Point
        get() {
            val yaw = Math.toRadians(yawDeg)
            val pitch = Math.toRadians(pitchDeg)
            val level = distance * cos(pitch)
            return StationCutaway.Point(
                (target.x - level * sin(yaw)).toFloat(),
                (target.y + distance * sin(pitch)).toFloat(),
                (target.z + level * cos(yaw)).toFloat(),
            )
        }

    fun turned(yaw: Double, pitch: Double): CutawayCamera {
        if (!yaw.isFinite() || !pitch.isFinite()) return this
        return copy(yawDeg = (yawDeg + yaw) % 360.0, pitchDeg = (pitchDeg + pitch).coerceIn(MIN_PITCH, MAX_PITCH))
    }

    /** [factor] under 1 comes nearer. */
    fun zoomed(factor: Double): CutawayCamera {
        if (!factor.isFinite() || factor <= 0.0) return this
        return copy(distance = (distance * factor).coerceIn(MIN_DISTANCE, MAX_DISTANCE))
    }

    /** Moves over the ground as a finger that went [dx], [dy] of the view's height drags it. */
    fun panned(dx: Float, dy: Float): CutawayCamera {
        if (!dx.isFinite() || !dy.isFinite()) return this
        val yaw = Math.toRadians(yawDeg)
        val metres = distance * PAN_METRES
        // The station goes with the finger: right moves the camera left, down moves it on.
        val x = target.x + (dy * sin(yaw) - dx * cos(yaw)) * metres
        val z = target.z - (dy * cos(yaw) + dx * sin(yaw)) * metres
        return copy(
            target = StationCutaway.Point(
                x.toFloat().coerceIn(-MAX_PAN, MAX_PAN),
                target.y,
                z.toFloat().coerceIn(-MAX_PAN, MAX_PAN),
            ),
        )
    }

    fun orbital(viewportWidth: Int, viewportHeight: Int) = CameraOrbitalState(
        targetX = target.x.toDouble(),
        targetY = target.y.toDouble(),
        targetZ = target.z.toDouble(),
        yawDeg = yawDeg,
        pitchDeg = pitchDeg,
        distance = distance,
        viewportWidth = viewportWidth,
        viewportHeight = viewportHeight,
    )

    companion object {
        /** Where the whole demonstration station, together or apart, is in the view, the exits' labels too. */
        val HOME_TARGET = StationCutaway.Point(-30f, 12f, 50f)
        const val HOME_YAW = 30.0
        const val HOME_PITCH = 36.0
        const val HOME_DISTANCE = 360.0
        /** From under the platforms to straight above, but for the last degree, where the view has no up. */
        const val MIN_PITCH = -30.0
        const val MAX_PITCH = 88.0
        const val MIN_DISTANCE = 40.0
        const val MAX_DISTANCE = 700.0
        private const val MAX_PAN = 220f
        /** The ground a view's height covers at the target, by the distance: 2·tan(42°/2). */
        private const val PAN_METRES = 0.768
    }
}

/** A label on the screen, by its middle in pixels. */
data class CutawayScreenLabel(val label: StationCutaway.Label, val x: Float, val y: Float)

/**
 * The [labels] that fit, in the order they keep their place
 * ([StationCutaway.Plan.labels]): one whose box of [width] × [height] would
 * touch one already there, or leave the view, is left out.
 */
fun placeCutawayLabels(
    labels: List<StationCutaway.PlacedLabel>,
    camera: CameraOrbitalState,
    width: Float,
    height: Float,
): List<CutawayScreenLabel> {
    val placed = ArrayList<CutawayScreenLabel>(labels.size)
    for ((label, point) in labels) {
        val at = projectWorldPointToScreen(point.x.toDouble(), point.y.toDouble(), point.z.toDouble(), camera) ?: continue
        if (at.x < width / 2 || at.x > camera.viewportWidth - width / 2) continue
        if (at.y < height / 2 || at.y > camera.viewportHeight - height / 2) continue
        if (placed.any { abs(it.x - at.x) < width && abs(it.y - at.y) < height }) continue
        placed += CutawayScreenLabel(label, at.x, at.y)
    }
    return placed
}

/** Whether a station has its own cutaway: the demonstration station, by its name in the game's data of Taiwan. */
fun hasStationCutaway(stationName: String): Boolean = stationName.removeSuffix("站") == "民權西路"

// endregion
