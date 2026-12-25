package io.github.a91453.railwaygame

/*
 * Decision 2163 (iOS decisions 758, 762 and 1277): air routes the company buys
 * from an airport's destinations — aircraft tiers, frequencies, fleet sizing,
 * offers, purchases, frequency/size changes, departure minutes, runway checks,
 * midnight settlement, validation and JSON coding. A 1:1 port of GameCore's
 * `Passenger/AirRoute.swift`.
 *
 * Everything is nested in [AirRouteEngine] so the package gains a single
 * top-level symbol. Reuses [AirportEngine], [ApronAircraftSize],
 * [WeatherEngine], [HolidayDisruptions], [GameEconomy], [CompanyAccounts],
 * [WorldRuleModifiers], [LedgerEntry], [LedgerLine], [LedgerItem],
 * [CatalogWorldBounds], [WorldCoordinate], [FixedPoint], [GameError],
 * [GameErrorOutcome], [GameTime], [Money], [MoneyEngine] and [MultiRegionJson].
 *
 * Pure values, whole numbers only. GameCore stays the sole authority for a
 * running game; nothing in the app reads this yet. Where Swift traps on
 * overflow this throws [ArithmeticException]. Change iOS first: the tests read
 * and lock the Swift source.
 */

/** Pure rules of `Sources/GameCore/Passenger/AirRoute.swift`. */
internal object AirRouteEngine {
    /** The most routes a company buys (`AirRoute.maximumRoutes`). */
    const val MAXIMUM_ROUTES: Int = 32

    /** The longest flight: 5,000 km (`AirRoute.maximumMetres`). */
    const val MAXIMUM_METRES: Long = 5_000_000L

    /** The most departures each way a day (`AirRoute.maximumDepartures`). */
    const val MAXIMUM_DEPARTURES: Long = 200L

    /** The most aircraft a route keeps (`AirRoute.maximumAircraft`). */
    const val MAXIMUM_AIRCRAFT: Int = 60

    /** The minutes on the ground at each end (`AirRoute.turnaroundMinutes`). */
    const val TURNAROUND_MINUTES: Long = 45L

    /** Taxi, climb-out and approach minutes added to each flight (`AirRoute.groundMinutes`). */
    const val GROUND_MINUTES: Long = 30L

    /** Base one-way fare: NT$1,200 (`AirRoute.baseFare`). */
    val BASE_FARE: Money = Money(120_000L)

    /** Distance fare slope: NT$6/km in cents (`AirRoute.fareCentsPerKilometre`). */
    const val FARE_CENTS_PER_KILOMETRE: Long = 600L

    /** Days of route fare each average daily passenger costs at acquisition (`AirRoute.valueDaysOfFare`). */
    const val VALUE_DAYS_OF_FARE: Long = 65L

    /** The days of takings kept (`AirRoute.keptDays`). */
    const val KEPT_DAYS: Int = 30

    /** How big an air route's aircraft are (iOS `AircraftSize`). */
    enum class AircraftSize(override val rawValue: String) : MultiRegionRawValue {
        COMMUTER("commuter"),
        REGIONAL("regional"),
        NARROW_BODY("narrowBody"),
        WIDE_BODY("wideBody"),
        ;

        /** The seats it holds one way. */
        val seats: Long
            get() = when (this) {
                COMMUTER -> 19L
                REGIONAL -> 70L
                NARROW_BODY -> 186L
                WIDE_BODY -> 440L
            }

        /** Its speed in the air, kilometres an hour. */
        val kilometresPerHour: Long
            get() = when (this) {
                COMMUTER -> 330L
                REGIONAL -> 510L
                NARROW_BODY -> 830L
                WIDE_BODY -> 870L
            }

        /** Purchase price per aircraft. */
        val price: Money
            get() = when (this) {
                COMMUTER -> Money(400_000_000L)
                REGIONAL -> Money(1_500_000_000L)
                NARROW_BODY -> Money(6_000_000_000L)
                WIDE_BODY -> Money(15_000_000_000L)
            }

        /** Daily fixed upkeep per aircraft whether it flies or not. */
        val dailyUpkeep: Money
            get() = when (this) {
                COMMUTER -> Money(1_000_000L)
                REGIONAL -> Money(6_000_000L)
                NARROW_BODY -> Money(20_000_000L)
                WIDE_BODY -> Money(50_000_000L)
            }

        /** Operating cost per kilometre flown. */
        val costPerKilometre: Money
            get() = when (this) {
                COMMUTER -> Money(10_000L)
                REGIONAL -> Money(35_000L)
                NARROW_BODY -> Money(60_000L)
                WIDE_BODY -> Money(120_000L)
            }

        /** Shortest runway it lands on and takes off from, in metres (decision 1277). */
        val minimumRunwayMetres: Long
            get() = when (this) {
                COMMUTER -> 0L
                REGIONAL -> 1_200L
                NARROW_BODY -> 1_800L
                WIDE_BODY -> 2_500L
            }

        /** Fee paid to the airport for each landing. */
        val landingFee: Money
            get() = when (this) {
                COMMUTER -> Money(200_000L)
                REGIONAL -> Money(600_000L)
                NARROW_BODY -> Money(1_500_000L)
                WIDE_BODY -> Money(4_000_000L)
            }

        /** Converts to the shared [ApronAircraftSize] carried by [GameError.RunwayTooShort]. */
        fun toApronAircraftSize(): ApronAircraftSize = when (this) {
            COMMUTER -> ApronAircraftSize.COMMUTER
            REGIONAL -> ApronAircraftSize.REGIONAL
            NARROW_BODY -> ApronAircraftSize.NARROW_BODY
            WIDE_BODY -> ApronAircraftSize.WIDE_BODY
        }

        companion object {
            fun fromJson(json: JsonValue): AircraftSize = MultiRegionJson.asEnum(json)
        }
    }

    /** How many of a route's real flights fly (iOS `AirRouteFrequency`). */
    enum class AirRouteFrequency(override val rawValue: String) : MultiRegionRawValue {
        REDUCED("reduced"),
        REAL("real"),
        EXTRA("extra"),
        ;

        /** The departures each way of a day whose real ones are [real]. */
        fun departures(real: Long): Long = when (this) {
            REDUCED -> Math.addExact(real, 1L) / 2L
            REAL -> real
            EXTRA -> Math.addExact(Math.multiplyExact(real, 3L), 1L) / 2L
        }

        /** The thousandths of the destination's passengers who still fly the route. */
        val passengerShare: Long
            get() = when (this) {
                REDUCED -> 800L
                REAL, EXTRA -> 1_000L
            }

        companion object {
            fun fromJson(json: JsonValue): AirRouteFrequency = MultiRegionJson.asEnum(json)
        }
    }

    /** One day of an air route's takings (iOS `AirRouteDay`). */
    data class AirRouteDay(
        val day: Long,
        val passengers: Long,
        val fares: Money,
        val running: Money,
        val landingFees: Money,
        val closed: Boolean,
    ) : MultiRegionEncodable {
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "day" to MultiRegionJson.number(day),
            "passengers" to MultiRegionJson.number(passengers),
            "fares" to fares.toJson(),
            "running" to running.toJson(),
            "landingFees" to landingFees.toJson(),
            "closed" to JsonValue.Bool(closed),
        )

        companion object {
            fun fromJson(json: JsonValue, scale: Long = MoneyEngine.DECODING_SCALE): AirRouteDay {
                val members = MultiRegionJsonObject(json)
                return AirRouteDay(
                    day = members.long("day"),
                    passengers = members.long("passengers"),
                    fares = MoneyEngine.required(members, "fares", scale),
                    running = MoneyEngine.required(members, "running", scale),
                    landingFees = MoneyEngine.required(members, "landingFees", scale),
                    closed = members.bool("closed"),
                )
            }
        }
    }

    /** An air route the company bought (iOS `AirRoute`). */
    data class AirRoute(
        val id: Long,
        val airport: Long,
        val destination: String,
        val farAirport: Long? = null,
        val metres: Long,
        val realDepartures: Long,
        val frequency: AirRouteFrequency,
        val size: AircraftSize,
        val aircraft: Long,
        val day: Long,
        val value: Money,
        val days: List<AirRouteDay> = emptyList(),
    ) : MultiRegionEncodable {
        /** The departures each way a day. */
        val departures: Long get() = frequency.departures(realDepartures)

        /** The minutes from leaving the stand to reaching the other's. */
        val flightMinutes: Long get() = flightMinutes(metres = metres, size = size)

        /** A passenger's fare one way. */
        val fare: Money get() = fare(metres = metres)

        /** The seats a day, both ways. */
        val dailySeats: Long get() = Math.multiplyExact(Math.multiplyExact(2L, departures), size.seats)

        /** What one flight costs for its kilometres, rounded half up to the cent. */
        val flightCost: Money
            get() = Money(Math.addExact(Math.multiplyExact(metres, size.costPerKilometre.amount), 500L) / 1_000L)

        val isValid: Boolean
            get() = id >= 1L &&
                airport in 1L..AirportEngine.MAXIMUM_AIRPORTS.toLong() &&
                destination.isNotEmpty() &&
                (farAirport == null || (farAirport in 1L..AirportEngine.MAXIMUM_AIRPORTS.toLong() && farAirport != airport)) &&
                metres in 1L..MAXIMUM_METRES &&
                realDepartures in 1L..MAXIMUM_DEPARTURES &&
                aircraft in 1L..MAXIMUM_AIRCRAFT.toLong() &&
                day >= 0L &&
                value >= Money.ZERO &&
                days.size <= KEPT_DAYS &&
                days.all { it.passengers >= 0L && it.fares >= Money.ZERO && it.running >= Money.ZERO && it.landingFees >= Money.ZERO } &&
                days.zipWithNext().all { (a, b) -> a.day < b.day }

        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "id" to MultiRegionJson.number(id),
            "airport" to MultiRegionJson.number(airport),
            "destination" to MultiRegionJson.text(destination),
            "farAirport" to farAirport?.let(MultiRegionJson::number),
            "metres" to MultiRegionJson.number(metres),
            "realDepartures" to MultiRegionJson.number(realDepartures),
            "frequency" to frequency.toJson(),
            "size" to size.toJson(),
            "aircraft" to MultiRegionJson.number(aircraft),
            "day" to MultiRegionJson.number(day),
            "value" to value.toJson(),
            "days" to if (days.isEmpty()) null else MultiRegionJson.array(days),
        )

        companion object {
            fun fromJson(json: JsonValue, scale: Long = MoneyEngine.DECODING_SCALE): AirRoute {
                val members = MultiRegionJsonObject(json)
                val route = AirRoute(
                    id = members.long("id"),
                    airport = members.long("airport"),
                    destination = members.text("destination"),
                    farAirport = members.optional("farAirport")?.let(MultiRegionJson::asLong),
                    metres = members.long("metres"),
                    realDepartures = members.long("realDepartures"),
                    frequency = members.enum("frequency"),
                    size = members.enum("size"),
                    aircraft = members.long("aircraft"),
                    day = members.long("day"),
                    value = MoneyEngine.required(members, "value", scale),
                    days = members.optional("days")?.let { MultiRegionJson.list(it) { item -> AirRouteDay.fromJson(item, scale) } }.orEmpty(),
                )
                if (!route.isValid) {
                    throw MultiRegionDecodingException(
                        "An air route flies from an airport to a named destination, 1 to $MAXIMUM_METRES m, with 1 to $MAXIMUM_DEPARTURES real departures and 1 to $MAXIMUM_AIRCRAFT aircraft.",
                    )
                }
                return route
            }

            fun fromJson(text: String, scale: Long = MoneyEngine.DECODING_SCALE): AirRoute =
                fromJson(MultiRegionJson.parse(text), scale)
        }
    }

    /** What buying an air route would cost and run (iOS `AirRouteOffer`). */
    data class AirRouteOffer(
        val route: AirRoute,
        val aircraftPrice: Money,
        val value: Money,
        val dailyPassengers: Long,
    ) {
        val price: Money get() = aircraftPrice + value
    }

    /** Part of `GameWorld` read and transformed by [AirRouteEngine]. */
    data class World(
        val bounds: CatalogWorldBounds = CatalogWorldBounds.STANDARD,
        val now: GameTime = GameTime.ZERO,
        val airports: List<AirportEngine.Airport> = emptyList(),
        val airRoutes: List<AirRoute> = emptyList(),
        val nextAirRouteID: Long = 1L,
        val economy: GameEconomy = GameEconomy(Money.ZERO),
        val accounts: CompanyAccounts = CompanyAccounts(),
        val ruleModifiers: WorldRuleModifiers = WorldRuleModifiers.STANDARD,
        val disruptions: HolidayDisruptions? = null,
    )

    /** Result of [buyAirRoute]: updated world and the newly bought route. */
    data class Bought(val world: World, val route: AirRoute)

    // region Pure formulas

    /** Minutes from leaving the stand to reaching the other's (`AirRoute.flightMinutes(metres:size:)`). */
    fun flightMinutes(metres: Long, size: AircraftSize): Long {
        val perHour = Math.multiplyExact(size.kilometresPerHour, 1_000L)
        val airborne = Math.addExact(Math.multiplyExact(metres, 60L), Math.subtractExact(perHour, 1L)) / perHour
        return Math.addExact(airborne, GROUND_MINUTES)
    }

    /** One-way passenger fare for a flight of [metres] (`AirRoute.fare(metres:)`). */
    fun fare(metres: Long): Money {
        val distanceDollars = Math.addExact(Math.multiplyExact(metres, FARE_CENTS_PER_KILOMETRE) / 100L, 500L) / 1_000L
        return Money(Math.addExact(BASE_FARE.amount, Math.multiplyExact(distanceDollars, 100L)))
    }

    /** Fewest aircraft of [size] that fly [departures] each way of [metres] in [minutes] (`AirRoute.aircraftNeeded`). */
    fun aircraftNeeded(departures: Long, metres: Long, size: AircraftSize, minutes: Long): Long {
        val round = Math.multiplyExact(2L, Math.addExact(flightMinutes(metres, size), TURNAROUND_MINUTES))
        val day = maxOf(round, minutes)
        return maxOf(1L, Math.addExact(Math.multiplyExact(departures, round), Math.subtractExact(day, 1L)) / day)
    }

    // endregion

    // region Commands

    /** What buying the route from [airport] to [destination] would cost and run (`GameWorld.airRouteOffer`). */
    fun airRouteOffer(
        world: World,
        airport: Long,
        destination: String,
        farAirport: Long? = null,
        metres: Long? = null,
        size: AircraftSize,
        frequency: AirRouteFrequency = AirRouteFrequency.REAL,
    ): GameErrorOutcome<AirRouteOffer> {
        val (id, _) = when (val alloc = allocateID(world.nextAirRouteID)) {
            is GameErrorOutcome.Refused -> return alloc
            is GameErrorOutcome.Done -> alloc.value
        }
        val origin = world.airports.firstOrNull { it.id == airport }
            ?: return GameErrorOutcome.Refused(GameError.InvalidAirRoute)
        val place = origin.destinations.firstOrNull { !it.isRest && AirportEngine.sameText(it.name, destination) }
            ?: return GameErrorOutcome.Refused(GameError.InvalidAirRoute)
        var length = metres
        val ends = ArrayList<AirportEngine.Airport>(2).apply { add(origin) }
        if (farAirport != null) {
            if (farAirport == airport) return GameErrorOutcome.Refused(GameError.InvalidAirRoute)
            val far = world.airports.firstOrNull { it.id == farAirport }
                ?: return GameErrorOutcome.Refused(GameError.InvalidAirRoute)
            ends.add(far)
            if (length == null) {
                val units = FixedPoint.roundedSquareRoot(squaredDistance(origin.point, far.point))
                length = maxOf(1L, Math.addExact(units, WorldCoordinate.UNITS_PER_METRE / 2L) / WorldCoordinate.UNITS_PER_METRE)
            }
        }
        if (length == null || length !in 1L..MAXIMUM_METRES) {
            return GameErrorOutcome.Refused(GameError.InvalidAirRoute)
        }
        val real = minOf(MAXIMUM_DEPARTURES, maxOf(1L, Math.addExact(place.yearlyFlights, 365L) / 730L))
        val departures = frequency.departures(real)
        val openMinutes = Math.multiplyExact(Math.subtractExact(origin.lastHour, origin.firstHour), 60L)
        val needed = aircraftNeeded(departures = departures, metres = length, size = size, minutes = openMinutes)
        if (needed > MAXIMUM_AIRCRAFT.toLong()) {
            return GameErrorOutcome.Refused(GameError.InvalidAirRoute)
        }
        val short = shortest(ends.filter { !it.takes(size.minimumRunwayMetres) })
        if (short != null) {
            return GameErrorOutcome.Refused(GameError.RunwayTooShort(airport = short.id, size = size.toApronAircraftSize()))
        }
        val alreadyBought = world.airRoutes.size >= MAXIMUM_ROUTES || world.airRoutes.any { bought ->
            (bought.airport == airport && AirportEngine.sameText(bought.destination, destination)) ||
                (farAirport != null && bought.airport == farAirport && bought.farAirport == airport)
        }
        if (alreadyBought) {
            return GameErrorOutcome.Refused(GameError.AirRouteAlreadyBought)
        }
        val daily = place.yearlyPassengers / 365L
        val rawValue = Money(Math.multiplyExact(Math.multiplyExact(daily, VALUE_DAYS_OF_FARE), fare(length).amount))
        val value = world.ruleModifiers.constructionCost(rawValue)
        val route = AirRoute(
            id = id,
            airport = airport,
            destination = destination,
            farAirport = farAirport,
            metres = length,
            realDepartures = real,
            frequency = frequency,
            size = size,
            aircraft = needed,
            day = dayIndex(world.now),
            value = value,
        )
        val aircraftPrice = world.ruleModifiers.constructionCost(Money(Math.multiplyExact(size.price.amount, needed)))
        return GameErrorOutcome.Done(
            AirRouteOffer(route = route, aircraftPrice = aircraftPrice, value = value, dailyPassengers = daily),
        )
    }

    /** Buys the offered air route (`GameWorld.buyAirRoute`). */
    fun buyAirRoute(
        world: World,
        airport: Long,
        destination: String,
        farAirport: Long? = null,
        metres: Long? = null,
        size: AircraftSize,
        frequency: AirRouteFrequency = AirRouteFrequency.REAL,
    ): GameErrorOutcome<Bought> {
        val offer = when (val offered = airRouteOffer(world, airport, destination, farAirport, metres, size, frequency)) {
            is GameErrorOutcome.Refused -> return offered
            is GameErrorOutcome.Done -> offered.value
        }
        val afterSpend = when (val spent = spendOnAirRoutes(world, offer.price)) {
            is GameErrorOutcome.Refused -> return spent
            is GameErrorOutcome.Done -> spent.value
        }
        val updated = afterSpend.copy(
            airRoutes = afterSpend.airRoutes + offer.route,
            nextAirRouteID = Math.addExact(offer.route.id, 1L),
        )
        return GameErrorOutcome.Done(Bought(world = updated, route = offer.route))
    }

    /** Changes route [id]'s frequency, buying any additional aircraft needed (`GameWorld.setAirRouteFrequency`). */
    fun setAirRouteFrequency(world: World, id: Long, frequency: AirRouteFrequency): GameErrorOutcome<World> {
        val index = airRouteIndex(world, id) ?: return GameErrorOutcome.Refused(GameError.UnknownAirRoute(id))
        if (frequency == world.airRoutes[index].frequency) return GameErrorOutcome.Done(world)
        val changed = world.airRoutes[index].copy(frequency = frequency)
        val needed = aircraftNeeded(world, changed)
            ?: return GameErrorOutcome.Refused(GameError.InvalidAirRoute)
        val extra = maxOf(0L, Math.subtractExact(needed, changed.aircraft))
        val cost = world.ruleModifiers.constructionCost(Money(Math.multiplyExact(changed.size.price.amount, extra)))
        val afterSpend = when (val spent = spendOnAirRoutes(world, cost)) {
            is GameErrorOutcome.Refused -> return spent
            is GameErrorOutcome.Done -> spent.value
        }
        val nextRoutes = afterSpend.airRoutes.toMutableList()
        nextRoutes[index] = changed.copy(aircraft = needed)
        return GameErrorOutcome.Done(afterSpend.copy(airRoutes = nextRoutes))
    }

    /** Changes route [id]'s aircraft size, buying its new fleet (`GameWorld.setAirRouteSize`). */
    fun setAirRouteSize(world: World, id: Long, size: AircraftSize): GameErrorOutcome<World> {
        val index = airRouteIndex(world, id) ?: return GameErrorOutcome.Refused(GameError.UnknownAirRoute(id))
        if (size == world.airRoutes[index].size) return GameErrorOutcome.Done(world)
        val short = airRouteShortRunway(world, world.airRoutes[index], size)
        if (short != null) {
            return GameErrorOutcome.Refused(GameError.RunwayTooShort(airport = short, size = size.toApronAircraftSize()))
        }
        val changed = world.airRoutes[index].copy(size = size)
        val needed = aircraftNeeded(world, changed)
            ?: return GameErrorOutcome.Refused(GameError.InvalidAirRoute)
        val cost = world.ruleModifiers.constructionCost(Money(Math.multiplyExact(size.price.amount, needed)))
        val afterSpend = when (val spent = spendOnAirRoutes(world, cost)) {
            is GameErrorOutcome.Refused -> return spent
            is GameErrorOutcome.Done -> spent.value
        }
        val nextRoutes = afterSpend.airRoutes.toMutableList()
        nextRoutes[index] = changed.copy(aircraft = needed)
        return GameErrorOutcome.Done(afterSpend.copy(airRoutes = nextRoutes))
    }

    /** Sells route [id] for nothing (`GameWorld.sellAirRoute`). */
    fun sellAirRoute(world: World, id: Long): GameErrorOutcome<World> {
        val index = airRouteIndex(world, id) ?: return GameErrorOutcome.Refused(GameError.UnknownAirRoute(id))
        val nextRoutes = world.airRoutes.toMutableList().apply { removeAt(index) }
        return GameErrorOutcome.Done(world.copy(airRoutes = nextRoutes))
    }

    // endregion

    // region Queries

    /** Route [id], or `null` (`GameWorld.airRoute(id:)`). */
    fun airRoute(world: World, id: Long): AirRoute? = world.airRoutes.firstOrNull { it.id == id }

    /** Minutes of the day route [id]'s aircraft leave its airport, in order (`GameWorld.airRouteDepartureMinutes(_:)`). */
    fun airRouteDepartureMinutes(world: World, id: Long): List<Long> {
        val route = airRoute(world, id) ?: return emptyList()
        val origin = world.airports.firstOrNull { it.id == route.airport } ?: return emptyList()
        val hours = AirportEngine.flightsByHour(route.departures, origin.firstHour, origin.lastHour)
        val result = ArrayList<Long>()
        hours.forEachIndexed { hour, count ->
            for (slot in 0L until count) {
                val base = Math.multiplyExact(hour.toLong(), 60L)
                val offset = Math.multiplyExact(Math.addExact(slot, 1L), 60L) / Math.addExact(count, 1L)
                result.add(Math.addExact(base, offset))
            }
        }
        return result
    }

    /**
     * The airport of [route] whose runway is too short for [size], the shorter
     * when both are, its own when equal; `null` when both take it or are absent
     * (`GameWorld.airRouteShortRunway(_:size:)`).
     */
    fun airRouteShortRunway(world: World, route: AirRoute, size: AircraftSize): Long? {
        val ids = if (route.farAirport != null) listOf(route.airport, route.farAirport) else listOf(route.airport)
        val ends = ids.mapNotNull { id -> world.airports.firstOrNull { it.id == id } }
        return shortest(ends.filter { !it.takes(size.minimumRunwayMetres) })?.id
    }

    // endregion

    // region Midnight settlement & validation

    /** Settles day [day] for all bought air routes (`GameWorld.settleAirRoutes(day:airportDays:time:)`). */
    fun settleAirRoutes(world: World, day: Long, airportDays: List<AirportEngine.Day>, time: GameTime): World {
        if (world.accounts.mode != EconomyMode.MANAGEMENT || world.airRoutes.isEmpty()) return world
        val covering = WeatherEngine.typhoons(world.disruptions, world.bounds, day).filter { it.isActive(day) }
        var fares = Money.ZERO
        var running = Money.ZERO
        var landings = Money.ZERO
        val updatedRoutes = world.airRoutes.map { route ->
            val counted = airportDays.firstOrNull { it.airport.id == route.airport }
            val farClosed = route.farAirport
                ?.let { farId -> world.airports.firstOrNull { it.id == farId } }
                ?.let { far -> covering.any { it.covers(far.point) } }
                ?: false
            val closed = (counted?.isClosed ?: false) || farClosed
            val wanted = if (closed) {
                0L
            } else {
                counted?.departures?.firstOrNull { AirportEngine.sameText(it.destination.name, route.destination) }?.passengers ?: 0L
            }
            val passengers = minOf(
                route.dailySeats,
                Math.multiplyExact(wanted, route.frequency.passengerShare) / 1_000L,
            )
            val flights = if (closed) 0L else Math.multiplyExact(2L, route.departures)
            val dayFares = world.ruleModifiers.revenue(Money(Math.multiplyExact(passengers, route.fare.amount)))
            val rawRunning = Math.addExact(
                Math.multiplyExact(route.aircraft, route.size.dailyUpkeep.amount),
                Math.multiplyExact(flights, route.flightCost.amount),
            )
            val dayRunning = world.ruleModifiers.otherCost(Money(rawRunning))
            val dayLandings = world.ruleModifiers.otherCost(Money(Math.multiplyExact(flights, route.size.landingFee.amount)))
            fares += dayFares
            running += dayRunning
            landings += dayLandings
            val nextDays = (route.days + AirRouteDay(
                day = day,
                passengers = passengers,
                fares = dayFares,
                running = dayRunning,
                landingFees = dayLandings,
                closed = closed,
            )).let { list -> if (list.size > KEPT_DAYS) list.drop(1) else list }
            route.copy(days = nextDays)
        }
        val afterRoutes = world.copy(airRoutes = updatedRoutes)
        if (fares <= Money.ZERO && running <= Money.ZERO && landings <= Money.ZERO) return afterRoutes
        val entry = LedgerEntry(
            kind = LedgerEntry.Kind.DAILY_AIR_ROUTES,
            time = time,
            amount = fares - running - landings,
            breakdown = listOf(
                LedgerLine(item = LedgerItem.AIR_FARES, amount = fares),
                LedgerLine(item = LedgerItem.AIR_RUNNING, amount = Money.ZERO - running),
                LedgerLine(item = LedgerItem.LANDING_FEES, amount = Money.ZERO - landings),
            ),
        )
        return afterRoutes.copy(
            economy = afterRoutes.economy.settled(entry.amount),
            accounts = afterRoutes.accounts.recording(entry, day = day),
        )
    }

    /** Save/world invariant check (`GameWorld.airRoutesProblem()`). */
    fun airRoutesProblem(world: World): String? {
        if (world.nextAirRouteID < 1L) return "The next air route's number is 1 or more."
        if (world.airRoutes.isEmpty()) return null
        val wellFormed = world.airRoutes.size <= MAXIMUM_ROUTES &&
            world.airRoutes.all { it.isValid && it.id < world.nextAirRouteID } &&
            world.airRoutes.zipWithNext().all { (a, b) -> a.id < b.id }
        if (!wellFormed) {
            return "Each air route is well formed, a number handed out, in order, at most $MAXIMUM_ROUTES."
        }
        for (index in world.airRoutes.indices) {
            val route = world.airRoutes[index]
            for (otherIndex in 0 until index) {
                val other = world.airRoutes[otherIndex]
                val duplicate = (other.airport == route.airport && AirportEngine.sameText(other.destination, route.destination)) ||
                    (route.farAirport != null && other.airport == route.farAirport && other.farAirport == route.airport)
                if (duplicate) return "No air route is bought twice."
            }
        }
        return null
    }

    // endregion

    // region Internals

    private fun allocateID(next: Long): GameErrorOutcome<Pair<Long, Long>> =
        if (next == Long.MAX_VALUE) {
            GameErrorOutcome.Refused(GameError.IdsExhausted)
        } else {
            GameErrorOutcome.Done(next to (next + 1L))
        }

    private fun airRouteIndex(world: World, id: Long): Int? {
        val index = world.airRoutes.indexOfFirst { it.id == id }
        return if (index >= 0) index else null
    }

    private fun aircraftNeeded(world: World, route: AirRoute): Long? {
        val origin = world.airports.firstOrNull { it.id == route.airport }
        val minutes = origin?.let { Math.multiplyExact(Math.subtractExact(it.lastHour, it.firstHour), 60L) }
            ?: ServiceLineEngine.MINUTES_PER_DAY
        val needed = aircraftNeeded(departures = route.departures, metres = route.metres, size = route.size, minutes = minutes)
        return if (needed <= MAXIMUM_AIRCRAFT.toLong()) needed else null
    }

    private fun shortest(airports: List<AirportEngine.Airport>): AirportEngine.Airport? {
        var best: AirportEngine.Airport? = null
        var bestLen = Long.MAX_VALUE
        for (airport in airports) {
            val len = airport.longestRunwayMetres ?: Long.MAX_VALUE
            if (best == null || len < bestLen) {
                best = airport
                bestLen = len
            }
        }
        return best
    }

    private fun squaredDistance(a: CatalogPlanPoint, b: CatalogPlanPoint): Long {
        val dx = Math.subtractExact(a.x, b.x)
        val dy = Math.subtractExact(a.y, b.y)
        return Math.addExact(Math.multiplyExact(dx, dx), Math.multiplyExact(dy, dy))
    }

    private fun dayIndex(time: GameTime): Long = CompanyAccounts.floorDivide(time.seconds, GameTime.SECONDS_PER_DAY)

    private fun spendOnAirRoutes(world: World, price: Money): GameErrorOutcome<World> {
        if (price <= Money.ZERO) return GameErrorOutcome.Done(world)
        val spent = when (val outcome = world.economy.spend(price)) {
            is GameEconSpendOutcome.Done -> outcome.economy
            is GameEconSpendOutcome.InsufficientFunds ->
                return GameErrorOutcome.Refused(GameError.InsufficientFunds(required = outcome.required, available = outcome.available))
        }
        val accounts = bookCapitalSpending(world.accounts, dayIndex(world.now), price)
        return GameErrorOutcome.Done(world.copy(economy = spent, accounts = accounts))
    }

    internal fun bookCapitalSpending(accounts: CompanyAccounts, day: Long, price: Money): CompanyAccounts {
        if (accounts.mode != EconomyMode.MANAGEMENT) return accounts
        val moved = accounts.capitalDays.toMutableList()
        val known = moved.indexOfFirst { it.day == day }
        val index = if (known >= 0) {
            known
        } else {
            val later = moved.indexOfFirst { it.day > day }
            (if (later >= 0) later else moved.size).also { moved.add(it, BuildingSaleCapitalDay(day)) }
        }
        val limit = Money(AssetsEngine.MAXIMUM_ACCRUED)
        val current = moved[index]
        moved[index] = current.copy(
            depreciation = minOf(current.depreciation, limit),
            writeOff = minOf(current.writeOff, limit),
            capitalSpending = minOf(current.capitalSpending + price, limit),
            borrowed = minOf(current.borrowed, limit),
            repaid = minOf(current.repaid, limit),
            saleProceeds = minOf(current.saleProceeds, limit),
            saleBookValue = minOf(current.saleBookValue, limit),
        )
        val oldest = Math.subtractExact(day, AssetsEngine.KEPT_CAPITAL_DAYS.toLong())
        return accounts.copy(capitalDays = moved.filter { it.day > oldest })
    }

    // endregion
}
