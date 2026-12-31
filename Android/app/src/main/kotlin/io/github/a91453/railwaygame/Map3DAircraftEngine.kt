package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.Map3DBuildingInspectionEngine.Footprint
import io.github.a91453.railwaygame.Map3DBuildingInspectionEngine.Vertex
import io.github.a91453.railwaygame.Map3DFollowEngine.METRE
import io.github.a91453.railwaygame.Map3DFollowEngine.Point
import io.github.a91453.railwaygame.Map3DFollowEngine.cosf
import io.github.a91453.railwaygame.Map3DFollowEngine.least
import io.github.a91453.railwaygame.Map3DFollowEngine.most
import io.github.a91453.railwaygame.Map3DFollowEngine.rounded
import io.github.a91453.railwaygame.Map3DFollowEngine.sinf
import io.github.a91453.railwaygame.RealTrainMotionEngine.Coordinate
import io.github.a91453.railwaygame.RealTrainMotionEngine.WorldRegion
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor

/*
 * Decision 2218 (Android 1:1 port of `Sources/GamePresentation/Map3DAircraft.swift`,
 * 1,880 lines, Swift 6.4.4): the aircraft on the 3D map of a real-world game.
 * They stand at the airfields' parking positions, land, taxi, are pushed back
 * and take off, as many an hour as the game's airports count that day.
 *
 * With it, the rules that file cannot run without: `Map3DAirRouteFlights.swift`
 * (the company's routes) and `AirportTaxiConflictResolver.swift` (who waits for
 * whom on the taxiways); and, only as far as these read them, the types'
 * dimensions, the scene's kept ground, `map3DRandom`, a prop's place and a soft
 * shadow.
 *
 * The real buildings, the ground past the kept corners, the models, the lamps
 * and the places of destinations off the map come in through the small
 * interfaces here, so each comes with its own port. A picture only: it changes
 * no world, and nothing in the app reads it yet. Every type lives inside the
 * object. Change iOS first: the tests lock the Swift sources.
 */
internal object Map3DAircraftEngine {
    // region Swift's numbers

    /** `map3DRandom(_:_:salt:)`: the same numbers give the same share (0–1) in every game. */
    internal fun random(x: Int, y: Int, salt: Int = 0): Float {
        var h = (x * 374_761_393) xor (y * 668_265_263) xor ((salt + 1) * 1_274_126_177)
        h = (h xor (h ushr 13)) * 1_274_126_177
        val mixed = (h xor (h ushr 16)).toUInt()
        return (mixed.toDouble() / 4_294_967_296.0).toFloat()
    }

    private fun up(value: Float): Int = ceil(value).toInt()

    private fun down(value: Float): Int = floor(value).toInt()

    private fun level(from: Point, to: Point): Point = Point(to.x - from.x, 0f, to.z - from.z)

    private fun lowest(values: List<Float>): Float = values.reduce { low, value -> if (value < low) value else low }

    private fun highest(values: List<Float>): Float = values.reduce { high, value -> if (high < value) value else high }

    /** Swift's `sorted { $0 < $1 }`: numbers that are equal keep their order, 0 and −0 too. */
    private fun compare(a: Float, b: Float): Int = if (a < b) -1 else if (b < a) 1 else 0

    private fun compare(a: Double, b: Double): Int = if (a < b) -1 else if (b < a) 1 else 0

    // endregion

    // region The types

    /** An aircraft's size, in metres (`Map3DAircraftStudies.Dimensions`). */
    data class Dimensions(val length: Float, val wingspan: Float, val height: Float)

    /** A type's speed over the threshold and at lift-off (m/s), and the least runway it uses (m). */
    data class Figures(val approach: Double, val liftOff: Double, val runway: Float)

    /** `Map3DAircraftStudies.Kind`, with its dimensions and `Map3DAircraft.figures(_:)`. */
    enum class Kind(val rawValue: String, val dimensions: Dimensions, val figures: Figures) {
        COMMUTER_19("commuter19", Dimensions(16.56f, 16.97f, 4.86f), Figures(48.0, 46.0, 0f)),
        REGIONAL_70("regional70", Dimensions(27.17f, 27.05f, 7.65f), Figures(58.0, 56.0, 1_200f)),
        REGIONAL_JET_100("regionalJet100", Dimensions(36.00f, 30.01f, 10.66f), Figures(64.0, 68.0, 1_500f)),
        NARROW_JET("narrowJet", Dimensions(44.51f, 35.80f, 11.76f), Figures(70.0, 75.0, 1_800f)),
        WIDE_JET("wideJet", Dimensions(66.80f, 64.75f, 17.05f), Figures(74.0, 82.0, 2_500f)),
        LONG_HAUL_WIDE("longHaulWide", Dimensions(73.90f, 65.43f, 19.52f), Figures(77.0, 86.0, 3_000f)),
        ;

        val isJet: Boolean get() = this != COMMUTER_19 && this != REGIONAL_70

        /** The next smaller type when a runway or stand cannot take this one (`Laid.smallerKind`). */
        val smaller: Kind?
            get() = when (this) {
                LONG_HAUL_WIDE -> WIDE_JET
                WIDE_JET -> NARROW_JET
                NARROW_JET -> REGIONAL_JET_100
                REGIONAL_JET_100 -> REGIONAL_70
                REGIONAL_70 -> COMMUTER_19
                COMMUTER_19 -> null
            }
    }

    /** The ground vehicles drawn by a parked aircraft, close up. */
    enum class Vehicle(val rawValue: String) {
        TUG("tug"),
        BAGGAGE_CART("baggageCart"),
        BOARDING_STAIRS("boardingStairs"),
        FUEL_TRUCK("fuelTruck"),
    }

    /** A type's model name, near or [far]. */
    fun name(kind: Kind, far: Boolean = false): String = "aircraft-${kind.rawValue}-single${if (far) "-far" else ""}"

    fun name(vehicle: Vehicle): String = "airfield-${vehicle.rawValue}-single"

    /** `Map3DVertex` with its texture. */
    data class ModelVertex(val position: Point, val normal: Point, val color: UInt, val u: Float = 0f, val v: Float = 0f, val layer: Float = -1f)

    data class Model(val name: String, val vertices: List<ModelVertex>, val minimum: Point, val maximum: Point)

    /** The models as they are made (`Map3DAircraftStudies.model(_:far:palette: 0)`, `Map3DAirportStudies.model(_:far: true)`). */
    interface Studies {
        fun aircraft(kind: Kind, far: Boolean): Model

        fun vehicle(vehicle: Vehicle): Model
    }

    /** `Map3DAircraftStudies.paints[0]`: the livery's colour in the models as they are made. */
    const val STUDY_PAINT: UInt = 0xFFC0_8B5Fu

    /**
     * Every model the 3D map draws: each type near, then far, then the
     * vehicles. The livery colour is left clear, so each aircraft is tinted its own.
     */
    fun drawn(studies: Studies): List<Model> {
        val made = ArrayList<Model>()
        for (far in listOf(false, true)) {
            for (kind in Kind.entries) {
                val study = studies.aircraft(kind, far)
                val vertices = study.vertices.map { if (it.color == STUDY_PAINT) it.copy(color = it.color and 0x00FF_FFFFu) else it }
                made.add(study.copy(name = name(kind, far), vertices = vertices))
            }
        }
        for (vehicle in Vehicle.entries) made.add(studies.vehicle(vehicle).copy(name = name(vehicle)))
        return made
    }

    /** `Map3DColor.rgb(_:)`: `0xRRGGBB`, opaque, red in the low byte. */
    private fun rgb(hex: UInt): UInt =
        ((hex shr 16) and 0xFFu) or (((hex shr 8) and 0xFFu) shl 8) or ((hex and 0xFFu) shl 16) or 0xFF00_0000u

    /** The liveries' colours: plain ones of no airline. */
    val LIVERIES: List<UInt> =
        listOf(0x5F8BC0u, 0x5E8F86u, 0xC65A4Eu, 0x2F4470u, 0xE28A3Au, 0x8A6FA8u, 0x3F9DB5u).map(::rgb)

    // endregion

    // region What is drawn from how far, and the flights' numbers

    /** Within this of the eye a parked aircraft has its vehicles, metres. */
    const val VEHICLE_REACH: Float = 650f

    /** Within this of the eye an aircraft is drawn whole, within [FAR_REACH] its far model, and casts its shadow, metres. */
    const val NEAR_REACH: Float = 900f
    const val FAR_REACH: Float = 3_600f
    const val SHADOW_REACH: Float = 1_200f

    /** The most drawn whole, and as far models. */
    const val MOST_NEAR: Int = 10
    const val MOST_FAR: Int = 90

    /** `Map3DGlow.reach`: within this of the eye a moving aircraft has its lamps, metres. */
    const val GLOW_REACH: Float = 2_400f

    /** `Map3DScene.Builder.Airfield`: how far over the ground the apron and its paint lie, metres. */
    const val APRON_LIFT: Float = 0.40f
    const val PAINT_LIFT: Float = 0.54f

    /** The glide path, 3°, and the climb, 9°. */
    val GLIDE: Double = StrictMath.tan(3.0 * Math.PI / 180.0)
    val CLIMB: Double = StrictMath.tan(9.0 * Math.PI / 180.0)

    /** How far out a landing aircraft is first drawn, metres. */
    const val SEEN_FROM: Double = 7_000.0

    /** Braking after touchdown and gathering speed on the roll, m/s². */
    const val BRAKING: Double = 1.9
    const val THRUST: Double = 2.3

    /** Its speed on the ground, m/s, and how long it stands between landing and leaving, seconds. */
    const val TAXI_SPEED: Double = 9.0
    const val TURNAROUND: Double = 2_700.0

    /** Pushed back at this speed, m/s, and how long it stands after, seconds. */
    const val PUSH_SPEED: Double = 2.0
    const val PUSH_PAUSE: Double = 40.0

    /** How far a waiting aircraft keeps its nose outside the wing tip of the one it gives way to, metres. */
    const val WINGTIP_CLEARANCE: Double = 4.5

    /** The company's livery, among [LIVERIES]. */
    const val COMPANY_LIVERY: Int = 3

    /** How high a leaving aircraft climbs while it is drawn, metres. */
    const val CRUISE_HEIGHT: Double = 3_000.0

    /** A leg's minutes on the ground at either end. */
    const val TAXI_MINUTES: Long = 10L

    /** How far a route's aircraft climbs straight ahead before it turns, and its turn's radius, metres. */
    const val STRAIGHT_OUT: Double = 1_500.0
    const val TURN_RADIUS: Double = 2_500.0

    private const val SECONDS_PER_DAY: Long = 86_400L
    private const val MINUTES_PER_DAY: Long = 1_440L

    // endregion

    // region How it lands, rolls and climbs (`Kinematics`)

    object Kinematics {
        /** The flare's length before touchdown, metres. */
        const val FLARE_DISTANCE: Double = 300.0

        /** The nose's pitch on the glide path and at touchdown, radians, and how long the nose wheel takes to come down, seconds. */
        const val APPROACH_PITCH: Double = 0.05
        const val TOUCHDOWN_PITCH: Double = 0.10
        const val DEROTATION_DURATION: Double = 4.5

        /** How long the nose comes up before lift-off, seconds, and its pitch then, just after and once climbing, radians. */
        const val ROTATION_DURATION: Double = 3.5
        const val LIFT_OFF_PITCH: Double = 0.18
        const val INITIAL_CLIMB_PITCH: Double = 0.21
        const val STEADY_CLIMB_PITCH: Double = 0.17
        const val INITIAL_CLIMB_PITCH_DURATION: Double = 4.0

        /** When the gear starts up after lift-off and how long it takes, seconds. */
        const val GEAR_RETRACT_START: Double = 5.0
        const val GEAR_RETRACT_DURATION: Double = 6.0

        /** The metres past lift-off over which the climb steepens to 9°. */
        const val LIFT_OFF_BLEND_DISTANCE: Double = 240.0

        /** How long it still gathers speed after lift-off, seconds, and how much, m/s. */
        const val CLIMB_ACCEL_DURATION: Double = 6.0
        const val CLIMB_SPEED_BOOST: Double = 8.0

        data class Climb(val distance: Double, val height: Double)

        /** `x + (1 - x) * x^5` over 0–1: it meets the glide path at 0 and stops sinking at 1. */
        fun flareProgress(x: Double): Double {
            if (!x.isFinite()) return 0.0
            val u = least(most(x, 0.0), 1.0)
            val u2 = u * u
            val u5 = u2 * u2 * u
            return u + (1.0 - u) * u5
        }

        /** The height over the ground [distanceOut] metres before touchdown. */
        fun landingApproachHeight(distanceOut: Double): Double {
            if (!(distanceOut.isFinite() && distanceOut > 0.0)) return 0.0
            if (distanceOut >= FLARE_DISTANCE) return distanceOut * GLIDE
            val x = 1.0 - distanceOut / FLARE_DISTANCE
            return FLARE_DISTANCE * GLIDE * (1.0 - flareProgress(x))
        }

        fun landingApproachPitch(distanceOut: Double): Double {
            if (!distanceOut.isFinite()) return APPROACH_PITCH
            if (distanceOut >= FLARE_DISTANCE) return APPROACH_PITCH
            val u = least(most(1.0 - distanceOut / FLARE_DISTANCE, 0.0), 1.0)
            return APPROACH_PITCH + (TOUCHDOWN_PITCH - APPROACH_PITCH) * smoothstep(u)
        }

        fun landingDerotationPitch(secondsAfterTouchdown: Double): Double {
            if (!secondsAfterTouchdown.isFinite()) return 0.0
            if (!(secondsAfterTouchdown > 0.0)) return TOUCHDOWN_PITCH
            if (secondsAfterTouchdown >= DEROTATION_DURATION) return 0.0
            return TOUCHDOWN_PITCH * (1.0 - smoothstep(secondsAfterTouchdown / DEROTATION_DURATION))
        }

        fun takeOffRotationPitch(rollTime: Double, rollDuration: Double): Double {
            if (!(rollTime.isFinite() && rollDuration.isFinite() && rollDuration > 0.0)) return 0.0
            val start = most(0.0, rollDuration - ROTATION_DURATION)
            if (!(rollTime > start)) return 0.0
            val span = most(rollDuration - start, 1e-6)
            return LIFT_OFF_PITCH * smoothstep((rollTime - start) / span)
        }

        /** How far past lift-off and how high it is, metres. */
        fun climbPosition(secondsAfterLiftOff: Double, liftOffSpeed: Double): Climb {
            val dt = secondsAfterLiftOff
            if (!(dt.isFinite() && liftOffSpeed.isFinite() && dt > 0.0 && liftOffSpeed > 0.0)) return Climb(0.0, 0.0)
            val up = if (dt <= CLIMB_ACCEL_DURATION) {
                liftOffSpeed * dt + 0.5 * (CLIMB_SPEED_BOOST / CLIMB_ACCEL_DURATION) * dt * dt
            } else {
                liftOffSpeed * dt + CLIMB_SPEED_BOOST * (dt - 0.5 * CLIMB_ACCEL_DURATION)
            }
            val height = if (up <= LIFT_OFF_BLEND_DISTANCE) {
                val w = up / LIFT_OFF_BLEND_DISTANCE
                CLIMB * LIFT_OFF_BLEND_DISTANCE * w * w * w * (1.0 - 0.5 * w)
            } else {
                CLIMB * (up - 0.5 * LIFT_OFF_BLEND_DISTANCE)
            }
            return Climb(up, height)
        }

        fun climbPitch(secondsAfterLiftOff: Double): Double {
            val dt = secondsAfterLiftOff
            if (!(dt.isFinite() && dt > 0.0)) return LIFT_OFF_PITCH
            if (dt <= INITIAL_CLIMB_PITCH_DURATION) {
                return LIFT_OFF_PITCH + (INITIAL_CLIMB_PITCH - LIFT_OFF_PITCH) * smoothstep(dt / INITIAL_CLIMB_PITCH_DURATION)
            }
            if (dt <= GEAR_RETRACT_START) return INITIAL_CLIMB_PITCH
            return INITIAL_CLIMB_PITCH +
                (STEADY_CLIMB_PITCH - INITIAL_CLIMB_PITCH) * smoothstep((dt - GEAR_RETRACT_START) / GEAR_RETRACT_DURATION)
        }

        /** How far the gear is out: 1 down, 0 up; down in every phase but the climb. */
        fun gearDeployment(phase: Phase, secondsAfterLiftOff: Double = 0.0): Float {
            val dt = secondsAfterLiftOff
            if (!(phase == Phase.CLIMB && dt.isFinite() && dt > GEAR_RETRACT_START)) return 1f
            return (1.0 - smoothstep((dt - GEAR_RETRACT_START) / GEAR_RETRACT_DURATION)).toFloat()
        }

        private fun smoothstep(u: Double): Double {
            val t = least(most(u, 0.0), 1.0)
            return t * t * (3.0 - 2.0 * t)
        }
    }

    // endregion

    // region A flight, and an aircraft to draw

    /** One leg of a company's route; [airport] is a place in the world's airports. */
    data class Leg(val route: Long, val departure: Long, val outbound: Boolean, val airport: Int)

    /**
     * A flight, for the camera that follows its aircraft: its airfield's seed,
     * the hour (since the game began) its runway time falls in, whether it
     * lands and its number in that hour. A route's flight is its [leg]; [santa]
     * is the sleigh's pass.
     */
    data class FlightID(
        val field: Int,
        val hours: Long,
        val landing: Boolean,
        val index: Int,
        val leg: Leg? = null,
        val santa: Int? = null,
    ) {
        companion object {
            fun ofLeg(leg: Leg, landing: Boolean): FlightID = FlightID(0, 0L, landing, 0, leg = leg)

            fun ofSanta(pass: Int, home: Boolean = false): FlightID = FlightID(0, 0L, home, 0, santa = pass)
        }
    }

    /** What a flight's aircraft is doing. */
    enum class Phase(val rawValue: String) {
        APPROACH("approach"),
        LANDING_ROLL("landingRoll"),
        TAXI_IN("taxiIn"),
        PARKED("parked"),
        PUSH_BACK("pushBack"),
        TAXI_OUT("taxiOut"),
        LINE_UP("lineUp"),
        TAKE_OFF_ROLL("takeOffRoll"),
        CLIMB("climb"),
        ;

        /** Whether it has its landing lights on: in the air and on the runway. */
        val landingLights: Boolean
            get() = when (this) {
                APPROACH, LANDING_ROLL, LINE_UP, TAKE_OFF_ROLL, CLIMB -> true
                TAXI_IN, PARKED, PUSH_BACK, TAXI_OUT -> false
            }
    }

    /**
     * An aircraft to draw: the ground under its middle, its height over it, the
     * level way it points, its pitch (radians), type and livery.
     */
    data class Drawn(
        val ground: Point,
        val height: Float,
        val forward: Point,
        val pitch: Float,
        val kind: Kind,
        val livery: Int,
        /** Whether it is one landing or leaving, not a parked one. */
        val flying: Boolean,
        val stand: Int? = null,
        val bridged: Boolean = false,
        /** Its flight and what it is doing; `null` for one parked all day. */
        val flight: FlightID? = null,
        val phase: Phase? = null,
        val gearDeployment: Float = 1f,
        /** How far it leans into its turn, radians, its right side down positive. */
        val bank: Float = 0f,
    )

    // endregion

    // region The company's routes (`Map3DAirRouteFlights.swift`)

    fun kind(of: AirRouteEngine.AircraftSize): Kind = when (of) {
        AirRouteEngine.AircraftSize.COMMUTER -> Kind.COMMUTER_19
        AirRouteEngine.AircraftSize.REGIONAL -> Kind.REGIONAL_70
        AirRouteEngine.AircraftSize.NARROW_BODY -> Kind.NARROW_JET
        AirRouteEngine.AircraftSize.WIDE_BODY -> Kind.WIDE_JET
    }

    data class RouteCall(val leg: Leg, val landing: Boolean, val time: Double)

    /** A company route as the 3D map flies it; the far airport is `null` past the map's edge. */
    data class Route(
        val id: Long,
        val airport: Int,
        val far: Int?,
        val kind: Kind,
        /** The minutes of the day its aircraft leave their stands, at either end. */
        val minutes: List<Long>,
        /** Stand to stand. */
        val flightMinutes: Long,
        /** Whether a typhoon keeps it on the ground today. */
        val grounded: Boolean,
        /** Its ends, in world units. */
        val farX: Double,
        val farY: Double,
        val homeX: Double,
        val homeY: Double,
    ) {
        /** The game second the leg's aircraft starts its roll, or touches down. */
        fun runwaySecond(leg: Leg, landing: Boolean): Double {
            val minute = if (landing) leg.departure + flightMinutes - TAXI_MINUTES else leg.departure + TAXI_MINUTES
            return (minute * 60L).toDouble()
        }

        /** The legs with their runway time at [airport] in [start] until [end], game seconds, by time. */
        fun legs(airport: Int, start: Double, end: Double): List<RouteCall> {
            if (grounded || !(airport == this.airport || airport == far)) return emptyList()
            val firstDay = Math.floorDiv(floor(start).toLong() / 60L - flightMinutes, MINUTES_PER_DAY)
            val lastDay = Math.floorDiv(ceil(end).toLong() / 60L, MINUTES_PER_DAY)
            val found = ArrayList<RouteCall>()
            for (day in firstDay..maxOf(firstDay, lastDay)) {
                for (minute in minutes) {
                    val departure = day * MINUTES_PER_DAY + minute
                    // Out from the route's airport and back from its far end, both at once.
                    for (outbound in listOf(true, false)) {
                        val leaves = if (outbound) this.airport else far
                        val lands = if (outbound) far else this.airport
                        for ((at, landing) in listOf(leaves to false, lands to true)) {
                            if (at != airport) continue
                            val leg = Leg(id, departure, outbound, airport)
                            val time = runwaySecond(leg, landing)
                            if (time >= start && time < end) found.add(RouteCall(leg, landing, time))
                        }
                    }
                }
            }
            return found.sortedWith { a, b -> compare(a.time, b.time) }
        }
    }

    /** Where a destination off the map is (`AirportCatalog.coordinate(ofDestination:)`). */
    fun interface Destinations {
        fun coordinate(destination: String): Coordinate?
    }

    /** The landings and take-offs of each of a world's airports in each hour of a day, and the company's routes. */
    data class Traffic(
        val day: Long,
        val landings: List<List<Int>>,
        val takeOffs: List<List<Int>>,
        val routes: List<Route> = emptyList(),
    ) {
        /**
         * What the routes are, as a number that changes when they do; 0 for
         * none. Swift's differs from run to run (`Hasher`); this one does not.
         */
        val routesKey: Long = if (routes.isEmpty()) {
            0L
        } else {
            routes.fold(FNV_START) { key, route ->
                var k = mixed(mixed(mixed(mixed(key, route.id), route.airport.toLong()), route.far?.toLong() ?: -1L), route.kind.ordinal.toLong())
                k = route.minutes.fold(mixed(k, route.minutes.size.toLong()), ::mixed)
                k = mixed(mixed(k, route.flightMinutes), if (route.grounded) 1L else 0L)
                listOf(route.farX, route.farY, route.homeX, route.homeY).fold(k) { sum, at -> mixed(sum, (at + 0.0).toRawBits()) }
            }
        }

        fun route(id: Long): Route? = routes.firstOrNull { it.id == id }

        companion object {
            /** `Traffic(world:)`; [days] the airports' days (`GameWorld.airportDays()`), in the world's order. */
            fun of(world: GameWorldEngine.GameWorld, days: List<AirportEngine.Day>, destinations: Destinations): Traffic = Traffic(
                day = Math.floorDiv(world.clock.now.seconds, SECONDS_PER_DAY),
                landings = days.map { day -> day.landings.map(Math::toIntExact) },
                takeOffs = days.map { day -> day.takeOffs.map(Math::toIntExact) },
                routes = routes(world, days, destinations),
            )

            internal fun routes(
                world: GameWorldEngine.GameWorld,
                days: List<AirportEngine.Day>,
                destinations: Destinations,
            ): List<Route> {
                if (world.airRoutes.isEmpty()) return emptyList()
                val frame = Map3DBuildingInspectionEngine.frame(world)
                val routes = airRoutes(world)
                val plans = AirRouteEngine.World(airports = world.airports, airRoutes = routes)
                return routes.mapNotNull { route ->
                    val airport = world.airports.indexOfFirst { it.id == route.airport }
                    if (airport < 0) return@mapNotNull null
                    val far = route.farAirport?.let { id -> world.airports.indexOfFirst { it.id == id } }?.takeIf { it >= 0 }
                    val home = world.airports[airport].point
                    val place = if (far == null && frame != null) destinations.coordinate(route.destination) else null
                    var farX = home.x.toDouble()
                    var farY = home.y.toDouble()
                    if (far != null) {
                        farX = world.airports[far].point.x.toDouble()
                        farY = world.airports[far].point.y.toDouble()
                    } else if (frame != null && place != null) {
                        val at = frame.worldPosition(place.latitude, place.longitude)
                        farX = at.x
                        farY = at.y
                    }
                    fun closed(index: Int?): Boolean = index != null && days.getOrNull(index)?.isClosed == true
                    Route(
                        id = route.id,
                        airport = airport,
                        far = far,
                        kind = kind(route.size),
                        minutes = AirRouteEngine.airRouteDepartureMinutes(plans, route.id),
                        flightMinutes = route.flightMinutes,
                        grounded = closed(airport) || closed(far),
                        farX = farX,
                        farY = farY,
                        homeX = home.x.toDouble(),
                        homeY = home.y.toDouble(),
                    )
                }
            }

            /** What of [world]'s routes the 3D map flies by, as a number that changes when they do; 0 for none. */
            fun routesAsked(world: GameWorldEngine.GameWorld): Long {
                if (world.airRoutes.isEmpty()) return 0L
                return airRoutes(world).fold(FNV_START) { key, route ->
                    mixed(mixed(mixed(key, route.id), route.frequency.ordinal.toLong()), route.size.ordinal.toLong())
                }
            }

            private fun airRoutes(world: GameWorldEngine.GameWorld): List<AirRouteEngine.AirRoute> =
                world.airRoutes.map { AirRouteEngine.AirRoute.fromJson(it.raw) }

            private const val FNV_START: Long = -3_750_763_034_362_895_579L
            private const val FNV_PRIME: Long = 1_099_511_628_211L

            private fun mixed(key: Long, value: Long): Long = (key xor value) * FNV_PRIME
        }
    }

    // endregion

    // region The airfields as the map has them, and the scene's ground

    /** Where an aircraft parks: where its nose stops, and the way it points, degrees clockwise from north. */
    data class ParkingStand(val nose: Coordinate, val heading: Double?)

    /** What of `RealAirfields.Field` the aircraft read; [bridges] are the jet bridges' ends by the aircraft. */
    data class Airfield(
        val at: Coordinate,
        val runways: List<List<Coordinate>>,
        val taxiways: List<List<Coordinate>> = emptyList(),
        val stands: List<ParkingStand> = emptyList(),
        val bridges: List<Coordinate> = emptyList(),
    )

    /** The real buildings in a region, their rings in world units (`Map3DFootprints(tiles:frame:region:).buildings`). */
    fun interface Buildings {
        fun within(region: WorldRegion): List<Footprint>
    }

    /** A corner past the kept ones, as the scene settles it (`Map3DGroundGrid.settled(row:column:world:)`). */
    fun interface Settled {
        fun corner(row: Int, column: Int): Float
    }

    /** The heights kept at the corners of the 64 m grid (`Map3DGroundGrid`), in metres. */
    class GroundGrid(
        val originX: Double,
        val originY: Double,
        val firstRow: Int,
        val firstColumn: Int,
        val rows: Int,
        val columns: Int,
        val heights: List<Float>,
        val settled: Settled,
    ) {
        init {
            require(heights.size == rows * columns) { "A height for each corner" }
        }

        fun corner(row: Int, column: Int): Float? {
            if (row - firstRow !in 0 until rows || column - firstColumn !in 0 until columns) return null
            return heights[(row - firstRow) * columns + column - firstColumn]
        }

        /** The ground at a scene point, or `null` by a corner not kept. */
        fun keptHeight(x: Float, z: Float): Float? = height(x, z) { row, column -> corner(row, column) }

        /** The ground at a scene point as the scene draws it. */
        fun height(x: Float, z: Float): Float =
            checkNotNull(height(x, z) { row, column -> corner(row, column) ?: settled.corner(row, column) })

        private inline fun height(x: Float, z: Float, at: (Int, Int) -> Float?): Float? {
            val worldX = originX + x.toDouble() * METRE
            val worldY = originY + z.toDouble() * METRE
            val column = floor(worldX / CELL).toInt()
            val row = floor(worldY / CELL).toInt()
            val a = at(row, column) ?: return null
            val b = at(row + 1, column) ?: return null
            val c = at(row + 1, column + 1) ?: return null
            val d = at(row, column + 1) ?: return null
            val fx = (worldX / CELL - column.toDouble()).toFloat()
            val fy = (worldY / CELL - row.toDouble()).toFloat()
            return if (fy >= fx) a + fx * (c - b) + fy * (b - a) else a + fx * (d - a) + fy * (c - d)
        }
    }

    /** A land cell's side, in world units. */
    private const val CELL: Double = 4_096.0

    // endregion

    // region An airfield laid

    data class Stand(
        val nose: Point,
        val forward: Point,
        /** The widest wings it takes beside its neighbours, metres; 0 for a stand left empty. */
        val room: Float,
        /** Whether a jet bridge ends by it. */
        val bridged: Boolean = false,
        /** The taxiways' point it is reached from; `null` when none is near. */
        val node: Int? = null,
    )

    data class Runway(
        val a: Point,
        val b: Point,
        val length: Float,
        /** The drawn ground along it from [a] to [b]; empty: the straight line. */
        val heights: List<Float> = emptyList(),
    ) {
        /** The ground [s] metres from [a], held level past the ends. */
        fun height(s: Float): Float {
            if (!(heights.size > 1 && length > 0f)) return a.y + (b.y - a.y) * least(1f, most(0f, s / most(length, 1f)))
            val along = least(1f, most(0f, s / length)) * (heights.size - 1).toFloat()
            val index = minOf(along.toInt(), heights.size - 2)
            return heights[index] + (heights[index + 1] - heights[index]) * (along - index.toFloat())
        }

        /** The level way along it, one metre long as far as [length] says. */
        internal val along: Point get() = level(a, b) * (1f / length)

        companion object {
            const val HEIGHT_STEP: Float = 20f
        }
    }

    /** Where a taxiway meets a runway: its point, how far along the runway, and from each point the next on the way to it (−1: none). */
    data class Link(val runway: Int, val node: Int, val along: Float, val next: List<Int>)

    data class Edge(val to: Int, val length: Float)

    private data class GridCell(val x: Int, val z: Int)

    /** An airfield laid for its aircraft; [layTaxiways] works out how its stands are reached. */
    class Field(
        val seed: Int,
        /** The world's airports that are this airfield, by their place. */
        val airports: List<Int>,
        var stands: List<Stand>,
        /** The longest first. */
        val runways: List<Runway>,
        /** The shares of its aircraft that are wide-bodied and propeller-driven. */
        val wide: Float,
        val propeller: Float,
    ) {
        var nodes: List<Point> = emptyList()
        var links: List<Link> = emptyList()

        /** The stands the flights turn round at, in the order they are given out. */
        var rotation: List<Int> = emptyList()

        /** The drawn ground under it; `null`: each way runs straight between its points. */
        var ground: GroundGrid? = null

        fun onGround(point: Point): Point = Point(point.x, ground?.keptHeight(point.x, point.z) ?: point.y, point.z)

        /** [path] with a point every [GROUND_STEP] metres or less, each on the drawn ground. */
        fun onGround(path: List<Point>): List<Point> {
            if (ground == null || path.size <= 1) return path
            val laid = arrayListOf(onGround(path[0]))
            for ((a, b) in path.zipWithNext()) {
                val steps = maxOf(1, up(level(a, b).length / GROUND_STEP))
                for (step in 1..steps) laid.add(onGround(a + (b - a) * (step.toFloat() / steps.toFloat())))
            }
            return laid
        }

        /**
         * Lays the taxiways ([lines], scene points). A small field without them
         * has its stands joined straight to the runway, and every one takes flights.
         */
        fun layTaxiways(lines: List<List<Point>>) {
            lay(lines, null)
            val runway = runways.firstOrNull()
            if (links.isNotEmpty() || stands.none { it.room > 16f } || runway == null) return
            val along = runway.along
            fun foot(point: Point): Pair<Point, Float> {
                val s = least(runway.length, most(0f, level(runway.a, point).dot(along)))
                val foot = Point(runway.a.x + along.x * s, runway.height(s), runway.a.z + along.z * s)
                return foot to level(foot, point).length
            }
            // Each stand's point: 30 m behind its nose, or its nose where that is on the runway.
            val joins = LinkedHashMap<Int, Point>()
            val direct = ArrayList<List<Point>>()
            for ((index, stand) in stands.withIndex()) {
                if (!(stand.room > 16f)) continue
                val behind = stand.nose - stand.forward * 30f
                val point = if (foot(behind).second > 20f) behind else stand.nose
                val (foot, off) = foot(point)
                if (!(off > 20f && off < 400f)) continue
                joins[index] = point
                direct.add(listOf(foot, foot + (point - foot) * (14f / off), point))
            }
            if (direct.isEmpty()) return
            lay(lines + direct, joins)
        }

        /** [joins]: the points of the stands joined straight to the runway, by the stand's number. */
        private fun lay(lines: List<List<Point>>, joins: Map<Int, Point>?) {
            val nodes = ArrayList<Point>()
            val cells = LinkedHashMap<GridCell, MutableList<Int>>()
            val edges = ArrayList<MutableList<Edge>>()
            fun node(p: Point): Int {
                val home = GridCell(down(p.x / 4f), down(p.z / 4f))
                for (dx in -1..1) {
                    for (dz in -1..1) {
                        for (index in cells[GridCell(home.x + dx, home.z + dz)].orEmpty()) {
                            if (level(p, nodes[index]).length < 2f) return index
                        }
                    }
                }
                nodes.add(p)
                edges.add(ArrayList())
                cells.getOrPut(home) { ArrayList() }.add(nodes.size - 1)
                return nodes.size - 1
            }
            for (line in lines) {
                var last: Int? = null
                for (point in line) {
                    val index = node(point)
                    if (last != null && last != index) {
                        val length = level(nodes[last], nodes[index]).length
                        edges[last].add(Edge(index, length))
                        edges[index].add(Edge(last, length))
                    }
                    last = index
                }
            }
            if (nodes.isEmpty()) return
            val standNodes = stands.mapIndexed { number, stand ->
                standNode(joins?.get(number) ?: (stand.nose - stand.forward * 55f), nodes, edges)
            }
            this.nodes = nodes
            val links = ArrayList<Link>()
            for ((number, runway) in runways.withIndex()) {
                val along = runway.along
                for ((index, point) in nodes.withIndex()) {
                    if (edges[index].isEmpty()) continue
                    val off = level(runway.a, point)
                    val s = off.dot(along)
                    if (!(s > -30f && s < runway.length + 30f && (off - along * s).length < 4f)) continue
                    // Not a point of a taxiway that only runs along the runway.
                    val leaves = edges[index].any { edge ->
                        val other = level(runway.a, nodes[edge.to])
                        (other - along * other.dot(along)).length > 12f
                    }
                    if (leaves) links.add(Link(number, index, s, ways(index, edges, runways, nodes)))
                }
            }
            this.links = links
            if (links.isEmpty()) return
            val turning = ArrayList<Int>()
            stands = stands.mapIndexed { index, stand ->
                val reached = standNodes[index]?.takeIf { node -> links.any { it.next[node] >= 0 || it.node == node } }
                // A third of the stands take the flights; the others keep an aircraft all day.
                if (reached != null && stand.room > 16f && (joins != null || random(seed + 55, index) < 0.35f)) turning.add(index)
                stand.copy(node = reached)
            }
            // Given out by strides, so neighbours are not taken one after another.
            val stride = if (turning.size > 2) (1..turning.size).firstOrNull { it >= turning.size * 3 / 8 && coprime(it, turning.size) } ?: 1 else 1
            rotation = turning.indices.map { turning[(it * stride) % turning.size] }
        }

        /** The point on the taxiway nearest [tail], within 150 m: one there already, or a new one cut into its stretch. */
        private fun standNode(tail: Point, nodes: MutableList<Point>, edges: MutableList<MutableList<Edge>>): Int? {
            var distance = Float.POSITIVE_INFINITY
            var a = -1
            var b = -1
            var share = 0f
            for (from in edges.indices) {
                for (edge in edges[from]) {
                    if (!(from < edge.to && edge.length > 0f)) continue
                    val p = nodes[from]
                    val q = nodes[edge.to]
                    val at = least(1f, most(0f, ((tail.x - p.x) * (q.x - p.x) + (tail.z - p.z) * (q.z - p.z)) / (edge.length * edge.length)))
                    val off = level(tail, p + (q - p) * at).length
                    if (off < 150f && off < distance) {
                        distance = off
                        a = from
                        b = edge.to
                        share = at
                    }
                }
            }
            if (a < 0) return null
            val length = level(nodes[a], nodes[b]).length
            if (share * length < 3f) return a
            if ((1f - share) * length < 3f) return b
            val new = nodes.size
            nodes.add(nodes[a] + (nodes[b] - nodes[a]) * share)
            edges[a].removeAll { it.to == b }
            edges[b].removeAll { it.to == a }
            edges[a].add(Edge(new, share * length))
            edges[b].add(Edge(new, (1f - share) * length))
            edges.add(arrayListOf(Edge(a, share * length), Edge(b, (1f - share) * length)))
            return new
        }

        /** The taxiways' points from point [node] to [link]'s, both ends in. */
        fun way(node: Int, link: Link): List<Point> {
            val path = arrayListOf(nodes[node])
            var at = node
            var steps = 0
            while (at != link.node && at in link.next.indices && link.next[at] >= 0 && steps < nodes.size) {
                at = link.next[at]
                path.add(nodes[at])
                steps += 1
            }
            return path
        }

        companion object {
            /** How far apart a taxiing aircraft's way is set on the ground, metres. */
            const val GROUND_STEP: Float = 15f

            fun coprime(a: Int, b: Int): Boolean {
                var x = a
                var y = b
                while (y != 0) {
                    val left = x % y
                    x = y
                    y = left
                }
                return x == 1
            }

            /**
             * From every point, the next on the shortest way to [target]; −1
             * where there is none. A step along a runway counts ten times.
             *
             * Of two points as near, the one found first is taken: Swift takes
             * whichever its `Set` holds first, which changes from run to run.
             */
            fun ways(target: Int, edges: List<List<Edge>>, runways: List<Runway>, nodes: List<Point>): List<Int> {
                val runwayPoint = nodes.map { p ->
                    runways.any { runway ->
                        val along = runway.along
                        val off = level(runway.a, p)
                        val s = off.dot(along)
                        s > -30f && s < runway.length + 30f && (off - along * s).length < 4f
                    }
                }
                val distance = FloatArray(edges.size) { Float.POSITIVE_INFINITY }
                val next = IntArray(edges.size) { -1 }
                val done = BooleanArray(edges.size)
                distance[target] = 0f
                val open = linkedSetOf(target)
                while (open.isNotEmpty()) {
                    val at = open.reduce { best, node -> if (distance[node] < distance[best]) node else best }
                    open.remove(at)
                    done[at] = true
                    for (edge in edges[at]) {
                        if (done[edge.to]) continue
                        val cost = edge.length * (if (runwayPoint[at] && runwayPoint[edge.to]) 10f else 1f)
                        if (distance[at] + cost < distance[edge.to]) {
                            distance[edge.to] = distance[at] + cost
                            next[edge.to] = at
                            open.add(edge.to)
                        }
                    }
                }
                return next.asList()
            }
        }
    }

    // endregion

    // region Which aircraft a stand takes

    data class Flat(val x: Float, val z: Float)

    /** A box on the ground, its corners in the scene. */
    class Box(middle: Point, forward: Point, from: Float, to: Float, half: Float) {
        val corners: List<Flat> = listOf(from to -half, to to -half, to to half, from to half).map { (along, across) ->
            Flat(middle.x + forward.x * along + -forward.z * across, middle.z + forward.z * along + forward.x * across)
        }
        val low = Flat(lowest(corners.map { it.x }), lowest(corners.map { it.z }))
        val high = Flat(highest(corners.map { it.x }), highest(corners.map { it.z }))

        fun contains(p: Flat): Boolean {
            val sides = (0 until 4).map { index ->
                val a = corners[index]
                val b = corners[(index + 1) % 4]
                (b.x - a.x) * (p.z - a.z) - (b.z - a.z) * (p.x - a.x) > 0f
            }
            return sides.all { it == sides[0] }
        }

        /** Whether it and [other] share ground: no side of either keeps them apart. */
        fun overlaps(other: Box): Boolean {
            if (!(low.x < other.high.x && other.low.x < high.x && low.z < other.high.z && other.low.z < high.z)) return false
            for (shape in listOf(corners, other.corners)) {
                for (index in 0 until 2) {
                    val a = shape[index]
                    val b = shape[index + 1]
                    val axisX = a.z - b.z
                    val axisZ = b.x - a.x
                    val mine = corners.map { it.x * axisX + it.z * axisZ }
                    val theirs = other.corners.map { it.x * axisX + it.z * axisZ }
                    if (highest(mine) <= lowest(theirs) || highest(theirs) <= lowest(mine)) return false
                }
            }
            return true
        }
    }

    /** A building's outline in the scene. */
    class Outline(ring: List<Point>) {
        val points: List<Flat> = ring.map { Flat(it.x, it.z) }
        val low = if (points.isEmpty()) Flat(0f, 0f) else Flat(lowest(points.map { it.x }), lowest(points.map { it.z }))
        val high = if (points.isEmpty()) Flat(0f, 0f) else Flat(highest(points.map { it.x }), highest(points.map { it.z }))

        fun contains(p: Flat): Boolean {
            var into = false
            for ((index, q) in points.withIndex()) {
                val r = points[(index + 1) % points.size]
                if ((q.z > p.z) != (r.z > p.z) && p.x < (r.x - q.x) * (p.z - q.z) / (r.z - q.z) + q.x) into = !into
            }
            return into
        }

        /** Whether [box] covers any of it: their sides cross, or one stands inside the other. */
        fun overlaps(box: Box): Boolean {
            if (points.size < 3) return false
            if (!(low.x < box.high.x && box.low.x < high.x && low.z < box.high.z && box.low.z < high.z)) return false
            fun side(p: Flat, q: Flat, r: Flat): Float = (q.x - p.x) * (r.z - p.z) - (q.z - p.z) * (r.x - p.x)
            for ((index, p) in points.withIndex()) {
                val q = points[(index + 1) % points.size]
                for (corner in 0 until 4) {
                    val r = box.corners[corner]
                    val t = box.corners[(corner + 1) % 4]
                    if (side(p, q, r) * side(p, q, t) < 0f && side(r, t, p) * side(r, t, q) < 0f) return true
                }
            }
            return contains(box.corners[0]) || box.contains(points[0])
        }
    }

    /** A part of a type's ground: from and to, metres from its middle towards its nose, and half its width. */
    data class PlanPart(val from: Float, val to: Float, val half: Float)

    private fun parts(vararg numbers: Float): List<PlanPart> = numbers.toList().chunked(3) { (from, to, half) -> PlanPart(from, to, half) }

    /** Each type's ground seen from above (`Laid.plan`): the fuselage, the wings and engines, the tailplane. */
    val PLAN: Map<Kind, List<PlanPart>> = linkedMapOf(
        Kind.COMMUTER_19 to parts(-8.5f, -6f, 3.3f, -6f, -1f, 0.9f, -1f, 0f, 1.8f, 0f, 3f, 8.5f, 3f, 4.5f, 3.7f, 4.5f, 8.5f, 0.8f),
        Kind.REGIONAL_70 to parts(-14f, -11.5f, 3.7f, -11.5f, -2.5f, 1.4f, -2.5f, 0f, 4.4f, 0f, 3f, 13.6f, 3f, 6f, 6f, 6f, 14f, 1.5f),
        Kind.REGIONAL_JET_100 to parts(-18f, -13f, 5.1f, -13f, -2f, 1.7f, -2f, 1.5f, 15.1f, 1.5f, 3f, 9.6f, 3f, 8f, 5.9f, 8f, 18.5f, 1.9f),
        Kind.NARROW_JET to parts(-22.5f, -16f, 6.3f, -16f, -3.5f, 2f, -3.5f, 1.5f, 18f, 1.5f, 4f, 12.3f, 4f, 11f, 7.4f, 11f, 22.5f, 2f),
        Kind.WIDE_JET to
            parts(-33.5f, -24f, 9.4f, -24f, -15.5f, 2.8f, -15.5f, -5.5f, 32.4f, -5.5f, 2f, 23.5f, 2f, 10.5f, 13f, 10.5f, 33.5f, 3f),
        Kind.LONG_HAUL_WIDE to
            parts(-37f, -27f, 11.1f, -27f, -11f, 3.4f, -11f, -2f, 32.8f, -2f, 4f, 23f, 4f, 11f, 12.9f, 11f, 37f, 3.5f),
    )

    /** The ground an aircraft of [kind] parked at [stand] covers, with that of each type whose wings are no wider. */
    internal fun ground(kind: Kind, stand: Stand): List<Box> {
        val span = kind.dimensions.wingspan
        return Kind.entries.filter { it.dimensions.wingspan <= span }.flatMap { each ->
            val middle = stand.nose - stand.forward * (each.dimensions.length / 2f)
            PLAN.getValue(each).map { Box(middle, stand.forward, it.from, it.to, it.half) }
        }
    }

    /**
     * [stands] with their room: taken in a fixed shuffled order, each given the
     * type the airport's mix picks, or the largest smaller one clear of the
     * wings and the ground already given and of [buildings], or none.
     */
    internal fun giveRoom(
        stands: List<Stand>,
        seed: Int,
        wide: Float,
        propeller: Float,
        runway: Float,
        buildings: List<List<Point>> = emptyList(),
    ): List<Stand> {
        class Given(val nose: Point, val span: Float, val ground: List<Box>)

        val result = stands.toMutableList()
        val order = stands.indices.sortedWith { a, b -> compare(random(seed + 31, a), random(seed + 31, b)) }
        val outlines = buildings.map(::Outline)
        val given = ArrayList<Given>()
        for (index in order) {
            val nose = stands[index].nose
            var room = 80f
            for (other in given) room = least(room, 2f * (level(nose, other.nose).length - other.span / 2f - 4f))
            var kind = kind(wide, propeller, random(seed + 32, index), runway, room)
            var ground: List<Box>? = null
            while (kind.dimensions.wingspan <= room) {
                val boxes = ground(kind, stands[index])
                val reach = kind.dimensions.length
                val clear = given.none { other ->
                    level(nose, other.nose).length < reach + 80f && boxes.any { box -> other.ground.any { box.overlaps(it) } }
                } && outlines.none { outline -> boxes.any { outline.overlaps(it) } }
                if (clear) {
                    ground = boxes
                    break
                }
                kind = kind.smaller ?: break
            }
            if (ground == null) continue
            val span = kind.dimensions.wingspan
            result[index] = stands[index].copy(room = span + 0.5f)
            given.add(Given(nose, span, ground))
        }
        return result
    }

    /** The type [share] (0–1) picks for an airport's mix, or the next smaller until [runway] and [room] take it. */
    internal fun kind(wide: Float, propeller: Float, share: Float, runway: Float, room: Float = Float.POSITIVE_INFINITY): Kind {
        var kind = if (share < wide) {
            if (share < wide * 0.6f) Kind.WIDE_JET else Kind.LONG_HAUL_WIDE
        } else if (share > 1f - propeller) {
            if (share > 1f - propeller * 0.25f && wide == 0f) Kind.COMMUTER_19 else Kind.REGIONAL_70
        } else {
            val jetSpan = most(0f, 1f - propeller - wide)
            if (share > wide + jetSpan * 0.70f) Kind.REGIONAL_JET_100 else Kind.NARROW_JET
        }
        while (kind.figures.runway > runway || kind.dimensions.wingspan > room) kind = kind.smaller ?: break
        return kind
    }

    internal fun kind(field: Field, share: Float, runway: Float, room: Float = Float.POSITIVE_INFINITY): Kind =
        kind(field.wide, field.propeller, share, runway, room)

    /** The level way from the nearest of [runways] to [point]. */
    internal fun away(runways: List<Runway>, point: Point): Point {
        var distance: Float? = null
        var best: Point? = null
        for (runway in runways) {
            val along = level(runway.a, runway.b)
            val t = least(1f, most(0f, level(runway.a, point).dot(along) / (runway.length * runway.length)))
            val off = level(Point(runway.a.x, 0f, runway.a.z) + along * t, point)
            val way = off.normalized
            if ((distance == null || off.length < distance) && way != null) {
                distance = off.length
                best = way
            }
        }
        return best ?: Point(1f, 0f, 0f)
    }

    // endregion

    // region The flights of an hour

    data class Flight(
        /** When it touches down or starts its roll, game seconds. */
        val time: Double,
        val landing: Boolean,
        val runway: Int,
        val kind: Kind,
        val livery: Int,
        /** Where it turns round; `null`: it is seen on the runway and in the air only. */
        val stand: Int?,
        val id: FlightID = FlightID(0, 0L, false, 0),
        /** A company route's take-off: the place, in the scene, it turns towards once climbing. */
        val target: Point? = null,
    )

    /** Where the scene's metres start in the world, in world units. */
    data class Origin(val x: Double, val y: Double) {
        companion object {
            val ZERO = Origin(0.0, 0.0)
        }
    }

    /**
     * The flights of [field] whose runway time falls in hour [hour] of day
     * [day]: spread over the hour, a take-off never within 75 seconds of a
     * landing on its runway, each at the next stand of the hour's lane. The
     * company's routes fly at their own times, out of the airport's own counts.
     */
    internal fun flights(field: Field, day: Long, hour: Int, traffic: Traffic, origin: Origin = Origin.ZERO): List<Flight> {
        var landings = 0
        var takeOffs = 0
        for (airport in field.airports) {
            if (airport !in traffic.landings.indices || hour !in traffic.landings[airport].indices) continue
            landings += traffic.landings[airport][hour]
            takeOffs += traffic.takeOffs[airport][hour]
        }
        val start = (day * SECONDS_PER_DAY).toDouble() + hour.toDouble() * 3_600.0
        val legs = traffic.routes.flatMap { route ->
            field.airports.flatMap { airport -> route.legs(airport, start, start + 3_600.0).map { route to it } }
        }
        val routeLandings = legs.count { it.second.landing }
        val routeTakeOffs = legs.size - routeLandings
        landings = maxOf(0, landings - routeLandings)
        takeOffs = maxOf(0, takeOffs - routeTakeOffs)
        if (landings + takeOffs + legs.size <= 0) return emptyList()
        val hours = day * 24L + hour.toLong()
        val salt = hours.toInt()
        // Two runways side by side share the flights.
        val pair = if (field.runways.size > 1 && field.runways[1].length > field.runways[0].length * 0.7f) 2 else 1
        // An hour gives out only its own third of the rotation, each stand once.
        val lane = lane(field, hours)
        val slots = minOf(128, lane.size)
        val turn = floorDivide(hours, 3L)
        fun stand(slot: Int): Int? =
            if (slot < slots) lane[floorModulo(turn * slots.toLong() + slot.toLong(), lane.size.toLong()).toInt()] else null
        // A lane of one stand gives it to the landing and to the take-off in turn.
        val takeOffFirst = lane.size == 1 && floorModulo(turn, 2L) == 1L
        fun slot(index: Int, landing: Boolean): Int = index * 2 + (if (landing == takeOffFirst) 1 else 0)
        fun flight(index: Int, landing: Boolean, time: Double, runway: Int): Flight {
            fun r(n: Int): Float = random(field.seed, salt, index * 8 + (if (landing) 0 else 4) + n)
            // After the routes' flights, which take the first stands.
            val stand = stand(slot(index + (if (landing) routeLandings else routeTakeOffs), landing))
            return Flight(
                time = time,
                landing = landing,
                runway = runway,
                kind = kind(field, r(0), field.runways[runway].length, stand?.let { field.stands[it].room } ?: Float.POSITIVE_INFINITY),
                livery = (r(1) * LIVERIES.size.toFloat()).toInt() % LIVERIES.size,
                stand = stand,
                id = FlightID(field.seed, hours, landing, index),
            )
        }
        fun routeFlight(route: Route, call: RouteCall, time: Double, runway: Int, slot: Int, target: Point?): Flight {
            var kind = route.kind
            while (kind.figures.runway > field.runways[runway].length) kind = kind.smaller ?: break
            val given = stand(slot)?.takeIf { field.stands[it].room >= kind.dimensions.wingspan }
            return Flight(time, call.landing, runway, kind, COMPANY_LIVERY, given, FlightID.ofLeg(call.leg, call.landing), target)
        }
        val flights = ArrayList<Flight>()
        for (index in 0 until landings) {
            flights.add(flight(index, true, start + (index.toDouble() + 0.5) * 3_600.0 / landings.toDouble(), index % pair))
        }
        legs.filter { it.second.landing }.forEachIndexed { landed, (route, call) ->
            flights.add(routeFlight(route, call, call.time, (landings + landed) % pair, slot(landed, true), null))
        }
        val touchdowns = flights.toList()
        fun clear(wanted: Double, runway: Int): Double {
            var time = wanted
            while (touchdowns.any { it.runway == runway && abs(it.time - time) < 75.0 }) time += 80.0
            return time
        }
        for (index in 0 until takeOffs) {
            val runway = (index + 1) % pair
            flights.add(flight(index, false, clear(start + (index.toDouble() + 0.25) * 3_600.0 / takeOffs.toDouble(), runway), runway))
        }
        legs.filter { !it.second.landing }.forEachIndexed { left, (route, call) ->
            val runway = (takeOffs + left + 1) % pair
            val target = target(route, call.leg, origin)
            flights.add(routeFlight(route, call, clear(call.time, runway), runway, slot(left, false), target))
        }
        return flights
    }

    /** The stands of the rotation the flights of hour [hours] turn round at: every third of them. */
    internal fun lane(field: Field, hours: Long): List<Int> {
        val lane = floorModulo(hours, 3L).toInt()
        return field.rotation.filterIndexed { offset, _ -> offset % 3 == lane }
    }

    internal fun floorDivide(a: Long, b: Long): Long = if (a >= 0L) a / b else -((-a + b - 1L) / b)

    internal fun floorModulo(a: Long, b: Long): Long = (a % b + b) % b

    /** Whether the airfields land towards the north-east on game day [day]: October to March. */
    internal fun landsNorthEast(day: Long): Boolean {
        val month = GameCalendar.date(ofDay = day).month
        return month >= 10 || month <= 3
    }

    /** Where in the scene the other end of [route] lies from the airport [leg] leaves, level. */
    internal fun target(route: Route, leg: Leg, origin: Origin): Point {
        val x = if (leg.outbound) route.farX else route.homeX
        val y = if (leg.outbound) route.farY else route.homeY
        return Point(((x - origin.x) / METRE).toFloat(), 0f, ((y - origin.y) / METRE).toFloat())
    }

    /** A place and the way it runs there. */
    data class Heading(val point: Point, val forward: Point)

    /** Where a climbing aircraft is [up] metres past [liftOff]: straight on, then turning until it heads [toward], then that way. */
    internal fun climbed(up: Double, liftOff: Point, forward: Point, toward: Point?): Heading {
        if (toward == null || !(up > STRAIGHT_OUT)) return Heading(liftOff + forward * up.toFloat(), forward)
        val left = Point(forward.z, 0f, -forward.x)
        val turn = StrictMath.atan2(toward.dot(left).toDouble(), toward.dot(forward).toDouble())
        val arc = TURN_RADIUS * abs(turn)
        val sign = if (turn < 0.0) -1.0 else 1.0
        val start = liftOff + forward * STRAIGHT_OUT.toFloat()
        fun on(angle: Double): Heading {
            val sine = StrictMath.sin(angle)
            val cosine = StrictMath.cos(angle)
            val place = start + forward * (TURN_RADIUS * sine).toFloat() + left * (sign * TURN_RADIUS * (1.0 - cosine)).toFloat()
            val way = forward * cosine.toFloat() + left * (sign * sine).toFloat()
            return Heading(place, way.normalized ?: forward)
        }
        val s = up - STRAIGHT_OUT
        if (s < arc) return on(s / TURN_RADIUS)
        val (end, way) = on(abs(turn))
        return Heading(end + way * (s - arc).toFloat(), way)
    }

    // endregion

    // region A flight laid on its field

    /** What does not change of a flight while it is seen; [pose] reads where it is. */
    class Planned(
        val flight: Flight,
        /** The runway's ends the way it is used, the level way along it, and its length, metres. */
        val from: Point,
        val to: Point,
        val forward: Point,
        val length: Double,
        val runway: Runway? = null,
        /** Whether it is used from its `b` to its `a`. */
        val turned: Boolean = false,
    ) {
        /** A landing: where it aims, its speed over the threshold, how long it brakes and how far along it has slowed. */
        var aim: Double = 0.0
        var speed: Double = 0.0
        var stop: Double = 0.0
        var slowed: Double = 0.0

        /** A take-off: where its roll starts and how long it lasts. */
        var start: Double = 0.0
        var roll: Double = 0.0

        /** With a stand the taxiways reach: how long it rolls on to its taxiway, its way, its length, its taxi and its push back. */
        var rolled: Double? = null
        var path: List<Point> = emptyList()
        var total: Double = 0.0
        var taxi: Double = 0.0
        var push: Double = 0.0

        /** Its stand, where its middle stands there, the way it points, and the point it is pushed back to. */
        var stand: Int? = null
        var parked: Point = Point.ZERO
        var facing: Point = Point(1f, 0f, 0f)
        var bridged: Boolean = false
        var node: Point = Point.ZERO

        /** On the runway [s] metres from the end it starts at, on the runway's own ground. */
        fun onRunway(s: Double, height: Double = 0.0, pitch: Double = 0.0): Drawn {
            val share = least(1.0, most(0.0, s / length)).toFloat()
            val level = if (runway != null) {
                runway.height((if (turned) 1f - share else share) * runway.length)
            } else {
                from.y + (to.y - from.y) * share
            }
            val ground = Point(from.x + forward.x * s.toFloat(), level, from.z + forward.z * s.toFloat())
            return Drawn(ground, height.toFloat(), forward, pitch.toFloat(), flight.kind, flight.livery, true, flight = flight.id)
        }

        fun drawn(ground: Point, forward: Point): Drawn =
            Drawn(ground, 0f, forward, 0f, flight.kind, flight.livery, true, flight = flight.id)

        /** The way round on the runway at [s] metres along it: a landing going back ([ahead]), or a take-off lining up. */
        fun turnRound(s: Double, ahead: Boolean): List<Point> {
            val side = Point(forward.z, 0f, -forward.x) * 9f
            if (ahead) {
                return listOf(onRunway(s).ground, onRunway(s + 28.0).ground, onRunway(s + 34.0).ground + side, onRunway(s + 10.0).ground + side)
            }
            return listOf(onRunway(s + 45.0).ground + side, onRunway(s - 14.0).ground + side, onRunway(s - 18.0).ground)
        }

        val atStand: Drawn
            get() = Drawn(parked, 0f, facing, 0f, flight.kind, flight.livery, false, stand, bridged, flight.id, Phase.PARKED)
    }

    private class Exit(val link: Link, val s: Double)

    /** [flight] laid on [field], landing towards the north-east or not. */
    internal fun plan(flight: Flight, field: Field, northEast: Boolean): Planned? {
        val runway = field.runways[flight.runway]
        // x east, z south: north-east is +x, −z.
        val along = level(runway.a, runway.b)
        val turned = (along.x - along.z > 0f) != northEast
        val from = if (turned) runway.b else runway.a
        val to = if (turned) runway.a else runway.b
        val forward = level(from, to).normalized ?: return null
        val length = runway.length.toDouble()
        val figures = flight.kind.figures
        val plan = Planned(flight, from, to, forward, length, runway, turned)
        val stand = flight.stand?.let { field.stands[it] }
        val node = stand?.node
        // The taxiways' meetings with this runway that have a way to the stand's point.
        val exits = if (node == null) {
            emptyList()
        } else {
            field.links.filter { it.runway == flight.runway && (it.next[node] >= 0 || it.node == node) }
                .map { Exit(it, if (turned) length - it.along.toDouble() else it.along.toDouble()) }
        }
        if (stand != null && node != null) {
            plan.stand = flight.stand
            plan.parked = stand.nose - stand.forward * (flight.kind.dimensions.length / 2f)
            plan.facing = stand.forward
            plan.bridged = stand.bridged
            plan.node = field.nodes[node]
        }
        if (flight.landing) {
            plan.aim = least(400.0, length * 0.14)
            plan.speed = figures.approach
            plan.stop = (plan.speed - TAXI_SPEED) / BRAKING
            plan.slowed = plan.aim + plan.speed * plan.stop - BRAKING * plan.stop * plan.stop / 2.0
            // Off by the first taxiway past where it has slowed; or, all of them behind it, it turns round on the runway.
            val ahead = exits.filter { it.s > plan.slowed + 20.0 }.minByOrNull { it.s }
            val behind = exits.maxByOrNull { it.s }
            if (node != null && ahead != null) {
                plan.rolled = (ahead.s - 20.0 - plan.slowed) / TAXI_SPEED
                plan.path = listOf(plan.onRunway(ahead.s - 20.0).ground, plan.onRunway(ahead.s).ground) +
                    field.way(node, ahead.link).reversed() + plan.parked
                plan.total = length(plan.path)
            } else if (node != null && behind != null) {
                plan.rolled = 0.0
                plan.path = plan.turnRound(plan.slowed, true) + plan.onRunway(behind.s).ground +
                    field.way(node, behind.link).reversed() + plan.parked
                plan.total = length(plan.path)
            }
        } else {
            plan.start = least(70.0, length * 0.04)
            plan.roll = figures.liftOff / THRUST
            // The runway its roll takes, and a third more.
            val needed = THRUST * plan.roll * plan.roll / 2.0 * 1.3
            val entries = exits.filter { it.s < length * 0.5 && length - (it.s + 25.0) >= least(needed, length * 0.5) }
            val entry = entries.minByOrNull { it.s }
            val far = exits.minByOrNull { it.s }
            if (node != null && entry != null) {
                plan.start = most(plan.start, least(entry.s, length - figures.runway.toDouble() * 0.6)) + 25.0
                plan.path = field.way(node, entry.link) + plan.onRunway(entry.s).ground + plan.onRunway(plan.start).ground
            } else if (node != null && far != null) {
                // No taxiway near the runway's start: back along the runway, and round there.
                plan.path = field.way(node, far.link) + plan.onRunway(far.s).ground + plan.turnRound(plan.start, false) +
                    plan.onRunway(plan.start).ground
            }
            if (plan.path.isNotEmpty()) {
                plan.total = length(plan.path)
                plan.taxi = plan.total / TAXI_SPEED
                plan.push = (plan.node - plan.parked).length.toDouble() / PUSH_SPEED
                plan.rolled = 0.0
            }
        }
        // Its way and its stand on the drawn ground.
        plan.path = field.onGround(plan.path)
        plan.parked = field.onGround(plan.parked)
        return plan
    }

    internal fun pose(flight: Flight, field: Field, second: Double, northEast: Boolean): Drawn? =
        plan(flight, field, northEast)?.let { pose(it, second) }

    /** Where [plan]'s flight is at game second [second], or `null` before it is seen or after it has gone. */
    internal fun pose(plan: Planned, second: Double): Drawn? {
        val t = second - plan.flight.time
        return if (plan.flight.landing) landingPose(plan, t) else if (t > 0.0) leavingPose(plan, t) else waitingPose(plan, t)
    }

    private fun landingPose(plan: Planned, t: Double): Drawn? {
        if (t < 0.0) {
            val out = -t * plan.speed
            if (!(out < SEEN_FROM)) return null
            val height = Kinematics.landingApproachHeight(out)
            return plan.onRunway(plan.aim - out, height, Kinematics.landingApproachPitch(out)).copy(phase = Phase.APPROACH)
        }
        if (t < plan.stop) {
            val s = plan.aim + plan.speed * t - BRAKING * t * t / 2.0
            return plan.onRunway(s, pitch = Kinematics.landingDerotationPitch(t)).copy(phase = Phase.LANDING_ROLL)
        }
        val s = plan.slowed + TAXI_SPEED * (t - plan.stop)
        // No way to a stand: gone by the runway's end.
        val rolled = plan.rolled ?: return if (s < plan.length - 60.0) plan.onRunway(s).copy(phase = Phase.LANDING_ROLL) else null
        if (t < plan.stop + rolled) return plan.onRunway(s).copy(phase = Phase.TAXI_IN)
        val travelled = TAXI_SPEED * (t - plan.stop - rolled)
        if (travelled < plan.total) {
            val at = point(plan.path, travelled)
            return plan.drawn(at.point, at.forward).copy(phase = Phase.TAXI_IN)
        }
        return if (travelled < plan.total + TURNAROUND * TAXI_SPEED) plan.atStand else null
    }

    private fun leavingPose(plan: Planned, t: Double): Drawn? {
        val flight = plan.flight
        if (t < plan.roll) {
            return plan.onRunway(plan.start + THRUST * t * t / 2.0, pitch = Kinematics.takeOffRotationPitch(t, plan.roll))
                .copy(phase = Phase.TAKE_OFF_ROLL)
        }
        val climbTime = t - plan.roll
        val (up, height) = Kinematics.climbPosition(climbTime, plan.roll * THRUST)
        val pitch = Kinematics.climbPitch(climbTime)
        val gear = Kinematics.gearDeployment(Phase.CLIMB, climbTime)
        val lifted = plan.start + THRUST * plan.roll * plan.roll / 2.0
        if (!(height < CRUISE_HEIGHT)) return null
        if (flight.id.leg == null) return plan.onRunway(lifted + up, height, pitch).copy(phase = Phase.CLIMB, gearDeployment = gear)
        // A route's aircraft turns towards where it flies.
        val off = plan.onRunway(lifted).ground
        val at = climbed(up, off, plan.forward, flight.target?.let { level(off, it).normalized })
        return Drawn(
            at.point, height.toFloat(), at.forward, pitch.toFloat(), flight.kind, flight.livery, true,
            flight = flight.id, phase = Phase.CLIMB, gearDeployment = gear,
        )
    }

    private fun waitingPose(plan: Planned, t: Double): Drawn? {
        // It waits lined up for 25 seconds.
        if (t > -25.0) return plan.onRunway(plan.start).copy(phase = Phase.LINE_UP)
        if (plan.rolled == null) return null
        // Backwards in time from there: its taxi, a pause, and the push back.
        var before = -25.0 - t
        if (before < plan.taxi) {
            val at = point(plan.path, (plan.taxi - before) * TAXI_SPEED)
            return plan.drawn(at.point, at.forward).copy(phase = Phase.TAXI_OUT)
        }
        before -= plan.taxi
        val out = level(plan.parked, plan.node).normalized ?: (plan.facing * -1f)
        if (before < PUSH_PAUSE) {
            val onward = point(plan.path, 0.0).forward
            val turn = (before / PUSH_PAUSE).toFloat()
            return plan.drawn(plan.node, (onward * (1f - turn) + out * -turn).normalized ?: onward).copy(phase = Phase.PUSH_BACK)
        }
        before -= PUSH_PAUSE
        // A microsecond's guard, so one held at its stand does not flicker into the push back.
        if (before < plan.push - 1e-6) {
            val share = (before / plan.push).toFloat()
            val way = (out * -1f * (1f - share) + plan.facing * share).normalized ?: plan.facing
            return plan.drawn(plan.node + (plan.parked - plan.node) * share, way).copy(phase = Phase.PUSH_BACK)
        }
        return if (before - plan.push < TURNAROUND) plan.atStand else null
    }

    /** How long the level line [path] is, metres. */
    internal fun length(path: List<Point>): Double {
        var sum = 0.0
        for (i in 1 until path.size) sum += level(path[i - 1], path[i]).length.toDouble()
        return sum
    }

    /** The point [distance] metres along [path] and the way it runs there, turning over the 16 m round a corner. */
    internal fun point(path: List<Point>, distance: Double): Heading {
        fun plain(distance: Double): Point {
            var left = most(0.0, distance).toFloat()
            for (i in 1 until path.size) {
                val a = path[i - 1]
                val b = path[i]
                val step = level(a, b).length
                if (left <= step && step > 0f) return a + (b - a) * (left / step)
                left -= step
            }
            return path[path.size - 1]
        }
        val total = length(path)
        val behind = plain(most(0.0, distance - 8.0))
        val ahead = plain(least(total, distance + 8.0))
        return Heading(plain(distance), level(behind, ahead).normalized ?: Point(1f, 0f, 0f))
    }

    // endregion

    // region Who waits for whom on the taxiways (`AirportTaxiConflictResolver.swift`)

    /** [lower] until [upper], as Swift's `Range`. */
    data class Interval(val lower: Double, val upper: Double) {
        init {
            require(lower <= upper) { "An interval runs forward" }
        }

        val isEmpty: Boolean get() = lower == upper

        operator fun contains(second: Double): Boolean = second >= lower && second < upper

        fun overlaps(other: Interval): Boolean = !(other.upper <= lower || upper <= other.lower || isEmpty || other.isEmpty)
    }

    /** One airfield's taxi paths resolved together. Only the time used to draw ground movement can change. */
    object Taxi {
        class Flight(
            val id: FlightID,
            val kind: Kind,
            /** Runway time for priority, in game seconds. */
            val scheduledSecond: Double,
            /** The centre line after the push back, in scene metres. */
            val path: List<Point>,
            val startSecond: Double,
            slack: Double,
            val pushbackFrom: Point? = null,
        ) {
            /** Spare seconds after all its movement and the turn. */
            val slack: Double = if (slack.isFinite()) most(0.0, slack) else 0.0
            internal val push: Double = if (pushbackFrom != null && path.isNotEmpty()) length(listOf(pushbackFrom, path[0])) else 0.0
            internal val taxiStart: Double =
                if (pushbackFrom != null && path.isNotEmpty()) startSecond + push / PUSH_SPEED + PUSH_PAUSE else startSecond
            internal val finish: Double = taxiStart + length(path) / TAXI_SPEED

            internal fun ground(second: Double): Point? {
                val node = path.firstOrNull() ?: return null
                if (!(second >= startSecond && second < finish)) return null
                if (pushbackFrom != null && second < taxiStart) {
                    val pushed = (second - startSecond) * PUSH_SPEED
                    return if (pushed < push) pushbackFrom + (node - pushbackFrom) * (pushed / push).toFloat() else node
                }
                return point(path, (second - taxiStart) * TAXI_SPEED).point
            }

            /** When it covers the way from [from] to [to] metres past `path[0]`, the push back at negative ones. */
            internal fun occupancy(from: Double, to: Double): Interval {
                val length = kind.dimensions.length.toDouble()
                fun time(distance: Double, entering: Boolean): Double =
                    if (pushbackFrom != null && (distance < 0.0 || (distance == 0.0 && entering))) {
                        startSecond + (push + distance) / PUSH_SPEED
                    } else {
                        taxiStart + distance / TAXI_SPEED
                    }
                return Interval(time(from - (length / 2.0 + 1.3), true), time(to + 0.7 * length, false))
            }

            companion object {
                /** [plan]'s taxi; `null` without a way to a stand. A departure can shorten its line-up, never move its roll. */
                fun of(plan: Planned): Flight? {
                    val rolled = plan.rolled
                    if (rolled == null || plan.path.size <= 1) return null
                    val flight = plan.flight
                    val budget = (TAXI_MINUTES * 60L).toDouble()
                    if (flight.landing) {
                        val roll = plan.stop + rolled
                        return Flight(flight.id, flight.kind, flight.time, plan.path, flight.time + roll, budget - roll - plan.total / TAXI_SPEED)
                    }
                    val travel = plan.push + PUSH_PAUSE + plan.taxi
                    val start = flight.time - 25.0 - travel
                    return Flight(flight.id, flight.kind, flight.time, plan.path, start, least(25.0, budget - travel), plan.parked)
                }
            }
        }

        data class Hold(
            val point: Point,
            val interval: Interval,
            /** The second to sample in the original plan while stopped. */
            val pathSecond: Double,
            internal val cumulativeDelay: Double,
        )

        class Movement(val flight: Flight, val holds: List<Hold>) {
            /** The second of the original plan it is drawn at. */
            fun visualSecond(second: Double): Double {
                val hold = holds.lastOrNull { it.interval.lower <= second } ?: return second
                if (second in hold.interval) return hold.pathSecond
                return if (second < flight.finish + hold.cumulativeDelay) second - hold.cumulativeDelay else second
            }

            /** `null` outside its push back and taxi. */
            fun ground(second: Double): Point? = flight.ground(visualSecond(second))

            internal fun occupied(nominal: Interval): Interval {
                val before = holds.lastOrNull { it.pathSecond < nominal.lower }?.cumulativeDelay ?: 0.0
                val through = holds.lastOrNull { it.pathSecond < nominal.upper }?.cumulativeDelay ?: 0.0
                return Interval(nominal.lower + before, nominal.upper + through)
            }
        }

        enum class ConflictKind(val rawValue: String) {
            CROSSING("crossing"),
            SHARED_EDGE("sharedEdge"),
            HEAD_ON("headOn"),
            PUSHBACK("pushback"),
        }

        data class Conflict(
            val kind: ConflictKind,
            val priority: FlightID,
            val yielding: FlightID,
            /** One point at a junction; else the shared edge in the yielding aircraft's direction. */
            val from: Point,
            val to: Point,
            val reserved: Interval,
            val requested: Interval,
            val resolved: Interval,
            /** How far from here the yielding aircraft's nose waits. */
            internal val clearing: Double,
        ) {
            internal val releaseDelay: Double
                get() {
                    val delay = reserved.upper - requested.lower
                    // Never enter one representable instant too early.
                    return if (requested.lower + delay < reserved.upper) Math.nextUp(delay) else delay
                }
        }

        enum class Reason(val rawValue: String) {
            INSUFFICIENT_SLACK("insufficientSlack"),
            NO_HOLD_POINT("noHoldPoint"),
        }

        data class Diagnostic(val flight: FlightID, val reason: Reason, val requiredDelay: Double, val availableSlack: Double)

        class Schedule(val movements: List<Movement>, val conflicts: List<Conflict>, val diagnostics: List<Diagnostic>)

        private class Laid(val movement: Movement, val segments: List<Segment>, val occupied: Interval)

        /** Each flight once, competitors across an hour or a day too. */
        fun resolve(flights: List<Flight>): Schedule {
            val laid = ArrayList<Laid>()
            val conflicts = ArrayList<Conflict>()
            val diagnostics = ArrayList<Diagnostic>()
            for (flight in flights.sortedWith(PRECEDENCE)) {
                val path = segments(flight)
                val span = flight.occupancy(-flight.push, path.lastOrNull()?.distance(1.0) ?: 0.0)
                val window = Interval(span.lower, span.upper + flight.slack)
                val checks = laid.filter { it.occupied.overlaps(window) }.flatMap { encounters(flight, path, it.movement, it.segments) }
                val (movement, found) = schedule(flight, checks, diagnostics)
                for (check in found) conflicts.add(check.copy(resolved = movement.occupied(check.requested)))
                laid.add(Laid(movement, path, movement.occupied(span)))
            }
            return Schedule(laid.map { it.movement }, conflicts, diagnostics)
        }

        /** By runway time, then the airport's own flights before the routes', each by its numbers. */
        private val PRECEDENCE: Comparator<Flight> = Comparator<Flight> { a, b -> compare(a.scheduledSecond, b.scheduledSecond) }
            .thenBy { it.id.leg != null }
            .thenComparing { a, b ->
                val x = a.id
                val y = b.id
                if (x.leg != null && y.leg != null) {
                    compareValuesBy(x, y, { it.leg?.route }, { it.leg?.departure }, { it.leg?.outbound }, { it.leg?.airport }, { it.landing })
                } else {
                    compareValuesBy(x, y, { it.field }, { it.hours }, { it.landing }, { it.index }, { it.santa ?: -1 })
                }
            }

        /**
         * Groups overlapping footprints on this path: it does not enter the
         * first junction until there is space to clear the last in the group.
         */
        private fun schedule(flight: Flight, checks: List<Conflict>, diagnostics: MutableList<Diagnostic>): Pair<Movement, List<Conflict>> {
            val ordered = checks.sortedWith { a, b -> compare(a.requested.lower, b.requested.lower) }
            val conflicts = ArrayList<Conflict>()
            val holds = ArrayList<Hold>()
            var at = 0
            var delay = 0.0
            var clear = flight.startSecond
            while (at < ordered.size) {
                val entry = ordered[at].requested.lower
                // All of the push back is released together at the stand.
                var exit = most(ordered[at].requested.upper, flight.taxiStart)
                val start = at
                while (at < ordered.size && ordered[at].requested.lower <= exit) {
                    exit = most(exit, ordered[at].requested.upper)
                    at += 1
                }
                // Each reservation forbids an open interval of delays: its right ends once, in order.
                val previous = delay
                var reach = 0.0
                for (check in ordered.subList(start, at).sortedWith { a, b -> compare(a.releaseDelay, b.releaseDelay) }) {
                    val candidate = Interval(check.requested.lower + delay, check.requested.upper + delay)
                    if (candidate.overlaps(check.reserved)) {
                        conflicts.add(check)
                        delay = check.releaseDelay
                        reach = most(reach, check.clearing)
                    } else if (check.requested.overlaps(check.reserved)) {
                        conflicts.add(check)
                    }
                }
                if (delay > previous) {
                    // It holds upstream with its nose outside the wing tip it waits for; a push back waits at its stand.
                    val lead = most(1.0, reach - 1.3)
                    val stop = if (entry <= flight.taxiStart) {
                        flight.startSecond
                    } else {
                        most(most(clear, flight.taxiStart), entry - lead / TAXI_SPEED)
                    }
                    val point = if (delay < flight.slack && stop >= clear && stop < entry) flight.ground(stop) else null
                    if (point == null) {
                        val reason = if (delay < flight.slack) Reason.NO_HOLD_POINT else Reason.INSUFFICIENT_SLACK
                        diagnostics.add(Diagnostic(flight.id, reason, delay, flight.slack))
                        // All or nothing: later flights see the original path and time.
                        return Movement(flight, emptyList()) to checks.filter { it.requested.overlaps(it.reserved) }
                    }
                    holds.add(Hold(point, Interval(stop + previous, stop + delay), stop, delay))
                }
                clear = most(clear, exit)
            }
            return Movement(flight, holds) to conflicts
        }

        private class Shared(val from: Double, val to: Double, val otherFrom: Double, val otherTo: Double)

        private class Segment(val a: Point, val b: Point, val offset: Double, val length: Double) {
            fun distance(t: Double): Double = offset + length * t

            /** The shares of both lines they have in common: a point where they cross, a stretch along one line. */
            fun intersection(other: Segment): Shared? {
                val x = b.x.toDouble() - a.x.toDouble()
                val z = b.z.toDouble() - a.z.toDouble()
                val u = other.b.x.toDouble() - other.a.x.toDouble()
                val v = other.b.z.toDouble() - other.a.z.toDouble()
                val dx = other.a.x.toDouble() - a.x.toDouble()
                val dz = other.a.z.toDouble() - a.z.toDouble()
                val cross = x * v - z * u
                // A centimetre of `Float` rounding is allowed at both ends.
                val offset = dx * z - dz * x
                val aligned = abs(cross) <= 0.001 * length * other.length &&
                    abs(offset) <= 0.01 * length && abs(offset - cross) <= 0.01 * length
                if (!aligned) {
                    if (cross == 0.0) return null
                    val t = (dx * v - dz * u) / cross
                    val s = (dx * z - dz * x) / cross
                    return if (t >= 0.0 && t <= 1.0 && s >= 0.0 && s <= 1.0) Shared(t, t, s, s) else null
                }
                val isEastWest = abs(x) >= abs(z)
                val axis = if (isEastWest) x else z
                val step = if (isEastWest) u else v
                val delta = if (isEastWest) dx else dz
                val p = delta / axis
                val q = (delta + step) / axis
                val lo = most(0.0, least(p, q))
                val hi = least(1.0, most(p, q))
                if (!(lo <= hi)) return null
                val r = -delta / step
                val s = (axis - delta) / step
                val start = most(0.0, least(r, s))
                val end = least(1.0, most(r, s))
                return if (start <= end) Shared(lo, hi, start, end) else null
            }
        }

        private fun segments(flight: Flight): List<Segment> {
            val points = listOfNotNull(flight.pushbackFrom) + flight.path
            val result = ArrayList<Segment>()
            var offset = -flight.push
            for ((a, b) in points.zipWithNext()) {
                val length = level(a, b).length.toDouble()
                if (!(length > 0.0)) continue
                result.add(Segment(a, b, offset, length))
                offset += length
            }
            return result
        }

        private fun encounters(flight: Flight, path: List<Segment>, prior: Movement, other: List<Segment>): List<Conflict> {
            // Consecutive segments can report the same vertex: each check once, in the path's order.
            val checks = LinkedHashMap<List<Any>, Conflict>()
            val clearing = prior.flight.kind.dimensions.wingspan.toDouble() / 2.0 + WINGTIP_CLEARANCE
            for (a in path) {
                for (b in other) {
                    val shared = a.intersection(b) ?: continue
                    val here = a.distance(shared.from)
                    val there = b.distance(shared.otherFrom)
                    val requested = flight.occupancy(here, a.distance(shared.to))
                    val reserved = prior.occupied(prior.flight.occupancy(there, b.distance(shared.otherTo)))
                    // An edge already clear forces no hold; later encounters stay reachable after waiting.
                    if (!(reserved.upper > requested.lower && reserved.lower < requested.upper + flight.slack)) continue
                    val kind = if (shared.from < shared.to) {
                        val opposed = (a.b.x - a.a.x) * (b.b.x - b.a.x) + (a.b.z - a.a.z) * (b.b.z - b.a.z) < 0f
                        if (opposed) ConflictKind.HEAD_ON else ConflictKind.SHARED_EDGE
                    } else if ((flight.pushbackFrom != null && here <= 0.0) || (prior.flight.pushbackFrom != null && there <= 0.0)) {
                        ConflictKind.PUSHBACK
                    } else {
                        ConflictKind.CROSSING
                    }
                    val from = a.a + (a.b - a.a) * shared.from.toFloat()
                    val to = a.a + (a.b - a.a) * shared.to.toFloat()
                    val check = Conflict(kind, prior.flight.id, flight.id, from, to, reserved, requested, requested, clearing)
                    // −0 and 0 are one number to Swift's `==`.
                    val key = listOf(
                        kind, from + Point.ZERO, to + Point.ZERO,
                        reserved.lower + 0.0, reserved.upper + 0.0, requested.lower + 0.0, requested.upper + 0.0,
                    )
                    checks.putIfAbsent(key, check)
                }
            }
            return checks.values.toList()
        }
    }

    // endregion

    // region The airfields of a scene

    /** The map's edges in the scene. */
    data class Edges(val fromX: Float, val toX: Float, val fromZ: Float, val toZ: Float)

    /** One airfield's holds round an hour, and how each flight is drawn with them. */
    class TaxiSchedule(val schedule: Taxi.Schedule) {
        val holds: Map<FlightID, Taxi.Movement> = LinkedHashMap<FlightID, Taxi.Movement>().apply {
            for (movement in schedule.movements) if (movement.holds.isNotEmpty()) put(movement.flight.id, movement)
        }

        fun visualSecond(id: FlightID, second: Double): Double = holds[id]?.visualSecond(second) ?: second
    }

    /** What a frame reads again and again, kept: each hour's flights laid, its holds, and each day's parked aircraft. */
    private class Kept {
        data class Hour(val field: Int, val hours: Long, val routes: Long)

        data class Day(val field: Int, val day: Long, val turning: Boolean)

        private class Moment(val second: Double, val traffic: Long?, val still: Boolean, val drawn: List<Drawn>)

        private val lock = Any()
        private val hours = LinkedHashMap<Hour, List<Planned>>()
        private val days = LinkedHashMap<Day, List<Drawn>>()
        private val taxiSchedules = LinkedHashMap<Hour, TaxiSchedule>()
        private var taxiResolutions = 0
        private var last: Moment? = null

        /** A paused game asks for the same moment every frame. */
        fun moment(second: Double, traffic: Long?, still: Boolean, make: () -> List<Drawn>): List<Drawn> {
            synchronized(lock) { last }?.let { if (it.second == second && it.traffic == traffic && it.still == still) return it.drawn }
            val made = make()
            synchronized(lock) { last = Moment(second, traffic, still, made) }
            return made
        }

        fun plans(key: Hour, make: () -> List<Planned>): List<Planned> = synchronized(lock) {
            hours[key] ?: run {
                // Only the hours no longer seen go, not those drawn now.
                if (hours.size > MOST_HOURS) hours.keys.removeAll { abs(it.hours - key.hours) > HOURS_KEPT }
                make().also { hours[key] = it }
            }
        }

        /** Worked out outside the lock; of two at once the first is kept. */
        fun taxiSchedule(key: Hour, make: () -> TaxiSchedule): TaxiSchedule {
            synchronized(lock) { taxiSchedules[key] }?.let { return it }
            val made = make()
            return synchronized(lock) {
                taxiSchedules[key] ?: run {
                    if (taxiSchedules.size > MOST_HOURS) taxiSchedules.keys.removeAll { abs(it.hours - key.hours) > HOURS_KEPT }
                    taxiSchedules[key] = made
                    taxiResolutions += 1
                    made
                }
            }
        }

        fun parked(key: Day, make: () -> List<Drawn>): List<Drawn> = synchronized(lock) {
            days[key] ?: run {
                if (days.size > MOST_DAYS) days.keys.removeAll { it.day != key.day }
                make().also { days[key] = it }
            }
        }

        val hoursCount: Int get() = synchronized(lock) { hours.size }
        val taxiResolutionsCount: Int get() = synchronized(lock) { taxiResolutions }
        val taxiSchedulesCount: Int get() = synchronized(lock) { taxiSchedules.size }
    }

    /** How many hours' flights are kept before the old ones go, how far from the hour asked for one stays, and how many days'. */
    const val MOST_HOURS: Int = 200
    const val HOURS_KEPT: Long = 4L
    const val MOST_DAYS: Int = 60

    /** A flight is looked for this near its runway time, seconds. */
    private const val SEEN_WITHIN: Double = 5_400.0

    /** The airfields of a scene, laid for the aircraft drawn each frame. */
    class Laid(
        val fields: List<Field>,
        /** Past them there is no ground to follow an aircraft over; `null`: no edges. */
        val edges: Edges? = null,
        val sceneOrigin: Origin = Origin.ZERO,
    ) {
        private val kept = Kept()
        val isEmpty: Boolean get() = fields.isEmpty()

        internal val keptHours: Int get() = kept.hoursCount
        internal val resolvedTaxiBatches: Int get() = kept.taxiResolutionsCount
        internal val keptTaxiSchedules: Int get() = kept.taxiSchedulesCount

        /**
         * The aircraft at game second [second]: those parked, and with [traffic]
         * and not [still] those landing, leaving and taxiing. With [still]
         * (Reduce Motion) the flights' aircraft are only seen standing.
         */
        fun aircraft(second: Double, traffic: Traffic?, still: Boolean = false): List<Drawn> =
            kept.moment(second, traffic?.let { it.day * 7_919L + it.routesKey }, still) { worked(second, traffic, still) }

        private fun worked(second: Double, traffic: Traffic?, still: Boolean): List<Drawn> {
            val centerHours = absoluteHour(second)
            val day = Math.floorDiv(centerHours, 24L)
            val drawn = ArrayList<Drawn>()
            for ((number, field) in fields.withIndex()) {
                val flies = traffic != null && field.airports.isNotEmpty()
                drawn.addAll(kept.parked(Kept.Day(number, day, flies)) { parked(field, day, if (flies) field.rotation.toSet() else emptySet()) })
                if (traffic == null || !flies) continue
                val taxi = if (still) null else taxiSchedule(number, centerHours, traffic)
                for (hours in centerHours - 2L..centerHours + 2L) {
                    for (plan in plans(number, hours, traffic)) {
                        val pose = resolvedPose(plan, second, taxi) ?: continue
                        if (!still || !pose.flying) drawn.add(pose)
                    }
                }
            }
            return drawn
        }

        /** Parked all day: most of the stands no flight turns round at. */
        private fun parked(field: Field, day: Long, turning: Set<Int>): List<Drawn> {
            val salt = day.toInt()
            val parked = ArrayList<Drawn>()
            for ((index, stand) in field.stands.withIndex()) {
                if (index in turning) continue
                fun r(n: Int): Float = random(field.seed + 101, index, salt * 4 + n)
                if (!(r(0) < 0.9f && stand.room > 16f)) continue
                val kind = kind(field, r(1), field.runways[0].length, stand.room)
                parked.add(
                    Drawn(
                        ground = stand.nose - stand.forward * (kind.dimensions.length / 2f),
                        height = 0f,
                        forward = stand.forward,
                        pitch = 0f,
                        kind = kind,
                        livery = (r(2) * LIVERIES.size.toFloat()).toInt() % LIVERIES.size,
                        flying = false,
                        stand = index,
                        bridged = stand.bridged,
                    ),
                )
            }
            return parked
        }

        private fun resolvedPose(plan: Planned, second: Double, taxi: TaxiSchedule?): Drawn? {
            if (!(abs(plan.flight.time - second) < SEEN_WITHIN)) return null
            return pose(plan, taxi?.visualSecond(plan.flight.id, second) ?: second)
        }

        /** The holds of field [number], worked out once for the hour [centerHours] and the ones either side. */
        internal fun taxiSchedule(number: Int, centerHours: Long, traffic: Traffic): TaxiSchedule =
            kept.taxiSchedule(Kept.Hour(number, centerHours, traffic.routesKey)) {
                val seen = LinkedHashSet<FlightID>()
                val flights = (centerHours - 1L..centerHours + 1L)
                    .flatMap { plans(number, it, traffic) }
                    .filter { seen.add(it.flight.id) }
                    .mapNotNull(Taxi.Flight::of)
                TaxiSchedule(
                    if (flights.size > 1) {
                        Taxi.resolve(flights)
                    } else {
                        Taxi.Schedule(flights.map { Taxi.Movement(it, emptyList()) }, emptyList(), emptyList())
                    },
                )
            }

        /** The flights of field [number] in game hour [hours], laid once with the numbers that first asked for them. */
        private fun plans(number: Int, hours: Long, traffic: Traffic): List<Planned> {
            val field = fields[number]
            return kept.plans(Kept.Hour(number, hours, traffic.routesKey)) {
                val day = Math.floorDiv(hours, 24L)
                val northEast = landsNorthEast(day)
                flights(field, day, Math.floorMod(hours, 24L).toInt(), traffic, sceneOrigin).mapNotNull { plan(it, field, northEast) }
            }
        }

        /** Flight [id]'s aircraft at [second], as [aircraft] draws it; `null` when it is not seen. */
        fun aircraft(id: FlightID, second: Double, traffic: Traffic?, still: Boolean = false): Drawn? {
            if (still || traffic == null) return null
            val leg = id.leg
            val number = fields.indexOfFirst { if (leg != null) leg.airport in it.airports else it.seed == id.field }
            if (number < 0) return null
            val hours = if (leg != null) {
                // The hour its runway time falls in, or the next: a take-off waits for a landing.
                val route = traffic.route(leg.route) ?: return null
                val first = floor(route.runwaySecond(leg, id.landing) / 3_600.0).toLong()
                listOf(first, first + 1L)
            } else {
                listOf(id.hours)
            }
            val plan = hours.firstNotNullOfOrNull { at -> plans(number, at, traffic).firstOrNull { it.flight.id == id } } ?: return null
            if (!(abs(plan.flight.time - second) < SEEN_WITHIN)) return null
            return resolvedPose(plan, second, taxiSchedule(number, absoluteHour(second), traffic))
        }

        /** The game's airport (its place in the world's) flight [id] lands at or leaves. */
        fun airport(id: FlightID): Int? = if (id.leg != null) id.leg.airport else fields.firstOrNull { it.seed == id.field }?.airports?.firstOrNull()

        /**
         * Adds the aircraft to [frame] seen from [eye]: whole close up, their
         * far models from farther, a soft shadow under each, the vehicles by a
         * parked one, and the moving ones' lamps. The one [following] names is
         * always drawn whole.
         */
        fun add(
            frame: Frame,
            pack: ModelPack,
            second: Double,
            traffic: Traffic?,
            eye: Point,
            reach: Float = 1f,
            still: Boolean = false,
            following: FlightID? = null,
            blink: Double? = null,
            lit: Boolean = true,
            lamps: Lamps = Lamps { _, _ -> emptyList() },
        ) {
            if (fields.isEmpty()) return
            val models = Kind.entries.associateWith { kind ->
                (pack.index(name(kind)) ?: return) to (pack.index(name(kind, far = true)) ?: return)
            }
            val seen = aircraft(second, traffic, still).map { (it.ground + Point(0f, it.height, 0f) - eye).length to it }
                .filter { (distance, aircraft) -> (following != null && aircraft.flight == following) || distance < FAR_REACH }
                .sortedWith { a, b -> compare(a.first, b.first) }
            val vehicles = Vehicle.entries.associateWith { pack.index(name(it)) }
            var whole = 0
            var far = 0
            for ((distance, aircraft) in seen) {
                if (distance < VEHICLE_REACH * reach && aircraft.stand != null) {
                    for (parked in vehicles(aircraft, aircraft.stand)) {
                        val model = vehicles[parked.vehicle] ?: continue
                        frame.instances.add(prop(model, parked.at + Point(0f, APRON_LIFT, 0f), parked.forward, 1f, 0xFF_FFFFu))
                    }
                }
                val followed = following != null && aircraft.flight == following
                val near = followed || (distance < NEAR_REACH * reach && whole < MOST_NEAR)
                if (lit && aircraft.flying && distance < GLOW_REACH) frame.lamps.addAll(lamps.of(aircraft, blink))
                if (near) {
                    whole += 1
                } else {
                    // The nearest first; one in the air is always drawn.
                    if (!(far < MOST_FAR || aircraft.height > 0f)) continue
                    far += 1
                }
                val pair = models.getValue(aircraft.kind)
                frame.instances.add(instance(if (near) pair.first else pair.second, aircraft))
                val darkness = 0.3f * most(0f, 1f - aircraft.height / 120f)
                if (darkness > 0.02f && distance < SHADOW_REACH) addShadows(frame, aircraft, darkness)
            }
        }

        /** Its shadow: the fuselage's and the wings'. */
        private fun addShadows(frame: Frame, aircraft: Drawn, darkness: Float) {
            val size = aircraft.kind.dimensions
            val lift = Point(0f, PAINT_LIFT + 0.03f, 0f)
            for ((length, width, ahead) in listOf(
                Triple(size.length, size.height * 0.35f, 0f),
                Triple(size.length * 0.16f, size.wingspan, size.length * 0.03f),
            )) {
                val centre = aircraft.ground + lift + aircraft.forward * ahead
                frame.shadows.add(
                    footprint(centre, aircraft.forward, length, width),
                    footprint(centre, aircraft.forward, length + 3f, width + 3f),
                    darkness,
                )
            }
        }

        companion object {
            internal fun absoluteHour(second: Double): Long = floor(second / 3_600.0).toLong()

            /**
             * [airfields] of [world] on the scene's kept ground [drawn], whose
             * origin is the scene's: every one with a runway within the map, no
             * aircraft parked over one of [footprints].
             */
            fun of(
                world: GameWorldEngine.GameWorld,
                drawn: GroundGrid,
                airfields: List<Airfield>,
                footprints: Buildings? = null,
            ): Laid {
                val originX = drawn.originX
                val originY = drawn.originY
                fun scenePoint(x: Double, y: Double): Point = Point(((x - originX) / METRE).toFloat(), 0f, ((y - originY) / METRE).toFloat())
                val frame = Map3DBuildingInspectionEngine.frame(world) ?: return Laid(emptyList())
                val width = world.bounds.width.toDouble()
                val height = world.bounds.height.toDouble()
                val corner = scenePoint(0.0, 0.0)
                val far = scenePoint(width, height)
                val edges = Edges(least(corner.x, far.x), most(corner.x, far.x), least(corner.z, far.z), most(corner.z, far.z))
                // Off the map: nothing.
                fun flat(point: Coordinate): Point? {
                    val at = frame.worldPosition(point.latitude, point.longitude)
                    return if (at.x >= 0.0 && at.y >= 0.0 && at.x < width && at.y < height) scenePoint(at.x, at.y) else null
                }
                fun place(point: Coordinate): Point? = flat(point)?.let { Point(it.x, drawn.height(it.x, it.z), it.z) }
                val made = ArrayList<Field>()
                for ((number, field) in airfields.withIndex()) {
                    val runways = field.runways.mapNotNull { line -> runway(line, ::place, drawn) }.sortedWith { a, b -> compare(b.length, a.length) }
                    if (runways.isEmpty()) continue
                    val bridgeEnds = field.bridges.mapNotNull(::flat)
                    val bare = field.stands.mapNotNull { stand ->
                        val nose = place(stand.nose) ?: return@mapNotNull null
                        // Nose in, away from the nearest runway, where the map does not say.
                        val forward = stand.heading?.let(::direction) ?: away(runways, nose)
                        Stand(nose, forward, 0f, bridgeEnds.any { level(nose, it).length < 35f })
                    }
                    // The game's airports within 4 km of the airfield's middle.
                    val middle = place(field.at)
                    val airports = world.airports.indices.filter { index ->
                        val at = world.airports[index].point
                        middle != null && level(middle, scenePoint(at.x.toDouble(), at.y.toDouble())).length < 4_000f
                    }
                    val passengers = airports.fold(0L) { sum, index -> Math.addExact(sum, world.airports[index].dailyPassengers) }
                    val flights = airports.fold(0L) { sum, index -> Math.addExact(sum, world.airports[index].dailyFlights) }
                    var wide = 0f
                    var propeller = if (runways[0].length < 1_700f) 1f else 0.6f
                    if (flights > 0L) {
                        val each = passengers.toFloat() / flights.toFloat()
                        wide = least(0.5f, most(0f, (each - 100f) / 200f))
                        propeller = if (each > 150f) 0f else 0.35f
                    }
                    val seed = number * 7_919 + 17
                    val buildings = if (footprints == null || bare.isEmpty()) {
                        emptyList()
                    } else {
                        footprints.within(around(bare, originX, originY)).mapNotNull { building ->
                            building.rings.firstOrNull()?.takeIf { it.size >= 3 }?.map { scenePoint(it.x, it.y) }
                        }
                    }
                    val stands = giveRoom(bare, seed, wide, propeller, runways[0].length, buildings)
                    val laid = Field(seed, airports, stands, runways, wide, propeller)
                    laid.layTaxiways(field.taxiways.map { line -> line.mapNotNull(::place) })
                    laid.ground = ground(laid, drawn)
                    made.add(laid)
                }
                return Laid(made, edges, Origin(originX, originY))
            }

            private inline fun runway(line: List<Coordinate>, place: (Coordinate) -> Point?, drawn: GroundGrid): Runway? {
                val a = place(line.firstOrNull() ?: return null) ?: return null
                val b = place(line.last()) ?: return null
                val length = level(a, b).length
                if (!(length > 300f)) return null
                val steps = maxOf(1, up(length / Runway.HEIGHT_STEP))
                val heights = (0..steps).map { step ->
                    val at = a + (b - a) * (step.toFloat() / steps.toFloat())
                    drawn.height(at.x, at.z)
                }
                return Runway(a, b, length, heights)
            }

            /** `Map3DScene.Builder.direction(degrees:)`: clockwise from north. */
            private fun direction(degrees: Double): Point {
                val angle = degrees * Math.PI / 180.0
                return Point(StrictMath.sin(angle).toFloat(), 0f, (-StrictMath.cos(angle)).toFloat())
            }

            /** The world within 100 m of the stands. */
            private fun around(stands: List<Stand>, originX: Double, originY: Double): WorldRegion {
                val reach = 100.0 * METRE
                val xs = stands.map { originX + it.nose.x.toDouble() * METRE }
                val ys = stands.map { originY + it.nose.z.toDouble() * METRE }
                return WorldRegion(xs.min() - reach, ys.min() - reach, xs.max() + reach, ys.max() + reach)
            }

            /** The drawn ground under [field], a cell past its points; `null` for one too wide to keep. */
            internal fun ground(field: Field, drawn: GroundGrid): GroundGrid? {
                val points = field.runways.flatMap { listOf(it.a, it.b) } + field.nodes + field.stands.map { it.nose }
                if (points.isEmpty()) return null
                val margin = 80.0
                fun line(at: Float, origin: Double, shift: Double): Int = floor((origin + (at.toDouble() + shift) * METRE) / CELL).toInt()
                val firstColumn = line(lowest(points.map { it.x }), drawn.originX, -margin)
                val lastColumn = line(highest(points.map { it.x }), drawn.originX, margin) + 1
                val firstRow = line(lowest(points.map { it.z }), drawn.originY, -margin)
                val lastRow = line(highest(points.map { it.z }), drawn.originY, margin) + 1
                val rows = lastRow - firstRow + 1
                val columns = lastColumn - firstColumn + 1
                if (!(rows > 1 && columns > 1 && rows.toLong() * columns.toLong() <= 60_000L)) return null
                val heights = ArrayList<Float>(rows * columns)
                for (row in firstRow..lastRow) {
                    for (column in firstColumn..lastColumn) heights.add(drawn.corner(row, column) ?: drawn.settled.corner(row, column))
                }
                return GroundGrid(drawn.originX, drawn.originY, firstRow, firstColumn, rows, columns, heights, drawn.settled)
            }
        }
    }

    // endregion

    // region What a frame draws

    /** A model's place in the pack (`Map3DModelPack.index(of:)`). */
    fun interface ModelPack {
        fun index(name: String): Int?
    }

    /** A lamp's glow (`Map3DGlow.Spot`). */
    data class Spot(val centre: Point, val radius: Float, val red: Float, val green: Float, val blue: Float, val strength: Float)

    /** An aircraft's lamps (`Map3DAircraft.lamps(of:blink:)`, `FollowAircraft.swift`). */
    fun interface Lamps {
        fun of(aircraft: Drawn, blink: Double?): List<Spot>
    }

    /** A model drawn once (`Map3DInstance`): its place column by column, and the colour that shows where its own is clear. */
    data class Instance(val model: Int, val transform: List<Float>, val red: Float, val green: Float, val blue: Float)

    /** Soft shadows (`Map3DMesh.addShadow(inner:outer:darkness:)`). */
    class Shadows {
        val vertices = ArrayList<Vertex>()
        val indices = ArrayList<Int>()

        fun add(inner: List<Point>, outer: List<Point>, darkness: Float) {
            require(inner.size == 4 && outer.size == 4) { "A shadow has four corners" }
            val base = vertices.size
            val up = Point(0f, 1f, 0f)
            val dark = rounded(least(most(darkness, 0f), 1f) * 255f).toInt().toUInt() shl 24
            for (corner in inner) vertices.add(Vertex(corner, up, dark))
            for (corner in outer) vertices.add(Vertex(corner, up, 0u))
            indices.addAll(listOf(base, base + 1, base + 2, base, base + 2, base + 3))
            for (i in 0 until 4) {
                val j = (i + 1) % 4
                indices.addAll(listOf(base + i, base + 4 + i, base + 4 + j, base + i, base + 4 + j, base + j))
            }
        }
    }

    /** What the aircraft add of a frame (`Map3DTrains.Frame`). */
    class Frame {
        val instances = ArrayList<Instance>()
        val lamps = ArrayList<Spot>()
        val shadows = Shadows()
    }

    /** `Map3DMesh.footprint(centre:forward:length:width:)`. */
    internal fun footprint(centre: Point, forward: Point, length: Float, width: Float): List<Point> {
        val along = Point(forward.x, 0f, forward.z).normalized ?: Point(0f, 0f, -1f)
        val across = Point(-along.z, 0f, along.x)
        val f = along * (length / 2f)
        val r = across * (width / 2f)
        return listOf(centre + f - r, centre + f + r, centre - f + r, centre - f - r)
    }

    data class ParkedVehicle(val vehicle: Vehicle, val at: Point, val forward: Point)

    /**
     * The vehicles by a parked aircraft at stand number [stand]: a baggage train
     * by the hold on the right, a fuel truck under a jet's left wing, stairs at
     * the door of a jet no bridge reaches, a tug at the nose.
     */
    internal fun vehicles(aircraft: Drawn, stand: Int): List<ParkedVehicle> {
        val size = aircraft.kind.dimensions
        val forward = aircraft.forward
        val left = Point(forward.z, 0f, -forward.x)
        val centre = aircraft.ground
        val body = size.height * 0.2f
        fun r(n: Int): Float = random(stand, 77, n)
        val made = ArrayList<ParkedVehicle>()
        if (r(0) < 0.7f) made.add(ParkedVehicle(Vehicle.BAGGAGE_CART, centre + forward * (size.length * 0.2f) - left * (body + 5f), forward))
        if (aircraft.kind.isJet) {
            if (r(1) < 0.45f) {
                made.add(ParkedVehicle(Vehicle.FUEL_TRUCK, centre - forward * (size.length * 0.08f) + left * (size.wingspan * 0.3f), forward))
            }
            if (!aircraft.bridged) {
                made.add(ParkedVehicle(Vehicle.BOARDING_STAIRS, centre + forward * (size.length * 0.33f) + left * (body + 5.5f), left * -1f))
            }
        }
        if (r(2) < 0.3f) made.add(ParkedVehicle(Vehicle.TUG, centre + forward * (size.length / 2f + 4.5f), forward * -1f))
        return made
    }

    /** A model's origin and axes: x forward (its nose pitched up), y left, z up. */
    data class Axes(val origin: Point, val x: Point, val y: Point, val z: Point)

    internal fun axes(aircraft: Drawn): Axes {
        val level = aircraft.forward
        val cosine = cosf(aircraft.pitch)
        val x = Point(level.x * cosine, sinf(aircraft.pitch), level.z * cosine)
        var y = Point(level.z, 0f, -level.x)
        // Leaning right brings its left side up.
        if (aircraft.bank != 0f) y = y * cosf(aircraft.bank) + x.cross(y) * sinf(aircraft.bank)
        return Axes(aircraft.ground + Point(0f, aircraft.height + APRON_LIFT, 0f), x, y, x.cross(y))
    }

    /** The instance of model [index] for [aircraft], in its livery. */
    internal fun instance(index: Int, aircraft: Drawn): Instance {
        val (foot, x, y, z) = axes(aircraft)
        return placed(index, foot, x, y, z, LIVERIES[aircraft.livery % LIVERIES.size])
    }

    /** `Map3DInstance.prop(_:at:forward:scale:tint:)`. */
    internal fun prop(index: Int, foot: Point, forward: Point, scale: Float, tint: UInt): Instance {
        val along = Point(forward.x, 0f, forward.z).normalized ?: Point(1f, 0f, 0f)
        val left = Point(along.z, 0f, -along.x)
        return placed(index, foot, along * scale, left * scale, along.cross(left) * scale, tint)
    }

    private fun placed(index: Int, foot: Point, x: Point, y: Point, z: Point, tint: UInt): Instance {
        fun channel(shift: Int): Float = ((tint shr shift) and 0xFFu).toFloat() / 255f
        val transform = listOf(x.x, x.y, x.z, 0f, y.x, y.y, y.z, 0f, z.x, z.y, z.z, 0f, foot.x, foot.y, foot.z, 1f)
        return Instance(index, transform, channel(0), channel(8), channel(16))
    }

    // endregion
}
