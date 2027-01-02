package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.InterlockingDirection.FORWARD
import io.github.a91453.railwaygame.LineRoutePreferenceEngine.LineRoutePreference
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Test
import java.security.MessageDigest

/**
 * Decision 2200: `RollingStock.swift`, and the four passenger files ported
 * first (`PassengerJourney`, `PassengerRouteCache`, `PlatformTransfer`,
 * `TownGrowth`), locked by SHA-256 and held to rows Swift 6.4.4 printed from
 * the unmodified GameCore; with the two rules that had drifted, the side a
 * corridor keeps to and how many trains a service has room for.
 */
class RollingStockAndPassengerParityTest {
    // region The rows

    /** SplitMix64, as the Swift program that printed the rows draws. */
    private class Draws(seed: Long) {
        private var state = seed.toULong()

        private fun next(): ULong {
            state += 0x9E37_79B9_7F4A_7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
            z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
            return z xor (z shr 31)
        }

        fun int(count: Long): Long = (next() % count.toULong()).toLong()

        fun index(count: Int): Int = int(count.toLong()).toInt()

        fun range(from: Long, to: Long): Long = from + int(to - from + 1L)

        fun one(among: Long): Boolean = int(among) == 0L

        /** Any whole number, of any size, of at most 64 - [spare] bits. */
        fun any(spare: Long = 0L): Long {
            val shift = spare + int(64L - spare)
            return next().toLong() shr shift.toInt()
        }

        /** The same, not below zero. */
        fun some(spare: Long = 0L): Long = any(spare).let { if (it < 0L) it.inv() else it }

        fun <T> of(values: List<T>): T = values[index(values.size)]
    }

    private class Rows {
        private val digest = MessageDigest.getInstance("SHA-256")
        var count = 0
            private set

        fun row(text: Any?) {
            count += 1
            digest.update("$text\n".encodeToByteArray())
        }

        val hex: String by lazy { hex(digest.digest()) }
    }

    /** What [run] prints on draws from [seed] must be the [rows] rows Swift printed. */
    private fun assertRows(seed: Long, rows: Int, sha: String, run: Rows.(Draws) -> Unit) {
        val printed = Rows().apply { run(Draws(seed)) }
        assertEquals("rows", rows, printed.count)
        assertEquals("the rows are not GameCore's", sha, printed.hex)
    }

    private fun flag(value: Boolean) = if (value) "1" else "0"

    private fun <T> list(values: List<T>) = values.joinToString(",")

    private fun json(value: MultiRegionEncodable?): String = value?.let(MultiRegionJson::encode) ?: "none"

    // endregion

    // region The Swift sources

    @Test
    fun theSwiftSourcesAreTheOnesPorted() {
        val locks = mapOf(
            "Railway/RollingStock" to "63ce806390c05b274294619cd6d1a895681dacb7451439a181b3380d117e44a9",
            "Passenger/PassengerJourney" to "598521ee230ae60a20fe0c10a342545baf5ec3b0335188a495d447d226113f00",
            "Passenger/PassengerRouteCache" to "531f084d177e163681d47ac4b3682e77aa82096cde97bbeff80bff496cfcfff9",
            "Passenger/PlatformTransfer" to "7c230b575e1f341154a04efa145a226bd4490f8b1c146a54ae935d342c38a83a",
            "Passenger/TownGrowth" to "d0d78efe1ec58faae28ac8dd3dadccde013c5f5b86f9e3a066357b033c3d2cc1",
        )
        for ((file, sha) in locks) {
            val code = StringsAndWiringTestSources.repositoryFile("Sources/GameCore/$file.swift").readText()
                .replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
            assertEquals("$file.swift changed: port the change, print the rows again, then set this lock", sha, hex(sha256(code)))
        }
    }

    @Test
    fun nothingDependsOnTheMachine() {
        val engines = listOf("RollingStock", "PassengerJourney", "PassengerRouteCache", "PlatformTransfer", "TownGrowth", "LineRoutePreference", "LineCapacity")
        for (name in engines) {
            val code = StringsAndWiringTestSources.source("${name}Engine.kt")
                .replace(Regex("/\\*.*?\\*/", RegexOption.DOT_MATCHES_ALL), "").replace(Regex("//.*"), "")
            assertNull(name, Regex("\\b(Float|Double|toFloat|toDouble|sqrt|BreakIterator|Locale|java\\.time|java\\.text|System|Random)\\b").find(code)?.value)
        }
    }

    // endregion

    // region Rolling stock

    /** The kinds there were when GameCore printed the rows, before decision 1854's two. */
    private val assetKinds = BuildingSaleAssetKind.entries - setOf(BuildingSaleAssetKind.UNDERGROUND_MALL, BuildingSaleAssetKind.VERTICAL_LINK)

    private val types: List<TrainType?> = listOf(null) + TrainType.allCases

    @Test
    fun trainsCostAndWeighWhatTheyDoInGameCore() = assertRows(220_001L, 6_273, "6b1c8280740e8daa8f5caa092e81a9aa72446b84fb79a987a4e133aee7df0c61") { d ->
        for (type in types) {
            val pricing = RollingStockEngine.pricing(type)
            row("${type?.rawValue ?: "none"} ${pricing.firstCar.amount} ${pricing.eachCar.amount} ${pricing.operatingPermille}")
            for (cars in listOf(-5L, 0L, 1L, 2L, 8L, 16L, 100L)) row("${RollingStockEngine.price(type, cars).amount} ${RollingStockEngine.weight(type, cars)}")
        }
        row("${RollingStockEngine.SALE_PERCENT} ${RollingStockEngine.STANDARD_DAILY_DOLLARS} ${RollingStockEngine.STANDARD_DAILY_MAINTENANCE}")
        repeat(6_000) {
            val type = d.of(types)
            val cars = if (d.one(4L)) d.any(28L) else d.range(-3L, 20L)
            val price = Money(d.any(1L))
            val tradeIn = Money(d.any(1L))
            val book = Money(d.any(8L))
            row(
                "${RollingStockEngine.price(type, cars).amount} ${RollingStockEngine.weight(type, cars)} " +
                    "${RollingStockEngine.refitFee(price, tradeIn).amount} ${RollingStockEngine.salePrice(book).amount}",
            )
        }
    }

    @Test
    fun aWorldBuysSellsAndRefitsAsGameCoreDoes() = assertRows(220_002L, 20_000, "a8b9f4b19df635a5d163adfbf714d96bd31f3900e82a90fabe0a363b9ab6b80f") { d ->
        repeat(2_500) {
            val managed = !d.one(6L)
            val trainCost = Money(d.int(100_000_000L))
            val carCost = Money(d.int(30_000_000L))
            val free = d.one(6L)
            val build = if (d.one(2L)) 1_000L else d.range(-100L, 3_200L)
            val upkeep = if (d.one(2L)) 1_000L else d.range(-100L, 3_200L)
            val modifiers = WorldRuleModifiers(noCosts = free, constructionCostMultiplierPermille = build, maintenanceCostMultiplierPermille = upkeep)
            val economics = !d.one(4L)
            val onLines = HashSet<Long>()
            val trains = (1L..6L).map { id ->
                val type = d.of(types)
                val cars = d.range(1L, 16L)
                val onTrack = d.one(4L)
                val inService = d.one(4L)
                // To the line, or to its pattern.
                if (d.int(6L) <= 1L) onLines += id
                RollingStockEngine.Train(id, type, cars, onTrack, inService)
            }
            val assets = List(d.index(14)) {
                val kind = if (d.one(4L)) d.of(assetKinds) else if (d.one(2L)) BuildingSaleAssetKind.TRAIN else BuildingSaleAssetKind.CARS
                val owner = d.range(1L, 7L)
                val cost = d.int(1L shl 40)
                val written = if (d.one(10L)) cost + d.int(1_000L) else d.int(cost + 1L)
                AssetRecord(kind, owner, if (kind == BuildingSaleAssetKind.CARS) 2L else 0L, GameTime.ZERO, Money(cost), Money(written))
            }
            val world = RollingStockEngine.setRollingStockEconomics(
                RollingStockEngine.World(false, modifiers, trainCost, carCost, trains, onLines, managed, assets), economics,
            )
            for (id in 1L..7L) {
                val type = d.of(types)
                row(
                    "${flag(RollingStockEngine.canSellTrain(world, id))} ${RollingStockEngine.trainSaleQuote(world, id).amount} " +
                        "${RollingStockEngine.refitCost(world, id, type).amount}",
                )
            }
            val type = d.of(types)
            val cars = if (d.one(5L)) d.any(30L) else d.range(-2L, 20L)
            row("${RollingStockEngine.dailyRunningCost(world, type, cars).amount} ${RollingStockEngine.purchaseCost(world, type, cars).amount}")
        }
    }

    // endregion

    // region Journeys

    private fun show(leg: PaxJourneyLeg) = with(leg) { "$line/${pattern ?: "-"}/${direction.rawValue}/$from/$to" }

    private fun show(journey: PaxJourney?): String =
        journey?.run { "$origin>$destination@$current[${legs.joinToString(" ") { show(it) }}]" } ?: "none"

    private fun direction(outbound: Boolean) = if (outbound) PaxJourneyDirection.OUTBOUND else PaxJourneyDirection.INBOUND

    @Test
    fun journeysAndTheirSharesAreGameCores() = assertRows(220_003L, 23_191, "fdbe2ab192d2192992bac68deddac2ccf97989fb7daefb20a632b3401f21a1fa") { d ->
        fun read(text: String) = try {
            show(PaxJourney.fromJson(MultiRegionJson.parse(text)))
        } catch (_: MultiRegionDecodingException) {
            "refused"
        }
        val ends = listOf(-1L, Long.MAX_VALUE, Long.MAX_VALUE - 1L, Long.MIN_VALUE)
        repeat(5_000) {
            val wide = d.one(8L)
            val count = if (d.one(12L)) 31 + d.index(4) else d.index(6)
            var at = if (wide) d.any() else d.range(1L, 5L)
            val start = at
            val legs = List(count) {
                val line = if (wide) d.any() else d.range(1L, 3L)
                var pattern = if (d.one(2L)) null else d.range(0L, 3L)
                if (d.one(150L)) pattern = d.of(ends)
                val outbound = d.one(2L)
                var to = if (wide) d.any() else d.range(1L, 5L)
                if (to == at && !d.one(60L)) to = to % 5L + 1L
                PaxJourneyLeg(line, pattern, direction(outbound), at, to).also { at = if (d.one(30L)) 6L else to }
            }
            val origin = if (d.one(20L)) d.range(1L, 6L) else start
            val journey = PaxJourney.of(origin, legs)
            row(show(journey))
            val steps = d.index(4)
            val on = d.range(1L, 3L)
            val removed = if (d.one(40L)) d.any() else d.range(0L, 3L)
            val riding = d.one(2L)
            var now = journey ?: return@repeat
            repeat(steps) { now.next?.let { now = it } ?: row("last") }
            val line = if (d.one(3L)) now.leg.line else on
            row("${show(now.leg)}|${show(now.reindexed(line, removed, riding))}|${show(now.reversingDirections(line))}")
            row(json(now))
            val current = d.range(-1L, now.legs.size.toLong())
            val last = if (d.one(3L)) d.range(1L, 5L) else now.destination
            val first = if (d.one(3L)) d.range(1L, 5L) else now.origin
            row(read("""{"current":$current,"destination":$last,"legs":${MultiRegionJson.encode(now.legs)},"origin":$first}"""))
        }
        repeat(2_000) {
            val n = 1 + d.index(6)
            val wide = d.one(2L)
            val weights = ArrayList<Long>()
            val balances = ArrayList<Long>()
            repeat(n) {
                weights += if (wide) d.some(8L) else d.range(0L, 9L)
                balances += if (wide) d.any(8L) else d.range(-20L, 20L)
            }
            var balance = PaxJourneyRouteBalance(1L, 2L, emptyList(), weights, balances)
            repeat(1 + d.index(4)) {
                val split = balance.allocate(if (d.one(10L)) d.int(400L) else d.int(40L))
                balance = split.balance
                row("${list(split.shares)}|${list(balance.balances)}")
            }
            row(json(balance))
        }
    }

    // endregion

    // region Town growth

    @Test
    fun townsGrowAsGameCores() = assertRows(220_004L, 19_646, "24f5f9f3c504538d9ccddd1f1d0314e886e9918b69bbaf8dd319faa508d4dd0d") { d ->
        fun show(world: TownGrowthWorld) =
            "${json(world.growth)}|${world.passengers.joinToString(" ") { json(it.demand) }}|${world.lastShort?.let { "[${list(it)}]" } ?: "none"}"
        repeat(2_500) {
            val managed = !d.one(8L)
            val places = ArrayList<TownGrowthPlace>()
            val records = (1L..6L).map { station ->
                val trips = if (d.one(8L)) 0L else if (d.one(4L)) d.range(1L, 5L) else if (d.one(4L)) 1_000_000L - d.int(20_000L) else d.range(1L, 1_000_000L)
                val kind = d.of(SubsidiaryDemandKind.entries)
                val near = if (d.one(4L)) d.int(1_000L) else 0L
                val home = if (d.one(4L)) d.int(1_001L) else null
                val demand = if (d.one(6L)) null else StationDemand(kind, trips, near, home)
                val arrived = if (d.one(4L)) d.some(1L) else d.int(3_000_000L)
                if (!d.one(4L)) {
                    val base = if (d.one(3L)) 1L + d.some(24L) else if (d.one(2L)) maxOf(1L, trips - d.int(trips / 2L + 1L)) else d.range(1L, 1_000_000L)
                    val counted = if (d.one(3L)) d.some(1L) else maxOf(0L, arrived - d.int(2L * trips + 2L))
                    places += TownGrowthPlace(station, base, counted, d.range(-10L, 20L), d.int(1_001L), d.int(6L))
                }
                TownGrowthRecord(station, demand, arrived)
            }
            val growth = if (d.one(8L)) null else TownGrowth(places)
            val freight = d.int(4L)
            val short = if (freight > 1L) if (freight == 3L) listOf(2L, 5L) else emptyList() else null
            var world = TownGrowthWorld(growth, records, managed, landDemand = false, lastShort = short)
            repeat(3) {
                val reached = HashMap<Long, Long>()
                world = world.copy(
                    passengers = world.passengers.map { record ->
                        if (d.one(2L)) reached[record.station] = d.range(-1L, 8L)
                        if (d.one(2L)) record.copy(arrived = record.arrived + d.int(2L * (record.demand?.dailyTrips ?: 0L) + 2L)) else record
                    },
                )
                val midnight = TownGrowthEngine.growTowns(world, reached)!!
                world = midnight.world
                row("${flag(midnight.forgetsPlan)} ${show(world)}")
            }
            row(json(TownGrowthEngine.place(world, d.range(1L, 7L))))
            val stations = (1L..6L).toSet()
            row(TownGrowthEngine.problem(world.growth, stations) ?: "fine")
            val kept = world.growth?.places.orEmpty()
            if (kept.isNotEmpty()) {
                val at = d.index(kept.size)
                val old = kept[at]
                val station = if (d.one(4L)) d.range(0L, 8L) else old.station
                val base = if (d.one(4L)) d.of(listOf(0L, 1L, 1_000_000L, 1_000_001L)) else old.base
                val counted = if (d.one(5L)) d.range(-1L, 1L) else old.counted
                val last = if (d.one(4L)) d.range(-1_002L, -998L) else d.range(998L, 1_002L)
                val bad = TownGrowthPlace(station, base, counted, last, d.range(-1L, 1_001L), d.range(-1L, 6L))
                world = world.copy(growth = TownGrowth(kept.toMutableList().also { it[at] = bad }))
                row(TownGrowthEngine.problem(world.growth, stations) ?: "fine")
            }
            world = TownGrowthEngine.setTownGrowth(world, d.one(2L))
            row(show(world))
            val trips = d.any()
            var served = d.any()
            if (served in 1L..<trips && served > Long.MAX_VALUE / 1_000L) served = served shr 11
            val near = d.range(-3L, 9L)
            row("${TownGrowth.growth(served, trips, near)} ${TownGrowth.serviceShare(served, trips)} ${TownGrowth.reachedCount(near)}")
        }
    }

    // endregion

    // region Changes between platforms

    private fun show(change: PlatTransferChange?): String =
        change?.run { "${kind.rawValue} $walkSeconds $climbSeconds $penaltySeconds $minimumSeconds" } ?: "none"

    private fun track(tracks: List<Triple<TrackClearancePoint, TrackClearancePoint, TrackClearanceCurve>>) = TrackClearanceNetwork(
        nodes = tracks.flatMapIndexed { index, (from, to) -> listOf(TrackClearanceNode(2L * index + 1L, from), TrackClearanceNode(2L * index + 2L, to)) },
        edges = tracks.mapIndexed { index, (_, _, curve) -> TrackClearanceEdge(index + 1L, 2L * index + 1L, 2L * index + 2L, curve) },
    )

    /** Changes as long as 64 bits allow, 700 stations of drawn tracks ([BUILT] says which GameCore let be built), and the platforms lines name. */
    @Test
    fun changesBetweenPlatformsAreGameCores() = assertRows(220_005L, 22_148, "6387e073716eca9489d434274f599447dca288e5e481a5ef7c98880cf65a7d94") { d ->
        repeat(2_000) {
            val kind = d.of(PlatTransferKind.entries)
            val walk = d.any(2L)
            val climb = d.any(2L)
            val squared = d.some()
            row("${show(PlatTransferChange(kind, walk, climb))} ${PlatTransferTier.walkSeconds(squared)}")
        }
        tracksDrawn(d)
        platformsNamed(d)
    }

    private fun Rows.tracksDrawn(d: Draws) {
        val across = listOf(0L, 260L, 320L, 332L, 333L, 345L, 384L, 500L, 704L, 900L, 959L, 960L, 961L, 1_100L, -300L, -340L, -640L)
        val heights = listOf(0L, 0L, 0L, 0L, 191L, 192L, 193L, 255L, 256L, 257L, 512L, 700L, 1_300L)
        val ways = listOf(Triple(1L, 0L, 1L), Triple(0L, 1L, 1L), Triple(3L, 4L, 5L), Triple(-4L, 3L, 5L), Triple(12L, -5L, 13L))
        var asked = 0
        repeat(700) {
            val (ux, uy, size) = d.of(ways)
            val level = d.of(heights)
            val bulge = if (d.one(2L)) 0L else d.range(-700L, 700L)
            fun at(along: Long, side: Long) = CatalogPlanPoint(100_000L + (ux * along - uy * side) / size, 100_000L + (uy * along + ux * side) / size)
            fun raised(point: CatalogPlanPoint, z: Long) = TrackClearancePoint(point.x, point.y, z)
            val tracks = ArrayList<Triple<TrackClearancePoint, TrackClearancePoint, TrackClearanceCurve>>()
            val platforms = ArrayList<PlatTransferPlatform>()
            repeat(2 + d.index(4)) {
                val side = d.of(across)
                val start = d.range(-1_500L, 1_500L)
                val long = 5_000L + d.int(16_000L)
                val skew = if (d.one(4L)) d.range(-4_500L, 4_500L) else 0L
                val z0 = if (d.one(3L)) d.of(heights) else level
                val z1 = if (d.one(5L)) z0 + d.range(-100L, 100L) else z0
                val curved = bulge != 0L && !d.one(5L)
                val flip = d.one(3L)
                var ends = listOf(raised(at(start, side), z0), raised(at(start + long, side + skew), z1))
                var bends = listOf(at(start + long / 3L, side + bulge), at(start + 2L * long / 3L, side + skew + bulge))
                if (flip) {
                    ends = ends.reversed()
                    bends = bends.reversed()
                }
                val built = BUILT[asked / 4].digitToInt(16) shr (3 - asked % 4) and 1 == 1
                asked += 1
                if (!built) return@repeat
                val curve = if (curved) TrackClearanceCurve.Cubic(bends[0], bends[1]) else TrackClearanceCurve.Straight
                tracks += Triple(ends[0], ends[1], curve)
                val length = TrackClearanceGeometry.of(ends[0], ends[1], curve)!!.length
                repeat(1 + d.index(2)) {
                    val from = d.int(length / 2L)
                    val to = if (d.one(30L)) length + 1L else from + 1L + d.int(length - from)
                    platforms += PlatTransferPlatform(if (d.one(20L)) 2L else 1L, tracks.size.toLong(), from, to)
                }
            }
            val network = track(tracks)
            for (a in platforms) for (b in platforms) row(show(PlatformTransferEngine.change(network, a, b)))
        }
    }

    private fun Rows.platformsNamed(d: Draws) {
        val network = track(
            listOf(0L to 0L, 704L to 0L, -320L to 0L, 2_000L to 512L).map { (y, z) ->
                Triple(TrackClearancePoint(40_960L, 80_000L + y, z), TrackClearancePoint(61_440L, 80_000L + y, z), TrackClearanceCurve.Straight)
            },
        )
        val stands = (1L..4L).map { PlatTransferPlatform(1L, it, 2_048L, 12_288L) } + PlatTransferPlatform(2L, 1L, 13_000L, 15_000L)
        fun name(platform: PlatTransferPlatform?) = platform?.run { "$station/$edge/$start" } ?: "-"
        fun named(calls: List<Int>) = List(d.index(9)) {
            val i = d.index(calls.size)
            val j = (i + 1) % calls.size
            val back = d.one(2L)
            val stand = d.of(stands)
            val others = if (d.one(12L)) listOf(d.of(stands)) else emptyList()
            val lane = if (d.one(8L)) if (d.one(2L)) PlatTransferLane.LOCAL else PlatTransferLane.EXPRESS else null
            PlatTransferPreference(calls[if (back) j else i], calls[if (back) i else j], stand, others, lane)
        }
        val patterns = listOf(null, null, 0L, 1L, 5L, -1L, Long.MAX_VALUE, Long.MIN_VALUE)
        repeat(900) {
            val lines = (1L..3L).map { n ->
                val stops = List(2 + d.index(4)) { d.range(1L, if (d.one(2L)) 2L else 5L) }
                val ring = d.one(3L)
                val freight = d.one(6L)
                val preferences = named(stops.indices.toList())
                val own = if (ring) emptyList() else List(d.index(3)) {
                    val picked = stops.indices.filter { !d.one(3L) }.takeIf { it.size >= 2 } ?: listOf(0, stops.size - 1)
                    PlatTransferPattern(picked, named(picked))
                }
                PlatTransferLine(2L * n, stops, preferences, own, ring, freight)
            }
            val world = PlatTransferWorld(network, lines)
            for (station in 1L..5L) {
                val calls = PlatformTransferEngine.platformCalls(world, station)
                row(calls.joinToString(" ") { "${it.line}:${it.pattern ?: "-"}:${it.direction.rawValue}:${name(it.platform)}" })
            }
            val memo = PlatTransferMemo()
            fun ridden(from: Long, to: Long): PaxJourneyLeg {
                val line = if (d.one(20L)) 9L else 2L * d.range(1L, 3L)
                val pattern = d.of(patterns)
                return PaxJourneyLeg(line, pattern, direction(d.one(2L)), from, to)
            }
            repeat(8) {
                val at = d.range(1L, 2L)
                val onward = if (d.one(5L)) 3L - at else at
                val arriving = ridden(d.range(3L, 5L), at)
                val departing = ridden(onward, d.range(3L, 5L))
                row(
                    "${name(PlatformTransferEngine.designatedPlatform(world, arriving, arriving.to))} " +
                        "${name(PlatformTransferEngine.designatedPlatform(world, departing, departing.from))} ${show(memo.change(world, arriving, departing))}",
                )
            }
        }
    }

    // endregion

    // region Routes worked out ahead

    private fun platform(text: String): PlatTransferPlatform {
        val (station, edge, start, end) = text.split('/').map { it.toLong() }
        return PlatTransferPlatform(station, edge, start, end)
    }

    private fun show(platform: PlatTransferPlatform) = with(platform) { "$station/$edge/$start/$end" }

    /** GameCore's own world of eight stations, three of whose lines name platforms at one (`TIMES`, `PATHS`, `CHANGES`, `GRAPHS`). */
    private inner class NamedWorld : PaxRouteCacheSource<Long> {
        private val times = TIMES.trimIndent().lines().map { it.split(' ') }.map { (minute, levels) -> minute.toLong() to levels }
        private val paths = PATHS.trimIndent().lines().map { row ->
            val parts = row.split(':')
            fun numbers(text: String) = text.split(',').map { it.toLong() }
            val stands = if (parts[8].isEmpty()) emptyList() else parts[8].split(',').map { if (it == "-") null else platform(it) }
            PaxRouteCachePath(
                PaxRouteCacheSearchedPath(
                    parts[0].toLong(), parts[1].toLongOrNull(), direction(parts[2] == "outbound"), numbers(parts[3]), numbers(parts[4]),
                    parts[5].toLong(), parts[6] == "1", parts[7].toLong(), stands,
                ),
                parts[9].toLong(),
            )
        }
        private val changes = CHANGES.trimIndent().lines().map { row ->
            val (from, to, change) = row.split('>', '=')
            val (kind, walk, climb) = change.split('/')
            (platform(from) to platform(to)) to PlatTransferChange(PlatTransferKind.entries.first { it.rawValue == kind }, walk.toLong(), climb.toLong())
        }
        private val graphs = GRAPHS.trimIndent().lines().associate { row ->
            val (levels, own, walks, named) = row.split('|')
            fun words(text: String) = text.split(' ').filter { it.isNotEmpty() }
            levels to PaxRouteCacheGraph(
                words(own).map { paths[it.toInt()] },
                words(walks).associate { from ->
                    val (station, ways) = from.split('>')
                    station.toLong() to ways.split(',').map { way ->
                        val (to, seconds, tier) = way.split('/')
                        PaxRouteCacheWalk(to.toLong(), seconds.toLong(), PlatTransferTier.entries.first { it.rawValue == tier })
                    }
                },
                platformChanges = words(named).associate { changes[it.toInt()] },
            )
        }

        private fun levels(time: GameTime): String =
            (time.seconds % GameTime.SECONDS_PER_DAY / 60L).let { minute -> times.last { it.first <= minute }.second }

        override fun serviceLevels(time: GameTime): List<Any?> = levels(time).toList()

        override fun graph(time: GameTime): PaxRouteCacheGraph = graphs.getValue(levels(time))

        override fun choices(graph: PaxRouteCacheGraph, origin: Long, destination: Long): List<Long> = listOf(origin)
    }

    @Test
    fun routesWorkedOutAheadAreGameCores() = assertRows(220_006L, 24_847, "d122c8e809f4a4f94d883350da4d800dd4881d4a095e37d5ddd2c3d8aadd6943") { d ->
        worldsWithNamedPlatforms(d)
        memosOfNamedPlatforms(d)
    }

    private fun Rows.worldsWithNamedPlatforms(d: Draws) {
        val source = NamedWorld()
        val speeds = listOf(0L, 1L, 10L, 60L, 600L, 1_200L, 6_000L)
        val minutes = listOf(330L, 360L, 420L, 540L, 600L, 960L, 1_200L)
        repeat(700) {
            var stations = (1L..8L).map { PaxRouteCacheStation(it, hasDemand = true) }
            var memo = PaxRouteCacheMemo<Long>()
            repeat(6) {
                val edge = d.one(30L)
                val now = if (edge) Long.MAX_VALUE - d.int(5_000L) else 86_400L * d.int(3L) + if (d.one(2L)) 60L * d.of(minutes) - d.int(900L) else d.int(86_400L)
                val speed = d.of(speeds)
                val pending = d.int(10L)
                val ticks = if (d.one(4L)) d.int(600L) else if (d.one(40L)) Long.MAX_VALUE - d.int(50L) else d.int(12L)
                val clock = PaxRouteCacheClock(GameTime(now), speed, if (speed == 1L) pending else 0L)
                val seconds = clock.seconds(ticks)
                row(seconds ?: "-")
                if (edge || (seconds ?: 0L) > 1_000_000L) return@repeat
                if (d.one(3L)) stations = d.index(8).let { at -> stations.mapIndexed { i, one -> if (i == at) one.copy(hasDemand = !one.hasDemand) else one } }
                if (d.one(5L)) stations = d.index(8).let { at -> stations.mapIndexed { i, one -> if (i == at) one.copy(allowsEntry = !one.allowsEntry) else one } }
                val mode = if (d.one(25L)) PaxJourneyRoutingMode.DIRECT else PaxJourneyRoutingMode.NETWORK
                val world = PaxRouteCacheWorld(mode, clock, stations, isPlanCurrent = d.one(2L), memo)
                val work = PassengerRouteCacheEngine.routesToWorkOut(world, source, ticks)
                if (work == null) {
                    row("none")
                    return@repeat
                }
                row("${work.time.seconds} ${list(work.origins)} ${flag(work.graph == source.graph(work.time))}")
                val some = work.origins.take(1 + d.index(work.origins.size))
                val all = d.one(3L)
                val cache = PassengerRouteCacheEngine.workOut(work, stations, source, if (all) null else some)
                memo = PassengerRouteCacheEngine.take(world, cache).memo
                if (d.one(2L)) memo = memo.use(work.graph)
                val asked = memo.use(work.graph)
                val held = (1L..8L).flatMap { a -> (1L..8L).filter { asked[PaxRouteCachePair(a, it)] != null }.map { "$a-$it" } }
                row("${cache.pairs} ${PassengerRouteCacheEngine.cache(world.copy(memo = memo)).pairs} ${held.joinToString(" ")}")
            }
        }
    }

    private fun show(path: PaxRouteCacheSearchedPath) = with(path) {
        "$line:${pattern ?: "-"}:${direction.rawValue}:${list(stations)}:${list(runSeconds)}:$headway:${flag(isRing)}:$dwellSeconds:" +
            platforms.joinToString(",") { one -> one?.let { show(it) } ?: "-" }
    }

    private fun show(part: PaxRouteCachePart): String {
        val walks = part.walks.toSortedMap().entries.joinToString(" ") { (from, ways) -> "$from>" + ways.joinToString(",") { "${it.to}/${it.seconds}/${it.tier.rawValue}" } }
        val changes = part.platformChanges.entries.map { (pair, change) ->
            "${show(pair.first)}>${show(pair.second)}=${change.kind.rawValue}/${change.walkSeconds}/${change.climbSeconds}"
        }
        return "${part.paths.joinToString(" ") { show(it) }}|$walks|${list(part.closed.sorted())}|${changes.sorted().joinToString(" ")}"
    }

    private fun Rows.memosOfNamedPlatforms(d: Draws) {
        val metres = listOf(10L, 40L, 200L, 400L)
        fun stand(station: Long, edge: Long) = PlatTransferPlatform(station, edge, 0L, 5L)
        fun change() = PlatTransferChange(d.of(PlatTransferKind.entries), walkSeconds = d.int(20L), climbSeconds = 30L * d.int(3L))
        fun path(): PaxRouteCachePath {
            val stations = mutableListOf(d.range(1L, 12L))
            repeat(1 + d.index(3)) { stations += 1L + (stations.last() + d.int(3L)) % 12L }
            val line = d.range(1L, 5L)
            val pattern = if (d.one(4L)) d.int(2L) else null
            val runs = List(stations.size - 1) { 60L * d.range(1L, 3L) }
            val stands = if (d.one(2L)) stations.map { if (d.one(2L)) null else stand(it, d.range(1L, 2L)) } else emptyList()
            val way = direction(d.one(2L))
            val headway = d.range(1L, 3L)
            val ring = d.one(6L)
            val capacity = d.int(3L)
            val dwell = if (d.one(4L)) 30L else 60L
            return PaxRouteCachePath(PaxRouteCacheSearchedPath(line, pattern, way, stations, runs, headway, ring, dwell, stands), capacity)
        }
        fun changed(old: PaxRouteCacheGraph): PaxRouteCacheGraph {
            val paths = old.paths.toMutableList()
            val i = d.index(paths.size)
            val station = d.range(1L, 12L)
            when (d.index(6)) {
                0 -> paths += path()
                1 -> if (paths.size > 1) paths.removeAt(i)
                2 -> paths[i] = paths[i].copy(dailyCapacity = paths[i].dailyCapacity + 1L)
                3 -> paths[i] = with(paths[i]) {
                    copy(searched = searched.copy(platforms = searched.stations.mapIndexed { at, one -> if (at == 0) stand(one, 3L) else null }))
                }
                4 -> return if (station in old.closed) old.copy(closed = old.closed - station) else old.copy(walks = old.walks - station, closed = old.closed + station)
                else -> return old.copy(platformChanges = old.platformChanges + ((stand(station, 1L) to stand(station, 2L)) to change()))
            }
            return old.copy(paths = paths)
        }
        fun drawn(): PaxRouteCacheGraph {
            val paths = List(1 + d.index(5)) { path() }
            val walks = HashMap<Long, List<PaxRouteCacheWalk>>()
            val closed = HashSet<Long>()
            val changes = HashMap<Pair<PlatTransferPlatform, PlatTransferPlatform>, PlatTransferChange>()
            for (station in 1L..12L) {
                if (d.one(6L)) {
                    walks[station] = List(1 + d.index(2)) {
                        val to = d.range(1L, 12L)
                        val far = d.index(4)
                        PaxRouteCacheWalk(to, PlatTransferTier.walkSeconds(metres[far] * 64L * metres[far] * 64L), PlatTransferTier.entries[far])
                    }
                }
                if (d.one(12L)) closed += station
                if (d.one(3L)) changes[stand(station, 1L) to stand(station, 2L)] = change()
            }
            return PaxRouteCacheGraph(paths, walks, closed, changes)
        }
        repeat(250) {
            val pool = ArrayList<PaxRouteCacheGraph>()
            for (k in 0..<7) pool += if (k > 0 && !d.one(4L)) changed(pool[d.index(k)]) else drawn()
            for (graph in pool) {
                val (parts, partOf) = PaxRouteCacheMemo.components(graph)
                row(parts.joinToString(";") { show(it) } + "#" + partOf.toSortedMap().entries.joinToString(",") { "${it.key}=${it.value}" })
            }
            val memos = MutableList(3) { PaxRouteCacheMemo<Long>() }
            for (step in 0L..<50L) {
                val m = d.index(3)
                val op = d.index(8)
                val from = d.range(1L, 12L)
                val to = d.range(1L, 12L)
                val other = (m + 1 + d.index(2)) % 3
                memos[m] = when {
                    op < 3 -> memos[m].use(pool[d.index(7)])
                    op < 7 -> memos[m].with(mapOf(PaxRouteCachePair(from, to) to listOf(step)))
                    else -> memos[m].absorb(memos[other])
                }
                val held = (1L..12L).flatMap { a -> (1L..12L).mapNotNull { c -> memos[m][PaxRouteCachePair(a, c)]?.let { "$a-$c:${it[0]}" } } }
                row("${memos[m].count} ${flag(memos[m].hasChoices(from))} ${held.joinToString(" ")}")
            }
        }
    }

    // endregion

    // region The side a corridor keeps to

    /** GameCore's double track between two single ends, a station at each and one between ([EDGES], [NODES], [LIMITS]). */
    private object DoubleTrack {
        private fun numbers(text: String) = text.split(',').filter { it.isNotEmpty() }.map { it.toLong() }

        private val limits = LIMITS.trim().split(' ').map { row -> row.split(':').map { it.toLong() } }
        val edges = EDGES.trim().split(' ').map { row -> row.split(':').map { it.toLong() }.let { (id, from, to, length) -> InterlockingEdge(id, from, to, length) } }
        val nodes = NODES.trimIndent().lines().flatMap { it.split(' ') }.map { row ->
            val (id, at, ends) = row.split('@', '=')
            val (x, y) = numbers(at)
            val met = ends.split(';').map { end ->
                val (edge, way, exits) = end.split('/', '>')
                KeepLeftNodeEnd(edge.toLong(), numbers(way).let { (dx, dy) -> WorldCoordPlanVector(dx, dy) }, numbers(exits))
            }
            KeepLeftNode(id.toLong(), WorldCoordinate(x, y, 0L), met)
        }
        val platforms = listOf(
            EmptyRunPlatPlatform(1L, 1L, 1_024L, 3_072L), EmptyRunPlatPlatform(2L, 8L, 1_024L, 3_072L),
            EmptyRunPlatPlatform(3L, 4L, 8_000L, 10_048L), EmptyRunPlatPlatform(3L, 5L, 8_000L, 10_048L),
        )
        private val plain = EmptyRunPlatNetwork(
            InterlockingNetwork(nodes.map { node -> InterlockingNode(node.id, node.ends.map { InterlockingNodeEnd(it.edge, it.exits) }) }, edges), platforms,
        )
        private val geometry = KeepLeftNetwork(nodes, edges.map { KeepLeftEdge(it.id, it.from, it.to) })
        private val speeds = CurveSpeedNetwork(
            edges.map { edge -> CurveSpeedEdge(edge.id, edge.length, limits.filter { it[0] == edge.id }.map { (_, start, end, speed) -> TrackSpeedLimit(start, end, speed) }) },
        )
        val network = LineRoutePreferenceEngine.NetworkSnapshot(
            nodes.map { node ->
                val ends = node.ends.map { end -> LineRoutePreferenceEngine.NodeEnd(TrackEdgeID(end.edge), end.direction, end.exits.map { TrackEdgeID(it) }) }
                LineRoutePreferenceEngine.Node(TrackNodeID(node.id), ends)
            },
            edges.map { LineRoutePreferenceEngine.Edge(TrackEdgeID(it.id), TrackNodeID(it.from), TrackNodeID(it.to), it.length) },
            platforms.map { TrackPlatform.fromEmptyRunPlat(it) },
        )

        /** The Main line (1) calls at all three, the Other (2) at the ends. */
        val stops = mapOf(1L to listOf(1L, 3L, 2L), 2L to listOf(1L, 2L))

        fun ways(keepLeft: Boolean, right: Set<Long>, curves: Boolean) = ServicePathEngine.World(
            DepotEngine.World(plain, listOf(1L, 2L, 3L).map { DeadlockDetStation(it) }, stops.map { (id, calls) -> DepotEngine.Line(EmptyRunPlatLine(id, calls)) }),
            geometry, speeds, keepLeft, curves, linesKeepingRight = right,
        )
    }

    /** The track's own answers, from the ported path search. */
    private class Ways(val world: ServicePathEngine.World) : LineRoutePreferenceEngine.RoutingOps {
        private val paths = ServicePathEngine.PathMemo()

        private fun plain(position: TrainPosition) = (position as TrainPosition.OnEdge).let { EmptyRunPlatPosition(it.traversal, it.offset) }

        private fun plain(placement: LineRunsEngine.TrainPlacement) =
            EmptyRunPlatPlacement(plain(placement.position), placement.trailEdges.map { it.number }, placement.length)

        private fun placed(placement: EmptyRunPlatPlacement) = LineRunsEngine.TrainPlacement(
            TrainPosition.OnEdge(placement.position.traversal, placement.position.offset), placement.trailEdges.map { TrackEdgeID(it) }, placement.length,
        )

        // Swift's path without a list of berths always keeps to its side; an adapter told not to would answer wrong.
        override fun path(
            start: TrainPosition, toStation: StationID, length: Long, eligible: Set<EmptyRunPlatBerth>?, keepingLeft: Boolean,
            memo: LineRoutePreferenceEngine.PathMemo,
        ): EmptyRunPlatPath? = ServicePathEngine.path(
            world, plain(start), toStation.rawValue, length,
            eligible ?: ServicePathEngine.berths(world, toStation.rawValue, length).toSet(), keepingLeft, paths,
        )

        override fun trafficPath(start: TrainPosition, toStation: StationID, length: Long, only: EmptyRunPlatBerth?, keepingLeft: Boolean): EmptyRunPlatPath? =
            ServicePathEngine.trafficPath(world, plain(start), toStation.rawValue, length, only = only, keepingLeft = keepingLeft)

        override fun turnedRound(placement: LineRunsEngine.TrainPlacement) = placed(ServicePathEngine.turnedRound(world, plain(placement)))

        override fun placementAfter(placement: LineRunsEngine.TrainPlacement, path: EmptyRunPlatPath) =
            placed(ServicePathEngine.placementAfter(world, plain(placement), path))
    }

    private fun show(way: InterlockingTraversal) = "${way.edge}${if (way.direction == FORWARD) "+" else "~"}"

    private fun show(path: EmptyRunPlatPath?): String = path?.run { "${traversals.joinToString(",") { show(it) }}:${end ?: "-"}:$distance" } ?: "-"

    private fun show(stretches: List<TrackStretch>) = stretches.joinToString(",") { "${show(it.traversal)}${it.from}-${it.to}" }

    private fun line(id: Long, routes: List<LineRoutePreference> = emptyList(), trains: List<TrainID> = emptyList()) =
        LineRoutePreferenceEngine.ServiceLineSnapshot(id, DoubleTrack.stops.getValue(id).map { StationID(it) }, routePreferences = routes, trains = trains)

    @Test
    fun corridorsKeepToTheSideGameCoresDo() = assertRows(220_007L, 21_000, "ef516592b707f2a2631161f7b8ea8de56f32a1872c28505ead0f3c23ecc61be3") { d ->
        val calls = DoubleTrack.stops.getValue(1L)
        val order = listOf(0, 1, 2, 1, 0)
        repeat(3_000) {
            val left = d.one(2L)
            val right = !d.one(3L)
            val mixed = d.one(4L)
            val keepingRight = if (right) if (mixed) setOf(1L) else setOf(1L, 2L) else emptySet()
            val ops = Ways(DoubleTrack.ways(left, keepingRight, curves = d.one(3L)))
            val trains = listOf(TrainID(1L), TrainID(2L))
            fun world(routes: List<LineRoutePreference>) =
                LineRoutePreferenceEngine.WorldSnapshot(DoubleTrack.network, listOf(line(1L, routes, trains), line(2L)), keepLeft = left)
            val routes = listOf(0 to 1, 1 to 2, 2 to 1, 1 to 0).mapNotNull { (from, to) ->
                if (d.one(4L)) d.of(LineRoutePreferenceEngine.lineRouteChoices(world(emptyList()), 1L, from, to, ops = ops)) else null
            }
            val world = world(routes)
            val length = d.of(listOf(0L, 1_280L, 2_048L))
            val services = trains.map { train ->
                val timetable = order.mapIndexed { i, call ->
                    ScheduledStop(StationID(calls[call]), GameTime(i * 600L), GameTime(i * 600L + 60L), reverses = i == 2 || d.one(6L))
                }
                val points = order.mapIndexed { i, call ->
                    val berths = ServicePathEngine.berths(ops.world, calls[call], length)
                    val stands = !d.one(5L)
                    LineRoutePreferenceEngine.TrafficPoint(StationID(calls[call]), i, stands, d.of(berths))
                }
                LineRoutePreferenceEngine.TrafficService(LineRoutePreferenceEngine.TrainSnapshot(train, length, timetable = timetable), points)
            }
            val (a, b) = services
            val plan = LineRoutePreferenceEngine.TrafficPlan(services)
            for (i in 0..<4) {
                val start = a.points[i].berth.let { TrainPosition.OnEdge(it.traversal, it.offset) }
                row(
                    listOf(
                        show(LineRoutePreferenceEngine.preferredTrafficStretches(world, a, i, i + 1, ops)),
                        show(LineRoutePreferenceEngine.preferredTrafficStretches(world, plan, 1, i, i + 1, ops)),
                        flag(LineRoutePreferenceEngine.preferredTrafficSharesCorridor(world, a, i, i + 1, b, i, i + 1, ops)),
                        flag(LineRoutePreferenceEngine.preferredTrafficSharesCorridor(world, plan, 0, i, i + 1, 1, i, i + 1, ops)),
                        show(LineRoutePreferenceEngine.plannedPath(world, a.train, start, i, i + 1, ops)),
                        show(LineRoutePreferenceEngine.linePath(world, world.lines[0], order[i], order[i + 1], start, length, emptyList(), ops = ops)),
                    ).joinToString("|"),
                )
            }
            // Past the station between, either track will do: only the side kept tells.
            for (i in 0..<3) {
                val direct = show(LineRoutePreferenceEngine.preferredTrafficStretches(world, a, i, i + 2, ops))
                val planned = show(LineRoutePreferenceEngine.preferredTrafficStretches(world, plan, 1, i, i + 2, ops))
                row("$direct|$planned|${flag(LineRoutePreferenceEngine.preferredTrafficSharesCorridor(world, a, i, i + 2, b, i, i + 2, ops))}")
            }
        }
    }

    /** A world that keeps left nowhere, and a line that keeps right: its trains go by the right-hand track, and back by the other. */
    @Test
    fun aLineKeepingRightTakesTheRightHandTrack() {
        val world = LineRoutePreferenceEngine.WorldSnapshot(DoubleTrack.network, listOf(line(2L, trains = listOf(TrainID(1L)))))
        fun edges(keepingRight: Set<Long>): List<List<Long>> {
            val ops = Ways(DoubleTrack.ways(keepLeft = false, keepingRight, curves = false))
            val timetable = listOf(1L, 2L, 1L).mapIndexed { i, id -> ScheduledStop(StationID(id), GameTime(i * 600L), GameTime(i * 600L + 60L), reverses = i == 1) }
            val points = listOf(1L, 2L, 1L).mapIndexed { i, id ->
                val berths = ServicePathEngine.berths(ops.world, id, 0L)
                LineRoutePreferenceEngine.TrafficPoint(StationID(id), i, calls = true, if (i == 2) berths[1] else berths[0])
            }
            val service = LineRoutePreferenceEngine.TrafficService(LineRoutePreferenceEngine.TrainSnapshot(TrainID(1L), timetable = timetable), points)
            return listOf(0, 1).map { i -> LineRoutePreferenceEngine.preferredTrafficStretches(world, service, i, i + 1, ops).map { it.traversal.edge } }
        }
        val right = edges(setOf(1L, 2L))
        assertNotEquals("out by one track, back by the other", right[0].toSet(), right[1].toSet())
        assertEquals("with no side kept, one track both ways", edges(emptySet()).let { it[0].toSet() }, edges(emptySet()).let { it[1].toSet() })
    }

    // endregion

    // region How many trains a service has room for

    @Test
    fun servicesHaveRoomForAsManyTrainsAsGameCores() = assertRows(220_008L, 8_000, "360e00faa1c0fddf52342fa594d44e64e12832b680b8604afe1fda17dba0a8f0") { d ->
        fun profile(blocks: Int): LineCapacityEngine.ServiceCapacityProfile {
            val single = !d.one(4L)
            val work = List(blocks) { if (single && !d.one(3L)) if (d.one(3L)) d.some(4L) else d.int(20_000L) else 0L }
            return LineCapacityEngine.ServiceCapacityProfile(work, if (d.one(3L)) 2L + d.some(4L) else d.range(2L, 40L), single)
        }
        fun counts(even: Boolean): ServiceLineEngine.TrainsInService {
            fun count() = if (d.one(8L)) Int.MAX_VALUE - 1 else if (even) 2 * d.index(6) else d.index(12)
            return ServiceLineEngine.TrainsInService(count(), count(), count())
        }
        fun targets(): ServiceLineEngine.TargetHeadways {
            fun target() = if (d.one(3L)) null else d.range(1L, 60L)
            return ServiceLineEngine.TargetHeadways(target(), target(), target())
        }
        fun trip() = if (d.one(2L)) 1L + d.some(2L) else d.range(1L, 500L)
        fun show(plan: ServiceLineEngine.Service?) = plan?.let { "${it.trains}x${it.headway}" } ?: "-"
        fun ServiceLineEngine.TrainsInService.journeys() = LineJourneyEngine.TrainsInService(peak, offPeak, low)
        fun ServiceLineEngine.TargetHeadways.journeys() = LineJourneyEngine.TargetHeadways(peak, offPeak, low)
        val levels = ServiceLineEngine.ServiceLevel.entries
        repeat(4_000) {
            val round = trip()
            val room = profile(1)
            val counts = counts(even = true)
            val targets = targets()
            val level = d.of(levels)
            val known = room.takeIf { !d.one(3L) }
            row(
                "${room.maximum(round, ring = false)} ${room.maximum(round, ring = true)} " +
                    "${show(ServiceLineEngine.ServiceLine.service(counts, targets, level, round, known))} " +
                    show(ServiceLineEngine.ServiceLine.ringService(counts, targets, level, round, known)),
            )
            val ring = d.one(3L)
            val stops = 3 + d.index(3)
            val own = counts(ring)
            val aims = targets()
            val patterns = if (ring) emptyList() else List(d.index(3)) {
                val from = d.index(stops - 1)
                val to = from + 1 + d.index(stops - 1 - from)
                ServiceLineEngine.LinePattern(listOf(from, to), trainsInService = counts(even = false), targetHeadways = targets())
            }
            val called = (1L..stops).map { StationID(it) }
            val line = ServiceLineEngine.ServiceLine(ServiceLineEngine.LineID(1L), "L", called, trainsInService = own, targetHeadways = aims, patterns = patterns, isRing = ring)
            val trips = ArrayList<Long?>()
            val rooms = ArrayList<LineCapacityEngine.ServiceCapacityProfile?>()
            repeat(1 + patterns.size) {
                trips += if (d.one(12L)) null else trip()
                rooms += if (d.one(3L)) null else profile(if (ring) stops else stops - 1)
            }
            val capacities = rooms.takeIf { !d.one(4L) }
            val at = d.of(levels)
            val made = line.services(at, trips, capacities)
            val text = "${made.plans.joinToString(" ") { show(it) }}|${list(made.loads)}"
            row(text)
            // The journeys' own copy of the rule says the same.
            val journeys = LineJourneyEngine.ServiceLineSnapshot(
                1L, called, isRing = ring, trainsInService = own.journeys(), targetHeadways = aims.journeys(),
                patterns = patterns.map { LineJourneyEngine.PatternSnapshot(it.calls, trainsInService = it.trainsInService.journeys(), targetHeadways = it.targetHeadways.journeys()) },
            ).services(LineJourneyEngine.ServiceLevel.entries[at.ordinal], trips, capacities)
            assertEquals(text, "${journeys.plans.joinToString(" ") { plan -> plan?.let { "${it.trains}x${it.headway}" } ?: "-" }}|${list(journeys.loads)}")
        }
    }

    @Test
    fun aMaximumIsNotCutToThirtyTwoBits() {
        val room = LineCapacityEngine.ServiceCapacityProfile(listOf(0L), minimumHeadway = 1L, hasSingleTrack = false)
        assertEquals(Long.MAX_VALUE, room.maximum(Long.MAX_VALUE, ring = false))
        assertEquals(Long.MAX_VALUE - 1L, room.maximum(Long.MAX_VALUE / 2L, ring = true))
        assertEquals(Int.MAX_VALUE + 1L, room.maximum(Int.MAX_VALUE + 1L, ring = false))
    }

    // endregion

    /** Where a sum passes 64 bits Swift stops (each case was run); Kotlin must not go on with a wrapped number. The nearest that fit are answered. */
    @Test
    fun whereSwiftStopsKotlinThrows() {
        val most = Long.MAX_VALUE
        val room = LineCapacityEngine.ServiceCapacityProfile(listOf(0L), minimumHeadway = 1L, hasSingleTrack = false)
        fun grown(base: Long): TownGrowthPlace {
            val record = TownGrowthRecord(1L, StationDemand(SubsidiaryDemandKind.OFFICE, 1_000L), arrived = 5L)
            val world = TownGrowthWorld(TownGrowth(listOf(TownGrowthPlace(1L, base, 0L))), listOf(record))
            return TownGrowthEngine.growTowns(world, emptyMap())!!.world.growth!!.places.single()
        }
        val stops = mapOf<String, () -> Any>(
            "price" to { RollingStockEngine.price(null, most / 12_000_000L + 2L) },
            "price of the fewest cars" to { RollingStockEngine.price(null, Long.MIN_VALUE) },
            "weight" to { RollingStockEngine.weight(null, most) },
            "sale price" to { RollingStockEngine.salePrice(Money(most / 70L + 1L)) },
            "refit" to { RollingStockEngine.refitFee(Money(most), Money(-1L)) },
            "growth's change" to { grown(most / 1_000L + 2_000L) },
            "growth's limit" to { grown(most / 4L + 1L) },
            "penalty" to { PlatTransferChange(PlatTransferKind.SAME_LEVEL, most, 0L).penaltySeconds },
            "change" to { PlatTransferChange(PlatTransferKind.OTHER_LEVEL, most, 1L).minimumSeconds },
            "ring" to { room.maximum(most, ring = true) },
            "shares" to { PaxJourneyRouteBalance(1L, 2L, emptyList(), listOf(most, 1L), listOf(0L, 0L)).allocate(1L) },
            "service" to { TownGrowth.serviceShare(most / 1_000L + 1L, most) },
        )
        for ((name, run) in stops) assertThrows(name, ArithmeticException::class.java) { error("went on with ${run()}") }
        assertEquals(9_223_372_036_845_000_000L, RollingStockEngine.price(null, (most - 45_000_000L) / 12_000_000L + 1L).amount)
        assertEquals(92_233_720_368_547_758L, RollingStockEngine.salePrice(Money(most / 70L)).amount)
        assertEquals(most / 1_000L, grown(most / 1_000L).base)
        assertEquals(most, PlatTransferChange(PlatTransferKind.SAME_LEVEL, most - 1_080L, 0L).penaltySeconds)
        assertEquals(most, PlatTransferChange(PlatTransferKind.OTHER_LEVEL, most, 0L).minimumSeconds)
        assertEquals(0L, TownGrowth.serviceShare(most / 1_000L, most))
    }

    private companion object {
        fun sha256(text: String): ByteArray = MessageDigest.getInstance("SHA-256").digest(text.encodeToByteArray())

        fun hex(bytes: ByteArray): String = bytes.joinToString("") { it.toUByte().toString(16).padStart(2, '0') }

        /** Which of the drawn tracks GameCore built, four to a hexadecimal digit. */
        val BUILT = """
            e513caccf13f84fd7ee5ff8be15c6ebbb9fcb12d95f18ddcfdbdafb96e8ae5edd6daf3536ee93febe53b56d8cef296b7fdadfc761677d575c9cf77d5
            75abaabd66339c95dbd2b52d7d8d6b7dce2f2767a76cfe243bcf8f6b431b3ee769d70b88f6eb2da72219aeb7fdf6e5c5a99bcced5e729539eede9621
            d8b57ca596d7fc8569bbd96cf3d5b6b6f12efeaf2bcdfb797eb2d9ebbd5a97ff3ecfff37e56385d5abcc5e6feba3c6f35d6b22bd9ff79cd0e62ff6ca
            dcc92f8ded99e73b98ab91a99eeaedb1cfd27d731175d934ff1e7dba39efdafafb6464557ee7b5918e794dbf8f2d1af50eb3abeb76fe5edd70a7cfaf
            f3f9e8d1a6f27b91f0eb6af97caabf4b9ad67ab6bf633731eb5f5ef46e32defeeb9b2a9b7eed36df3cb0af4dde97f7b5238ea8b375deedcb71edecce
            52d3db4
        """.filterNot(Char::isWhitespace)

        /** The minutes of the day the five lines' levels change at. */
        const val TIMES = """
            0 -l-l-
            60 -l---
            330 -l-l-
            360 ll-l-
            420 pppp-
            540 ppppp
            600 ooooo
            960 ppppp
            1200 oooo-
            1260 llll-
            1300 ll-l-
        """

        /** The services' paths, then the changes between platforms, that [GRAPHS] numbers from 0. */
        const val PATHS = """
            2:-:outbound:2,3:81:7:0:60:2/2/8000/12096,-:696960
            2:-:inbound:3,2:84:7:0:60:-,2/2/8000/12096:696960
            4:-:outbound:5,6:74:7:0:60::616704
            4:-:inbound:6,5:77:7:0:60::616704
            1:-:outbound:1,2:63:7:0:60:-,2/1/34000/38096:589248
            1:-:inbound:2,1:67:7:0:60:2/1/34000/38096,-:589248
            1:-:outbound:1,2:63:3:0:60:-,2/1/34000/38096:589248
            1:-:inbound:2,1:67:3:0:60:2/1/34000/38096,-:589248
            2:-:outbound:2,3:81:3:0:60:2/2/8000/12096,-:696960
            2:-:inbound:3,2:84:3:0:60:-,2/2/8000/12096:696960
            3:-:outbound:4,2:57:2:0:60:-,2/3/28000/32096:751872
            3:-:inbound:2,4:62:2:0:60:2/3/28000/32096,-:751872
            4:-:outbound:5,6:74:3:0:60::616704
            4:-:inbound:6,5:77:3:0:60::616704
            5:-:outbound:7,8:75:3:0:60::401280
            5:-:inbound:8,7:78:3:0:60::401280
            1:-:outbound:1,2:63:4:0:60:-,2/1/34000/38096:589248
            1:-:inbound:2,1:67:4:0:60:2/1/34000/38096,-:589248
            2:-:outbound:2,3:81:4:0:60:2/2/8000/12096,-:696960
            2:-:inbound:3,2:84:4:0:60:-,2/2/8000/12096:696960
            3:-:outbound:4,2:57:3:0:60:-,2/3/28000/32096:751872
            3:-:inbound:2,4:62:3:0:60:2/3/28000/32096,-:751872
            4:-:outbound:5,6:74:4:0:60::616704
            4:-:inbound:6,5:77:4:0:60::616704
            5:-:outbound:7,8:75:4:0:60::401280
            5:-:inbound:8,7:78:4:0:60::401280
            3:-:outbound:4,2:57:6:0:60:-,2/3/28000/32096:751872
            3:-:inbound:2,4:62:6:0:60:2/3/28000/32096,-:751872
        """

        const val CHANGES = """
            2/1/34000/38096>2/2/8000/12096=acrossPlatform/0/0
            2/2/8000/12096>2/1/34000/38096=acrossPlatform/0/0
            2/1/34000/38096>2/3/28000/32096=otherLevel/14/60
            2/2/8000/12096>2/3/28000/32096=otherLevel/22/60
            2/3/28000/32096>2/1/34000/38096=otherLevel/14/60
            2/3/28000/32096>2/2/8000/12096=otherLevel/22/60
        """

        /** The route graph GameCore makes of each set of levels: its paths, walks and changes. */
        const val GRAPHS = """
            -l-l-|0 1 2 3||
            -l---|0 1||
            ll-l-|4 5 0 1 2 3||0 1
            pppp-|6 7 8 9 10 11 12 13|1>4/79/passage 2>4/318/virtual 4>1/79/passage,2/318/virtual|0 2 1 3 4 5
            ppppp|6 7 8 9 10 11 12 13 14 15|1>4/79/passage 2>4/318/virtual 4>1/79/passage,2/318/virtual 5>7/135/passage 6>8/136/passage 7>5/135/passage 8>6/136/passage|0 2 1 3 4 5
            ooooo|16 17 18 19 20 21 22 23 24 25|1>4/79/passage 2>4/318/virtual 4>1/79/passage,2/318/virtual 5>7/135/passage 6>8/136/passage 7>5/135/passage 8>6/136/passage|0 2 1 3 4 5
            oooo-|16 17 18 19 20 21 22 23|1>4/79/passage 2>4/318/virtual 4>1/79/passage,2/318/virtual|0 2 1 3 4 5
            llll-|4 5 0 1 26 27 2 3|1>4/79/passage 2>4/318/virtual 4>1/79/passage,2/318/virtual|0 2 1 3 4 5
        """

        /** GameCore's double track: each edge's ends and length, each node's place and edges, and the curves' limits. */
        const val EDGES = "1:1:2:4096 2:2:3:4266 3:2:4:4266 4:3:5:21504 5:4:6:21504 6:5:7:4266 7:6:7:4266 8:7:8:4096"

        const val NODES = """
            1@1024,5120=1/4096,0> 2@5120,5120=1/-4096,0>2,3;2/2048,0>1;3/2048,0>1 3@9216,4096=2/-2048,0>4;4/21504,0>2
            4@9216,6144=3/-2048,0>5;5/21504,0>3 5@30720,4096=4/-21504,0>6;6/2048,0>4 6@30720,6144=5/-21504,0>7;7/2048,0>5
            7@34816,5120=6/-2048,0>8;7/-2048,0>8;8/4096,0>6,7 8@38912,5120=8/-4096,0>
        """

        const val LIMITS = "2:0:4266:35 3:0:4266:35 6:0:4266:35 7:0:4266:35"
    }
}
