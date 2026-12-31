package io.github.a91453.railwaygame

/*
 * Decision 2187 (iOS decisions 155, 156, 157, 158, 1090, 1105, 1151 and 1802):
 * freight, a 1:1 port of GameCore's `Freight/Freight.swift`. Cargo is made by
 * the industry round a freight yard and by the ports, carried by the trains of
 * freight lines, paid for by the ton and the kilometre, sold outside at the
 * map's edge, and as building materials kept at the station for the city.
 * Every ton made is somewhere: waiting, on board, delivered, spilled or lost.
 *
 * `CargoKind`, `CargoGroup`, `StationFreight` and `TrainCargo` are decision
 * 2140's [ExpressCargoKind], [ExpressCargoGroup], [ExpressCargoYard] and
 * [ExpressCargoTrainLoad]; everything else is nested in [FreightEngine], so the
 * package gains one name.
 *
 * Pure values, whole numbers only: what Swift does to a `GameWorld` in place,
 * this answers as a new [FreightEngine.World]. GameCore stays the one authority
 * for a world's freight, and nothing in the app reads this yet. IDs are their
 * raw values. Where Swift traps on overflow this throws an
 * [ArithmeticException]. Change iOS first: the tests read the Swift source.
 */

/** The rules of freight. */
internal object FreightEngine {
    /** The tons a car carries. */
    const val TONS_PER_CAR: Long = 40L

    /** What a freight yard costs: NT$150,000, paid as capital spending. */
    val FACILITY_COST = Money(15_000_000L)

    /** The most tons a yard holds; cargo made beyond it is spilled. */
    const val STOCK_LIMIT: Long = ExpressCargoYard.STOCK_LIMIT

    /** How far a yard's industry lies: 1,600 m. */
    const val CATCHMENT_RADIUS: Long = 2L * CityLand.CATCHMENT_RADIUS

    /** The thousandths of a ton a day an industrial job makes. */
    const val MILLI_TONS_PER_JOB_DAY: Long = 500L

    /** The tons a day a port is made besides. */
    const val PORT_TONS_PER_DAY: Long = 200L

    /** What a ton pays for a kilometre: NT$15. */
    const val CENTS_PER_TON_KILOMETRE: Long = ExpressCargoEngine.CENTS_PER_TON_KILOMETRE

    /** The most tons of building materials a station holds. */
    const val MATERIALS_LIMIT: Long = 5_000L

    /** The tons of building materials every station gets a day by road. */
    const val LOCAL_MATERIALS_PER_DAY: Long = 60L

    /** The tons an outside connection imports a day besides. */
    const val IMPORTED_MATERIALS_PER_DAY: Long = 600L

    /** The floor a ton of building materials builds, in m². */
    const val FLOOR_PER_TON: Long = 200L

    /** How many times slower a station short of materials grows that night. */
    const val SHORT_GROWTH_DIVISOR: Long = 4L

    /** The tons brought by train a station holds to enjoy the ample-materials growth bonus. */
    const val AMPLE_MATERIALS_THRESHOLD: Long = 500L

    /** That bonus, in percent of the growth rate. */
    const val AMPLE_GROWTH_BONUS_PERCENT: Long = 25L

    /** What a ton let off at an outside connection's yard sells for beyond the map, besides its fare: NT$120. */
    val EXPORT_PRICE_PER_TON = Money(12_000L)

    /** The tons a day the outside buys of the whole company. */
    const val EXPORT_TONS_PER_DAY: Long = 800L

    /** The tons of building materials brought by train a station keeps free of rent. */
    const val STORAGE_FREE_TONS: Long = MATERIALS_LIMIT * 6L / 10L

    /** What each ton beyond [STORAGE_FREE_TONS] pays a day: NT$10. */
    val STORAGE_RENT_PER_TON_DAY = Money(1_000L)

    /** The most tons any total may hold in a save: 2^40. */
    const val MAXIMUM_TONS: Long = ExpressCargoEngine.MAXIMUM_TONS

    /** Thousandths of a ton an hour's production is counted in: a day's is thousandths over 24 hours. */
    const val ACCRUAL_UNIT: Long = ExpressCargoYard.ACCRUAL_UNIT

    /** The tons a new cell (a D1 building of two storeys) takes. */
    val NEW_CELL_MATERIALS: Long get() = materials(CityBuildingDensity.D1.floors)

    // region Numbers

    /** The daily growth rate [rate] (thousandths) with ample building materials: the bonus rounded half up, at least one more. */
    fun ampleGrowthRate(rate: Long): Long {
        if (rate <= 0L) return 0L
        val raised = Math.addExact(Math.multiplyExact(rate, 100L + AMPLE_GROWTH_BONUS_PERCENT), 50L) / 100L
        return maxOf(Math.addExact(rate, 1L), raised)
    }

    /** The day's rent of a station holding [byTrain] tons of building materials that came by train. */
    fun storageRent(byTrain: Long): Money =
        Money(Math.multiplyExact(maxOf(0L, Math.subtractExact(byTrain, STORAGE_FREE_TONS)), STORAGE_RENT_PER_TON_DAY.amount))

    /** The tons [floors] new storeys of a cell take. */
    fun materials(floors: Long): Long {
        val floor = Math.multiplyExact(floors, CityBuilding.FLOOR_AREA)
        return Math.addExact(floor, FLOOR_PER_TON - 1L) / FLOOR_PER_TON
    }

    /** The tons raising a building of [density] one density takes; 0 at D4. */
    fun materialsToRaise(density: CityBuildingDensity): Long {
        val next = density.next ?: return 0L
        return materials(Math.subtractExact(next.floors, density.floors))
    }

    /** What [tons] tons pay for being carried [distance] world units (1/64 m), in whole dollars, half up. */
    fun fare(tons: Long, distance: Long): Money {
        val cents = Math.multiplyExact(Math.multiplyExact(tons, distance), CENTS_PER_TON_KILOMETRE) / (WorldCoordinate.UNITS_PER_METRE * 1_000L)
        return OperationsEngine.wholeDollars(cents)
    }

    /** The tons a freight train of [cars] cars carries. */
    fun freightCapacity(cars: Long): Long = Math.multiplyExact(cars, TONS_PER_CAR)

    // endregion

    // region State

    /** The order a train's groups are kept in: origin, then kind, then the hour express was loaded in, ordinary cargo first. */
    val GROUP_ORDER: Comparator<ExpressCargoGroup> =
        compareBy<ExpressCargoGroup> { it.origin }.thenBy { it.kind }.thenBy { it.loadedHour ?: Long.MIN_VALUE }

    /** The building materials a station holds (iOS `StationMaterials`). */
    data class StationMaterials(
        val station: Long,
        /** 1 to [MATERIALS_LIMIT] tons. */
        val tons: Long = 0L,
        /** How many of [tons] came by train: the city builds with them first, and only they count for the bonus. */
        val byTrain: Long = 0L,
    ) : MultiRegionEncodable {
        /** `"byTrain"` is written only when not 0. */
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "station" to MultiRegionJson.number(station),
            "tons" to MultiRegionJson.number(tons),
            "byTrain" to unlessZero(byTrain),
        )

        companion object {
            fun fromJson(json: JsonValue): StationMaterials {
                val members = MultiRegionJsonObject(json)
                val held = StationMaterials(members.long("station"), members.long("tons"), members.longOrZero("byTrain"))
                if (held.byTrain !in 0L..maxOf(0L, held.tons)) {
                    throw MultiRegionDecodingException("A station's building materials that came by train are 0 to all it holds.")
                }
                return held
            }
        }
    }

    /** The totals that account for every ton, each stopping at [MAXIMUM_TONS]. */
    enum class Total { PRODUCED, DELIVERED, SPILLED, LOST, MATERIALS_RECEIVED, MATERIALS_SUPPLIED, MATERIALS_USED, MATERIALS_LOST, EXPORTED }

    /** The freight after building materials came to a station, and the tons it kept. */
    data class Stored(val state: State, val kept: Long)

    /** The world's freight (iOS `FreightState`). */
    data class State(
        /** By ascending station. */
        val facilities: List<ExpressCargoYard> = emptyList(),
        /** By ascending train; only trains with cargo. */
        val loads: List<ExpressCargoTrainLoad> = emptyList(),
        /** The fares of the hour's deliveries, in whole dollars, until it is settled. */
        val pendingRevenue: Money = Money.ZERO,
        val produced: Long = 0L,
        val delivered: Long = 0L,
        val spilled: Long = 0L,
        val lost: Long = 0L,
        /** Whether stations get building materials. */
        val buildingMaterials: Boolean = false,
        /** By ascending station; only stations holding some. */
        val materials: List<StationMaterials> = emptyList(),
        val materialsReceived: Long = 0L,
        val materialsSupplied: Long = 0L,
        val materialsUsed: Long = 0L,
        val materialsLost: Long = 0L,
        /** The stations short of building materials at the last midnight, by ascending ID. */
        val lastShort: List<Long> = emptyList(),
        /** The hour's sales outside, in whole dollars, until it is settled. */
        val pendingExport: Money = Money.ZERO,
        /** The tons sold outside since midnight, and in all, each of them one of [delivered]. */
        val exportedToday: Long = 0L,
        val exported: Long = 0L,
    ) : MultiRegionEncodable {
        /** Tons waiting at the yards. */
        val waiting: Long get() = facilities.fold(0L) { sum, yard -> Math.addExact(sum, yard.stock) }

        /** Tons on the trains. */
        val onBoard: Long get() = loads.fold(0L) { sum, load -> Math.addExact(sum, load.tons) }

        fun facilityIndex(station: Long): Int? = facilities.indexOfFirst { it.station == station }.takeIf { it >= 0 }

        fun loadIndex(train: Long): Int? = loads.indexOfFirst { it.train == train }.takeIf { it >= 0 }

        /** Whether every ton made is somewhere. */
        val isConserved: Boolean
            get() = produced == listOf(onBoard, delivered, spilled, lost).fold(waiting, Math::addExact) &&
                Math.addExact(materialsReceived, materialsSupplied) ==
                materials.fold(Math.addExact(materialsUsed, materialsLost)) { sum, held -> Math.addExact(sum, held.tons) }

        fun materialsTons(station: Long): Long = materials.firstOrNull { it.station == station }?.tons ?: 0L

        fun materialsByTrain(station: Long): Long = materials.firstOrNull { it.station == station }?.byTrain ?: 0L

        /** With [tons] more in [total], stopping at the most a save holds. */
        fun count(tons: Long, total: Total): State {
            fun more(held: Long): Long = minOf(Math.addExact(held, tons), MAXIMUM_TONS)
            return when (total) {
                Total.PRODUCED -> copy(produced = more(produced))
                Total.DELIVERED -> copy(delivered = more(delivered))
                Total.SPILLED -> copy(spilled = more(spilled))
                Total.LOST -> copy(lost = more(lost))
                Total.MATERIALS_RECEIVED -> copy(materialsReceived = more(materialsReceived))
                Total.MATERIALS_SUPPLIED -> copy(materialsSupplied = more(materialsSupplied))
                Total.MATERIALS_USED -> copy(materialsUsed = more(materialsUsed))
                Total.MATERIALS_LOST -> copy(materialsLost = more(materialsLost))
                Total.EXPORTED -> copy(exported = more(exported))
            }
        }

        /**
         * Adds [tons] of building materials to [station]'s stock, up to
         * [MATERIALS_LIMIT]; the rest is lost. Tons that came [byTrain] make
         * room for themselves by pushing out what came by road, which is lost.
         */
        fun storeMaterials(tons: Long, station: Long, byTrain: Boolean = false): Stored {
            if (tons <= 0L) return Stored(this, 0L)
            val held = materials.firstOrNull { it.station == station } ?: StationMaterials(station)
            var next = this
            val kept: Long
            val now: StationMaterials
            if (byTrain) {
                kept = minOf(tons, Math.subtractExact(MATERIALS_LIMIT, held.byTrain))
                val pushedOut = maxOf(0L, Math.subtractExact(Math.addExact(held.tons, kept), MATERIALS_LIMIT))
                now = held.copy(
                    tons = Math.addExact(held.tons, Math.subtractExact(kept, pushedOut)),
                    byTrain = Math.addExact(held.byTrain, kept),
                )
                next = next.count(pushedOut, Total.MATERIALS_LOST)
            } else {
                kept = minOf(tons, Math.subtractExact(MATERIALS_LIMIT, held.tons))
                now = held.copy(tons = Math.addExact(held.tons, kept))
            }
            next = next.count(Math.subtractExact(tons, kept), Total.MATERIALS_LOST)
            return Stored(next.holding(now), kept)
        }

        /**
         * Takes [tons] of building materials from [station]'s stock, which
         * holds at least that many, as used by the city: what came by train first.
         */
        fun useMaterials(tons: Long, station: Long): State {
            if (tons <= 0L) return this
            val held = materials.firstOrNull { it.station == station } ?: return this
            val left = held.copy(tons = Math.subtractExact(held.tons, tons), byTrain = maxOf(0L, Math.subtractExact(held.byTrain, tons)))
            return count(tons, Total.MATERIALS_USED).holding(left)
        }

        /** With [held] in its station's place, or without it when it holds nothing. */
        private fun holding(held: StationMaterials): State {
            val list = materials.toMutableList()
            val known = list.indexOfFirst { it.station == held.station }
            val index = if (known >= 0) known else list.insertionIndex { it.station > held.station }
            if (known >= 0) list.removeAt(index)
            if (held.tons != 0L) list.add(index, held)
            return copy(materials = list)
        }

        /** Without the groups [gone] picks, whose tons are lost; a train left with none goes. */
        internal fun losing(gone: (ExpressCargoGroup) -> Boolean): State {
            val tons = loads.fold(0L) { sum, load -> load.groups.filter(gone).fold(sum) { more, group -> Math.addExact(more, group.tons) } }
            val left = loads.map { load -> load.copy(groups = load.groups.filterNot(gone)) }.filter { it.groups.isNotEmpty() }
            return count(tons, Total.LOST).copy(loads = left)
        }

        /** Without the loads [gone] picks, whose tons are lost. */
        internal fun losingLoads(gone: (ExpressCargoTrainLoad) -> Boolean): State {
            val (left, kept) = loads.partition(gone)
            return left.fold(this) { state, load -> state.count(load.tons, Total.LOST) }.copy(loads = kept)
        }

        /** With yard [index] as [yard]. */
        internal fun withYard(index: Int, yard: ExpressCargoYard): State =
            copy(facilities = facilities.toMutableList().also { it[index] = yard })

        /** Without yard [index], whose stock is lost. */
        internal fun withoutYard(index: Int): State =
            count(facilities[index].stock, Total.LOST).copy(facilities = facilities.filterIndexed { at, _ -> at != index })

        /** Only what differs from a new world's freight is written. */
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "facilities" to unlessEmpty(facilities),
            "loads" to unlessEmpty(loads),
            "pendingRevenue" to MoneyEngine.unlessZero(pendingRevenue),
            "produced" to unlessZero(produced),
            "delivered" to unlessZero(delivered),
            "spilled" to unlessZero(spilled),
            "lost" to unlessZero(lost),
            "buildingMaterials" to JsonValue.Bool(true).takeIf { buildingMaterials },
            "materials" to unlessEmpty(materials),
            "materialsReceived" to unlessZero(materialsReceived),
            "materialsSupplied" to unlessZero(materialsSupplied),
            "materialsUsed" to unlessZero(materialsUsed),
            "materialsLost" to unlessZero(materialsLost),
            "lastShort" to if (lastShort.isEmpty()) null else MultiRegionJson.numbers(lastShort),
            "pendingExport" to MoneyEngine.unlessZero(pendingExport),
            "exportedToday" to unlessZero(exportedToday),
            "exported" to unlessZero(exported),
        )

        companion object {
            /**
             * Reads the freight of a world that has it, its amounts times
             * [scale] (see [MoneyEngine]). Refuses yards, loads or materials
             * out of order or twice, a load with no cargo, totals and fares out
             * of range, and tons that are not accounted for. That the stations
             * and trains exist is [problem]'s to check.
             */
            fun fromJson(json: JsonValue, scale: Long = MoneyEngine.DECODING_SCALE): State {
                val members = MultiRegionJsonObject(json)
                fun <T> list(key: String, decode: (JsonValue) -> T): List<T> =
                    members.optional(key)?.let { MultiRegionJson.list(it, decode) }.orEmpty()
                val state = State(
                    facilities = list("facilities", ExpressCargoYard::fromJson),
                    loads = list("loads", ExpressCargoTrainLoad::fromJson),
                    pendingRevenue = MoneyEngine.ifPresent(members, "pendingRevenue", scale),
                    produced = members.longOrZero("produced"),
                    delivered = members.longOrZero("delivered"),
                    spilled = members.longOrZero("spilled"),
                    lost = members.longOrZero("lost"),
                    buildingMaterials = members.optional("buildingMaterials") != null && members.bool("buildingMaterials"),
                    materials = list("materials", StationMaterials::fromJson),
                    materialsReceived = members.longOrZero("materialsReceived"),
                    materialsSupplied = members.longOrZero("materialsSupplied"),
                    materialsUsed = members.longOrZero("materialsUsed"),
                    materialsLost = members.longOrZero("materialsLost"),
                    lastShort = list("lastShort", MultiRegionJson::asLong),
                    pendingExport = MoneyEngine.ifPresent(members, "pendingExport", scale),
                    exportedToday = members.longOrZero("exportedToday"),
                    exported = members.longOrZero("exported"),
                )
                state.savedProblem()?.let { throw MultiRegionDecodingException(it) }
                return state
            }
        }

        /** What a save may not say of the freight, or `null`. */
        private fun savedProblem(): String? {
            if (!isAscending(facilities.map { it.station })) return "Freight facilities must be listed once each, by ascending station."
            // A train takes on at most what its cars hold, and no train has more than the most cars.
            val fullTrain = freightCapacity(AssetsEngine.MAXIMUM_CARS)
            val loadsFit = isAscending(loads.map { it.train }) && loads.all { load ->
                load.groups.isNotEmpty() && load.groups.all { it.tons in 1L..fullTrain } && load.tons <= fullTrain &&
                    load.groups.zipWithNext().all { (a, b) -> GROUP_ORDER.compare(a, b) < 0 }
            }
            if (!loadsFit) {
                return "Freight loads must be listed once each, by ascending train, with groups of tons by ascending origin, " +
                    "no more than a train holds."
            }
            val onlyGoods = materials.isEmpty() && facilities.all { it.product == ExpressCargoKind.GOODS } &&
                loads.all { load -> load.groups.all { it.kind == ExpressCargoKind.GOODS } }
            val materialsFit = (buildingMaterials || onlyGoods) && isAscending(materials.map { it.station }) &&
                (buildingMaterials || lastShort.isEmpty()) && isAscending(lastShort) && materials.all { it.tons in 1L..MATERIALS_LIMIT }
            if (!materialsFit) {
                return "Building materials must be on to be held or sent, and each station's are 1 to $MATERIALS_LIMIT tons, " +
                    "by ascending station."
            }
            val totals = listOf(produced, delivered, spilled, lost, materialsReceived, materialsSupplied, materialsUsed, materialsLost)
            if (totals.any { it !in 0L..MAXIMUM_TONS } || !isHoursMoney(pendingRevenue)) {
                return "Freight totals must be 0 or more and within bounds, and fares whole dollars."
            }
            if (!isHoursMoney(pendingExport) || exportedToday !in 0L..EXPORT_TONS_PER_DAY || exported !in 0L..delivered) {
                return "Cargo sold outside must be whole dollars, within the day's limit and no more than was delivered."
            }
            // The totals stop at the most a save holds; one that reached it counts no further.
            if (!isConserved && MAXIMUM_TONS !in totals) {
                return "Every ton made must be waiting, on board, delivered, spilled or lost."
            }
            return null
        }
    }

    private fun isHoursMoney(amount: Money): Boolean = amount.amount in 0L..OperationsEngine.MAXIMUM_HOURLY && amount.amount % 100L == 0L

    private fun isAscending(ids: List<Long>): Boolean = ids.zipWithNext().all { (a, b) -> a < b }

    private fun unlessZero(value: Long): JsonValue? = if (value == 0L) null else MultiRegionJson.number(value)

    private fun unlessEmpty(values: List<MultiRegionEncodable>): JsonValue? = if (values.isEmpty()) null else MultiRegionJson.array(values)

    private fun MultiRegionJsonObject.longOrZero(key: String): Long = optional(key)?.let(MultiRegionJson::asLong) ?: 0L

    /** Where a new entry goes: before the first [isAfter] it, or last. */
    private fun <T> List<T>.insertionIndex(isAfter: (T) -> Boolean): Int = indexOfFirst(isAfter).let { if (it < 0) size else it }

    // endregion

    // region The world freight reads

    /** A station, as far as freight reads it. */
    data class Station(
        val id: Long,
        val point: CatalogPlanPoint,
        /** iOS `isOutsideConnection(_:)`. */
        val isOutsideConnection: Boolean = false,
        /** iOS `operationMode.allowsService`: false while it is closed. */
        val allowsService: Boolean = true,
    )

    /** A line, with every train assigned to it, on its own service or a pattern. */
    data class Line(val id: Long, val isFreight: Boolean, val trains: List<Long>)

    data class Train(
        val id: Long,
        val cars: Long,
        /** The station of each entry of its timetable. */
        val calls: List<Long>,
        /** Whether it runs empty to an end of its line. */
        val isDeadheading: Boolean = false,
    )

    /** The part of a `GameWorld` freight reads and changes. */
    data class World(
        /** `null` while freight is off. */
        val freight: State? = null,
        val now: GameTime = GameTime.ZERO,
        val economy: GameEconomy = GameEconomy(Money.ZERO),
        val accounts: CompanyAccounts = CompanyAccounts(),
        val ruleModifiers: WorldRuleModifiers = WorldRuleModifiers.STANDARD,
        /** In the world's order, by ascending ID. */
        val stations: List<Station> = emptyList(),
        val lines: List<Line> = emptyList(),
        val trains: List<Train> = emptyList(),
        val land: CityLand = CityLand(),
        /** The city's requests, which count the building materials trains bring; `null` while they are off. */
        val cityRequests: CityRequests? = null,
        /** What the climb from one station to another adds to the distance paid for, in thousandths (iOS `climbPermille(from:to:)`). */
        val climbPermille: (from: Long, to: Long) -> Long = { _, _ -> 0L },
    ) {
        fun station(id: Long): Station? = stations.firstOrNull { it.id == id }

        internal val isManaged: Boolean get() = accounts.mode == EconomyMode.MANAGEMENT
    }

    /** The world after an exchange, and the tons that set how long it takes; `null` for a train on no freight line. */
    data class Exchange(val world: World, val moved: Long?)

    // endregion

    // region Commands

    /** Turns freight on. Free; a world with freight on keeps it on. */
    fun enableFreight(world: World): World = if (world.freight == null) world.copy(freight = State()) else world

    /** Turns building materials on, and freight with them. Free. */
    fun enableBuildingMaterials(world: World): World = setBuildingMaterials(world, true)

    /**
     * Turns building materials on, with freight, or off: then those the
     * stations hold and those on board are lost, and every yard sends goods.
     */
    fun setBuildingMaterials(world: World, enabled: Boolean): World {
        val on = if (enabled) enableFreight(world) else world
        var state = on.freight ?: return on
        if (state.buildingMaterials == enabled) return on
        if (!enabled) {
            state = state.count(state.materials.fold(0L) { sum, held -> Math.addExact(sum, held.tons) }, Total.MATERIALS_LOST)
            state = state.copy(
                materials = emptyList(),
                lastShort = emptyList(),
                facilities = state.facilities.map { it.copy(product = ExpressCargoKind.GOODS) },
            ).losing { it.kind == ExpressCargoKind.MATERIALS }
        }
        return on.copy(freight = state.copy(buildingMaterials = enabled))
    }

    /**
     * Sets what [station]'s yard sends; what waits there is sent as the new
     * kind, and no longer as express. Refused, checked in this order:
     * [GameError.FreightNotEnabled], [GameError.NoFreightFacility] or, for
     * building materials, [GameError.BuildingMaterialsNotEnabled].
     */
    fun setFreightProduct(world: World, station: Long, kind: ExpressCargoKind): GameErrorOutcome<World> {
        val state = world.freight ?: return GameErrorOutcome.Refused(GameError.FreightNotEnabled)
        val index = state.facilityIndex(station) ?: return GameErrorOutcome.Refused(GameError.NoFreightFacility(station))
        if (kind == ExpressCargoKind.MATERIALS && !state.buildingMaterials) {
            return GameErrorOutcome.Refused(GameError.BuildingMaterialsNotEnabled)
        }
        val yard = state.facilities[index].copy(product = kind, isExpress = false)
        return GameErrorOutcome.Done(world.copy(freight = state.withYard(index, yard)))
    }

    /**
     * Gives [station] a freight yard for [FACILITY_COST], booked as capital
     * spending for a managed company. Refused, checked in this order:
     * [GameError.FreightNotEnabled], [GameError.UnknownStation],
     * [GameError.FreightFacilityExists] or [GameError.InsufficientFunds].
     */
    fun buildFreightFacility(world: World, station: Long): GameErrorOutcome<World> {
        val state = world.freight ?: return GameErrorOutcome.Refused(GameError.FreightNotEnabled)
        if (world.station(station) == null) return GameErrorOutcome.Refused(GameError.UnknownStation(station))
        if (state.facilityIndex(station) != null) return GameErrorOutcome.Refused(GameError.FreightFacilityExists(station))
        val price = world.ruleModifiers.constructionCost(FACILITY_COST)
        val economy = when (val spent = world.economy.spend(price)) {
            is GameEconSpendOutcome.Done -> spent.economy
            is GameEconSpendOutcome.InsufficientFunds ->
                return GameErrorOutcome.Refused(GameError.InsufficientFunds(spent.required, spent.available))
        }
        val accounts = if (world.isManaged) {
            val booked = world.accounts.toAssetsAccounts().bookCapital(OperationsEngine.dayIndex(world.now)) {
                it.copy(capitalSpending = it.capitalSpending + price)
            }
            world.accounts.copy(capitalDays = booked.capitalDays)
        } else {
            world.accounts
        }
        val facilities = state.facilities.toMutableList()
        facilities.add(facilities.insertionIndex { it.station > station }, ExpressCargoYard(station))
        return GameErrorOutcome.Done(world.copy(freight = state.copy(facilities = facilities), economy = economy, accounts = accounts))
    }

    /**
     * Takes [station]'s freight yard away; the cargo waiting there is lost,
     * that of its origin on board still goes to its destination. Nothing is
     * refunded. Refused: [GameError.FreightNotEnabled] or [GameError.NoFreightFacility].
     */
    fun removeFreightFacility(world: World, station: Long): GameErrorOutcome<World> {
        val state = world.freight ?: return GameErrorOutcome.Refused(GameError.FreightNotEnabled)
        val index = state.facilityIndex(station) ?: return GameErrorOutcome.Refused(GameError.NoFreightFacility(station))
        return GameErrorOutcome.Done(world.copy(freight = state.withoutYard(index)))
    }

    // endregion

    // region Queries

    /** Whether [station]'s town was short of building materials at the last midnight, and grew at a quarter. */
    fun isShortOfMaterials(world: World, station: Long): Boolean = world.freight?.lastShort?.contains(station) ?: false

    /** The tons of building materials [station] holds. */
    fun materialsStock(world: World, station: Long): Long = world.freight?.materialsTons(station) ?: 0L

    /** Those of them that came by train. */
    fun materialsByTrain(world: World, station: Long): Long = world.freight?.materialsByTrain(station) ?: 0L

    /** Whether [station] holds at least [AMPLE_MATERIALS_THRESHOLD] tons that came by train, with building materials on. */
    fun hasAmpleMaterials(world: World, station: Long): Boolean {
        val freight = world.freight?.takeIf { it.buildingMaterials } ?: return false
        return freight.materialsByTrain(station) >= AMPLE_MATERIALS_THRESHOLD
    }

    /** The growth bonus [station]'s building materials earn, in percent. */
    fun materialsGrowthBonusPercent(world: World, station: Long): Long =
        if (hasAmpleMaterials(world, station)) AMPLE_GROWTH_BONUS_PERCENT else 0L

    /** The tons of building materials [station] gets a day without a train; 0 while they are off. */
    fun materialsSuppliedPerDay(world: World, station: Long): Long {
        if (world.freight?.buildingMaterials != true) return 0L
        return world.station(station)?.let(::suppliedPerDay) ?: 0L
    }

    private fun suppliedPerDay(station: Station): Long =
        LOCAL_MATERIALS_PER_DAY + (if (station.isOutsideConnection) IMPORTED_MATERIALS_PER_DAY else 0L)

    /** Whether cargo let off at [station] is sold outside: a managed company's yard at an outside connection. */
    fun sellsCargoOutside(world: World, station: Long): Boolean =
        world.isManaged && freightFacility(world, station) != null && isOutsideConnection(world, station)

    /** The tons the outside still buys today; 0 without freight. */
    fun exportTonsLeftToday(world: World): Long =
        world.freight?.let { Math.subtractExact(EXPORT_TONS_PER_DAY, it.exportedToday) } ?: 0L

    /** What [station] pays a day for the building materials trains brought beyond the free part; nothing for a company not managed. */
    fun storageRentPerDay(world: World, station: Long): Money =
        if (world.isManaged) storageRent(materialsByTrain(world, station)) else Money.ZERO

    /** [station]'s freight yard, or `null` while it has none or freight is off. */
    fun freightFacility(world: World, station: Long): ExpressCargoYard? = world.freight?.facilities?.firstOrNull { it.station == station }

    /** The tons on board train [train]. */
    fun cargoOnBoard(world: World, train: Long): Long = world.freight?.loads?.firstOrNull { it.train == train }?.tons ?: 0L

    /** Whether train [train] is on a freight line, and so carries cargo rather than passengers. */
    fun isFreightTrain(world: World, train: Long): Boolean = assignedLine(world, train)?.isFreight ?: false

    /** The tons a day [station]'s yard is made, to the nearest ton below; 0 without one. */
    fun freightSupply(world: World, station: Long): Long {
        val state = world.freight ?: return 0L
        if (state.facilityIndex(station) == null) return 0L
        val here = world.station(station) ?: return 0L
        return dailyMilliTons(world, here, state.facilities.mapNotNull { world.station(it.station) }) / 1_000L
    }

    private fun isOutsideConnection(world: World, station: Long): Boolean = world.station(station)?.isOutsideConnection ?: false

    private fun assignedLine(world: World, train: Long): Line? = world.lines.firstOrNull { train in it.trains }

    // endregion

    // region Making cargo

    /**
     * The thousandths of a ton a day the industry round [station] makes, with
     * its port, and [ExpressCargoEngine.SUPPLY_PERCENT] of it at a yard that
     * sends express: every industrial job of the cells within
     * [CATCHMENT_RADIUS] whose nearest of [facilities] (the lower station when
     * they are as near) is this one.
     */
    fun dailyMilliTons(world: World, station: Station, facilities: List<Station>): Long {
        var jobs = 0L
        val others = facilities.filter { it.id != station.id }
        world.land.forEachCell(CATCHMENT_RADIUS, station.point) { index, squared ->
            val cell = world.land.cells[index]
            if (cell.use == LandBlockUse.INDUSTRIAL && cell.jobs > 0L) {
                val x = cell.column * CityLand.CELL_LENGTH + CityLand.CELL_LENGTH / 2L
                val y = cell.row * CityLand.CELL_LENGTH + CityLand.CELL_LENGTH / 2L
                val isNearest = others.none { other ->
                    val dx = Math.subtractExact(x, other.point.x)
                    val dy = Math.subtractExact(y, other.point.y)
                    val theirs = Math.addExact(Math.multiplyExact(dx, dx), Math.multiplyExact(dy, dy))
                    theirs < squared || (theirs == squared && other.id < station.id)
                }
                if (isNearest) jobs = Math.addExact(jobs, cell.jobs)
            }
        }
        val port = if (station.isOutsideConnection) PORT_TONS_PER_DAY * 1_000L else 0L
        val made = Math.addExact(Math.multiplyExact(jobs, MILLI_TONS_PER_JOB_DAY), port)
        val sendsExpress = freightFacility(world, station.id)?.isExpress ?: false
        return if (sendsExpress) Math.multiplyExact(made, ExpressCargoEngine.SUPPLY_PERCENT) / 100L else made
    }

    /**
     * The hour's work of freight, at the start of the hour [now]: the fares and
     * the sales of the hour that ended are written, a midnight's rent is paid,
     * cargo of trains that left their freight lines is lost, a midnight's
     * building materials arrive, and each yard is made an hour of cargo. Before
     * the accounts are settled, so it counts in the day that ended.
     */
    fun tick(world: World, now: GameTime): World {
        var state = world.freight ?: return world
        if (now.seconds % GameTime.SECONDS_PER_HOUR != 0L) return world
        var next = world
        val opened = world.accounts.openedAt
        val settles = world.isManaged && opened != null && opened < now
        val isMidnight = now.seconds % GameTime.SECONDS_PER_DAY == 0L

        fun write(kind: LedgerEntry.Kind, item: LedgerItem, amount: Money) {
            val day = OperationsEngine.dayIndex(GameTime(Math.subtractExact(now.seconds, GameTime.SECONDS_PER_MINUTE)))
            val entry = LedgerEntry(kind = kind, time = now, amount = amount, breakdown = listOf(LedgerLine(item, amount)))
            next = next.copy(economy = next.economy.settled(amount), accounts = next.accounts.recording(entry, day))
        }

        // The hour's fares, then what its cargo sold for outside. A managed
        // company whose accounts open only now keeps them for the next hour.
        if (state.pendingRevenue > Money.ZERO) {
            if (settles) write(LedgerEntry.Kind.HOURLY_FREIGHT, LedgerItem.FREIGHT_REVENUE, world.ruleModifiers.revenue(state.pendingRevenue))
            if (settles || !world.isManaged) state = state.copy(pendingRevenue = Money.ZERO)
        }
        if (state.pendingExport > Money.ZERO) {
            if (settles) write(LedgerEntry.Kind.HOURLY_EXPORT, LedgerItem.EXPORT_REVENUE, world.ruleModifiers.revenue(state.pendingExport))
            if (settles || !world.isManaged) state = state.copy(pendingExport = Money.ZERO)
        }
        if (isMidnight) {
            // The outside buys anew each day.
            state = state.copy(exportedToday = 0L)
            if (settles) {
                val rent = world.ruleModifiers.otherCost(state.materials.fold(Money.ZERO) { sum, held -> sum + storageRent(held.byTrain) })
                if (rent > Money.ZERO) write(LedgerEntry.Kind.DAILY_STORAGE, LedgerItem.STORAGE_RENT, Money.ZERO - rent)
            }
        }
        state = state.losingLoads { assignedLine(world, it.train)?.isFreight != true }
        if (state.buildingMaterials && isMidnight) {
            for (station in world.stations) {
                val tons = suppliedPerDay(station)
                state = state.count(tons, Total.MATERIALS_SUPPLIED).storeMaterials(tons, station.id).state
            }
        }
        val made = state.facilities.mapNotNull { world.station(it.station) }
        for ((index, yard) in state.facilities.withIndex()) {
            val station = world.station(yard.station) ?: continue
            val accrual = Math.addExact(yard.accrual, dailyMilliTons(world, station, made))
            val tons = accrual / ACCRUAL_UNIT
            val kept = minOf(tons, Math.subtractExact(STOCK_LIMIT, yard.stock))
            state = state.count(tons, Total.PRODUCED).count(Math.subtractExact(tons, kept), Total.SPILLED)
                .withYard(index, yard.copy(accrual = accrual % ACCRUAL_UNIT, stock = Math.addExact(yard.stock, kept)))
        }
        return next.copy(freight = state)
    }

    /** What train [train] carries is lost, as when its line is taken from it: for a train sold before the hour. */
    fun loseCargo(world: World, train: Long): World {
        val state = world.freight ?: return world
        return world.copy(freight = state.losingLoads { it.train == train })
    }

    // endregion

    // region Carrying it

    /**
     * The exchange of cargo of the train at index [train] at stop [stop] of its
     * timetable, as its doors finish opening: what it carries and did not load
     * here is let off and paid for (and at an outside connection sold), then,
     * unless it is the last stop, it takes on what waits here up to its cars' tons.
     */
    fun exchangeCargo(world: World, train: Int, stop: Int): Exchange {
        val here = world.trains[train]
        val state = world.freight ?: return Exchange(world, null)
        if (assignedLine(world, here.id)?.isFreight != true) return Exchange(world, null)
        // A train running empty to an end of its line moves nothing.
        if (here.isDeadheading) return Exchange(world, 0L)
        val station = here.calls[stop]
        val facility = state.facilityIndex(station)
        if (facility == null || world.station(station)?.allowsService != true) return Exchange(world, 0L)
        val (unloaded, letOff) = lettingOff(world, state, here.id, station)
        val taken = if (stop < here.calls.size - 1) {
            val aboard = unloaded.freight?.loadIndex(here.id)?.let { unloaded.freight.loads[it].tons } ?: 0L
            minOf(state.facilities[facility].stock, maxOf(0L, Math.subtractExact(freightCapacity(here.cars), aboard)))
        } else {
            0L
        }
        val loaded = if (taken > 0L) unloaded.copy(freight = unloaded.freight?.let { loading(it, taken, facility, here.id, world.now) }) else unloaded
        return Exchange(loaded, maxOf(letOff, taken))
    }

    /** The world once train [train] has let off what it brought to [station], and how many tons that was. */
    private fun lettingOff(world: World, freight: State, train: Long, station: Long): Pair<World, Long> {
        val slot = freight.loadIndex(train) ?: return world to 0L
        val sells = world.isManaged && isOutsideConnection(world, station)
        val load = freight.loads[slot]
        val (kept, leaving) = load.groups.partition { it.origin == station }
        var state = freight
        var requests = world.cityRequests
        var letOff = 0L
        for (group in leaving) {
            letOff = Math.addExact(letOff, group.tons)
            var sold = 0L
            // An outside connection's yard sells what it is brought, but for what another outside connection sent.
            if (sells && !isOutsideConnection(world, group.origin)) {
                sold = minOf(group.tons, Math.subtractExact(EXPORT_TONS_PER_DAY, state.exportedToday))
                val price = Math.multiplyExact(sold, EXPORT_PRICE_PER_TON.amount)
                state = state.count(sold, Total.EXPORTED).copy(
                    exportedToday = Math.addExact(state.exportedToday, sold),
                    pendingExport = hourly(state.pendingExport, price),
                )
            }
            // Building materials stay at the station, but those sold outside.
            if (group.kind == ExpressCargoKind.MATERIALS) {
                val stays = Math.subtractExact(group.tons, sold)
                state = state.count(stays, Total.MATERIALS_RECEIVED).storeMaterials(stays, station, byTrain = true).state
                requests = requests?.let { CityRequestsEngine.countRequestMaterials(CityRequestsWorld(it), group.tons, station).requests }
            }
            if (world.isManaged) {
                fareOf(world, group, station)?.let { fare -> state = state.copy(pendingRevenue = hourly(state.pendingRevenue, fare.amount)) }
            }
        }
        val loads = freight.loads.toMutableList()
        if (kept.isEmpty()) loads.removeAt(slot) else loads[slot] = load.copy(groups = kept)
        return world.copy(freight = state.count(letOff, Total.DELIVERED).copy(loads = loads), cityRequests = requests) to letOff
    }

    /** [pending] with [cents] more, stopping at the most whole dollars an hour holds. */
    private fun hourly(pending: Money, cents: Long): Money =
        Money(minOf(Math.addExact(pending.amount, cents), OperationsEngine.MAXIMUM_HOURLY / 100L * 100L))

    /** What [group] pays for coming to [station], or `null` when either station is gone: a climb counts as a longer way. */
    private fun fareOf(world: World, group: ExpressCargoGroup, station: Long): Money? {
        val from = world.station(group.origin)?.point ?: return null
        val to = world.station(station)?.point ?: return null
        val dx = Math.subtractExact(from.x, to.x)
        val dy = Math.subtractExact(from.y, to.y)
        val straight = FixedPoint.squareRoot(Math.addExact(Math.multiplyExact(dx, dx), Math.multiplyExact(dy, dy)))
        val distance = EconomyDepthRules.billedDistance(straight, world.climbPermille(group.origin, station))
        val hour = group.loadedHour ?: return fare(group.tons, distance)
        return ExpressCargoEngine.fare(group.tons, distance, ExpressCargoEngine.secondsOnBoard(hour, world.now))
    }

    /** [state] once train [train] has taken [tons] on from yard [facility]. */
    private fun loading(state: State, tons: Long, facility: Int, train: Long, now: GameTime): State {
        val yard = state.facilities[facility]
        val hour = if (yard.isExpress) CompanyAccounts.floorDivide(now.seconds, GameTime.SECONDS_PER_HOUR) else null
        val group = ExpressCargoGroup(yard.station, yard.product, hour, tons)
        val loads = state.loads.toMutableList()
        val slot = state.loadIndex(train)
        if (slot == null) {
            loads.add(loads.insertionIndex { it.train > train }, ExpressCargoTrainLoad(train, listOf(group)))
        } else {
            val groups = loads[slot].groups
            val same = groups.indexOfFirst { GROUP_ORDER.compare(it, group) == 0 }
            loads[slot] = loads[slot].copy(
                groups = if (same >= 0) {
                    groups.toMutableList().also { it[same] = it[same].copy(tons = Math.addExact(it[same].tons, tons)) }
                } else {
                    (groups + group).sortedWith(GROUP_ORDER)
                },
            )
        }
        return state.withYard(facility, yard.copy(stock = Math.subtractExact(yard.stock, tons))).copy(loads = loads)
    }

    /**
     * Forgets [station], which has been removed: its yard's cargo, the building
     * materials it held and the cargo on board that was loaded there are lost.
     */
    fun forgetFreight(world: World, station: Long): World {
        var state = world.freight ?: return world
        state.facilityIndex(station)?.let { state = state.withoutYard(it) }
        state = state.count(state.materialsTons(station), Total.MATERIALS_LOST).copy(
            lastShort = state.lastShort.filter { it != station },
            materials = state.materials.filter { it.station != station },
        )
        return world.copy(freight = state.losing { it.origin == station })
    }

    // endregion

    // region Validation

    /** Why the world's freight breaks a rule, or `null`: its stations and trains exist, and a freight line needs freight. */
    fun problem(world: World): String? {
        val state = world.freight ?: return if (world.lines.any { it.isFreight }) "A freight line needs a world with freight." else null
        fun exists(station: Long): Boolean = world.station(station) != null
        if (!state.facilities.all { exists(it.station) }) return "A freight facility names a station that does not exist."
        if (!state.loads.all { load -> world.trains.any { it.id == load.train } && load.groups.all { exists(it.origin) } }) {
            return "Cargo is on a train, or from a station, that does not exist."
        }
        if (!state.materials.all { exists(it.station) } || !state.lastShort.all(::exists)) {
            return "Building materials are held at a station that does not exist."
        }
        return null
    }

    // endregion
}
